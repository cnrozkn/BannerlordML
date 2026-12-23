import Foundation

public enum SetupFailure: Int32, Error, Sendable {
    case download = 20, wrongFile = 21, unpack = 22, wineBusy = 23
    case notAppleSilicon = 30, oldMacOS = 31, diskFull = 32, noRosetta = 33, rosettaFailed = 34
    case prefix = 40, steam = 41, gameMissing = 42, modSupport = 43, unknown = -1
}

/// What is already in place. Read from disk every time, so a half-finished setup resumes where it stopped.
public struct SetupState: Equatable, Sendable {
    public var environment = false   // Wine, the Windows environment and Steam
    public var signedIn = false
    public var game = false
    public var modSupport = false
    /// 0...1 while Steam downloads the game.
    public var gameProgress: Double?
    public var isComplete: Bool { environment && game && modSupport }

    public static func read(_ paths: Paths) -> SetupState {
        let fm = FileManager.default; var s = SetupState()
        s.environment = fm.isExecutableFile(atPath: paths.runtime.appending(path: "bin/wine").path) && fm.fileExists(atPath: paths.steam.appending(path: "steam.exe").path)
        s.signedIn = signedIn(paths)
        let manifest = Manifest(contentsOf: paths.manifest)
        s.game = manifest?["StateFlags"] == 4 && fm.fileExists(atPath: paths.gameBin.appending(path: "Bannerlord.exe").path)
        if !s.game, let total = manifest?["BytesToStage"], total > 0 { s.gameProgress = min(0.99, Double(allocatedSize(paths.downloading)) / Double(total)) }
        s.modSupport = fm.fileExists(atPath: paths.blse.path) && Set(ModInfo.libraries).isSubset(of: Library.scan(paths).mods.map(\.id))
        return s
    }

    /// Steam writes its connection state into every log line; the last one counts.
    static func signedIn(_ paths: Paths) -> Bool {
        guard let data = try? Data(contentsOf: paths.steam.appending(path: "logs/connection_log.txt"), options: .mappedIfSafe) else { return false }
        let last = String(decoding: data.suffix(40_000), as: UTF8.self).split(whereSeparator: \.isNewline).last { $0.contains("[Logged On") || $0.contains("[Logged Off") || $0.contains("[Logging On") }
        return last?.contains("[Logged On") ?? false
    }

    /// 0...1 while Steam updates itself, which it does before the first sign-in. Its log is localized; the numbers are not.
    public static func steamUpdate(_ paths: Paths) -> Double? {
        guard let data = try? Data(contentsOf: paths.steam.appending(path: "logs/bootstrap_log.txt")) else { return nil }
        let text = String(decoding: data.suffix(2_000), as: UTF8.self)
        guard let line = text.split(whereSeparator: \.isNewline).last, let m = line.firstMatch(of: #/\(([\d.,\s]+)/([\d.,\s]+)KB\)/#) else { return nil }
        guard let done = Double(m.1.filter(\.isNumber)), let all = Double(m.2.filter(\.isNumber)), all > 0 else { return nil }
        return min(1, done / all)
    }

    /// Bytes really on disk: Steam reserves full-size files first, so file sizes would show 100 % at once.
    static func allocatedSize(_ folder: URL) -> Int {
        guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        return walk.reduce(0) { $0 + (((($1 as? URL)?.resourceValuesOrNil)?.totalFileAllocatedSize) ?? 0) }
    }
}

private extension URL { var resourceValuesOrNil: URLResourceValues? { try? resourceValues(forKeys: [.totalFileAllocatedSizeKey]) } }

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
    public enum Event: Equatable, Sendable { case step(String), progress(Double), freeSpace(Int) }
    let paths: Paths, script: URL
    public init(paths: Paths, script: URL) { self.paths = paths; self.script = script }

    public func run(_ step: String) -> AsyncThrowingStream<Event, Error> {
        AsyncThrowingStream { out in
            let p = Process(), pipe = Pipe(); p.executableURL = URL(fileURLWithPath: "/bin/zsh"); p.arguments = [script.path, step]
            var env = ProcessInfo.processInfo.environment; env["APP_HOME"] = paths.home.path; p.environment = env
            p.standardInput = FileHandle.nullDevice; p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
            let reader = Task.detached {
                do {
                    try FileManager.default.createDirectory(at: paths.home, withIntermediateDirectories: true); try p.run()
                    for try await line in pipe.fileHandleForReading.bytes.lines { if let e = Self.parse(line) { out.yield(e) } }
                    p.waitUntilExit()
                    if p.terminationStatus == 0 { out.finish() } else { out.finish(throwing: SetupFailure(rawValue: p.terminationStatus) ?? .unknown) }
                } catch { out.finish(throwing: error) }
            }
            out.onTermination = { reason in if case .cancelled = reason { p.terminate(); reader.cancel() } }
        }
    }

    static func parse(_ line: String) -> Event? {
        let parts = line.split(separator: " "); guard parts.count >= 2 else { return nil }
        switch parts[0] {
        case "@step": return .step(String(parts[1]))
        case "@progress": return Double(parts[1]).map { .progress(min(1, $0 / 100)) }
        case "@free": return Int(parts[1]).map { .freeSpace($0) }
        default: return nil
        }
    }
}
