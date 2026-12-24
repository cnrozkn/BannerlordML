import Foundation

/// A newer version of this app, from the project's releases on GitHub.
public struct AppRelease: Equatable, Sendable {
    public var version: String
    public var page: URL

    static func parse(_ data: Data, newerThan current: String) -> AppRelease? {
        struct Answer: Decodable { var tag_name: String; var html_url: URL }
        guard let a = try? JSONDecoder().decode(Answer.self, from: data), a.html_url.scheme == "https", a.html_url.host() == "github.com" else { return nil }
        let version = a.tag_name.hasPrefix("v") ? String(a.tag_name.dropFirst()) : a.tag_name
        return isNewer(version, than: current) ? AppRelease(version: version, page: a.html_url) : nil
    }
    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int]? { let p = s.split(separator: ".").map { Int($0) }; return p.isEmpty || p.contains(nil) ? nil : p.compactMap { $0 } }
        guard let x = parts(a), let y = parts(b) else { return false }
        for i in 0..<max(x.count, y.count) { let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0; if l != r { return l > r } }
        return false
    }

    /// Nil when there is nothing newer, no connection, or no release yet. Sends nothing about the person or the Mac.
    public static func latest(_ address: URL, newerThan current: String) async -> AppRelease? {
        var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept"); request.setValue("BannerlordML", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request), (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return parse(data, newerThan: current)
    }
}
