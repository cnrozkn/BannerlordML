import Foundation

public enum SetupFailure: Int32, Error, Sendable {
    case download = 20, wrongFile = 21, unpack = 22, wineBusy = 23, alreadyRunning = 24, stopped = 25
    case notAppleSilicon = 30, oldMacOS = 31, diskFull = 32, noRosetta = 33, rosettaFailed = 34
    /// macOS says there is room, but only after it has cleared files that Steam does not wait for.
    case notEmptyEnough = 35
    case prefix = 40, steam = 41, gameMissing = 42, modSupport = 43, unknown = -1
    /// The new Wine did not get along with this Mac, and the old one is back in its place.
    case wentBack = 44
}

/// What is already in place. Read from disk every time, so a half-finished setup resumes where it stopped.
public struct SetupState: Equatable, Sendable {
    public var environment = false   // Wine, the Windows environment and Steam
    public var signedIn = false
    public var game = false
    public var modSupport = false
    /// The game is on Steam's list because we put it there (`engine.sh begin`). Steam has not taken it up yet.
    public var gameRequested = false
    /// Steam has accepted the installation, even if it has not said how large it is.
    public var gameStarted = false
    /// While Steam downloads the game. Nil until it has said how large it is.
    public var download: SteamDownload?
    /// Steam has stopped because the disk is too full, and wants this many bytes.
    public var roomNeeded: Int?
    public var isComplete: Bool { environment && game && modSupport }

    public static func read(_ paths: Paths) -> SetupState {
        let fm = FileManager.default; var s = SetupState()
        s.environment = fm.isExecutableFile(atPath: paths.runtime.appending(path: "bin/wine").path) && fm.fileExists(atPath: paths.steam.appending(path: "steam.exe").path)
        s.signedIn = signedIn(paths) || fm.fileExists(atPath: paths.home.appending(path: "run/offline").path)      // offline it knows the account without signing in
        let manifest = Manifest(contentsOf: paths.manifest)
        // Bit 4 means installed and stays set while an update waits, so an update never sends people back to setup.
        s.game = (manifest?["StateFlags"] ?? 0) & 4 != 0 && fm.fileExists(atPath: paths.gameBin.appending(path: "Bannerlord.exe").path)
        if !s.game, let manifest {
            if manifest["buildid"] == nil { s.gameRequested = true } else { s.gameStarted = true; s.download = SteamDownload.read(paths); s.roomNeeded = SteamDownload.roomNeeded(paths) }      // Steam's own records always have one
        }
        s.modSupport = fm.fileExists(atPath: paths.blse.path) && Set(ModInfo.libraries).isSubset(of: Library.scan(paths).mods.map(\.id))
        return s
    }

    /// Steam writes its connection state into every log line; the last one counts.
    /// `after`: only what was written since then. A Steam that was closed leaves "Logged On" behind.
    public static func signedIn(_ paths: Paths, after: Int = 0) -> Bool {
        guard let data = try? Data(contentsOf: connectionLog(paths), options: .mappedIfSafe) else { return false }
        let new = data.count >= after ? data.dropFirst(after) : data                                        // shorter: Steam began a new file
        let last = String(decoding: new.suffix(40_000), as: UTF8.self).split(whereSeparator: \.isNewline).last { $0.contains("[Logged On") || $0.contains("[Logged Off") || $0.contains("[Logging On") }
        return last?.contains("[Logged On") ?? false
    }

    /// Steam's sign-in is a page in a browser of its own. Now and then that browser starts and never loads it: then there is no window to sign in with.
    public static func hasNoSignInPage(_ paths: Paths, after: Int) -> Bool {
        guard let data = try? Data(contentsOf: browserLog(paths), options: .mappedIfSafe) else { return false }
        let new = String(decoding: data.count >= after ? data.dropFirst(after) : data, as: UTF8.self); return new.contains("webhelper launched") && !new.contains("LoadEnd")
    }
    private static func browserLog(_ paths: Paths) -> URL { paths.steam.appending(path: "logs/webhelper.txt") }
    public static func browserLogSize(_ paths: Paths) -> Int { (try? browserLog(paths).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }

    private static func connectionLog(_ paths: Paths) -> URL { paths.steam.appending(path: "logs/connection_log.txt") }
    public static func signInLogSize(_ paths: Paths) -> Int { (try? connectionLog(paths).resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }

    /// Where Steam puts the game when somebody picked another library folder. This app only knows the default one.
    public static func otherLibrary(_ paths: Paths) -> String? {
        guard let text = try? String(contentsOf: paths.steamApps.appending(path: "libraryfolders.vdf"), encoding: .utf8) else { return nil }
        for m in text.matches(of: #/"path"\s+"([^"]+)"/#) {
            let folder = m.1.replacingOccurrences(of: "\\\\", with: "\\")
            guard folder.lowercased() != #"c:\program files (x86)\steam"#, folder.dropFirst().first == ":" else { continue }
            let unix = paths.home.appending(path: "prefix/dosdevices/\(folder.prefix(2).lowercased())/" + folder.dropFirst(3).replacingOccurrences(of: "\\", with: "/")).appending(path: "steamapps/appmanifest_\(Paths.appID).acf")
            if FileManager.default.fileExists(atPath: unix.path) { return folder }
        }
        return nil
    }

    /// The last thing Steam wrote is that it ends. It says so in English whatever its language, and every start begins with a line of its own.
    public static func hasSteamLeft(_ paths: Paths) -> Bool {
        guard let data = try? Data(contentsOf: paths.steam.appending(path: "logs/bootstrap_log.txt"), options: .mappedIfSafe) else { return false }
        return String(decoding: data.suffix(2000), as: UTF8.self).split(whereSeparator: \.isNewline).last { !$0.allSatisfy(\.isWhitespace) }?.hasSuffix("] Shutdown") ?? false
    }

    /// 0...1 while Steam updates itself, which it does before the first sign-in. Its log is localized; the numbers are not.
    public static func steamUpdate(_ paths: Paths) -> Double? {
        guard let data = try? Data(contentsOf: paths.steam.appending(path: "logs/bootstrap_log.txt")) else { return nil }
        // "(94,079 / 188,158 KB)", "(870 of 336,229 KB)", "（已下載 870 KB，共 336 229 KB）": two numbers, whatever stands between them
        func numbers(_ line: Substring) -> (done: Double, all: Double)? {
            guard let inside = line.matches(of: #/[(（]([^()（）]*)[)）]/#).last?.1 else { return nil }
            let n = inside.matches(of: #/\d[\d.,\s\u{A0}\u{202F}]*/#).compactMap { Double($0.0.filter(\.isNumber)) }
            guard n.count == 2, let all = n.max(), all > 0 else { return nil }; return (n.min()!, all)
        }
        let lines = String(decoding: data.suffix(200_000), as: UTF8.self).split(whereSeparator: \.isNewline)
        guard let last = lines.last, numbers(last) != nil else { return nil }
        let day = last.prefix(11)                                                     // "[2026-12-24": older updates are other stories
        var parts: [(done: Double, all: Double)] = []
        for n in lines.filter({ $0.hasPrefix(day) }).compactMap(numbers) { if parts.last?.all == n.all { parts[parts.count - 1].done = n.done } else { parts.append(n) } }
        // A new Steam comes in two parts, 336 and 257 MB. Counted as one, or it would start again from zero in the middle.
        let known = parts.reduce(0) { $0 + $1.all }, all = parts[0].all > 300_000 ? max(known, 592_962) : known
        return (parts.dropLast().reduce(0) { $0 + $1.all } + parts[parts.count - 1].done) / all
    }
}

/// Steam closes itself to finish an update and opens again a second later. Now and then it does not come back, and nobody would notice:
/// there is no window yet, and sometimes a part of the old one stays behind, so that it even seems to be running. Asked every few
/// seconds, this says when to start it once more.
public struct SteamWatch: Sendable {
    /// Longer than a slow Mac needs from the start of Wine to Steam's first line, short enough for somebody who looks at the screen.
    public static let patience: TimeInterval = 40
    private var goneSince: Date?, left = 3
    public init() {}
    public mutating func shouldRestart(isRunning: Bool, now: Date = Date()) -> Bool {
        if isRunning { goneSince = nil; return false }
        guard let since = goneSince else { goneSince = now; return false }
        guard left > 0, now.timeIntervalSince(since) >= Self.patience else { return false }
        left -= 1; goneSince = nil; return true
    }
}

/// Steam updates the game on its own as soon as it runs. Starting the game's program ourselves in the middle of that would
/// mix old and new files, so the app looks here first.
public enum GameUpdate: Equatable, Sendable {
    /// `held`: there is one, and it waits until somebody asks for it.
    case none, waiting, running(Double?), held
    /// The game's files are about to change, or changing.
    public var isUnderWay: Bool { switch self { case .waiting, .running: true; case .none, .held: false } }
    /// Steam leaves this game alone until told otherwise.
    public static func isHeld(_ paths: Paths) -> Bool { Manifest(contentsOf: paths.manifest)?["AutoUpdateBehavior"] == 1 }

    /// Steam knows of an update and has not touched the game's files for it. The byte counts do not tell: they may be from the last one.
    public static func hasNotBegun(_ paths: Paths) -> Bool { (Manifest(contentsOf: paths.manifest)?["StateFlags"]).map { $0 & 4 != 0 && $0 & ~22 == 0 } ?? false }

    public static func read(_ paths: Paths) -> GameUpdate {
        guard let manifest = Manifest(contentsOf: paths.manifest), let flags = manifest["StateFlags"], flags & 4 != 0, flags != 4 else { return .none }
        if manifest["AutoUpdateBehavior"] == 1, flags & ~22 == 0 { return .held }
        guard let d = SteamDownload.read(paths), d.bytes > 0 else { return .waiting }
        return .running(d.fraction)
    }
}

/// The numbers in a Steam appmanifest. The first value wins: later ones belong to single depots.
struct Manifest {
    private var values: [String: Int] = [:]
    init?(contentsOf url: URL) {
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(separator: "\"", omittingEmptySubsequences: false).map(String.init)
            if parts.count >= 5, let n = Int(parts[3]), values[parts[1]] == nil { values[parts[1]] = n }
        }
    }
    subscript(_ key: String) -> Int? { values[key] }
}

/// Runs one setup.sh step and turns its output into events.
public struct SetupRunner: Sendable {
    public enum Event: Equatable, Sendable { case step(String), progress(Double), freeSpace(Int), outdated }
    let paths: Paths, script: URL
    public init(paths: Paths, script: URL) { self.paths = paths; self.script = script }

    public func run(_ step: String, freeGB: Int? = nil) -> AsyncThrowingStream<Event, Error> {
        AsyncThrowingStream { out in
            let p = Process(), pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = [script.path, step]
            var env = ProcessInfo.processInfo.environment; env["APP_HOME"] = paths.home.path; if let freeGB { env["FREE_GB"] = "\(freeGB)" }; p.environment = env
            p.standardInput = FileHandle.nullDevice; p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
            let reader = Task.detached {
                do {
                    try FileManager.default.createDirectory(at: paths.home, withIntermediateDirectories: true); try Task.checkCancellation(); let ending = try Ending(starting: p); current.set(ending)
                    for try await line in pipe.fileHandleForReading.bytes.lines { if let e = Self.parse(line) { out.yield(e) } }
                    let status = ending.wait()
                    if status == 0 { out.finish() } else { out.finish(throwing: SetupFailure(rawValue: status) ?? .unknown) }
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { reason in
                guard case .cancelled = reason else { return }
                reader.cancel(); if p.isRunning { p.terminate() }   // terminating one that never started would crash
            }
        }
    }
    /// Returns once the last step's script is really gone: it finishes what it is doing before it stops.
    public func settled() async { if let e = current.get() { _ = await Task.detached { e.wait() }.value } }

    private final class Current: @unchecked Sendable {
        private let lock = NSLock(); private var ending: Ending?
        func set(_ e: Ending) { lock.withLock { ending = e } }
        func get() -> Ending? { lock.withLock { ending } }
    }
    private let current = Current()

    static func parse(_ line: String) -> Event? {
        if line == "@outdated" { return .outdated }
        let parts = line.split(separator: " "); guard parts.count >= 2 else { return nil }
        switch parts[0] {
        case "@step": return .step(String(parts[1]))
        case "@progress": return Double(parts[1]).map { .progress(min(1, $0 / 100)) }
        case "@free": return Int(parts[1]).map { .freeSpace($0) }
        default: return nil
        }
    }
}
