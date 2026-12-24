import SwiftUI
import BannerlordKit

struct SavesView: View {
    @Environment(AppModel.self) private var model
    @State private var restoring: URL?
    var body: some View {
        Page(title: L("Saves")) { Button(L("Back up now")) { model.backUp() }; Button(L("Show in Finder")) { model.reveal(model.paths.saves) } } content: {
            Group2(title: L("Campaigns")) {
                if model.saves.isEmpty { Row(icon: "bookmark", title: L("No saves yet"), detail: L("Start a campaign and it shows up here."), last: true) { EmptyView() } }
                ForEach(model.saves) { SaveRow(save: $0, last: $0 == model.saves.last) }
            }
            if !model.saves.isEmpty { ChronicleView() }
            VStack(alignment: .leading, spacing: 10) {
                Group2(title: L("Backups")) {
                    if model.backups.isEmpty { Row(icon: "clock.arrow.circlepath", title: L("No backups yet"), detail: L("One is made every time you press Play."), last: true) { EmptyView() } }
                    ForEach(model.backups) { b in
                        Row(title: b.date.formatted(date: .long, time: .shortened), detail: L("Saves: %lld", b.files.count), last: b == model.backups.last) {
                            Menu { ForEach(b.files, id: \.self) { f in Button(f.deletingPathExtension().lastPathComponent) { restoring = f } } } label: { MenuLabel(text: L("Restore")) }.buttonStyle(.plain).menuIndicator(.hidden).fixedSize().disabled(model.phase != .idle)
                        }
                    }
                }
                Text(L("The newest 15 backups are kept.")).font(.callout).foregroundStyle(Color.muted)
            }
        }
        .confirmationDialog(L("Restore this save?"), isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }), presenting: restoring) { f in Button(L("Restore")) { model.restore(f) } }
            message: { Text(L("%@ goes back to how it was in this backup. Its current state is backed up first.", $0.deletingPathExtension().lastPathComponent)) }
    }
}

struct SaveRow: View {
    @Environment(AppModel.self) private var model
    let save: SaveFile, last: Bool
    var body: some View {
        let c = model.comparison(save), hasOther = !c.off.isEmpty || !c.extra.isEmpty      // then the buttons need the room
        Row(banner: model.banner(of: save), title: save.character.isEmpty ? save.title : save.character, detail: save.facts + ", " + save.title + (save.wealth.map { "\n" + $0 } ?? "") + (c.olderGame ? "\n" + L("From game version %@", ModVersion(save.gameVersion)?.short ?? save.gameVersion) : "") + (hasOther ? "\n" + verdict(c) : ""), last: last) {
            HStack(spacing: 12) {
                if !hasOther { Text(verdict(c)).font(.callout).foregroundStyle(c.missing.isEmpty && c.off.isEmpty ? Color.muted : .caution).help(explain(c)) }
                if hasOther { Button(L("Use its mods")) { model.useMods(of: save) }.help(explain(c) + "\n" + L("Opens a separate profile with this save's mods")) }
                if model.canContinue(save) { ContinueButton(save: save) }
            }
        }
    }
    private func verdict(_ c: SaveFile.Comparison) -> String {
        if !c.missing.isEmpty { return L("Mods not installed: %lld", c.missing.count) }
        if !c.off.isEmpty { return L("Mods that are off: %lld", c.off.count) }
        return c.extra.isEmpty ? L("Matches this profile") : L("Mods added since: %lld", c.extra.count)
    }
    private func explain(_ c: SaveFile.Comparison) -> String {
        [c.missing.isEmpty ? nil : L("Not installed: %@", c.missing.joined(separator: ", ")), c.off.isEmpty ? nil : L("Off: %@", c.off.map(model.name).joined(separator: ", ")),
         c.extra.isEmpty ? nil : L("Not in the save: %@", c.extra.map(model.name).joined(separator: ", "))].compactMap { $0 }.joined(separator: "\n")
    }
}
