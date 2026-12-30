import AppKit
import AuthenticationServices
import Security
import SwiftUI
import BannerlordKit

/// The person's Nexus Mods account, and what happens when they press "Mod manager download" there.
///
/// For test builds only (`NEXUS_TEST=1 scripts/build-app.sh`) until Nexus has registered the app: docs/nexus.md. A test build opens its
/// main window without the game, so that Nexus can try all this without downloading 65 GB.
@MainActor @Observable final class NexusDesk {
    static let isOn = Bundle.main.object(forInfoDictionaryKey: "NexusTest") as? Bool ?? false
    /// `NEXUS_SERVER=http://127.0.0.1:8000` puts a stand-in into a test build, to try the whole way without Nexus.
    private static let standIn = isOn ? (Bundle.main.object(forInfoDictionaryKey: "NexusServer") as? String).flatMap(URL.init) : nil
    struct Fetching: Equatable { var name: String, share: Double }

    private(set) var owner: NexusAccount.Owner?
    private(set) var isSigningIn = false
    private(set) var fetching: Fetching?
    /// Whether links from Nexus come to this app, and which other one wants them too.
    private(set) var opensLinks = false
    private(set) var other: URL?

    private let account = NexusAccount(appVersion: AppModel.version, address: standIn?.appending(path: "oauth") ?? NexusAccount.address, store: standIn == nil ? .keychain : .settings)
    @ObservationIgnored private var queue: [NexusDownload] = []
    @ObservationIgnored private var worker: Task<Void, Never>?

    init() { guard Self.isOn else { return }; lookAtLinks(); Task { owner = await account.owner } }

    // MARK: Account

    func signIn(_ browser: WebAuthenticationSession, _ model: AppModel) {
        guard !isSigningIn else { return }; isSigningIn = true
        let visit = NexusSignIn(address: Self.standIn?.appending(path: "oauth") ?? NexusAccount.address)
        Task {
            defer { isSigningIn = false }
            do {
                let answer = try await browser.authenticate(using: visit.page, callback: .customScheme(NexusSignIn.scheme), additionalHeaderFields: [:])
                owner = try await account.signIn(visit, answer: answer); work(model)
            } catch {
                queue = []
                if case NexusAccount.Failure.refused = error { return }                                 // they said no, there or by closing the window
                if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { return }
                model.notice = .init(title: L("The sign-in did not work"), text: L("Check your connection, then try again."))
            }
        }
    }
    func signOut() { stop(); owner = nil; Task { await account.signOut() } }

    // MARK: Downloads

    func open(_ url: URL, _ model: AppModel) {
        guard let link = NexusDownload(url) else { return }
        guard link.isOurs else { passOn(url); return }
        model.page = .mods
        if let i = queue.firstIndex(where: link.isSameFile) { if i > 0 || worker == nil { queue[i] = link } } else { queue.append(link) }      // pressed again: the newer link lasts longer
        work(model)
    }
    func stop() { queue = []; worker?.cancel() }

    /// One after the other. A mod that arrives during a game is installed after it.
    private func work(_ model: AppModel) {
        guard worker == nil, !queue.isEmpty else { return }
        worker = Task {
            defer { worker = nil; fetching = nil; if Task.isCancelled { work(model) } }      // somebody may have pressed another button since "Stop"
            while let link = queue.first {
                do {
                    fetching = Fetching(name: model.awaited[link.mod]?.name ?? "Nexus Mods", share: 0); model.stopWaiting(link.mod)
                    let file = try await link.fetch(into: model.paths.home.appending(path: "cache/nexus"), account: account, appVersion: AppModel.version, address: Self.standIn?.appending(path: "v1") ?? NexusDownload.address) { name, share in
                        Task { @MainActor in if self.fetching != nil { self.fetching = Fetching(name: name, share: share) } }
                    }
                    defer { try? FileManager.default.removeItem(at: file) }
                    while model.phase != .idle || model.installing != nil { try await Task.sleep(for: .seconds(1)) }
                    fetching = nil; await model.install([file])?.value
                    if queue.first == link { queue.removeFirst() }
                } catch NexusAccount.Failure.signedOut {
                    owner = nil; model.notice = .init(title: L("Sign in to Nexus Mods to get this mod"), text: L("It then downloads and installs by itself."), fix: .nexus); return
                } catch {
                    if Task.isCancelled { return }
                    if queue.first == link { queue.removeFirst() }
                    model.notice = .init(title: L("Nexus Mods did not hand out the file"), text: explain(error as? NexusDownload.Failure))
                }
            }
        }
    }
    private func explain(_ f: NexusDownload.Failure?) -> String {
        switch f {
        case .expired: L("The link has expired. Press the button on the mod's page again.")
        case .otherAccount: L("Your browser is signed in to another Nexus account than this app. Use the same one in both.")
        case .tooMany: L("You downloaded a lot in a short time, and Nexus asks you to wait. Try again in an hour.")
        case .noAnswer, nil: L("Check your connection, then try again.")
        }
    }

    // MARK: Links

    private static let link = URL(string: "nxm://" + Nexus.game)!
    private var isUs: (URL) -> Bool { { Bundle(url: $0)?.bundleIdentifier == Bundle.main.bundleIdentifier } }

    func lookAtLinks() {
        let before = UserDefaults.standard.string(forKey: "nexusLinksBefore"), others = NSWorkspace.shared.urlsForApplications(toOpen: Self.link).filter { !isUs($0) }
        other = others.first { $0.path == before } ?? others.first; opensLinks = NSWorkspace.shared.urlForApplication(toOpen: Self.link).map(isUs) ?? false
    }
    func openLinks(_ on: Bool) {
        if on, let now = NSWorkspace.shared.urlForApplication(toOpen: Self.link), !isUs(now) { UserDefaults.standard.set(now.path, forKey: "nexusLinksBefore") }
        guard let app = on ? Bundle.main.bundleURL : other else { return }
        Task { try? await NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "nxm"); lookAtLinks() }
    }
    /// Links for other games belong to the mod manager that had them before.
    private func passOn(_ url: URL) { lookAtLinks(); if let other { NSWorkspace.shared.open([url], withApplicationAt: other, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil) } }
}

private extension NexusAccount.Store {
    /// What a stand-in hands out is no secret, and an app that was just built again would have to ask for its own keychain entry.
    static let settings = Self(read: { UserDefaults.standard.data(forKey: "nexusStandIn") }, write: { UserDefaults.standard.set($0, forKey: "nexusStandIn") })
    /// The person's own keychain, and nowhere else.
    static let keychain: Self = {
        nonisolated(unsafe) let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "io.github.cnrozkn.bannerlordml.nexus", kSecAttrAccount: "sign-in"]
        return Self(read: {
            var out: CFTypeRef?; let q = item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
            return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? out as? Data : nil
        }, write: { data in
            guard let data else { SecItemDelete(item as CFDictionary); return }
            if SecItemUpdate(item as CFDictionary, [kSecValueData: data] as CFDictionary) != errSecSuccess { SecItemDelete(item as CFDictionary); SecItemAdd(item.merging([kSecValueData: data]) { $1 } as CFDictionary, nil) }
        })
    }()
}

struct NexusSettings: View {
    @Environment(AppModel.self) private var model
    @Environment(\.webAuthenticationSession) private var browser
    var body: some View {
        let desk = model.desk
        Group2(title: "Nexus Mods") {
            Row(title: L("Nexus account"), detail: desk.owner.map { L("Signed in as %@.", $0.name) } ?? L("Once you are signed in, “Mod manager download” on a mod's Nexus page installs it right here. You sign in on their site, in your browser."), last: desk.other == nil) {
                if desk.isSigningIn { ProgressView().controlSize(.small) }
                if desk.owner != nil { Button(L("Sign out")) { desk.signOut() } }
                else { Button(L("Sign in")) { desk.stop(); desk.signIn(browser, model) }.disabled(desk.isSigningIn) }
            }
            if let other = desk.other {
                Row(title: L("Open Nexus links with this app"), detail: L("“Mod manager download” then comes here. Links for other games still go to %@.", other.deletingPathExtension().lastPathComponent), last: true) {
                    Toggle(L("Open Nexus links with this app"), isOn: Binding(get: { desk.opensLinks }, set: { desk.openLinks($0) })).labelsHidden().toggleStyle(.switch)
                }
            }
        }.onAppear { desk.lookAtLinks() }
    }
}

/// A mod on its way from Nexus.
struct NexusFetching: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let d = model.desk.fetching {
            HStack(spacing: 12) {
                Text(L("Downloading %@", d.name)).lineLimit(1).truncationMode(.middle); Spacer()
                ProgressView(value: d.share).frame(width: 140); Text(percent(d.share)).monospacedDigit().foregroundStyle(Color.muted).frame(width: 44, alignment: .trailing)
                Button(L("Stop")) { model.desk.stop() }
            }.padding(14).background(Color.brass.opacity(0.13), in: RoundedRectangle(cornerRadius: 10)).padding(.horizontal, 24).padding(.bottom, 12)
        }
    }
}
