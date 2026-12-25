import Foundation

/// How smoothly the last session ran. Apple's Metal overlay writes the time of every frame to the launch log, and the
/// game's own log says which screen was open, so the campaign map and battles are told apart.
public struct PlaySession: Codable, Equatable, Sendable {
    public struct Part: Codable, Equatable, Sendable {
        public var seconds: Int
        public var average: Int
        /// The frame rate of the slow moments: one second in twenty is slower than this.
        public var low: Int
        public init(seconds: Int, average: Int, low: Int) { self.seconds = seconds; self.average = average; self.low = low }
    }
    /// What was measured with one and the same settings.
    public struct Run: Codable, Equatable, Sendable {
        public var settings: GameSettings, map: Part?, battle: Part?
        public init(settings: GameSettings, map: Part?, battle: Part?) { self.settings = settings; self.map = map; self.battle = battle }
    }
    public var date: Date
    public var settings: GameSettings?
    public var map: Part?
    public var battle: Part?
    /// The share of the time macOS was short of memory, 0...1.
    public var memoryShort: Double?
    /// The last session with other settings, to see what a change did.
    public var before: Run?
    var run: Run? { settings.map { Run(settings: $0, map: map, battle: battle) } }
    public init(date: Date, settings: GameSettings?, map: Part?, battle: Part?, memoryShort: Double? = nil, before: Run? = nil) { self.date = date; self.settings = settings; self.map = map; self.battle = battle; self.memoryShort = memoryShort; self.before = before }

    /// Reads the session that just ended and keeps it. Without enough frames the last known one stays.
    @discardableResult
    public static func record(_ paths: Paths, settings: GameSettings?, memoryShort: Double? = nil, now: Date = Date()) -> PlaySession? {
        let fm = FileManager.default
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        let logs = ((try? fm.contentsOfDirectory(at: paths.gameLogs, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []).filter { $0.lastPathComponent.range(of: #"^rgl_log_\d+\.txt$"#, options: .regularExpression) != nil }
        guard let log = logs.max(by: { date($0) < date($1) }), let game = try? Data(contentsOf: log, options: .mappedIfSafe), let frames = try? Data(contentsOf: paths.logFile, options: .mappedIfSafe) else { return last(paths) }
        let (map, battle) = measure(frameLog: String(decoding: frames, as: UTF8.self), gameLog: String(decoding: game, as: UTF8.self))
        guard map != nil || battle != nil else { return last(paths) }
        let old = last(paths), session = PlaySession(date: now, settings: settings, map: map, battle: battle, memoryShort: memoryShort, before: old?.settings == settings ? old?.before : old?.run ?? old?.before)
        if let data = try? JSONEncoder().encode(session) { try? data.write(to: paths.sessionFile, options: .atomic) }
        return session
    }
    /// The last session, also when this app was closed while the game still ran.
    public static func current(_ paths: Paths, settings: GameSettings?) -> PlaySession? {
        let known = last(paths), log = (try? paths.logFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        guard let log, log > known?.date ?? .distantPast else { return known }
        return record(paths, settings: settings, now: log)
    }
    public static func last(_ paths: Paths) -> PlaySession? { (try? Data(contentsOf: paths.sessionFile)).flatMap { try? JSONDecoder().decode(PlaySession.self, from: $0) } }

    private enum Screen { case map, battle, other }

    static func measure(frameLog: String, gameLog: String) -> (map: Part?, battle: Part?) {
        // Both logs carry the time of day only in part, so everything is seconds since midnight, and a night of playing keeps counting up.
        func clock(_ s: Substring, after last: Double) -> Double? {
            let p = s.split(separator: ":"); guard p.count == 3, let h = Double(p[0]), let m = Double(p[1]), let sec = Double(p[2]) else { return nil }
            var t = h * 3600 + m * 60 + sec; while t < last - 43_200 { t += 86_400 }; return t
        }
        var screens: [(from: Double, screen: Screen)] = [], last = 0.0
        for line in gameLog.split(whereSeparator: \.isNewline) where line.hasPrefix("[") && line.contains("Screen::HandleResume") {
            guard let t = clock(line.dropFirst().prefix { $0 != "]" }, after: last) else { continue }
            last = t; screens.append((t, line.contains(".MapScreen::") ? .map : line.contains(".MissionScreen::") ? .battle : .other))
        }
        guard let first = screens.first else { return (nil, nil) }
        var seconds: [Screen: [(ms: Double, frames: Int)]] = [:], i = 0; last = first.from
        var isBehind = false       // another program was in front, and the game drew less on purpose
        for line in frameLog.split(whereSeparator: \.isNewline) {
            if line == "@behind" { isBehind = true; continue }; if line == "@front" { isBehind = false; continue }; if isBehind { continue }
            guard let mark = line.range(of: " metal-HUD: "), let time = line.split(separator: " ", maxSplits: 2).dropFirst().first, let t = clock(time, after: last), t >= first.from else { continue }
            last = t; while i + 1 < screens.count, screens[i + 1].from <= t { i += 1 }
            guard t - screens[i].from > 10 else { continue }       // the first seconds are loading, not playing
            let values = line[mark.upperBound...].split(separator: ",").dropFirst(3), intervals = values.enumerated().filter { $0.offset % 2 == 0 }.compactMap { Double($0.element) }
            let ms = intervals.reduce(0, +); if ms > 0 { seconds[screens[i].screen, default: []].append((ms, intervals.count)) }
        }
        func part(_ s: Screen) -> Part? {
            guard let all = seconds[s], all.count >= 30 else { return nil }
            let ms = all.reduce(0) { $0 + $1.ms }, frames = all.reduce(0) { $0 + $1.frames }, each = all.map { Double($0.frames) * 1000 / $0.ms }.sorted()
            return Part(seconds: Int(ms / 1000), average: Int((Double(frames) * 1000 / ms).rounded()), low: Int(each[each.count / 20].rounded()))
        }
        return (part(.map), part(.battle))
    }
}
