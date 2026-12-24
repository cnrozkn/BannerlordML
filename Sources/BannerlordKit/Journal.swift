import Foundation

/// What became of each campaign, day by day. The game overwrites its saves; this notes the few numbers in front of each one.
public struct Journal: Codable, Equatable, Sendable {
    public struct Entry: Codable, Hashable, Sendable {
        public var day: Int, date: Date, level: Int, gold: Int, troops: Int, fiefs: Int
        public init(day: Int, date: Date, level: Int, gold: Int, troops: Int, fiefs: Int) { self.day = day; self.date = date; self.level = level; self.gold = gold; self.troops = troops; self.fiefs = fiefs }
    }
    public enum Milestone: Hashable, Sendable { case level(Int), gold(Int), troops(Int), firstFief }

    /// By the game's own number for the campaign, in the order it was played.
    public var campaigns: [String: [Entry]] = [:]
    public init() {}

    private static func file(_ paths: Paths) -> URL { paths.home.appending(path: "journal.json") }
    public static func load(_ paths: Paths) -> Journal {
        if let j = (try? Data(contentsOf: file(paths))).flatMap({ try? JSONDecoder().decode(Journal.self, from: $0) }) { return j }
        var j = Journal(); j.note(SaveBackup.all(paths).flatMap(\.files).compactMap(SaveFile.read)); return j       // begins with what the backups still know
    }
    public func save(_ paths: Paths) throws { try JSONEncoder().encode(self).write(to: Self.file(paths), options: .atomic) }

    /// True when there was something new in these saves.
    @discardableResult public mutating func note(_ saves: [SaveFile]) -> Bool {
        var new = false
        for s in saves { guard let game = s.game, let day = s.day, let gold = s.gold else { continue }
            var list = campaigns[game] ?? []
            guard !list.contains(where: { $0.day == day && abs($0.date.timeIntervalSince(s.modified)) < 2 }) else { continue }
            list.append(Entry(day: day, date: s.modified, level: s.level ?? 1, gold: gold, troops: s.troops ?? 0, fiefs: s.fiefs ?? 0)); list.sort { $0.date < $1.date }
            if list.count > 1500 { list = list.enumerated().filter { $0.offset % 2 == 0 || $0.offset > list.count - 200 }.map(\.element) }
            campaigns[game] = list; new = true
        }
        return new
    }

    /// The campaign as it really went: going on from an older save undoes the days after it.
    public func course(_ game: String?) -> [Entry] {
        var line: [Entry] = []
        for e in campaigns[game ?? ""] ?? [] { line.removeAll { $0.day >= e.day }; line.append(e) }
        return line
    }

    public static func milestones(_ course: [Entry]) -> [(day: Int, what: Milestone)] {
        guard let first = course.first else { return [] }
        var found: [(Int, Milestone)] = []
        func passed(_ steps: [Int], _ value: (Entry) -> Int, _ make: (Int) -> Milestone) { for s in steps where value(first) < s { if let e = course.first(where: { value($0) >= s }) { found.append((e.day, make(s))) } } }
        passed([10, 20, 30, 40], \.level) { .level($0) }; passed([10_000, 100_000, 1_000_000], \.gold) { .gold($0) }; passed([50, 100, 200, 400], \.troops) { .troops($0) }; passed([1], \.fiefs) { _ in .firstFief }
        return found.sorted { $0.0 < $1.0 }.map { (day: $0.0, what: $0.1) }
    }
}
