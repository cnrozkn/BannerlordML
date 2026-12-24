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
                check(s.signedIn, L("Steam was connected last time"), bad: L("Open Steam and sign in."))
                check(!SteamForMac.isRunning, SteamForMac.isRunning ? L("Steam for Mac is open") : L("Steam for Mac is closed"), bad: L("With the same account it disconnects the game."))
                check(free >= 10, L("%lld GB free", free), bad: L("Below 10 GB, updates and saves can fail."), last: true)
            }
            Group2(title: L("Fix something")) {
                Row(title: L("Repair"), detail: L("Checks every part of the setup and replaces what is missing or old. Your game, saves and mods stay.")) { Button(L("Repair…")) { repairing = true }.disabled(!idle) }
                Row(title: L("Check the game's files"), detail: L("Steam compares every file with the original and downloads broken ones again. Mods stay.")) { Button(L("Check")) { model.verifyGame() }.disabled(!idle) }
                Row(title: L("Steam"), detail: L("Sign in, subscribe to mods, see downloads."), last: true) { Button(L("Quit Steam")) { model.quitSteam() }.disabled(!idle); Button(L("Open Steam")) { model.openSteam() }.disabled(!idle) }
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
    private func check(_ ok: Bool, _ title: String, bad: String, last: Bool = false) -> some View {
        Row(icon: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill", tint: ok ? .good : .caution, title: title, detail: ok ? nil : bad, last: last) { EmptyView() }
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Root.self) private var root
    @State private var removing = false
    var body: some View {
        @Bindable var model = model
        Page(title: L("Settings")) { EmptyView() } content: {
            Group2(title: L("Language")) {
                Row(title: L("App language"), detail: L("Follows your Mac. You can choose another one for this app in System Settings."), last: true) { Button(L("Open System Settings")) { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")!) } }
            }
            Group2(title: L("Steam")) {
                Row(title: L("Keep Steam running after the game"), detail: L("Off, it quits shortly after you stop playing. On, the next start is faster."), last: true) { Toggle(L("Keep Steam running after the game"), isOn: $model.keepSteam).labelsHidden().toggleStyle(.switch) }
            }
            Group2(title: L("Updates")) {
                Row(title: L("Look for new versions"), detail: L("When the app opens, it asks GitHub for the number of the newest version. Nothing else."), last: true) { Toggle(L("Look for new versions"), isOn: $model.lookForReleases).labelsHidden().toggleStyle(.switch) }
            }
            Group2(title: L("Folders")) {
                Row(title: L("Game and mods"), detail: (model.paths.home.path as NSString).abbreviatingWithTildeInPath) { show(model.paths.home) }
                Row(title: L("Mods installed by hand")) { show(model.paths.modules) }
                Row(title: L("Save backups"), last: true) { show(model.paths.saveBackups) }
            }
            Group2(title: L("About")) {
                Row(title: "BannerlordML", detail: L("An independent fan project, not affiliated with TaleWorlds Entertainment or Valve. Mount & Blade and Bannerlord are trademarks of TaleWorlds Entertainment."), last: true) {
                    Text(AppModel.version).foregroundStyle(Color.muted); Link("GitHub", destination: Links.project).foregroundStyle(Color.brass)
                }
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
    private func show(_ url: URL) -> some View { Button(L("Show in Finder")) { model.reveal(url) }.disabled(!FileManager.default.fileExists(atPath: url.path)) }
}
