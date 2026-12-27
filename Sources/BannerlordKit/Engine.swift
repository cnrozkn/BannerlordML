import Foundation

/// Runs engine.sh. The script is the part that knows Wine; this only starts it and reads its progress.
public struct Engine: Sendable {
    public enum Failure: Int32, Error, Sendable {
        case gameRunning = 10, blseMissing = 13, steamOffline = 14, notSetUp = 15, updateWaiting = 16, steamBusy = 17, workshopHelper = 18, unknown = -1
    }
    public enum Step: String, Sendable { case prepare, steamSwitch = "steam-switch", steamStart = "steam-start", offline, gameStart = "game-start", gameEnd = "game-end" }

    /// What runs the game's code. `own` is the .NET that comes with the game for its Xbox edition: it loads faster and needs less
    /// memory. `mono` is Wine's replacement for .NET, which the Steam edition would use by itself.
    public enum Runtime: String, Codable, Sendable { case own, mono }

    let paths: Paths, script: URL
    public init(paths: Paths, script: URL) { self.paths = paths; self.script = script }

    /// How to use Apple's Metal overlay, which knows the time of every frame.
    public enum FrameStats: Sendable { case off, quiet, shown }

    /// `save`: go straight into this campaign. Only BLSE can do that. It cuts the name at a space, unless there are quotes around it.
    public func arguments(plan: LoadPlan, withMods: Bool, save: SaveFile? = nil) -> [String] {
        ["launch", withMods || save != nil ? paths.blse.lastPathComponent : "Bannerlord.exe", "/singleplayer", plan.moduleArgument] + (save.map { ["/continuesave", $0.title.contains(" ") ? "\"\($0.title)\"" : $0.title] } ?? [])
    }
    public var canContinue: Bool { FileManager.default.fileExists(atPath: paths.blse.path) }

    public func environment(library: Library, stats: FrameStats, keepSteam: Bool = false, skipIntro: Bool = true, runtime: Runtime = .mono, texts: URL? = nil, pace: Int? = nil, sharpen: Bool = false) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["APP_HOME"] = paths.home.path; env["OWN_RUNTIME"] = runtime == .own ? "1" : "0"
        for key in ["HARMONY_BIN", "HARMONY_CORE", "EXTRA_TEXTS", "FRAME_PACE", "SHARPEN"] { env.removeValue(forKey: key) }
        if sharpen { env["SHARPEN"] = "1" }
        if let pace { env["FRAME_PACE"] = "\(pace)" }
        if let texts { env["EXTRA_TEXTS"] = "Z:" + texts.path.replacingOccurrences(of: "/", with: "\\") }      // Z: is this Mac
        if let harmony = library.mods.first(where: { $0.id == "Bannerlord.Harmony" }) {
            env["HARMONY_BIN"] = paths.windowsPath(harmony.folder.appending(path: "bin/Win64_Shipping_Client"))
            if let core = Self.coreBuild(of: harmony) { env["HARMONY_CORE"] = paths.windowsPath(core) }
        }
        if let ui = library.mods.first(where: { $0.id == "Bannerlord.UIExtenderEx" }) { env["UIEXTENDER_XML"] = ui.folder.appending(path: "SubModule.xml").path }
        for key in ["MTL_HUD_ENABLED", "MTL_HUD_LOG_ENABLED", "MTL_HUD_OPACITY"] { env.removeValue(forKey: key) }
        if stats != .off { env["MTL_HUD_ENABLED"] = "1"; env["MTL_HUD_LOG_ENABLED"] = "1" }
        if stats == .quiet { env["MTL_HUD_OPACITY"] = "0" }
        env["KEEP_STEAM"] = keepSteam ? "1" : "0"; env["SKIP_INTRO"] = skipIntro ? "1" : "0"
        return env
    }

    /// Starts the game. Output goes to a file, not a pipe, so the game outlives this app.
    public func launch(plan: LoadPlan, library: Library, withMods: Bool, save: SaveFile? = nil, stats: FrameStats, keepSteam: Bool = false, skipIntro: Bool = true, runtime: Runtime = .mono, texts: URL? = nil, pace: Int? = nil, sharpen: Bool = false) throws -> Process {
        try start(arguments(plan: plan, withMods: withMods, save: save), environment: environment(library: library, stats: stats, keepSteam: keepSteam, skipIntro: skipIntro, runtime: runtime, texts: texts, pace: pace, sharpen: sharpen))
    }

    /// Opens Steam's window.
    public func showSteam() throws -> Process { try plain(["steam"]) }
    public enum WorkshopChange: String, Sendable { case add, remove }
    /// Subscribes to a Workshop mod or drops it, without Steam's window. Steam then downloads or deletes the files on its own.
    /// Opens Steam if need be, which takes a while; only a missing sign-in makes it show itself.
    public func workshop(_ change: WorkshopChange, _ item: String) async throws {
        guard try await askWorkshop(change.rawValue, item).contains(where: { $0.hasPrefix("@ok \(item) ") }) else { throw Failure.unknown }
    }
    /// The Workshop mods this one requires, and those they require.
    public func workshopNeeds(_ item: String) async throws -> [String] { try await askWorkshop("needs", item).compactMap { $0.hasPrefix("@need ") ? String($0.dropFirst(6)) : nil } }
    private func askWorkshop(_ what: String, _ item: String) async throws -> [String] {
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = [script.path, "workshop", what, item]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = FileHandle.nullDevice; p.environment = ProcessInfo.processInfo.environment.merging(["APP_HOME": paths.home.path]) { $1 }
        let (status, answer) = try await Task.detached { () -> (Int32, String) in
            let e = try Ending(starting: p), data = out.fileHandleForReading.readDataToEndOfFile(); return (e.wait(), String(decoding: data, as: UTF8.self))
        }.value
        if let f = Failure(rawValue: status) { throw f }
        return answer.split(whereSeparator: \.isNewline).map(String.init)
    }
    public func showWorkshop() throws -> Process { try plain(["steam", "steam://url/SteamWorkshopPage/\(Paths.appID)"]) }
    /// Opens Steam with the game already requested: once somebody signs in, the download starts without a question or a window.
    public func beginDownload(again: Bool = false) throws -> Process { try plain(again ? ["begin", "again"] : ["begin"]) }
    /// Steam's own question, for when that did not work.
    public func installGame() throws -> Process { try plain(["install"]) }
    public func showDownloads() throws -> Process { try plain(["downloads"]) }
    /// Steam updates the game now, without its window and before anything else it may have planned.
    public func updateGame() throws -> Process { try plain(["update"]) }
    /// Leaves the game at its version, or lets Steam update it again. Closes Steam.
    public func holdUpdates(_ on: Bool) async throws { try await Task.detached { [self] in try finish(["hold", on ? "on" : "off"]) }.value }
    public func quitSteam() throws -> Process { try plain(["stop"]) }
    public func verifyGame() throws -> Process { try plain(["verify"]) }

    /// Steam's window mode is running. Asked before setup trusts what Steam's log says.
    public func isSteamOpen() -> Bool { status().contains("steam=window") }
    public func isSteamRunning() -> Bool { !status().contains("steam=off") }
    /// Nobody has it on the screen: it is closed, or left over from the last game.
    public func isSteamUnseen() -> Bool { !isSteamOpen() }
    private func status() -> String {
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = [script.path, "status"]; p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        p.environment = ProcessInfo.processInfo.environment.merging(["APP_HOME": paths.home.path]) { $1 }
        guard let ending = try? Ending(starting: p) else { return "" }
        let data = out.fileHandleForReading.readDataToEndOfFile(); _ = ending.wait()
        return String(decoding: data, as: UTF8.self)
    }

    /// Ends the game the hard way. Only for starts nobody plays, such as the search for a crashing mod.
    public func closeGame() throws -> Process { try plain(["close"]) }

    /// Closes Steam unless it is downloading or updating something. True once it is closed.
    public func rest() async -> Bool { await Task.detached { [self] in (try? finish(["rest"])) != nil }.value }

    /// Stops Steam and everything else of this environment, and returns once it is gone.
    public func stopEverything() throws { try finish(["stop"]) }
    /// Runs one command to its end.
    private func finish(_ arguments: [String]) throws {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = [script.path] + arguments; p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        p.environment = ProcessInfo.processInfo.environment.merging(["APP_HOME": paths.home.path]) { $1 }
        let status = try Ending(starting: p).wait(); if status != 0 { throw Failure(rawValue: status) ?? .unknown }
    }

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

    /// What the last start really ran on. The script takes Wine Mono when the other one is missing or does not come up.
    public func lastRuntime() -> Runtime? { ends().0.last { $0.hasPrefix("@runtime ") }.flatMap { Runtime(rawValue: String($0.dropFirst(9))) } }
    /// How the game ended: 0 when somebody quit it.
    public func lastExit() -> Int32? { ends().1.last { $0.hasPrefix("@exit ") }.flatMap { Int32($0.dropFirst(6)) } }

    /// Harmony's build for the game's own .NET.
    private static func coreBuild(of harmony: ModInfo) -> URL? {
        let f = harmony.folder.appending(path: "bin/Gaming.Desktop.x64_Shipping_Client"); return FileManager.default.fileExists(atPath: f.appending(path: "0Harmony.dll").path) ? f : nil
    }
    /// The game brings the files for it, and with mods Harmony does too.
    public func canUseOwnRuntime(_ library: Library, modded: Bool) -> Bool {
        FileManager.default.fileExists(atPath: paths.gameBin.appending(path: "Microsoft.NETCore.App/coreclr.dll").path) && (!modded || library.mods.first { $0.id == "Bannerlord.Harmony" }.flatMap(Self.coreBuild) != nil)
    }

    /// Names a set of mods, with their versions and the game's: a mod that was updated is worth another try.
    public static func fingerprint(_ mods: [ModInfo], game: ModVersion?) -> String { ([game?.short ?? "?"] + mods.filter { !$0.isOfficial }.map { "\($0.id) \($0.version)" }.sorted()).joined(separator: ", ") }

    public func lastStep() -> Step? { let (head, tail) = ends(); return (head + tail).reversed().lazy.filter { $0.hasPrefix("@") }.compactMap { Step(rawValue: String($0.dropFirst())) }.first }

    /// The first and the last lines of the log. The steps before the game are at the top, the last ones at the end; hours of frame times lie between them.
    private func ends() -> ([String], [String]) {
        guard let file = try? FileHandle(forReadingFrom: paths.logFile), let head = try? file.read(upToCount: 65_536) else { return ([], []) }
        let end = (try? file.seekToEnd()) ?? 0; try? file.seek(toOffset: max(UInt64(head.count), end > 65_536 ? end - 65_536 : 0))
        // Not split(separator: "\n"): the game ends its lines the Windows way, and Swift takes "\r\n" for one other character
        func lines(_ d: Data) -> [String] { String(decoding: d, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init) }
        let tail = lines((try? file.readToEnd()) ?? Data()); return (lines(head), tail.isEmpty ? lines(head) : tail)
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
        p.arguments = ["-f", #"Win64_Shipping_Client.Bannerlord(ML|\.BLSE\.[A-Za-z]+)?\.exe"#]
        p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        return (try? Ending(starting: p))?.wait() == 0
    }
}
