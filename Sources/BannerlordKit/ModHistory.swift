import CryptoKit
import Foundation

/// Copies of Workshop mods as they were when a session went well. Steam updates mods without asking, and a new version can break
/// a campaign; with these there is a way back. On APFS a copy shares its blocks with the original, so it takes room only once
/// Steam has replaced the mod.
public struct ModHistory: Codable, Equatable, Sendable {
    public struct Kept: Codable, Hashable, Sendable {
        public var version: String, mark: String, date: Date
        /// Below `mod-history`. Nil for mods too large to keep: then only the change is noticed.
        public var folder: String?
    }
    /// By module id, the newest first.
    public var kept: [String: [Kept]] = [:]
    /// Mods somebody went back with. Their copy lies in Modules, where it goes before Steam's.
    public var held: [String: String] = [:]
    public init() {}

    static func root(_ paths: Paths) -> URL { paths.home.appending(path: "mod-history") }
    private static func index(_ paths: Paths) -> URL { root(paths).appending(path: "index.json") }
    public static func load(_ paths: Paths) -> ModHistory { (try? Data(contentsOf: index(paths))).flatMap { try? JSONDecoder().decode(ModHistory.self, from: $0) } ?? ModHistory() }
    private func save(_ paths: Paths) throws { try FileManager.default.createDirectory(at: Self.root(paths), withIntermediateDirectories: true); try JSONEncoder().encode(self).write(to: Self.index(paths), options: .atomic) }

    /// Remembers the versions a good session was played with. Keeps the newest three of each mod, and nothing of mods that are gone.
    public mutating func remember(_ mods: [ModInfo], installed: Set<String>, _ paths: Paths, now: Date = Date(), largest: Int = 2_000_000_000) throws {
        for mod in mods { if case .workshop = mod.source { try? note(mod, paths, now, largest) } }       // one that cannot be copied must not cost the others
        for id in kept.keys where !installed.contains(id) && held[id] == nil { forget(id, paths) }
        try save(paths)
    }
    private mutating func note(_ mod: ModInfo, _ paths: Paths, _ now: Date, _ largest: Int) throws {
        let fm = FileManager.default, mark = Self.mark(mod.folder); var list = kept[mod.id] ?? []
        if list.first?.mark == mark { list[0].date = now; kept[mod.id] = list; return }
        var new = Kept(version: mod.version, mark: mark, date: now)
        if let known = list.firstIndex(where: { $0.mark == mark }) { new = list.remove(at: known); new.date = now }       // Steam went back by itself
        else if Self.size(mod.folder) <= largest {
            let place = "\(mod.id)/\(Int(now.timeIntervalSince1970))/\(mod.folder.lastPathComponent)", target = Self.root(paths).appending(path: place), parent = target.deletingLastPathComponent()
            try fm.createDirectory(at: parent, withIntermediateDirectories: true); try? fm.removeItem(at: target)
            do { try fm.copyItem(at: mod.folder, to: target) } catch { try? fm.removeItem(at: parent); throw error }
            new.folder = place
        }
        list.insert(new, at: 0)
        for old in list.dropFirst(3) { if let f = old.folder { try? fm.removeItem(at: Self.root(paths).appending(path: f).deletingLastPathComponent()) } }
        kept[mod.id] = Array(list.prefix(3))
    }
    private mutating func forget(_ id: String, _ paths: Paths) { try? FileManager.default.removeItem(at: Self.root(paths).appending(path: id)); kept[id] = nil }
    /// After its mod was removed: the copies would keep the room it took.
    public mutating func drop(_ id: String, _ paths: Paths) throws { guard kept[id] != nil || held[id] != nil else { return }; forget(id, paths); held[id] = nil; try save(paths) }

    /// Mods that are not what they were in the last good session, with what they were then.
    public func changes(in library: Library) -> [String: Kept] {
        library.mods.reduce(into: [:]) { all, m in if case .workshop = m.source, let last = kept[m.id]?.first, last.mark != Self.mark(m.folder) { all[m.id] = last } }
    }
    /// The copy to go back to: the newest one that differs from what is installed.
    public func earlier(than mod: ModInfo) -> Kept? {
        guard case .workshop = mod.source else { return nil }
        let now = Self.mark(mod.folder); return kept[mod.id]?.first { $0.mark != now && $0.folder != nil }
    }

    /// Puts the kept copy into Modules. The game takes that one, and Steam cannot touch it.
    public mutating func goBack(_ id: String, to old: Kept, _ paths: Paths) throws {
        guard let place = old.folder else { return }; let source = Self.root(paths).appending(path: place)
        let target = paths.modules.appending(path: id); try FileManager.default.createDirectory(at: paths.modules, withIntermediateDirectories: true); try FileManager.default.copyItem(at: source, to: target)
        held[id] = old.version; try save(paths)
    }
    /// Back to the version Steam has. Only ever removes the copy this put there.
    public mutating func release(_ id: String, _ paths: Paths) throws {
        guard held[id] != nil else { return }; try? FileManager.default.removeItem(at: paths.modules.appending(path: id)); held[id] = nil; try save(paths)
    }
    /// Whether this is such a copy, and not one somebody installed by hand meanwhile.
    public func holds(_ mod: ModInfo) -> Bool { mod.source == .manual && held[mod.id] == mod.version && mod.folder.lastPathComponent == mod.id }

    // MARK: Telling versions apart

    /// A fingerprint of what the game loads: the module's description and its programs. Version numbers are not always raised.
    static func mark(_ folder: URL) -> String {
        let fm = FileManager.default, bin = folder.appending(path: "bin/Win64_Shipping_Client")
        let files = [folder.appending(path: "SubModule.xml")] + ((try? fm.contentsOfDirectory(at: bin, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension.lowercased() == "dll" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        let stamp = files.map { f in let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]); return "\(f.lastPathComponent) \(v?.fileSize ?? 0) \(v?.contentModificationDate?.timeIntervalSince1970 ?? 0)" }.joined(separator: "|")
        if let known = marks.get(folder.path, stamp) { return known }
        var hash = SHA256(); for f in files { hash.update(data: Data(f.lastPathComponent.utf8)); if let d = try? Data(contentsOf: f, options: .mappedIfSafe) { hash.update(data: d) } }
        let mark = hash.finalize().prefix(12).map { String(format: "%02x", $0) }.joined(); marks.set(folder.path, stamp, mark); return mark
    }
    /// The app looks every few seconds; files that did not change are not read again.
    private final class Marks: @unchecked Sendable {
        private let lock = NSLock(); private var known: [String: (stamp: String, mark: String)] = [:]
        func get(_ path: String, _ stamp: String) -> String? { lock.withLock { known[path].flatMap { $0.stamp == stamp ? $0.mark : nil } } }
        func set(_ path: String, _ stamp: String, _ mark: String) { lock.withLock { known[path] = (stamp, mark) } }
    }
    private static let marks = Marks()
    public static func size(_ folder: URL) -> Int {
        var n = 0; for case let f as URL in FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.fileSizeKey]) ?? .init() { n += (try? f.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 }; return n
    }
}
