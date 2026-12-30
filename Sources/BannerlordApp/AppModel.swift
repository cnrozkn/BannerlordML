import SwiftUI
import UniformTypeIdentifiers
import BannerlordKit

@MainActor @Observable
final class AppModel {
    enum Phase: Equatable { case idle, starting(Engine.Step?), running }
    enum Page: String, Hashable, CaseIterable { case home, mods, find, saves, performance, help, settings }
    enum Fix { case steam, quitSteamForMac, downloads, update, report, standard, nexus }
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
    var advice: Advice? { Advice.make(session, now: settings) }
    var lookForReleases = UserDefaults.standard.object(forKey: "lookForReleases") as? Bool ?? true { didSet { UserDefaults.standard.set(lookForReleases, forKey: "lookForReleases"); if !lookForReleases { release = nil } } }
    private(set) var release: AppRelease?
    /// Putting that version in place of this one. Nil in `updater`: this copy cannot do it, so there is only the page on GitHub.
    enum AppChange: Equatable { case none, working, failed(AppUpdate.Failure) }
    private(set) var appChange = AppChange.none
    @ObservationIgnored private lazy var updater = AppUpdate()
    var canUpdateApp: Bool { release?.file != nil && updater != nil }
    var mayUpdateApp: Bool { phase == .idle && !setup.isRunning && hunt == nil && !isRemoving }
    /// The first run of a newer version.
    static let isFresh: Bool = {
        let before = UserDefaults.standard.string(forKey: "lastVersion"); UserDefaults.standard.set(version, forKey: "lastVersion")
        return before.map { AppRelease.isNewer(version, than: $0) } ?? false
    }()
    private(set) var cheats: Bool?
    private(set) var isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
    @ObservationIgnored private var bannerColors: [Int: UInt32] = [:]
    /// Where mods installed by hand came from, which of them have a newer file, and which downloads are on their way.
    private(set) var links: [String: NexusLink] = [:]
    private(set) var modUpdates: [String: Nexus.File] = [:]
    private(set) var awaited: [Int: (name: String, since: Date)] = [:]
    var watchNexus = UserDefaults.standard.object(forKey: "watchNexus") as? Bool ?? true { didSet { UserDefaults.standard.set(watchNexus, forKey: "watchNexus"); if !watchNexus { modUpdates = [:] } else { Task { await lookForModUpdates() } } } }
    /// Where the browser saves files.
    var downloadsFolder = UserDefaults.standard.string(forKey: "downloadsFolder").map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0] { didSet { UserDefaults.standard.set(downloadsFolder.path, forKey: "downloadsFolder") } }
    let nexus = Nexus(appVersion: AppModel.version), workshop = Workshop(appVersion: AppModel.version), desk = NexusDesk()
    /// What the Find page shows. Other pages send people there with a search of their own.
    var findSite = UserDefaults.standard.string(forKey: "startSite").flatMap(ModSite.init) ?? .workshop
    var findText = UserDefaults.standard.string(forKey: "startSearch") ?? ""
    /// Workshop mods on their way in or out, by their number there.
    private(set) var changing: [String: Engine.WorkshopChange] = [:]
    /// Names of the mods that came along because this one needs them.
    private(set) var cameAlong: [String: [String]] = [:]
    /// Versions that worked, and which mods are not what they were then.
    private(set) var history = ModHistory()
    private(set) var updated: [String: ModHistory.Kept] = [:]
    private(set) var journal = Journal()
    /// Waits for a yes: there are saves that use this mod.
    struct Leaving: Identifiable { var mod: ModInfo, saves: [SaveFile]; var id: String { mod.id } }
    var leaving: Leaving?
    @ObservationIgnored private var lastChange: Task<Void, Never>?
    @ObservationIgnored private var resting: Task<Void, Never>?
    @ObservationIgnored private var asking = 0
    private var arrivals: [Arrival] = []
    @ObservationIgnored private var arrivalsMoved = Date()
    @ObservationIgnored private var arrivalsSize = 0
    /// Steam was started for the Workshop only, so it closes again afterwards.
    @ObservationIgnored private var steamIsOurs = false
    @ObservationIgnored private var downloads: Task<Void, Never>?
    /// The search for a crashing mod, while it runs and until its answer is put away.
    struct Hunt: Equatable { var expected: Int; var start = 0; var testing = 0; var outcome: CrashHunt.Outcome?; var failure: String? }
    private(set) var hunt: Hunt?
    @ObservationIgnored private var hunting: Task<Void, Never>?
    private(set) var isRemoving = false
    /// Has MetalFX double the picture on a Retina display.
    var sharpen: Bool { get { sharpenChoice ?? mac.canSharpenEasily } set { sharpenChoice = newValue; UserDefaults.standard.set(newValue, forKey: "sharpen") } }
    private var sharpenChoice = UserDefaults.standard.object(forKey: "sharpen") as? Bool      // nil until somebody chooses: the display may be another one next time
    /// `-pixelScale 2`: as on a Retina display.
    private static var pixelScale: Double { let test = UserDefaults.standard.double(forKey: "pixelScale"); return test > 0 ? test : Double(NSScreen.screens.first?.backingScaleFactor ?? 1) }
    var skipIntro = UserDefaults.standard.object(forKey: "skipIntro") as? Bool ?? true { didSet { UserDefaults.standard.set(skipIntro, forKey: "skipIntro") } }
    /// Runs the game on its own .NET instead of Wine Mono, except with the mods it crashed with at startup.
    var fastEngine = UserDefaults.standard.object(forKey: "fastEngine") as? Bool ?? true { didSet { UserDefaults.standard.set(fastEngine, forKey: "fastEngine"); detours = [] } }
    /// Only for this version of the app: the next one may have fixed what went wrong.
    private var detours = UserDefaults.standard.string(forKey: "detoursFrom") == AppModel.version ? UserDefaults.standard.stringArray(forKey: "detours") ?? [] : [] {
        didSet { UserDefaults.standard.set(detours, forKey: "detours"); UserDefaults.standard.set(Self.version, forKey: "detoursFrom") }
    }
    /// The start under way or the last one. When the fast engine crashes before the menu there is a second try on the standard one:
    /// with the same mods and the same save, whatever has been clicked since.
    private struct Attempt {
        var withMods: Bool, save: SaveFile?, enabled: [String], mods: [ModInfo], runtime: Engine.Runtime
        /// Set on a second try. `remembers`: these mods go straight to the standard engine if it gets them to the menu.
        var second: (after: CrashReport?, remembers: Bool)?
    }
    private var attempt: Attempt?
    var keepSteam = UserDefaults.standard.bool(forKey: "keepSteam") { didSet { UserDefaults.standard.set(keepSteam, forKey: "keepSteam") } }
    private(set) var update = GameUpdate.none
    private(set) var holdsUpdates = false
    /// Somebody pressed Update, and Steam is at it.
    private(set) var isUpdating = false
    private(set) var settings: GameSettings?
    /// Set when the game's version changed since the last launch from here.
    private(set) var updatedFrom: String?

    let setup: SetupModel
    let translator: Translator
    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var sawGame = false
    /// The main menu was really there.
    @ObservationIgnored private var sawMenu = false
    @ObservationIgnored private var looks = (all: 0, short: 0)
    @ObservationIgnored private var started = Date.distantPast
    @ObservationIgnored private var loaded = false
    @ObservationIgnored private var waiting: (withMods: Bool, save: SaveFile?)?
    static let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"

    init() {
        let script = Bundle.main.url(forResource: "engine", withExtension: "sh")
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appending(path: "Resources/engine.sh")
        engine = Engine(paths: paths, script: script)
        translator = Translator(paths)
        setup = SetupModel(paths: paths, engine: engine, script: script.deletingLastPathComponent().appending(path: "setup.sh"))
        store = ProfileStore.load(paths, defaultName: L("Main campaign")); links = NexusLink.load(paths)
        let screen = NSScreen.screens.first   // the one with the menu bar: the game opens there
        mac = .current(displayWidth: Int(screen?.frame.width ?? 1440), displayHeight: Int(screen?.frame.height ?? 900), refreshRate: screen?.maximumFramesPerSecond ?? 60,
                       pixelScale: Self.pixelScale)
        arrivals = (try? Data(contentsOf: arrivalsFile)).flatMap { try? JSONDecoder().decode([Arrival].self, from: $0) } ?? []; for a in arrivals { changing[a.item] = .add }
        translator.isBusy = { [weak self] in self?.phase != .idle }
        reload()
        let p = paths, used = settings
        Task { let s = await Task.detached { Engine.isGameRunning() ? PlaySession.last(p) : PlaySession.current(p, settings: used) }.value; session = s }
        setup.finished = { [weak self] in
            guard let self else { return }
            store = ProfileStore.load(paths, defaultName: L("Main campaign")); page = .home; prepareFirstStart(); reload(); steamIsOurs = true; restSoon()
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
    func issues(_ mod: ModInfo) -> [ModIssue] { (plan.issues[mod.id] ?? []).filter { ($0 != .duplicate || !history.holds(mod)) && ($0 != .crashesOnMac || runtime(for: active) == .mono) } }
    func name(_ id: String) -> String { library.mod(id)?.name ?? id }
    var blockers: Int { plan.issues.values.filter { $0.contains(where: \.blocksLaunch) }.count }

    func reload() { apply(Self.scan(paths)) }

    /// The same work off the main thread, for the regular check: thousands of mod files on a slow disk would stall the window.
    func refresh() async { let p = paths; apply(await Task.detached { Self.scan(p) }.value) }

    private struct Scan: Sendable { var library: Library, saves: [SaveFile], backups: [SaveBackup], update: GameUpdate, holdsUpdates: Bool, settings: GameSettings?, history: ModHistory, updated: [String: ModHistory.Kept], journal: Journal }
    nonisolated private static func scan(_ p: Paths) -> Scan {
        let library = Library.scan(p), saves = SaveFile.all(p), history = ModHistory.load(p)
        return Scan(library: library, saves: saves, backups: SaveBackup.all(p), update: GameUpdate.read(p), holdsUpdates: GameUpdate.isHeld(p), settings: GameSettings.read(p), history: history, updated: history.changes(in: library), journal: note(saves, p))
    }
    nonisolated private static func note(_ saves: [SaveFile], _ p: Paths) -> Journal { var j = Journal.load(p); if j.note(saves) { try? j.save(p) }; return j }
    private func apply(_ s: Scan) {
        library = s.library; saves = s.saves; backups = s.backups; update = s.update; holdsUpdates = s.holdsUpdates; settings = s.settings; history = s.history; updated = s.updated; journal = s.journal
        if bannerColors.isEmpty { bannerColors = BannerColors.read(paths) }
        cheats = GameSettings.cheats(paths); isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        plan = LoadPlan.make(library: library, enabled: enabled)
        let known = UserDefaults.standard.string(forKey: "lastPlayedVersion"), now = library.gameVersion?.short
        updatedFrom = known != nil && now != nil && known != now ? known : nil
        settleArrivals(); translator.look(active, library)
    }
    /// Enabled mods whose authors have not named the running version. Only interesting right after an update.
    var toWatch: [ModInfo] { updatedFrom == nil ? [] : library.gameVersion.map { LoadPlan.unconfirmed(active, game: $0) } ?? [] }
    private func changed() {
        plan = LoadPlan.make(library: library, enabled: enabled); translator.look(active, library)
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

    // MARK: The Steam Workshop

    func find(_ site: ModSite, _ text: String = "") { findSite = site; findText = text; page = .find }

    /// A mod Steam was asked for and has not brought yet. Kept on disk: large ones take hours, and the app may be closed meanwhile.
    struct Arrival: Codable, Sendable { var item: String, name: String, wanted: [String], profile: UUID }
    private var arrivalsFile: URL { paths.home.appending(path: "arriving.json") }
    private func saveArrivals() { try? JSONEncoder().encode(arrivals).write(to: arrivalsFile, options: .atomic) }

    func subscribe(_ item: String, name: String, size: Int = 0) {
        let free = freeSpace(paths.home)
        guard size / 1_000_000_000 + 2 < free else { notice = Notice(title: L("Not enough free space"), text: L("%1$@ needs %2$@, and this disk has %3$lld GB.", name, Int64(size).formatted(.byteCount(style: .file)), free)); return }
        change(item, .add, name: name, profile: store.activeID)
    }
    func unsubscribe(_ mod: ModInfo, sure: Bool = false) {
        guard case let .workshop(item) = mod.source, sure || mayLeave(mod) else { return }
        change(item, .remove, name: mod.name, profile: store.activeID, mod: mod)
    }
    /// Not wanted after all, or it never came.
    func stopAdding(_ item: String, name: String) {
        guard changing[item] == .add else { return }
        arrivals.removeAll { $0.item == item }; saveArrivals(); changing[item] = nil
        change(item, .remove, name: name, profile: store.activeID)
    }

    /// One question to Steam at a time.
    private func change(_ item: String, _ what: Engine.WorkshopChange, name: String, profile: UUID, mod: ModInfo? = nil) {
        guard phase == .idle else { notice = Notice(title: L("Quit the game first"), text: L("Mods cannot be installed while the game runs.")); return }
        guard changing[item] == nil else { return }
        changing[item] = what; resting?.cancel(); asking += 1; let before = lastChange, e = engine
        lastChange = Task {
            await before?.value; defer { asking -= 1; restSoon() }
            guard changing[item] == what else { return }
            do {
                if await Task.detached(operation: { e.isSteamUnseen() }).value { steamIsOurs = true }
                if what == .add {
                    // Not worth failing for: the mod list names whatever is still missing.
                    let needs = (try? await missingNeeds(item)) ?? []; guard changing[item] == what else { return }
                    cameAlong[item] = needs.isEmpty ? nil : needs.map(\.title)
                    arrivals.removeAll { $0.item == item }; arrivals.append(Arrival(item: item, name: name, wanted: [item] + needs.map(\.id), profile: profile)); saveArrivals()
                    for n in needs { try await e.workshop(.add, n.id) }
                    try await e.workshop(.add, item); arrivalsMoved = Date(); await refresh()
                } else {
                    try await e.workshop(.remove, item)
                    Task { await removed(mod); changing[item] = nil }
                }
            } catch {
                if what == .add, error as? Engine.Failure != .steamOffline { arrivals.removeAll { $0.item == item }; saveArrivals() }      // without a connection it waits for the next time
                changing[item] = nil
                if let f = error as? Engine.Failure, f != .unknown { if f == .steamOffline { steamIsOurs = false }; notice = message(f) }      // its sign-in may be on the screen
                else { notice = Notice(title: L("Steam did not make the change"), text: L("Check your connection, then try again.")) }
            }
        }
    }
    /// What this mod needs and is not here yet. Steam's page asks about these too; without them the mod would only complain.
    private func missingNeeds(_ item: String) async throws -> [Workshop.Mod] {
        let needs = try await engine.workshopNeeds(item).filter { n in !library.mods.contains { $0.source == .workshop(n) } }; if needs.isEmpty { return [] }
        return try await workshop.details(needs).filter { n in !library.mods.contains { SaveFile.key($0.name) == SaveFile.key(n.title) } }
    }
    private func removed(_ mod: ModInfo?) async {
        guard let mod else { return }
        store.profiles.indices.forEach { i in store.profiles[i].enabled.removeAll { $0 == mod.id } }; changed()
        for _ in 0..<40 where FileManager.default.fileExists(atPath: mod.folder.path) { try? await Task.sleep(for: .seconds(1.5)) }
        let p = paths; await Task.detached { var h = ModHistory.load(p); try? h.drop(mod.id, p) }.value; await refresh()
    }

    /// Turns on what has arrived, in the profile it was added from.
    private func settleArrivals() {
        func isHere(_ w: String) -> Bool { library.mods.contains { $0.source == .workshop(w) } || library.shadowed.contains { $0.source == .workshop(w) } }
        let here = arrivals.filter { $0.wanted.allSatisfy(isHere) }; guard !here.isEmpty else { return }
        for a in here {
            let i = store.profiles.firstIndex { $0.id == a.profile } ?? store.profiles.firstIndex { $0.id == store.activeID } ?? 0
            for mod in library.mods where a.wanted.contains(where: { mod.source == .workshop($0) }) {
                for id in LoadPlan.withRequirements(mod.id, library: library) where !store.profiles[i].enabled.contains(id) { store.profiles[i].enabled.append(id) }
            }
            if changing[a.item] == .add { changing[a.item] = nil }
        }
        arrivals.removeAll { a in here.contains { $0.item == a.item } }; saveArrivals(); changed(); restSoon()
    }
    /// Asks Steam once more: it was closed in the middle, or this app was.
    private func resumeArrivals() { guard Reach.isThere else { return }; for a in arrivals { changing[a.item] = nil; change(a.item, .add, name: a.name, profile: a.profile) } }
    /// Steam says nothing when it gives up. Ten minutes without a single new byte are enough.
    private func watchArrivals() async {
        guard !arrivals.isEmpty, asking == 0 else { return }
        let p = paths, size = await Task.detached { ModHistory.size(p.steamApps.appending(path: "workshop/downloads")) }.value
        if size != arrivalsSize { arrivalsSize = size; arrivalsMoved = Date() }
        guard Date().timeIntervalSince(arrivalsMoved) > 600 else { return }
        notice = Notice(title: L("Not arrived: %@", arrivals.map(\.name).joined(separator: ", ")), text: L("Steam stopped downloading. Check your connection and free space, then add it again."))
        for a in arrivals { changing[a.item] = nil }; arrivals = []; saveArrivals(); restSoon()
    }

    /// Out of sight Steam would sit in memory and on the battery for nothing. Closed a minute after the last change, once it has nothing left to do.
    private func restSoon() {
        resting?.cancel(); guard steamIsOurs, !keepSteam else { return }
        resting = Task {
            while steamIsOurs {
                do { try await Task.sleep(for: .seconds(60)) } catch { return }
                if asking > 0 || !changing.isEmpty || phase != .idle || isUpdating || setup.isRunning { continue }
                if await engine.rest() { steamIsOurs = false }
            }
        }
    }
    /// The app is quitting. What Steam has not brought yet goes on the next time.
    func closeOurSteam() { if steamIsOurs, phase == .idle, !keepSteam, !setup.isRunning { _ = try? engine.quitSteam() } }

    // MARK: Going back

    /// False when saves use this mod; then the main window asks first.
    private func mayLeave(_ mod: ModInfo) -> Bool {
        let used = saves.filter { $0.uses(mod) && !$0.isOlder(than: library.gameVersion) }; if used.isEmpty { return true }
        leaving = Leaving(mod: mod, saves: used); return false
    }
    func leave(_ l: Leaving) { if l.mod.source == .manual { remove(l.mod, sure: true) } else { unsubscribe(l.mod, sure: true) } }

    func goBack(_ mod: ModInfo) {
        guard phase == .idle, let old = history.earlier(than: mod) else { return }
        do { try history.goBack(mod.id, to: old, paths); reload(); if crash?.culprit == mod.id { crash = nil } } catch { notice = Notice(title: L("The earlier version could not be put back"), text: error.localizedDescription) }
    }
    func useSteams(_ mod: ModInfo) { guard phase == .idle else { return }; try? history.release(mod.id, paths); reload() }
    /// Steam's own version of a mod that is held back.
    func steams(_ mod: ModInfo) -> String? { library.shadowed.first { $0.id == mod.id }?.version }

    // MARK: Nexus Mods

    /// Opens the mod's files in the browser and waits for the download to appear. Nexus asks people to download on its own site.
    func getFromNexus(_ mod: Int, name: String) {
        NSWorkspace.shared.open(Nexus.filesPage(mod)); awaited[mod] = (name, Date().addingTimeInterval(-2)); watchDownloads()
    }
    func stopWaiting(_ mod: Int) { awaited[mod] = nil }
    func isInstalled(_ mod: Nexus.Mod) -> Bool { library.mods.contains { nexusID($0) == mod.modId || SaveFile.key($0.name) == SaveFile.key(mod.name) } }
    func nexusID(_ mod: ModInfo) -> Int? { links[mod.id]?.mod ?? Nexus.modID(page: mod.url) }
    func updateFromNexus(_ mod: ModInfo) { if let id = nexusID(mod) { getFromNexus(id, name: mod.name) } }

    private func watchDownloads() {
        guard downloads == nil else { return }; let folder = downloadsFolder
        downloads = Task {
            defer { downloads = nil }
            var sizes: [URL: Int] = [:]
            while !awaited.isEmpty, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1.5))
                for (mod, wait) in awaited {
                    if Date().timeIntervalSince(wait.since) > 3600 { awaited[mod] = nil; continue }
                    let found: URL?
                    do { found = try await Task.detached { try Nexus.arrival(of: mod, in: folder, since: wait.since) }.value }
                    catch { awaited = [:]; notice = Notice(title: L("The Downloads folder could not be read"), text: L("Drop the downloaded file on this window instead. You can allow access in System Settings, under Privacy & Security.")); return }
                    guard let file = found, let size = (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { continue }
                    guard sizes[file] == size else { sizes[file] = size; continue }        // still growing, or just seen
                    guard phase == .idle, installing == nil else { continue }               // after the game, or after the mod before it
                    awaited[mod] = nil; install([file])
                }
            }
        }
    }

    /// Notes which Nexus file these came from: by its fingerprint, else by the number in its name.
    private func remember(_ file: URL, _ mods: [ModInfo]) async {
        var link = Nexus.modID(fileName: file.lastPathComponent).map { NexusLink(mod: $0) }
        if watchNexus, !file.hasDirectoryPath, let md5 = await Task.detached(operation: { try? Nexus.md5(file) }).value, let known = try? await nexus.recognize(md5: md5), let id = known.modId { link = NexusLink(mod: id, file: known.fileId, date: known.date) }
        for m in mods { links[m.id] = link }; try? NexusLink.save(links, paths)
    }

    /// Only for mods installed by hand: Steam updates its own.
    func lookForModUpdates() async {
        guard watchNexus, setup.isReady else { return }
        let mine = library.mods.filter { $0.source == .manual && !$0.isLibrary && !history.holds($0) }.compactMap { m in nexusID(m).map { (m, links[m.id] ?? NexusLink(mod: $0)) } }
        guard !mine.isEmpty, let files = try? await nexus.files(of: mine.map(\.1.mod)) else { if mine.isEmpty { modUpdates = [:] }; return }
        modUpdates = mine.reduce(into: [:]) { all, m in if let list = files[m.1.mod], let new = Nexus.newer(than: m.1, version: m.0.version, in: list) { all[m.0.id] = new } }
    }

    // MARK: Banners

    /// The profile's banner, in the colours the clan really has. A profile named after a character belongs to that campaign.
    func banner(_ p: Profile) -> Banner { p.banner.followsClan ? p.banner.flying(saves.first { $0.character == p.name } ?? saves.first { !comparison($0).olderGame } ?? saves.first, bannerColors) : p.banner }
    func banner(of save: SaveFile) -> Banner { Banner(field: .black, charge: .chevron).flying(save, bannerColors) }

    // MARK: Shared lists

    func shareList() {
        let list = SharedList(name: store.active.name, library: library, order: plan.order, links: links), panel = NSSavePanel()
        panel.nameFieldStringValue = store.active.name.replacingOccurrences(of: "/", with: "-") + "." + SharedList.fileExtension
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try list.data().write(to: url, options: .atomic) } catch { notice = Notice(title: L("The mod list could not be saved"), text: error.localizedDescription) }
    }
    func copyList() { copy(SharedList(name: store.active.name, library: library, order: plan.order, links: links).text) }
    func openList() {
        let panel = NSOpenPanel(); panel.allowedContentTypes = UTType(filenameExtension: SharedList.fileExtension).map { [$0] } ?? []
        if panel.runModal() == .OK, let url = panel.url { openList(url) }
    }
    /// Becomes a profile of its own. Mods that are not installed wait there with a link to get them.
    func openList(_ url: URL) {
        guard let data = try? Data(contentsOf: url), let list = SharedList.read(data) else { notice = Notice(title: L("This is not a mod list"), text: L("The file is damaged, or was made for something else.")); return }
        store.add(name: list.name.isEmpty ? url.deletingPathExtension().lastPathComponent : list.name, copying: false)
        store.active.wanted = list.missing(in: library); page = .mods
        enableOnly(list.mods.map(\.id).filter { id in library.mods.contains { $0.id == id } } + ModInfo.libraries.filter { id in library.mods.contains { $0.id == id } })   // with what they need
        store.active.enabled += store.active.wanted.map(\.id); changed()
        let n = store.active.wanted.count
        if n > 0 { notice = Notice(title: L("Mods still to get: %lld", n), text: L("They are in the list, each with a button to get it. A mod turns on by itself once it is installed.")) }
    }
    func wanted(_ id: String) -> SharedList.Item? { store.active.wanted.first { $0.id == id } }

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

    @discardableResult func install(_ dropped: [URL]) -> Task<Void, Never>? {
        let lists = dropped.filter { $0.pathExtension.lowercased() == SharedList.fileExtension }, files = dropped.filter { !lists.contains($0) }
        lists.forEach(openList); guard !files.isEmpty else { return nil }
        guard phase == .idle, installing == nil else { notice = Notice(title: L("Quit the game first"), text: L("Mods cannot be installed while the game runs.")); return nil }
        return Task {
            var done: [String] = [], failed: [String] = []
            for file in files {
                installing = file.lastPathComponent
                do {
                    let p = paths, items = try await Task.detached { try ModInstaller(p).install(file) }.value
                    await refresh()
                    for item in items { set(item.mod, on: true); done.append(item.replaced ? L("%@ (updated)", item.mod.name) : item.mod.name) }
                    await remember(file, items.map(\.mod))
                } catch { failed.append("\(file.lastPathComponent): \(explain(error))") }
            }
            installing = nil
            await lookForModUpdates()
            if !failed.isEmpty { notice = Notice(title: L("Some files were not installed"), text: failed.joined(separator: "\n")) }
            else if !done.isEmpty { notice = Notice(title: L("Installed and turned on"), text: done.joined(separator: "\n")) }
        }
    }
    private(set) var installing: String?

    func remove(_ mod: ModInfo, sure: Bool = false) {
        guard phase == .idle, sure || mayLeave(mod) else { return }
        do { try ModInstaller(paths).remove(mod); store.profiles.indices.forEach { i in store.profiles[i].enabled.removeAll { $0 == mod.id } }; links[mod.id] = nil; modUpdates[mod.id] = nil; if history.held[mod.id] != nil { try history.drop(mod.id, paths) }; try? NexusLink.save(links, paths); reload(); changed() }
        catch { notice = Notice(title: L("Could not remove it"), text: explain(error)) }
    }

    private func explain(_ error: Error) -> String {
        switch error as? ModInstaller.Failure {
        case .unreadableArchive: L("The archive could not be opened. The download may be incomplete. If it is not, unpack it with another app and drop the folder on this window.")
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

    private func runtime(for mods: [ModInfo]) -> Engine.Runtime { fastEngine && engine.canUseOwnRuntime(library, modded: !mods.isEmpty) && !detours.contains(Engine.fingerprint(mods, game: library.gameVersion)) ? .own : .mono }
    var canUseFastEngine: Bool { engine.canUseOwnRuntime(library, modded: !active.isEmpty) }
    var usesFastEngine: Bool { runtime(for: active) == .own }
    /// The game crashed at startup on the fast engine with the mods that are on, so they get the standard one.
    var isDetoured: Bool { fastEngine && canUseFastEngine && runtime(for: active) == .mono }
    func forgetDetours() { detours = [] }
    var isSecondTry: Bool { attempt?.second != nil }
    /// A crash while playing on the fast engine. It may be the engine's fault, so the other one is worth a try. Only this once.
    var canTryStandard: Bool { crash != nil && attempt?.runtime == .own && phase == .idle }
    func tryStandard() { if let a = attempt { secondTry(a, after: crash, remembers: false) } }
    @discardableResult private func secondTry(_ a: Attempt, after: CrashReport?, remembers: Bool) -> Bool { var again = a; again.runtime = .mono; again.second = (after, remembers); return start(again) }

    func launch(withMods: Bool, save: SaveFile? = nil, steamAsked: Bool = false) {
        guard phase == .idle else { return }
        reload()
        start(Attempt(withMods: withMods, save: save, enabled: enabled, mods: [], runtime: .mono), steamAsked: steamAsked)
    }
    /// Without the internet a waiting update cannot begin, so it is no reason not to play.
    private var updateInTheWay: Bool { (isUpdating || update.isUnderWay) && (Reach.isThere || !GameUpdate.hasNotBegun(paths)) }

    /// False when it does not even begin; the notice says why.
    @discardableResult private func start(_ wanted: Attempt, steamAsked: Bool = true) -> Bool {
        guard phase == .idle else { return false }
        var a = wanted; let plan = LoadPlan.make(library: library, enabled: a.withMods ? a.enabled : [])
        if updateInTheWay { notice = message(.updateWaiting); return false }
        if asking > 0 { notice = message(.steamBusy); return false }
        if a.withMods, !plan.canLaunch { page = .mods; notice = Notice(title: L("Fix the mod problems first"), text: L("Mods marked in red are missing something.")); return false }
        if SteamForMac.isRunning, !steamAsked { waiting = (a.withMods, a.save); notice = Notice(title: L("Steam for Mac is open"), text: L("One Steam account cannot stay online in two places. Quit Steam for Mac, then play."), fix: .quitSteamForMac); return false }
        do { try SaveBackup.make(paths) } catch { notice = Notice(title: L("Your saves could not be backed up"), text: error.localizedDescription); return false }
        prepareFirstStart()
        let stats: Engine.FrameStats = showStats ? .shown : measure && Self.canMeasureQuietly ? .quiet : .off
        a.mods = plan.order.compactMap { id in library.mods.first { $0.id == id } }; if a.second == nil { a.runtime = runtime(for: a.mods) }
        do {
            process = try engine.launch(plan: plan, library: library, withMods: !a.mods.isEmpty, save: a.save, stats: stats, keepSteam: keepSteam, skipIntro: skipIntro, runtime: a.runtime, texts: a.runtime == .own && !a.mods.isEmpty ? translator.export(a.mods, library) : nil,
                                        pace: GameSettings.pace(cap: GameSettings.read(paths)?.frameCap ?? 60, refreshRate: NSScreen.screens.first?.maximumFramesPerSecond ?? 60),
                                        sharpen: sharpen && Self.pixelScale > 1)
            crash = nil; sawGame = false; loaded = false; sawMenu = false; started = Date(); phase = .starting(nil); attempt = a; return true
        } catch { notice = Notice(title: L("The game did not start"), text: error.localizedDescription, fix: .report); return false }
    }

    func openSteam() { steam { try engine.showSteam() } }
    func openWorkshop() { steam { try engine.showWorkshop() } }
    func openDownloads() { steam { try engine.showDownloads() } }

    /// Out of sight, like the first download. Steam's window only comes up when nothing happens for two minutes.
    func updateGame() {
        guard phase == .idle, !isUpdating, !setup.isRunning else { return }
        do { _ = try engine.updateGame() } catch { notice = Notice(title: L("Steam did not open"), text: error.localizedDescription); return }
        isUpdating = true; steamIsOurs = true; let held = holdsUpdates
        Task {
            defer { isUpdating = false }
            let begun = Date(); var moved = Date(), last = update
            while phase == .idle {
                try? await Task.sleep(for: .seconds(2)); await refresh(); SteamWindow.hide(paths)
                if update != last { last = update; moved = Date() }
                if case let .running(p) = update, p != nil { moved = max(moved, SteamDownload.read(paths)?.lastSign ?? moved) }
                if update == .none, Date().timeIntervalSince(begun) > 12 {       // it takes Steam a moment to sign in and look
                    isUpdating = false
                    if held { holdUpdates(true) } else { restSoon() }      // this update was wanted, the next one is not
                    return
                }
                if Date().timeIntervalSince(begun) > 25, let bytes = SteamDownload.roomNeeded(paths) {
                    notice = Notice(title: L("Not enough space for the update"), text: notEmptyEnough(gigabytes(bytes, up: true), gigabytes(emptySpace(paths.home)))); return
                }
                if Date().timeIntervalSince(moved) > 120 { notice = Notice(title: L("The update does not start"), text: L("Check your connection and free space, and see what Steam says about it."), fix: .downloads); return }
            }
        }
    }
    /// A new version can break mods and campaigns. Held, it waits until somebody asks for it.
    func holdUpdates(_ on: Bool) {
        guard phase == .idle, !isUpdating, !setup.isRunning, changing.isEmpty else { return }
        holdsUpdates = on; steamIsOurs = false; let e = engine
        Task { do { try await e.holdUpdates(on) } catch { notice = Notice(title: L("Steam did not make the change"), text: L("Quit Steam, then try again.")) }; await refresh() }
    }
    func quitSteam() { steam { try engine.quitSteam() } }
    func verifyGame() { steam { try engine.verifyGame() } }
    private func steam(_ action: () throws -> Process) {
        guard phase == .idle else { notice = Notice(title: L("Quit the game first"), text: L("Steam's window cannot be shown while the game runs.")); return }
        steamIsOurs = false      // from now on somebody is using it
        do { _ = try action() } catch { notice = Notice(title: L("Steam did not open"), text: error.localizedDescription) }
    }

    // MARK: The search for a crashing mod

    func findCrashingMod() {
        guard phase == .idle, hunt == nil else { return }
        if updateInTheWay { notice = message(.updateWaiting); return }
        if SteamForMac.isRunning { notice = Notice(title: L("Steam for Mac is open"), text: L("One Steam account cannot stay online in two places. Quit Steam for Mac, then try again.")); return }
        let suspects = CrashHunt.suspects(plan: plan, library: library), libraries = plan.order.filter(ModInfo.libraries.contains)
        phase = .starting(nil); crash = nil; attempt = nil; hunt = Hunt(expected: CrashHunt.expectedStarts(suspects.count))
        hunting = Task {
            do { let outcome = try await CrashHunt.run(suspects) { try await self.startsToMenu(libraries + $0, suspects: $0.count) }; hunt?.outcome = outcome }
            catch let f as Engine.Failure { hunt?.failure = message(f).title }
            catch is CancellationError { hunt = nil }
            catch { hunt?.failure = error.localizedDescription }
            process = nil; phase = .idle; hunting = nil
            // Stopped in the middle, the game is still closing, and Steam cannot go before it. Detached: this task is cancelled and may not sleep.
            await Task.detached { for _ in 0..<40 where Engine.isGameRunning() { try? await Task.sleep(for: .milliseconds(500)) } }.value
            if !keepSteam, phase == .idle { _ = try? engine.quitSteam() }
        }
    }
    func stopHunt() { hunting?.cancel(); if hunting == nil { hunt = nil } }

    /// True once the main menu is there, false when the game crashes or never gets that far. On both engines: a mod only one of them
    /// has trouble with does not stop anybody from playing.
    private func startsToMenu(_ ids: [String], suspects: Int) async throws -> Bool {
        hunt?.start += 1; hunt?.testing = suspects
        let mods = library.mods.filter { ids.contains($0.id) }, first = runtime(for: mods)
        if try await reachesMenu(ids, mods, first) { return true }
        return first == .own ? try await reachesMenu(ids, mods, .mono) : false
    }
    private func reachesMenu(_ ids: [String], _ mods: [ModInfo], _ runtime: Engine.Runtime) async throws -> Bool {
        let e = engine, p = paths, begun = Date()
        let run = try engine.launch(plan: LoadPlan.make(library: library, enabled: ids), library: library, withMods: true, stats: .off, keepSteam: true, runtime: runtime)
        defer { _ = try? e.closeGame() }
        var fine: Bool?
        while fine == nil {
            try await Task.sleep(for: .seconds(1))
            let (menu, crashed) = await Task.detached { (e.reachedMenu(since: begun), CrashReport.latest(p, enabled: mods, since: begun) != nil) }.value
            if crashed { fine = false } else if menu { try await Task.sleep(for: .seconds(3)); fine = await Task.detached { CrashReport.latest(p, enabled: mods, since: begun) == nil }.value }
            else if !run.isRunning { if let f = Engine.Failure(rawValue: run.terminationStatus) { throw f }; fine = false }
            else if Date().timeIntervalSince(begun) > 240 { fine = false }
        }
        _ = try? e.closeGame()
        for _ in 0..<40 { if await Task.detached(operation: { !Engine.isGameRunning() }).value, !run.isRunning { break }; try await Task.sleep(for: .milliseconds(500)) }   // the next start needs an empty stage
        return fine!
    }

    // MARK: Performance and help

    func setCheats(_ on: Bool) { guard phase == .idle else { return }; do { try GameSettings.setCheats(on, paths); cheats = GameSettings.cheats(paths) } catch { notice = Notice(title: L("The settings could not be saved"), text: error.localizedDescription) } }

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
            if lookForReleases, let answer = try? await AppRelease.look(Links.latestRelease, newerThan: Self.version) { release = answer }
            if UserDefaults.standard.bool(forKey: "updateApp") { updateApp() }       // `-updateApp YES`, `-checkForUpdates YES`
            if UserDefaults.standard.bool(forKey: "checkForUpdates") { await checkForRelease() }
            await lookForModUpdates()
            try? await Task.sleep(for: .seconds(86_400))
        }
    }
    /// From the menu, so it always has an answer.
    func checkForRelease() async {
        do {
            release = try await AppRelease.look(Links.latestRelease, newerThan: Self.version); if appChange != .working { appChange = .none }
            if release != nil { page = .home } else { notice = Notice(title: L("BannerlordML is up to date"), text: L("Version %@ is the newest one.", Self.version)) }
        } catch { notice = Notice(title: L("GitHub did not answer"), text: L("Check your connection, then try again.")) }
    }
    /// Gets the new version, puts it here and opens it. A game or a setup that began in the meantime comes first.
    func updateApp() {
        guard let release, let updater, appChange != .working, mayUpdateApp else { return }
        appChange = .working
        Task {
            do {
                let new = try await updater.fetch(release)
                guard mayUpdateApp else { updater.drop(new); appChange = .none; return }
                try updater.put(new); updater.openAgain(); NSApp.terminate(nil)
            } catch { appChange = .failed(error as? AppUpdate.Failure ?? .place) }
        }
    }

    /// Follows the game: started here, or already running when the app opened.
    func watch() async {
        Reach.watch(); try? await Task.sleep(for: .milliseconds(300))      // macOS answers at once, but not in the same breath
        if setup.isReady { resumeArrivals() }
        // `open -a BannerlordML --args -play mods` starts the game straight away, `-play mods -save save001` in that campaign,
        // `-play find` starts the search for a crashing mod. `-addMod` and `-dropMod` with a number change a Workshop mod.
        // `-savePicture FILE` writes the newest campaign's picture.
        if let file = UserDefaults.standard.string(forKey: "savePicture"), let save = saves.first(where: { journal.course($0.game).count > 1 }) { try? Poster(save: save, banner: banner(of: save), course: journal.course(save.game)).png?.write(to: URL(fileURLWithPath: file)) }
        if setup.isReady, let item = UserDefaults.standard.string(forKey: "addMod") { subscribe(item, name: item) }
        if setup.isReady, UserDefaults.standard.bool(forKey: "updateGame") { updateGame() }       // `-updateGame YES`, `-holdUpdates YES` or `NO`
        if setup.isReady, UserDefaults.standard.object(forKey: "holdUpdates") != nil { holdUpdates(UserDefaults.standard.bool(forKey: "holdUpdates")) }
        if setup.isReady, let id = UserDefaults.standard.string(forKey: "goBack"), let mod = library.mods.first(where: { $0.id == id }) { goBack(mod) }       // `-goBack ID`: to the version kept of it
        if setup.isReady, let item = UserDefaults.standard.string(forKey: "dropMod"), let mod = library.mods.first(where: { $0.source == .workshop(item) }) { unsubscribe(mod) }
        if setup.isReady, let how = UserDefaults.standard.string(forKey: "play"), !Engine.isGameRunning() { if how == "find" { findCrashingMod() } else { let name = UserDefaults.standard.string(forKey: "save"); launch(withMods: how != "plain", save: name.flatMap { n in saves.first { $0.title == n } }) } }
        var tick = 0
        while !Task.isCancelled {
            if hunt != nil, hunting != nil { try? await Task.sleep(for: .seconds(1)); continue }   // it starts and ends the game itself
            let running = await Task.detached { Engine.isGameRunning() }.value
            if running { sawGame = true; if loaded { looks.all += 1; if MacInfo.isShortOfMemory { looks.short += 1 } } }
            if let p = process {
                if running, !sawMenu, !loaded || tick % 10 == 0 {
                    sawMenu = engine.reachedMenu(since: started); loaded = sawMenu || Date().timeIntervalSince(started) > 240
                    if let r = engine.lastRuntime() { attempt?.runtime = r }      // the script may have had to take the other one
                    if sawMenu { remember() }
                }
                if p.isRunning, engine.lastStep() != .gameEnd { phase = running && loaded ? .running : .starting(engine.lastStep()) }
                else if !running { let code = p.isRunning ? 0 : p.terminationStatus; process = nil; ended(status: code) }
            } else if running { phase = .running; loaded = true }
            else if phase == .running { ended(status: 0) }
            tick += 1
            if tick % 40 == 0, phase == .running { let p = paths; journal = await Task.detached { Self.note(SaveFile.all(p), p) }.value }     // the game overwrites its autosaves
            if tick % (arrivals.isEmpty ? 6 : 2) == 0, phase == .idle, setup.isReady { await refresh() }   // a Workshop download or an update may have finished
            if tick % 10 == 0, phase == .idle { await watchArrivals() }
            try? await Task.sleep(for: .seconds(1.5))
        }
    }

    /// The standard engine brought the menu up where the fast one crashed: with these mods it goes first from now on.
    private func remember() {
        guard let a = attempt, a.second?.remembers == true else { return }
        let f = Engine.fingerprint(a.mods, game: library.gameVersion); if !detours.contains(f) { detours = Array((detours + [f]).suffix(20)) }
    }

    private func ended(status: Int32) {
        let menu = sawMenu || engine.reachedMenu(since: started); if menu, !sawMenu { remember() }
        let mods = attempt?.mods ?? active; var found = CrashReport.latest(paths, enabled: mods, since: started)
        phase = .idle; reload()
        if let a = attempt, a.second == nil, !menu, engine.lastRuntime() == .own, engine.lastExit() != 0, let found, secondTry(a, after: found, remembers: true) { return }
        if !menu, let first = attempt?.second?.after { found = first.culprit != nil ? first : found ?? first }      // the fast engine's log says more
        let good = menu && attempt != nil && GameSettings.gameQuitNormally(paths) ? mods : []; sawMenu = false
        defer { sawGame = false; looks = (0, 0) }
        if !arrivals.isEmpty { Task { try? await Task.sleep(for: .seconds(60)); if phase == .idle { resumeArrivals() } } }     // after Steam has closed behind the game
        if sawGame { let p = paths, used = settings, short = looks.all > 40 ? Double(looks.short) / Double(looks.all) : nil; Task { session = await Task.detached { PlaySession.record(p, settings: used, memoryShort: short) }.value } }
        crash = found; if crash != nil { page = .home }
        if !sawGame, let failure = Engine.Failure(rawValue: status) { notice = message(failure); return }
        if menu { if let v = library.gameVersion?.short { UserDefaults.standard.set(v, forKey: "lastPlayedVersion"); updatedFrom = nil } }
        // Gone before the menu and nothing in the log: a crash below the game's own error handling. Say so instead of going quiet.
        else if crash == nil { notice = Notice(title: L("The game closed before it reached the menu"), text: L("Try once without mods. If it happens again, copy the report and open an issue."), fix: attempt?.runtime == .own ? .standard : .report); return }
        guard crash == nil else { return }
        attempt = nil
        if !good.isEmpty {        // it went well: these versions are worth coming back to
            let p = paths, installed = Set((library.mods + library.shadowed).map(\.id))
            Task { await Task.detached { var h = ModHistory.load(p); try? h.remember(good, installed: installed, p) }.value; await refresh() }
        }
    }

    private func message(_ f: Engine.Failure) -> Notice {
        switch f {
        case .gameRunning: Notice(title: L("The game is already running"))
        case .workshopHelper: Notice(title: L("The Workshop could not be reached"), text: L("Open Help and choose Repair."))
        case .blseMissing: Notice(title: L("Mod support is missing"), text: L("Open Help and choose Repair."))
        case .steamOffline: Notice(title: L("Steam did not connect"), text: L("Check your connection. You may also need to sign in again in Steam's window."), fix: .steam)
        case .steamBusy: Notice(title: L("Steam is still downloading"), text: L("Starting the game now would stop the download. Wait until it finishes."), fix: .downloads)
        case .updateWaiting: Notice(title: L("Bannerlord has an update"), text: L("Let Steam finish it first. Starting now would mix old and new files."), fix: isUpdating ? nil : .update)
        case .notSetUp: Notice(title: L("The game environment is incomplete"), text: L("Open Help and choose Repair."))
        case .unknown: Notice(title: L("The game did not start"), text: L("Copy the report and open an issue, so it can be fixed."), fix: .report)
        }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}
