import Foundation

public struct Profile: Codable, Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var name: String
    public var enabled: [String]
    public var banner: Banner
    public init(name: String, enabled: [String], banner: Banner = Banner()) { self.name = name; self.enabled = enabled; self.banner = banner }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id); name = try c.decode(String.self, forKey: .name); enabled = try c.decode([String].self, forKey: .enabled)
        banner = (try? c.decode(Banner.self, forKey: .banner)) ?? Banner()
    }
}

/// Each profile flies its own colours, so campaigns are told apart at a glance.
public struct Banner: Codable, Hashable, Sendable {
    public enum Field: String, Codable, CaseIterable, Sendable { case red, blue, green, gold, purple, teal, black }
    public enum Charge: String, Codable, CaseIterable, Sendable { case chevron, cross, saltire, bend, bar, quarters }
    public var field: Field, charge: Charge
    public init(field: Field = .red, charge: Charge = .chevron) { self.field = field; self.charge = charge }
    /// The first colours nobody uses yet.
    public static func next(after used: [Banner]) -> Banner {
        let i = used.count; return Banner(field: Field.allCases.first { f in !used.contains { $0.field == f } } ?? Field.allCases[i % Field.allCases.count], charge: Charge.allCases[i % Charge.allCases.count])
    }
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
        // A new setup starts with the libraries on, so any mod turned on later just works.
        let installed = Set(Library.scan(paths).mods.map(\.id))
        return ProfileStore(first: Profile(name: defaultName, enabled: ModInfo.libraries.filter(installed.contains)))
    }

    public func save(_ paths: Paths) throws {
        try FileManager.default.createDirectory(at: paths.home, withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(self).write(to: paths.profilesFile, options: .atomic)
    }

    public mutating func add(name: String, copying: Bool) {
        let new = Profile(name: name, enabled: copying ? active.enabled : [], banner: Banner.next(after: profiles.map(\.banner))); profiles.append(new); activeID = new.id
    }
    public mutating func removeActive() {
        guard profiles.count > 1 else { return }
        profiles.removeAll { $0.id == activeID }; activeID = profiles[0].id
    }
}
