import SwiftUI
import BannerlordKit

struct HelpView: View {
    @Environment(AppModel.self) private var model
    @State private var copied = false
    @State private var repairing = false
    @State private var state: SetupState?

    var body: some View {
        let s = state ?? model.setup.state, free = freeSpace(model.paths.home), idle = model.phase == .idle
        Page(title: L("Help")) { EmptyView() } content: {
            Group2(title: L("Checks")) {
                check(s.environment, L("Game environment"), bad: L("Parts are missing. Repair puts them back."))
                check(s.game, L("Bannerlord's files"), bad: L("Not installed. Steam downloads it."))
                check(s.modSupport, L("Mod support"), bad: L("BLSE or a library is missing. Repair puts it back."))
                check(s.signedIn, s.signedIn ? L("Steam was connected last time") : L("Steam is not signed in"), bad: L("Open Steam and sign in."))
                check(!SteamForMac.isRunning, SteamForMac.isRunning ? L("Steam for Mac is open") : L("Steam for Mac is closed"), bad: L("With the same account it disconnects the game."))
                if hasAppleFunctionKeys { Row(icon: "keyboard", title: L("On Apple keyboards, F1 to F9 change brightness and sound"), detail: L("Battles use them to command troops. Hold fn with them, or turn on standard function keys in Keyboard settings.")) { Button(L("Settings")) { NSWorkspace.shared.open(Links.keyboardSettings) } } }
                check(free >= 10, L("%lld GB free", free), bad: L("Below 10 GB, updates and saves can fail."), last: true)
            }
            Group2(title: L("Fix something")) {
                Row(title: L("Repair"), detail: L("Checks every part of the setup and replaces what is missing or old. Your game, saves and mods stay.")) { Button(L("Repair…")) { repairing = true }.disabled(!idle) }
                Row(title: L("Check the game's files"), detail: L("Steam compares every file with the original and downloads broken ones again. Mods stay.")) { Button(L("Check")) { model.verifyGame() }.disabled(!idle) }
                Row(title: L("Steam"), detail: L("Sign in, subscribe to mods, see downloads."), last: true) { Button(L("Quit Steam")) { model.quitSteam() }.disabled(!idle); Button(L("Open Steam")) { model.openSteam() }.disabled(!idle) }
            }
            Group2(title: L("The game crashes at startup")) {
                Row(icon: "magnifyingglass", title: L("Find the mod that causes it"), detail: L("Starts the game several times with fewer and fewer mods, up to the main menu. About a minute per start; leave the Mac alone meanwhile."), last: true) { Button(L("Find it")) { model.findCrashingMod() }.disabled(!idle || model.active.isEmpty) }
            }
            Group2(title: L("Still stuck?")) {
                Row(title: L("Report a problem"), detail: L("Copy the report, then paste it into a new issue on GitHub. It holds your Mac model, versions and mod list, not your name or account.")) {
                    Button(copied ? L("Copied") : L("Copy report")) { model.copyReport(); copied = true }
                    Link(L("Open an issue"), destination: Links.issues).foregroundStyle(Color.brass)
                }
                Row(title: L("Launch log"), last: true) { Button(L("Show in Finder")) { model.reveal(model.paths.logFile) }.disabled(!FileManager.default.fileExists(atPath: model.paths.logFile.path)) }
            }
        }
        .task { let p = model.paths; state = await Task.detached { SetupState.read(p) }.value }
        .confirmationDialog(L("Repair the setup?"), isPresented: $repairing) { Button(L("Repair")) { model.setup.repair() } } message: { Text(L("It can download up to 300 MB. Steam closes if it is open.")) }
    }
    /// Off by default on every MacBook and Apple keyboard.
    private var hasAppleFunctionKeys: Bool { CFPreferencesCopyAppValue("com.apple.keyboard.fnState" as CFString, kCFPreferencesAnyApplication) as? Bool != true }
    private func check(_ ok: Bool, _ title: String, bad: String, last: Bool = false) -> some View {
        Row(icon: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", tint: ok ? .good : .caution, title: title, detail: ok ? nil : bad, last: last) { EmptyView() }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Root.self) private var root
    @State private var removing = false
    private var translates: Bool { Translator.isPossible && model.translator.language != nil }
    var body: some View {
        @Bindable var model = model
        Page(title: L("Settings")) { EmptyView() } content: {
            Group2(title: L("Language")) {
                Row(title: L("App language"), detail: L("Follows your Mac. You can choose another one for this app in System Settings."), last: !translates) { Button(L("Open System Settings")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")!) } }
                if translates { Row(title: L("Translate mods"), detail: L("For mods that do not speak the game's language, %@. macOS does it on this Mac, and new mods follow by themselves. Needs the fast engine.", model.translator.languageName), last: true) { Toggle(L("Translate mods"), isOn: Binding(get: { model.translator.isOn }, set: { model.translator.turn(on: $0) })).labelsHidden().toggleStyle(.switch) } }
            }
            Group2(title: L("Steam")) {
                Row(title: L("Stay at this game version"), detail: L("Steam updates Bannerlord on its own, and a new version can break mods and campaigns. With this on, an update waits until you ask for it.")) { Toggle(L("Stay at this game version"), isOn: Binding(get: { model.holdsUpdates }, set: { model.holdUpdates($0) })).labelsHidden().toggleStyle(.switch).disabled(model.phase != .idle || !model.changing.isEmpty || model.isUpdating) }
                Row(title: L("Keep Steam running after the game"), detail: L("Off, it quits shortly after you stop playing. On, the next start is faster."), last: true) { Toggle(L("Keep Steam running after the game"), isOn: $model.keepSteam).labelsHidden().toggleStyle(.switch) }
            }
            Group2(title: L("Cheats")) {
                Row(title: L("Cheat keys"), detail: L("The game's own. Achievements stay off in campaigns where you use them."), last: model.cheats != true) { Toggle(L("Cheat keys"), isOn: Binding(get: { model.cheats ?? false }, set: { model.setCheats($0) })).labelsHidden().toggleStyle(.switch).disabled(model.cheats == nil || model.phase != .idle) }
                if model.cheats == true {
                    key("⌃ H", L("Restores your health in battle"))
                    key("⌃ ⌥ F4", L("Knocks out every enemy in battle"))
                    key("⌃ ⌥ T", L("Shows every party on the campaign map"))
                    key("⌃ " + L("click"), L("Takes you to that place on the campaign map at once"), last: true)
                }
            }
            Group2(title: L("Updates")) {
                Row(title: L("Look for new versions"), detail: L("When the app opens, it asks GitHub for the number of the newest version. Nothing else.")) { Toggle(L("Look for new versions"), isOn: $model.lookForReleases).labelsHidden().toggleStyle(.switch) }
                Row(title: L("Look for mod updates on Nexus"), detail: L("For mods installed by hand. Nexus Mods gets their numbers and the fingerprint of the files you install, not who you are."), last: true) { Toggle(L("Look for mod updates on Nexus"), isOn: $model.watchNexus).labelsHidden().toggleStyle(.switch) }
            }
            if NexusTest.isOn { NexusTestSettings() }
            Group2(title: L("Folders")) {
                Row(title: L("Game and mods"), detail: (model.paths.home.path as NSString).abbreviatingWithTildeInPath) { show(model.paths.home) }
                Row(title: L("Mods installed by hand")) { show(model.paths.modules) }
                Row(title: L("Save backups")) { show(model.paths.saveBackups) }
                Row(title: L("Downloads"), detail: (model.downloadsFolder.path as NSString).abbreviatingWithTildeInPath + "\n" + L("Where your browser saves files. Mods from Nexus are picked up here."), last: true) { Button(L("Change…")) { chooseDownloads() }.disabled(!model.awaited.isEmpty) }
            }
            Group2(title: L("About")) {
                Row(title: "BannerlordML", detail: L("An independent fan project, not affiliated with TaleWorlds Entertainment or Valve. Mount & Blade and Bannerlord are trademarks of TaleWorlds Entertainment.")) {
                    Text(AppModel.version).foregroundStyle(Color.muted); Link("GitHub", destination: Links.project).foregroundStyle(Color.brass)
                }
                Row(title: L("Support the project"), detail: L("The app is free, and nothing in it is locked. If you like it, you can support it on GitHub Sponsors."), last: true) { Link("GitHub Sponsors", destination: Links.sponsors).foregroundStyle(Color.brass) }
            }
            Group2(title: L("Remove")) {
                Row(title: L("Remove the game"), detail: L("Moves the game, Steam and everything else this app downloaded to the Trash. Your saves and profiles stay."), last: true) {
                    if model.isRemoving { ProgressView().controlSize(.small) } else { Button(L("Remove…")) { removing = true }.disabled(model.phase != .idle) }
                }
            }
        }
        .confirmationDialog(L("Remove the game from this Mac?"), isPresented: $removing) { Button(L("Remove"), role: .destructive) { Task { if await model.removeGame() { root.startOver() } } } }
            message: { Text(L("The space is free once you empty the Trash. Saves, settings and mod profiles stay, and come back if you install again.")) }
    }
    private func chooseDownloads() {
        let panel = NSOpenPanel(); panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.directoryURL = model.downloadsFolder; panel.prompt = L("Choose")
        if panel.runModal() == .OK, let folder = panel.url { model.downloadsFolder = folder }
    }
    private func key(_ keys: String, _ what: String, last: Bool = false) -> some View {
        Row(title: what, last: last) { Text(keys).font(.callout.monospaced()).padding(.horizontal, 8).padding(.vertical, 3).background(Color.raised, in: RoundedRectangle(cornerRadius: 5)).overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.line)) }
    }
    private func show(_ url: URL) -> some View { Button(L("Show in Finder")) { model.reveal(url) }.disabled(!FileManager.default.fileExists(atPath: url.path)) }
}
