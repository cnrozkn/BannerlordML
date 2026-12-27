import Foundation
@testable import BannerlordKit

/// A throwaway game folder.
final class Sandbox {
    let root = FileManager.default.temporaryDirectory.appending(path: "bmtest-" + UUID().uuidString)
    let paths: Paths
    init() {
        setenv("STEAM_NET", "up", 1)      // engine.sh asks the network otherwise
        paths = Paths(home: root.appending(path: "home"), logFile: root.appending(path: "log.txt"))
        for (id, deps) in [("Native", []), ("SandBoxCore", ["Native"]), ("Sandbox", ["Native", "SandBoxCore"]), ("CustomBattle", ["Native"]), ("StoryMode", ["Sandbox"]), ("BirthAndDeath", ["Native"])] as [(String, [String])] {
            module(id, in: paths.modules, folder: id == "Sandbox" ? "SandBox" : id, version: "v1.5.7", deps: deps)
        }
        module("Multiplayer", in: paths.modules, version: "v1.5.7", extra: #"<ModuleCategory value="Multiplayer"/>"#)
        try! FileManager.default.createDirectory(at: paths.saves, withIntermediateDirectories: true)
    }
    deinit { try? FileManager.default.removeItem(at: root) }

    @discardableResult
    func module(_ id: String, in base: URL, folder: String? = nil, name: String? = nil, version: String = "v1.0.0", deps: [String] = [], native: String? = nil, extra: String = "", dlls: [String] = []) -> URL {
        let f = base.appending(path: folder ?? id), bin = f.appending(path: "bin/Win64_Shipping_Client")
        try! FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        for d in dlls { try! Data().write(to: bin.appending(path: d)) }
        let d = deps.map { #"<DependedModule Id="\#($0)"\#($0 == "Native" && native != nil ? #" DependentVersion="\#(native!)""# : "")/>"# }.joined()
        try! "\u{FEFF}<?xml version=\"1.0\"?>\n<Module><Name value = \"\(name ?? id)\"/><Id value=\"\(id)\"/><Version value=\"\(version)\"/><DependedModules><!-- <DependedModule Id=\"Ghost\"/> -->\(d)</DependedModules>\(extra)</Module>"
            .write(to: f.appending(path: "SubModule.xml"), atomically: true, encoding: .utf8)
        return f
    }
    func save(_ name: String, modules: String, version: String = "v1.5.7.125802", body: Int = 64) {
        let json = try! JSONSerialization.data(withJSONObject: ["List": ["CharacterName": "Test", "MainHeroLevel": "7", "DayLong": "12.5", "ApplicationVersion": version, "Modules": modules]])
        var data = Data((0..<4).map { UInt8((json.count >> (8 * $0)) & 255) }); data += json; data += Data(repeating: 9, count: body)
        try! data.write(to: paths.saves.appending(path: name))
    }
    static let harmonyExtra = #"<ModulesToLoadAfterThis><Module Id="Native"/><Module Id="Sandbox"/></ModulesToLoadAfterThis>"#
    /// Makes a stand-in for Wine a program. The engine looks for a running game on the whole Mac, and the tests run side by side: the
    /// pretend game of one of them, or a real one, is none of the others' business.
    func standIn(_ wine: URL) throws {
        let pgrep = wine.deletingLastPathComponent().appending(path: "pgrep")
        try "#!/bin/zsh\n[[ \"$*\" != *Win64_Shipping_Client* ]] && exec /usr/bin/pgrep \"$@\"\n".write(to: pgrep, atomically: true, encoding: .utf8)
        for f in [wine, pgrep] { try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: f.path) }
    }
}
