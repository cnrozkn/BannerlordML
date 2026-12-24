import SwiftUI
import BannerlordKit

/// Watches the search for a crashing mod and says what it found.
struct HuntView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let hunt = model.hunt {
            VStack(alignment: .leading, spacing: 16) {
                Text(title(hunt)).font(.title(22)).fixedSize(horizontal: false, vertical: true)
                Text(text(hunt)).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                if hunt.outcome == nil, hunt.failure == nil {
                    ProgressView(value: Double(max(0, hunt.start - 1)), total: Double(max(hunt.expected, hunt.start))).tint(.brass)
                    HStack { Text(L("Start %1$lld of about %2$lld", max(1, hunt.start), max(hunt.expected, hunt.start))); Spacer(); Text(hunt.testing == 0 ? L("Without mods") : L("With mods: %lld", hunt.testing)) }.font(.callout).foregroundStyle(Color.muted).monospacedDigit()
                }
                HStack {
                    Spacer()
                    switch hunt.outcome {
                    case let .culprit(id): Button(L("Leave it on")) { model.stopHunt() }.keyboardShortcut(.cancelAction); if let mod = model.library.mod(id) { Button(L("Turn off %@", mod.name)) { model.set(mod, on: false); model.stopHunt() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction) }
                    case .crashesWithoutMods: Button(L("Copy report")) { model.copyReport() }; Button(L("Close")) { model.stopHunt() }.keyboardShortcut(.defaultAction)
                    case .startsFine: Button(L("Close")) { model.stopHunt() }.keyboardShortcut(.defaultAction)
                    case nil: Button(hunt.failure == nil ? L("Stop") : L("Close")) { model.stopHunt() }.keyboardShortcut(.cancelAction)
                    }
                }.padding(.top, 4)
            }.padding(28).frame(width: 460).background(Color.panel).foregroundStyle(Color.cream).tint(.brass).preferredColorScheme(.dark).interactiveDismissDisabled()
        }
    }
    private func title(_ h: AppModel.Hunt) -> String {
        if let f = h.failure { return f }
        return switch h.outcome {
        case nil: L("Looking for the mod that crashes the game")
        case let .culprit(id): L("%@ crashes the game", model.name(id))
        case .startsFine: L("The game starts with all your mods")
        case .crashesWithoutMods: L("The game crashes without mods too")
        }
    }
    private func text(_ h: AppModel.Hunt) -> String {
        if h.failure != nil { return L("The search could not go on. Try again in a moment.") }
        return switch h.outcome {
        case nil: L("The game opens and closes by itself. Leave the Mac alone until an answer is here.")
        case .culprit: L("It starts with everything that loads before this mod, and crashes as soon as this one is on.")
        case .startsFine: L("No mod stops it from starting. If it crashes while you play, the home page shows what the game's log says about it.")
        case .crashesWithoutMods: L("No mod is to blame. Choose Repair in Help. If that changes nothing, copy the report and open an issue.")
        }
    }
}
