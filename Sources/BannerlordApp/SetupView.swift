import SwiftUI
import AppKit
import BannerlordKit

/// Walks from an empty Mac to a playable game. It reads what is on disk, so closing the app halfway loses nothing.
@MainActor @Observable
final class SetupModel {
    enum Step: Int, CaseIterable { case environment, signIn, game, mods }
    enum Problem: Equatable { case rosetta, steamForMac, stalled, failure(SetupFailure, free: Int?) }

    private(set) var state: SetupState
    private(set) var isReady: Bool
    private(set) var isOutdated = false
    private(set) var active: Step?
    private(set) var progress: Double?
    private(set) var detail: String?
    private(set) var problem: Problem?
    @ObservationIgnored var finished: () -> Void = {}
    @ObservationIgnored private let paths: Paths
    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private let runner: SetupRunner
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var free: Int?
    @ObservationIgnored private var repairing = false

    init(paths: Paths, engine: Engine, script: URL) {
        self.paths = paths; self.engine = engine; runner = SetupRunner(paths: paths, script: script)
        let now = SetupState.read(paths); state = now; isReady = now.isComplete
        if UserDefaults.standard.bool(forKey: "autoSetup"), !isReady { start() }
        else if isReady { Task { do { for try await event in runner.run("outdated") where event == .outdated { isOutdated = true } } catch {} } }   // a failed check only means no offer
    }

    var isRunning: Bool { task != nil }
    func isDone(_ s: Step) -> Bool {
        switch s { case .environment: state.environment; case .signIn: state.environment && (state.signedIn || state.game); case .game: state.game; case .mods: state.modSupport }
    }

    func start() {
        guard task == nil else { return }
        let rosetta = problem == .rosetta, steamAsked = problem == .steamForMac
        if !steamAsked, SteamForMac.isRunning, !state.game { problem = .steamForMac; return }
        problem = nil; free = nil
        // The download takes hours; an idle Mac would fall asleep in the middle of it.
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Setting up the game")
        task = Task {
            do { try await work(rosetta: rosetta) }
            catch let f as SetupFailure { problem = f == .noRosetta ? .rosetta : f == .stopped ? nil : .failure(f, free: free) }
            catch is CancellationError {} catch let p as Stop { problem = p.problem } catch { problem = .failure(.unknown, free: nil) }
            ProcessInfo.processInfo.endActivity(awake)
            active = nil; progress = nil; detail = nil; task = nil; state = SetupState.read(paths)
        }
    }
    private struct Stop: Error { let problem: Problem }

    func stop() { task?.cancel() }
    /// Runs every step again; finished ones are skipped, broken or old ones are replaced.
    func repair() { isReady = false; isOutdated = false; repairing = true; state.environment = false; start() }
    func showSteam() { _ = try? engine.showSteam() }
    func askSteamToInstall() { _ = try? engine.installGame() }
    func showDownloads() { _ = try? engine.showDownloads() }

    private func work(rosetta: Bool) async throws {
        if !state.environment {
            active = .environment
            if rosetta { try await run("rosetta") }
            for step in ["check", "runtime", "prefix", "steam"] { try await run(step) }
            await refresh()
        }
        if !state.game {
            active = .signIn; detail = L("Opening Steam"); progress = nil; showSteam()
            while !state.signedIn {
                try await Task.sleep(for: .seconds(2)); await refresh()
                progress = SetupState.steamUpdate(paths).flatMap { $0 < 1 ? $0 : nil }
                detail = progress != nil ? L("Steam is updating itself") : L("Sign in to your account in the Steam window")
            }
            active = .game; progress = nil; askSteamToInstall()
            var last = -1.0, moved = Date()
            while !state.game {
                progress = state.gameProgress
                detail = progress == nil ? L("Press Install in the Steam window") : L("Steam is downloading the game. Keep your Mac plugged in and its lid open.")
                if let p = progress { if p != last { last = p; moved = Date() } else if Date().timeIntervalSince(moved) > 300 { throw Stop(problem: .stalled) } }
                try await Task.sleep(for: .seconds(4)); await refresh()
            }
        }
        if !state.modSupport || repairing { active = .mods; detail = nil; try await run("mods"); await refresh() }
        if state.isComplete { repairing = false; finished(); isReady = true }
    }

    private func refresh() async { let p = paths; state = await Task.detached { SetupState.read(p) }.value }

    private func run(_ step: String) async throws {
        for try await event in runner.run(step, freeGB: freeSpace(paths.home)) {
            switch event {
            case let .step(name): progress = nil; detail = Self.describe(name)
            case let .progress(p): progress = p
            case let .freeSpace(gb): free = gb
            case .outdated: break
            }
        }
        try Task.checkCancellation()
    }
    private static func describe(_ step: String) -> String? {
        switch step {
        case "check": L("Checking this Mac"); case "rosetta": L("Installing Rosetta"); case "runtime": L("Downloading Wine and the graphics layer"); case "unpack": L("Unpacking")
        case "prefix": L("Preparing the Windows environment"); case "steam": L("Installing Steam"); case "mods": L("Installing BLSE and the mod libraries"); default: nil
        }
    }
}

/// Steam for Mac and ours cannot both stay online with one account: the older connection is dropped.
@MainActor enum SteamForMac {
    private static var apps: [NSRunningApplication] { NSRunningApplication.runningApplications(withBundleIdentifier: "com.valvesoftware.steam") }
    static var isRunning: Bool { !apps.isEmpty }
    static func quit() { apps.forEach { $0.terminate() } }
}

/// What macOS would really give us, purgeable space included.
func freeSpace(_ folder: URL) -> Int {
    var u = folder; while !FileManager.default.fileExists(atPath: u.path), u.path != "/" { u.deleteLastPathComponent() }
    let bytes = (try? u.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? 0
    return Int(bytes / 1_000_000_000)
}

struct SetupView: View {
    @Environment(Root.self) private var root
    let setup: SetupModel, paths: Paths
    @State private var badFolder = false

    var body: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottomLeading) {
                DuskScene(banner: Banner())
                LinearGradient(colors: [.clear, Color.ink.opacity(0.92)], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Bring Bannerlord to your Mac")).font(.title(34)).accessibilityAddTraits(.isHeader)
                    Text(L("You need the game in your Steam account. This app takes care of the rest.")).font(.title3).foregroundStyle(Color.muted)
                }.padding(.leading, 300).padding(.trailing, 40).padding(.bottom, 26)
            }.frame(height: 268).clipped()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(spacing: 0) { ForEach(SetupModel.Step.allCases, id: \.self) { StepRow(step: $0, setup: setup) } }
                        .background(Color.panel, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.line))
                    if let p = setup.problem { ProblemView(problem: p, setup: setup) }
                }.padding(.horizontal, 40).padding(.top, 24).frame(maxWidth: 900).frame(maxWidth: .infinity)
            }
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(L("Location: %@", (paths.home.path as NSString).abbreviatingWithTildeInPath)).lineLimit(1).truncationMode(.middle)
                        if !setup.isRunning, !setup.state.environment { Button(L("Change…"), action: chooseFolder).buttonStyle(.link).foregroundStyle(Color.brass) }
                    }
                    Text(L("%lld GB free. The rest of your Mac stays as it is.", freeSpace(paths.home))).foregroundStyle(Color.muted)
                }.font(.callout)
                Spacer()
                if setup.isRunning { Button(setup.active == .game ? L("Stop watching") : L("Stop")) { setup.stop() }.controlSize(.large) }
                else { Button(buttonTitle) { setup.start() }.buttonStyle(.play).keyboardShortcut(.defaultAction) }
            }.padding(.horizontal, 40).padding(.vertical, 18).background(Color.panel).overlay(alignment: .top) { Color.line.frame(height: 1) }
        }
        .background(Color.ink).ignoresSafeArea(edges: .top)
        .alert(L("This folder cannot be used"), isPresented: $badFolder) {} message: { Text(L("Choose a disk formatted as APFS. exFAT and network drives cannot hold the game environment.")) }
    }

    private var buttonTitle: String {
        switch setup.problem {
        case .rosetta: L("Install Rosetta and continue")
        case .steamForMac: L("Continue anyway")
        case .stalled: L("Continue")
        case .failure: L("Try again")
        case nil: setup.state.environment ? L("Continue") : L("Install")
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.message = L("Choose where to keep the game. It needs about 85 GB."); panel.prompt = L("Choose")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        let v = try? folder.resourceValues(forKeys: [.volumeSupportsSymbolicLinksKey, .volumeIsLocalKey, .volumeSupportsFileCloningKey])
        guard v?.volumeSupportsSymbolicLinks == true, v?.volumeIsLocal == true, v?.volumeSupportsFileCloning == true, FileManager.default.isWritableFile(atPath: folder.path) else { badFolder = true; return }
        root.useHome(folder.lastPathComponent == "BannerlordML" ? folder : folder.appending(path: "BannerlordML"))
    }
}

private struct StepRow: View {
    let step: SetupModel.Step, setup: SetupModel
    var body: some View {
        let done = setup.isDone(step), active = setup.active == step
        HStack(alignment: .top, spacing: 14) {
            Group {
                if done { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.good) }
                else if active { ProgressView().controlSize(.small).frame(width: 18, height: 18) }
                else { Image(systemName: "circle").foregroundStyle(Color.line) }
            }.font(.title3).frame(width: 24)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.body.weight(active ? .semibold : .regular)).foregroundStyle(done || active ? Color.cream : Color.muted)
                    Spacer()
                    if active, let p = setup.progress { Text(percent(p)).monospacedDigit().foregroundStyle(Color.muted) }
                    else if !done { Text(size).foregroundStyle(Color.muted) }
                }
                if active {
                    if let p = setup.progress { ProgressView(value: p).tint(.brass) }
                    if let d = setup.detail { Text(d).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true) }
                    if step == .signIn { Button(L("Show the Steam window")) { setup.showSteam() } }
                    if step == .game { Button(setup.progress == nil ? L("Show the install question again") : L("Show downloads in Steam")) { setup.progress == nil ? setup.askSteamToInstall() : setup.showDownloads() } }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .overlay(alignment: .bottom) { if step != .mods { Color.line.frame(height: 1).padding(.leading, 54) } }
        .accessibilityElement(children: .combine)
    }
    private var title: String { switch step { case .environment: L("Game environment"); case .signIn: L("Steam sign-in"); case .game: "Bannerlord"; case .mods: L("Mod support") } }
    private var size: String { switch step { case .environment: L("%lld MB", 280); case .signIn: L("%lld MB the first time", 590); case .game: L("about %lld GB", 65); case .mods: L("%lld MB", 20) } }
}

private struct ProblemView: View {
    @Environment(AppModel.self) private var model
    let problem: SetupModel.Problem, setup: SetupModel
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: serious ? "exclamationmark.triangle.fill" : "info.circle.fill").foregroundStyle(serious ? Color.alarm : .caution).font(.title3)
            VStack(alignment: .leading, spacing: 10) {
                Text(text).fixedSize(horizontal: false, vertical: true)
                switch problem {
                case .steamForMac: Button(L("Quit Steam for Mac")) { SteamForMac.quit() }
                case .stalled: Button(L("Show downloads in Steam")) { setup.showDownloads() }
                case .failure: Button(L("Copy report")) { model.copyReport() }
                case .rosetta: EmptyView()
                }
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background((serious ? Color.alarm : .caution).opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
    private var serious: Bool { if case .failure = problem { true } else { false } }
    private var text: String {
        switch problem {
        case .rosetta: return L("The game needs Apple's Rosetta. Installing it means you accept Apple's software license agreement.")
        case .steamForMac: return L("Steam for Mac is open. If it uses the same account, it can cut this download off. Quit it first.")
        case .stalled: return L("Steam has not downloaded anything for 5 minutes. Check your connection and free space, and see whether the download is paused in Steam.")
        case let .failure(f, free):
            return switch f {
            case .download: L("The download stopped. Check your connection and try again; it continues where it left off.")
            case .wrongFile: L("The downloaded file is not the expected one, so it was not used. Try again.")
            case .unpack: L("The files could not be unpacked. Make sure there is disk space, then try again.")
            case .wineBusy: L("The old environment is still running. Quit the game and Steam, then try again.")
            case .alreadyRunning: L("Another copy of this app is setting up the game. Wait for it to finish.")
            case .notAppleSilicon: L("This app only works on Macs with Apple silicon.")
            case .oldMacOS: L("macOS 15 or later is required.")
            case .diskFull: free.map { L("The game needs 85 GB of free space, and this disk has %lld GB. You can choose another disk below.", $0) } ?? L("The game needs 85 GB of free space. You can choose another disk below.")
            case .rosettaFailed: L("Rosetta could not be installed. Check your connection and try again.")
            case .prefix: L("The Windows environment could not be prepared. Try again.")
            case .steam: L("Steam could not be installed. Try again.")
            case .gameMissing: L("The game's files were not found. Make sure the download finished in Steam.")
            case .modSupport: L("Mod support could not be installed. Try again.")
            case .noRosetta, .stopped, .unknown: L("Something unexpected went wrong. Try again.")
            }
        }
    }
}
