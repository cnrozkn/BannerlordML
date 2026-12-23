import SwiftUI
import BannerlordKit

struct ModsView: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var selection = UserDefaults.standard.string(forKey: "startMod")
    @State private var details = true
    @AppStorage("showLibraries") private var showLibraries = false

    private func matches(_ m: ModInfo) -> Bool { search.isEmpty || m.name.localizedCaseInsensitiveContains(search) || m.id.localizedCaseInsensitiveContains(search) }

    var body: some View {
        let on = model.active.filter { !$0.isLibrary && matches($0) }, libs = model.active.filter { $0.isLibrary && matches($0) }, off = model.inactive.filter(matches)
        List(selection: $selection) {
            if let crash = model.crash { CrashBanner(crash: crash).listRowSeparator(.hidden) }
            if !libs.isEmpty {
                Section {
                    DisclosureGroup(isExpanded: $showLibraries) { ForEach(libs) { ModRow(mod: $0).tag($0.id) } } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(T("Altyapı", "Libraries"))
                            Text(libs.map(\.name).joined(separator: ", ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }.padding(.vertical, 2)
                    }
                }
            }
            Section(T("Açık", "On") + "  \(on.count)") {
                if on.isEmpty { Text(search.isEmpty ? T("Bu profilde açık mod yok.", "No mods are on in this profile.") : T("Eşleşen yok.", "No match.")).foregroundStyle(.secondary) }
                ForEach(on) { ModRow(mod: $0).tag($0.id) }.onMove(perform: search.isEmpty ? { model.move($0, $1, in: on) } : nil)
            }
            if !model.gone.isEmpty, search.isEmpty {
                Section(T("Artık yüklü değil", "No longer installed")) {
                    ForEach(model.gone, id: \.self) { id in
                        HStack { Text(id).foregroundStyle(.secondary); Spacer(); Button(T("Profilden çıkar", "Remove from profile")) { model.forget(id) } }
                    }
                }
            }
            if !off.isEmpty { Section(T("Kapalı", "Off") + "  \(off.count)") { ForEach(off) { ModRow(mod: $0).tag($0.id) } } }
        }
        .listStyle(.inset).searchable(text: $search, prompt: T("Mod ara", "Search mods"))
        .navigationTitle(model.store.active.name)
        .toolbar {
            ToolbarItem { Button { model.chooseArchive() } label: { Label(T("Mod kur", "Install mod"), systemImage: "plus") }.help(T("Nexus'tan indirdiğin dosyayı kur. Pencereye de sürükleyebilirsin.", "Install a downloaded archive. You can also drop it on the window.")) }
            ToolbarItem { Button { model.openSteam() } label: { Label(T("Atölye", "Workshop"), systemImage: "bag") }.help(T("Steam'i aç", "Open Steam")) }
            ToolbarItem { Button { details.toggle() } label: { Label(T("Ayrıntılar", "Details"), systemImage: "sidebar.right") } }
        }
        .inspector(isPresented: $details) {
            Group {
                if let id = selection, let mod = model.library.mods.first(where: { $0.id == id }) { ModDetails(mod: mod) }
                else { ContentUnavailableView(T("Mod seç", "Select a mod"), systemImage: "shippingbox", description: Text(T("Gereksinimlerini ve uyarılarını burada görürsün.", "Its requirements and warnings show here."))) }
            }.inspectorColumnWidth(min: 230, ideal: 270, max: 360)
        }
    }
}

struct ModRow: View {
    @Environment(AppModel.self) private var model
    let mod: ModInfo
    var body: some View {
        HStack(spacing: 12) {
            Toggle(mod.name, isOn: Binding(get: { model.isOn(mod) }, set: { model.set(mod, on: $0) })).toggleStyle(.switch).controlSize(.small).labelsHidden()
            VStack(alignment: .leading, spacing: 2) {
                Text(mod.name).lineLimit(1)
                Text(mod.version + " · " + mod.sourceText).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if let issue = model.issues(mod).max(by: { $0.weight < $1.weight }) {
                Label(issue.short(model), systemImage: issue.symbol).font(.caption).foregroundStyle(issue.color).lineLimit(1)
            }
        }
        .padding(.vertical, 3)
        .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
        .contextMenu { ModActions(mod: mod) }
    }
}

struct ModActions: View {
    @Environment(AppModel.self) private var model
    let mod: ModInfo
    var body: some View {
        if let url = mod.pageURL { Link(T("Mod sayfasını aç", "Open the mod's page"), destination: url) }
        Button(T("Finder'da göster", "Show in Finder")) { model.reveal(mod.folder) }
        if mod.source == .manual { Button(T("Çöpe taşı", "Move to Trash"), role: .destructive) { model.remove(mod) }.disabled(model.phase != .idle) }
        else if case let .workshop(item) = mod.source { Button(T("Aboneliği bırakmak için Steam'de aç", "Open in Steam to unsubscribe")) { model.openSteam(item: item) } }
    }
}

struct ModDetails: View {
    @Environment(AppModel.self) private var model
    let mod: ModInfo
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(mod.name).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(mod.version + " · " + mod.sourceText).foregroundStyle(.secondary)
                    if let i = model.plan.order.firstIndex(of: mod.id) { Text(T("Yükleme sırası: \(i + 1)", "Loads at position \(i + 1)")).font(.callout).foregroundStyle(.secondary) }
                }
                ForEach(model.issues(mod), id: \.self) { issue in
                    VStack(alignment: .leading, spacing: 8) {
                        Label(issue.long(model), systemImage: issue.symbol).foregroundStyle(issue.color).fixedSize(horizontal: false, vertical: true)
                        if case let .disabled(id) = issue, let need = model.library.mods.first(where: { $0.id == id }) { Button(T("\(need.name) modunu aç", "Turn on \(need.name)")) { model.set(need, on: true) } }
                    }
                }
                let needs = mod.required.filter { id in !model.library.official.contains { $0.id == id } }
                if !needs.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(T("Gereksinimler", "Requirements")).font(.headline)
                        ForEach(needs, id: \.self) { id in
                            let installed = model.library.mod(id) != nil, on = model.enabled.contains(id)
                            Label(model.name(id), systemImage: on ? "checkmark.circle.fill" : installed ? "circle" : "xmark.circle").foregroundStyle(on ? .primary : installed ? .secondary : Color.red)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 8) { ModActions(mod: mod) }.buttonStyle(.link)
                Text(mod.id).font(.caption.monospaced()).foregroundStyle(.tertiary).textSelection(.enabled)
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct CrashBanner: View {
    @Environment(AppModel.self) private var model
    let crash: CrashReport
    var body: some View {
        let mod = crash.culprit.flatMap { id in model.library.mods.first { $0.id == id } }
        VStack(alignment: .leading, spacing: 10) {
            Label(mod.map { T("Son oturumu \($0.name) çökertmiş görünüyor", "\($0.name) seems to have crashed the last session") } ?? T("Son oturum çöktü", "The last session crashed"), systemImage: "exclamationmark.octagon.fill").font(.headline).labelStyle(CrashTitle())
            Text((crash.duringStartup ? T("Açılış sırasında. ", "During startup. ") : T("Oyun sırasında. ", "While playing. ")) + crash.message).font(.callout).foregroundStyle(.secondary).lineLimit(3).textSelection(.enabled)
            HStack {
                if let mod, model.isOn(mod) { Button(T("\(mod.name) modunu kapat", "Turn off \(mod.name)")) { model.set(mod, on: false); model.crash = nil }.buttonStyle(.borderedProminent) }
                Button(T("Ayrıntıyı kopyala", "Copy details")) { model.copy(crash.details) }
                Button(T("Gizle", "Dismiss")) { model.crash = nil }
            }
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading).background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct CrashTitle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View { HStack(spacing: 8) { configuration.icon.foregroundStyle(.red); configuration.title.foregroundStyle(.primary) } }
}

extension ModInfo {
    var sourceText: String {
        switch source { case .official: T("Oyunla geldi", "Built in"); case .workshop: T("Atölye", "Workshop"); case .manual: T("Elle kuruldu", "Installed by hand") }
    }
}

@MainActor extension ModIssue {
    var weight: Int { blocksLaunch ? 3 : self == .crashesOnMac ? 2 : 1 }
    var color: Color { blocksLaunch ? .red : self == .crashesOnMac ? .orange : .secondary }
    var symbol: String { blocksLaunch ? "xmark.octagon.fill" : self == .crashesOnMac ? "exclamationmark.triangle.fill" : "info.circle" }
    func short(_ m: AppModel) -> String {
        switch self {
        case let .missing(id): T("\(m.name(id)) gerekli", "Needs \(m.name(id))")
        case let .disabled(id): T("\(m.name(id)) kapalı", "\(m.name(id)) is off")
        case let .incompatible(id): T("\(m.name(id)) ile çakışıyor", "Conflicts with \(m.name(id))")
        case .duplicate: T("İki kopya", "Two copies")
        case .cycle: T("Sıra çelişkisi", "Order conflict")
        case let .builtForOlder(v): T("\(v) için yapılmış", "Built for \(v)")
        case .crashesOnMac: T("Mac'te çöküyor", "Crashes on Mac")
        }
    }
    func long(_ m: AppModel) -> String {
        switch self {
        case let .missing(id): T("\(m.name(id)) yüklü değil. Bu mod onsuz açılmaz.", "\(m.name(id)) is not installed. This mod will not load without it.")
        case let .disabled(id): T("\(m.name(id)) yüklü ama kapalı.", "\(m.name(id)) is installed but off.")
        case let .incompatible(id): T("Mod yapımcısı, \(m.name(id)) ile birlikte çalışmadığını belirtiyor.", "The author says it does not work together with \(m.name(id)).")
        case .duplicate: T("Hem Atölye'den hem elle kurulmuş. Elle kurulan kopya kullanılıyor.", "Installed both from the Workshop and by hand. The copy installed by hand is used.")
        case .cycle: T("Modların sıra kuralları birbiriyle çelişiyor.", "The mods' ordering rules contradict each other.")
        case let .builtForOlder(v): T("Oyunun \(v) sürümü için yapılmış. Çalışabilir, garantisi yok.", "Built for game version \(v). It may work, without any guarantee.")
        case .crashesOnMac: T("Bu sürümün Mac'te oyunu açılışta çökerttiğini gördük.", "We have seen this version crash the game at startup on a Mac.")
        }
    }
}
