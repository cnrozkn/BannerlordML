import Foundation
import os

/// A press on "Mod manager download": `nxm://mountandblade2bannerlord/mods/9953/files/55163?key=…&expires=…&user_id=…`
///
/// Only for test builds. Nexus wants a public application registered before it uses this, see docs/nexus.md.
public struct NexusDownload: Equatable, Sendable {
    public static let address = URL(string: "https://api.nexusmods.com/v1")!
    public enum Failure: Error { case expired, otherAccount, tooMany, noAnswer }

    public var game: String, mod: Int, file: Int, key: String?, expires: Int?, user: Int?
    public init?(_ url: URL) {
        guard url.scheme?.lowercased() == "nxm", let game = url.host()?.lowercased(), let m = url.path().firstMatch(of: #/^\/mods\/(\d+)\/files\/(\d+)\/?$/#), let mod = Int(m.1), let file = Int(m.2) else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? [], value = { name in items.first { $0.name == name }?.value }
        self.game = game; self.mod = mod; self.file = file; key = value("key"); expires = value("expires").flatMap { Int($0) }; user = value("user_id").flatMap { Int($0) }
    }
    public var isOurs: Bool { game == Nexus.game }
    public func isSameFile(_ other: NexusDownload) -> Bool { (game, mod, file) == (other.game, other.mod, other.file) }

    /// Asks where the file is and fetches it. `progress` hears the file's name and how much of it is here.
    /// Without `key` and `expires` Nexus only answers members with Premium; everybody else gets both by pressing the button on the site.
    public func fetch(into folder: URL, account: NexusAccount, appVersion: String, address: URL = NexusDownload.address, progress: @escaping @Sendable (String, Double) -> Void = { _, _ in }) async throws -> URL {
        if let user, let me = await account.owner?.id, user != me { throw Failure.otherAccount }
        let source = try await place(account, appVersion, address), name = source.lastPathComponent.replacingOccurrences(of: "/", with: "-"), target = folder.appending(path: name.hasPrefix(".") || name.isEmpty ? "mod-\(mod).zip" : name)
        progress(target.lastPathComponent, 0)
        let (temp, got) = try await URLSession(configuration: .ephemeral).download(from: source, delegate: Watch { progress(target.lastPathComponent, $0) })
        defer { try? FileManager.default.removeItem(at: temp) }
        guard (got as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.noAnswer }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try? FileManager.default.removeItem(at: target); try FileManager.default.moveItem(at: temp, to: target)
        return target
    }

    private func place(_ account: NexusAccount, _ appVersion: String, _ address: URL) async throws -> URL {
        struct Place: Decodable { var URI: String }
        var url = address.appending(path: "games/\(game)/mods/\(mod)/files/\(file)/download_link.json")
        if let key, let expires { url.append(queryItems: [URLQueryItem(name: "key", value: key), URLQueryItem(name: "expires", value: "\(expires)")]) }
        var r = URLRequest(url: url, timeoutInterval: 30); for (k, v) in Nexus.headers(appVersion) { r.setValue(v, forHTTPHeaderField: k) }
        let session = URLSession(configuration: .ephemeral); var token = try await account.token()
        func ask() async throws -> (Data, Int) { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization"); let (data, answer) = try await session.data(for: r); return (data, (answer as? HTTPURLResponse)?.statusCode ?? 0) }
        var (data, status) = try await ask()
        if status == 401 { token = try await account.token(insteadOf: token); (data, status) = try await ask() }      // let in, but not with this token any more
        switch status {
        case 200: break
        case 400: throw Failure.otherAccount        // "key and expire time isn't correct for this user/file"
        case 403, 410: throw Failure.expired        // both mean: back to the mod's page
        case 429: throw Failure.tooMany
        default: throw Failure.noAnswer
        }
        guard let place = try JSONDecoder().decode([Place].self, from: data).first, let source = URL(string: place.URI) ?? place.URI.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init),
              ["https", address.scheme].contains(source.scheme) else { throw Failure.noAnswer }
        return source
    }

    /// `URLSession.download` tells its delegate about the task, not about the bytes. The task knows those.
    private final class Watch: NSObject, URLSessionTaskDelegate, Sendable {
        let tell: @Sendable (Double) -> Void
        private let watching = OSAllocatedUnfairLock<NSKeyValueObservation?>(uncheckedState: nil)
        init(_ tell: @escaping @Sendable (Double) -> Void) { self.tell = tell }
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
            let last = OSAllocatedUnfairLock(initialState: 0.0), tell = tell
            let seen = task.progress.observe(\.fractionCompleted) { p, _ in
                let now = p.fractionCompleted; if last.withLock({ guard now - $0 >= 0.01 else { return false }; $0 = now; return true }) { tell(now) }
            }
            watching.withLockUnchecked { $0 = seen }
        }
    }
}
