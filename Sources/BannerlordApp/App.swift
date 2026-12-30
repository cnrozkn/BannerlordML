import SwiftUI
import BannerlordKit

/// Holds the one model, so choosing another location for the game can start over cleanly.
@MainActor @Observable final class Root {
    private(set) var model = AppModel()
    func useHome(_ folder: URL) { UserDefaults.standard.set(folder.path, forKey: "home"); startOver() }
    func startOver() { model = AppModel() }
}

/// Setup runs for hours. Closing the window must not end it, and quitting should be on purpose.
@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var setup: () -> SetupModel? = { nil }
    var leaving: () -> Void = {}
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { setup()?.isRunning != true }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let setup = setup(), setup.isRunning else { leaving(); return .terminateNow }
        let ask = NSAlert(); ask.messageText = L("Setup is not finished")
        ask.informativeText = L("The next time you open the app it goes on from here. Until then nothing keeps your Mac awake for the download.")
        ask.addButton(withTitle: L("Keep going")); ask.addButton(withTitle: L("Quit"))
        guard ask.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        setup.stop(); Task { await setup.ended(); sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }
}

@main
struct BannerlordMLApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var root = Root()
    var body: some Scene {
        Window("BannerlordML", id: "main") {
            let model = root.model
            Group { if model.setup.isReady || NexusDesk.isOn { MainView() } else { SetupView(setup: model.setup, paths: model.paths) } }
                .id(ObjectIdentifier(model)).environment(model).environment(root)
                .tint(.brass).foregroundStyle(Color.cream).menuStyle(.button).buttonStyle(.bordered).preferredColorScheme(.dark)
                .frame(minWidth: 900, minHeight: 600)
                .onOpenURL { url in if url.isFileURL { root.model.install([url]) } else if NexusDesk.isOn { root.model.desk.open(url, root.model) } }
                .onAppear { delegate.setup = { [root] in root.model.setup }; delegate.leaving = { [root] in root.model.closeOurSteam() } }
                .task(id: ObjectIdentifier(model)) { await model.watch() }
                .task(id: ObjectIdentifier(model)) { await model.watchReleases() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await model.refresh() } }
        }
        .defaultSize(width: 1080, height: 740).windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .appInfo) { Button(L("Check for Updates…")) { Task { await root.model.checkForRelease() } }.disabled(!root.model.setup.isReady) }
            CommandGroup(replacing: .newItem) {
                Button(L("Install Mod…")) { root.model.chooseArchive() }.keyboardShortcut("o").disabled(!root.model.setup.isReady)
                Button(L("Play")) { root.model.launch(withMods: true) }.keyboardShortcut("r").disabled(root.model.phase != .idle || !root.model.setup.isReady)
            }
            CommandGroup(replacing: .help) {
                Button(L("Copy Report")) { root.model.copyReport() }
                Link(L("BannerlordML on GitHub"), destination: Links.project)
            }
            CommandGroup(replacing: .appSettings) { Button(L("Settings…")) { root.model.page = .settings }.keyboardShortcut(",").disabled(!root.model.setup.isReady) }
        }
    }
}

enum Links {
    static let project = URL(string: "https://github.com/cnrozkn/BannerlordML")!
    static func release(_ version: String) -> URL { project.appending(path: "releases/tag/v\(version)") }
    static let sponsors = URL(string: "https://github.com/sponsors/cnrozkn")!
    static let issues = URL(string: "https://github.com/cnrozkn/BannerlordML/issues/new/choose")!
    static let batterySettings = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension")!
    static let keyboardSettings = URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!
    /// Another address can be set for tests: `-releases https://…`
    static var latestRelease: URL { UserDefaults.standard.string(forKey: "releases").flatMap(URL.init) ?? URL(string: "https://api.github.com/repos/cnrozkn/BannerlordML/releases/latest")! }
}
