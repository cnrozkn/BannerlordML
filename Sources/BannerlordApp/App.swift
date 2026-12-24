import SwiftUI
import BannerlordKit

/// Turkish on a Turkish Mac, English everywhere else.
func T(_ tr: String, _ en: String) -> String { turkish ? tr : en }
private let turkish = Locale.preferredLanguages.first?.hasPrefix("tr") ?? false

extension Color { static let bronze = Color(red: 0.70, green: 0.42, blue: 0.16) }

@main
struct BannerlordApp: App {
    @State private var model = AppModel()
    var body: some Scene {
        Window("BannerlordML", id: "main") {
            Group { if model.setup.isReady { MainView() } else { SetupView(setup: model.setup) } }
                .environment(model).tint(.bronze).frame(minWidth: 820, minHeight: 520)
                .task { await model.watch() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in model.reload() }
        }
        .defaultSize(width: 1020, height: 700)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button(T("Mod Kur…", "Install Mod…")) { model.chooseArchive() }.keyboardShortcut("o")
                Button(T("Oyna", "Play")) { model.launch(withMods: true) }.keyboardShortcut("r").disabled(model.phase != .idle)
            }
        }
    }
}
