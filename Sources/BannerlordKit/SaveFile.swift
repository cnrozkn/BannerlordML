import Foundation

/// The header Bannerlord writes in front of every save: a length, then JSON with the module list.
public struct SaveFile: Identifiable, Hashable, Sendable {
    public var url: URL
    public var modified: Date
    public var character: String
    public var level: Int?
    public var day: Int?
    public var gameVersion: String
    /// Module *names* (not ids), as the game stores them.
    public var modules: [String]
    public var gold: Int?
    public var troops: Int?
    public var fiefs: Int?
    /// The campaign it belongs to. Older games did not write one.
    public var game: String?
    /// The clan's banner in the game: numbers of its cloth and its sign in the game's colour table.
    public var clothColor: Int?
    public var signColor: Int?
    public var id: URL { url }
    public var title: String { url.deletingPathExtension().lastPathComponent }
    public var isIronman: Bool { title.hasPrefix("Ironman") }

    private struct Header: Decodable { var List: [String: String] }

    public static func read(_ url: URL) -> SaveFile? {
        guard let file = try? FileHandle(forReadingFrom: url), let head = try? file.read(upToCount: 4), head.count == 4 else { return nil }
        defer { try? file.close() }
        let length = head.enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
        guard (2...4_000_000).contains(length), let body = try? file.read(upToCount: length), body.count == length,
              let list = (try? JSONDecoder().decode(Header.self, from: body))?.List else { return nil }
        let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        // Ten numbers for each layer: shape, two colours, then size and place. The first layer is the cloth, the next the sign.
        let banner = (list["ClanBannerCode"] ?? "").split(separator: ".").map { Int($0) }
        var save = SaveFile(url: url, modified: date, character: list["CharacterName"] ?? "", level: list["MainHeroLevel"].flatMap { Int($0) },
                        day: list["DayLong"].flatMap { Double($0) }.map { Int($0) }, gameVersion: list["ApplicationVersion"] ?? "",
                        modules: (list["Modules"] ?? "").split(separator: ";").map(String.init))
        save.gold = list["MainHeroGold"].flatMap { Int($0) }; save.troops = list["MainPartyHealthyMemberCount"].flatMap { Int($0) }; save.fiefs = list["ClanFiefs"].flatMap { Int($0) }; save.game = list["UniqueGameId"].flatMap { $0.isEmpty ? nil : $0 }
        if banner.count >= 10 { save.clothColor = banner[1] }; if banner.count >= 20 { save.signColor = banner[11] }
        return save
    }

    public static func all(_ paths: Paths) -> [SaveFile] {
        ((try? FileManager.default.contentsOfDirectory(at: paths.saves, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "sav" }.compactMap(read).sorted { $0.modified > $1.modified }
    }

    public struct Comparison: Equatable, Sendable {
        public var missing: [String] = []       // in the save, not installed
        public var off: [String] = []           // in the save, installed but off (ids)
        public var extra: [String] = []         // on now, not in the save (ids)
        public var olderGame = false
        public var matches: Bool { missing.isEmpty && off.isEmpty && extra.isEmpty }
    }

    /// Some mods put the game version in their name: "Xorberax's Legacy for v1.2.10".
    public static func key(_ name: String) -> String {
        name.lowercased().replacingOccurrences(of: #"\s*(for\s+)?\[?[ve]\d+(\.\d+)+\]?\s*$"#, with: "", options: .regularExpression)
    }

    public func uses(_ mod: ModInfo) -> Bool { let k = [Self.key(mod.name), Self.key(mod.id)]; return modules.contains { k.contains(Self.key($0)) } }
    /// From a game this one cannot go on with.
    public func isOlder(than game: ModVersion?) -> Bool { if let a = ModVersion(gameVersion), let game { a.majorMinor.lexicographicallyPrecedes(game.majorMinor) } else { false } }

    public func compare(library: Library, enabled: [String]) -> Comparison {
        var result = Comparison()
        let official = Set(library.official.map { Self.key($0.name) } + library.official.map { Self.key($0.id) })
        let saved = modules.filter { !official.contains(Self.key($0)) }, savedKeys = Set(saved.map(Self.key))
        for name in saved {
            guard let mod = library.mods.first(where: { Self.key($0.name) == Self.key(name) || Self.key($0.id) == Self.key(name) }) else { result.missing.append(name); continue }
            if !enabled.contains(mod.id) { result.off.append(mod.id) }
        }
        result.extra = enabled.filter { id in library.mods.first { $0.id == id }.map { !savedKeys.contains(Self.key($0.name)) && !savedKeys.contains(Self.key($0.id)) } ?? false }
        result.olderGame = isOlder(than: library.gameVersion)
        return result
    }
}

/// The game's table of banner colours, read from the installed game, never shipped with this app.
public enum BannerColors {
    public static func read(_ paths: Paths) -> [Int: UInt32] {
        guard let text = try? String(contentsOf: paths.modules.appending(path: "Native/ModuleData/banner_icons.xml"), encoding: .utf8) else { return [:] }
        return text.matches(of: #/<Color\s+id="(\d+)"\s+hex="0x[0-9A-Fa-f]{2}([0-9A-Fa-f]{6})"/#).reduce(into: [:]) { t, m in if let id = Int(m.1), let c = UInt32(m.2, radix: 16) { t[id] = c } }
    }
}

public struct SaveBackup: Identifiable, Hashable, Sendable {
    public var folder: URL
    public var date: Date
    public var files: [URL]
    public var id: URL { folder }

    private static var stamp: DateFormatter {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH.mm.ss"; return f
    }

    public static func all(_ paths: Paths) -> [SaveBackup] {
        ((try? FileManager.default.contentsOfDirectory(at: paths.saveBackups, includingPropertiesForKeys: nil)) ?? []).compactMap { folder in
            guard let date = stamp.date(from: folder.lastPathComponent) else { return nil }
            let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "sav" }
            return SaveBackup(folder: folder, date: date, files: files.sorted { $0.lastPathComponent < $1.lastPathComponent })
        }.sorted { $0.date > $1.date }
    }

    /// Copies every save, unless nothing changed since the newest backup. Keeps the newest `keep`.
    @discardableResult
    public static func make(_ paths: Paths, now: Date = Date(), keep: Int = 15) throws -> SaveBackup? {
        let fm = FileManager.default
        let saves = ((try? fm.contentsOfDirectory(at: paths.saves, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "sav" }
        guard !saves.isEmpty else { return nil }
        func signature(_ files: [URL]) -> Set<String> {
            Set(files.map { f in
                let a = try? fm.attributesOfItem(atPath: f.path)
                return "\(f.lastPathComponent)|\(a?[.size] ?? 0)|\(Int((a?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0))"
            })
        }
        if let last = all(paths).first, signature(last.files) == signature(saves) { return nil }
        let folder = paths.saveBackups.appending(path: stamp.string(from: now))
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        for s in saves { try fm.copyItem(at: s, to: folder.appending(path: s.lastPathComponent)) }
        for old in all(paths).dropFirst(keep) { try? fm.removeItem(at: old.folder) }
        return all(paths).first
    }

    /// Puts one save back. What it replaces is backed up first.
    public static func restore(_ file: URL, _ paths: Paths) throws {
        try make(paths)
        let target = paths.saves.appending(path: file.lastPathComponent), temp = paths.saves.appending(path: "." + file.lastPathComponent + ".restore")
        try? FileManager.default.removeItem(at: temp)
        try FileManager.default.copyItem(at: file, to: temp)
        if FileManager.default.fileExists(atPath: target.path) { _ = try FileManager.default.replaceItemAt(target, withItemAt: temp) }
        else { try FileManager.default.moveItem(at: temp, to: target) }
    }
}
