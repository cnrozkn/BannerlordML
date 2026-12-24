import Foundation
import Testing
@testable import BannerlordKit

@Suite struct Versions {
    @Test func parsing() {
        #expect(ModVersion("v1.5.7")?.parts == [1, 5, 7]); #expect(ModVersion("e1.2.10.0")?.short == "1.2.10")
        #expect(ModVersion("v1.4.*")?.hasWildcard == true); #expect(ModVersion("") == nil); #expect(ModVersion("beta") == nil)
        #expect(ModVersion("v1.10.0")! > ModVersion("v1.9.9")!); #expect(ModVersion("v1.5")! >= ModVersion("v1.5.0")!)
    }
}

@Suite struct Scanning {
    @Test func findsModsAndSkipsMultiplayer() {
        let s = Sandbox(); s.module("Alpha", in: s.paths.workshop, folder: "111"); s.module("Beta", in: s.paths.modules)
        let lib = Library.scan(s.paths)
        #expect(lib.official.count == 6); #expect(!lib.official.contains { $0.id == "Multiplayer" })
        #expect(lib.mod("Alpha")?.source == .workshop("111")); #expect(lib.mod("Beta")?.source == .manual); #expect(lib.gameVersion?.short == "1.5.7")
        #expect(lib.mod("Alpha")?.required == [])  // the commented-out dependency does not count
    }
    @Test func manualCopyWinsAndIsReported() {
        let s = Sandbox(); s.module("Alpha", in: s.paths.workshop, folder: "111"); s.module("Alpha", in: s.paths.modules)
        let lib = Library.scan(s.paths); #expect(lib.mods.count == 1); #expect(lib.mods[0].source == .manual); #expect(lib.duplicates == ["Alpha"])
    }
    @Test func brokenFolderIsIgnored() throws {
        let s = Sandbox(); let f = s.paths.workshop.appending(path: "9"); try FileManager.default.createDirectory(at: f, withIntermediateDirectories: true)
        try "<Module><Id".write(to: f.appending(path: "SubModule.xml"), atomically: true, encoding: .utf8); #expect(Library.scan(s.paths).mods.isEmpty)
    }
}

@Suite struct Ordering {
    @Test func librariesFirstThenOfficialThenMods() {
        let s = Sandbox()
        s.module("Zed", in: s.paths.workshop, folder: "1", deps: ["Bannerlord.Harmony", "Sandbox"])
        s.module("NoRules", in: s.paths.workshop, folder: "2"); s.module("Bannerlord.Harmony", in: s.paths.workshop, folder: "3", extra: Sandbox.harmonyExtra)
        let plan = LoadPlan.make(library: .scan(s.paths), enabled: ["Zed", "NoRules", "Bannerlord.Harmony"])
        #expect(plan.order == ["Bannerlord.Harmony", "Native", "SandBoxCore", "BirthAndDeath", "CustomBattle", "Sandbox", "StoryMode", "Zed", "NoRules"])
        #expect(plan.canLaunch); #expect(plan.moduleArgument.hasPrefix("_MODULES_*Bannerlord.Harmony*Native*")); #expect(plan.moduleArgument.hasSuffix("*NoRules*_MODULES_"))
    }
    @Test func rulesBeatUserOrder() {
        let s = Sandbox(); s.module("A", in: s.paths.modules, deps: ["B"]); s.module("B", in: s.paths.modules)
        s.module("C", in: s.paths.modules, extra: #"<DependedModuleMetadatas><DependedModuleMetadata id="A" order="LoadAfterThis" optional="true"/></DependedModuleMetadatas>"#)
        let o = LoadPlan.make(library: .scan(s.paths), enabled: ["A", "B", "C"]).order.suffix(3); #expect(o.last == "A")
    }
    @Test func problems() {
        let s = Sandbox(); s.module("A", in: s.paths.modules, deps: ["B", "Gone"], extra: #"<IncompatibleModules><Module Id="X"/></IncompatibleModules>"#); s.module("B", in: s.paths.modules); s.module("X", in: s.paths.modules)
        let lib = Library.scan(s.paths), plan = LoadPlan.make(library: lib, enabled: ["A", "X"])
        #expect(Set(plan.issues["A"] ?? []) == [.disabled("B"), .missing("Gone"), .incompatible("X")]); #expect(!plan.canLaunch)
        #expect(LoadPlan.make(library: lib, enabled: ["B"]).issues["A"] == nil)
        #expect(Set(LoadPlan.withRequirements("A", library: lib)) == ["A", "B"])
    }
    @Test func cycleStillYieldsEveryModule() {
        let s = Sandbox(); s.module("A", in: s.paths.modules, deps: ["B"]); s.module("B", in: s.paths.modules, deps: ["A"])
        let plan = LoadPlan.make(library: .scan(s.paths), enabled: ["A", "B"]); #expect(plan.order.count == 8); #expect(plan.issues.values.joined().contains(.cycle))
    }
    @Test func ageWarningOnlyWhenNothingNamesTheGame() {
        let s = Sandbox(); s.module("Old", in: s.paths.modules, deps: ["Native"], native: "v1.4.8"); s.module("Multi", in: s.paths.modules, deps: ["Native"], native: "v1.3.4", dlls: ["Multi.1.5.7.dll"]); s.module("Now", in: s.paths.modules, deps: ["Native"], native: "v1.5.0")
        let plan = LoadPlan.make(library: .scan(s.paths), enabled: ["Old", "Multi", "Now"])
        #expect(plan.issues["Old"] == [.builtForOlder("1.4.8")]); #expect(plan.issues["Multi"] == nil); #expect(plan.issues["Now"] == nil); #expect(plan.canLaunch)
    }
}

@Suite struct ProfilesTests {
    @Test func changesPersist() throws {
        let s = Sandbox(); for id in ModInfo.libraries + ["Beta"] { s.module(id, in: s.paths.modules) }
        var store = ProfileStore.load(s.paths, defaultName: "Main"); #expect(store.active.enabled == ModInfo.libraries)
        store.active.enabled.append("Beta"); store.add(name: "Trial", copying: true); store.active.enabled.removeAll { $0 == "Beta" }; try store.save(s.paths)
        var again = ProfileStore.load(s.paths, defaultName: "x"); #expect(again.active.name == "Trial"); #expect(again.active.enabled == ModInfo.libraries); #expect(again.profiles[0].enabled.contains("Beta"))
        again.removeActive(); #expect(again.active.name == "Main"); again.removeActive(); #expect(again.profiles.count == 1)
    }
}

@Suite struct Saves {
    @Test func headerAndComparison() {
        let s = Sandbox(); s.module("Bannerlord.Harmony", in: s.paths.modules, name: "Harmony"); s.module("XorberaxLegacy", in: s.paths.modules, name: "Xorberax's Legacy for v1.4.8"); s.module("New", in: s.paths.modules)
        s.save("a.sav", modules: "Harmony;Native;SandBoxCore;Sandbox;StoryMode;Xorberax's Legacy for v1.2.10;Lost Mod", version: "v1.2.11.45697")
        try! Data([1, 2, 3]).write(to: s.paths.saves.appending(path: "broken.sav"))
        let all = SaveFile.all(s.paths); #expect(all.count == 1); #expect(all[0].character == "Test"); #expect(all[0].level == 7); #expect(all[0].day == 12)
        let c = all[0].compare(library: .scan(s.paths), enabled: ["Bannerlord.Harmony", "New"])
        #expect(c.missing == ["Lost Mod"]); #expect(c.off == ["XorberaxLegacy"]); #expect(c.extra == ["New"]); #expect(c.olderGame)
    }
    @Test func backupSkipsUnchangedRotatesAndRestores() throws {
        let s = Sandbox(); s.save("a.sav", modules: "Native"); let t = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(try SaveBackup.make(s.paths, now: t) != nil); #expect(try SaveBackup.make(s.paths, now: t + 60) == nil)
        let original = try Data(contentsOf: s.paths.saves.appending(path: "a.sav"))
        for i in 1...4 { s.save("a.sav", modules: "Native", body: 64 + i); #expect(try SaveBackup.make(s.paths, now: t + Double(i) * 60, keep: 3) != nil) }
        #expect(SaveBackup.all(s.paths).count == 3)
        s.save("b.sav", modules: "Native"); _ = try SaveBackup.make(s.paths, now: t + 600)
        let kept = SaveBackup.all(s.paths).last!.files.first { $0.lastPathComponent == "a.sav" }!, wanted = try Data(contentsOf: kept)
        try SaveBackup.restore(kept, s.paths); #expect(try Data(contentsOf: s.paths.saves.appending(path: "a.sav")) == wanted); #expect(wanted != original)
        #expect(FileManager.default.fileExists(atPath: s.paths.saves.appending(path: "b.sav").path))
    }
}

@Suite struct Crashes {
    func mods() -> [ModInfo] {
        let s = Sandbox()
        s.module("Bannerlord.UIExtenderEx", in: s.paths.modules, dlls: ["Bannerlord.UIExtenderEx.dll"]); s.module("Bannerlord.Harmony", in: s.paths.modules, dlls: ["0Harmony.dll", "Bannerlord.Harmony.dll"])
        s.module("Bannerlord.FamilyTree", in: s.paths.modules, dlls: ["Bannerlord.FamilyTree.dll", "Bannerlord.FamilyTree.v1.5.6.dll"])
        s.module("Bannerlord.MoreTraitInfo", in: s.paths.modules, dlls: ["Bannerlord.ModuleLoader.Bannerlord.MoreTraitInfo.dll"])
        s.module("XorberaxLegacy", in: s.paths.modules, dlls: ["XorberaxLegacy.dll", "0Harmony.dll", "MCMv5.dll"])
        return Library.scan(s.paths).mods
    }
    @Test func startupFailureNamesTheMod() {
        let log = "[01:17:43.409] Assembly load result: SUCCESS \n[01:17:49.427] OnSubModuleLoad failed for Bannerlord Module Loader (Bannerlord.ModuleLoader.Bannerlord.MoreTraitInfo.dll): TypeInitializationException: The type initializer for 'TaleWorlds.CampaignSystem.ViewModelCollection.CampaignUIHelper' threw an exception\nInner: NullReferenceException: Object reference not set to an instance of an object"
        let r = CrashReport.analyze(gameLog: log, appLog: "", enabled: mods(), date: .now); #expect(r?.culprit == "Bannerlord.MoreTraitInfo"); #expect(r?.duringStartup == true)
    }
    @Test func traceThroughALibraryBlamesTheModInTheMessage() {
        let log = "[01:20:00.000] TaleWorlds.MountAndBlade.GauntletUI.GauntletInitialScreen::HandleInitialize \n[01:22:56.943] Exception occurred inside invoke: ExecuteGoToNextItem\nTarget type: TaleWorlds.CampaignSystem.X\nArgument count: 0\nInner message: Method `Bannerlord.FamilyTree.ViewModels.EncyclopediaHeroPageVMMixin.get_FamilyTree()' is inaccessible from method `Bannerlord.UIExtenderEx.AutoGenerated.Page'"
        let r = CrashReport.analyze(gameLog: log, appLog: "", enabled: mods(), date: .now); #expect(r?.culprit == "Bannerlord.FamilyTree"); #expect(r?.duringStartup == false); #expect(r?.message.hasPrefix("Method `Bannerlord.FamilyTree") == true)
    }
    @Test func libraryAloneAndBundledCopies() {
        let r = CrashReport.analyze(gameLog: "", appLog: "Unhandled Exception:\nSystem.TypeLoadException: Could not load file or assembly '0Harmony, Version=2.2.2.0'", enabled: mods(), date: .now)
        #expect(r?.culprit == "Bannerlord.Harmony")  // not Xorberax, which merely ships a copy
    }
    @Test func normalEndIsNotACrash() { #expect(CrashReport.analyze(gameLog: "Managed Interface deleted.\nError: Non-Zero Device Reference Count! (ERC3)", appLog: "info: ok", enabled: mods(), date: .now) == nil) }
}

@Suite struct Installing {
    func zip(_ s: Sandbox, _ folder: URL, as name: String, type: String = "zip") throws -> URL {
        let out = s.root.appending(path: name), p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/bsdtar")
        p.arguments = ["-c", "--format", type == "zip" ? "zip" : "7zip", "-f", out.path, "-C", folder.path, "."]; try p.run(); p.waitUntilExit(); return out
    }
    @Test(arguments: ["zip", "7z"]) func installsNestedModuleThenUpdatesInPlace(type: String) throws {
        let s = Sandbox(), stage = s.root.appending(path: "stage"); s.module("Cool", in: stage.appending(path: "Modules"), folder: "Cool Mod", version: "v1.0.0")
        let installer = ModInstaller(s.paths, discard: { try FileManager.default.removeItem(at: $0) }); let first = try installer.install(zip(s, stage, as: "a." + type, type: type))
        #expect(first.map(\.mod.id) == ["Cool"]); #expect(first[0].replaced == false)
        let stage2 = s.root.appending(path: "stage2"); s.module("Cool", in: stage2, folder: "CoolRenamed", version: "v2.0.0")
        let second = try installer.install(zip(s, stage2, as: "b." + type, type: type)); #expect(second[0].replaced); #expect(second[0].mod.folder.lastPathComponent == "Cool Mod")
        let lib = Library.scan(s.paths); #expect(lib.mods.count == 1); #expect(lib.mods[0].version == "v2.0.0")
        try installer.remove(lib.mods[0]); #expect(Library.scan(s.paths).mods.isEmpty)
    }
    @Test func moduleAtArchiveRootGetsItsIdAsFolder() throws {
        let s = Sandbox(), stage = s.root.appending(path: "flat"); s.module("Flat", in: stage, folder: ".")
        #expect(try ModInstaller(s.paths, discard: { try FileManager.default.removeItem(at: $0) }).install(zip(s, stage, as: "c.zip"))[0].mod.folder.lastPathComponent == "Flat")
    }
    @Test func refusesWhatItShould() throws {
        let s = Sandbox(), i = ModInstaller(s.paths, discard: { try FileManager.default.removeItem(at: $0) }), empty = s.root.appending(path: "e"); try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true); try "x".write(to: empty.appending(path: "readme.txt"), atomically: true, encoding: .utf8)
        #expect(throws: ModInstaller.Failure.noModule) { try i.install(zip(s, empty, as: "n.zip")) }
        let fake = s.root.appending(path: "f"); s.module("Native", in: fake); #expect(throws: ModInstaller.Failure.officialModule("Native")) { try i.install(zip(s, fake, as: "o.zip")) }
        let link = s.root.appending(path: "l"); s.module("L", in: link); try FileManager.default.createSymbolicLink(atPath: link.appending(path: "L/out").path, withDestinationPath: "/etc")
        #expect(throws: ModInstaller.Failure.unsafeArchive) { try i.install(zip(s, link, as: "l.zip")) }
        let junk = s.root.appending(path: "j.zip"); try "no".write(to: junk, atomically: true, encoding: .utf8); #expect(throws: ModInstaller.Failure.unreadableArchive) { try i.install(junk) }
        #expect(throws: ModInstaller.Failure.notRemovable) { try i.remove(Library.scan(s.paths).official[0]) }
        #expect(Library.scan(s.paths).official.count == 6)
    }
}

@Suite struct SettingUp {
    func write(_ text: String, _ url: URL) throws { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try text.write(to: url, atomically: true, encoding: .utf8) }
    @Test func progressThenInstalled() throws {
        let s = Sandbox(); #expect(SetupState.read(s.paths) == SetupState())
        try write("\"AppState\"\n{\n\t\"StateFlags\"\t\t\"1026\"\n\t\"BytesToStage\"\t\t\"1000000\"\n\t\t\"BytesToStage\"\t\t\"5\"\n}", s.paths.manifest)
        try write(String(repeating: "x", count: 500_000), s.paths.downloading.appending(path: "a.bin"))
        let p = try #require(SetupState.read(s.paths).gameProgress); #expect((0.45...0.6).contains(p)); #expect(!SetupState.read(s.paths).game)
        try write("\t\"StateFlags\"\t\t\"4\"", s.paths.manifest); #expect(!SetupState.read(s.paths).game)  // the program must exist too
        try write("", s.paths.gameBin.appending(path: "Bannerlord.exe")); #expect(SetupState.read(s.paths).game)
    }
    @Test func steamUpdateReadsAnyLanguage() throws {
        let s = Sandbox(), log = s.paths.steam.appending(path: "logs/bootstrap_log.txt"); #expect(SetupState.steamUpdate(s.paths) == nil)
        try write("[2026-12-24 02:35:09] Güncelleme indiriliyor (94,079 / 188,158 KB)...\n", log); #expect(SetupState.steamUpdate(s.paths) == 0.5)
        try write("x\n[1] Downloading update (1.000 of?) \n", log); #expect(SetupState.steamUpdate(s.paths) == nil)
        try write("[2026-12-24 02:36:58] Verification complete\n", log); #expect(SetupState.steamUpdate(s.paths) == nil)
    }
    @Test func signInFollowsTheLastLine() throws {
        let s = Sandbox(), log = s.paths.steam.appending(path: "logs/connection_log.txt")
        try write("[1] [Logging On, 4, 3] x\n[2] [Logged On, 4, 3] ok\n[3] CClientJob: cached\n", log); #expect(SetupState.read(s.paths).signedIn)
        try write("[2] [Logged On, 4, 3] ok\n[4] [Logged Off, 4, 0] 'Session Replaced'\n", log); #expect(!SetupState.read(s.paths).signedIn)
    }
    @Test func modSupportNeedsLoaderAndEveryLibrary() throws {
        let s = Sandbox(); try write("", s.paths.blse); for id in ModInfo.libraries.dropLast() { s.module(id, in: s.paths.modules) }
        #expect(!SetupState.read(s.paths).modSupport); s.module(ModInfo.libraries.last!, in: s.paths.workshop, folder: "9"); #expect(SetupState.read(s.paths).modSupport)
    }
    @Test func runnerReportsEventsAndFailures() async throws {
        let s = Sandbox(), script = s.root.appending(path: "s.sh")
        try write("echo '@step runtime'; echo '@progress 40'; echo noise; echo \"@free 12\"; [ \"$1\" = bad ] && exit 21; echo '@done'", script)
        var seen: [SetupRunner.Event] = []; for try await e in SetupRunner(paths: s.paths, script: script).run("ok") { seen.append(e) }
        #expect(seen == [.step("runtime"), .progress(0.4), .freeSpace(12)])
        await #expect(throws: SetupFailure.wrongFile) { for try await _ in SetupRunner(paths: s.paths, script: script).run("bad") {} }
    }
}

@Suite struct Tuning {
    let airM1 = MacInfo(chip: "Apple M1", gpuCores: 7, performanceCores: 4, memoryGB: 8, displayWidth: 1440, displayHeight: 900)
    let airM4 = MacInfo(chip: "Apple M4", gpuCores: 10, performanceCores: 4, memoryGB: 24, displayWidth: 1920, displayHeight: 1080)
    let proM3 = MacInfo(chip: "Apple M3 Pro", gpuCores: 18, performanceCores: 6, memoryGB: 18, displayWidth: 1512, displayHeight: 982)
    let studio = MacInfo(chip: "Apple M4 Max", gpuCores: 40, performanceCores: 12, memoryGB: 64, displayWidth: 2560, displayHeight: 1440)
    @Test func recommendationsFollowTheMac() {
        let a = GameSettings.recommended(.balanced, for: airM1), b = GameSettings.recommended(.balanced, for: airM4), c = GameSettings.recommended(.balanced, for: proM3), d = GameSettings.recommended(.balanced, for: studio)
        #expect(b.resolutionScale == 85); #expect(b.foliage == 1); #expect(!b.ambientOcclusion)   // what we measured and settled on
        #expect((60...75).contains(a.resolutionScale)); #expect(a.textures == 0); #expect(c.resolutionScale == 100); #expect(d.resolutionScale == 100)
        #expect(a.battleSize <= b.battleSize && b.battleSize <= c.battleSize && c.battleSize <= d.battleSize); #expect(d.shadows > b.shadows)
        for mac in [airM1, airM4, proM3, studio] {
            let s = GameSettings.Preset.allCases.map { GameSettings.recommended($0, for: mac) }
            #expect(s[0].resolutionScale <= s[1].resolutionScale && s[1].resolutionScale <= s[2].resolutionScale); #expect(s.allSatisfy { GameSettings.battleSizes.indices.contains($0.battleSize) })
        }
        #expect(MacInfo(chip: "Apple M9 Ultra", gpuCores: 80, performanceCores: 16, memoryGB: 128, displayWidth: 5120, displayHeight: 2880).generation == 9)
    }
    @Test func settingsKeepTheRestOfTheFile() throws {
        let s = Sandbox(); #expect(try GameSettings.recommended(.balanced, for: airM4).write(s.paths) == false)
        try FileManager.default.createDirectory(at: s.paths.engineConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "number_of_ragdolls = 2\r\nantialiasing_technique = 3\r\nresolution_scale = 100.0000\r\nmaster_volume = 0.3000\r\nantialiasing_technique = 3\r\n".write(to: s.paths.engineConfig, atomically: true, encoding: .utf8)
        try "\u{FEFF}Language=English\r\nBattleSize=2\r\nUIScale=1".write(to: s.paths.gameConfig, atomically: true, encoding: .utf8)
        let want = GameSettings.recommended(.balanced, for: airM4); #expect(try want.write(s.paths)); #expect(GameSettings.read(s.paths) == want)
        let text = try String(contentsOf: s.paths.engineConfig, encoding: .utf8); #expect(text.contains("master_volume = 0.3000\r\n")); #expect(!text.contains("antialiasing_technique = 3")); #expect(text.contains("resolution_scale = 85.0000\r\n")); #expect(text.hasSuffix("\r\n"))
        #expect(try Data(contentsOf: s.paths.gameConfig) == Data("\u{FEFF}Language=English\r\nBattleSize=\(want.battleSize)\r\nUIScale=1".utf8))   // bytes: reading as a String drops the BOM
    }
}

@Suite struct Updating {
    func manifest(_ flags: Int, stage: Int = 0, _ s: Sandbox) throws {
        try FileManager.default.createDirectory(at: s.paths.steamApps, withIntermediateDirectories: true)
        try "\t\"StateFlags\"\t\t\"\(flags)\"\n\t\"BytesToStage\"\t\t\"\(stage)\"".write(to: s.paths.manifest, atomically: true, encoding: .utf8)
    }
    @Test func updateNeverLooksLikeAMissingGame() throws {
        let s = Sandbox(); try FileManager.default.createDirectory(at: s.paths.gameBin, withIntermediateDirectories: true); try Data().write(to: s.paths.gameBin.appending(path: "Bannerlord.exe"))
        try manifest(4, s); #expect(GameUpdate.read(s.paths) == .none); try manifest(6, s); #expect(GameUpdate.read(s.paths) == .waiting); #expect(SetupState.read(s.paths).game)
        try manifest(1030, stage: 1_000_000, s); try FileManager.default.createDirectory(at: s.paths.downloading, withIntermediateDirectories: true); try Data(repeating: 1, count: 400_000).write(to: s.paths.downloading.appending(path: "x"))
        guard case let .running(p?) = GameUpdate.read(s.paths) else { Issue.record("no progress"); return }; #expect((0.35...0.5).contains(p)); #expect(SetupState.read(s.paths).game)
        try manifest(1026, stage: 10, s); #expect(GameUpdate.read(s.paths) == .none); #expect(!SetupState.read(s.paths).game)   // still the first download
    }
    /// An environment is current only when both halves are: Wine with its graphics layer, and the Windows folder made from it.
    @Test func halfUpdatedEnvironmentIsOutdated() async throws {
        let s = Sandbox(), resources = URL(filePath: #filePath).appending(path: "../../../Resources").standardizedFileURL, script = resources.appending(path: "setup.sh")
        let text = try String(contentsOf: resources.appending(path: "components.sh"), encoding: .utf8)
        func pinned(_ name: String) throws -> String { String(try #require(try Regex("(?m)^\(name)=\"([^\"]+)\"").firstMatch(in: text)?.output[1].substring)) }
        func put(_ text: String, _ path: String) throws { let f = s.paths.home.appending(path: path); try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try text.write(to: f, atomically: true, encoding: .utf8) }
        func outdated() async throws -> Bool { for try await e in SetupRunner(paths: s.paths, script: script).run("outdated") where e == .outdated { return true }; return false }
        let now = try pinned("RUNTIME_VERSION") + "+dxmt-" + pinned("DXMT_VERSION") + "\n"
        for f in ["runtime/lib/wine/x86_64-windows/d3d11.dll", "prefix/drive_c/windows/system32/d3d11.dll", "prefix/drive_c/windows/syswow64/kernel32.dll", "prefix/system.reg"] { try put("x", f) }
        try put("older", "runtime/.version"); try put("older", "prefix/.version"); #expect(try await outdated())
        try put(now, "runtime/.version"); #expect(try await outdated())   // stopped halfway
        try put(now, "prefix/.version"); #expect(try await !outdated())
    }
    @Test func modsToWatchAfterAnUpdate() {
        let s = Sandbox(); s.module("Old", in: s.paths.modules, deps: ["Native"], native: "v1.5.7"); s.module("Ready", in: s.paths.modules, deps: ["Native"], native: "v1.5.7", dlls: ["Ready.1.5.8.dll"]); s.module("Silent", in: s.paths.modules); s.module("Bannerlord.Harmony", in: s.paths.modules)
        #expect(LoadPlan.unconfirmed(Library.scan(s.paths).mods, game: ModVersion("v1.5.8")!).map(\.id) == ["Old", "Silent"])
    }
}

@Suite struct Reports {
    @Test func carriesNothingPersonal() {
        let t = Diagnostics.redact("/Users/ayse/Library/x C:\\users\\ayse\\Documents\nComputer: AYSE-MBP\nSteamId 76561198000000001 [U:1:39734273] v1.5.7", home: "/Users/ayse", user: "ayse")
        #expect(!t.localizedCaseInsensitiveContains("ayse")); #expect(!t.contains("7656119")); #expect(!t.contains("39734273")); #expect(t.contains("~/Library/x")); #expect(t.contains("v1.5.7"))
    }
    @Test func namesTheMacTheModsAndTheTrouble() throws {
        let s = Sandbox(); s.module("Alpha", in: s.paths.modules, version: "v1.2.3", deps: ["Ghost"]); s.save("mine.sav", modules: "Native")
        try "@game-start\nerr:module".write(to: s.paths.logFile, atomically: true, encoding: .utf8)
        let lib = Library.scan(s.paths), mac = MacInfo(chip: "Apple M2", gpuCores: 8, performanceCores: 4, memoryGB: 8, displayWidth: 1440, displayHeight: 900)
        let r = Diagnostics.report(app: "1.0", mac: mac, macOS: "15.6", freeGB: 40, state: SetupState(), library: lib, plan: LoadPlan.make(library: lib, enabled: ["Alpha"]), settings: nil, crash: nil, paths: s.paths)
        for part in ["Apple M2, 8 GPU cores, 8 GB, macOS 15.6", "Bannerlord 1.5.7", "Alpha v1.2.3 (by hand)", "Ghost", "err:module"] { #expect(r.contains(part), "\(part)") }
        #expect(!r.contains("Test"))   // the character's name
    }
}

/// Every sentence of the app exists in every language, with the same placeholders. `scripts/strings.py` collects new ones.
@Suite struct Languages {
    static let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    static let all = ((try? FileManager.default.contentsOfDirectory(at: root.appending(path: "Resources"), includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "lproj" }.map { $0.deletingPathExtension().lastPathComponent }.sorted()
    func table(_ language: String) throws -> [String: String] {
        try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: Self.root.appending(path: "Resources/\(language).lproj/Localizable.strings")), format: nil) as? [String: String])
    }
    /// "%2$@" keeps its number; plain ones count in the order they appear.
    func slots(_ text: String) -> [String] {
        text.replacing("%%", with: "").matches(of: #/%(?:(\d+)\$)?(@|lld)/#).enumerated().map { i, m in "\(m.1.map(String.init) ?? "\(i + 1)")\(m.2)" }.sorted()
    }
    @Test func englishHasEverySentence() throws {
        var used: Set<String> = []
        for f in try FileManager.default.contentsOfDirectory(at: Self.root.appending(path: "Sources/BannerlordApp"), includingPropertiesForKeys: nil) where f.pathExtension == "swift" {
            for m in try String(contentsOf: f, encoding: .utf8).matches(of: #/\bL\("((?:[^"\\]|\\.)*)"/#) { used.insert(String(m.1).replacing(#"\""#, with: "\"")) }
        }
        #expect(used.count > 200); #expect(used == Set(try table("en").keys), "run scripts/strings.py")
    }
    @Test(arguments: all) func isComplete(_ language: String) throws {
        let english = try table("en"), own = try table(language)
        #expect(Set(english.keys).subtracting(own.keys).sorted() == []); #expect(Set(own.keys).subtracting(english.keys).sorted() == [])
        for (key, text) in own { #expect(slots(key) == slots(text), "\(key)"); #expect(!text.trimmingCharacters(in: .whitespaces).isEmpty, "\(key)") }
    }
}

/// Runs only on a Mac that has the game: `BANNERLORD_LIVE=1 swift test`. Reads, never writes.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["BANNERLORD_LIVE"] == "1")) struct Live {
    @Test func realFolder() {
        let paths = Paths.standard, lib = Library.scan(paths), on = ProfileStore.load(paths, defaultName: "Main").active.enabled, plan = LoadPlan.make(library: lib, enabled: on)
        print("LIVE mods", lib.mods.count, "game", lib.gameVersion?.short ?? "?"); print("LIVE order", plan.order.joined(separator: " "))
        for (id, i) in plan.issues.sorted(by: { $0.key < $1.key }) { print("LIVE issue", id, i) }
        for s in SaveFile.all(paths) { let c = s.compare(library: lib, enabled: on); print("LIVE save", s.title, s.level ?? 0, s.gameVersion, "missing", c.missing.count, "off", c.off, "extra", c.extra.count, "old", c.olderGame) }
        print("LIVE harmony", Engine(paths: paths, script: URL(fileURLWithPath: "/x")).environment(library: lib, showStats: false)["HARMONY_BIN"] ?? "-")
        #expect(plan.canLaunch); #expect(plan.order.count == on.count + lib.official.count)
    }
}
