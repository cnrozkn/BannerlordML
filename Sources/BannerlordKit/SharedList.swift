import Foundation

/// A profile's mods as a small file, so somebody else can play with the same ones. It holds names and links, never the mods themselves.
public struct SharedList: Codable, Equatable, Sendable {
    public struct Item: Codable, Hashable, Identifiable, Sendable {
        public var id: String, name: String, version: String
        /// The Steam Workshop item, or else the page the author named.
        public var workshop: String?
        public var page: URL?
    }
    public var format = 1
    public var name: String
    public var game: String?
    public var mods: [Item]

    public static let fileExtension = "bannerlordml"
    static let hosts = ["nexusmods.com", "steamcommunity.com", "github.com"]

    public init(name: String, library: Library, order: [String], links: [String: NexusLink] = [:]) {
        self.name = name; game = library.gameVersion?.short
        mods = order.compactMap { id in library.mods.first { $0.id == id && !$0.isOfficial } }.map { m in
            if case let .workshop(item) = m.source { return Item(id: m.id, name: m.name, version: m.version, workshop: item, page: nil) }
            return Item(id: m.id, name: m.name, version: m.version, workshop: nil, page: links[m.id].map { Nexus.page($0.mod) } ?? m.url.flatMap(Self.known))
        }
    }

    /// The file comes from somebody else, so only what looks right is taken over.
    public static func read(_ data: Data) -> SharedList? {
        guard data.count < 1_000_000, var list = try? JSONDecoder().decode(SharedList.self, from: data), list.format == 1, list.mods.count <= 500 else { return nil }
        func line(_ s: String, _ limit: Int) -> String { String(s.components(separatedBy: .controlCharacters).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(limit)) }
        var seen = Set<String>(); list.name = line(list.name, 60); list.game = list.game.map { line($0, 20) }
        list.mods = list.mods.compactMap { m in
            guard m.id.range(of: #"^[\w.\- ()']{1,120}$"#, options: .regularExpression) != nil, seen.insert(m.id).inserted else { return nil }
            return Item(id: m.id, name: line(m.name.isEmpty ? m.id : m.name, 120), version: line(m.version, 30), workshop: m.workshop.flatMap { !$0.isEmpty && $0.count < 20 && $0.allSatisfy(\.isASCIIDigit) ? $0 : nil }, page: m.page.flatMap(known))
        }
        return list.mods.isEmpty ? nil : list
    }
    private static func known(_ u: URL) -> URL? { guard u.scheme == "https", let h = u.host()?.lowercased(), hosts.contains(where: { h == $0 || h.hasSuffix("." + $0) }) else { return nil }; return u }

    public func data() throws -> Data { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; return try e.encode(self) }

    /// For a post or a chat.
    public var text: String {
        ([name + (game.map { ", Bannerlord \($0)" } ?? "")] + mods.enumerated().map { i, m in "\(i + 1). \(m.name) \(m.version)" + ((m.workshop.map { "https://steamcommunity.com/sharedfiles/filedetails/?id=\($0)" } ?? m.page?.absoluteString).map { "  \($0)" } ?? "") }).joined(separator: "\n")
    }
    public func missing(in library: Library) -> [Item] { mods.filter { m in !library.mods.contains { $0.id == m.id } } }
}
private extension Character { var isASCIIDigit: Bool { ("0"..."9").contains(self) } }
