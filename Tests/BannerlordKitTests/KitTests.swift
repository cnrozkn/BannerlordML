import CryptoKit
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
    /// What Runtime.cs writes when the game crashes on its own .NET.
    @Test func ownRuntimeNamesThePatchThatFailed() {
        let trace = "@runtime own\n[ERROR] FATAL UNHANDLED EXCEPTION: System.NullReferenceException: Object reference not set to an instance of an object.\r\n   at TaleWorlds.CampaignSystem.CampaignBehaviors.CampaignBehaviorManager.RegisterEvents_Patch1()\r\n" + String(repeating: "   at TaleWorlds.Core.Game.Tick()\r\n", count: 90) + "   also changed by Bannerlord.FamilyTree in TaleWorlds.X.Y\r\n   rewritten by XorberaxLegacy in TaleWorlds.X.Y\r\n@exit 1\r\n@game-end Bannerlord.MoreTraitInfo"
        let r = CrashReport.analyze(gameLog: "", appLog: trace, enabled: mods(), date: .now); #expect(r?.culprit == "XorberaxLegacy"); #expect(r?.message.contains("NullReferenceException") == true)
        let deep = CrashReport.analyze(gameLog: "", appLog: "[ERROR] FATAL UNHANDLED EXCEPTION: Bannerlord's engine crashed (0xC0000005)", enabled: mods(), date: .now); #expect(deep != nil); #expect(deep?.culprit == nil)
        #expect(CrashReport.analyze(gameLog: "", appLog: "Unhandled exception. System.IO.FileNotFoundException: Could not load", enabled: [], date: .now) != nil)
    }
    /// The game's own crash with banners of old battlefields (docs/engine.md). No mod is to blame, whatever is on.
    @Test func theGamesOwnCrashBlamesNoMod() {
        let trace = "@runtime own\n[ERROR] FATAL UNHANDLED EXCEPTION: System.ArgumentException: An item with the same key has already been added. Key: Mesh_BannerTableauLarge:27.99.99.1528.1528.764.764.0.0.0\n   at System.Collections.Generic.Dictionary`2.Add(TKey key, TValue value)\n   at TaleWorlds.MountAndBlade.View.Tableaus.Thumbnails.BannerPersistentTextureCache.OnCreateTexture(BannerTextureCreationData textureCreationData)\n   at SandBox.View.Map.Visuals.BattleWreckageVisual.AddFlagVisual()\n   at ManagedCallbacks.ScriptingInterfaceOfIUtil.ManagedParallelFor(Int32 fromInclusive, Int32 toExclusive, Int64 curKey, Int32 grainSize)\n"
        let r = CrashReport.analyze(gameLog: "", appLog: trace, enabled: mods(), date: .now); #expect(r != nil); #expect(r?.culprit == nil); #expect(r?.message.contains("Mesh_BannerTableauLarge") == true)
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
    /// Made with WinRAR's own rar 6: the module "Cool" and a text file with Turkish letters in its name. macOS cannot make these.
    static let rars = ["rar5": "UmFyIRoHAQDz4YLrCwEFBwAGAQGAgIAAfLqjWDoCAwv3AAT3DqSDAmFRXZaAAwEcQ29vbC9Nb2R1bGVEYXRhL1TDvHJrw6dlLnhtbAoDE/QqMms+uJ83xuh0NFQEMvZQM5yimuoEHu8/gSGUUUCIbAaTQ0mdAX75wcSOR0pq3d9H6scyhcyj+n2WmPz1RjfdCmFEsP0rodveFHjvPnKcZ+Z5/65Z6Xw49eGwLXGRKissLTmU8t6aRDIlRWWFpvG0IQhCEIQhjGMYxjGMjqJPc5gMMAIDC+IABPMApIMCH0T9xoADARJDb29sL1N1Yk1vZHVsZS54bWwKAxP0KjJrzzOBN8HEXyVEUy+TS94Uk4Axb4ylqaFpQb4E+JA+z6RZAe/KfEWUvFtr3cM3lG7gYGV+PceVgTYiC1Ys1CmTBiFqLiIUJWq9v6nMIbuJ87pWVVnPMMnP0NOws5M3r8w4h07p+6oAelZ9mCsCAwsABQDtgwEAAAAAgAABD0Nvb2wvTW9kdWxlRGF0YQoDE/QqMmvPM4E3gy6WryACAwsABQDtgwEAAAAAgAABBENvb2wKAxP0KjJrzzOBNx13VlEDBQQA",
                       "rar4": "UmFyIRoHAM+QcwAADQAAAAAAAABoPnQgklAAdQAAAHcHAAADYVFdliRLnF0dMysApIEAAENvb2xcTW9kdWxlRGF0YVxUw7xya8OnZS54bWwAAcAP/HJrAOdlLngAbWwAsK5ljg0RQQy9lAznKKadAh3vc/gSAoooEQ2A0mhpM6AvwWuEHCSOV0NqWR7VuZQ2ZPw9Sxu895rrOM8J5pW+5fhz8Wzdemc3/bDtmf+b8MbJ9vLZpFljIlBSVFZvIbtYwEMiUFJUVms7QhCEIQhCGMYxjGMYyOQ/ELLldCCQNwBgAAAAcwAAAAMfRP3GJEucXR0zEgCkgQAAQ29vbFxTdWJNb2R1bGUueG1sALCOF44JUVDL5NL3hSTgDFvi0tTQtKDfAmiQNZqRZAe9tCiCtCLKXh2f+ZnJcyr1nj3DkVkpwhQixOARvSLgnNSRCY/J1K/huBuSyZAz5pJeHzC1bL+xsRTp0H10P5t2bz/RFqhlz3TgkDQAAAAAAAAAAAADAAAAACRLnF0UMA8A7UEAAENvb2xcTW9kdWxlRGF0YQCwjheO6R104JApAAAAAAAAAAAAAwAAAAAkS5xdFDAEAO1BAABDb29sALCOF47EPXsAQAcA",
                       "rar4-solid": "UmFyIRoHADvQcwgADQAAAAAAAAD2NHSAkDcAewAAAHMAAAADH0T9xiRLnF0dMxIApIEAAENvb2xcU3ViTW9kdWxlLnhtbACwjheODBDZTJPVgNLzhUU4BoT76H41KbtO1bQFIIviJ4CJeDwoQEHexYAhHgSggEhFZwb5/Y26HyFuhp0N4m84FmXyXXTams/ZL0uZkGuVupn5D/Oc2Gu8/+b3Rwso0zuz+VtcX1Y5Pbxfnz5Oo2hsu3oHvK8jpo4biV/FWtuAbUF0kJJQAEoAAAB3BwAAA2FRXZYkS5xdHTMrAKSBAABDb29sXE1vZHVsZURhdGFcVMO8cmvDp2UueG1sAAHAD/xyawDnZS54AG1sALCuZY6TS8qjQTzPyKGClmynmMGXpDFK+anHY3nVy11E3H1vU6b6KRlktFsuH2RWPkCIQUjLJaLZcPk1EEEEEEEEEEFFFFFFFFFFI96dyBgTdPCQNAAAAAAAAAAAAAMAAAAAJEucXRQwDwDtQQAAQ29vbFxNb2R1bGVEYXRhALCOF46E7nTwkCkAAAAAAAAAAAADAAAAACRLnF0UMAQA7UEAAENvb2wAsI4XjsQ9ewBABwA=",
                       "rar5-password": "UmFyIRoHAQDz4YLrCwEFBwAGAQGAgIAAnZWF62sCAzyAAQT3DqSDAquQkoWAAwEcQ29vbC9Nb2R1bGVEYXRhL1TDvHJrw6dlLnhtbDABAAMPORWFYx8e56JLRcFvAY5CkTpluZ62TvhSpkTuwdDMgkKaBeeTNOUKU7fMvzkKAxP0KjJrPrifNyfCfbG8lV70eql2/DZ5kroA6IvqHxUwWh4H87Xi6OWPgp43/wytpfYo39VPHrplzMyh8vXuqkM2NkRKd6TKCEqML1BqyTO7yxV8EcwB0ruKdxMVrExO3dovbnorZahSqHqz5FcnILjaOVbQr2uurI+R+Iwi3M85vyWWLZqnsEyd/GE/UGECAzzwAATzAKSDAme/oq2AAwESQ29vbC9TdWJNb2R1bGUueG1sMAEAAw85FYVjHx7noktFwW8BjkKRH6YcTUwgZnzMB3mwhUnCHpoF55M05QpTt8y/OQoDE/QqMmvPM4E3jaJ+unjcf8LBkLKmfsWdyAkpUoHVwrNDyq9k3LJg14eBXoEmU2C+bKy/pZITG0HM1fi4O1kuHF4aX8x4rJL7ARVE7hQ8scEWJtI1I5/bz5eWxDKkOuJmEiZOrU+AUqB9jJsW0H6t/KeyJUsvn1Ky7XpWfZgrAgMLAAUA7YMBAAAAAIAAAQ9Db29sL01vZHVsZURhdGEKAxP0KjJrzzOBN4Mulq8gAgMLAAUA7YMBAAAAAIAAAQRDb29sCgMT9Coya88zgTcdd1ZRAwUEAA=="]
    func rar(_ s: Sandbox, _ kind: String, as name: String) throws -> URL { let out = s.root.appending(path: name); try #require(Data(base64Encoded: Self.rars[kind]!)).write(to: out); return out }
    @Test(arguments: ["rar5", "rar4"]) func installsFromRar(kind: String) throws {
        let s = Sandbox(), mod = try ModInstaller(s.paths, discard: { try FileManager.default.removeItem(at: $0) }).install(rar(s, kind, as: "Cool-12-1-0-1770011214.rar"))
        #expect(mod.map(\.mod.id) == ["Cool"]); #expect(try String(contentsOf: mod[0].mod.folder.appending(path: "ModuleData/Türkçe.xml"), encoding: .utf8).count == 1911)
    }
    /// A mod must arrive whole or not at all.
    @Test(arguments: [("rar4-solid", "a.rar"), ("rar5-password", "a.rar"), ("rar5", "a.part3.rar"), ("rar5", "A.Part01.RAR")]) func refusesRarsItCannotReadInFull(kind: String, name: String) throws {
        let s = Sandbox(); #expect(throws: ModInstaller.Failure.unreadableArchive) { try ModInstaller(s.paths, discard: { try FileManager.default.removeItem(at: $0) }).install(rar(s, kind, as: name)) }
        #expect(Library.scan(s.paths).mods.isEmpty)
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
        try write("\"AppState\"\n{\n\t\"StateFlags\"\t\t\"1026\"\n\t\"buildid\"\t\t\"0\"\n\t\"BytesToDownload\"\t\t\"1000000\"\n\t\"BytesDownloaded\"\t\t\"500000\"\n\t\t\"BytesToDownload\"\t\t\"5\"\n}", s.paths.manifest)
        try write(String(repeating: "x", count: 900_000), s.paths.downloading.appending(path: "reserved.bin"))      // Steam takes the room first: no progress
        #expect(SetupState.read(s.paths).download?.fraction == 0.5); #expect(!SetupState.read(s.paths).game)
        try write("\t\"StateFlags\"\t\t\"4\"", s.paths.manifest); #expect(!SetupState.read(s.paths).game)  // the program must exist too
        try write("", s.paths.gameBin.appending(path: "Bannerlord.exe")); #expect(SetupState.read(s.paths).game)
    }
    @Test func steamUpdateReadsAnyLanguage() throws {
        let s = Sandbox(), log = s.paths.steam.appending(path: "logs/bootstrap_log.txt"); #expect(SetupState.steamUpdate(s.paths) == nil)
        try write("[2026-12-24 02:35:09] Güncelleme indiriliyor (94,079 / 188,158 KB)...\n", log); #expect(SetupState.steamUpdate(s.paths) == 0.5)
        try write("x\n[1] Downloading update (1.000 of?) \n", log); #expect(SetupState.steamUpdate(s.paths) == nil)
        // Steam's own sentences in the app's languages
        for line in ["Downloading update (870 of 3,480 KB)...", "Update wird heruntergeladen (870 von 3.480 KB) …", "Téléchargement : (870 sur 3\u{202F}480 Ko)", "Download in corso (870 di 3.480 KB)...", "Descargando archivos (870 de 3.480 KB)...", "Baixando atualização (870 de 3.480 KB)...", "Pobieranie aktualizacji (870 z 3\u{A0}480 KB)…", "Загрузка обновления (870 из 3 480 КБ)...", "更新をダウンロード中（870 / 3,480 KB）...", "업데이트 다운로드 중...(870/3,480KB)", "正在下载更新 (已下载 870，共 3,480 KB)...", "正在下載更新（已下載 870 KB，共 3,480 KB）…"] {
            try write("[2026-12-24 02:35:09] \(line)\n", log); #expect(SetupState.steamUpdate(s.paths) == 0.25, "\(line)")
        }
        // A new Steam comes in two parts and must not start again from zero in the middle
        let first = "[2026-12-24 18:04:30] Güncelleme indiriliyor (0 / 336 229 KB)...\n[2026-12-24 18:06:00] Güncelleme indiriliyor (336 229 / 336 229 KB)...\n"; try write("[2026-12-23 10:00:00] x (5 / 10 KB)\n" + first, log); #expect(abs((SetupState.steamUpdate(s.paths) ?? 0) - 0.567) < 0.001)
        try write(first + "[2026-12-24 18:07:10] Güncelleme indiriliyor (0 / 256 733 KB)...\n", log); #expect(abs((SetupState.steamUpdate(s.paths) ?? 0) - 0.567) < 0.001); try write(first + "[2026-12-24 18:09:30] Güncelleme indiriliyor (256 733 / 256 733 KB)...\n", log); #expect(SetupState.steamUpdate(s.paths) == 1)
        try write("[2026-12-24 02:36:58] Verification complete\n", log); #expect(SetupState.steamUpdate(s.paths) == nil)
    }
    @Test func signInFollowsTheLastLine() throws {
        let s = Sandbox(), log = s.paths.steam.appending(path: "logs/connection_log.txt")
        try write("[1] [Logging On, 4, 3] x\n[2] [Logged On, 4, 3] ok\n[3] CClientJob: cached\n", log); #expect(SetupState.read(s.paths).signedIn)
        try write("[2] [Logged On, 4, 3] ok\n[4] [Logged Off, 4, 0] 'Session Replaced'\n", log); #expect(!SetupState.read(s.paths).signedIn)
    }
    /// A Steam that was closed leaves "Logged On" as its last word.
    @Test func anOldSignInDoesNotCount() throws {
        let s = Sandbox(), log = s.paths.steam.appending(path: "logs/connection_log.txt"), old = "[1] [Logged On, 4, 3] ok\n"
        try write(old, log); let size = SetupState.signInLogSize(s.paths); #expect(size == old.utf8.count); #expect(SetupState.signedIn(s.paths)); #expect(!SetupState.signedIn(s.paths, after: size))
        try write(old + "[2] [Logging On, 4, 3] x\n", log); #expect(!SetupState.signedIn(s.paths, after: size)); try write(old + "[2] [Logging On, 4, 3] x\n[3] [Logged On, 4, 3] ok\n", log); #expect(SetupState.signedIn(s.paths, after: size))
        try write("[9] [Logged On] y\n", log); #expect(SetupState.signedIn(s.paths, after: 500))   // Steam began a new file
    }
    @Test func aSignInPageThatNeverCameIsNoticed() throws {
        let s = Sandbox(), log = s.paths.steam.appending(path: "logs/webhelper.txt"), old = "[1] webhelper launched pid: 1\n[1] LoadEnd\n"; #expect(!SetupState.hasNoSignInPage(s.paths, after: 0))
        try write(old, log); let size = SetupState.browserLogSize(s.paths); #expect(!SetupState.hasNoSignInPage(s.paths, after: size)); try write(old + "[2] webhelper launched pid: 2\n", log); #expect(SetupState.hasNoSignInPage(s.paths, after: size))
        try write(old + "[2] webhelper launched pid: 2\n[2] STARTUP LoadEnd t=5\n", log); #expect(!SetupState.hasNoSignInPage(s.paths, after: size))
    }
    @Test func gameInAnotherLibraryIsNoticed() throws {
        let s = Sandbox(), disk = s.root.appending(path: "disk"), dos = s.paths.home.appending(path: "prefix/dosdevices"); try FileManager.default.createDirectory(at: dos, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: dos.appending(path: "d:"), withDestinationURL: disk)
        try write("\"0\"\n{\n\"path\"\t\t\"C:\\\\Program Files (x86)\\\\Steam\"\n}\n\"1\"\n{\n\"path\"\t\t\"D:\\\\Steam Games\"\n}", s.paths.steamApps.appending(path: "libraryfolders.vdf")); #expect(SetupState.otherLibrary(s.paths) == nil)
        try write("x", disk.appending(path: "Steam Games/steamapps/appmanifest_261550.acf")); #expect(SetupState.otherLibrary(s.paths) == "D:\\Steam Games")
    }
    @Test func downloadWithoutASizeStillCountsAsStarted() throws {
        let s = Sandbox(); #expect(!SetupState.read(s.paths).gameStarted); try write("\t\"StateFlags\"\t\t\"1026\"\n\t\"buildid\"\t\t\"0\"\n\t\"BytesToDownload\"\t\t\"0\"", s.paths.manifest)
        let state = SetupState.read(s.paths); #expect(state.gameStarted); #expect(!state.gameRequested); #expect(state.download == nil)
    }
    /// Steam's own record from 28 December 2026, on a disk with 46 GB left.
    @Test func saysWhenSteamHasNoRoom() throws {
        let s = Sandbox()
        func needed(_ flags: Int, _ result: Int) throws -> Int? {
            try write("\t\"StateFlags\"\t\t\"\(flags)\"\n\t\"buildid\"\t\t\"0\"\n\t\"UpdateResult\"\t\t\"\(result)\"\n\t\"BytesToDownload\"\t\t\"49705253952\"\n\t\"BytesDownloaded\"\t\t\"0\"\n\t\"BytesToStage\"\t\t\"64261488525\"\n\t\"BytesStaged\"\t\t\"1000\"", s.paths.manifest)
            return SetupState.read(s.paths).roomNeeded
        }
        #expect(try needed(1554, 12) == 64_261_487_525); #expect(try needed(1042, 12) == nil); #expect(try needed(1554, 0) == nil); #expect(try needed(1042, 0) == nil)
    }
    #if arch(arm64)
    @Test func setupAsksForRoomSteamCanUse() throws {
        func check(macOS: Int, empty: Int) throws -> (Int32, String) {
            let s = Sandbox(), p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.standardOutput = out
            p.arguments = [URL(filePath: #filePath).appending(path: "../../../Resources/setup.sh").standardizedFileURL.path, "check"]
            p.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "APP_HOME": s.paths.home.path, "FREE_GB": "\(macOS)", "EMPTY_NOW_GB": "\(empty)"]
            try p.run(); let text = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit(); return (p.terminationStatus, text)
        }
        let full = try check(macOS: 50, empty: 40); #expect(full.0 == SetupFailure.diskFull.rawValue); #expect(full.1.contains("@free 50"))
        let later = try check(macOS: 100, empty: 46); #expect(later.0 == SetupFailure.notEmptyEnough.rawValue); #expect(later.1.contains("@free 46"))
        let room = try check(macOS: 100, empty: 90).0; #expect(room == 0 || room == SetupFailure.noRosetta.rawValue)
    }
    #endif
    /// The download starts without Steam's question because the game is on its list before Steam opens. A record Steam has
    /// taken up is never touched; one it ignored makes room for the question. With a stand-in for Wine that notes its calls.
    @Test(.timeLimit(.minutes(1))) func gameIsRequestedBeforeSteamOpens() async throws {
        let s = Sandbox(), wine = s.paths.runtime.appending(path: "bin/wine"), calls = s.root.appending(path: "calls")
        try write("#!/bin/sh\necho \"$*\" >> '\(calls.path)'\n", wine); try s.standIn(wine); try write("", s.paths.steam.appending(path: "steam.exe"))
        let engine = Engine(paths: s.paths, script: URL(filePath: #filePath).appending(path: "../../../Resources/engine.sh").standardizedFileURL)
        func run(_ start: () throws -> Process) async throws -> String {
            try? FileManager.default.removeItem(at: calls); let p = try start(); while p.isRunning { try await Task.sleep(for: .milliseconds(20)) }
            for _ in 0..<100 { if let t = try? String(contentsOf: calls, encoding: .utf8), t.contains("steam.exe") { return t }; try await Task.sleep(for: .milliseconds(20)) }; return ""
        }
        #expect(try await run { try engine.beginDownload() }.contains("-no-cef-sandbox -silent"));      // silent: only the sign-in shows
        var state = SetupState.read(s.paths); #expect(state.gameRequested); #expect(!state.gameStarted)
        let ours = try String(contentsOf: s.paths.manifest, encoding: .utf8); #expect(ours.contains("\"installdir\"\t\t\"Mount & Blade II Bannerlord\"")); #expect(ours.contains("\"StateFlags\"\t\t\"1026\""))
        #expect(try await run(engine.installGame).contains("steam://install/261550")); #expect(!FileManager.default.fileExists(atPath: s.paths.manifest.path))
        let steams = ours.replacingOccurrences(of: "1026", with: "1042").replacingOccurrences(of: "}", with: "\t\"buildid\"\t\t\"0\"\n}"); try write(steams, s.paths.manifest)
        _ = try await run { try engine.beginDownload() }; _ = try await run { try engine.beginDownload(again: true) }; _ = try await run(engine.installGame); #expect(try String(contentsOf: s.paths.manifest, encoding: .utf8) == steams); state = SetupState.read(s.paths); #expect(state.gameStarted)
        // Paused for want of room: Steam would never go on by itself
        let paused = steams.replacingOccurrences(of: "1042", with: "1554").replacingOccurrences(of: "}", with: "\t\"UpdateResult\"\t\t\"12\"\n}"); try write(paused, s.paths.manifest)
        _ = try await run { try engine.beginDownload(again: true) }
        #expect(try String(contentsOf: s.paths.manifest, encoding: .utf8) == paused.replacingOccurrences(of: "1554", with: "1042").replacingOccurrences(of: "\"12\"", with: "\"0\""))
    }
    @Test func aMissingDiskIsNamed() {
        #expect(Paths(home: URL(fileURLWithPath: "/Volumes/No Such Disk 9/BannerlordML")).missingDisk == "No Such Disk 9"); #expect(Paths(home: URL(fileURLWithPath: "/Users/x/BannerlordML")).missingDisk == nil)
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

@Suite struct Endings {
    /// `Process.waitUntilExit` now and then missed the end of a program and waited for ever. Setup then stood still after a finished step.
    @Test(.timeLimit(.minutes(1))) func everyStepIsSeenToEnd() async throws {
        let s = Sandbox(), script = s.root.appending(path: "s.sh"); try FileManager.default.createDirectory(at: s.root, withIntermediateDirectories: true)
        try "echo '@done'; [ \"$1\" = bad ] && exit 21; exit 0".write(to: script, atomically: true, encoding: .utf8)
        let runner = SetupRunner(paths: s.paths, script: script)
        try await withThrowingTaskGroup(of: Void.self) { g in
            for i in 0..<400 {
                if i >= 12 { try await g.next() }
                g.addTask { if i % 2 == 0 { for try await _ in runner.run("ok") {} } else { _ = Engine.isGameRunning() } }
            }
            try await g.waitForAll()
        }
    }
}

@Suite struct Tuning {
    let airM1 = MacInfo(chip: "Apple M1", gpuCores: 7, performanceCores: 4, memoryGB: 8, displayWidth: 1440, displayHeight: 900)
    let airM4 = MacInfo(chip: "Apple M4", gpuCores: 10, performanceCores: 4, memoryGB: 24, displayWidth: 1920, displayHeight: 1080)
    let proM3 = MacInfo(chip: "Apple M3 Pro", gpuCores: 18, performanceCores: 6, memoryGB: 18, displayWidth: 1512, displayHeight: 982)
    let studio = MacInfo(chip: "Apple M4 Max", gpuCores: 40, performanceCores: 12, memoryGB: 64, displayWidth: 2560, displayHeight: 1440)
    /// With the numbers from the first evening on an M4: map 41 FPS, a siege at 42, field battles at 57.
    @Test func adviceFollowsWhatWasMeasured() throws {
        typealias Part = PlaySession.Part
        var s = GameSettings.recommended(.balanced, for: airM4); s.resolutionScale = 85; s.battleSize = 2
        func advice(_ map: Part?, _ battle: Part?, before: PlaySession.Run? = nil, now: GameSettings? = nil) -> Advice? { Advice.make(PlaySession(date: .now, settings: s, map: map, battle: battle, before: before), now: now ?? s) }
        func part(_ average: Int, _ low: Int = 40, _ seconds: Int = 200) -> Part { Part(seconds: seconds, average: average, low: low) }
        #expect(advice(part(41), part(57))?.change == .resolution(from: 85, to: 75)); #expect(advice(part(41), part(57))?.reason == .slowMap(41))
        #expect(advice(part(49), part(42))?.change == .soldiers(from: 400, to: 300)); #expect(advice(nil, part(42))?.settings.battleSize == 1)
        #expect(advice(part(41), part(42))?.reason == .slowMap(41))                                      // resolution helps both
        #expect(advice(part(57), part(57, 27)) == nil); #expect(advice(part(57), part(57, 25, 600))?.reason == .slowBattles(57))      // slow moments of a short session are loading
        #expect(advice(part(30, 20, 60), nil) == nil); #expect(advice(nil, nil) == nil); #expect(Advice.make(nil, now: s) == nil)
        var other = s; other.resolutionScale = 75; #expect(advice(part(30), nil, now: other) == nil)     // already changed: play first
        // Lowering the resolution from 95 to 85 did nothing, so the next step is another one. When it helped, it goes on.
        var was = s; was.resolutionScale = 95
        #expect(advice(part(41), nil, before: .init(settings: was, map: part(40), battle: nil))?.change == .effects); #expect(advice(part(41), nil, before: .init(settings: was, map: part(33), battle: nil))?.change == .resolution(from: 85, to: 75))
        // Memory comes first, and only when it was short for a good part of the time
        func squeezed(_ share: Double, _ g: GameSettings) -> Advice? { Advice.make(PlaySession(date: .now, settings: g, map: part(41), battle: nil, memoryShort: share), now: g) }
        #expect(squeezed(0.6, s)?.reason == .lowMemory); #expect(squeezed(0.6, s)?.settings.textureBudget == s.textureBudget - 1); #expect(squeezed(0.1, s)?.reason == .slowMap(41)); var plain = s; plain.textureBudget = 0; plain.textures = 0; #expect(squeezed(0.6, plain)?.reason == .slowMap(41))
        // Room to spare: only after a long steady session, and never back to what was given up
        #expect(advice(part(60, 58, 400), part(59, 56, 400))?.change == .resolution(from: 85, to: 95)); #expect(advice(part(60, 58, 400), nil) == nil); #expect(advice(part(60, 58, 400), part(59, 40, 400)) == nil)
        #expect(advice(part(60, 58, 400), part(59, 56, 400), before: .init(settings: was, map: part(44), battle: nil)) == nil)
        // At the bottom there is nothing left to advise
        s.resolutionScale = 50; s.foliage = 0; s.shadows = 0; s.environment = 0; s.ambientOcclusion = false; s.battleSize = 0; #expect(advice(part(20), part(20)) == nil)
        s.frameCap = 30; #expect(advice(part(30, 28, 400), part(29, 27, 400)) == nil)
    }
    @Test func recommendationsFollowTheMac() {
        let a = GameSettings.recommended(.balanced, for: airM1), b = GameSettings.recommended(.balanced, for: airM4), c = GameSettings.recommended(.balanced, for: proM3), d = GameSettings.recommended(.balanced, for: studio)
        #expect(b.resolutionScale == 85); #expect(b.foliage == 1); #expect(!b.ambientOcclusion)   // what we measured and settled on
        #expect((60...75).contains(a.resolutionScale)); #expect(a.textures == 0); #expect(a.textureBudget == 0); #expect(b.textureBudget == 3); #expect(c.textureBudget == 2); #expect(c.resolutionScale == 100); #expect(d.resolutionScale == 100)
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

@Suite struct FirstStart {
    let mac = MacInfo(chip: "Apple M4", gpuCores: 10, performanceCores: 4, memoryGB: 24, displayWidth: 1470, displayHeight: 956)
    /// Seen on 1.5.7: without `first_time = 0` the game puts its own choice over these, with SMAA x2 and motion blur.
    @Test func gameStartsTunedAndInTheRightLanguage() throws {
        let s = Sandbox(), want = GameSettings.recommended(.balanced, for: mac); try want.prepareFirstStart(s.paths, mac: mac, language: "tr")
        let engine = try String(contentsOf: s.paths.engineConfig, encoding: .utf8), game = try String(contentsOf: s.paths.gameConfig, encoding: .utf8)
        for line in ["first_time = 0", "antialiasing_technique = 2", "postfx_motion_blur = 0", "enable_dynamic_resolution_scale = 0", "display_width = 1470", "display_height = 956", "display_mode = 1"] { #expect(engine.contains(line + "\r\n"), "\(line)") }
        #expect(game.contains("Language=Türkçe\r\n")); #expect(GameSettings.read(s.paths) == want)
        let keys = engine.split(whereSeparator: \.isNewline).map { $0.prefix { $0 != " " } }; #expect(Set(keys).count == keys.count)
    }
    @Test func neverOverTheGamesOwnFiles() throws {
        let s = Sandbox(); try FileManager.default.createDirectory(at: s.paths.engineConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "mine".write(to: s.paths.engineConfig, atomically: true, encoding: .utf8); try GameSettings.recommended(.sharp, for: mac).prepareFirstStart(s.paths, mac: mac, language: "xx")
        #expect(try String(contentsOf: s.paths.engineConfig, encoding: .utf8) == "mine"); #expect(try String(contentsOf: s.paths.gameConfig, encoding: .utf8).hasPrefix("Language=English\r\n"))
    }
    @Test func onlyANormalQuitCounts() throws {
        let s = Sandbox(); #expect(!GameSettings.gameQuitNormally(s.paths)); try FileManager.default.createDirectory(at: s.paths.engineConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
        for (v, good) in [("0", false), ("1", true)] { try "first_time = 0\r\nsafely_exited = \(v)\r\n".write(to: s.paths.engineConfig, atomically: true, encoding: .utf8); #expect(GameSettings.gameQuitNormally(s.paths) == good) }
    }
    @Test func everyAppLanguageHasAGameLanguage() throws {
        let folder = URL(filePath: #filePath).appending(path: "../../../Resources").standardizedFileURL
        let codes = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".lproj") }.map { String($0.dropLast(6)) }; #expect(Set(codes) == Set(GameSettings.languages.keys))
    }
}

@Suite struct Sessions {
    /// One log line per second, as Apple's overlay writes it: frame number, two memory figures, then pairs of frame time and GPU time.
    func frames(_ from: Int, _ count: Int, ms: Double) -> [String] { (from..<from + count).map { t in let c = String(format: "%02d:%02d:%02d", t / 3600 % 24, t / 60 % 60, t % 60); return "2026-12-24 \(c).500 wine[1:2] metal-HUD: 9,100.00,200.00," + Array(repeating: String(format: "%.2f,0.00", ms), count: Int(1000 / ms)).joined(separator: ",") } }
    @Test func mapAndBattlesApartWithoutLoading() throws {
        let game = "[10:00:00.000] X.GauntletInitialScreen::HandleResume \n[10:01:00.000] SandBox.View.Map.MapScreen::HandleResume \n[10:03:00.000] T.View.Screens.MissionScreen::HandleResume \n[10:05:00.000] SandBox.View.Map.MapScreen::HandleResume \n"
        let m = 36_060, parts: [[String]] = [["@game-start"], frames(m - 60, 60, ms: 10), frames(m, 10, ms: 200), frames(m + 10, 110, ms: 20), frames(m + 120, 110, ms: 25), frames(m + 230, 10, ms: 50), ["@game-end"]]
        let log = parts.flatMap { $0 }
        let r = PlaySession.measure(frameLog: log.joined(separator: "\n"), gameLog: game)
        let map = try #require(r.map), battle = try #require(r.battle); #expect(map.average == 50); #expect((36...38).contains(battle.average)); #expect(battle.low == 20)
    }
    /// Behind another program the game draws less on purpose. That is no slow Mac.
    @Test func leavesOutTheTimeBehindOthers() throws {
        let log = frames(36_010, 60, ms: 20) + ["@behind"] + frames(36_070, 60, ms: 33) + ["@front"] + frames(36_130, 60, ms: 20)
        let map = try #require(PlaySession.measure(frameLog: log.joined(separator: "\n"), gameLog: "[10:00:00.000] A.MapScreen::HandleResume").map); #expect(map.average == 50); #expect(map.low == 50)
    }
    @Test func pastMidnightAndTooShort() {
        let r = PlaySession.measure(frameLog: frames(86_350, 100, ms: 20).joined(separator: "\n"), gameLog: "[23:59:00.000] A.MapScreen::HandleResume"); #expect(r.map?.average == 50)
        #expect(PlaySession.measure(frameLog: frames(40, 20, ms: 20).joined(separator: "\n"), gameLog: "[00:00:10.000] A.MapScreen::HandleResume").map == nil)
        #expect(PlaySession.measure(frameLog: "", gameLog: "").battle == nil)
    }
    @Test func remembersWhatItWasBeforeAChange() throws {
        let s = Sandbox(); func put(_ t: String, _ u: URL) throws { try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try t.write(to: u, atomically: true, encoding: .utf8) }
        let old = GameSettings.recommended(.sharp, for: .init(chip: "Apple M4", gpuCores: 10, performanceCores: 4, memoryGB: 24, displayWidth: 1920, displayHeight: 1080)); var new = old; new.resolutionScale = 70
        func play(_ ms: Double, _ settings: GameSettings) throws -> PlaySession? { try put("[10:00:00.000] A.MapScreen::HandleResume", s.paths.gameLogs.appending(path: "rgl_log_7.txt")); try put(frames(36_000, 100, ms: ms).joined(separator: "\n"), s.paths.logFile); return PlaySession.record(s.paths, settings: settings) }
        #expect(try play(25, old)?.before == nil); let second = try #require(try play(20, new)); #expect(second.map?.average == 50); #expect(second.before?.map?.average == 40); #expect(second.before?.settings == old)
        #expect(try play(18, new)?.before?.settings == old); #expect(PlaySession.last(s.paths)?.before?.map?.average == 40)
        try put(#"{"date":819814628.2,"resolutionScale":100,"map":{"average":60,"seconds":39,"low":57}}"#, s.paths.sessionFile); #expect(PlaySession.last(s.paths)?.map?.average == 60)      // written by an earlier version
    }
    @Test func lastStepIsFoundBehindHoursOfFrames() throws {
        let s = Sandbox(); try FileManager.default.createDirectory(at: s.paths.logFile.deletingLastPathComponent(), withIntermediateDirectories: true); let e = Engine(paths: s.paths, script: s.root)
        try ("@prepare\n@game-start\n" + frames(0, 900, ms: 16).joined(separator: "\n")).write(to: s.paths.logFile, atomically: true, encoding: .utf8); #expect(e.lastStep() == .gameStart)
        let f = try FileHandle(forWritingTo: s.paths.logFile); try f.seekToEnd(); try f.write(contentsOf: Data("\n@game-end\n".utf8)); #expect(e.lastStep() == .gameEnd)
        try "@game-start\nUnhandled Exception:\r\n  at X\r\n@game-end\n".write(to: s.paths.logFile, atomically: true, encoding: .utf8); #expect(e.lastStep() == .gameEnd)      // a crash ends its lines the Windows way
    }
    @Test func runtimeIsReadFromTheTopOfTheLog() throws {
        let s = Sandbox(); try FileManager.default.createDirectory(at: s.paths.logFile.deletingLastPathComponent(), withIntermediateDirectories: true); let e = Engine(paths: s.paths, script: s.root); #expect(e.lastRuntime() == nil)
        func log(_ t: String) throws -> Engine.Runtime? { try (t + "\n" + frames(0, 900, ms: 16).joined(separator: "\n")).write(to: s.paths.logFile, atomically: true, encoding: .utf8); return e.lastRuntime() }
        #expect(try log("@prepare\n@game-start\n@runtime own") == .own); #expect(try log("@game-start\n@runtime own\n@no-runtime coreclr.dll 0000007e\r\n@runtime mono") == .mono); #expect(try log("@prepare") == nil)
        #expect(e.lastExit() == nil); let f = try FileHandle(forWritingTo: s.paths.logFile); try f.seekToEnd(); try f.write(contentsOf: Data("\n@exit 1\n@game-end\n".utf8)); #expect(e.lastExit() == 1); #expect(e.lastStep() == .gameEnd)
    }
    @Test func fastEngineNeedsHarmonyBuiltForIt() throws {
        let s = Sandbox(); s.module("Bannerlord.Harmony", in: s.paths.modules, dlls: ["0Harmony.dll"]); let clr = s.paths.gameBin.appending(path: "Microsoft.NETCore.App/coreclr.dll"); let e = Engine(paths: s.paths, script: s.root), core = s.paths.modules.appending(path: "Bannerlord.Harmony/bin/Gaming.Desktop.x64_Shipping_Client")
        var env = e.environment(library: Library.scan(s.paths), stats: .off, runtime: .own); #expect(env["OWN_RUNTIME"] == "1"); #expect(env["HARMONY_CORE"] == nil); #expect(env["HARMONY_BIN"]?.hasSuffix("Win64_Shipping_Client") == true)
        try FileManager.default.createDirectory(at: core, withIntermediateDirectories: true); try Data().write(to: core.appending(path: "0Harmony.dll"))
        env = e.environment(library: Library.scan(s.paths), stats: .off, runtime: .own); #expect(env["HARMONY_CORE"]?.hasSuffix("Gaming.Desktop.x64_Shipping_Client") == true); #expect(e.environment(library: Library.scan(s.paths), stats: .off)["OWN_RUNTIME"] == "0")
        let lib = Library.scan(s.paths); #expect(!e.canUseOwnRuntime(lib, modded: true)); try FileManager.default.createDirectory(at: clr.deletingLastPathComponent(), withIntermediateDirectories: true); try Data().write(to: clr)
        #expect(e.canUseOwnRuntime(lib, modded: true)); try FileManager.default.removeItem(at: core); #expect(!e.canUseOwnRuntime(lib, modded: true)); #expect(e.canUseOwnRuntime(lib, modded: false))
    }
    @Test func anUpdatedModIsWorthAnotherTry() {
        let s = Sandbox(); s.module("A", in: s.paths.modules, version: "v1.0.0"); s.module("B", in: s.paths.modules, version: "v1.0.0"); let old = Library.scan(s.paths).mods
        #expect(Engine.fingerprint(old, game: nil) == Engine.fingerprint(old.reversed(), game: nil)); #expect(Engine.fingerprint(old, game: nil) != Engine.fingerprint([old[0]], game: nil))
        s.module("B", in: s.paths.modules, version: "v1.0.1"); #expect(Engine.fingerprint(Library.scan(s.paths).mods, game: nil) != Engine.fingerprint(old, game: nil))
    }
    @Test func saveNamesReachTheGameWhole() throws {
        let s = Sandbox(); s.save("save001.sav", modules: "Native"); s.save("my save.sav", modules: "Native"); let e = Engine(paths: s.paths, script: s.root), plan = LoadPlan.make(library: Library.scan(s.paths), enabled: [])
        let last = SaveFile.all(s.paths).map { e.arguments(plan: plan, withMods: false, save: $0).suffix(2) }.map(Array.init); #expect(Set(last) == [["/continuesave", "save001"], ["/continuesave", "\"my save\""]])
        #expect(e.arguments(plan: plan, withMods: false)[1] == "Bannerlord.exe"); #expect(e.arguments(plan: plan, withMods: false, save: SaveFile.all(s.paths)[0])[1].contains("BLSE"))
    }
}

@Suite struct Hunting {
    /// Plays a game that crashes as soon as `bad` is loaded together with `need`.
    func hunt(_ mods: [String], bad: String?, need: String? = nil, always: Bool = false) async throws -> (CrashHunt.Outcome, Int) {
        var starts = 0
        let o = try await CrashHunt.run(mods) { on in starts += 1; return !always && !(bad.map(on.contains) ?? false && need.map(on.contains) ?? true) }
        return (o, starts)
    }
    @Test func findsEveryPossibleCulprit() async throws {
        for n in 1...17 { let mods = (0..<n).map { "m\($0)" }; for bad in mods { let (o, starts) = try await hunt(mods, bad: bad); #expect(o == .culprit(bad)); #expect(starts <= CrashHunt.expectedStarts(n)) } }
    }
    @Test func twoThatOnlyCrashTogether() async throws { let r = try await hunt(["a", "b", "c", "d", "e"], bad: "b", need: "d"); #expect(r.0 == .culprit("d")) }   // the one whose arrival brings it down
    @Test func nothingToFind() async throws {
        #expect(try await hunt(["a", "b"], bad: nil).0 == .startsFine); #expect(try await hunt(["a", "b"], bad: nil, always: true).0 == .crashesWithoutMods); #expect(try await hunt([], bad: nil).0 == .startsFine)
    }
    @Test func librariesAndTheGameAreNoSuspects() {
        let s = Sandbox(); for id in ModInfo.libraries { s.module(id, in: s.paths.workshop) }; s.module("B", in: s.paths.modules, deps: ["A"]); s.module("A", in: s.paths.modules)
        let lib = Library.scan(s.paths), plan = LoadPlan.make(library: lib, enabled: ["B", "A"] + ModInfo.libraries); #expect(CrashHunt.suspects(plan: plan, library: lib) == ["A", "B"])   // needs first
    }
}

@Suite struct Sharing {
    @Test func aListTravelsWithoutTheMods() throws {
        let s = Sandbox(); s.module("Work", in: s.paths.workshop, folder: "2859238197", name: "Diplomacy", version: "v1.5.7"); s.module("Hand", in: s.paths.modules, extra: #"<Url value="https://www.nexusmods.com/mountandblade2bannerlord/mods/1"/>"#)
        let lib = Library.scan(s.paths), list = SharedList(name: "Kuzey / Ordusu", library: lib, order: LoadPlan.make(library: lib, enabled: ["Work", "Hand"]).order)
        #expect(list.mods.map(\.id).sorted() == ["Hand", "Work"]); #expect(list.game == "1.5.7"); #expect(list.mods.first { $0.id == "Work" }?.workshop == "2859238197")
        let back = try #require(SharedList.read(list.data())); #expect(back == list); #expect(back.missing(in: lib).isEmpty); #expect(back.missing(in: Library()).count == 2)
        #expect(list.text.contains("Diplomacy v1.5.7  https://steamcommunity.com/sharedfiles/filedetails/?id=2859238197")); #expect(!String(decoding: try list.data(), as: UTF8.self).contains(NSUserName()))
    }
    @Test func strangersFilesAreCleaned() throws {
        func read(_ mods: String, format: Int = 1) -> SharedList? { SharedList.read(Data(#"{"format":\#(format),"name":"a\nb","mods":[\#(mods)]}"#.utf8)) }
        let l = try #require(read(#"{"id":"Ok.Mod","name":"Ok","version":"v1","workshop":"12;rm","page":"https://evil.example/x"},{"id":"../../x","name":"","version":""},{"id":"Ok.Mod","name":"twice","version":""},{"id":"N","name":"N","version":"","workshop":"123","page":"https://www.nexusmods.com/x"}"#))
        #expect(l.name == "a b"); #expect(l.mods.map(\.id) == ["Ok.Mod", "N"]); #expect(l.mods[0].workshop == nil && l.mods[0].page == nil); #expect(l.mods[1].workshop == "123" && l.mods[1].page != nil)
        #expect(read(#"{"id":"A","name":"","version":""}"#, format: 2) == nil); #expect(read("") == nil); #expect(SharedList.read(Data("not json".utf8)) == nil)
    }
}

@Suite struct NexusMods {
    func file(_ id: Int, _ name: String, _ version: String, _ category: Int, _ date: Int) -> Nexus.File { Nexus.File(fileId: id, name: name, version: version, categoryId: category, date: date, modId: nil) }
    @Test func numbersFromNamesAndPages() {
        #expect(Nexus.modID(fileName: "CharacterDevelopmentEditor-9953-1-3-13-1770011214.zip") == 9953); #expect(Nexus.modID(fileName: "RBM - Main-791-4-8-6-1770011214 (2).7z") == 791); #expect(Nexus.modID(fileName: "Take 2 Perks-12-b1-5-7-0-1770011214.RAR") == 12)
        #expect(Nexus.modID(fileName: "SomeMod-1.2.zip") == nil); #expect(Nexus.modID(fileName: "x-9953-1-3-1770011214.zip.part") == nil)
        #expect(Nexus.modID(page: URL(string: "https://www.nexusmods.com/mountandblade2bannerlord/mods/3700?tab=files")) == 3700); #expect(Nexus.modID(page: URL(string: "https://www.nexusmods.com/skyrim/mods/3700")) == nil); #expect(Nexus.modID(page: URL(string: "https://nexusmods.com.evil.example/mountandblade2bannerlord/mods/1")) == nil)
    }
    @Test func updatesFollowTheInstalledFile() {
        let files = [file(1, "Main", "1.0", 4, 100), file(2, "Main", "1.1", 1, 200), file(3, "Main for RBM", "1.0", 1, 150), file(4, "Texture pack", "9.0", 3, 300)]
        #expect(Nexus.newer(than: NexusLink(mod: 9, file: 1), version: "1.0", in: files)?.fileId == 2)       // replaced by its author
        #expect(Nexus.newer(than: NexusLink(mod: 9, file: 2), version: "1.1", in: files) == nil); #expect(Nexus.newer(than: NexusLink(mod: 9, file: 3), version: "1.0", in: files) == nil)   // another flavour is no update
        #expect(Nexus.newer(than: NexusLink(mod: 9, file: 4), version: "9.0", in: files) == nil); #expect(Nexus.newer(than: NexusLink(mod: 9, file: 77, date: 160), version: "?", in: files)?.fileId == 2)   // deleted there
        #expect(Nexus.newer(than: NexusLink(mod: 9), version: "v1.0.5", in: files)?.fileId == 2); #expect(Nexus.newer(than: NexusLink(mod: 9), version: "v1.1.0", in: files) == nil); #expect(Nexus.newer(than: NexusLink(mod: 9), version: "latest", in: files) == nil)
    }
    @Test func onlyTheFinishedDownloadOfThatMod() throws {
        let s = Sandbox(), d = s.root.appending(path: "Downloads"), begin = Date().addingTimeInterval(-5); try FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        for f in ["A-9953-1-0-1770011214.zip.crdownload", "B-12-1-0-1770011214.zip", "holiday.zip"] { try Data("x".utf8).write(to: d.appending(path: f)) }; try Data().write(to: d.appending(path: "A-9953-1-0-1770011214.zip"))
        #expect(try Nexus.arrival(of: 9953, in: d, since: begin) == nil); try Data("x".utf8).write(to: d.appending(path: "A-9953-1-0-1770011214.zip")); #expect(try Nexus.arrival(of: 9953, in: d, since: begin)?.lastPathComponent == "A-9953-1-0-1770011214.zip")
        #expect(try Nexus.arrival(of: 9953, in: d, since: Date().addingTimeInterval(60)) == nil); #expect(throws: (any Error).self) { try Nexus.arrival(of: 1, in: s.root.appending(path: "nowhere"), since: begin) }
    }
    @Test func fingerprintAndMemory() throws {
        let s = Sandbox(), f = s.root.appending(path: "f"); try Data("abc".utf8).write(to: f); #expect(try Nexus.md5(f) == "900150983cd24fb0d6963f7d28e17f72")
        try NexusLink.save(["A": NexusLink(mod: 1, file: 2, date: 3)], s.paths); #expect(NexusLink.load(s.paths) == ["A": NexusLink(mod: 1, file: 2, date: 3)])
        s.module("Hand", in: s.paths.modules); let lib = Library.scan(s.paths); #expect(SharedList(name: "x", library: lib, order: ["Hand"], links: ["Hand": NexusLink(mod: 77)]).mods[0].page == Nexus.page(77))
    }
    @Test func managerLinks() throws {
        let l = try #require(NexusDownload(URL(string: "nxm://mountandblade2bannerlord/mods/9953/files/55163?key=aB-_9&expires=1770099999&user_id=5")!)); #expect(l.isOurs && l.mod == 9953 && l.file == 55163 && l.key == "aB-_9" && l.expires == 1_770_099_999)
        #expect(NexusDownload(URL(string: "nxm://SkyrimSpecialEdition/mods/1/files/2")!)?.isOurs == false)
        for bad in ["https://mountandblade2bannerlord/mods/1/files/2", "nxm://mountandblade2bannerlord/collections/x/revisions/1", "nxm://mountandblade2bannerlord/mods/../files/2"] { #expect(NexusDownload(URL(string: bad)!) == nil, "\(bad)") }
    }
    /// Signing in, starting again, and being thrown out: with a stand-in that is as strict as Nexus.
    @Test(.timeLimit(.minutes(1))) func account() async throws {
        let nexus = try NexusStandIn(handingOut: URL(filePath: "/dev/null")), drawer = Drawer(), me = NexusAccount(appVersion: "1.2.3", address: nexus.oauth, store: drawer.store)
        #expect(await me.owner == nil); await #expect(throws: NexusAccount.Failure.signedOut) { _ = try await me.token() }
        let visit = NexusSignIn(address: nexus.oauth), owner = try await me.signIn(visit, answer: try await nexus.browser(visit)); #expect(owner == .init(name: "TestAccount", isPremium: false, id: 12345))
        let first = try await me.token(); #expect(try await me.token() == first)
        let later = NexusAccount(appVersion: "1.2.3", address: nexus.oauth, store: drawer.store); #expect(await later.owner == owner); #expect(try await later.token() == first)      // after a restart

        // Several at once share one renewal: a refresh token works only once.
        let all = try await withThrowingTaskGroup(of: String.self) { g in for _ in 0..<8 { g.addTask { try await later.token(insteadOf: first) } }; return try await g.reduce(into: Set()) { $0.insert($1) } }
        #expect(all.count == 1 && !all.contains(first)); #expect(try await nexus.test()["renewals"] == 1); #expect(try await later.token(insteadOf: first) == all.first)       // somebody else had already seen to it

        // A busy server signs nobody out. Nexus saying no does.
        for busy in ["503", "429", "403"] { try await nexus.test("status=" + busy); await #expect(throws: NexusAccount.Failure.noAnswer) { _ = try await later.token(insteadOf: all.first) }; #expect(await later.owner == owner) }
        try await nexus.test("status=&forget=all"); await #expect(throws: NexusAccount.Failure.signedOut) { _ = try await later.token(insteadOf: all.first) }
        #expect(await later.owner == nil && drawer.data == nil)

        // An hour later the token has run out, and the next one comes by itself.
        try await nexus.test("life=0"); let again = NexusSignIn(address: nexus.oauth); _ = try await later.signIn(again, answer: try await nexus.browser(again))
        let short = try await later.token(); #expect(try await later.token() != short)
        await later.signOut(); #expect(await later.owner == nil && drawer.data == nil); #expect(try await nexus.test()["revoked"] == 1)
    }
    @Test(.timeLimit(.minutes(1))) func onlyTheAnswerToThisVisit() async throws {
        let nexus = try NexusStandIn(handingOut: URL(filePath: "/dev/null")), drawer = Drawer(), me = NexusAccount(appVersion: "1.2.3", address: nexus.oauth, store: drawer.store), visit = NexusSignIn(address: nexus.oauth), other = NexusSignIn(address: nexus.oauth)
        #expect(visit.verifier.count == 43 && visit.verifier != other.verifier && visit.state != other.state); #expect(!visit.page.absoluteString.contains(visit.verifier))
        let answer = try await nexus.browser(visit)
        let nameless = URL(string: answer.absoluteString.replacingOccurrences(of: visit.state, with: "x"))!; await #expect(throws: NexusAccount.Failure.noAnswer) { _ = try await me.signIn(visit, answer: nameless) }                   // the right code, but not the answer we asked for
        await #expect(throws: NexusAccount.Failure.noAnswer) { _ = try await me.signIn(other, answer: answer) }                         // somebody else's answer
        let stolen = URL(string: answer.absoluteString.replacingOccurrences(of: visit.state, with: other.state))!; await #expect(throws: NexusAccount.Failure.noAnswer) { _ = try await me.signIn(other, answer: stolen) }      // and with the right name on it
        for bad in ["bannerlordml://nexus/callback", "bannerlordml://nexus/callback?state=\(visit.state)", "bannerlordml://nexus/callback?code=x&state="] { await #expect(throws: NexusAccount.Failure.noAnswer) { _ = try await me.signIn(visit, answer: URL(string: bad)!) } }
        try await nexus.test("answer=no"); let no = NexusSignIn(address: nexus.oauth), said = try await nexus.browser(no); await #expect(throws: NexusAccount.Failure.refused) { _ = try await me.signIn(no, answer: said) }
        #expect(await me.owner == nil && drawer.data == nil); #expect(try await nexus.test()["sign-ins"] == 0)
    }
    /// From the link to a mod in the list, on a Mac without the game.
    @Test(.timeLimit(.minutes(1))) func fromTheLinkToTheList() async throws {
        let s = Sandbox(), fm = FileManager.default, stage = s.root.appending(path: "stage"), archive = s.root.appending(path: "Better Loot-9953-1-0-1.zip")
        s.module("BetterLoot", in: stage, name: "Better Loot"); try fm.removeItem(at: s.paths.modules)
        let pack = Process(); pack.executableURL = URL(filePath: "/usr/bin/ditto"); pack.arguments = ["-c", "-k", "--keepParent", stage.appending(path: "BetterLoot").path, archive.path]; try pack.run(); pack.waitUntilExit()
        let nexus = try NexusStandIn(handingOut: archive), me = NexusAccount(appVersion: "1.2.3", address: nexus.oauth, store: Drawer().store), folder = s.paths.home.appending(path: "cache/nexus")
        func fetch(_ query: String) async throws -> URL {
            try await #require(NexusDownload(URL(string: "nxm://mountandblade2bannerlord/mods/9953/files/55163" + query)!)).fetch(into: folder, account: me, appVersion: "1.2.3", address: nexus.root.appending(path: "v1"))
        }
        let good = "?key=aB-_9&expires=1770099999&user_id=12345"
        await #expect(throws: NexusAccount.Failure.signedOut) { _ = try await fetch(good) }
        let visit = NexusSignIn(address: nexus.oauth); _ = try await me.signIn(visit, answer: try await nexus.browser(visit))
        for (query, why) in [("?key=aB-_9&expires=1770099999&user_id=5", NexusDownload.Failure.otherAccount), ("?key=other&expires=1&user_id=12345", .otherAccount), ("?key=old&expires=1", .expired), ("", .expired), ("?key=often&expires=1", .tooMany)] { await #expect(throws: why, "\(query)") { _ = try await fetch(query) } }
        #expect(try await nexus.test("forget=access")["files"] == 0)
        let file = try await fetch(good); #expect(file.lastPathComponent == "Better Loot-9953-1-0-1.zip"); #expect(try await nexus.test()["renewals"] == 1)       // the old token was turned away, the next one worked
        let mods = try ModInstaller(s.paths, discard: { try FileManager.default.removeItem(at: $0) }).install(file); #expect(mods.map(\.mod.id) == ["BetterLoot"])
        #expect(Library.scan(s.paths).mods.contains { $0.id == "BetterLoot" })
        try await nexus.test("forget=all"); await #expect(throws: NexusAccount.Failure.signedOut) { _ = try await fetch(good) }
    }
}

@Suite struct Downloading {
    let start = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"; return f.date(from: "2026-12-24 18:12:50")! }()
    /// Lines from the first complete installation, 24 December 2026.
    let log = "[2026-12-24 18:12:04] AppID 261550 preallocated 4399 files (60851 MB) \n[2026-12-24 18:12:40] Current download rate: 900.000 Mbps\n[2026-12-24 18:13:50] Current download rate: 24.000 Mbps\n[2026-12-24 18:14:50] Current download rate: 16.000 Mbps\n"
    @Test func speedIsAddedToTheLastSavedNumber() {
        let d = SteamDownload.add(up: log, to: 107_000_000, savedAt: start, total: 49_812_619_520, now: start + 130); #expect(d.bytes == 107_000_000 + 3_000_000 * 60 + 2_000_000 * 60); #expect(d.bytesPerSecond == 2_500_000); #expect(d.lastSign == start + 120); #expect(d.fraction < 0.01)
        #expect((18_000...22_000).contains(d.secondsLeft ?? 0))
    }
    @Test func pausesAndTheEnd() {
        let d = SteamDownload.add(up: log + "[2026-12-24 20:14:50] Current download rate: 8.000 Mbps\n", to: 0, savedAt: start, total: 400_000_000, now: start + 7_330); #expect(d.bytes == 300_000_000 + 90_000_000); #expect(d.bytesPerSecond == 1_000_000)
        #expect(SteamDownload.add(up: log, to: 399_999_999, savedAt: start, total: 400_000_000, now: start + 130).fraction == 0.99); #expect(SteamDownload.add(up: log, to: 5, savedAt: start, total: 9, now: start + 4_000).bytesPerSecond == nil)
        #expect(SteamDownload.add(up: "", to: 0, savedAt: start, total: 9, now: start).lastSign == nil)
    }
}

@Suite struct ClanBanner {
    let table: [Int: UInt32] = [163: 0x744C38, 171: 0xFFB53E]
    @Test func saveCarriesGoldAndColors() throws {
        let s = Sandbox(), json = try JSONSerialization.data(withJSONObject: ["List": ["CharacterName": "Aedid", "MainHeroGold": "47696253", "MainPartyHealthyMemberCount": "297", "ClanFiefs": "9", "Modules": "Native", "ClanBannerCode": "11.163.166.1528.1528.764.764.1.0.0.133.171.171.483.483.764.764.0.0.0"]])
        var d = Data((0..<4).map { UInt8((json.count >> (8 * $0)) & 255) }); d += json; try d.write(to: s.paths.saves.appending(path: "x.sav")); s.save("old.sav", modules: "Native")
        let x = try #require(SaveFile.all(s.paths).first { $0.title == "x" }); #expect(x.gold == 47_696_253 && x.troops == 297 && x.fiefs == 9); #expect(x.clothColor == 163 && x.signColor == 171)
        let b = Banner().flying(x, table); #expect(b.cloth == 0x744C38 && b.sign == 0xFFB53E); #expect(Banner().flying(x, [:]).cloth == nil); #expect(SaveFile.all(s.paths).first { $0.title == "old" }?.clothColor == nil)
        #expect(!String(decoding: try JSONEncoder().encode(b), as: UTF8.self).contains("cloth"))
    }
    @Test func colorsComeFromTheInstalledGame() throws {
        let s = Sandbox(), f = s.paths.modules.appending(path: "Native/ModuleData/banner_icons.xml"); try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "<BannerColors>\n<Color\n\tid=\"163\"\n\thex=\"0xff744c38\" />\n<Color id=\"0\" hex=\"0xffB57A1E\"/></BannerColors>".write(to: f, atomically: true, encoding: .utf8); #expect(BannerColors.read(s.paths) == [163: 0x744C38, 0: 0xB57A1E])
    }
    @Test func chosenColorsFromBeforeStay() throws {
        func old(_ field: String, _ charge: String) throws -> Bool { try JSONDecoder().decode(Banner.self, from: Data(#"{"field":"\#(field)","charge":"\#(charge)"}"#.utf8)).followsClan }
        #expect(try old("red", "chevron")); #expect(try !old("blue", "chevron")); #expect(!Banner.next(after: [Banner()]).followsClan)
    }
    @Test func cheatsLeaveTheRestAlone() throws {
        let s = Sandbox(); #expect(GameSettings.cheats(s.paths) == nil); try FileManager.default.createDirectory(at: s.paths.engineConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "a = 1\r\ncheat_mode = 0\r\nb = 2\r\n".write(to: s.paths.engineConfig, atomically: true, encoding: .utf8); #expect(GameSettings.cheats(s.paths) == false); try GameSettings.setCheats(true, s.paths)
        #expect(try String(contentsOf: s.paths.engineConfig, encoding: .utf8) == "a = 1\r\ncheat_mode = 1\r\nb = 2\r\n"); #expect(GameSettings.cheats(s.paths) == true)
    }
}

@Suite struct Releases {
    func answer(_ tag: String, _ page: String = "https://github.com/x/y/releases/tag/v1") -> Data { Data(#"{"tag_name":"\#(tag)","html_url":"\#(page)","draft":false}"#.utf8) }
    /// Our Wine packages are releases of the same project.
    @Test func aWinePackageIsNoNewVersion() { #expect(AppRelease.parse(answer("wine-11.0-1"), newerThan: "0.10.0") == nil); #expect(AppRelease.parse(answer("v0.10.0"), newerThan: "0.9.1")?.version == "0.10.0") }
    @Test func onlyNewerOnesFromGitHub() {
        #expect(AppRelease.parse(answer("v1.10.0"), newerThan: "1.9.2")?.version == "1.10.0"); #expect(AppRelease.parse(answer("v1.9.2"), newerThan: "1.9.2") == nil); #expect(AppRelease.parse(answer("1.2"), newerThan: "1.2.0") == nil)
        #expect(AppRelease.parse(answer("v2.0", "https://example.com/x"), newerThan: "1.0") == nil); #expect(AppRelease.parse(answer("nightly"), newerThan: "1.0") == nil); #expect(AppRelease.parse(Data(#"{"message":"Not Found"}"#.utf8), newerThan: "1.0") == nil)
    }
    @Test func theFileComesFromGitHubToo() {
        func answer(_ file: String) -> AppRelease? { AppRelease.parse(Data(#"{"tag_name":"v2.0","html_url":"https://github.com/x/y/releases/tag/v2.0","assets":[{"name":"BannerlordML.dmg.sha256","browser_download_url":"https://github.com/x/y/sum","digest":"sha256:bb"},{"name":"BannerlordML.dmg","browser_download_url":"\#(file)","digest":"sha256:aa"}]}"#.utf8), newerThan: "1.0") }
        #expect(answer("https://github.com/x/y/app.dmg")?.file?.absoluteString == "https://github.com/x/y/app.dmg"); #expect(answer("https://github.com/x/y/app.dmg")?.sha256 == "aa")
        #expect(answer("https://example.com/app.dmg")?.version == "2.0"); #expect(answer("https://example.com/app.dmg")?.file == nil)       // still worth telling, but not worth fetching
    }
}

/// With small apps that carry a signature without a signer, so the rule names their identifier instead of a developer.
@Suite struct ReplacingTheApp {
    let folder = FileManager.default.temporaryDirectory.appending(path: "bmtest-" + UUID().uuidString), fm = FileManager.default
    var app: URL { folder.appending(path: "Applications/BannerlordML.app") }
    var update: AppUpdate { AppUpdate(app: app, sameApp: #"identifier "test.app""#) }
    func run(_ tool: String, _ arguments: String...) throws { let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; #expect(try Ending(starting: p).wait() == 0) }
    func make(_ at: URL, _ version: String, identifier: String = "test.app", macOS: String = "15.0") throws {
        try fm.createDirectory(at: at.appending(path: "Contents/MacOS"), withIntermediateDirectories: true); try fm.createDirectory(at: at.appending(path: "Contents/Resources"), withIntermediateDirectories: true)
        try fm.copyItem(atPath: "/usr/bin/true", toPath: at.appending(path: "Contents/MacOS/BannerlordML").path); try version.write(to: at.appending(path: "Contents/Resources/engine.sh"), atomically: true, encoding: .utf8)
        try PropertyListSerialization.data(fromPropertyList: ["CFBundleExecutable": "BannerlordML", "CFBundleIdentifier": identifier, "CFBundleShortVersionString": version, "LSMinimumSystemVersion": macOS], format: .xml, options: 0).write(to: at.appending(path: "Contents/Info.plist"))
        try run("/usr/bin/codesign", "--force", "-s", "-", at.path)
    }
    /// A disk image as the releases have it. `after` changes the signed app.
    func image(_ version: String, identifier: String = "test.app", macOS: String = "15.0", after: (URL) throws -> Void = { _ in }) throws -> URL {
        let source = folder.appending(path: UUID().uuidString), new = source.appending(path: "BannerlordML.app"), image = source.appendingPathExtension("dmg")
        try make(new, version, identifier: identifier, macOS: macOS); try after(new); try run("/usr/bin/hdiutil", "makehybrid", "-hfs", "-o", image.path, source.path); return image
    }
    func release(_ version: String, sha256: String? = nil) -> AppRelease { AppRelease(version: version, page: URL(string: "https://github.com")!, sha256: sha256) }
    func here() -> String? { try? String(contentsOf: app.appending(path: "Contents/Resources/engine.sh"), encoding: .utf8) }

    @Test func theNewOneTakesThePlaceOfTheOld() throws {
        try make(app, "1.0"); defer { try? fm.removeItem(at: folder) }
        let file = try image("1.1"), sum = SHA256.hash(data: try Data(contentsOf: file)).map { String(format: "%02x", $0) }.joined()
        if #available(macOS 26, *) { var later = update; later.withoutHdiutil = true; let new = try later.unpack(file, release("1.1")); #expect(AppUpdate.isValid(new.app, later.sameApp)); later.drop(new) }
        let new = try update.unpack(file, release("1.1", sha256: sum)); #expect(here() == "1.0")       // nothing happens before `put`
        var old: String?; try update.put(new) { old = try? String(contentsOf: $0.appending(path: "Contents/Resources/engine.sh"), encoding: .utf8) }
        #expect(here() == "1.1"); #expect(old == "1.0"); #expect(!fm.fileExists(atPath: new.folder.path)); #expect(AppUpdate.isValid(app, update.sameApp)); #expect(fm.fileExists(atPath: file.path))
    }
    @Test func nothingElseDoes() throws {
        try make(app, "1.0"); defer { try? fm.removeItem(at: folder) }
        func refuses(_ file: URL, _ r: AppRelease, _ why: AppUpdate.Failure) { #expect(throws: why) { try update.unpack(file, r) } }
        refuses(try image("1.1", identifier: "somebody.else"), release("1.1"), .wrongFile)
        refuses(try image("1.1") { try "changed".write(to: $0.appending(path: "Contents/Resources/engine.sh"), atomically: true, encoding: .utf8) }, release("1.1"), .wrongFile)
        refuses(try image("0.9"), release("1.1"), .wrongFile)        // an old one of ours, with holes we have closed since
        refuses(try image("1.1", macOS: "99.0"), release("1.1"), .needsMacOS("99.0"))
        refuses(try image("1.1"), release("1.1", sha256: "00"), .wrongFile)
        let text = folder.appending(path: "page.dmg"); try "<html>".write(to: text, atomically: true, encoding: .utf8); refuses(text, release("1.1"), .wrongFile)
        #expect(here() == "1.0")
    }
    @Test func aCopyThatCannotSaysSo() throws {
        try make(app, "1.0"); defer { try? fm.removeItem(at: folder) }
        #expect(AppUpdate(app: app) == nil)          // no signer to compare with
        #expect(AppUpdate(app: URL(fileURLWithPath: "/private/var/folders/x/AppTranslocation/y/d/BannerlordML.app")) == nil); #expect(AppUpdate(app: URL(fileURLWithPath: "/System/Applications/Chess.app")) == nil)
    }
}

@Suite struct Removing {
    @Test func savesProfilesAndStrangersStay() throws {
        let s = Sandbox(), fm = FileManager.default, bin = s.root.appending(path: "trash"); s.save("a.sav", modules: "Native"); try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        for f in ["runtime/bin/wine", "cache/x", "save-backups/b/a.sav", "profiles.json", "holiday.jpg"] { let u = s.paths.home.appending(path: f); try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try Data().write(to: u) }
        func trash(_ u: URL) throws { try fm.moveItem(at: u, to: bin.appending(path: UUID().uuidString)) }
        try Removal.run(s.paths, trash: trash); #expect(try Set(fm.contentsOfDirectory(atPath: s.paths.home.path)) == ["kept", "save-backups", "profiles.json", "holiday.jpg"])
        #expect(fm.fileExists(atPath: s.paths.kept.appending(path: "Game Saves/a.sav").path)); try Removal.run(s.paths, trash: trash); #expect(fm.fileExists(atPath: s.paths.kept.appending(path: "Game Saves/a.sav").path))   // twice does no harm
    }
}

@Suite struct Updating {
    func manifest(_ flags: Int, total: Int = 0, have: Int = 0, _ s: Sandbox) throws {
        try FileManager.default.createDirectory(at: s.paths.steamApps, withIntermediateDirectories: true)
        try "\t\"StateFlags\"\t\t\"\(flags)\"\n\t\"BytesToDownload\"\t\t\"\(total)\"\n\t\"BytesDownloaded\"\t\t\"\(have)\"".write(to: s.paths.manifest, atomically: true, encoding: .utf8)
    }
    @Test func aHeldUpdateDoesNotStopTheGame() throws {
        let s = Sandbox(); func put(_ flags: Int, _ behaviour: Int) throws { try manifest(flags, s); let old = try String(contentsOf: s.paths.manifest, encoding: .utf8); try (old + "\n\t\"AutoUpdateBehavior\"\t\t\"\(behaviour)\"").write(to: s.paths.manifest, atomically: true, encoding: .utf8) }
        try put(6, 1); #expect(GameUpdate.read(s.paths) == .held); #expect(GameUpdate.isHeld(s.paths)); #expect(!GameUpdate.read(s.paths).isUnderWay); try put(20, 1); #expect(GameUpdate.read(s.paths) == .held)
        try put(6, 0); #expect(GameUpdate.read(s.paths) == .waiting); #expect(GameUpdate.read(s.paths).isUnderWay); #expect(!GameUpdate.isHeld(s.paths)); try put(4, 1); #expect(GameUpdate.read(s.paths) == .none)
        try put(1030, 1); #expect(GameUpdate.read(s.paths) == .waiting)        // Steam had begun before updates were held
    }
    @Test func updateNeverLooksLikeAMissingGame() throws {
        let s = Sandbox(); try FileManager.default.createDirectory(at: s.paths.gameBin, withIntermediateDirectories: true); try Data().write(to: s.paths.gameBin.appending(path: "Bannerlord.exe"))
        try manifest(4, s); #expect(GameUpdate.read(s.paths) == .none); try manifest(6, s); #expect(GameUpdate.read(s.paths) == .waiting); #expect(SetupState.read(s.paths).game)
        try manifest(1030, total: 1_000_000, have: 400_000, s); #expect(GameUpdate.read(s.paths) == .running(0.4)); #expect(SetupState.read(s.paths).game)
        try manifest(1026, total: 10, s); #expect(GameUpdate.read(s.paths) == .none); #expect(!SetupState.read(s.paths).game)   // still the first download
    }
    /// An environment is current only when both halves are: Wine with its graphics layer, and the Windows folder made from it.
    @Test func halfUpdatedEnvironmentIsOutdated() async throws {
        let s = Sandbox(), resources = URL(filePath: #filePath).appending(path: "../../../Resources").standardizedFileURL, script = resources.appending(path: "setup.sh")
        let text = try String(contentsOf: resources.appending(path: "components.sh"), encoding: .utf8)
        func pinned(_ name: String) throws -> String { String(try #require(try Regex("(?m)^\(name)=\"([^\"]+)\"").firstMatch(in: text)?.output[1].substring)) }
        func put(_ text: String, _ path: String) throws { let f = s.paths.home.appending(path: path); try FileManager.default.createDirectory(at: f.deletingLastPathComponent(), withIntermediateDirectories: true); try text.write(to: f, atomically: true, encoding: .utf8) }
        func outdated() async throws -> Bool { for try await e in SetupRunner(paths: s.paths, script: script).run("outdated") where e == .outdated { return true }; return false }
        let now = try pinned("RUNTIME_VERSION") + "+dxmt-" + pinned("DXMT_VERSION") + "\n"
        for f in ["runtime/lib/wine/x86_64-windows/d3d11.dll", "prefix/drive_c/windows/system32/d3d11.dll", "runtime/lib/wine/x86_64-windows/kernelbase.dll", "prefix/drive_c/windows/system32/kernelbase.dll", "prefix/drive_c/windows/syswow64/kernel32.dll", "prefix/system.reg"] { try put("x", f) }
        try put("older", "runtime/.version"); try put("older", "prefix/.version"); #expect(try await outdated())
        try put(now, "runtime/.version"); #expect(try await outdated())   // stopped halfway
        try put(now, "prefix/.version"); #expect(try await !outdated())
    }
    /// The real setup.sh with small archives in place of the real ones. `works`: whether the new Wine runs on this Mac.
    func updateWine(works: Bool, _ s: Sandbox) async throws -> SetupFailure? {
        let resources = URL(filePath: #filePath).appending(path: "../../../Resources").standardizedFileURL, shop = s.root.appending(path: "shop"), fm = FileManager.default
        func put(_ text: String, _ url: URL) throws { try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try text.write(to: url, atomically: true, encoding: .utf8) }
        func wine(_ folder: URL, _ name: String, runs: Bool) throws {
            for f in ["i386-windows/x.dll", "x86_64-unix/x.so", "x86_64-windows/kernelbase.dll", "x86_64-windows/d3d11.dll"] { try put(f.contains("d3d11") ? "graphics" : name, folder.appending(path: "lib/wine/\(f)")) }
            try put("""
            #!/bin/zsh
            case "$*" in
              "wineboot --init") print "touched by \(name)" >> "$WINEPREFIX/system.reg"; \(runs ? "" : "exit 1;") cp "${0:A:h:h}/lib/wine/x86_64-windows/"*.dll "$WINEPREFIX/drive_c/windows/system32/" ;;
              "cmd /c exit 7") exit \(runs ? 7 : 1) ;;
            esac
            """, folder.appending(path: "bin/wine"))
            try s.standIn(folder.appending(path: "bin/wine"))
        }
        func pack(_ folder: String, _ name: String) throws -> String {
            let p = Process(); p.executableURL = URL(filePath: "/usr/bin/tar"); p.arguments = ["-czf", shop.appending(path: name).path, "-C", shop.path, folder]; try p.run(); p.waitUntilExit()
            return SHA256.hash(data: try Data(contentsOf: shop.appending(path: name))).map { String(format: "%02x", $0) }.joined()
        }
        // What is installed: an older Wine that works
        try wine(s.paths.runtime, "old", runs: true); try put("old+dxmt-1\n", s.paths.runtime.appending(path: ".version"))
        let prefix = s.paths.home.appending(path: "prefix"), system = prefix.appending(path: "drive_c/windows/system32")
        for (f, text) in ["kernelbase.dll": "old", "d3d11.dll": "graphics"] { try put(text, system.appending(path: f)) }
        try put("x", prefix.appending(path: "drive_c/windows/syswow64/kernel32.dll")); try put("the registry of old\n", prefix.appending(path: "system.reg")); try put("old+dxmt-1\n", prefix.appending(path: ".version"))
        try put("x", s.paths.home.appending(path: "cache/tf2mt-runtime-1.tar.xz"))
        // What the update brings
        try wine(shop.appending(path: "wine"), "new", runs: works); try put("x", shop.appending(path: "wine-mono-9/lib/x"))
        for f in ["i386-windows/x.dll", "x86_64-windows/d3d11.dll", "x86_64-unix/winemetal.so"] { try put("graphics", shop.appending(path: "v1/\(f)")) }
        let sums = try [pack("wine", "BannerlordML-wine-2.tar.xz"), pack("wine-mono-9", "wine-mono-9.tar.xz"), pack("v1", "dxmt-v1.tar.gz")], scripts = s.root.appending(path: "scripts"); try fm.createDirectory(at: scripts, withIntermediateDirectories: true)
        for f in ["setup.sh", "env.sh"] { try fm.copyItem(at: resources.appending(path: f), to: scripts.appending(path: f)) }
        try put("""
        RUNTIME_VERSION=new RUNTIME_URL="file://\(shop.path)/BannerlordML-wine-2.tar.xz" RUNTIME_SHA256=\(sums[0]) MONO_URL="file://\(shop.path)/wine-mono-9.tar.xz" MONO_SHA256=\(sums[1])
        DXMT_VERSION=1 DXMT_URL="file://\(shop.path)/dxmt-v1.tar.gz" DXMT_SHA256=\(sums[2])
        """, scripts.appending(path: "components.sh"))
        let runner = SetupRunner(paths: s.paths, script: scripts.appending(path: "setup.sh"))
        do { for step in ["runtime", "prefix"] { for try await _ in runner.run(step) {} } } catch let e as SetupFailure { return e }
        return nil
    }
    func read(_ path: String, _ s: Sandbox) -> String? { try? String(contentsOf: s.paths.home.appending(path: path), encoding: .utf8).trimmingCharacters(in: .newlines) }
    @Test(.timeLimit(.minutes(1))) func aNewWineTakesOver() async throws {
        let s = Sandbox(); #expect(try await updateWine(works: true, s) == nil)
        #expect(read("runtime/.version", s) == "new+dxmt-1"); #expect(read("prefix/.version", s) == "new+dxmt-1"); #expect(read("prefix/drive_c/windows/system32/kernelbase.dll", s) == "new"); #expect(read("runtime/share/wine/mono/wine-mono-9/lib/x", s) == "x")
        for gone in ["runtime.old", "runtime.new", "cache/tf2mt-runtime-1.tar.xz"] { #expect(!FileManager.default.fileExists(atPath: s.paths.home.appending(path: gone).path), "\(gone)") }
    }
    /// It must not cost anybody their game: the old Wine comes back, with the registry as it was.
    @Test(.timeLimit(.minutes(1))) func aWineThatDoesNotRunGoesAway() async throws {
        let s = Sandbox(); #expect(try await updateWine(works: false, s) == .wentBack)
        #expect(read("runtime/.version", s) == "old+dxmt-1"); #expect(read("prefix/.version", s) == "old+dxmt-1"); #expect(read("prefix/drive_c/windows/system32/kernelbase.dll", s) == "old"); #expect(read("prefix/system.reg", s) == "the registry of old\ntouched by old")
        for gone in ["runtime.old", "runtime/registry"] { #expect(!FileManager.default.fileExists(atPath: s.paths.home.appending(path: gone).path), "\(gone)") }
    }
    /// The gap in the middle of Steam's own update is no reason to start it again; an end without a return is, but not for ever.
    @Test func aSteamThatDoesNotComeBackIsStartedAgain() {
        var w = SteamWatch(); let t = Date(timeIntervalSince1970: 0); func ask(_ running: Bool, _ second: Double) -> Bool { w.shouldRestart(isRunning: running, now: t.addingTimeInterval(second)) }
        #expect(!ask(true, 0)); #expect(!ask(false, 8)); #expect(!ask(true, 16)); #expect(!ask(false, 24)); #expect(!ask(false, 60)); #expect(ask(false, 64)); #expect(!ask(false, 72)); #expect(!ask(true, 80))
        #expect(!ask(false, 88)); #expect(ask(false, 130)); #expect(!ask(false, 138)); #expect(ask(false, 180)); #expect(!ask(false, 188)); #expect(!ask(false, 600))
    }
    @Test func steamSaysWhenItLeaves() throws {
        let s = Sandbox(), log = s.paths.steam.appending(path: "logs/bootstrap_log.txt"); #expect(!SetupState.hasSteamLeft(s.paths))
        try FileManager.default.createDirectory(at: log.deletingLastPathComponent(), withIntermediateDirectories: true); func put(_ t: String) throws { try t.write(to: log, atomically: true, encoding: .utf8) }
        let update = "[2026-12-27 21:22:22] Güncelleme tamamlandı, Steam başlatılıyor...\r\n[2026-12-27 21:22:22] Shutdown\r\n"
        try put(update); #expect(SetupState.hasSteamLeft(s.paths)); try put(update + "\r\n\r\n"); #expect(SetupState.hasSteamLeft(s.paths))
        try put(update + "\n\n[2026-12-27 21:22:23] Startup - updater built Jan 29 2026 14:35:32\r\n"); #expect(!SetupState.hasSteamLeft(s.paths))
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
    @Test func nexusAnswers() async throws {
        let n = Nexus(appVersion: "0.0.1"), found = try await n.search("character development editor", order: .popular); #expect(found.mods.contains { $0.modId == 9953 }); #expect(try await n.search("", order: .updated).mods.count == 20)
        let files = try await n.files(of: [9953, 3700]); #expect(files[9953]?.isEmpty == false && files[3700]?.isEmpty == false); print("LIVE nexus", found.total, files.mapValues(\.count))
        let old = try #require(files[9953]?.first { $0.categoryId == 4 }); print("LIVE update", old.version, "->", Nexus.newer(than: NexusLink(mod: 9953, file: old.fileId), version: old.version, in: files[9953]!)?.version ?? "none"); #expect(try await n.recognize(md5: String(repeating: "0", count: 32)) == nil)
    }
    @Test func realFolder() {
        let paths = Paths.standard, lib = Library.scan(paths), on = ProfileStore.load(paths, defaultName: "Main").active.enabled, plan = LoadPlan.make(library: lib, enabled: on)
        print("LIVE mods", lib.mods.count, "game", lib.gameVersion?.short ?? "?"); print("LIVE order", plan.order.joined(separator: " "))
        for (id, i) in plan.issues.sorted(by: { $0.key < $1.key }) { print("LIVE issue", id, i) }
        for s in SaveFile.all(paths) { let c = s.compare(library: lib, enabled: on); print("LIVE save", s.title, s.level ?? 0, s.gameVersion, "missing", c.missing.count, "off", c.off, "extra", c.extra.count, "old", c.olderGame) }
        print("LIVE harmony", Engine(paths: paths, script: URL(fileURLWithPath: "/x")).environment(library: lib, stats: .off)["HARMONY_BIN"] ?? "-")
        #expect(plan.canLaunch); #expect(plan.order.count == on.count + lib.official.count)
    }
}

@Suite struct SteamWorkshop {
    /// The results are part of a script on the page, with their quotation marks escaped once or twice.
    @Test func findsTheModsOnAResultsPage() throws {
        let page = #"<a href="filedetails/?id=1111111111">"# + #"{\"publishedfileid\":\"9999999999\",\"total_pages\":4,\"total_count\":91,\"results\":[{\"publishedfileid\":\"2881380744\",\"creator\":\"7\"},{\"publishedfileid\":\"3584621421\"},{\"publishedfileid\":\"2881380744\"}]"#
        let r = try #require(Workshop.results(in: page)); #expect(r.total == 91); #expect(r.ids == ["2881380744", "3584621421"])
        #expect(Workshop.results(in: page.replacingOccurrences(of: #"\""#, with: #"\\""#))?.ids == r.ids)
        #expect(Workshop.results(in: #"\"total_count\":0,\"results\":[]"#)?.ids == []); #expect(Workshop.results(in: "<html>Something else</html>") == nil)
    }
    @Test func readsDetailsAndLeavesOutWhatIsGone() throws {
        let json = #"""
        {"response":{"publishedfiledetails":[
        {"publishedfileid":"1","result":1,"consumer_app_id":261550,"title":"Cavalry","description":"[h1]Hi[/h1] see [url=https://x.y]this[/url]\n[img]https://a.b/c.png[/img] [b]now[/b] https://q.w","preview_url":"https://i.s/u/","subscriptions":8330,"time_updated":1796809210,"file_size":"132585","banned":0,"tags":[{"tag":"Singleplayer"},{"tag":"v1.4.8"},{"tag":"e1.5.7"},{"tag":"V1.2.12"}]},
        {"publishedfileid":"2","result":9},{"publishedfileid":"3","result":1,"consumer_app_id":440,"title":"Hat"},
        {"publishedfileid":"4","result":1,"consumer_app_id":261550,"title":"Plain","file_size":5}]}}
        """#
        let mods = try Workshop.mods(in: Data(json.utf8)); #expect(mods.map(\.id) == ["1", "4"]); let m = mods[0]
        #expect(m.summary == "Hi see this now"); #expect(m.newest?.short == "1.5.7"); #expect(m.size == 132_585); #expect(m.preview?.absoluteString.hasPrefix("https://i.s/u/?imw=") == true); #expect(mods[1].size == 5); #expect(mods[1].newest == nil)
    }
    @Test func olderGamesAreNoticed() throws {
        func mod(_ v: String?) -> Workshop.Mod { .init(id: "1", title: "", summary: "", preview: nil, subscribers: 0, updated: .now, size: 0, newest: ModVersion(v)) }
        let game = ModVersion("v1.5.7.123"); #expect(mod("v1.4.8").isBehind(game)); #expect(!mod("v1.5.2").isBehind(game)); #expect(!mod(nil).isBehind(game)); #expect(!mod("v1.4.8").isBehind(nil))
    }
    /// With a stand-in for Wine: it "compiles", signs in, and answers like the helper does.
    @Test(.timeLimit(.minutes(1))) func subscribesThroughTheHelper() async throws {
        let s = Sandbox(), wine = s.paths.runtime.appending(path: "bin/wine"), calls = s.root.appending(path: "calls"), log = s.paths.steam.appending(path: "logs/connection_log.txt")
        func put(_ text: String, _ url: URL) throws { try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try text.write(to: url, atomically: true, encoding: .utf8) }
        try put("""
        #!/bin/zsh
        print -r -- "$*" >> '\(calls.path)'
        case "$*" in
          *mcs.exe*) : > '\(s.paths.home.path)/run/new/workshop.exe' ;;
          *steam.exe*) print '[2] [Logged On, 4, 3] ok' >> '\(log.path)' ;;
          *workshop.exe*) print -r -- "noise"; [[ "$*" == *" needs "* ]] && { print "@need 7\r\n@need 8\r"; exit }; [[ "$*" == *" 55" ]] && print "@failed 55 9\r" || print "@ok ${@[-1]} 1\r" ;;
        esac
        """, wine); try s.standIn(wine)
        for f in [s.paths.steam.appending(path: "steam.exe"), s.paths.runtime.appending(path: "share/wine/mono/wine-mono-9.4.0/lib/mono/4.5/mcs.exe")] { try put("", f) }
        try put("[1] [Logged Off, 0, 0]\n", log)
        let engine = Engine(paths: s.paths, script: URL(filePath: #filePath).appending(path: "../../../Resources/engine.sh").standardizedFileURL)
        await #expect(throws: Engine.Failure.workshopHelper) { try await engine.workshop(.add, "3815085733") }       // the game's Steam library is not there yet
        try put("library", s.paths.gameBin.appending(path: "Steamworks.NET.dll")); try await engine.workshop(.add, "3815085733"); try await engine.workshop(.remove, "3815085733")
        let seen = try String(contentsOf: calls, encoding: .utf8); #expect(seen.components(separatedBy: "mcs.exe").count == 2); #expect(seen.contains("workshop.exe add 3815085733")); #expect(seen.contains("workshop.exe remove 3815085733")); #expect(seen.contains("steam.exe -no-cef-sandbox -silent"))
        try put("newer library", s.paths.gameBin.appending(path: "Steamworks.NET.dll")); try await engine.workshop(.add, "1"); #expect(try String(contentsOf: calls, encoding: .utf8).components(separatedBy: "mcs.exe").count == 3)
        #expect(try await engine.workshopNeeds("3") == ["7", "8"])
        await #expect(throws: Engine.Failure.unknown) { try await engine.workshop(.add, "55") }; await #expect(throws: (any Error).self) { try await engine.workshop(.add, "1; rm") }
    }
    @Test func namesAreReadable() { #expect(["Bannerlord.MoreTraitInfo", "RTSCamera", "MBFastDialogue", "True_Levies", "BetterTime"].map(ModInfo.readable) == ["More Trait Info", "RTS Camera", "MB Fast Dialogue", "True Levies", "Better Time"]) }
    /// The first Steam freezes the way we saw it: its browser starts and never loads a page. The second one signs in.
    @Test(.timeLimit(.minutes(1))) func aFrozenSteamIsStartedAgain() async throws {
        let s = Sandbox(), fm = FileManager.default, wine = s.paths.runtime.appending(path: "bin/wine"), logs = s.paths.steam.appending(path: "logs"), starts = s.root.appending(path: "starts")
        func put(_ t: String, _ u: URL) throws { try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try t.write(to: u, atomically: true, encoding: .utf8) }
        try put("""
        #!/bin/zsh
        case "$*" in
          *steam.exe*-silent*) echo x >> '\(starts.path)'; echo "[1] Startup - webhelper launched pid: 312" >> '\(logs.path)/webhelper.txt'
            [ $(wc -l < '\(starts.path)') -lt 2 ] || { echo "[2] STARTUP LoadEnd" >> '\(logs.path)/webhelper.txt'; echo '[2] [Logged On, 4, 3] ok' >> '\(logs.path)/connection_log.txt' } ;;
          *workshop.exe*) print "@ok ${@[-1]} 1" ;;
        esac
        """, wine); try s.standIn(wine)
        for f in [s.paths.steam.appending(path: "steam.exe"), logs.appending(path: "webhelper.txt"), s.paths.gameBin.appending(path: "Steamworks.NET.dll"), s.paths.runtime.appending(path: "share/wine/mono/wine-mono-9.4.0/lib/mono/4.5/mcs.exe"), s.paths.home.appending(path: "run/workshop.exe")] { try put("", f) }
        try put("[1] [Logged Off, 0, 0]\n", logs.appending(path: "connection_log.txt"))
        let script = URL(filePath: #filePath).appending(path: "../../../Resources/engine.sh").standardizedFileURL, source = try Data(contentsOf: script.deletingLastPathComponent().appending(path: "Workshop.cs"))
        try put(SHA256.hash(data: source).map { String(format: "%02x", $0) }.joined(), s.paths.home.appending(path: "run/workshop.stamp"))       // already compiled
        let p = Process(); p.executableURL = URL(filePath: "/bin/zsh"); p.arguments = [script.path, "workshop", "add", "7"]; p.environment = ["APP_HOME": s.paths.home.path, "FREEZE_SECONDS": "2", "STEAM_NET": "up", "PATH": "/usr/bin:/bin"]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try p.run(); while p.isRunning { try await Task.sleep(for: .milliseconds(50)) }; #expect(p.terminationStatus == 0); #expect(try String(contentsOf: starts, encoding: .utf8) == "x\nx\n")
    }
    /// The browser and the opening video are out of the way during a game. They must be back whatever happened in between.
    @Test func whatWasPutAwayComesBack() async throws {
        let s = Sandbox(), fm = FileManager.default, cef = s.paths.steam.appending(path: "bin/cef/cef.win64"), videos = s.paths.modules.appending(path: "Native/Videos"), wine = s.paths.runtime.appending(path: "bin/wine")
        func put(_ t: String, _ u: URL) throws { try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try t.write(to: u, atomically: true, encoding: .utf8) }
        try put("#!/bin/sh\n", wine); try s.standIn(wine); try put("", s.paths.steam.appending(path: "steam.exe"))
        try put("browser", cef.appending(path: "steamwebhelper.exe.away")); try put("old", videos.appending(path: "a.ivf.away")); try put("new", videos.appending(path: "a.ivf"))      // the Mac lost power, then Steam repaired one of them
        let p = try Engine(paths: s.paths, script: URL(filePath: #filePath).appending(path: "../../../Resources/engine.sh").standardizedFileURL).beginDownload(); while p.isRunning { try await Task.sleep(for: .milliseconds(20)) }
        #expect(try fm.contentsOfDirectory(atPath: cef.path) == ["steamwebhelper.exe"]); #expect(try fm.contentsOfDirectory(atPath: videos.path) == ["a.ivf"]); #expect(try String(contentsOf: videos.appending(path: "a.ivf"), encoding: .utf8) == "new")
    }
    /// Somebody presses Play or Add while Steam is still closing. A Steam started now would be closed along with the old one.
    @Test(.timeLimit(.minutes(1))) func nothingStartsWhileSteamIsClosing() async throws {
        let s = Sandbox(), wine = s.paths.runtime.appending(path: "bin/wine"), calls = s.root.appending(path: "calls"), run = s.paths.home.appending(path: "run"), fm = FileManager.default
        for d in [wine.deletingLastPathComponent(), s.paths.steam, run] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
        try "#!/bin/sh\necho x >> '\(calls.path)'\n".write(to: wine, atomically: true, encoding: .utf8); try s.standIn(wine); try "".write(to: s.paths.steam.appending(path: "steam.exe"), atomically: true, encoding: .utf8)
        let other = s.root.appending(path: "engine.sh"), done = s.root.appending(path: "done"); try "until [ -e '\(done.path)' ]; do sleep 0.1; done".write(to: other, atomically: true, encoding: .utf8)
        let closing = Process(); closing.executableURL = URL(filePath: "/bin/zsh"); closing.arguments = [other.path]; try closing.run(); defer { closing.terminate() }; try "\(closing.processIdentifier)\n".write(to: run.appending(path: "closing"), atomically: true, encoding: .utf8)
        let p = try Engine(paths: s.paths, script: URL(filePath: #filePath).appending(path: "../../../Resources/engine.sh").standardizedFileURL).beginDownload()
        try await Task.sleep(for: .seconds(1)); #expect(!fm.fileExists(atPath: calls.path)); #expect(p.isRunning); #expect(closing.isRunning); try Data().write(to: done)      // not after a time: a busy Mac needs longer
        for _ in 0..<600 where !fm.fileExists(atPath: calls.path) { try await Task.sleep(for: .milliseconds(50)) }; #expect(fm.fileExists(atPath: calls.path)); #expect(!closing.isRunning)
    }
    /// Against the real Steam: BANNERLORD_LIVE=1 swift test
    @Test(.enabled(if: ProcessInfo.processInfo.environment["BANNERLORD_LIVE"] != nil)) func realSearch() async throws {
        let w = Workshop(appVersion: "test"), r = try await w.search("diplomacy", order: .trending); #expect(r.total > 20); #expect(r.mods.contains { $0.title == "Diplomacy" && $0.newest != nil })
        for o in Workshop.Order.allCases { #expect(try await w.search("", order: o, page: 2).mods.count > 20) }
    }
}

@Suite struct Campaigns {
    private func mod(_ s: Sandbox, _ version: String, dll: String) throws -> ModInfo {
        let f = s.paths.workshop.appending(path: "42"), bin = f.appending(path: "bin/Win64_Shipping_Client"); try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try "<Module><Id value=\"Better\"/><Name value=\"Better\"/><Version value=\"\(version)\"/></Module>".write(to: f.appending(path: "SubModule.xml"), atomically: true, encoding: .utf8)
        try dll.write(to: bin.appending(path: "Better.dll"), atomically: true, encoding: .utf8); return try #require(Library.scan(s.paths).mods.first { $0.id == "Better" })
    }
    @Test func aBrokenUpdateCanBeUndone() throws {
        let s = Sandbox(); var h = ModHistory(); try h.remember([try mod(s, "v1.0", dll: "one")], installed: ["Better"], s.paths, now: Date(timeIntervalSince1970: 100)); #expect(h.changes(in: Library.scan(s.paths)).isEmpty)
        let new = try mod(s, "v1.1", dll: "two"); #expect(h.changes(in: Library.scan(s.paths))["Better"]?.version == "v1.0"); let old = try #require(h.earlier(than: new)); #expect(old.version == "v1.0")
        try h.goBack("Better", to: old, s.paths); var lib = Library.scan(s.paths), now = try #require(lib.mods.first { $0.id == "Better" })
        #expect(now.version == "v1.0"); #expect(now.source == .manual); #expect(h.holds(now)); #expect(lib.shadowed.first?.version == "v1.1"); #expect(ModHistory.load(s.paths) == h)
        #expect(try String(contentsOf: now.folder.appending(path: "bin/Win64_Shipping_Client/Better.dll"), encoding: .utf8) == "one")
        try h.remember([now], installed: ["Better"], s.paths); #expect(h.kept["Better"]?.count == 1)                                                  // Steam's versions only
        try h.release("Better", s.paths); lib = Library.scan(s.paths); now = try #require(lib.mods.first { $0.id == "Better" }); #expect(now.version == "v1.1"); #expect(lib.shadowed.isEmpty); #expect(h.held.isEmpty)
    }
    @Test func keepsThreeVersionsAndSkipsHugeOnes() throws {
        let s = Sandbox(); var h = ModHistory()
        for (i, d) in ["z", "a", "b", "c"].enumerated() { try h.remember([try mod(s, "v1", dll: d)], installed: ["Better"], s.paths, now: Date(timeIntervalSince1970: Double(100 + i))) }      // the author never raised the number
        #expect(h.kept["Better"]?.count == 3); #expect(try FileManager.default.contentsOfDirectory(atPath: s.paths.home.appending(path: "mod-history/Better").path).sorted() == ["101", "102", "103"])
        try h.remember([try mod(s, "v1", dll: "b")], installed: ["Better"], s.paths, now: Date(timeIntervalSince1970: 200)); #expect(h.kept["Better"]?.map { $0.folder?.contains("102") } == [true, false, false])      // an old friend is not copied twice
        var big = ModHistory(); try big.remember([try mod(s, "v1", dll: "x")], installed: ["Better"], s.paths, largest: 3); let after = try mod(s, "v2", dll: "y"); #expect(big.changes(in: Library.scan(s.paths)).count == 1); #expect(big.earlier(than: after) == nil)
    }
    @Test func aRemovedModLeavesNoCopiesAndABadOneCostsNoOthers() throws {
        let s = Sandbox(), good = try mod(s, "v1", dll: "a"); var h = ModHistory(), lost = good; lost.id = "Lost"; lost.folder = s.paths.workshop.appending(path: "gone")
        try h.remember([lost, good], installed: ["Better", "Lost"], s.paths); #expect(h.kept["Better"]?.first?.folder != nil); #expect(ModHistory.load(s.paths) == h); #expect(h.kept["Lost"] == nil)
        try h.remember([], installed: [], s.paths); #expect(h.kept.isEmpty); #expect(!FileManager.default.fileExists(atPath: s.paths.home.appending(path: "mod-history/Better").path))
        try h.remember([good], installed: ["Better"], s.paths); try h.drop("Better", s.paths); #expect(ModHistory.load(s.paths).kept.isEmpty)
    }
    @Test func releasingNeverRemovesSomebodysOwnMod() throws {
        let s = Sandbox(); s.module("Better", in: s.paths.modules); var h = ModHistory(); try h.release("Better", s.paths); #expect(Library.scan(s.paths).mods.count == 1); #expect(!h.holds(Library.scan(s.paths).mods[0]))
    }
    private func save(_ day: Int, _ at: Double, gold: Int = 0, troops: Int = 0, fiefs: Int = 0, level: Int = 1, game: String? = "G") -> SaveFile {
        var f = SaveFile(url: URL(filePath: "/x.sav"), modified: Date(timeIntervalSince1970: at), character: "Edrica", level: level, day: day, gameVersion: "v1.5.7", modules: []); f.gold = gold; f.troops = troops; f.fiefs = fiefs; f.game = game; return f
    }
    @Test func theJournalFollowsTheCampaign() throws {
        let s = Sandbox(); var j = Journal(); let first = j.note([save(1, 10, gold: 1000), save(5, 20, gold: 4000), save(9, 30, gold: 12_000, troops: 60)]), again = j.note([save(5, 20, gold: 4000), save(3, 5, game: nil)]); #expect(first); #expect(!again)
        #expect(j.course("G").map(\.day) == [1, 5, 9]); j.note([save(6, 40, gold: 200_000, troops: 70, fiefs: 1)]); #expect(j.course("G").map(\.day) == [1, 5, 6]); #expect(j.campaigns["G"]?.count == 4)      // went back to day 5 and did better
        let m = Journal.milestones(j.course("G")); #expect(m.map(\.day) == [6, 6, 6, 6]); #expect(Set(m.map(\.what)) == [.gold(10_000), .gold(100_000), .troops(50), .firstFief]); #expect(j.course(nil).isEmpty)
        try FileManager.default.createDirectory(at: s.paths.home, withIntermediateDirectories: true); try j.save(s.paths); #expect(Journal.load(s.paths) == j)
    }
    @Test func savesKnowWhichModsTheyUse() {
        var f = save(1, 1); f.modules = ["Native", "Better Time"]; #expect(f.uses(ModInfo(id: "BetterTime", name: "Better Time", version: "", source: .manual, folder: URL(filePath: "/")))); #expect(!f.uses(ModInfo(id: "X", name: "Other", version: "", source: .manual, folder: URL(filePath: "/"))))
        #expect(f.isOlder(than: ModVersion("v1.6.0"))); #expect(!f.isOlder(than: ModVersion("v1.5.9")))
    }
}


@Suite struct TranslatingMods {
    let turkish = GameLanguage(id: "Türkçe", code: "tr")
    /// A .NET program with nothing in it but these text constants, and these in attributes.
    func program(_ texts: [String], attributes: [String] = []) -> Data {
        func le(_ v: Int, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(v >> (8 * $0) & 255) } }
        var us: [UInt8] = [0]; for t in texts { let u = t.utf16.flatMap { [UInt8($0 & 255), UInt8($0 >> 8)] }, n = u.count + 1; us += (n < 128 ? [UInt8(n)] : [UInt8(0x80 | n >> 8), UInt8(n & 255)]) + u + [0] }
        var blob: [UInt8] = [0]; for t in attributes { let u = Array(t.utf8), s = (u.count < 128 ? [UInt8(u.count)] : [UInt8(0x80 | u.count >> 8), UInt8(u.count & 255)]) + u, n = s.count + 4; blob += (n < 128 ? [UInt8(n)] : [UInt8(0x80 | n >> 8), UInt8(n & 255)]) + [1, 0] + s + [0, 0] }
        let version = Array("v4.0.30319".utf8) + [0, 0], name = Array("#US".utf8) + [0], name2 = Array("#Blob".utf8) + [0, 0, 0], head = 16 + version.count + 4 + 8 + name.count + 8 + name2.count
        let meta = le(0x424A5342, 4) + le(1, 2) + le(1, 2) + le(0, 4) + le(version.count, 4) + version + le(0, 2) + le(2, 2) + le(head, 4) + le(us.count, 4) + name + le(head + us.count, 4) + le(blob.count, 4) + name2 + us + blob
        var f = [UInt8](repeating: 0, count: 0x200); func put(_ b: [UInt8], _ at: Int) { f.replaceSubrange(at..<(at + b.count), with: b) }
        put([0x4D, 0x5A], 0); put(le(0x80, 4), 0x3C); put([0x50, 0x45, 0, 0], 0x80); put(le(1, 2), 0x86); put(le(240, 2), 0x94); put(le(0x20B, 2), 0x98); put(le(0x2000, 4), 0x98 + 224)      // 64 bit, one section, where the .NET part starts
        put(Array(".text".utf8), 0x188); put(le(72 + meta.count, 4), 0x190); put(le(0x2000, 4), 0x194); put(le(72 + meta.count, 4), 0x198); put(le(0x200, 4), 0x19C)
        var cli = [UInt8](repeating: 0, count: 72); cli.replaceSubrange(8..<12, with: le(0x2048, 4)); return Data(f + cli + meta)
    }
    func translate(_ texts: [String: String], official: [String: String] = [:], names: [String] = [], back: @escaping ([String]) -> [String?] = { $0 }, ask: @escaping (Interpreter.Phrase) -> String?) async throws -> (texts: [String: String], skipped: [String]) {
        try await Interpreter(turkish, official: official, names: names).translate(texts, ask: { $0.map(ask) }, back: { back($0) })
    }

    @Test func readsTextConstants() {
        let long = "{=long}" + String(repeating: "Ağaç ", count: 40); #expect(ModTexts.constants(in: program(["{=a}Attack", "plain", long])) == ["{=a}Attack", "plain", long])
        #expect(ModTexts.constants(in: Data("MZ".utf8)) == []); #expect(ModTexts.constants(in: Data()) == []); for cut in stride(from: 1, to: 700, by: 7) { _ = ModTexts.constants(in: program(["{=a}Attack", long]).prefix(cut)) }      // half a file is no reason to crash
        let settings = ["{=s1}Heal the horse too", "{=s2}" + String(repeating: "Ölçü ", count: 60), "no id"]; #expect(ModTexts.constants(in: program(["{=a}Attack"], attributes: settings)) == ["{=a}Attack"] + settings.prefix(2))
    }
    @Test func findsWhatNobodyHasTranslated() throws {
        let s = Sandbox(), a = s.module("Alpha", in: s.paths.workshop), native = s.paths.modules.appending(path: "Native/ModuleData/Languages"), fm = FileManager.default
        func put(_ t: String, _ u: URL, _ e: String.Encoding = .utf8) throws { try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true); try t.data(using: e)!.write(to: u) }
        func strings(_ l: [String: String]) -> String { "\u{FEFF}<?xml version=\"1.0\" encoding=\"utf-16\"?><base type=\"string\"><strings>" + l.map { "<string id=\"\($0.key)\" text=\"\($0.value)\"/>" }.joined() + "</strings></base>" }      // the game's own files claim UTF-16 and are UTF-8
        try put("\u{FEFF}<LanguageData id=\"Türkçe\" supported_iso=\"tr,tur,tr-tr\"><LanguageFile xml_path=\"TR/std.xml\"/></LanguageData>", native.appending(path: "TR/language_data.xml"), .utf16LittleEndian)
        try put(strings(["n1": "Garnizon", "n2": "{X} kişi", "n3": "Berabere", "n4": "Çek"]), native.appending(path: "TR/std.xml")); try put(strings(["n1": "Garrison", "n2": "{X} men", "n3": "Draw", "n4": "Draw"]), native.appending(path: "std.xml"))
        try put("\u{FEFF}Language=Türkçe\nVoiceLanguage=English", s.paths.gameConfig); #expect(GameLanguage.current(s.paths) == turkish)
        try put("<Items><Item id=\"x\" name=\"{=i1}Seasoned Wolf\" text=\"{=i2}A &amp; B\"/><Note>{=i3}In between</Note></Items>", a.appending(path: "ModuleData/items.xml"))
        try put("<LanguageData id=\"Türkçe\"><LanguageFile xml_path=\"TR/a.xml\"/></LanguageData>", a.appending(path: "ModuleData/Languages/TR/language_data.xml")); try put(strings(["d2": "Var"]), a.appending(path: "ModuleData/Languages/TR/a.xml"))
        try program(["{=d1}Attack", "{=d2}Known", "{=n1}Garrison", "{=!}Never", "{=d3}123", "no id"]).write(to: a.appending(path: "bin/Win64_Shipping_Client/Alpha.dll")); try program(["{=h}Theirs"]).write(to: a.appending(path: "bin/Win64_Shipping_Client/0Harmony.dll"))
        let lib = Library.scan(s.paths), w = TranslationWork.find(lib.mods, official: lib.official, turkish)
        #expect(w.missing == ["d1": "Attack", "i2": "A & B", "i3": "In between"]); #expect(w.origin["d1"] == "Alpha"); #expect(w.official == ["garrison": "Garnizon"])
        try put("Language=English\r\n", s.paths.gameConfig); #expect(GameLanguage.current(s.paths) == nil); #expect(GameLanguage.code(iso: "zh-HANT,zh-tw,zh-hk") == "zh-Hant"); #expect(GameLanguage.code(iso: "zh-HANS,zh,zho,chi,zh-cn") == "zh-Hans"); #expect(GameLanguage.code(iso: "ko-kr,ko,kor") == "ko")
    }
    @Test func bracesComeBackWholeOrNotAtAll() async throws {
        let text = ["a": "{HERO} was healed {AMOUNT} HP from killing {VICTIM}."]
        #expect(try await translate(text) { $0.text.replacingOccurrences(of: "was healed", with: "iyileşti") }.texts["a"] == "{HERO} iyileşti {AMOUNT} HP from killing {VICTIM}.")
        var asked: [String] = []; let second = try await translate(text) { asked.append($0.text); return $0.braces ? "{KAHRAMAN} iyileşti {AMOUNT} {VICTIM}" : "⟦0⟧ ⟦2⟧ için ⟦1⟧ iyileşti." }
        #expect(second.texts["a"] == "{HERO} {VICTIM} için {AMOUNT} iyileşti."); #expect(asked == ["{HERO} was healed {AMOUNT} HP from killing {VICTIM}.", "⟦0⟧ was healed ⟦1⟧ HP from killing ⟦2⟧."])
        for bad in ["⟦0⟧ ⟦1⟧ iyileşti", "⟦0⟧ ⟦0⟧ ⟦1⟧ ⟦2⟧ iyileşti", "⟦0⟧ ⟦1⟧ ⟦2⟧ ⟦3⟧ iyileşti", "", "- ⟦0⟧ ⟦1⟧ ⟦2⟧"] { let r = try await translate(text) { $0.braces ? "{HERO} iyileşti" : bad }; #expect(r.texts.isEmpty); #expect(r.skipped == ["a"]) }
        #expect(try await translate(["a": "- {VALUE}% cost of a garrison"]) { _ in "- {VALUE}% bir garnizonun masrafı" }.texts["a"] == "- {VALUE}% bir garnizonun masrafı")
        #expect(try await translate(["a": "[if:convo_shocked][ib:closed] What have you done"]) { $0.text.replacingOccurrences(of: "if:", with: "eğer:") }.texts["a"] == "[if:convo_shocked][ib:closed] What have you done")
        #expect(try await translate(["b": "{ONLY_A_NAME}", "c": "12 / {X}"]) { _ in nil }.texts == ["b": "{ONLY_A_NAME}", "c": "12 / {X}"])      // nothing to ask about
    }
    @Test func choicesAndLinesAreTranslatedOneByOne() async throws {
        var asked: Set<String> = []; let r = try await translate(["a": "Your men follow {?PLAYER.GENDER}her{?}him{\\?} gladly today.\n \nThey march in the morning.{newline}  And rest at night. "]) { asked.insert($0.text); return "«" + $0.text + "»" }
        #expect(asked == ["Your men follow her gladly today.", "Your men follow him gladly today.", "They march in the morning.", "And rest at night."])
        let rest = "\n \n«They march in the morning.»{newline}  «And rest at night.» "; #expect(r.texts["a"] == "{?PLAYER.GENDER}«Your men follow her gladly today.»\(rest){?}«Your men follow him gladly today.»\(rest){\\?}")
        #expect(try await translate(["a": "{?A}one{?}two{\\?} and {?B}three{?}four{\\?} of them"]) { $0.text }.skipped == ["a"])
        #expect(try await translate(["a": "Hello {?A}my friend{:?B}my lord{?}stranger{\\?}, welcome"]) { $0.text }.skipped == ["a"])
        #expect(try await translate(["a": "The quick brown horse{@Plural}horses{\\@}"]) { $0.text }.texts["a"] == "The quick brown horse")
    }
    @Test func usesTheWordsOfTheGame() async throws {
        var asked: [String] = []; _ = try await translate(["a": "Your party guards the Party camp", "b": "Garrison your troops in the garrison now", "c": "Welcome to Improved Garrisons, my lord", "d": "Vanilla training is disabled"], names: ["Improved Garrisons"]) { asked.append($0.text); return $0.text }
        #expect(asked == ["Garrison your askerler in the garnizon now", "Standard training is turned off", "Welcome to Improved Garrisons, my lord", "Your birlik guards the Birlik camp"])
        let r = try await translate(["a": "Cancel", "b": "CANCEL:", "c": "cancel", "d": "Party"], official: ["cancel": "İptal", "party": "Grup"]) { _ in nil }; #expect(r.texts == ["a": "İptal", "b": "İPTAL:", "c": "iptal", "d": "Birlik"])
        #expect(try await translate(["a": "HP IS LOW: {AMOUNT} left", "b": "HP: {AMOUNT} OF {MAX}", "c": "HP: {AMOUNT}"]) { $0.text.replacingOccurrences(of: "HP", with: "can") }.texts == ["a": "Can IS LOW: {AMOUNT} left", "b": "CAN: {AMOUNT} OF {MAX}", "c": "Can: {AMOUNT}"])
    }
    @Test func turkishEndingsAreLeftToTheGame() async throws {
        func t(_ s: String) async throws -> String? { try await translate(["a": "Something long enough here"]) { _ in s }.texts["a"] }
        for (a, b) in [("{X}'dan geldi", "{X}'{.den} geldi"), ("{X}'nın atı", "{X}'{.nin} atı"), ("{X}'ye git", "{X}'{.e} git"), ("{X}'teki ev", "{X}'{.de}ki ev"), ("{X}'i gör", "{X}'{.i} gör"), ("{X} için", "{X} için")] { #expect(Interpreter.turkishEndings(a) == b) }
        #expect(Interpreter.turkishEndings("Muhafız birlikiniz birlikte") == "Muhafız birliğiniz birlikte"); #expect(try await t("bir şey.") == "Bir şey")      // starts and ends like the English
    }
    @Test func shortTextsMustSurviveTheWayBack() async throws {
        let r = try await translate(["a": "granduncle", "b": "Delete template", "c": "niece-in-law", "d": "I will leave it at that"], back: { $0.map { ["büyükanne": "grandmother", "Şablonu sil": "Delete the template", "yeğen-in-law": "niece-in-law"][$0] } }) {
            ["granduncle": "büyükanne", "Delete template": "Şablonu sil", "niece-in-law": "yeğen-in-law"][$0.text] ?? "Bunu böyle bırakıyorum"
        }
        #expect(r.texts == ["b": "Şablonu sil", "d": "Bunu böyle bırakıyorum"]); #expect(r.skipped == ["a", "c"])
    }
    @Test func theGameGetsThemLikeAMod() throws {
        let s = Sandbox(); var t = Translations(); t.texts = ["a": .init(english: "Say \"hi\" & go", text: "\"Selam\" de & git\nçabuk"), "old": .init(english: "Before", text: "Önce")]; t.skipped = ["s": "Hm"]
        #expect(t.has("a", "Say \"hi\" & go")); #expect(!t.has("a", "Say hello")); #expect(t.has("s", "Hm"))      // changed by an update of the mod: once more
        try t.save(turkish, s.paths); #expect(Translations.load(turkish, s.paths) == t)
        let folder = try #require(try t.export(["a": "Say \"hi\" & go", "old": "After"], turkish, s.paths)); #expect(TextFiles.strings(in: folder, language: "Türkçe") == ["a": "\"Selam\" de & git\nçabuk"])
        #expect(try t.export(["old": "After"], turkish, s.paths) == nil); #expect(!FileManager.default.fileExists(atPath: folder.path))
        t.texts["bad"] = .init(english: "x", text: "form\u{0C}feed\u{0B} \u{01}ok"); let odd = try #require(try t.export(["a": "Say \"hi\" & go", "bad": "x"], turkish, s.paths)); #expect(TextFiles.strings(in: odd, language: "Türkçe") == ["a": "\"Selam\" de & git\nçabuk", "bad": "formfeed ok"])
        t.rules = 0; try t.save(turkish, s.paths); let again = Translations.load(turkish, s.paths); #expect(!again.has("a", "Say \"hi\" & go")); #expect(!again.has("s", "Hm")); #expect(try again.export(["a": "Say \"hi\" & go"], turkish, s.paths) != nil)      // made by older rules: used until it is done again
        let e = Engine(paths: s.paths, script: s.root), lib = Library.scan(s.paths); #expect(e.environment(library: lib, stats: .off, runtime: .own, texts: URL(fileURLWithPath: "/a b/c"))["EXTRA_TEXTS"] == #"Z:\a b\c"#); #expect(e.environment(library: lib, stats: .off)["EXTRA_TEXTS"] == nil)
    }
}

@Suite struct HoldingTheFrameRate {
    @Test func onlyWholeStepsOfTheDisplay() {
        func p(_ cap: Int, _ rate: Int) -> Int? { GameSettings.pace(cap: cap, refreshRate: rate) }
        #expect([p(60, 60), p(30, 60), p(120, 60), p(60, 120), p(30, 120), p(120, 120), p(48, 144), p(30, 144), p(75, 75)] == [60, 30, 60, 60, 30, 120, 48, 29, 75])
        #expect(p(90, 120) == nil); #expect(p(50, 60) == nil); #expect(p(60, 75) == nil); #expect(p(60, 144) == nil); #expect(p(40, 60) == nil); #expect(p(0, 60) == nil); #expect(p(60, 0) == nil)
    }
    @Test func offersWhatTheDisplayCanKeep() {
        #expect([60, 75, 120, 144].map { GameSettings.frameCaps(refreshRate: $0) } == [[30, 60], [38, 75], [30, 40, 60, 120], [29, 36, 48, 72, 144]])
        for r in [60, 75, 120, 144, 165] { for c in GameSettings.frameCaps(refreshRate: r) { #expect(GameSettings.pace(cap: c, refreshRate: r) == c) } }
    }
    /// The whole way through engine.sh, with a stand-in for Wine that notes what the game would see.
    @Test(.timeLimit(.minutes(1))) func theGamesOwnLimitComesBack() async throws {
        let s = Sandbox(), fm = FileManager.default, wine = s.paths.runtime.appending(path: "bin/wine"), seen = s.root.appending(path: "seen"), log = s.paths.steam.appending(path: "logs/connection_log.txt")
        func put(_ text: String, _ url: URL) throws { try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try text.write(to: url, atomically: true, encoding: .utf8) }
        func start(pace: Int?, sharpen: Bool = false, inTheGame: String = "") async throws -> String {
            try put("""
            #!/bin/zsh
            case "$*" in
              *steam.exe*) print "[2] [Logged On, 4, 3] ok $DXMT_METALFX_SPATIAL_SWAPCHAIN" >> '\(log.path)' ;;
              *Bannerlord.exe*/singleplayer*) { grep max_framerate '\(s.paths.engineConfig.path)' | tr -d '\r'; print -r -- "$DXMT_CONFIG$DXMT_METALFX_SPATIAL_SWAPCHAIN" } > '\(seen.path)'; \(inTheGame) ;;
            esac
            """, wine); try s.standIn(wine); try? fm.removeItem(at: seen); try put("[1] [Logged Off, 0, 0]\n", log)
            let e = Engine(paths: s.paths, script: URL(filePath: #filePath).appending(path: "../../../Resources/engine.sh").standardizedFileURL), lib = Library.scan(s.paths)
            let run = try e.launch(plan: LoadPlan.make(library: lib, enabled: []), library: lib, withMods: false, stats: .off, keepSteam: true, pace: pace, sharpen: sharpen); while run.isRunning { try await Task.sleep(for: .milliseconds(50)) }
            #expect(run.terminationStatus == 0); return (try? String(contentsOf: seen, encoding: .utf8)) ?? "not started"
        }
        for f in [s.paths.steam.appending(path: "steam.exe"), s.paths.gameBin.appending(path: "Bannerlord.exe")] { try put("", f) }
        try put("\"AppState\"\n{\n\t\"StateFlags\"\t\t\"4\"\n}\n", s.paths.manifest); let config = "resolution_scale = 85.0000\r\nmax_framerate = 60\r\nsafely_exited = 1\r\n"; try put(config, s.paths.engineConfig); try put("BattleSize=2", s.paths.gameConfig)
        func cap() throws -> Int? { GameSettings.read(s.paths)?.frameCap }

        #expect(try await start(pace: 60) == "max_framerate = 240\nd3d11.preferredMaxFrameRate=60;\n"); #expect(try cap() == 60); #expect(try String(contentsOf: s.paths.engineConfig, encoding: .utf8).contains("max_framerate = 60\r\n"))
        #expect(try await start(pace: nil) == "max_framerate = 60\n\n")
        // for a Retina display; Steam draws as always
        #expect(try await start(pace: 60, sharpen: true) == "max_framerate = 240\nd3d11.preferredMaxFrameRate=60;1\n"); #expect(try String(contentsOf: log, encoding: .utf8) == "[1] [Logged Off, 0, 0]\n[2] [Logged On, 4, 3] ok \n")
        // changed in the game's own menu
        #expect(try await start(pace: 60, inTheGame: "perl -i -pe 's/^max_framerate = 240/max_framerate = 30/' '\(s.paths.engineConfig.path)'").hasPrefix("max_framerate = 240")); #expect(try cap() == 30)
        // the Mac went off while playing: the next start and this app still know the real one
        try put("max_framerate = 240\r\n", s.paths.engineConfig); try put("60\n", s.paths.home.appending(path: "run/frame-limit")); #expect(try cap() == 60)
        #expect(try await start(pace: 60).hasPrefix("max_framerate = 240")); #expect(try cap() == 60); #expect(!fm.fileExists(atPath: s.paths.home.appending(path: "run/frame-limit").path))
    }
}

@Suite struct WithoutTheInternet {
    /// engine.sh with a stand-in for Wine. `steam` is what Steam writes into its log.
    func launch(_ s: Sandbox, net: String, steam: String, offline: String? = nil, before: String = "[1] [Logged Off, 0, 0] [U:1:0]", flags: Int = 4, patience: Int = 45) async throws -> (code: Int32, out: String, users: String) {
        let fm = FileManager.default, wine = s.paths.runtime.appending(path: "bin/wine"), log = s.paths.steam.appending(path: "logs/connection_log.txt"), users = s.paths.steam.appending(path: "config/loginusers.vdf")
        func put(_ text: String, _ url: URL) throws { try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true); try text.write(to: url, atomically: true, encoding: .utf8) }
        try put("#!/bin/zsh\ncase \"$*\" in *steam.exe*) if grep -q 'OfflineMode.*1' '\(users.path)'; then print -r -- '\(offline ?? steam)'; else print -r -- '\(steam)'; fi >> '\(log.path)' ;; *Bannerlord.exe*) print '@played' ;; esac\n", wine); try s.standIn(wine)
        for f in [s.paths.steam.appending(path: "steam.exe"), s.paths.gameBin.appending(path: "Bannerlord.exe")] { try put("", f) }
        if !fm.fileExists(atPath: users.path) { try put("\"users\"\n{\n\t\"76\"\n\t{\n\t\t\"WantsOfflineMode\"\t\t\"0\"\n\t\t\"SkipOfflineModeWarning\"\t\t\"0\"\n\t\t\"AutoLogin\"\t\t\"1\"\n\t}\n}\n", users) }
        try put(before + "\n", log); try put("\"AppState\"\n{\n\t\"StateFlags\"\t\t\"\(flags)\"\n}\n", s.paths.manifest)
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = [URL(filePath: #filePath).appending(path: "../../../Resources/engine.sh").standardizedFileURL.path, "launch", "Bannerlord.exe", "/singleplayer"]
        p.environment = ProcessInfo.processInfo.environment.merging(["APP_HOME": s.paths.home.path, "STEAM_NET": net, "KEEP_STEAM": "1", "LOST_SECONDS": "\(patience)", "NET_SECONDS": "0", "OFFLINE_SECONDS": "2"]) { $1 }; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        let (code, data) = try await Task.detached { let e = try Ending(starting: p), d = out.fileHandleForReading.readDataToEndOfFile(); return (e.wait(), d) }.value
        return (code, String(decoding: data, as: UTF8.self), try String(contentsOf: users, encoding: .utf8))
    }
    static let known = "[2] [Logged Off, 0, 0] [U:1:38] CCMInterface::SetSteamID( [U:1:38] )", offlineFlags = "\"WantsOfflineMode\"\t\t\"1\"\n\t\t\"SkipOfflineModeWarning\"\t\t\"1\""

    @Test(.timeLimit(.minutes(1))) func playsAndGoesBackOnline() async throws {
        let s = Sandbox(), without = try await launch(s, net: "down", steam: Self.known); #expect(without.code == 0); #expect(without.out.contains("@offline")); #expect(without.out.contains("@played")); #expect(without.users.contains(Self.offlineFlags)); #expect(without.users.contains("\"AutoLogin\"\t\t\"1\""))
        let with = try await launch(s, net: "up", steam: "[3] [Logged On, 4, 3] ok"); #expect(with.code == 0); #expect(!with.out.contains("@offline")); #expect(!with.users.contains("Mode\"\t\t\"1\""))
        // an update that cannot arrive is no reason not to play
        #expect(try await launch(s, net: "down", steam: Self.known, flags: 6).code == 0); #expect(try await launch(s, net: "up", steam: "[3] [Logged On, 4, 3] ok", flags: 6).code == 16)
    }
    @Test func knowsAnUpdateThatHasNotBegun() throws {
        let s = Sandbox(); try FileManager.default.createDirectory(at: s.paths.steamApps, withIntermediateDirectories: true)
        func begun(_ flags: Int) throws -> Bool { try "\"AppState\"\n{\n\t\"StateFlags\"\t\t\"\(flags)\"\n\t\"BytesToDownload\"\t\t\"66\"\n\t\"BytesDownloaded\"\t\t\"66\"\n}\n".write(to: s.paths.manifest, atomically: true, encoding: .utf8); return !GameUpdate.hasNotBegun(s.paths) }
        #expect(try [4, 6, 20, 22].allSatisfy { try !begun($0) }); #expect(try [2, 6 | 256, 6 | 1024, 1030 | 512].allSatisfy { try begun($0) })
    }
    /// Steam keeps writing that it has no connection. That is no progress.
    @Test(.timeLimit(.minutes(1))) func doesNotWaitForEver() async throws {
        let failed = "[2] Connectivity test: result=Failed (since 0.0s ago), prev=Unknown", r = try await launch(Sandbox(), net: "up", steam: failed, patience: 2); #expect(r.code == 14); #expect(!r.out.contains("@played"))
        // the internet is there and Steam is not: a school, a company
        let blocked = try await launch(Sandbox(), net: "up", steam: failed, offline: Self.known, patience: 2); #expect(blocked.code == 0); #expect(blocked.out.contains("@played"))
        // Steam answered: signing in is up to a person
        let refused = try await launch(Sandbox(), net: "up", steam: "[2] [Logging On, 1, 1] no\n" + failed, offline: Self.known, patience: 2); #expect(refused.code == 14); #expect(!refused.out.contains("@offline"))
    }
    /// What the log says about the account on another day does not count.
    @Test(.timeLimit(.minutes(1))) func onlyWithAnAccount() async throws {
        let s = Sandbox(); for _ in 0..<2 { let r = try await launch(s, net: "down", steam: "[2] [Logged Off, 0, 0] CCMInterface::SetSteamID( [U:1:0] )", before: Self.known); #expect(r.code == 14); #expect(!r.out.contains("@played")) }
    }
}

@Suite struct RetinaDisplays {
    @Test func sharpenedWhereItCostsLittle() {
        func easily(_ chip: String, _ cores: Int, _ w: Int, _ h: Int, scale: Double = 2) -> Bool { MacInfo(chip: chip, gpuCores: cores, performanceCores: 4, memoryGB: 16, displayWidth: w, displayHeight: h, pixelScale: scale).canSharpenEasily }
        #expect(easily("Apple M4", 10, 1470, 956)); #expect(easily("Apple M1 Pro", 16, 1512, 982)); #expect(easily("Apple M3", 10, 1470, 956))
        #expect(!easily("Apple M1", 7, 1440, 900))              // it would take a fifth of every frame
        #expect(!easily("Apple M4", 10, 1920, 1080)); #expect(easily("Apple M4 Pro", 16, 1920, 1080))      // a 4K display
        #expect(!easily("Apple M4", 10, 1920, 1080, scale: 1))  // nothing to fill
    }
}
