import SwiftUI
import AppKit
import BannerlordKit

/// Walks from an empty Mac to a playable game. It reads what is on disk, so closing the app halfway loses nothing.
@MainActor @Observable
final class SetupModel {
    enum Step: Int, CaseIterable { case environment, signIn, game, mods }
    enum Problem: Equatable { case rosetta, steamForMac, stalled, noRoom(needed: Int, empty: Int), diskMissing(String), elsewhere(String), failure(SetupFailure, free: Int?) }

    private(set) var state: SetupState
    private(set) var isReady: Bool
    private(set) var isOutdated = false
    private(set) var isStopping = false
    private(set) var active: Step?
    private(set) var progress: Double?
    private(set) var detail: String?
    private(set) var problem: Problem?
    /// "3.1 MB per second, about 4 hours left"
    private(set) var pace: String?
    @ObservationIgnored var finished: () -> Void = {}
    @ObservationIgnored private let paths: Paths
    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private let runner: SetupRunner
    private var task: Task<Void, Never>?
    private var repairing = false
    /// Steam said so in this run. What its log says about an earlier one proves nothing.
    private var signedIn = false
    @ObservationIgnored private var free: Int?
    @ObservationIgnored private var rosettaAgreed = false
    @ObservationIgnored private var steamAsked = false
    @ObservationIgnored private var watchedSince = Date()
    @ObservationIgnored private var restarted = Date.distantPast
    /// Steam did not begin by itself, so its own install question is open.
    private(set) var questionShown = false
    /// Steam dropped the account in the middle of the download.
    private(set) var needsSignIn = false
    @ObservationIgnored private var offlineSince: Date?

    init(paths: Paths, engine: Engine, script: URL) {
        self.paths = paths; self.engine = engine; runner = SetupRunner(paths: paths, script: script)
        let now = SetupState.read(paths); state = now; isReady = now.isComplete
        if let disk = paths.missingDisk { problem = .diskMissing(disk) }
        else if UserDefaults.standard.bool(forKey: "autoSetup"), !isReady { start() }
        else if isReady { lookForNewerParts() }
    }

    var isRunning: Bool { task != nil }
    /// A repair or an update that did not get through leaves a game that still works.
    var canSkip: Bool { repairing && !isRunning && state.isComplete }
    func isDone(_ s: Step) -> Bool {
        switch s { case .environment: state.environment && !(repairing && active == .environment); case .signIn: state.environment && (signedIn || state.game); case .game: state.game; case .mods: state.modSupport && !(repairing && isRunning) }
    }

    func start() {
        guard task == nil else { return }
        if let disk = paths.missingDisk { problem = .diskMissing(disk); return }
        if problem == .rosetta { rosettaAgreed = true }
        if problem == .steamForMac { steamAsked = true }
        state = SetupState.read(paths)
        if state.isComplete, !repairing { problem = nil; finished(); isReady = true; return }       // the disk is back
        if !steamAsked, SteamForMac.isRunning, !state.game { problem = .steamForMac; return }
        problem = nil; free = nil; signedIn = false; questionShown = false; needsSignIn = false; offlineSince = nil
        // The download takes hours; an idle Mac would fall asleep in the middle of it.
        let awake = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled], reason: "Setting up the game")
        task = Task {
            do { try await work() }
            catch let f as SetupFailure { problem = f == .noRosetta ? .rosetta : f == .stopped ? nil : .failure(f, free: free) }
            catch is CancellationError {} catch { problem = .failure(.unknown, free: nil) }
            await runner.settled()
            ProcessInfo.processInfo.endActivity(awake)
            active = nil; progress = nil; detail = nil; pace = nil; NSApp.dockTile.badgeLabel = nil; isStopping = false; task = nil; state = SetupState.read(paths)
        }
    }

    func stop() { if let task { isStopping = true; task.cancel() } }
    /// Waits for a stopped setup, but not for ever: the app is about to quit.
    func ended() async { let limit = Date().addingTimeInterval(8); while isRunning, Date() < limit { try? await Task.sleep(for: .milliseconds(100)) } }
    /// Runs every step again; finished ones are skipped, broken or old ones are replaced.
    func repair() { isReady = false; isOutdated = false; repairing = true; start() }
    func skipRepair() { repairing = false; problem = nil; isReady = true; lookForNewerParts() }
    func showSignIn() { _ = try? SetupState.otherLibrary(paths) == nil ? engine.beginDownload() : engine.showSteam() }
    func askSteamToInstall() { _ = try? engine.installGame() }
    func restartDownload() { watchedSince = Date(); restarted = watchedSince; problem = nil; _ = try? engine.beginDownload(again: true) }
    private func lookForNewerParts() { Task { do { for try await event in runner.run("outdated") where event == .outdated { isOutdated = true } } catch {} } }   // a failed check only means no offer

    private func work() async throws {
        if !state.environment || repairing {
            active = .environment
            if rosettaAgreed { try await run("rosetta") }
            for step in ["check", "runtime", "prefix", "steam"] { try await run(step) }
            await refresh()
        }
        if !state.game {
            try await signIn()
            let hiding = Task { while !Task.isCancelled { if !questionShown, SetupState.signedIn(paths) { SteamWindow.hide(paths) }; try? await Task.sleep(for: .seconds(1)) } }
            defer { hiding.cancel() }
            try await download()
        }
        if !state.modSupport || repairing { active = .mods; detail = nil; try await run("mods"); await refresh() }
        if state.isComplete { repairing = false; finished(); isReady = true; call() }
    }

    /// The person is needed, or it is done: hours may have passed, so the Dock icon jumps until they look.
    private func call() { if !NSApp.isActive { NSApp.requestUserAttention(.criticalRequest) } }

    private func signIn() async throws {
        active = .signIn; detail = L("Opening Steam"); progress = nil
        let p = paths, e = engine
        let (open, size) = await Task.detached { (e.isSteamOpen(), SetupState.signInLogSize(p)) }.value
        try Task.checkCancellation()
        var browser = SetupState.browserLogSize(paths), blankSince: Date?, retries = 0
        if !open || !SetupState.signedIn(paths) { showSignIn() }
        var asked = false, watch = SteamWatch(), round = 0
        while true {
            signedIn = SetupState.signedIn(paths, after: open ? 0 : size); if signedIn { return }
            progress = SetupState.steamUpdate(paths).flatMap { $0 < 1 ? $0 : nil }
            detail = progress != nil ? L("Steam is updating itself") : L("Sign in to your account in the Steam window. The download then starts by itself.")
            if !open, retries < 3, SetupState.hasNoSignInPage(paths, after: browser) {
                if blankSince == nil { blankSince = Date() } else if Date().timeIntervalSince(blankSince!) > 25 { blankSince = nil; retries += 1; browser = SetupState.browserLogSize(paths); _ = try? engine.beginDownload(again: true) }
            } else { blankSince = nil }
            if progress == nil, !asked, SetupState.signInLogSize(paths) > size { asked = true; call() }      // Steam has started talking, so its window is there
            try await Task.sleep(for: .seconds(2)); round += 1
            if round % 4 == 0 {       // asking Wine takes a moment, so not every time
                let isRunning = await Task.detached { !SetupState.hasSteamLeft(p) && e.isSteamRunning() }.value
                try Task.checkCancellation(); if watch.shouldRestart(isRunning: isRunning) { _ = try? engine.beginDownload(again: true) }      // again: whatever is left of it has to go
            }
        }
    }

    private func download() async throws {
        active = .game; progress = nil; detail = L("Steam is preparing the download"); let began = Date(); var asked: Date?; watchedSince = began
        await refresh()
        while !state.game {
            let d = state.download; progress = d?.fraction; NSApp.dockTile.badgeLabel = progress.map(percent)
            pace = d?.bytesPerSecond.map { speed in
                let each = Int64(speed).formatted(.byteCount(style: .file))
                guard let left = d?.secondsLeft else { return L("%@ per second", each) }
                return L("%1$@ per second, about %2$@ left", each, Duration.seconds(max(60, left)).formatted(.units(allowed: [.hours, .minutes], width: .wide, maximumUnitCount: left > 36_000 ? 1 : 2)))
            }
            let quiet = Date().timeIntervalSince(max(d?.lastSign ?? watchedSince, watchedSince)) > 300
            if state.gameStarted {
                questionShown = false
                // Steam says so at once and then waits for ever. A restart takes a few seconds, and until then its old word still stands.
                if let bytes = state.roomNeeded {
                    let waited = Date().timeIntervalSince(restarted), empty = emptySpace(paths.home)
                    if waited > 120, empty > bytes { restartDownload() }
                    else if waited > 25 { if case .noRoom = problem {} else { call() }; problem = .noRoom(needed: gigabytes(bytes, up: true), empty: gigabytes(empty)); detail = L("Waiting for free space") }
                    try await Task.sleep(for: .seconds(4)); await refresh(); continue
                } else if case .noRoom = problem { problem = nil }
                if quiet { if problem == nil { problem = .stalled } } else if problem == .stalled { problem = nil }     // only says so; goes on by itself when Steam does
                // Signed out for a while, not just a short gap in the connection: its sign-in window is open then
                if SetupState.signedIn(paths) { offlineSince = nil } else if offlineSince == nil { offlineSince = Date() }
                needsSignIn = offlineSince.map { Date().timeIntervalSince($0) > 45 } ?? false
                detail = needsSignIn ? L("Steam is offline. Check your connection, or sign in again in its window.") : L("Steam downloads the game in the background. Keep your Mac plugged in and its lid open."); if case .elsewhere = problem { problem = nil }
            } else if asked == nil, state.gameRequested, Date().timeIntervalSince(began) < 90 {
                detail = L("Steam is preparing the download")                        // usually starts within seconds of the sign-in
            } else {
                if asked == nil { asked = Date(); questionShown = true; askSteamToInstall(); call() }
                if let folder = SetupState.otherLibrary(paths) { problem = .elsewhere(folder) }
                detail = Date().timeIntervalSince(asked ?? began) < 180 ? L("Press Install in the Steam window") : L("Press Install in the Steam window and keep the folder it suggests. No Install button? Then this account may not own Bannerlord.")
            }
            try await Task.sleep(for: .seconds(4)); await refresh()
        }
        problem = nil; pace = nil; NSApp.dockTile.badgeLabel = nil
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

/// Setup needs Steam's window for the sign-in only. Afterwards somebody could pause the download there, close Steam or install
/// other games into this environment, so it stays out of sight. Steam itself goes on, and shows up again when it is asked to.
@MainActor enum SteamWindow {
    static func hide(_ paths: Paths) {
        let ours = paths.runtime.resolvingSymlinksInPath().path + "/"
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy == .regular && !app.isHidden && app.executableURL?.resolvingSymlinksInPath().path.hasPrefix(ours) == true { app.hide() }
    }
}

/// What is empty right now. Steam looks at this number.
func emptySpace(_ folder: URL) -> Int { (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity ?? 0 }
func gigabytes(_ bytes: Int, up: Bool = false) -> Int { (bytes + (up ? 999_999_999 : 0)) / 1_000_000_000 }
func notEmptyEnough(_ needed: Int, _ empty: Int) -> String { L("Steam needs %1$lld GB of free space, and this disk has %2$lld GB. Your Mac may show more, because it also counts files it would clear later. Steam does not.", needed, empty) }

/// What macOS would really give us, purgeable space included.
func freeSpace(_ folder: URL) -> Int {
    var u = folder; while !FileManager.default.fileExists(atPath: u.path), u.path != "/" { u.deleteLastPathComponent() }
    let v = try? u.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
    return Int(max(v?.volumeAvailableCapacityForImportantUsage ?? 0, Int64(v?.volumeAvailableCapacity ?? 0)) / 1_000_000_000)   // the first is 0 on external disks
}

struct SetupView: View {
    @Environment(Root.self) private var root
    @Environment(AppModel.self) private var model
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
                    // Whatever stops a setup here may be fixed there.
                    if let new = model.release, !setup.isRunning { ReleaseRow(release: new, last: true).background(Color.panel, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.line)) }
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
                if setup.isStopping { ProgressView().controlSize(.small); Text(L("Stopping")) }
                else if setup.isRunning { Button(setup.active == .game ? L("Stop watching") : L("Stop")) { setup.stop() }.controlSize(.large) }
                else { if setup.canSkip { Button(L("Not now")) { setup.skipRepair() }.controlSize(.large) }; Button(buttonTitle) { setup.start() }.buttonStyle(.play).keyboardShortcut(.defaultAction) }
            }.padding(.horizontal, 40).padding(.vertical, 18).background(Color.panel).overlay(alignment: .top) { Color.line.frame(height: 1) }
        }
        .background(Color.ink).ignoresSafeArea(edges: .top)
        .alert(L("This folder cannot be used"), isPresented: $badFolder) {} message: { Text(L("Choose a disk formatted as APFS. exFAT and network drives cannot hold the game environment.")) }
    }

    private var buttonTitle: String {
        switch setup.problem {
        case .rosetta: L("Install Rosetta and continue")
        case .steamForMac: L("Continue anyway")
        case .stalled, .noRoom, .elsewhere: L("Continue")
        case .failure, .diskMissing: L("Try again")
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
                    if step == .game, let pace = setup.pace { Text(pace).monospacedDigit() }
                    if let d = setup.detail { Text(d).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true) }
                    if step == .signIn { Button(L("Show the Steam window")) { setup.showSignIn() } }
                    if step == .game, setup.needsSignIn { Button(L("Show the Steam window")) { setup.showSignIn() } }
                    if step == .game, setup.questionShown { Button(L("Show the install question again")) { setup.askSteamToInstall() } }
                }
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 13)
        .overlay(alignment: .bottom) { if step != .mods { Color.line.frame(height: 1).padding(.leading, 54) } }
        .accessibilityElement(children: .combine)
    }
    private var title: String { switch step { case .environment: L("Game environment"); case .signIn: L("Steam sign-in"); case .game: "Bannerlord"; case .mods: L("Mod support") } }
    private var size: String { switch step { case .environment: L("%lld MB", 125); case .signIn: L("%lld MB the first time", 590); case .game: L("about %lld GB", 65); case .mods: L("%lld MB", 20) } }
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
                case .stalled, .noRoom: Button(L("Restart the download")) { setup.restartDownload() }
                case .failure: Button(L("Copy report")) { model.copyReport() }
                case .rosetta, .diskMissing, .elsewhere: EmptyView()
                }
            }
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background((serious ? Color.alarm : .caution).opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
    private var serious: Bool { switch problem { case .failure, .elsewhere: true; default: false } }
    private var text: String {
        switch problem {
        case .rosetta: return L("The game needs Apple's Rosetta. Installing it means you accept Apple's software license agreement.")
        case .steamForMac: return L("Steam for Mac is open. If it uses the same account, it can cut this download off. Quit it first.")
        case .stalled: return L("Steam has not downloaded anything for 5 minutes. Check your connection and free space, then restart the download. Nothing is lost.")
        case let .noRoom(needed, empty): return notEmptyEnough(needed, empty) + "\n" + L("Empty the Trash or delete something large. The download then goes on by itself.")
        case let .diskMissing(name): return L("The game is on the disk %@, which is not connected. Connect it, then try again.", name)
        case let .elsewhere(folder): return L("Steam is installing the game in %@, where this app cannot use it. Uninstall it there in Steam, then install it again in the folder Steam suggests.", folder)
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
            case .notEmptyEnough: notEmptyEnough(70, free ?? 0) + "\n" + L("Empty the Trash or delete something large, then try again. You can also choose another disk below.")
            case .rosettaFailed: L("Rosetta could not be installed. Check your connection and try again.")
            case .prefix: L("The Windows environment could not be prepared. Try again.")
            case .wentBack: L("The new game environment did not work on this Mac, so the previous one is back and you can play as before. Please report it from the Help page.")
            case .steam: L("Steam could not be installed. Try again.")
            case .gameMissing: L("The game's files were not found. Make sure the download finished in Steam.")
            case .modSupport: L("Mod support could not be installed. Try again.")
            case .noRosetta, .stopped, .unknown: L("Something unexpected went wrong. Try again.")
            }
        }
    }
}
