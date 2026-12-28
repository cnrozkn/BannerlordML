import SwiftUI
import BannerlordKit

struct HomeView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                hero
                VStack(alignment: .leading, spacing: 26) {
                    if let crash = model.crash { CrashBanner(crash: crash) }
                    HStack(alignment: .top, spacing: 26) { lastSaves.frame(maxWidth: .infinity); status.frame(maxWidth: .infinity) }
                }.padding(.horizontal, 36).padding(.bottom, 36).frame(maxWidth: 1100).frame(maxWidth: .infinity)
            }
        }.background(Color.ink)
    }

    private var hero: some View {
        ZStack(alignment: .bottomLeading) {
            DuskScene(banner: model.banner(model.store.active))
            LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: Color.ink.opacity(0.88), location: 0.86), .init(color: .ink, location: 1)], startPoint: .top, endPoint: .bottom)
            GeometryReader { g in
                VStack(alignment: .leading, spacing: 14) {
                    Spacer()
                    Text(model.store.active.name).font(.title(38)).lineLimit(2).accessibilityAddTraits(.isHeader)
                    Text(summary).font(.title3).foregroundStyle(Color(hex: 0xDCCDB9))
                    controls.padding(.top, 8)
                }.padding(.leading, min(168, g.size.width * 0.19) + g.size.width * 0.055 + 56).padding(.trailing, 36).padding(.bottom, 30)
            }
        }.frame(height: 372).clipped()
    }

    private var summary: String {
        let mods = model.active.isEmpty ? L("No mods") : L("Mods on: %lld", model.active.count)
        guard let s = model.saves.first(where: { !$0.isIronman }) ?? model.saves.first, !s.character.isEmpty else { return mods }
        return L("%1$@. Last played: %2$@, day %3$lld", mods, s.character, s.day ?? 1)
    }

    @ViewBuilder private var controls: some View {
        switch model.phase {
        case .idle:
            HStack(spacing: 14) {
                Button { model.launch(withMods: true) } label: { Label(L("Play"), systemImage: "play.fill") }.buttonStyle(.play)
                if !model.active.isEmpty { Button(L("Play without mods")) { model.launch(withMods: false) }.buttonStyle(.quiet).help(L("Leaves your list as it is. Only this start is without mods.")) }
            }
        case let .starting(step):
            HStack(spacing: 12) { ProgressView().controlSize(.small); Text(model.isSecondTry ? L("That did not work. Trying the standard engine.") : Self.text(step)) }.frame(height: 48)
        case .running:
            Label(L("The game is running. Mod changes apply the next time you play."), systemImage: "checkmark.circle.fill").foregroundStyle(Color(hex: 0xDCCDB9)).frame(height: 48)
        }
    }
    static func text(_ step: Engine.Step?) -> String {
        switch step {
        case .steamSwitch: L("Restarting Steam for the game")
        case .steamStart: L("Connecting to Steam")
        case .offline: L("No internet. Steam starts without it.")
        case .gameStart: L("Loading the game. This can take a minute.")
        case .prepare, .gameEnd, nil: L("Getting ready")
        }
    }

    private var lastSaves: some View {
        Group2(title: L("Recent saves")) {
            let shown = Array(model.saves.prefix(4))
            if shown.isEmpty { Row(icon: "bookmark", title: L("No saves yet"), detail: L("Start a campaign and it shows up here."), last: true) { EmptyView() } }
            ForEach(shown) { s in
                let c = model.comparison(s)
                Row(banner: model.banner(of: s), title: s.character.isEmpty ? s.title : s.character, detail: s.facts, last: s == shown.last) {
                    if !c.missing.isEmpty || !c.off.isEmpty { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Color.caution).help(L("Made with other mods. See Saves.")) }
                    else if model.canContinue(s) { ContinueButton(save: s) }
                }
            }
        }
    }

    private var status: some View {
        Group2(title: L("Status")) {
            gameRow
            if model.blockers > 0 { Row(icon: "exclamationmark.octagon.fill", tint: .alarm, title: L("Mods with a problem: %lld", model.blockers)) { Button(L("Show")) { model.page = .mods } } }
            else { Row(icon: "checkmark.circle.fill", tint: .good, title: L("Mods are ready"), detail: model.setup.state.modSupport ? nil : L("Mod support is missing")) { EmptyView() } }
            if !model.modUpdates.isEmpty { Row(icon: "arrow.down.circle.fill", tint: .brass, title: L("Mod updates: %lld", model.modUpdates.count), detail: L("On Nexus Mods, for mods you installed by hand.")) { Button(L("Show")) { model.page = .mods } } }
            let new = model.active.filter { model.updated[$0.id] != nil }
            if !new.isEmpty { Row(icon: "arrow.triangle.2.circlepath", tint: .brass, title: L("Mods updated by Steam: %lld", new.count), detail: L("%@. If something breaks, go back to the earlier version in Mods.", new.map(\.name).joined(separator: ", "))) { Button(L("Show")) { model.page = .mods } } }
            if model.isLowPower { Row(icon: "battery.25percent", tint: .caution, title: L("Low Power Mode is on"), detail: L("It slows the game down a lot. Turn it off while you play.")) { Button(L("Settings")) { NSWorkspace.shared.open(Links.batterySettings) } } }
            if let new = model.release { ReleaseRow(release: new) }
            else if AppModel.isFresh { Row(icon: "sparkles", tint: .brass, title: L("BannerlordML is now at version %@", AppModel.version)) { Link(L("What's new"), destination: Links.release(AppModel.version)).foregroundStyle(Color.brass) } }
            if model.setup.isOutdated { Row(icon: "arrow.down.circle.fill", tint: .brass, title: L("A newer game environment is available"), detail: L("Came with an update of this app.")) { Button(L("Update")) { model.setup.repair() }.disabled(model.phase != .idle) } }
            if let a = model.advice, !a.isOptional, !model.isLowPower { AdviceRow(advice: a, last: false) }
            performanceRow
        }
    }

    @ViewBuilder private var gameRow: some View {
        let version = model.library.gameVersion?.short ?? "?"
        switch model.update {
        case _ where model.isUpdating && !isRunning: Row(icon: "arrow.down.circle.fill", tint: .brass, title: L("Bannerlord is updating"), detail: L("Steam is preparing the download")) { ProgressView().controlSize(.small) }
        case .waiting: Row(icon: "arrow.down.circle.fill", tint: .brass, title: L("Bannerlord has an update"), detail: L("It can break mods until their authors catch up. Your saves stay on this Mac either way.")) { updateMenu }
        case let .running(p): Row(icon: "arrow.down.circle.fill", tint: .brass, title: L("Bannerlord is updating"), detail: p.map(percent)) { ProgressView(value: p ?? 0).frame(width: 70).tint(.brass) }
        case .held: Row(icon: "lock.fill", tint: .brass, title: L("Bannerlord stays at %@", version), detail: L("A newer version is waiting. Update when your campaign is over, or once your mods are ready.")) { updateMenu }
        case .none:
            if let old = model.updatedFrom {
                let n = model.toWatch.count
                Row(icon: "sparkles", tint: .caution, title: L("Bannerlord went from %1$@ to %2$@", old, version), detail: n == 0 ? nil : L("Mods not confirmed for it yet: %lld. If the game crashes, turn those off first.", n)) { if n > 0 { Button(L("Show")) { model.page = .mods } } }
            } else { Row(icon: "checkmark.circle.fill", tint: .good, title: L("Bannerlord %@", version), detail: model.holdsUpdates ? L("Stays at this version until you allow an update") : L("No update is waiting")) { lock } }
        }
    }

    private var isRunning: Bool { if case .running = model.update { true } else { false } }
    private var updateMenu: some View {
        Menu { Button(L("Update now")) { model.updateGame() }; if model.holdsUpdates { Button(L("Allow updates")) { model.holdUpdates(false) } } else { Button(L("Stay at this version")) { model.holdUpdates(true) } } }
            label: { MenuLabel(text: L("Update")) }.buttonStyle(.plain).menuIndicator(.hidden).fixedSize().disabled(model.phase != .idle)
    }
    private var lock: some View {
        let title = model.holdsUpdates ? L("Allow updates") : L("Stay at this version")
        return Button { model.holdUpdates(!model.holdsUpdates) } label: { Image(systemName: model.holdsUpdates ? "lock.fill" : "lock.open").foregroundStyle(model.holdsUpdates ? Color.brass : .muted) }.help(title).accessibilityLabel(title).disabled(model.phase != .idle || !model.changing.isEmpty)
    }

    @ViewBuilder private var performanceRow: some View {
        let best = GameSettings.recommended(.balanced, for: model.mac), tuned = model.settings.map { s in GameSettings.Preset.allCases.contains { GameSettings.recommended($0, for: model.mac) == s } } ?? false
        Row(icon: "gauge.with.dots.needle.67percent", tint: tuned ? .good : .muted, title: tuned ? L("Tuned for this Mac") : L("Your own graphics settings"), detail: model.settings.map { L("%1$lld%% resolution, up to %2$lld FPS", $0.resolutionScale, $0.frameCap) } ?? L("%1$lld%% resolution, up to %2$lld FPS", best.resolutionScale, best.frameCap), last: true) { Button(L("Change")) { model.page = .performance } }
    }
}

/// A newer version of this app: a button where the app can put it in place itself, else the page to get it from.
struct ReleaseRow: View {
    @Environment(AppModel.self) private var model
    let release: AppRelease
    var last = false
    var body: some View {
        Row(icon: "arrow.down.circle.fill", tint: .brass, title: L("BannerlordML %@ is available", release.version), detail: detail, last: last) {
            if model.appChange == .working { ProgressView().controlSize(.small) }
            else if model.canUpdateApp, !isHopeless { Button(L("Update")) { model.updateApp() }.disabled(!model.mayUpdateApp) }
            else { Link(L("Download"), destination: release.page).foregroundStyle(Color.brass) }
        }
    }
    private var failure: AppUpdate.Failure? { if case let .failed(f) = model.appChange { f } else { nil } }
    private var isHopeless: Bool { switch failure { case .place, .needsMacOS: true; default: false } }
    private var detail: String {
        switch failure {
        case .download: L("The download did not finish. Check your connection and try again.")
        case .wrongFile: L("The downloaded file is not the expected one, so it was not used. Try again.")
        case let .needsMacOS(v): L("It needs macOS %@ or later.", v)
        case .place: L("The app could not replace itself. Download the new version and drag it to Applications.")
        case nil: model.canUpdateApp ? L("Takes a few seconds. The app closes and opens again.") : L("Fixes after a game update come this way.")
        }
    }
}

/// "The map ran at 41 FPS. At 75% resolution instead of 85% it should run smoother." With a button that does it.
struct AdviceRow: View {
    @Environment(AppModel.self) private var model
    let advice: Advice, last: Bool
    var body: some View { Row(icon: "lightbulb.fill", tint: .brass, title: advice.title, detail: advice.detail, last: last) { Button(L("Use")) { model.apply(advice.settings) }.disabled(model.phase != .idle) } }
}
extension Advice {
    var isOptional: Bool { if case .roomToSpare = reason { true } else { false } }
    var title: String { switch reason { case let .slowMap(n): L("The map ran at %lld FPS", n); case let .slowBattles(n): L("Battles ran at %lld FPS", n); case .lowMemory: L("Your Mac ran short of memory"); case .roomToSpare: L("Your Mac has power to spare") } }
    var detail: String {
        switch change {
        case let .resolution(old, new): isOptional ? L("At %1$lld%% resolution instead of %2$lld%% the picture gets sharper.", new, old) : L("At %1$lld%% resolution instead of %2$lld%% it should run smoother.", new, old)
        case let .soldiers(old, new): L("With up to %1$lld soldiers instead of %2$lld they should run smoother.", new, old)
        case .textures: L("Simpler textures need less of it. Quitting other apps while you play helps too.")
        case .effects: L("Simpler plants, shadows and distant scenery should make it smoother.")
        }
    }
}

struct ContinueButton: View {
    @Environment(AppModel.self) private var model
    let save: SaveFile
    var body: some View { Button(L("Continue")) { model.launch(withMods: true, save: save) }.disabled(model.phase != .idle).help(L("Opens this campaign straight away")).accessibilityLabel(L("Continue") + ", " + (save.character.isEmpty ? save.title : save.character)) }
}

struct CrashBanner: View {
    @Environment(AppModel.self) private var model
    let crash: CrashReport
    @State private var copied = false
    var body: some View {
        let mod = crash.culprit.flatMap { id in model.library.mods.first { $0.id == id } }, new = model.active.filter { model.updated[$0.id] != nil }
        let old = mod.flatMap { m in model.updated[m.id].flatMap { _ in model.history.earlier(than: m) } }
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: "exclamationmark.octagon.fill").foregroundStyle(Color.alarm).font(.title2)
            VStack(alignment: .leading, spacing: 10) {
                Text(mod.map { L("%@ seems to have crashed the game", $0.name) } ?? L("The game crashed")).font(.headline)
                Text((crash.duringStartup ? L("It happened while starting.") : L("It happened while playing.")) + " " + crash.message).font(.callout).foregroundStyle(Color.muted).lineLimit(3).textSelection(.enabled)
                if !new.isEmpty { Label(L("Updated since your last good session: %@", new.map(\.name).joined(separator: ", ")), systemImage: "arrow.triangle.2.circlepath").font(.callout).foregroundStyle(Color.caution).fixedSize(horizontal: false, vertical: true) }
                HStack {
                    if let mod, let old { Button(L("Go back to %@", old.label(than: mod))) { model.goBack(mod) }.buttonStyle(.borderedProminent) }
                    if crash.duringStartup, mod == nil, !model.active.isEmpty { Button(L("Find the mod")) { model.findCrashingMod() }.buttonStyle(.borderedProminent) }
                    if let mod, model.isOn(mod) { Button(L("Turn off %@", mod.name)) { model.set(mod, on: false); model.crash = nil }.buttonStyle(.borderedProminent) }
                    if model.canTryStandard { Button(L("Try the standard engine")) { model.tryStandard() }.help(L("The fast engine is faster, but a mod can have trouble with it.")) }
                    Button(copied ? L("Copied") : L("Copy report")) { model.copyReport(); copied = true }
                    Button(L("Dismiss")) { model.crash = nil }
                }
            }
        }.padding(18).frame(maxWidth: .infinity, alignment: .leading).background(Color.alarm.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
    }
}

extension ModHistory.Kept {
    /// Its version, or the day it is from when the author did not raise the number.
    func label(than mod: ModInfo) -> String { version == mod.version || version.isEmpty ? date.formatted(date: .abbreviated, time: .omitted) : version }
}

extension SaveFile {
    var facts: String {
        var parts: [String] = []
        if let l = level { parts.append(L("level %lld", l)) }
        if let d = day { parts.append(L("day %lld", d)) }
        parts.append(modified.formatted(.relative(presentation: .named))); return parts.joined(separator: ", ")
    }
    /// Gold, men and land, as the game wrote them into the save.
    var wealth: String? {
        guard let gold, let troops else { return nil }
        return [L("Gold: %@", gold < 1_000_000 ? gold.formatted() : gold.formatted(.number.notation(.compactName).precision(.significantDigits(1...3)))), L("troops: %@", troops.formatted()), fiefs.map { L("fiefs: %@", $0.formatted()) }].compactMap { $0 }.joined(separator: ", ")
    }
}
