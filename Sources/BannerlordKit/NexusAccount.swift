import CryptoKit
import Foundation

/// One visit to the sign-in page of Nexus Mods: OAuth 2.0 with PKCE, https://modding.wiki/en/api/oauth2-guide
///
/// The person signs in there, in their browser, and Nexus sends a code back. The code is worth nothing without `verifier`, which only
/// this app knows, so the app needs no secret of its own and never sees a password.
public struct NexusSignIn: Sendable {
    /// What Nexus knows the app as, and where it sends people back to.
    public static let client = "bannerlordml", scheme = "bannerlordml", callback = "bannerlordml://nexus/callback"

    let verifier = random(), state = random(), address: URL
    public init(address: URL = NexusAccount.address) { self.address = address }

    public var page: URL {
        let challenge = Self.text(Data(SHA256.hash(data: Data(verifier.utf8))))
        return address.appending(path: "authorize").appending(queryItems: [("client_id", Self.client), ("response_type", "code"), ("scope", ""), ("redirect_uri", Self.callback), ("state", state), ("code_challenge_method", "S256"), ("code_challenge", challenge)].map { URLQueryItem(name: $0, value: $1) })
    }
    /// Only an answer to this very visit counts.
    func code(in answer: URL) throws -> String {
        let items = URLComponents(url: answer, resolvingAgainstBaseURL: false)?.queryItems ?? [], value = { name in items.first { $0.name == name }?.value }
        guard value("state") == state else { throw NexusAccount.Failure.noAnswer }
        if value("error") == "access_denied" { throw NexusAccount.Failure.refused }
        guard let code = value("code"), !code.isEmpty else { throw NexusAccount.Failure.noAnswer }
        return code
    }
    /// 256 random bits: 43 characters, the fewest a verifier may have.
    private static func random() -> String { SymmetricKey(size: .bits256).withUnsafeBytes { text(Data($0)) } }
    private static func text(_ d: Data) -> String { d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "") }
}

/// The person's Nexus Mods account, once they have let this app in. It holds the two tokens Nexus hands out: one that opens the door
/// for some hours and one that fetches the next.
public actor NexusAccount {
    public static let address = URL(string: "https://users.nexusmods.com/oauth")!
    public enum Failure: Error { case signedOut, refused, noAnswer }

    /// Where the tokens stay between two starts: the keychain, or a variable in tests.
    public struct Store: Sendable {
        let read: @Sendable () -> Data?, write: @Sendable (Data?) -> Void
        public init(read: @escaping @Sendable () -> Data?, write: @escaping @Sendable (Data?) -> Void) { self.read = read; self.write = write }
    }
    public struct Owner: Equatable, Sendable { public var name: String, isPremium: Bool; public var id: Int? }

    struct Pass: Codable, Equatable {
        var access: String, refresh: String, expires: Date
        /// Who it belongs to stands in the token itself. It came straight from Nexus and is only shown, so its signature is not checked.
        var owner: Owner {
            struct Claims: Decodable { struct User: Decodable { var id: Int?; var username: String?; var membership_roles: [String]? }; var user: User? }
            let parts = access.split(separator: "."), body = parts.count == 3 ? parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/") : ""
            let user = Data(base64Encoded: body + String(repeating: "=", count: (4 - body.count % 4) % 4)).flatMap { try? JSONDecoder().decode(Claims.self, from: $0) }?.user
            return Owner(name: user?.username ?? "", isPremium: !Set(user?.membership_roles ?? []).isDisjoint(with: ["premium", "lifetimepremium"]), id: user?.id)
        }
    }

    private let address: URL, appVersion: String, store: Store
    /// Read when it is first needed: the keychain may ask the person something, and the app must not stand still for that.
    private lazy var pass = store.read().flatMap { try? JSONDecoder().decode(Pass.self, from: $0) }
    private var renewal: Task<String, any Error>?
    public init(appVersion: String, address: URL = NexusAccount.address, store: Store) { self.appVersion = appVersion; self.address = address; self.store = store }

    /// Nil when nobody is signed in.
    public var owner: Owner? { pass?.owner }

    /// Finishes a visit with what Nexus sent back.
    public func signIn(_ visit: NexusSignIn, answer: URL) async throws -> Owner {
        let code = try visit.code(in: answer)
        guard case let .success(new) = await ask(["grant_type": "authorization_code", "code": code, "redirect_uri": NexusSignIn.callback, "code_verifier": visit.verifier], before: nil) else { throw Failure.noAnswer }
        keep(new); return new.owner
    }
    /// Forgets the account here at once, then tells Nexus that the tokens are no longer needed.
    public func signOut() async {
        guard let old = pass else { return }; keep(nil)
        _ = await send("revoke", ["token": old.refresh])
    }

    /// A token that opens the door now. Pass the one Nexus has just turned away to get another.
    public func token(insteadOf rejected: String? = nil) async throws -> String {
        guard let pass else { throw Failure.signedOut }
        if pass.access != rejected, pass.expires > Date().addingTimeInterval(30) { return pass.access }
        // Each refresh token may work only once, so whoever comes while the next one is on its way waits for it.
        if let renewal { return try await renewal.value }
        let task = Task { defer { renewal = nil }; return try await renew(pass) }
        renewal = task; return try await task.value
    }
    private func renew(_ old: Pass) async throws -> String {
        let answer = await ask(["grant_type": "refresh_token", "refresh_token": old.refresh], before: old)
        guard pass == old else { throw Failure.signedOut }      // signed out meanwhile
        switch answer {
        case let .success(new): keep(new); return new.access
        case .failure(.signedOut): keep(nil); throw Failure.signedOut
        case let .failure(f): throw f
        }
    }
    private func keep(_ new: Pass?) { pass = new; store.write(new.flatMap { try? JSONEncoder().encode($0) }) }

    // MARK: Nexus

    private func ask(_ form: [String: String], before old: Pass?) async -> Result<Pass, Failure> {
        struct Tokens: Decodable { var access_token: String; var refresh_token: String?; var expires_in: Double? }
        let asked = Date(); guard let (status, data) = await send("token", form) else { return .failure(.noAnswer) }
        // 400 and 401 are Nexus' own words for "not any more". Anything else may pass: a busy server must not sign people out.
        guard status == 200 else { return .failure(status == 400 || status == 401 ? .signedOut : .noAnswer) }
        guard let t = try? JSONDecoder().decode(Tokens.self, from: data), let refresh = t.refresh_token ?? old?.refresh else { return .failure(.noAnswer) }
        return .success(Pass(access: t.access_token, refresh: refresh, expires: asked.addingTimeInterval(t.expires_in ?? 3600)))
    }
    private func send(_ path: String, _ form: [String: String]) async -> (Int, Data)? {
        var r = URLRequest(url: address.appending(path: path), timeoutInterval: 30); r.httpMethod = "POST"
        let safe = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        r.httpBody = Data(form.merging(["client_id": NexusSignIn.client]) { $1 }.map { "\($0)=\($1.addingPercentEncoding(withAllowedCharacters: safe) ?? "")" }.joined(separator: "&").utf8)
        for (k, v) in Nexus.headers(appVersion).merging(["Content-Type": "application/x-www-form-urlencoded", "Accept": "application/json"], uniquingKeysWith: { $1 }) { r.setValue(v, forHTTPHeaderField: k) }
        guard let (data, answer) = try? await URLSession(configuration: .ephemeral).data(for: r), let status = (answer as? HTTPURLResponse)?.statusCode else { return nil }
        return (status, data)
    }
}
