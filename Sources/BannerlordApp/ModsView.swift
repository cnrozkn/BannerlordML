import SwiftUI
import BannerlordKit

struct ModsView: View {
    @Environment(AppModel.self) private var model
    @State private var search = ""
    @State private var selection = UserDefaults.standard.string(forKey: "startMod")
    @AppStorage("showLibraries") private var showLibraries = false

    private func matches(_ m: ModInfo) -> Bool { search.isEmpty || m.name.localizedCaseInsensitiveContains(search) || m.id.localizedCaseInsensitiveContains(search) }

    var body: some View {
        let on = model.active.filter { !$0.isLibrary && matches($0) }, libs = model.active.filter { $0.isLibrary && matches($0) }, off = model.inactive.filter(matches)
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                TranslationCard(); NexusFetching()
                if model.library.mods.allSatisfy(\.isLibrary) { empty }
                else {
                    List(selection: $selection) {
                        Section(L("On, in load order")) {
                            if on.isEmpty { Text(search.isEmpty ? L("No mods are on in this profile.") : L("No mod matches your search.")).foregroundStyle(Color.muted) }
                            ForEach(on) { ModRow(mod: $0).tag($0.id) }.onMove(perform: search.isEmpty ? { model.move($0, $1, in: on) } : nil)
                        }
                        if !model.gone.isEmpty, search.isEmpty {
                            Section(L("Not installed")) { ForEach(model.gone, id: \.self) { id in
                                let want = model.wanted(id)
                                HStack(spacing: 10) {
                                    Text(want.map { "\($0.name) \($0.version)" } ?? id).foregroundStyle(Color.muted); Spacer()
                                    if let item = want?.workshop { if model.changing[item] != nil { ProgressView().controlSize(.small) } else { Button(L("Get it")) { model.subscribe(item, name: want?.name ?? id) }.disabled(model.phase != .idle) } }
                                    else if let page = want?.page, let mod = Nexus.modID(page: page) { Button(L("Get it")) { model.getFromNexus(mod, name: want?.name ?? id) }.disabled(model.awaited[mod] != nil) }
                                    else if let page = want?.page { Link(L("Get it"), destination: page).foregroundStyle(Color.brass) }
                                    Button(L("Remove from profile")) { model.forget(id) }
                                }
                            } }
                        }
                        if !off.isEmpty { Section(L("Off")) { ForEach(off) { ModRow(mod: $0).tag($0.id) } } }
                        if !libs.isEmpty {
                            Section { DisclosureGroup(isExpanded: $showLibraries) { ForEach(libs) { ModRow(mod: $0).tag($0.id) } } label: {
                                VStack(alignment: .leading, spacing: 2) { Text(L("Libraries")); Text(L("Other mods are built on these. Leave them on.")).font(.callout).foregroundStyle(Color.muted) }.padding(.vertical, 3)
                            } }
                        }
                    }.listStyle(.inset).scrollContentBackground(.hidden)
                }
            }.frame(maxWidth: .infinity)
            if let id = selection, let mod = model.library.mods.first(where: { $0.id == id }) {
                ModDetails(mod: mod) { selection = nil }.frame(width: 290).background(Color.panel).overlay(alignment: .leading) { Color.line.frame(width: 1) }
            }
        }.background(Color.ink)
    }

    private var header: some View {
        VStack(spacing: 14) { HStack(spacing: 12) {
            Text(L("Mods")).font(.title(28)).fixedSize().accessibilityAddTraits(.isHeader)
            Spacer()
            if let file = model.installing { ProgressView().controlSize(.small); Text(L("Installing %@", file)).foregroundStyle(Color.muted).lineLimit(1) }
            Button { model.page = .find } label: { Label(L("Find mods"), systemImage: "sparkle.magnifyingglass") }
            Button { model.chooseArchive() } label: { Label(L("Install…"), systemImage: "plus") }.help(L("Install a file you downloaded. You can also drop it on the window."))
        }.fixedSize(horizontal: false, vertical: true); SearchField(text: $search) }.padding(.horizontal, 24).padding(.top, 30).padding(.bottom, 14)
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Two ways to add mods")).font(.title(22))
            Text(L("Add one from the Steam Workshop. Steam downloads it in the background.")).foregroundStyle(Color.muted)
            Text(L("Or get one from Nexus Mods. You can also drop any mod archive on this window.")).foregroundStyle(Color.muted)
            HStack { Button(L("Search the Steam Workshop")) { model.find(.workshop) }.buttonStyle(.borderedProminent); Button(L("Search Nexus Mods")) { model.find(.nexus) } }.controlSize(.large).padding(.top, 4)
        }.frame(maxWidth: 460, maxHeight: .infinity, alignment: .leading).padding(24)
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
                Text(mod.version + ", " + (model.history.holds(mod) ? L("Workshop") : mod.sourceText)).font(.callout).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 8)
            if let new = model.modUpdates[mod.id] {
                if let id = model.nexusID(mod), model.awaited[id] != nil { ProgressView().controlSize(.small) }
                else { Button(L("Update to %@", new.version)) { model.updateFromNexus(mod) }.controlSize(.small).help(L("Opens the download on Nexus Mods and installs it once it is in your Downloads folder")) }
            }
            if case let .workshop(item) = mod.source, model.changing[item] != nil { ProgressView().controlSize(.small) }
            if let issue = model.issues(mod).max(by: { $0.weight < $1.weight }) { Label(issue.short(model), systemImage: issue.symbol).font(.callout).foregroundStyle(issue.color).lineLimit(1) }
            else if model.history.holds(mod) { Label(L("Pinned"), systemImage: "pin.fill").font(.callout).foregroundStyle(Color.brass).lineLimit(1) }
            else if model.updated[mod.id] != nil { Label(L("Updated"), systemImage: "arrow.triangle.2.circlepath").font(.callout).foregroundStyle(Color.brass).lineLimit(1) }
            else if model.toWatch.contains(mod) { Label(L("Not confirmed for this version"), systemImage: "questionmark.circle").font(.callout).foregroundStyle(Color.caution).lineLimit(1) }
        }.padding(.vertical, 4).alignmentGuide(.listRowSeparatorLeading) { _ in 0 }.contextMenu { ModActions(mod: mod) }
    }
}

struct ModActions: View {
    @Environment(AppModel.self) private var model
    let mod: ModInfo
    var body: some View {
        if let url = mod.source == .manual ? model.nexusID(mod).map(Nexus.page) ?? mod.pageURL : mod.pageURL { Link(L("Open the mod's page"), destination: url) }
        Button(L("Show in Finder")) { model.reveal(mod.folder) }
        if model.history.holds(mod), model.steams(mod) != nil { Button(L("Use Steam's version")) { model.useSteams(mod) }.disabled(model.phase != .idle) }
        else if mod.source == .manual { Button(L("Move to Trash"), role: .destructive) { model.remove(mod) }.disabled(model.phase != .idle) }
        else if case let .workshop(item) = mod.source { Button(L("Unsubscribe"), role: .destructive) { model.unsubscribe(mod) }.disabled(model.phase != .idle || model.changing[item] != nil) }
    }
}

struct ModDetails: View {
    @Environment(AppModel.self) private var model
    let mod: ModInfo, close: () -> Void
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top) { Text(mod.name).font(.title3.weight(.semibold)).fixedSize(horizontal: false, vertical: true); Spacer(); Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(Color.muted).accessibilityLabel(L("Close")) }
                    Text(mod.version + ", " + (model.history.holds(mod) ? L("Workshop") : mod.sourceText)).foregroundStyle(Color.muted)
                    if let i = model.plan.order.firstIndex(of: mod.id) { Text(L("Loads at position %lld", i + 1)).foregroundStyle(Color.muted) }
                }
                ForEach(model.issues(mod), id: \.self) { issue in
                    VStack(alignment: .leading, spacing: 9) {
                        Label(issue.long(model), systemImage: issue.symbol).foregroundStyle(issue.color).fixedSize(horizontal: false, vertical: true)
                        if case let .disabled(id) = issue, let need = model.library.mods.first(where: { $0.id == id }) { Button(L("Turn on %@", need.name)) { model.set(need, on: true) } }
                        if case let .missing(id) = issue { Button(L("Search the Steam Workshop")) { model.find(.workshop, ModInfo.readable(id)) } }
                    }
                }
                if model.translator.isOn, model.usesFastEngine, let n = model.translator.done[mod.id] { Label(L("Translated by your Mac: %lld texts", n), systemImage: "character.bubble").foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true) }
                if model.history.holds(mod) { Label(model.steams(mod).map { L("You are using %1$@. Steam has %2$@.", mod.version, $0) } ?? L("Pinned"), systemImage: "pin.fill").foregroundStyle(Color.brass).fixedSize(horizontal: false, vertical: true) }
                else if let old = model.history.earlier(than: mod) {
                    VStack(alignment: .leading, spacing: 9) {
                        if model.updated[mod.id] != nil { Label(L("Steam updated it since your last session. If it makes trouble, go back."), systemImage: "arrow.triangle.2.circlepath").foregroundStyle(Color.brass).fixedSize(horizontal: false, vertical: true) }
                        Button(L("Go back to %@", old.label(than: mod))) { model.goBack(mod) }.disabled(model.phase != .idle)
                    }
                }
                let needs = mod.required.filter { id in !model.library.official.contains { $0.id == id } }
                if !needs.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(L("Needs")).font(.headline)
                        ForEach(needs, id: \.self) { id in
                            let installed = model.library.mod(id) != nil, on = model.enabled.contains(id)
                            Label { Text(model.name(id)) } icon: { Image(systemName: on ? "checkmark.circle.fill" : installed ? "circle" : "xmark.circle.fill").foregroundStyle(on ? Color.good : installed ? .muted : .alarm) }.foregroundStyle(on ? Color.cream : .muted)
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 9) { ModActions(mod: mod) }.buttonStyle(.link).foregroundStyle(Color.brass)
            }.padding(.horizontal, 20).padding(.top, 34).padding(.bottom, 20).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension ModInfo { var sourceText: String { switch source { case .official: L("part of the game"); case .workshop: L("Workshop"); case .manual: L("installed by hand") } } }

@MainActor extension ModIssue {
    var weight: Int { blocksLaunch ? 3 : self == .crashesOnMac ? 2 : 1 }
    var color: Color { blocksLaunch ? .alarm : self == .crashesOnMac ? .caution : .muted }
    var symbol: String { blocksLaunch ? "exclamationmark.octagon.fill" : self == .crashesOnMac ? "exclamationmark.triangle.fill" : "info.circle" }
    func short(_ m: AppModel) -> String {
        switch self {
        case let .missing(id): L("Needs %@", m.name(id)); case let .disabled(id): L("%@ is off", m.name(id)); case let .incompatible(id): L("Conflicts with %@", m.name(id))
        case .duplicate: L("Two copies"); case .cycle: L("Order conflict"); case let .builtForOlder(v): L("Built for %@", v); case .crashesOnMac: L("Crashes on Mac")
        }
    }
    func long(_ m: AppModel) -> String {
        switch self {
        case let .missing(id): L("%@ is not installed. This mod will not load without it.", m.name(id))
        case let .disabled(id): L("%@ is installed but off.", m.name(id))
        case let .incompatible(id): L("The author says it does not work together with %@.", m.name(id))
        case .duplicate: L("Installed both from the Workshop and by hand. The copy installed by hand is used.")
        case .cycle: L("The ordering rules of your mods contradict each other.")
        case let .builtForOlder(v): L("Built for game version %@. It may work, without any guarantee.", v)
        case .crashesOnMac: L("This version crashes the game at startup on the standard engine. The fast engine runs it.")
        }
    }
}
