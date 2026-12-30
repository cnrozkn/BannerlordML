import AuthenticationServices
import SwiftUI
import Translation
import BannerlordKit

struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var editor: ProfileEditor.Target?
    @Environment(\.webAuthenticationSession) private var browser
    @State private var dropping = false

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            sidebar.frame(width: 212).background(Color.panel).overlay(alignment: .trailing) { Color.line.frame(width: 1) }
            Group {
                switch model.page {
                case .home: HomeView()
                case .mods: ModsView()
                case .find: FindView()
                case .saves: SavesView()
                case .performance: PerformanceView()
                case .help: HelpView()
                case .settings: SettingsView()
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color.ink).ignoresSafeArea(edges: .top)
        .dropDestination(for: URL.self) { urls, _ in model.install(urls); return true } isTargeted: { dropping = $0 }
        .overlay {
            if dropping {
                ZStack { Color.ink.opacity(0.82); Label(L("Drop to install the mod"), systemImage: "square.and.arrow.down").font(.title2.weight(.semibold)) }
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.brass, lineWidth: 2).padding(14)).allowsHitTesting(false)
            }
        }
        .sheet(item: $editor) { ProfileEditor(target: $0) }
        .confirmationDialog(L("Remove %@?", model.leaving?.mod.name ?? ""), isPresented: Binding(get: { model.leaving != nil }, set: { if !$0 { model.leaving = nil } }), titleVisibility: .visible, presenting: model.leaving) { l in Button(L("Remove"), role: .destructive) { model.leave(l) } }
            message: { l in Text(L("Saves made with this mod: %1$lld, the newest from %2$@. They may not open without it.", l.saves.count, l.saves[0].character.isEmpty ? l.saves[0].title : l.saves[0].character)) }
        .translationTask(model.translator.download) { session in let ok = (try? await session.prepareTranslation()) != nil; model.translator.downloaded(ok) }
        .sheet(isPresented: Binding(get: { model.hunt != nil }, set: { _ in })) { HuntView() }
        .alert(model.notice?.title ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } }), presenting: model.notice) { n in
            switch n.fix {
            case .steam: Button(L("Open Steam")) { model.openSteam() }
            case .update: Button(L("Update now")) { model.updateGame() }
            case .downloads: Button(L("Show downloads in Steam")) { model.openDownloads() }
            case .report: Button(L("Copy report")) { model.copyReport() }
            case .standard: Button(L("Try the standard engine")) { model.tryStandard() }; Button(L("Copy report")) { model.copyReport() }
            case .nexus: Button(L("Sign in")) { model.desk.signIn(browser, model) }
            case .quitSteamForMac: Button(L("Quit Steam and play")) { SteamForMac.quit(); model.launchAnyway() }; Button(L("Play anyway")) { model.launchAnyway() }
            case nil: EmptyView()
            }
            Button(n.fix == nil ? L("OK") : L("Cancel"), role: .cancel) {}
        } message: { Text($0.text) }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 4) {
            Menu {
                ForEach(model.store.profiles) { p in Button { model.select(p.id) } label: { if p.id == model.store.activeID { Label(p.name, systemImage: "checkmark") } else { Text(p.name) } } }
                Divider()
                Button(L("Edit banner and name…")) { editor = .init(new: false, name: model.store.active.name, banner: model.store.active.banner) }
                Button(L("New profile…")) { editor = .init(new: true, name: "", banner: .next(after: model.store.profiles.map(\.banner))) }
                Divider()
                Button(L("Share the mod list…")) { model.shareList() }.disabled(model.active.isEmpty)
                Button(L("Copy the mod list as text")) { model.copyList() }.disabled(model.active.isEmpty)
                Button(L("Open a mod list…")) { model.openList() }
                Divider()
                Button(L("Delete this profile"), role: .destructive) { model.deleteActiveProfile() }.disabled(model.store.profiles.count < 2)
            } label: {
                HStack(spacing: 11) {
                    BannerIcon(banner: model.banner(model.store.active), size: 34)
                    VStack(alignment: .leading, spacing: 1) { Text(model.store.active.name).font(.body.weight(.semibold)).lineLimit(1); Text(L("Profile")).font(.caption).foregroundStyle(Color.muted) }
                    Spacer(minLength: 0); Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Color.muted)
                }.padding(10).contentShape(Rectangle())
            }.menuStyle(.button).buttonStyle(.plain).background(Color.raised, in: RoundedRectangle(cornerRadius: 9)).padding(.bottom, 14)
            ForEach(AppModel.Page.allCases, id: \.self) { p in if p == .help { Spacer() }; NavItem(page: p) }
        }.padding(.horizontal, 12).padding(.top, 48).padding(.bottom, 14)
    }
}

private struct NavItem: View {
    @Environment(AppModel.self) private var model
    let page: AppModel.Page
    @State private var hover = false
    var body: some View {
        let on = model.page == page
        Button { model.page = page } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).frame(width: 20).foregroundStyle(on ? Color.brass : .muted)
                Text(name).lineLimit(1).minimumScaleFactor(0.8).foregroundStyle(on ? Color.cream : .muted); Spacer(minLength: 4)
                if page == .mods, model.blockers > 0 { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.alarm).font(.caption).accessibilityLabel(L("Mods with a problem: %lld", model.blockers)) }
                else if page == .mods, !model.modUpdates.isEmpty { Image(systemName: "arrow.down.circle.fill").foregroundStyle(Color.brass).font(.caption).accessibilityLabel(L("Mod updates: %lld", model.modUpdates.count)) }
                else if page == .mods { Text("\(model.active.count)").font(.callout.monospacedDigit()).foregroundStyle(Color.muted) }
            }.padding(.horizontal, 10).frame(height: 34).background(on ? Color.raised : hover ? Color.raised.opacity(0.55) : .clear, in: RoundedRectangle(cornerRadius: 7)).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
    }
    private var name: String { switch page { case .home: L("Home"); case .mods: L("Mods"); case .find: L("Find mods"); case .saves: L("Saves"); case .performance: L("Performance"); case .help: L("Help"); case .settings: L("Settings") } }
    private var icon: String { switch page { case .home: "flag"; case .mods: "shippingbox"; case .find: "sparkle.magnifyingglass"; case .saves: "bookmark"; case .performance: "gauge.with.dots.needle.67percent"; case .help: "lifepreserver"; case .settings: "gearshape" } }
}

struct ProfileEditor: View {
    struct Target: Identifiable { let id = UUID(); var new: Bool; var name: String; var banner: Banner }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var target: Target
    @State private var copying = true
    /// Clan colours come from the campaign this profile would follow.
    private var clan: Banner { model.banner(Profile(name: target.name, enabled: [], banner: Banner())) }
    private func preview(_ b: Banner) -> Banner { var b = b; if b.followsClan { b.cloth = clan.cloth; b.sign = clan.sign }; return b }
    private func chosen(_ f: Banner.Field) -> Bool { target.banner.field == f && !(target.banner.followsClan && clan.cloth != nil) }
    var body: some View {
        HStack(alignment: .top, spacing: 30) {
            BannerIcon(banner: preview(target.banner), size: 190).padding(.top, 6)
            VStack(alignment: .leading, spacing: 18) {
                Text(target.new ? L("New profile") : L("Edit profile")).font(.title(22))
                TextField(L("Name"), text: $target.name, prompt: Text(L("Second campaign"))).textFieldStyle(.roundedBorder)
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Color")).font(.callout).foregroundStyle(Color.muted)
                    HStack(spacing: 9) { ForEach(Banner.Field.allCases, id: \.self) { f in
                        Button { target.banner.field = f; target.banner.followsClan = false } label: { RoundedRectangle(cornerRadius: 6).fill(f.color).frame(width: 30, height: 30).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(chosen(f) ? Color.cream : .line, lineWidth: chosen(f) ? 2 : 1)) }
                            .buttonStyle(.plain).accessibilityLabel(f.name).accessibilityAddTraits(chosen(f) ? .isSelected : [])
                    } }
                    if clan.cloth != nil { Toggle(L("Use my clan's colors from the game"), isOn: $target.banner.followsClan) }
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Sign")).font(.callout).foregroundStyle(Color.muted)
                    HStack(spacing: 9) { ForEach(Banner.Charge.allCases, id: \.self) { c in
                        Button { target.banner.charge = c } label: { BannerIcon(banner: preview(Banner(field: target.banner.field, charge: c, followsClan: target.banner.followsClan)), size: 38).padding(6).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(target.banner.charge == c ? Color.cream : .line, lineWidth: target.banner.charge == c ? 2 : 1)) }
                            .buttonStyle(.plain).accessibilityLabel(c.name).accessibilityAddTraits(target.banner.charge == c ? .isSelected : [])
                    } }
                }
                if target.new { Toggle(L("Start with the mods that are on now"), isOn: $copying) }
                HStack { Spacer(); Button(L("Cancel"), role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                    Button(target.new ? L("Create") : L("Save")) {
                        let name = target.name.trimmingCharacters(in: .whitespaces)
                        if target.new { model.addProfile(name.isEmpty ? L("New profile") : name, banner: target.banner, copying: copying) } else { model.edit(name.isEmpty ? model.store.active.name : name, banner: target.banner) }
                        dismiss()
                    }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
                }
            }.frame(width: 340)
        }.padding(28).background(Color.panel).foregroundStyle(Color.cream).tint(.brass).preferredColorScheme(.dark)
    }
}
