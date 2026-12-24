import SwiftUI
import UniformTypeIdentifiers
import BannerlordKit

@MainActor @Observable
final class AppModel {
    enum Phase: Equatable { case idle, starting(Engine.Step?), running }
    enum Page: String, Hashable, CaseIterable { case home, mods, saves, performance, help, settings }
    enum Fix { case steam, quitSteamForMac, downloads, report }
    struct Notice: Identifiable { let id = UUID(); var title: String; var text = ""; var fix: Fix? }

    let paths = Paths.standard
    let mac: MacInfo
    private(set) var library = Library()
    private(set) var store: ProfileStore
    private(set) var plan = LoadPlan(order: [], issues: [:])
    private(set) var saves: [SaveFile] = []
    private(set) var backups: [SaveBackup] = []
    private(set) var phase = Phase.idle
    var crash: CrashReport?
    var notice: Notice?
    var page: Page = UserDefaults.standard.string(forKey: "startPage").flatMap(Page.init) ?? .home
    var showStats = UserDefaults.standard.bool(forKey: "showStats") { didSet { UserDefaults.standard.set(showStats, forKey: "showStats") } }
    /// The frame rate summary needs Apple's overlay. Since macOS 26 it can be there without being seen.
    static let canMeasureQuietly = ProcessInfo.processInfo.isOperatingSystemAtLeast(.init(majorVersion: 26, minorVersion: 0, patchVersion: 0))
    var measure = UserDefaults.standard.object(forKey: "measure") as? Bool ?? true { didSet { UserDefaults.standard.set(measure, forKey: "measure") } }
    private(set) var session: PlaySession?
    var lookForReleases = UserDefaults.standard.object(forKey: "lookForReleases") as? Bool ?? true { didSet { UserDefaults.standard.set(lookForReleases, forKey: "lookForReleases"); if !lookForReleases { release = nil } } }
    private(set) var release: AppRelease?
    private(set) var isRemoving = false
    var keepSteam = UserDefaults.standard.bool(forKey: "keepSteam") { didSet { UserDefaults.standard.set(keepSteam, forKey: "keepSteam") } }
    private(set) var update = GameUpdate.none
    private(set) var settings: GameSettings?
    /// Set when the game's version changed since the last launch from here.
    private(set) var updatedFrom: String?

    let setup: SetupModel
    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var sawGame = false
    @ObservationIgnored private var started = Date.distantPast
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var waiting: (withMods: Bool, save: SaveFile?)?
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    init() {
        let script = Bundle.main.url(forResource: "engine", withExtension: "sh")
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appending(path: "Resources/engine.sh")
        engine = Engine(paths: paths, script: script)
        setup = SetupModel(paths: paths, engine: engine, script: script.deletingLastPathComponent().appending(path: "setup.sh"))
        store = ProfileStore.load(paths, defaultName: L("Main campaign"))
        let screen = NSScreen.screens.first   // the one with the menu bar: the game opens there
        mac = .current(displayWidth: Int(screen?.frame.width ?? 1440), displayHeight: Int(screen?.frame.height ?? 900), refreshRate: screen?.maximumFramesPerSecond ?? 60)
        reload()
        let p = paths, scale = settings?.resolutionScale
        Task { let s = await Task.detached { Engine.isGameRunning() ? PlaySession.last(p) : PlaySession.current(p, resolutionScale: scale) }.value; session = s }
        setup.finished = { [weak self] in
            guard let self else { return }
            store = ProfileStore.load(paths, defaultName: L("Main campaign")); page = .home; prepareFirstStart(); reload()
        }
    }

    // MARK: Mods

    var enabled: [String] { store.active.enabled }
    func isOn(_ mod: ModInfo) -> Bool { enabled.contains(mod.id) }
    /// Enabled mods in the order the game loads them.
    var active: [ModInfo] { plan.order.compactMap { id in library.mods.first { $0.id == id } } }
    var inactive: [ModInfo] { library.mods.filter { !isOn($0) } }
    /// In the profile, but no longer on disk.
    var gone: [String] { enabled.filter { id in !library.mods.contains { $0.id == id } } }
    func forget(_ id: String) { store.active.enabled.removeAll { $0 == id }; changed() }
    func issues(_ mod: ModInfo) -> [ModIssue] { plan.issues[mod.id] ?? [] }
    func name(_ id: String) -> String { library.mod(id)?.name ?? id }
    var blockers: Int { plan.issues.values.filter { $0.contains(where: \.blocksLaunch) }.count }

    func reload() { apply(Self.scan(paths)) }

    /// The same work off the main thread, for the regular check: thousands of mod files on a slow disk would stall the window.
    func refresh() async { let p = paths; apply(await Task.detached { Self.scan(p) }.value) }

    private typealias Scan = (Library, [SaveFile], [SaveBackup], GameUpdate, GameSettings?)
    nonisolated private static func scan(_ p: Paths) -> Scan { (Library.scan(p), SaveFile.all(p), SaveBackup.all(p), GameUpdate.read(p), GameSettings.read(p)) }
    private func apply(_ s: Scan) {
        (library, saves, backups, update, settings) = s
        plan = LoadPlan.make(library: library, enabled: enabled)
        let known = UserDefaults.standard.string(forKey: "lastPlayedVersion"), now = library.gameVersion?.short
        updatedFrom = known != nil && now != nil && known != now ? known : nil
    }
    /// Enabled mods whose authors have not named the running version. Only interesting right after an update.
    var toWatch: [ModInfo] { updatedFrom == nil ? [] : library.gameVersion.map { LoadPlan.unconfirmed(active, game: $0) } ?? [] }
    private func changed() {
        plan = LoadPlan.make(library: library, enabled: enabled)
        do { try store.save(paths) } catch { notice = Notice(title: L("Could not save the profile"), text: error.localizedDescription) }
    }

    func set(_ mod: ModInfo, on: Bool) {
        if on { for id in LoadPlan.withRequirements(mod.id, library: library) where !enabled.contains(id) { store.active.enabled.append(id) } }
        else { store.active.enabled.removeAll { $0 == mod.id } }
        changed()
    }
    func enableOnly(_ ids: [String]) {
        store.active.enabled = []
        for id in ids { for need in LoadPlan.withRequirements(id, library: library) where !enabled.contains(need) { store.active.enabled.append(need) } }
        changed()
    }
    func move(_ from: IndexSet, _ to: Int, in list: [ModInfo]) {
        var ids = list.map(\.id); ids.move(fromOffsets: from, toOffset: to)
        store.active.enabled = enabled.filter { !ids.contains($0) } + ids; changed()
    }

    // MARK: Profiles

    func select(_ id: UUID) { store.activeID = id; changed() }
    func addProfile(_ name: String, banner: Banner, copying: Bool) { store.add(name: name, copying: copying); store.active.banner = banner; changed() }
    func edit(_ name: String, banner: Banner) { store.active.name = name; store.active.banner = banner; changed() }
    func deleteActiveProfile() { store.removeActive(); changed() }

    // MARK: Installing

    func chooseArchive() {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = true; panel.canChooseDirectories = true
        panel.allowedContentTypes = ModInstaller.archiveTypes.compactMap { UTType(filenameExtension: $0) } + [.folder]
        panel.message = L("Choose the mod archives you downloaded")
        if panel.runModal() == .OK { install(panel.urls) }
    }

    func install(_ files: [URL]) {
        guard phase == .idle, installing == nil else { notice = Notice(title: L("Quit the game first"), text: L("Mods cannot be installed while the game runs.")); return }
        Task {
            var done: [String] = [], failed: [String] = []
            for file in files {
                installing = file.lastPathComponent
                do {
                    let p = paths, items = try await Task.detached { try ModInstaller(p).install(file) }.value
                    await refresh()
                    for item in items { set(item.mod, on: true); done.append(item.replaced ? L("%@ (updated)", item.mod.name) : item.mod.name) }
                } catch { failed.append("\(file.lastPathComponent): \(explain(error))") }
            }
            installing = nil
            if !failed.isEmpty { notice = Notice(title: L("Some files were not installed"), text: failed.joined(separator: "\n")) }
            else if !done.isEmpty { notice = Notice(title: L("Installed and turned on"), text: done.joined(separator: "\n")) }
        }
    }
    private(set) var installing: String?

    func remove(_ mod: ModInfo) {
        guard phase == .idle else { return }
        do { try ModInstaller(paths).remove(mod); store.profiles.indices.forEach { i in store.profiles[i].enabled.removeAll { $0 == mod.id } }; reload(); changed() }
        catch { notice = Notice(title: L("Could not remove it"), text: explain(error)) }
    }

    private func explain(_ error: Error) -> String {
        switch error as? ModInstaller.Failure {
        case .unreadableArchive: L("The archive could not be opened; the download may be incomplete.")
        case .noModule: L("It contains no Bannerlord module.")
        case .unsafeArchive: L("The archive tries to write outside its folder. Not installed.")
        case let .officialModule(id): L("It replaces the game's own module (%@). Not installed.", id)
        case .notRemovable: L("This mod cannot be removed here.")
        case nil: error.localizedDescription
        }
    }

    // MARK: Saves

    func comparison(_ save: SaveFile) -> SaveFile.Comparison { save.compare(library: library, enabled: enabled) }
    func useMods(of save: SaveFile) {
        let c = comparison(save), ids = enabled.filter { !c.extra.contains($0) } + c.off
        let name = save.character.isEmpty ? save.title : save.character
        // A profile of its own, so the one in use stays as it is.
        if let existing = store.profiles.first(where: { $0.name == name }) { store.activeID = existing.id } else { store.add(name: name, copying: false) }
        enableOnly(ids); page = .mods
    }
    func backUp() { do { try SaveBackup.make(paths); backups = SaveBackup.all(paths) } catch { notice = Notice(title: L("Backup failed"), text: error.localizedDescription) } }
    func restore(_ file: URL) {
        guard phase == .idle else { notice = Notice(title: L("Quit the game first"), text: L("Saves cannot be restored while the game runs.")); return }
        do { try SaveBackup.restore(file, paths); reload() } catch { notice = Notice(title: L("Restore failed"), text: error.localizedDescription) }
    }

    // MARK: Playing

    /// Before the game's first start: tuned for this Mac, in the language of this app.
    private func prepareFirstStart() {
        guard settings == nil else { return }
        do { try GameSettings.recommended(.balanced, for: mac).prepareFirstStart(paths, mac: mac, language: Bundle.main.preferredLocalizations.first ?? "en") }
        catch { notice = Notice(title: L("The settings could not be saved"), text: error.localizedDescription) }
    }

    /// Straight into this campaign. Not offered when the save needs mods that are off or gone, or comes from an older game.
    func canContinue(_ save: SaveFile) -> Bool { let c = comparison(save); return c.missing.isEmpty && c.off.isEmpty && !c.olderGame && engine.canContinue }
    func launchAnyway() { if let w = waiting { waiting = nil; launch(withMods: w.withMods, save: w.save, steamAsked: true) } }

    func launch(withMods: Bool, save: SaveFile? = nil, steamAsked: Bool = false) {
        guard phase == .idle else { return }
        reload()
        if update != .none { notice = Notice(title: L("Bannerlord has an update"), text: L("Let Steam finish it first. Starting now would mix old and new files."), fix: .downloads); return }
        if withMods, !plan.canLaunch { page = .mods; notice = Notice(title: L("Fix the mod problems first"), text: L("Mods marked in red are missing something.")); return }
        if SteamForMac.isRunning, !steamAsked { waiting = (withMods, save); notice = Notice(title: L("Steam for Mac is open"), text: L("One Steam account cannot stay online in two places. Quit Steam for Mac, then play."), fix: .quitSteamForMac); return }
        do { try SaveBackup.make(paths) } catch { notice = Notice(title: L("Your saves could not be backed up"), text: error.localizedDescription); return }
        prepareFirstStart()
        let stats: Engine.FrameStats = showStats ? .shown : measure && Self.canMeasureQuietly ? .quiet : .off
        let modded = withMods && !active.isEmpty, plan = modded ? self.plan : LoadPlan.make(library: library, enabled: [])
        do {
            crash = nil; sawGame = false; loaded = false; started = Date(); phase = .starting(nil)
            process = try engine.launch(plan: plan, library: library, withMods: modded, save: save, stats: stats, keepSteam: keepSteam)
        } catch { phase = .idle; notice = Notice(title: L("The game did not start"), text: error.localizedDescription, fix: .report) }
    }

    func openSteam(item: String? = nil) { steam { try engine.showSteam(item: item) } }
    func openDownloads() { steam { try engine.showDownloads() } }
    func quitSteam() { steam { try engine.quitSteam() } }
    func verifyGame() { steam { try engine.verifyGame() } }
    private func steam(_ action: () throws -> Process) {
        guard phase == .idle else { notice = Notice(title: L("Quit the game first"), text: L("Steam's window cannot be shown while the game runs.")); return }
        do { _ = try action() } catch { notice = Notice(title: L("Steam did not open"), text: error.localizedDescription) }
    }

    // MARK: Performance and help

    func apply(_ new: GameSettings) {
        guard phase == .idle else { return }
        do {
            if try new.write(paths) { settings = GameSettings.read(paths) }
            else { notice = Notice(title: L("Start the game once first"), text: L("Bannerlord creates its settings file the first time it runs.")) }
        } catch { notice = Notice(title: L("The settings could not be saved"), text: error.localizedDescription) }
    }

    func copyReport() {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        copy(Diagnostics.report(app: Self.version, mac: mac, macOS: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)", freeGB: freeSpace(paths.home),
                                state: SetupState.read(paths), library: library, plan: plan, settings: settings, session: session, crash: crash, paths: paths))
    }

    /// Stops Steam, then moves everything that can be downloaded again to the Trash.
    func removeGame() async -> Bool {
        guard phase == .idle, !setup.isRunning else { return false }
        isRemoving = true; defer { isRemoving = false }
        let e = engine, p = paths
        do { try await Task.detached { try e.stopEverything(); try Removal.run(p) }.value; return true }
        catch { notice = Notice(title: L("The game could not be removed"), text: error.localizedDescription); return false }
    }

    /// Asks once when the app opens, then once a day.
    func watchReleases() async {
        while !Task.isCancelled {
            if lookForReleases { release = await AppRelease.latest(Links.latestRelease, newerThan: Self.version) }
            try? await Task.sleep(for: .seconds(86_400))
        }
    }

    /// Follows the game: started here, or already running when the app opened.
    func watch() async {
        // `open -a BannerlordML --args -play mods` starts the game straight away, `-play mods -save save001` in that campaign.
        if setup.isReady, let how = UserDefaults.standard.string(forKey: "play"), !Engine.isGameRunning() { let name = UserDefaults.standard.string(forKey: "save"); launch(withMods: how != "plain", save: name.flatMap { n in saves.first { $0.title == n } }) }
        var tick = 0
        while !Task.isCancelled {
            let running = await Task.detached { Engine.isGameRunning() }.value
            if running { sawGame = true }
            if let p = process {
                if running, !loaded { loaded = engine.reachedMenu(since: started) || Date().timeIntervalSince(started) > 240 }
                if p.isRunning, engine.lastStep() != .gameEnd { phase = running && loaded ? .running : .starting(engine.lastStep()) }
                else if !running { let code = p.isRunning ? 0 : p.terminationStatus; process = nil; ended(status: code) }
            } else if running { phase = .running; loaded = true }
            else if phase == .running { ended(status: 0) }
            tick += 1
            if tick % 6 == 0, phase == .idle, setup.isReady { await refresh() }   // a Workshop download or an update may have finished
            try? await Task.sleep(for: .seconds(1.5))
        }
    }

    private func ended(status: Int32) {
        phase = .idle; reload()
        defer { sawGame = false }
        if sawGame { let p = paths, scale = settings?.resolutionScale; Task { session = await Task.detached { PlaySession.record(p, resolutionScale: scale) }.value } }
        if !sawGame, let failure = Engine.Failure(rawValue: status) { notice = message(failure); return }
        crash = CrashReport.latest(paths, enabled: active, since: started)
        if loaded { if let v = library.gameVersion?.short { UserDefaults.standard.set(v, forKey: "lastPlayedVersion"); updatedFrom = nil } }
        // Gone before the menu and nothing in the log: a crash below the game's own error handling. Say so instead of going quiet.
        else if crash == nil { notice = Notice(title: L("The game closed before it reached the menu"), text: L("Try once without mods. If it happens again, copy the report and open an issue."), fix: .report) }
        if crash != nil { page = .home }
    }

    private func message(_ f: Engine.Failure) -> Notice {
        switch f {
        case .gameRunning: Notice(title: L("The game is already running"))
        case .blseMissing: Notice(title: L("Mod support is missing"), text: L("Open Help and choose Repair."))
        case .steamOffline: Notice(title: L("Steam did not connect"), text: L("Check your connection. You may also need to sign in again in Steam's window."), fix: .steam)
        case .steamBusy: Notice(title: L("Steam is still downloading"), text: L("Starting the game now would stop the download. Wait until it finishes."), fix: .downloads)
        case .updateWaiting: Notice(title: L("Bannerlord has an update"), text: L("Let Steam finish it first. Starting now would mix old and new files."), fix: .downloads)
        case .notSetUp: Notice(title: L("The game environment is incomplete"), text: L("Open Help and choose Repair."))
        case .unknown: Notice(title: L("The game did not start"), text: L("Copy the report and open an issue, so it can be fixed."), fix: .report)
        }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}
