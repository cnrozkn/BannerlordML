import SwiftUI
import BannerlordKit

/// Holds the one model, so choosing another location for the game can start over cleanly.
@MainActor @Observable final class Root {
    private(set) var model = AppModel()
    func useHome(_ folder: URL) { UserDefaults.standard.set(folder.path, forKey: "home"); model = AppModel() }
}

@main
struct BannerlordMLApp: App {
    @State private var root = Root()
    var body: some Scene {
        Window("BannerlordML", id: "main") {
            let model = root.model
            Group { if model.setup.isReady { MainView() } else { SetupView(setup: model.setup, paths: model.paths) } }
                .id(ObjectIdentifier(model)).environment(model).environment(root)
                .tint(.brass).foregroundStyle(Color.cream).menuStyle(.button).buttonStyle(.bordered).preferredColorScheme(.dark)
                .frame(minWidth: 900, minHeight: 600)
                .task(id: ObjectIdentifier(model)) { await model.watch() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await model.refresh() } }
        }
        .defaultSize(width: 1080, height: 740).windowStyle(.hiddenTitleBar)
        .commands {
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
    static let issues = URL(string: "https://github.com/cnrozkn/BannerlordML/issues/new/choose")!
}
