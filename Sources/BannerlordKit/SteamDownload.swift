import Foundation

/// How far Steam's download of the game really is.
///
/// Disk usage says nothing: Steam reserves room for every file first, and 14 GB were taken before the first byte arrived.
/// The manifest has the true number, but Steam only saves it when something changes, sometimes hours apart. In between it
/// writes its speed to a log about once a minute, so that is added up from the last saved number on.
public struct SteamDownload: Equatable, Sendable {
    public var bytes: Int, total: Int
    /// Over the last minutes. Nil when Steam has not said anything lately.
    public var bytesPerSecond: Double?
    /// The last sign that something moved.
    public var lastSign: Date?

    public var fraction: Double { total > 0 ? min(0.99, Double(bytes) / Double(total)) : 0 }     // the last percent is putting files in place
    public var secondsLeft: Int? { bytesPerSecond.flatMap { $0 > 0 && total > bytes ? Int(Double(total - bytes) / $0) : nil } }

    public static func read(_ paths: Paths, now: Date = Date()) -> SteamDownload? {
        guard let manifest = Manifest(contentsOf: paths.manifest), let total = manifest["BytesToDownload"], total > 0 else { return nil }
        let saved = (try? paths.manifest.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        let log = (try? Data(contentsOf: paths.steam.appending(path: "logs/content_log.txt"), options: .mappedIfSafe)).map { String(decoding: $0.suffix(2_000_000), as: UTF8.self) } ?? ""
        return add(up: log, to: manifest["BytesDownloaded"] ?? 0, savedAt: saved, total: total, now: now)
    }

    /// What Steam wants to have free, if it stopped for want of room. It pauses then (512) and notes the reason (12) at once.
    public static func roomNeeded(_ paths: Paths) -> Int? {
        guard let m = Manifest(contentsOf: paths.manifest), m["UpdateResult"] == 12, (m["StateFlags"] ?? 0) & 512 != 0 else { return nil }
        return max(0, (m["BytesToStage"] ?? 0) - (m["BytesStaged"] ?? 0))
    }

    static func add(up log: String, to saved: Int, savedAt: Date, total: Int, now: Date) -> SteamDownload {
        let clock = DateFormatter(); clock.locale = Locale(identifier: "en_US_POSIX"); clock.dateFormat = "yyyy-MM-dd HH:mm:ss"
        var bytes = Double(saved), at = savedAt, sign: Date? = saved > 0 ? savedAt : nil, recent: [Double] = []
        for line in log.split(whereSeparator: \.isNewline) where line.contains("Current download rate:") {
            guard let m = line.firstMatch(of: #/^\[([0-9: -]{19})\] Current download rate: ([\d.]+) Mbps/#), let time = clock.date(from: String(m.1)), let megabits = Double(m.2), time > savedAt, time <= now.addingTimeInterval(5) else { continue }
            let speed = megabits * 1_000_000 / 8
            bytes += speed * min(90, time.timeIntervalSince(at)); at = time          // a longer gap was a pause, not a download
            if now.timeIntervalSince(time) < 330 { recent.append(speed) }; if speed > 0 { sign = time }
        }
        return SteamDownload(bytes: min(total, Int(bytes)), total: total, bytesPerSecond: recent.isEmpty ? nil : recent.reduce(0, +) / Double(recent.count), lastSign: sign)
    }
}
