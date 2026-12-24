import SwiftUI
import BannerlordKit

struct SavesView: View {
    @Environment(AppModel.self) private var model
    @State private var restoring: URL?
    var body: some View {
        List {
            Section(T("Kayıtlar", "Saves")) {
                if model.saves.isEmpty { Text(T("Henüz kayıt yok.", "No saves yet.")).foregroundStyle(.secondary) }
                ForEach(model.saves) { SaveRow(save: $0) }
            }
            Section {
                if model.backups.isEmpty { Text(T("Henüz yedek yok. Her açılıştan önce kendiliğinden alınır.", "No backups yet. One is made before every launch.")).foregroundStyle(.secondary) }
                ForEach(model.backups) { b in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(b.date.formatted(date: .long, time: .shortened))
                            Text(T("\(b.files.count) kayıt", "\(b.files.count) saves")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Menu(T("Geri yükle", "Restore")) { ForEach(b.files, id: \.self) { f in Button(f.deletingPathExtension().lastPathComponent) { restoring = f } } }.fixedSize()
                        Button(T("Göster", "Show")) { model.reveal(b.folder) }
                    }.padding(.vertical, 3)
                }
            } header: { Text(T("Yedekler", "Backups")) } footer: { Text(T("Son 15 yedek saklanır.", "The newest 15 are kept.")) }
        }
        .listStyle(.inset).navigationTitle(T("Kayıtlar", "Saves"))
        .toolbar { ToolbarItem { Button { model.backUp() } label: { Label(T("Şimdi yedekle", "Back up now"), systemImage: "clock.arrow.circlepath") }.help(T("Şimdi yedekle", "Back up now")) } }
        .confirmationDialog(T("Bu kayıt geri yüklensin mi?", "Restore this save?"), isPresented: Binding(get: { restoring != nil }, set: { if !$0 { restoring = nil } }), presenting: restoring) { f in
            Button(T("Geri yükle", "Restore")) { model.restore(f) }
        } message: { Text(T("\($0.deletingPathExtension().lastPathComponent) yedekteki haliyle değişecek. Şu anki hali önce yedeklenecek.", "\($0.deletingPathExtension().lastPathComponent) will be replaced by the backup. Its current state is backed up first.")) }
    }
}

struct SaveRow: View {
    @Environment(AppModel.self) private var model
    let save: SaveFile
    var body: some View {
        let c = model.comparison(save)
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(save.character.isEmpty ? save.title : save.character).font(.body.weight(.medium))
                Text(facts).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) { Text(verdict(c).0).font(.callout).foregroundStyle(verdict(c).1); if c.olderGame { Text(T("Oyunun \(ModVersion(save.gameVersion)?.short ?? save.gameVersion) sürümünden", "From game version \(ModVersion(save.gameVersion)?.short ?? save.gameVersion)")).font(.caption).foregroundStyle(.orange) } }
                .help(explain(c))
            if !c.off.isEmpty || !c.extra.isEmpty { Button(T("Modlarını aç", "Use its mods")) { model.useMods(of: save) }.help(T("Bu kaydın modlarıyla ayrı bir profil açar", "Opens a separate profile with this save's mods")) }
        }.padding(.vertical, 4).alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
    }
    private var facts: String {
        var parts = [save.title]
        if let l = save.level { parts.append(T("\(l). seviye", "level \(l)")) }
        if let d = save.day { parts.append(T("\(d). gün", "day \(d)")) }
        parts.append(save.modified.formatted(date: .abbreviated, time: .shortened)); return parts.joined(separator: " · ")
    }
    private func verdict(_ c: SaveFile.Comparison) -> (String, Color) {
        if !c.missing.isEmpty { return (T("\(c.missing.count) modu yüklü değil", "\(c.missing.count) mods not installed"), .orange) }
        if !c.off.isEmpty { return (T("\(c.off.count) modu kapalı", "\(c.off.count) of its mods are off"), .orange) }
        if !c.extra.isEmpty { return (T("\(c.extra.count) yeni mod açık", "\(c.extra.count) newer mods on"), .secondary) }
        return (T("Profille uyumlu", "Matches the profile"), .green)
    }
    private func explain(_ c: SaveFile.Comparison) -> String {
        [c.missing.isEmpty ? nil : T("Yüklü değil: ", "Not installed: ") + c.missing.joined(separator: ", "),
         c.off.isEmpty ? nil : T("Kapalı: ", "Off: ") + c.off.map(model.name).joined(separator: ", "),
         c.extra.isEmpty ? nil : T("Kayıtta yoktu: ", "Not in the save: ") + c.extra.map(model.name).joined(separator: ", ")].compactMap { $0 }.joined(separator: "\n")
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var model = model
        Form {
            Section(T("Oynarken", "While playing")) { Toggle(T("Performans göstergesini aç (FPS)", "Show the performance overlay (FPS)"), isOn: $model.showStats) }
            Section("Steam") {
                LabeledContent(T("Atölye'den mod eklemek ya da aboneliği bırakmak için", "To add Workshop mods or unsubscribe")) { Button(T("Steam'i aç", "Open Steam")) { model.openSteam() }.disabled(model.phase != .idle) }
            }
            Section(T("Klasörler", "Folders")) {
                row(T("Elle kurulan modlar", "Mods installed by hand"), model.paths.modules); row(T("Kayıtlar", "Saves"), model.paths.saves)
                row(T("Kayıt yedekleri", "Save backups"), model.paths.saveBackups); row(T("Açılış günlüğü", "Launch log"), model.paths.logFile, T("Günlüğü göster", "Show log"))
            }
            Section(T("Oyun", "Game")) { LabeledContent(T("Sürüm", "Version"), value: model.library.gameVersion?.short ?? "?"); LabeledContent("BLSE", value: FileManager.default.fileExists(atPath: model.paths.blse.path) ? T("Kurulu", "Installed") : T("Yok", "Missing")) }
            Section(T("Hakkında", "About")) {
                LabeledContent("BannerlordML", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?")
                Text(T("Bağımsız bir hayran projesidir. TaleWorlds Entertainment ile bağlantısı yoktur. Mount & Blade ve Bannerlord onların markasıdır.", "An independent fan project, not affiliated with TaleWorlds Entertainment. Mount & Blade and Bannerlord are their trademarks.")).font(.callout).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped).navigationTitle(T("Ayarlar", "Settings"))
    }
    private func row(_ name: String, _ url: URL, _ button: String? = nil) -> some View {
        LabeledContent(name) { Button(button ?? T("Finder'da göster", "Show in Finder")) { model.reveal(url) }.disabled(!FileManager.default.fileExists(atPath: url.path)) }
    }
}
