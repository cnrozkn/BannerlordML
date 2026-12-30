import CryptoKit
import Foundation

/// Nexus Mods' public query service. It answers without an account: search, files and recognising a file by its fingerprint.
/// Downloads are not part of it; those happen on the site, in the person's own browser.
public struct Nexus: Sendable {
    public static let game = "mountandblade2bannerlord", gameID = 3174

    public struct Mod: Decodable, Identifiable, Hashable, Sendable {
        public var modId: Int, name: String, summary: String?, author: String?, version: String?
        public var updatedAt: Date, endorsements: Int, downloads: Int, thumbnailUrl: URL?
        public var id: Int { modId }
        public var page: URL { Nexus.page(modId) }
    }
    public struct File: Decodable, Hashable, Sendable {
        public var fileId: Int, name: String, version: String, categoryId: Int, date: Int, modId: Int?
        /// 1 main, 2 update, 3 optional, 5 other. The rest are old, deleted or archived.
        var isOffered: Bool { [1, 2, 3, 5].contains(categoryId) }
    }
    public enum Order: String, CaseIterable, Sendable { case popular, updated, new }
    public struct Failure: Error {}

    let address: URL, appVersion: String
    public init(appVersion: String, address: URL = URL(string: "https://api.nexusmods.com/v2/graphql")!) { self.appVersion = appVersion; self.address = address }

    public static func page(_ mod: Int) -> URL { URL(string: "https://www.nexusmods.com/\(game)/mods/\(mod)")! }
    public static func filesPage(_ mod: Int) -> URL { URL(string: "https://www.nexusmods.com/\(game)/mods/\(mod)?tab=files")! }

    /// Nexus asks every application to say what it is.
    static func headers(_ appVersion: String) -> [String: String] { ["Application-Name": "BannerlordML", "Application-Version": appVersion, "User-Agent": "BannerlordML/\(appVersion)"] }

    // MARK: Questions

    public func search(_ text: String, order: Order, offset: Int = 0, count: Int = 20) async throws -> (total: Int, mods: [Mod]) {
        struct Answer: Decodable { struct Page: Decodable { var totalCount: Int; var nodes: [Mod] }; var mods: Page }
        func equals(_ value: Any) -> [[String: Any]] { [["value": value, "op": "EQUALS"]] }
        var filter: [String: Any] = ["gameDomainName": equals(Self.game), "status": equals("published"), "adultContent": equals(false)]
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines).filter { $0 != "*" }; if !words.isEmpty { filter["name"] = [["value": words, "op": "WILDCARD"]] }
        let sort = [order == .popular ? "endorsements" : order == .updated ? "updatedAt" : "createdAt": ["direction": "DESC"]]
        let a: Answer = try await ask("query($f:ModsFilter,$s:[ModsSort!],$o:Int,$c:Int){mods(filter:$f,sort:$s,offset:$o,count:$c){totalCount nodes{modId name summary author version updatedAt endorsements downloads thumbnailUrl}}}", ["f": filter, "s": [sort], "o": offset, "c": count])
        return (a.mods.totalCount, a.mods.nodes)
    }

    /// Every file of these mods, a handful of mods per request.
    public func files(of mods: [Int]) async throws -> [Int: [File]] {
        var all: [Int: [File]] = [:]; let ids = Array(Set(mods)).sorted()
        for start in stride(from: 0, to: ids.count, by: 20) {
            let part = ids[start..<min(start + 20, ids.count)]
            let a: [String: [File]?] = try await ask("{" + part.map { "m\($0):modFiles(modId:\($0),gameId:\(Self.gameID)){fileId name version categoryId date}" }.joined(separator: " ") + "}")
            for id in part { if let files = a["m\(id)"] ?? nil { all[id] = files } }
        }
        return all
    }

    /// The file with this MD5 fingerprint, whatever it is called now. The same file can belong to other games too.
    public func recognize(md5: String) async throws -> File? {
        struct Answer: Decodable { struct Hash: Decodable { var gameId: Int; var modFile: File? }; var fileHashes: [Hash] }
        let a: Answer = try await ask("query($h:[String!]!){fileHashes(md5s:$h){gameId modFile{modId fileId name version categoryId date}}}", ["h": [md5]])
        return a.fileHashes.filter { $0.gameId == Self.gameID }.compactMap(\.modFile).max { $0.date < $1.date }
    }

    private struct Envelope<D: Decodable>: Decodable { var data: D? }
    private func ask<T: Decodable>(_ query: String, _ variables: [String: Any] = [:]) async throws -> T {
        var r = URLRequest(url: address, timeoutInterval: 20); r.httpMethod = "POST"; r.httpBody = try JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        for (k, v) in Self.headers(appVersion).merging(["Content-Type": "application/json"], uniquingKeysWith: { $1 }) { r.setValue(v, forHTTPHeaderField: k) }
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: r)
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        guard (response as? HTTPURLResponse)?.statusCode == 200, let answer = try decoder.decode(Envelope<T>.self, from: data).data else { throw Failure() }
        return answer
    }

    // MARK: What belongs to what

    /// `Name-9953-1-3-13-1770011214.zip`: Nexus puts the mod's number into every file name.
    public static func modID(fileName: String) -> Int? { fileName.firstMatch(of: #/-(\d{1,7})-[^\/]*-\d{9,10}(?: ?\(\d+\))?\.(?:zip|7z|rar)$/#.ignoresCase()).flatMap { Int($0.1) } }
    public static func modID(page: URL?) -> Int? {
        guard let page, let host = page.host()?.lowercased(), host == "nexusmods.com" || host.hasSuffix(".nexusmods.com") else { return nil }
        return page.path().firstMatch(of: #/^\/mountandblade2bannerlord\/mods\/(\d+)/#).flatMap { Int($0.1) }
    }
    public static func md5(_ file: URL) throws -> String {
        let h = try FileHandle(forReadingFrom: file); defer { try? h.close() }; var md5 = Insecure.MD5()
        while let part = try h.read(upToCount: 4_194_304), !part.isEmpty { md5.update(data: part) }
        return md5.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The file that replaces the installed one, if its author has put one up.
    public static func newer(than link: NexusLink, version: String, in files: [File]) -> File? {
        let main = files.filter { $0.categoryId == 1 }
        guard let id = link.file else {      // installed before we knew where it came from: only the version can tell
            guard let mine = ModVersion(version) else { return nil }
            return main.filter { ModVersion($0.version).map { mine < $0 } ?? false }.max { ModVersion($0.version)! < ModVersion($1.version)! }
        }
        let mine = files.first { $0.fileId == id }, later = main.filter { $0.fileId != id && $0.date > mine?.date ?? link.date ?? 0 }, same = later.filter { $0.name == mine?.name }
        // A file still on offer is only replaced by a later one of the same name: a mod may offer several side by side.
        return (mine?.isOffered == true ? same : same.isEmpty ? later : same).max { $0.date < $1.date }
    }

    /// A finished download of this mod that arrived since then. Browsers give unfinished ones another ending.
    public static func arrival(of mod: Int, in folder: URL, since: Date) throws -> URL? {
        let keys: Set<URLResourceKey> = [.addedToDirectoryDateKey, .contentModificationDateKey, .fileSizeKey]
        return try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles).compactMap { u -> (URL, Date)? in
            guard modID(fileName: u.lastPathComponent) == mod, let v = try? u.resourceValues(forKeys: keys), v.fileSize ?? 0 > 0 else { return nil }
            let date = max(v.addedToDirectoryDate ?? .distantPast, v.contentModificationDate ?? .distantPast); return date >= since ? (u, date) : nil
        }.max { $0.1 < $1.1 }?.0
    }
}

/// Which Nexus file a mod was installed from.
public struct NexusLink: Codable, Hashable, Sendable {
    public var mod: Int, file: Int?, date: Int?
    public init(mod: Int, file: Int? = nil, date: Int? = nil) { self.mod = mod; self.file = file; self.date = date }

    public static func load(_ paths: Paths) -> [String: NexusLink] { (try? Data(contentsOf: paths.nexusFile)).flatMap { try? JSONDecoder().decode([String: NexusLink].self, from: $0) } ?? [:] }
    public static func save(_ links: [String: NexusLink], _ paths: Paths) throws { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys]; try e.encode(links).write(to: paths.nexusFile, options: .atomic) }
}
