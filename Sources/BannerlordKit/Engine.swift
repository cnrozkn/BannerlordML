import Foundation

/// Runs engine.sh. The script is the part that knows Wine; this only starts it and reads its progress.
public struct Engine: Sendable {
    public enum Failure: Int32, Error, Sendable {
        case gameRunning = 10, blseMissing = 13, steamOffline = 14, notSetUp = 15, updateWaiting = 16, steamBusy = 17, unknown = -1
    }
    public enum Step: String, Sendable { case prepare, steamSwitch = "steam-switch", steamStart = "steam-start", gameStart = "game-start", gameEnd = "game-end" }

    let paths: Paths, script: URL
    public init(paths: Paths, script: URL) { self.paths = paths; self.script = script }

    public func arguments(plan: LoadPlan, withMods: Bool) -> [String] {
        ["launch", withMods ? paths.blse.lastPathComponent : "Bannerlord.exe", "/singleplayer", plan.moduleArgument]
    }

    public func environment(library: Library, showStats: Bool, keepSteam: Bool = false) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["APP_HOME"] = paths.home.path
        if let harmony = library.mods.first(where: { $0.id == "Bannerlord.Harmony" }) {
            env["HARMONY_BIN"] = paths.windowsPath(harmony.folder.appending(path: "bin/Win64_Shipping_Client"))
        }
        if let ui = library.mods.first(where: { $0.id == "Bannerlord.UIExtenderEx" }) { env["UIEXTENDER_XML"] = ui.folder.appending(path: "SubModule.xml").path }
        if showStats { env["MTL_HUD_ENABLED"] = "1" } else { env.removeValue(forKey: "MTL_HUD_ENABLED") }
        env["KEEP_STEAM"] = keepSteam ? "1" : "0"
        return env
    }

    /// Starts the game. Output goes to a file, not a pipe, so the game outlives this app.
    public func launch(plan: LoadPlan, library: Library, withMods: Bool, showStats: Bool, keepSteam: Bool = false) throws -> Process {
        try start(arguments(plan: plan, withMods: withMods), environment: environment(library: library, showStats: showStats, keepSteam: keepSteam))
    }

    /// Opens Steam's window, on a Workshop page if `item` is given.
    public func showSteam(item: String? = nil) throws -> Process { try plain(["steam"] + (item.map { ["steam://url/CommunityFilePage/\($0)"] } ?? [])) }
    public func installGame() throws -> Process { try plain(["install"]) }
    public func showDownloads() throws -> Process { try plain(["update"]) }
    public func quitSteam() throws -> Process { try plain(["stop"]) }
    public func verifyGame() throws -> Process { try plain(["verify"]) }

    private func plain(_ arguments: [String]) throws -> Process {
        var env = ProcessInfo.processInfo.environment; env["APP_HOME"] = paths.home.path
        return try start(arguments, environment: env, log: false)
    }

    private func start(_ arguments: [String], environment: [String: String], log: Bool = true) throws -> Process {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = [script.path] + arguments; p.environment = environment
        p.standardInput = FileHandle.nullDevice
        if log {
            try FileManager.default.createDirectory(at: paths.logFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: paths.logFile.path, contents: nil)
            let file = try FileHandle(forWritingTo: paths.logFile); p.standardOutput = file; p.standardError = file
        } else { p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice }
        try p.run(); return p
    }

    public func lastStep() -> Step? {
        guard let file = try? FileHandle(forReadingFrom: paths.logFile), let data = try? file.read(upToCount: 65_536) else { return nil }
        return String(decoding: data, as: UTF8.self).split(separator: "\n").reversed().lazy.filter { $0.hasPrefix("@") }.compactMap { Step(rawValue: String($0.dropFirst())) }.first
    }

    /// True once the newest game log, written after `start`, shows the main menu.
    public func reachedMenu(since start: Date) -> Bool {
        let logs = (try? FileManager.default.contentsOfDirectory(at: paths.gameLogs, includingPropertiesForKeys: [.contentModificationDateKey, .creationDateKey])) ?? []
        for log in logs where log.lastPathComponent.hasPrefix("rgl_log_") && !log.lastPathComponent.contains("errors") {
            guard let made = (try? log.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])), (made.contentModificationDate ?? .distantPast) > start,
                  let data = try? Data(contentsOf: log, options: .mappedIfSafe) else { continue }
            if data.range(of: Data("GauntletInitialScreen::HandleResume".utf8)) != nil { return true }
        }
        return false
    }

    public static func isGameRunning() -> Bool {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        p.arguments = ["-f", #"Win64_Shipping_Client.Bannerlord(\.BLSE\.[A-Za-z]+)?\.exe"#]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit(); return p.terminationStatus == 0
    }
}
