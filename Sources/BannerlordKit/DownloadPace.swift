import Foundation

/// How fast a download runs and how long it still takes, from what arrived in the last minutes.
public struct DownloadPace: Sendable {
    private var samples: [(at: Date, bytes: Int)] = []
    public init() {}

    public mutating func add(_ bytes: Int, at now: Date = Date()) {
        if let last = samples.last, bytes < last.bytes { samples = [] }        // Steam moves finished files away
        samples.append((now, bytes)); samples.removeAll { now.timeIntervalSince($0.at) > 180 }
    }
    /// Nil until there is enough to go by, and while nothing arrives.
    public var bytesPerSecond: Double? {
        guard let a = samples.first, let b = samples.last, b.at.timeIntervalSince(a.at) >= 20, b.bytes > a.bytes else { return nil }
        return Double(b.bytes - a.bytes) / b.at.timeIntervalSince(a.at)
    }
    public func secondsLeft(of total: Int) -> Int? { guard let speed = bytesPerSecond, let have = samples.last?.bytes, total > have else { return nil }; return Int(Double(total - have) / speed) }
}
