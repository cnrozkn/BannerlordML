import Foundation

/// A press on "Mod manager download": `nxm://mountandblade2bannerlord/mods/9953/files/55163?key=…&expires=…&user_id=…`
///
/// Only for test builds. Nexus wants a public application registered before it uses this, see docs/nexus.md.
public struct NexusDownload: Equatable, Sendable {
    public var game: String, mod: Int, file: Int, key: String?, expires: Int?
    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "nxm", let game = url.host()?.lowercased(), let m = url.path().firstMatch(of: #/^\/mods\/(\d+)\/files\/(\d+)\/?$/#), let mod = Int(m.1), let file = Int(m.2) else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        self.game = game; self.mod = mod; self.file = file; key = items.first { $0.name == "key" }?.value; expires = items.first { $0.name == "expires" }?.value.flatMap { Int($0) }
    }
    public var isOurs: Bool { game == Nexus.game }

    /// Asks where the file is and fetches it. `apiKey` is the person's own.
    public func fetch(into folder: URL, apiKey: String, appVersion: String, address: URL = URL(string: "https://api.nexusmods.com/v1")!) async throws -> URL {
        struct Place: Decodable { var URI: String }
        var c = URLComponents(url: address.appending(path: "games/\(game)/mods/\(mod)/files/\(file)/download_link.json"), resolvingAgainstBaseURL: false)!
        if let key, let expires { c.queryItems = [URLQueryItem(name: "key", value: key), URLQueryItem(name: "expires", value: "\(expires)")] }
        var r = URLRequest(url: c.url!, timeoutInterval: 30); for (k, v) in ["apikey": apiKey, "Application-Name": "BannerlordML", "Application-Version": appVersion, "User-Agent": "BannerlordML/\(appVersion)"] { r.setValue(v, forHTTPHeaderField: k) }
        let session = URLSession(configuration: .ephemeral), (data, answer) = try await session.data(for: r)
        guard (answer as? HTTPURLResponse)?.statusCode == 200, let place = try JSONDecoder().decode([Place].self, from: data).first,
              let source = URL(string: place.URI) ?? place.URI.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init), ["https", address.scheme].contains(source.scheme) else { throw Nexus.Failure() }
        let (temp, got) = try await session.download(from: source); guard (got as? HTTPURLResponse)?.statusCode == 200 else { throw Nexus.Failure() }
        let name = source.lastPathComponent.replacingOccurrences(of: "/", with: "-"), target = folder.appending(path: name.hasPrefix(".") || name.isEmpty ? "mod-\(mod).zip" : name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try? FileManager.default.removeItem(at: target); try FileManager.default.moveItem(at: temp, to: target)
        return target
    }
}
