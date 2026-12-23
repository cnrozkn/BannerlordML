import SwiftUI
import BannerlordKit

struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var naming: Naming?
    @State private var dropping = false

    struct Naming: Identifiable { var id = UUID(); var profile: UUID?; var text: String }

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            List(selection: $model.page) {
                Section(T("Profiller", "Profiles")) {
                    ForEach(model.store.profiles) { p in
                        Label(p.name, systemImage: "shield.lefthalf.filled").badge(p.enabled.count).tag(AppModel.Page.profile(p.id))
                            .contextMenu {
                                Button(T("Yeniden adlandır…", "Rename…")) { naming = Naming(profile: p.id, text: p.name) }
                                Button(T("Sil", "Delete"), role: .destructive) { model.deleteProfile(p.id) }.disabled(model.store.profiles.count < 2)
                            }
                    }
                    Button { naming = Naming(profile: nil, text: "") } label: { Label(T("Yeni profil…", "New profile…"), systemImage: "plus") }
                        .buttonStyle(.plain).foregroundStyle(.secondary)
                }
                Section(T("Oyun", "Game")) {
                    Label(T("Kayıtlar", "Saves"), systemImage: "bookmark").tag(AppModel.Page.saves)
                    Label(T("Ayarlar", "Settings"), systemImage: "gearshape").tag(AppModel.Page.settings)
                }
            }
            .navigationSplitViewColumnWidth(min: 180, ideal: 200, max: 260)
        } detail: {
            Group {
                switch model.page {
                case .saves: SavesView()
                case .settings: SettingsView()
                default: ModsView()
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) { PlayBar() }
        }
        .dropDestination(for: URL.self) { urls, _ in model.install(urls); return true } isTargeted: { dropping = $0 }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.bronze, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12))
                    .overlay { Label(T("Kurmak için bırak", "Drop to install"), systemImage: "square.and.arrow.down").font(.title2.weight(.semibold)) }
                    .padding(12).allowsHitTesting(false)
            }
        }
        .alert(model.notice?.title ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } }), presenting: model.notice) { n in
            if n.steam { Button(T("Steam'i aç", "Open Steam")) { model.openSteam() } }
            Button(T("Tamam", "OK"), role: .cancel) {}
        } message: { Text($0.text) }
        .alert(naming?.profile == nil ? T("Yeni profil", "New profile") : T("Profili adlandır", "Rename profile"), isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField(T("Ad", "Name"), text: Binding(get: { naming?.text ?? "" }, set: { naming?.text = $0 }))
            if let n = naming {
                let name = n.text.trimmingCharacters(in: .whitespaces)
                if let id = n.profile { Button(T("Kaydet", "Save")) { if !name.isEmpty { model.rename(id, name) } } }
                else {
                    Button(T("Şu anki modlarla oluştur", "Create with the current mods")) { model.addProfile(name.isEmpty ? T("Yeni profil", "New profile") : name, copying: true) }
                    Button(T("Boş oluştur", "Create empty")) { model.addProfile(name.isEmpty ? T("Yeni profil", "New profile") : name, copying: false) }
                }
            }
            Button(T("Vazgeç", "Cancel"), role: .cancel) {}
        }
    }
}

struct PlayBar: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: 14) {
            Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(subtitle).font(.callout).foregroundStyle(model.blockers > 0 && model.phase == .idle ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary)).lineLimit(1)
            }
            Spacer()
            if case .starting = model.phase { ProgressView().controlSize(.small) }
            if model.phase == .idle {
                Button(T("Modsuz", "Without mods")) { model.launch(withMods: false) }.controlSize(.large)
                    .help(T("Modları kapatmadan, yalnız bu açılışı modsuz yap", "Leaves your list as it is; only this launch is plain"))
                Button { model.launch(withMods: true) } label: { Label(T("Oyna", "Play"), systemImage: "play.fill").padding(.horizontal, 14) }
                    .buttonStyle(.borderedProminent).controlSize(.extraLarge)
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 12).background(.bar).overlay(alignment: .top) { Divider() }
    }
    private var title: String {
        switch model.phase {
        case .idle: model.store.active.name
        case .starting: T("Açılıyor", "Starting")
        case .running: T("Oyun açık", "The game is running")
        }
    }
    private var subtitle: String {
        switch model.phase {
        case .idle:
            model.blockers > 0 ? T("\(model.blockers) modun sorunu var", "\(model.blockers) mods have a problem")
                : model.active.isEmpty ? T("Mod açık değil", "No mods on") : T("\(model.active.count) mod açık", "\(model.active.count) mods on")
        case let .starting(step):
            switch step {
            case .steamSwitch: T("Steam oyun için yeniden başlatılıyor", "Restarting Steam for the game")
            case .steamStart: T("Steam'e bağlanılıyor", "Connecting to Steam")
            case .gameStart: T("Oyun yükleniyor, 1 dakika kadar sürebilir", "Loading the game, this can take a minute")
            case .prepare, nil: T("Hazırlanıyor", "Preparing")
            }
        case .running: T("Mod değişiklikleri bir sonraki açılışta geçerli olur", "Mod changes apply the next time you play")
        }
    }
}
