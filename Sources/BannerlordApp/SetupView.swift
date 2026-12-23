import SwiftUI
import BannerlordKit

/// Walks from an empty Mac to a playable game. It reads what is on disk, so closing the app halfway loses nothing.
@MainActor @Observable
final class SetupModel {
    enum Step: Int, CaseIterable { case environment, signIn, game, mods }
    enum Problem: Equatable { case rosetta, failure(SetupFailure, free: Int?) }

    private(set) var state: SetupState
    private(set) var isReady: Bool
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

    init(paths: Paths, engine: Engine, script: URL) {
        self.paths = paths; self.engine = engine; runner = SetupRunner(paths: paths, script: script)
        let now = SetupState.read(paths); state = now; isReady = now.isComplete
        if UserDefaults.standard.bool(forKey: "autoSetup"), !isReady { start() }
    }

    var isRunning: Bool { task != nil }
    var hasStarted: Bool { state.environment }
    func isDone(_ s: Step) -> Bool {
        switch s { case .environment: state.environment; case .signIn: state.environment && (state.signedIn || state.game); case .game: state.game; case .mods: state.modSupport }
    }

    func start(rosetta: Bool = false) {
        guard task == nil else { return }
        problem = nil; free = nil
        task = Task {
            do { try await work(rosetta: rosetta) }
            catch let f as SetupFailure { problem = f == .noRosetta ? .rosetta : .failure(f, free: free) }
            catch is CancellationError {} catch { problem = .failure(.unknown, free: nil) }
            active = nil; progress = nil; detail = nil; task = nil; state = SetupState.read(paths)
        }
    }
    func pause() { task?.cancel() }
    func showSteam() { _ = try? engine.showSteam() }
    func askSteamToInstall() { _ = try? engine.installGame() }

    private func work(rosetta: Bool) async throws {
        if !state.environment {
            active = .environment
            if rosetta { detail = T("Rosetta kuruluyor", "Installing Rosetta"); try await run("rosetta") }
            for step in ["check", "runtime", "prefix", "steam"] { try await run(step) }
            await refresh()
        }
        if !state.game {
            active = .signIn; detail = T("Steam açılıyor", "Opening Steam"); progress = nil
            showSteam()
            while !state.signedIn {
                try await Task.sleep(for: .seconds(2)); await refresh()
                progress = SetupState.steamUpdate(paths).flatMap { $0 < 1 ? $0 : nil }
                detail = progress != nil ? T("Steam kendini güncelliyor", "Steam is updating itself") : T("Açılan Steam penceresinden hesabına gir", "Sign in to your account in the Steam window")
            }
            active = .game; progress = nil; askSteamToInstall()
            while !state.game {
                progress = state.gameProgress
                detail = progress == nil ? T("Steam penceresinde Yükle'ye bas", "Press Install in the Steam window")
                    : T("Steam oyunu indiriyor. Bu pencereyi kapatabilirsin, indirme Steam'de sürer.", "Steam is downloading the game. You can close this window; the download goes on in Steam.")
                try await Task.sleep(for: .seconds(4)); await refresh()
            }
        }
        if !state.modSupport { active = .mods; detail = nil; try await run("mods"); await refresh() }
        if state.isComplete { finished(); isReady = true }
    }

    private func refresh() async { let p = paths; state = await Task.detached { SetupState.read(p) }.value }

    private func run(_ step: String) async throws {
        for try await event in runner.run(step) {
            switch event {
            case let .step(name): progress = nil; detail = Self.names[name]
            case let .progress(p): progress = p
            case let .freeSpace(gb): free = gb
            }
        }
    }
    private static let names = [
        "check": T("Mac kontrol ediliyor", "Checking this Mac"), "runtime": T("Wine ve grafik katmanı indiriliyor", "Downloading Wine and the graphics layer"),
        "unpack": T("Dosyalar açılıyor", "Unpacking"), "prefix": T("Windows ortamı hazırlanıyor", "Preparing the Windows environment"),
        "steam": T("Steam kuruluyor", "Installing Steam"), "mods": T("BLSE ve mod kütüphaneleri kuruluyor", "Installing BLSE and the mod libraries"), "rosetta": T("Rosetta kuruluyor", "Installing Rosetta"),
    ]
}

struct SetupView: View {
    let setup: SetupModel
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 20) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 84, height: 84).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(T("Bannerlord'u Mac'ine kuralım", "Let's put Bannerlord on your Mac")).font(.largeTitle.weight(.semibold))
                    Text(T("Steam hesabında Bannerlord olmalı. Gerisini bu uygulama hazırlar.", "You need Bannerlord in your Steam account. This app prepares the rest.")).font(.title3).foregroundStyle(.secondary)
                }
            }.padding(.bottom, 34)
            VStack(alignment: .leading, spacing: 22) { ForEach(SetupModel.Step.allCases, id: \.self) { StepRow(step: $0, setup: setup) } }
            Spacer(minLength: 20)
            if let p = setup.problem { ProblemView(problem: p).padding(.bottom, 16) }
            HStack {
                Text(T("Her şey kendi klasörüne kurulur, Mac'inin geri kalanı değişmez.", "Everything goes into one folder; the rest of your Mac stays as it is.")).font(.callout).foregroundStyle(.secondary)
                Spacer()
                if setup.isRunning { Button(T("Duraklat", "Pause")) { setup.pause() }.controlSize(.large) }
                else {
                    Button { setup.start(rosetta: setup.problem == .rosetta) } label: { Text(buttonTitle).padding(.horizontal, 22) }
                        .buttonStyle(.borderedProminent).controlSize(.extraLarge).keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(.horizontal, 56).padding(.vertical, 44).frame(maxWidth: 860).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var buttonTitle: String {
        switch setup.problem {
        case .rosetta: T("Rosetta'yı kur ve devam et", "Install Rosetta and continue")
        case .failure: T("Yeniden dene", "Try again")
        case nil: setup.hasStarted ? T("Devam et", "Continue") : T("Kur", "Install")
        }
    }
}

private struct StepRow: View {
    let step: SetupModel.Step, setup: SetupModel
    var body: some View {
        let done = setup.isDone(step), active = setup.active == step
        HStack(alignment: .top, spacing: 14) {
            Group {
                if done { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                else if active { ProgressView().controlSize(.small).frame(width: 20, height: 20) }
                else { Image(systemName: "\(step.rawValue + 1).circle").foregroundStyle(.secondary) }
            }.font(.title2).frame(width: 26)
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline) {
                    Text(title).font(.title3.weight(active ? .semibold : .regular)).foregroundStyle(done || active ? .primary : .secondary)
                    Spacer()
                    if active, let p = setup.progress { Text(p.formatted(.percent.precision(.fractionLength(0)))).monospacedDigit().foregroundStyle(.secondary) }
                    else if !done { Text(size).foregroundStyle(.tertiary) }
                }
                if active {
                    if let p = setup.progress { ProgressView(value: p) }
                    if let d = setup.detail { Text(d).foregroundStyle(.secondary) }
                    if step == .signIn { Button(T("Steam penceresini göster", "Show the Steam window")) { setup.showSteam() } }
                    if step == .game, setup.progress == nil { Button(T("Yükleme sorusunu yeniden göster", "Show the install question again")) { setup.askSteamToInstall() } }
                }
            }
        }.animation(.default, value: active)
    }
    private var title: String {
        switch step {
        case .environment: T("Oyun ortamı", "Game environment")
        case .signIn: T("Steam girişi", "Steam sign-in")
        case .game: "Bannerlord"
        case .mods: T("Mod desteği", "Mod support")
        }
    }
    private var size: String {
        switch step { case .environment: T("280 MB", "280 MB"); case .signIn: T("ilk seferde 590 MB", "590 MB the first time"); case .game: T("yaklaşık 65 GB", "about 65 GB"); case .mods: "20 MB" }
    }
}

private struct ProblemView: View {
    let problem: SetupModel.Problem
    var body: some View {
        Label { Text(text).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: problem == .rosetta ? "info.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(problem == .rosetta ? Color.bronze : .red) }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading).background((problem == .rosetta ? Color.bronze : .red).opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
    }
    private var text: String {
        guard case let .failure(f, free) = problem else {
            return T("Oyun, Apple'ın Rosetta çeviricisine ihtiyaç duyuyor. Kurarak Apple'ın yazılım lisansını kabul etmiş olursun.", "The game needs Apple's Rosetta. Installing it means you accept Apple's software licence.")
        }
        return switch f {
        case .download: T("İndirme yarıda kaldı. İnternetini kontrol edip yeniden dene, kaldığı yerden sürer.", "The download stopped. Check your connection and try again; it continues where it left off.")
        case .wrongFile: T("İnen dosya beklenenle aynı değil, bu yüzden kullanılmadı. Yeniden dene.", "The downloaded file is not the expected one, so it was not used. Try again.")
        case .unpack: T("Dosyalar açılamadı. Diskte yer olduğundan emin olup yeniden dene.", "The files could not be unpacked. Make sure there is disk space, then try again.")
        case .wineBusy: T("Eski oyun ortamı hâlâ çalışıyor. Oyunu ve Steam'i kapatıp yeniden dene.", "The old environment is still running. Quit the game and Steam, then try again.")
        case .notAppleSilicon: T("Bu uygulama yalnız Apple Silicon (M serisi) Mac'lerde çalışır.", "This app only works on Apple Silicon Macs.")
        case .oldMacOS: T("macOS 14 ya da üstü gerekiyor.", "macOS 14 or later is required.")
        case .diskFull: T("Oyun için en az 85 GB boş yer gerekiyor\(free.map { ", şu an \($0) GB var" } ?? "").", "The game needs at least 85 GB of free space\(free.map { "; you have \($0) GB" } ?? "").")
        case .rosettaFailed: T("Rosetta kurulamadı. İnternetini kontrol edip yeniden dene.", "Rosetta could not be installed. Check your connection and try again.")
        case .prefix: T("Windows ortamı hazırlanamadı. Yeniden dene.", "The Windows environment could not be prepared. Try again.")
        case .steam: T("Steam kurulamadı. Yeniden dene.", "Steam could not be installed. Try again.")
        case .gameMissing: T("Oyunun dosyaları bulunamadı. Steam'de indirmenin bittiğinden emin ol.", "The game's files were not found. Make sure the download finished in Steam.")
        case .modSupport: T("Mod desteği kurulamadı. Yeniden dene.", "Mod support could not be installed. Try again.")
        case .noRosetta, .unknown: T("Beklenmedik bir sorun çıktı. Yeniden dene.", "Something unexpected went wrong. Try again.")
        }
    }
}
