import Foundation

/// A newer version of this app, from the project's releases on GitHub.
public struct AppRelease: Equatable, Sendable {
    public var version: String
    public var page: URL
    /// The disk image with the app, and its SHA-256 as GitHub worked it out.
    public var file: URL?, sha256: String?
    public init(version: String, page: URL, file: URL? = nil, sha256: String? = nil) { self.version = version; self.page = page; self.file = file; self.sha256 = sha256 }

    static func parse(_ data: Data, newerThan current: String) -> AppRelease? {
        struct Asset: Decodable { var name: String; var browser_download_url: URL; var digest: String? }
        struct Answer: Decodable { var tag_name: String; var html_url: URL; var assets: [Asset]? }
        func isGitHubs(_ u: URL) -> Bool { u.scheme == "https" && u.host() == "github.com" }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data), isGitHubs(a.html_url) else { return nil }
        let version = a.tag_name.hasPrefix("v") ? String(a.tag_name.dropFirst()) : a.tag_name
        guard isNewer(version, than: current) else { return nil }
        let image = a.assets?.first { $0.name == "BannerlordML.dmg" && isGitHubs($0.browser_download_url) }
        return AppRelease(version: version, page: a.html_url, file: image?.browser_download_url, sha256: image?.digest.flatMap { $0.hasPrefix("sha256:") ? String($0.dropFirst(7)) : nil })
    }
    public static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int]? { let p = s.split(separator: ".").map { Int($0) }; return p.isEmpty || p.contains(nil) ? nil : p.compactMap { $0 } }
        guard let x = parts(a), let y = parts(b) else { return false }
        for i in 0..<max(x.count, y.count) { let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0; if l != r { return l > r } }
        return false
    }

    /// Nil when there is nothing newer. Throws when GitHub did not answer. Sends nothing about the person or the Mac.
    public static func look(_ address: URL, newerThan current: String) async throws -> AppRelease? {
        var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept"); request.setValue("BannerlordML", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return parse(data, newerThan: current)
    }
}
