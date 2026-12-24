import SwiftUI
import BannerlordKit

/// Nexus Mods inside the app. Downloading happens on their site; this app takes over once the file is in Downloads.
struct FindView: View {
    @Environment(AppModel.self) private var model
    @State private var text = UserDefaults.standard.string(forKey: "startSearch") ?? ""
    @State private var order = Nexus.Order.popular
    @State private var mods: [Nexus.Mod] = []
    @State private var total = 0
    @State private var isLoading = false
    @State private var failed = false
    private struct Question: Hashable { var text: String, order: Nexus.Order }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack { Text(L("Find mods")).font(.title(28)).accessibilityAddTraits(.isHeader); Spacer(); Choice(label: L("Order"), values: Nexus.Order.allCases, text: name, value: $order) }
                    SearchField(text: $text, prompt: L("Search Nexus Mods"))
                    Text(L("Choose a mod and press download on its Nexus page. As soon as the file is in your Downloads folder, the app installs it.")).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true)
                }.padding(.bottom, 18)
                ForEach(Array(model.awaited.keys.sorted()), id: \.self) { id in
                    HStack(spacing: 12) { ProgressView().controlSize(.small); Text(L("Waiting for %@ in your Downloads folder", model.awaited[id]?.name ?? "")).lineLimit(1); Spacer(); Button(L("Stop")) { model.stopWaiting(id) } }
                        .padding(14).background(Color.brass.opacity(0.13), in: RoundedRectangle(cornerRadius: 10)).padding(.bottom, 10)
                }
                if failed { message("wifi.exclamationmark", L("Nexus Mods did not answer"), L("Check your connection, then try again.")) { Button(L("Try again")) { Task { await load(more: false) } } } }
                else if mods.isEmpty, !isLoading { message("magnifyingglass", L("No mod matches your search."), L("Try fewer or other words. Most mods have English names.")) { EmptyView() } }
                ForEach(mods) { m in FoundMod(mod: m); if m != mods.last { Color.line.frame(height: 1) } }
                if isLoading { ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(24) }
                else if mods.count < total, !failed { Button(L("Show more")) { Task { await load(more: true) } }.frame(maxWidth: .infinity).padding(20) }
            }.padding(.horizontal, 36).padding(.top, 30).padding(.bottom, 40).frame(maxWidth: 900).frame(maxWidth: .infinity)
        }.background(Color.ink)
        .task(id: Question(text: text, order: order)) { if !mods.isEmpty || !text.isEmpty { try? await Task.sleep(for: .milliseconds(350)) }; if !Task.isCancelled { await load(more: false) } }   // not at every letter
    }

    private func load(more: Bool) async {
        isLoading = true; failed = false; defer { isLoading = false }
        do {
            let r = try await model.nexus.search(text, order: order, offset: more ? mods.count : 0); if Task.isCancelled { return }
            mods = more ? mods + r.mods.filter { m in !mods.contains { $0.id == m.id } } : r.mods; total = r.total
        } catch { if !Task.isCancelled, (error as? URLError)?.code != .cancelled { failed = true; if !more { mods = [] } } }
    }
    private func name(_ o: Nexus.Order) -> String { switch o { case .popular: L("Most liked"); case .updated: L("Recently updated"); case .new: L("Newest") } }
    private func message(_ icon: String, _ title: String, _ text: String, @ViewBuilder _ action: () -> some View) -> some View {
        VStack(spacing: 10) { Image(systemName: icon).font(.title).foregroundStyle(Color.muted); Text(title).font(.headline); Text(text).foregroundStyle(Color.muted); action() }.frame(maxWidth: .infinity).padding(40)
    }
}

private struct FoundMod: View {
    @Environment(AppModel.self) private var model
    let mod: Nexus.Mod
    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            AsyncImage(url: mod.thumbnailUrl) { $0.resizable().aspectRatio(contentMode: .fill) } placeholder: { ZStack { Color.raised; Image(systemName: "photo").foregroundStyle(Color.line) } }
                .frame(width: 112, height: 63).clipShape(RoundedRectangle(cornerRadius: 6)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(mod.name).font(.body.weight(.semibold)).lineLimit(2)
                Text(facts).font(.callout).foregroundStyle(Color.muted)
                if mod.updatedAt < Date().addingTimeInterval(-2 * 365 * 86_400) { Label(L("Old. It may not work with today's game."), systemImage: "clock.badge.exclamationmark").font(.callout).foregroundStyle(Color.caution) }
                if let s = mod.summary, !s.isEmpty { Text(s.replacingOccurrences(of: #"<[^>]+>|\[/?[a-z]+[^\]]*\]|\s+"#, with: " ", options: .regularExpression)).foregroundStyle(Color.muted).lineLimit(2).padding(.top, 1) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .trailing, spacing: 8) {
                if model.isInstalled(mod) { Label(L("Installed"), systemImage: "checkmark.circle.fill").foregroundStyle(Color.good).font(.callout) }
                else if model.awaited[mod.modId] != nil { ProgressView().controlSize(.small) }
                else { Button(L("Get it")) { model.getFromNexus(mod.modId, name: mod.name) } }
                Link(L("Page"), destination: mod.page).font(.callout).foregroundStyle(Color.brass)
            }.fixedSize()
        }.padding(.vertical, 14)
    }
    private var facts: String {
        [mod.author.flatMap { $0.isEmpty ? nil : L("by %@", $0) }, L("%@ likes", mod.endorsements.formatted()), mod.updatedAt.formatted(.relative(presentation: .named))].compactMap { $0 }.joined(separator: ", ")
    }
}
