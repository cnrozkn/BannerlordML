import SwiftUI
import UniformTypeIdentifiers
import BannerlordKit

@MainActor @Observable
final class AppModel {
    enum Phase: Equatable { case idle, starting(Engine.Step?), running }
    enum Page: Hashable { case profile(UUID), saves, settings }
    struct Notice: Identifiable { let id = UUID(); var title: String; var text: String; var steam = false }

    let paths = Paths.standard
    private(set) var library = Library()
    private(set) var store: ProfileStore
    private(set) var plan = LoadPlan(order: [], issues: [:])
    private(set) var saves: [SaveFile] = []
    private(set) var backups: [SaveBackup] = []
    private(set) var phase = Phase.idle
    var crash: CrashReport?
    var notice: Notice?
    var page: Page? { didSet { if case let .profile(id) = page, id != store.activeID { store.activeID = id; changed() } } }
    var showStats = UserDefaults.standard.bool(forKey: "showStats") { didSet { UserDefaults.standard.set(showStats, forKey: "showStats") } }

    let setup: SetupModel
    @ObservationIgnored private let engine: Engine
    @ObservationIgnored private var process: Process?
    @ObservationIgnored private var sawGame = false
    @ObservationIgnored private var started = Date.distantPast
    @ObservationIgnored private var loaded = false

    init() {
        let script = Bundle.main.url(forResource: "engine", withExtension: "sh")
            ?? URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appending(path: "Resources/engine.sh")
        engine = Engine(paths: paths, script: script)
        setup = SetupModel(paths: paths, engine: engine, script: script.deletingLastPathComponent().appending(path: "setup.sh"))
        store = ProfileStore.load(paths, defaultName: T("Ana sefer", "Main campaign"))
        page = .profile(store.activeID)
        switch UserDefaults.standard.string(forKey: "startPage") { case "saves": page = .saves; case "settings": page = .settings; default: break }  // for screenshots: --args -startPage saves
        reload()
        setup.finished = { [unowned self] in
            store = ProfileStore.load(paths, defaultName: T("Ana sefer", "Main campaign")); page = .profile(store.activeID); reload()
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

    func reload() {
        library = Library.scan(paths); saves = SaveFile.all(paths); backups = SaveBackup.all(paths)
        plan = LoadPlan.make(library: library, enabled: enabled)
    }
    private func changed() {
        plan = LoadPlan.make(library: library, enabled: enabled)
        do { try store.save(paths) } catch { notice = Notice(title: T("Profil kaydedilemedi", "Could not save the profile"), text: error.localizedDescription) }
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

    func addProfile(_ name: String, copying: Bool) { store.add(name: name, copying: copying); changed(); page = .profile(store.activeID) }
    func rename(_ id: UUID, _ name: String) { if let i = store.profiles.firstIndex(where: { $0.id == id }) { store.profiles[i].name = name; changed() } }
    func deleteProfile(_ id: UUID) { store.activeID = id; store.removeActive(); changed(); page = .profile(store.activeID) }

    // MARK: Installing

    func chooseArchive() {
        let panel = NSOpenPanel(); panel.allowsMultipleSelection = true; panel.canChooseDirectories = true
        panel.allowedContentTypes = ModInstaller.archiveTypes.compactMap { UTType(filenameExtension: $0) } + [.folder]
        panel.message = T("Nexus'tan indirdiğin mod dosyalarını seç", "Choose the mod archives you downloaded")
        if panel.runModal() == .OK { install(panel.urls) }
    }

    func install(_ files: [URL]) {
        guard phase == .idle else { notice = Notice(title: T("Önce oyunu kapat", "Quit the game first"), text: T("Oyun açıkken mod kurulamaz.", "Mods cannot be installed while the game runs.")); return }
        var done: [String] = [], failed: [String] = []
        for file in files {
            do {
                for item in try ModInstaller(paths).install(file) {
                    library = Library.scan(paths); set(item.mod, on: true)
                    done.append(item.mod.name + (item.replaced ? T(" (güncellendi)", " (updated)") : ""))
                }
            } catch { failed.append("\(file.lastPathComponent): \(explain(error))") }
        }
        reload()
        if !failed.isEmpty { notice = Notice(title: T("Bazı dosyalar kurulamadı", "Some files were not installed"), text: failed.joined(separator: "\n")) }
        else if !done.isEmpty { notice = Notice(title: T("Kuruldu ve açıldı", "Installed and turned on"), text: done.joined(separator: "\n")) }
    }

    func remove(_ mod: ModInfo) {
        guard phase == .idle else { return }
        do { try ModInstaller(paths).remove(mod); store.profiles.indices.forEach { i in store.profiles[i].enabled.removeAll { $0 == mod.id } }; reload(); changed() }
        catch { notice = Notice(title: T("Kaldırılamadı", "Could not remove it"), text: explain(error)) }
    }

    private func explain(_ error: Error) -> String {
        switch error as? ModInstaller.Failure {
        case .unreadableArchive: T("Arşiv açılamadı, dosya eksik inmiş olabilir.", "The archive could not be opened; the download may be incomplete.")
        case .noModule: T("İçinde bir Bannerlord modu bulunamadı.", "It contains no Bannerlord module.")
        case .unsafeArchive: T("Arşiv, kendi klasörünün dışına yazmaya çalışıyor. Kurulmadı.", "The archive tries to write outside its folder. Not installed.")
        case let .officialModule(id): T("Oyunun kendi modülünü (\(id)) değiştiriyor. Kurulmadı.", "It replaces the game's own module (\(id)). Not installed.")
        case .notRemovable: T("Bu mod buradan kaldırılamaz.", "This mod cannot be removed here.")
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
        enableOnly(ids); page = .profile(store.activeID)
    }
    func backUp() { do { try SaveBackup.make(paths); backups = SaveBackup.all(paths) } catch { notice = Notice(title: T("Yedeklenemedi", "Backup failed"), text: error.localizedDescription) } }
    func restore(_ file: URL) {
        guard phase == .idle else { notice = Notice(title: T("Önce oyunu kapat", "Quit the game first"), text: T("Oyun açıkken kayıt geri yüklenemez.", "Saves cannot be restored while the game runs.")); return }
        do { try SaveBackup.restore(file, paths); reload() } catch { notice = Notice(title: T("Geri yüklenemedi", "Restore failed"), text: error.localizedDescription) }
    }

    // MARK: Playing

    func launch(withMods: Bool) {
        guard phase == .idle else { return }
        reload()
        if withMods, !plan.canLaunch {
            notice = Notice(title: T("Önce mod sorunlarını çöz", "Fix the mod problems first"), text: T("Kırmızı işaretli modların eksiği var.", "Mods marked in red are missing something.")); return
        }
        do { try SaveBackup.make(paths) } catch {
            notice = Notice(title: T("Kayıtlar yedeklenemedi", "Saves could not be backed up"), text: error.localizedDescription); return
        }
        let modded = withMods && !active.isEmpty
        let plan = modded ? self.plan : LoadPlan.make(library: library, enabled: [])
        do {
            crash = nil; sawGame = false; loaded = false; started = Date(); phase = .starting(nil)
            process = try engine.launch(plan: plan, library: library, withMods: modded, showStats: showStats)
        } catch { phase = .idle; notice = Notice(title: T("Oyun başlatılamadı", "The game did not start"), text: error.localizedDescription) }
    }

    func openSteam(item: String? = nil) {
        guard phase == .idle else { notice = Notice(title: T("Önce oyunu kapat", "Quit the game first"), text: T("Steam penceresi oyun açıkken gösterilemez.", "Steam's window cannot be shown while the game runs.")); return }
        do { _ = try engine.showSteam(item: item) } catch { notice = Notice(title: T("Steam açılamadı", "Steam did not open"), text: error.localizedDescription) }
    }

    /// Follows the game: started here, or already running when the app opened.
    func watch() async {
        var tick = 0
        // `open -a BannerlordML --args -play mods` starts the game straight away.
        if setup.isReady, let how = UserDefaults.standard.string(forKey: "play"), !Engine.isGameRunning() { launch(withMods: how != "plain") }
        while !Task.isCancelled {
            let running = await Task.detached { Engine.isGameRunning() }.value
            if running { sawGame = true }
            if let p = process {
                if running, !loaded { loaded = engine.reachedMenu(since: started) || Date().timeIntervalSince(started) > 150 }
                if p.isRunning { phase = running && loaded ? .running : .starting(engine.lastStep()) }
                else { process = nil; ended(status: p.terminationStatus) }
            } else if running { phase = .running }
            else if phase == .running { ended(status: 0) }
            tick += 1
            if tick % 6 == 0, phase == .idle { reload() }   // a Workshop download may have finished
            try? await Task.sleep(for: .seconds(1.5))
        }
    }

    private func ended(status: Int32) {
        phase = .idle; reload()
        if !sawGame, let failure = Engine.Failure(rawValue: status) { notice = message(failure); return }
        crash = CrashReport.latest(paths, enabled: active)
        if crash == nil, !sawGame, status != 0 { notice = message(.unknown) }
        sawGame = false
    }

    private func message(_ f: Engine.Failure) -> Notice {
        switch f {
        case .gameRunning: Notice(title: T("Oyun zaten açık", "The game is already running"), text: "")
        case .skyrimRunning: Notice(title: T("Önce Skyrim'i kapat", "Quit Skyrim first"), text: T("Aynı Steam hesabı iki oyunda birden bağlı kalamaz.", "One Steam account cannot stay online in two places."))
        case .blseMissing: Notice(title: T("BLSE kurulu değil", "BLSE is not installed"), text: T("Modlar BLSE olmadan açılamaz.", "Mods need BLSE to load."))
        case .steamOffline: Notice(title: T("Steam bağlanamadı", "Steam did not connect"), text: T("Yeniden giriş yapman gerekebilir. Steam penceresini aç, giriş yap, sonra tekrar dene.", "You may need to sign in again. Open Steam's window, sign in, then try again."), steam: true)
        case .notSetUp: Notice(title: T("Kurulum eksik", "Setup is not finished"), text: T("Oyun ortamı eksik. Kurulumu tamamla.", "The game environment is incomplete. Finish the setup."))
        case .unknown: Notice(title: T("Oyun açılamadı", "The game did not start"), text: T("Ayrıntı için Ayarlar > Günlüğü göster.", "See Settings > Show log."))
        }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    func copy(_ text: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string) }
}
