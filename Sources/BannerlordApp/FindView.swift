import SwiftUI
import BannerlordKit

enum ModSite: String, CaseIterable { case workshop, nexus }

/// Mods from the Steam Workshop and from Nexus. Workshop mods are added right here; Steam downloads them out of sight.
/// Downloads from Nexus happen on their site; this app takes over once the file is in Downloads.
struct FindView: View {
    @Environment(AppModel.self) private var model
    @State private var nexusOrder = Nexus.Order.popular
    @State private var workshopOrder = Workshop.Order.trending

    var body: some View {
        @Bindable var model = model
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 14) {
                        Text(L("Find mods")).font(.title(28)).accessibilityAddTraits(.isHeader); Spacer()
                        Picker(L("Source"), selection: $model.findSite) { Text(verbatim: "Steam Workshop").tag(ModSite.workshop); Text(verbatim: "Nexus Mods").tag(ModSite.nexus) }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    HStack(spacing: 12) {
                        SearchField(text: $model.findText, prompt: model.findSite == .workshop ? L("Search the Steam Workshop") : L("Search Nexus Mods"))
                        if model.findSite == .workshop { Choice(label: L("Order"), values: Workshop.Order.allCases, text: name, value: $workshopOrder) } else { Choice(label: L("Order"), values: Nexus.Order.allCases, text: name, value: $nexusOrder) }
                    }
                    Text(model.findSite == .workshop ? L("Add a mod and Steam downloads it in the background. It turns on by itself once it is there.") : model.desk.owner != nil && model.desk.opensLinks ? L("Choose a mod and press “Mod manager download” on its Nexus page. The app then downloads and installs it.") : L("Choose a mod and press download on its Nexus page. As soon as the file is in your Downloads folder, the app installs it.")).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                }.padding(.bottom, 18)
                switch model.findSite {
                case .workshop:
                    let order = workshopOrder, text = model.findText
                    Results(question: [text, order.rawValue], failure: L("The Steam Workshop did not answer")) { page, _ in try await model.workshop.search(text, order: order, page: page) } row: { WorkshopRow(mod: $0) }
                        help: { Button(L("Open the Workshop in Steam")) { model.openWorkshop() } }.id(ModSite.workshop)
                case .nexus:
                    ForEach(Array(model.awaited.keys.sorted()), id: \.self) { id in
                        HStack(spacing: 12) { ProgressView().controlSize(.small); Text(L("Waiting for %@ in your Downloads folder", model.awaited[id]?.name ?? "")).lineLimit(1); Spacer(); Button(L("Stop")) { model.stopWaiting(id) } }
                            .padding(14).background(Color.brass.opacity(0.13), in: RoundedRectangle(cornerRadius: 10)).padding(.bottom, 10)
                    }
                    let order = nexusOrder, text = model.findText
                    Results(question: [text, order.rawValue], failure: L("Nexus Mods did not answer")) { _, have in try await model.nexus.search(text, order: order, offset: have) } row: { NexusRow(mod: $0) } help: { EmptyView() }.id(ModSite.nexus)
                }
            }.padding(.horizontal, 36).padding(.top, 30).padding(.bottom, 40).frame(maxWidth: 900).frame(maxWidth: .infinity)
        }.background(Color.ink)
    }
    private func name(_ o: Nexus.Order) -> String { switch o { case .popular: L("Most liked"); case .updated: L("Recently updated"); case .new: L("Newest") } }
    private func name(_ o: Workshop.Order) -> String { switch o { case .trending: L("Popular now"); case .subscribed: L("Most subscribers"); case .updated: L("Recently updated"); case .new: L("Newest") } }
}

/// A list that fills itself page by page and starts over when the question changes.
private struct Results<Item: Identifiable & Sendable, Row: View, Help: View>: View {
    let question: [String], failure: String
    /// The page (from 1) and how many are already there. Returns how many there are in all.
    let load: @MainActor (Int, Int) async throws -> (Int, [Item])
    @ViewBuilder let row: (Item) -> Row
    @ViewBuilder let help: () -> Help
    @State private var items: [Item] = []
    @State private var total = 0
    @State private var page = 0
    @State private var isLoading = false
    @State private var failed = false
    @State private var asked = false
    @State private var number = 0
    @State private var more = false

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {      // not a Group: around nothing, its task would never start
            Color.clear.frame(height: 0)
            if failed { message("wifi.exclamationmark", failure, L("Check your connection, then try again.")) { HStack { Button(L("Try again")) { Task { await fetch(more: false) } }; help() } } }
            else if items.isEmpty, asked, !isLoading { message("magnifyingglass", L("No mod matches your search."), L("Try fewer or other words. Most mods have English names.")) { EmptyView() } }
            ForEach(items) { i in row(i); if i.id != items.last?.id { Color.line.frame(height: 1) } }
            if isLoading { ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(24) }
            else if page > 0, more { Button(L("Show more")) { Task { await fetch(more: true) } }.frame(maxWidth: .infinity).padding(20) }
        }
        .task(id: question) { if asked { try? await Task.sleep(for: .milliseconds(350)) }; if !Task.isCancelled { await fetch(more: false) } }   // not at every letter
    }
    private func fetch(more next: Bool) async {
        number += 1; let mine = number; isLoading = true; failed = false; defer { if mine == number { isLoading = false; asked = true } }
        do {
            let r = try await load(next ? page + 1 : 1, next ? items.count : 0); if Task.isCancelled || mine != number { return }      // another search has begun
            let fresh = next ? r.1.filter { i in !items.contains { $0.id == i.id } } : r.1
            items = next ? items + fresh : fresh; page = next ? page + 1 : 1; total = r.0; more = items.count < total && !r.1.isEmpty
        } catch { if !Task.isCancelled, mine == number, (error as? URLError)?.code != .cancelled { failed = true; if !next { items = [] } } }
    }
    private func message(_ icon: String, _ title: String, _ text: String, @ViewBuilder _ action: () -> some View) -> some View {
        VStack(spacing: 10) { Image(systemName: icon).font(.title).foregroundStyle(Color.muted); Text(title).font(.headline); Text(text).foregroundStyle(Color.muted); action() }.frame(maxWidth: .infinity).padding(40)
    }
}

/// Picture, name, facts and a warning; the buttons differ per site.
private struct FoundMod<Buttons: View>: View {
    let picture: URL?, name: String, facts: String, warning: String?, summary: String
    var note: String?
    @ViewBuilder let buttons: Buttons
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            AsyncImage(url: picture) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { ZStack { Color.raised; Image(systemName: "photo").foregroundStyle(Color.line) } }
                .frame(width: 112, height: 63).clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(.body.weight(.semibold)).lineLimit(2)
                Text(facts).font(.callout).foregroundStyle(Color.muted)
                if let warning { Label(warning, systemImage: "clock.badge.exclamationmark").font(.callout).foregroundStyle(Color.caution) }
                if let note { Label(note, systemImage: "plus.circle.fill").font(.callout).foregroundStyle(Color.good).fixedSize(horizontal: false, vertical: true) }
                if !summary.isEmpty { Text(summary).foregroundStyle(Color.muted).lineLimit(2).padding(.top, 1) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 8) { buttons }.fixedSize()
        }.padding(.vertical, 14)
    }
    static func old(_ updated: Date) -> String? { updated < Date().addingTimeInterval(-2 * 365 * 86_400) ? L("Old. It may not work with today's game.") : nil }
}

private struct WorkshopRow: View {
    @Environment(AppModel.self) private var model
    let mod: Workshop.Mod
    var body: some View {
        let mine = model.library.mods.first { $0.source == .workshop(mod.id) }, behind = mod.isBehind(model.library.gameVersion)
        FoundMod(picture: mod.preview, name: mod.title, facts: facts(behind), warning: behind ? L("Built for %@", mod.newest?.short ?? "") : FoundMod<EmptyView>.old(mod.updated), summary: mod.summary, note: model.cameAlong[mod.id].map { L("Came with it: %@", $0.joined(separator: ", ")) }) {
            if let change = model.changing[mod.id] {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text(change == .add ? L("Adding") : L("Removing")).foregroundStyle(Color.muted) }
                if change == .add { Button(L("Stop")) { model.stopAdding(mod.id, name: mod.title) }.buttonStyle(.link).font(.callout).foregroundStyle(Color.brass) }
            }
            else if let mine {
                Label(L("Installed"), systemImage: "checkmark.circle.fill").foregroundStyle(Color.good).font(.callout)
                if !mine.isLibrary { Button(L("Unsubscribe")) { model.unsubscribe(mine) }.buttonStyle(.link).font(.callout).foregroundStyle(Color.brass).disabled(model.phase != .idle) }
            }
            else if model.library.mods.contains(where: { $0.source == .manual && $0.name.localizedCaseInsensitiveCompare(mod.title) == .orderedSame }) { Label(L("Installed"), systemImage: "checkmark.circle.fill").foregroundStyle(Color.good).font(.callout) }
            else { Button(L("Add")) { model.subscribe(mod.id, name: mod.title, size: mod.size) }.buttonStyle(.borderedProminent).disabled(model.phase != .idle) }
            Link(L("Page"), destination: mod.page).buttonStyle(.link).font(.callout).foregroundStyle(Color.brass)
        }
    }
    private func facts(_ behind: Bool) -> String {
        [L("%@ subscribers", mod.subscribers.formatted()), mod.updated.formatted(.relative(presentation: .named)), mod.size > 200_000_000 ? Int64(mod.size).formatted(.byteCount(style: .file)) : nil, behind ? nil : mod.newest.map { L("Built for %@", $0.short) }].compactMap { $0 }.joined(separator: ", ")
    }
}

private struct NexusRow: View {
    @Environment(AppModel.self) private var model
    let mod: Nexus.Mod
    var body: some View {
        FoundMod(picture: mod.thumbnailUrl, name: mod.name, facts: facts, warning: FoundMod<EmptyView>.old(mod.updatedAt), summary: (mod.summary ?? "").replacingOccurrences(of: #"<[^>]+>|\[/?[a-z]+[^\]]*\]|\s+"#, with: " ", options: .regularExpression)) {
            if model.isInstalled(mod) { Label(L("Installed"), systemImage: "checkmark.circle.fill").foregroundStyle(Color.good).font(.callout) }
            else if model.awaited[mod.modId] != nil { ProgressView().controlSize(.small) }
            else { Button(L("Get it")) { model.getFromNexus(mod.modId, name: mod.name) }.buttonStyle(.borderedProminent) }
            Link(L("Page"), destination: mod.page).buttonStyle(.link).font(.callout).foregroundStyle(Color.brass)
        }
    }
    private var facts: String {
        [mod.author.flatMap { $0.isEmpty ? nil : L("by %@", $0) }, L("%@ likes", mod.endorsements.formatted()), mod.updatedAt.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: ", ")
    }
}
