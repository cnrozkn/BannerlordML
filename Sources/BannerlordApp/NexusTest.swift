import AppKit
import Security
import SwiftUI
import BannerlordKit

/// "Mod manager download" buttons on Nexus, for test builds only (`NEXUS_TEST=1 scripts/build-app.sh`).
/// Nexus wants a public application registered first and tolerates personal keys only while testing: docs/nexus.md.
/// Nobody but testers sees this, so its few sentences are not translated. A test build opens its main window without the game, so that
/// Nexus can try the links without downloading 65 GB.
@MainActor enum NexusTest {
    static let isOn = Bundle.main.object(forInfoDictionaryKey: "NexusTest") as? Bool ?? false

    static func open(_ url: URL, _ model: AppModel) {
        guard let link = NexusDownload(url) else { return }
        guard link.isOurs else { passOn(url); return }
        guard let key = Key.read() else { model.page = .settings; model.notice = .init(title: "Nexus key missing", text: "Paste your personal API key in Settings first."); return }
        let folder = model.paths.home.appending(path: "cache/nexus")
        Task {
            do { model.install([try await link.fetch(into: folder, apiKey: key, appVersion: AppModel.version)]) }
            catch { model.notice = .init(title: "Nexus did not hand out the file", text: "The link may have expired. Press the button on the mod's page again.") }
        }
    }
    /// Links for other games belong to whichever mod manager handled them before.
    static func passOn(_ url: URL) { if let app = otherHandler(NSWorkspace.shared.urlsForApplications(toOpen: url), own: Bundle.main.bundleIdentifier) { NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration(), completionHandler: nil) } }
    static func otherHandler(_ apps: [URL], own: String?) -> URL? { apps.first { Bundle(url: $0)?.bundleIdentifier != own } }

    /// The person's own key, in their keychain and nowhere else.
    enum Key {
        private static let item: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "io.github.cnrozkn.bannerlordml.nexus", kSecAttrAccount: "personal"]
        static func read() -> String? {
            var out: CFTypeRef?; let q = item.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
            return SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess ? (out as? Data).flatMap { String(data: $0, encoding: .utf8) } : nil
        }
        static func write(_ key: String) { SecItemDelete(item as CFDictionary); if !key.isEmpty { SecItemAdd(item.merging([kSecValueData: Data(key.utf8)]) { $1 } as CFDictionary, nil) } }
    }
}

struct NexusTestSettings: View {
    @State private var key = ""
    @State private var saved = NexusTest.Key.read() != nil
    var body: some View {
        Group2(title: "Nexus test") {
            Row(title: "Personal API key", detail: saved ? "Saved in your keychain." : "From nexusmods.com, Site preferences, API keys. For testing only.") {
                if saved { Button("Forget") { NexusTest.Key.write(""); saved = false } }
                else { SecureField("Key", text: $key).frame(width: 200); Button("Save") { NexusTest.Key.write(key.trimmingCharacters(in: .whitespacesAndNewlines)); key = ""; saved = NexusTest.Key.read() != nil }.disabled(key.isEmpty) }
            }
            Row(title: "Mod manager download", detail: "Opens nxm links with this app. Links for other games go to the app that handled them before.", last: true) {
                Button("Use this app") { NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: "nxm") }
            }
        }
    }
}
