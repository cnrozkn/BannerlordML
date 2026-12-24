import Foundation

/// The Steam Workshop, as anybody can read it without an account. Subscribing needs Steam itself: see `Engine.workshop`.
public struct Workshop: Sendable {
    public struct Mod: Identifiable, Hashable, Sendable {
        public var id: String, title: String, summary: String, preview: URL?
        public var subscribers: Int, updated: Date, size: Int
        /// The newest game version its author has ticked. Many never tick one.
        public var newest: ModVersion?
        public var page: URL { Workshop.page(id) }
        /// Made for an earlier game than this one: 1.4 mods often break in 1.5, 1.5.6 mods rarely do in 1.5.7.
        public func isBehind(_ game: ModVersion?) -> Bool { if let newest, let game { newest.majorMinor.lexicographicallyPrecedes(game.majorMinor) } else { false } }
    }
    public enum Order: String, CaseIterable, Sendable { case trending = "trend", subscribed = "totaluniquesubscribers", updated = "lastupdated", new = "mostrecent" }
    public struct Failure: Error {}

    let site: URL, service: URL, appVersion: String
    public init(appVersion: String, site: URL = URL(string: "https://steamcommunity.com/workshop/browse/")!, service: URL = URL(string: "https://api.steampowered.com/ISteamRemoteStorage/GetPublishedFileDetails/v1/")!) { self.appVersion = appVersion; self.site = site; self.service = service }
    public static func page(_ id: String) -> URL { URL(string: "https://steamcommunity.com/sharedfiles/filedetails/?id=\(id)")! }

    /// Pages start at 1 and hold up to 30 mods. The site finds them; what is shown comes from Steam's documented service.
    public func search(_ text: String, order: Order, page: Int = 1) async throws -> (total: Int, mods: [Mod]) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        var query = ["appid": Paths.appID, "section": "readytouseitems", "browsesort": order.rawValue, "p": "\(page)"]
        if order == .trending { if words.isEmpty { query["days"] = "90" } else { query["browsesort"] = "textsearch" } }     // with words, the best match comes first
        if !words.isEmpty { query["searchtext"] = words }
        let html = String(decoding: try await load(URLRequest(url: site.appending(queryItems: query.sorted { $0.key < $1.key }.map(URLQueryItem.init)), timeoutInterval: 25)), as: UTF8.self)
        guard let found = Self.results(in: html) else { throw Failure() }
        return (found.total, try await details(found.ids))
    }

    /// The numbers of the mods on a results page, in its order. Nil when this is not a results page any more.
    static func results(in html: String) -> (total: Int, ids: [String])? {
        guard let start = html.firstMatch(of: #/total_count\\*":\s*(\d+)/#), let total = Int(start.1) else { return nil }
        var seen = Set<String>()
        return (total, html[start.range.upperBound...].matches(of: #/publishedfileid\\*":\s*\\*"(\d{5,20})\\*"/#).map { String($0.1) }.filter { seen.insert($0).inserted })
    }

    /// In the order asked for. Deleted and hidden ones are left out.
    public func details(_ ids: [String]) async throws -> [Mod] {
        guard !ids.isEmpty else { return [] }
        var r = URLRequest(url: service, timeoutInterval: 25); r.httpMethod = "POST"; r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = Data((["itemcount=\(ids.count)"] + ids.enumerated().map { "publishedfileids%5B\($0)%5D=\($1)" }).joined(separator: "&").utf8)
        return try Self.mods(in: try await load(r))
    }
    static func mods(in data: Data) throws -> [Mod] {
        struct Answer: Decodable {
            struct Tag: Decodable { var tag: String }
            struct File: Decodable { var publishedfileid: String, result: Int, consumer_app_id: Int?, title: String?, description: String?, preview_url: String?, subscriptions: Int?, time_updated: Double?, file_size: Number?, banned: Int?, tags: [Tag]? }
            struct Files: Decodable { var publishedfiledetails: [File] }
            /// Sizes come as text, but were numbers once.
            struct Number: Decodable { var value: Int; init(from d: Decoder) throws { let c = try d.singleValueContainer(); value = (try? c.decode(Int.self)) ?? (try? c.decode(String.self)).flatMap { Int($0) } ?? 0 } }
            var response: Files
        }
        return try JSONDecoder().decode(Answer.self, from: data).response.publishedfiledetails.compactMap { f in
            guard f.result == 1, f.banned ?? 0 == 0, f.consumer_app_id == Int(Paths.appID), let title = f.title, !title.isEmpty else { return nil }
            let versions = (f.tags ?? []).filter { $0.tag.wholeMatch(of: #/[veVE]?\d+\.\d+(\.\d+)*/#) != nil }.compactMap { ModVersion($0.tag) }
            // Steam makes the pictures smaller on request; authors upload several megabytes
            let picture = f.preview_url.flatMap { $0.isEmpty ? nil : URL(string: $0)?.appending(queryItems: [.init(name: "imw", value: "336"), .init(name: "imh", value: "189"), .init(name: "ima", value: "fit"), .init(name: "impolicy", value: "Letterbox")]) }
            return Mod(id: f.publishedfileid, title: title, summary: plain(f.description ?? ""), preview: picture, subscribers: f.subscriptions ?? 0, updated: Date(timeIntervalSince1970: f.time_updated ?? 0), size: f.file_size?.value ?? 0, newest: versions.max())
        }
    }
    /// The first sentences without Steam's formatting codes and addresses.
    static func plain(_ text: String) -> String {
        text.prefix(1500).replacingOccurrences(of: #"\[(url|img|previewyoutube)[^\]]*\]https?://[^\[]*\[/\1\]|\[/?[a-zA-Z0-9*]+[^\]]*\]|https?://\S+|\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #" {2,}"#, with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces).prefix(300).description
    }

    private func load(_ request: URLRequest) async throws -> Data {
        var r = request; r.setValue("BannerlordML/\(appVersion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: r)
        guard (response as? HTTPURLResponse)?.statusCode ?? 200 == 200 else { throw Failure() }
        return data
    }
}
