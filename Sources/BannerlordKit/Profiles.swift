import Foundation

public struct Profile: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var name: String
    public var enabled: [String]
    public init(name: String, enabled: [String]) { self.name = name; self.enabled = enabled }
}

public struct ProfileStore: Codable, Sendable {
    public var profiles: [Profile]
    public var activeID: UUID

    public var active: Profile {
        get { profiles.first { $0.id == activeID } ?? profiles[0] }
        set { if let i = profiles.firstIndex(where: { $0.id == newValue.id }) { profiles[i] = newValue } }
    }

    public init(first: Profile) { profiles = [first]; activeID = first.id }

    public static func load(_ paths: Paths, defaultName: String) -> ProfileStore {
        if let data = try? Data(contentsOf: paths.profilesFile),
           let store = try? JSONDecoder().decode(ProfileStore.self, from: data), !store.profiles.isEmpty { return store }
        let old = legacyList(paths), installed = Set(Library.scan(paths).mods.map(\.id))
        return ProfileStore(first: Profile(name: defaultName, enabled: old.isEmpty ? ModInfo.libraries.filter(installed.contains) : old))
    }

    /// The hand-kept list from before there was an app.
    static func legacyList(_ paths: Paths) -> [String] {
        ((try? String(contentsOf: paths.legacyModList, encoding: .utf8)) ?? "").split(whereSeparator: \.isNewline)
            .map { $0.prefix { $0 != "#" }.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    public func save(_ paths: Paths) throws {
        try FileManager.default.createDirectory(at: paths.home, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: paths.profilesFile, options: .atomic)
    }

    public mutating func add(name: String, copying: Bool) {
        let new = Profile(name: name, enabled: copying ? active.enabled : []); profiles.append(new); activeID = new.id
    }
    public mutating func removeActive() {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == activeID }; activeID = profiles[0].id
    }
}
