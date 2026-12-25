import SwiftUI
import BannerlordKit

struct PerformanceView: View {
    @Environment(AppModel.self) private var model
    @State private var draft: GameSettings?

    var body: some View {
        @Bindable var model = model
        let mac = model.mac, now = draft ?? model.settings, locked = model.phase != .idle || model.settings == nil
        Page(title: L("Performance")) { EmptyView() } content: {
            Text(L("%1$@, graphics cores: %2$lld, memory: %3$lld GB, display: %4$@", mac.chip, mac.gpuCores, mac.memoryGB, "\(mac.displayWidth) × \(mac.displayHeight)")).font(.title3).foregroundStyle(Color.muted).padding(.top, -14)
            if model.settings == nil { Label(L("Start the game once. It creates its settings file, and this page can then tune it."), systemImage: "info.circle").foregroundStyle(Color.caution) }
            else if model.phase != .idle { Label(L("Quit the game to change these."), systemImage: "info.circle").foregroundStyle(Color.caution) }
            lastSession(now)
            Group2(title: L("Tuned for this Mac")) {
                ForEach(GameSettings.Preset.allCases, id: \.self) { p in
                    let s = GameSettings.recommended(p, for: mac), on = now == s
                    Row(icon: on ? "checkmark.circle.fill" : "circle", tint: on ? .brass : .muted, title: name(p), detail: what(p) + " " + L("%1$lld%% resolution, up to %2$lld soldiers.", s.resolutionScale, GameSettings.battleSizes[s.battleSize]), last: p == .sharp) {
                        Button(on ? L("In use") : L("Use")) { save(s) }.disabled(on || locked)
                    }
                }
            }
            if let now {
                Group2(title: L("Adjust yourself")) {
                    Row(title: L("Resolution"), detail: L("Lower is faster and softer. The map gains the most.")) {
                        Slider(value: Binding(get: { Double(now.resolutionScale) }, set: { var s = now; s.resolutionScale = Int($0); draft = s }), in: 50...100, step: 5) { editing in if !editing, let d = draft { save(d) } }.frame(width: 170).accessibilityLabel(L("Resolution"))
                        Text(percent(Double(now.resolutionScale) / 100)).monospacedDigit().frame(width: 46, alignment: .trailing)
                    }
                    Row(title: L("Frame limit"), detail: (mac.refreshRate > 60 ? L("Your display can show %lld. A higher limit uses more power and heat.", mac.refreshRate) : L("Your display shows 60. More only makes heat.")) + " " + L("On battery, 30 takes half the processor power of 60.")) {
                        Choice(label: L("Frame limit"), values: caps(now), text: { L("%lld FPS", $0) }, value: Binding(get: { now.frameCap }, set: { var s = now; s.frameCap = $0; save(s) }))
                    }
                    Row(title: L("Soldiers in a battle"), detail: L("Limited by the processor. In large sieges this helps more than anything else."), last: true) {
                        Choice(label: L("Soldiers in a battle"), values: Array(GameSettings.battleSizes.indices), text: { "\(GameSettings.battleSizes[$0])" }, value: Binding(get: { min(now.battleSize, GameSettings.battleSizes.count - 1) }, set: { var s = now; s.battleSize = $0; save(s) }))
                    }
                }.disabled(locked)
            }
            Group2(title: L("While playing")) {
                Row(title: L("Fast engine"), detail: !model.canUseFastEngine ? L("Not available: files for it are missing in the game or in Harmony.") : model.isDetoured ? L("The game crashed at startup this way with the mods that are on. They get the standard engine until one of them is updated.") : L("Runs the game on the .NET it brings along: it loads faster and needs less memory. If it crashes at startup that way, the app takes the standard engine by itself.")) {
                    if model.isDetoured { Button(L("Try again")) { model.forgetDetours() } }
                    Toggle(L("Fast engine"), isOn: $model.fastEngine).labelsHidden().toggleStyle(.switch).disabled(!model.canUseFastEngine)
                }
                if model.mac.isRetina { Row(title: L("Sharper on Retina"), detail: L("Apple's MetalFX fills every pixel of your display. The graphics chip works a little more for it.")) { Toggle(L("Sharper on Retina"), isOn: $model.sharpen).labelsHidden().toggleStyle(.switch) } }
                Row(title: L("Skip the opening video"), detail: L("The logos take 16 seconds at every start.")) { Toggle(L("Skip the opening video"), isOn: $model.skipIntro).labelsHidden().toggleStyle(.switch) }
                Row(title: L("Show FPS"), detail: L("Apple's performance overlay, in the corner of the game. Applies the next time you play."), last: !AppModel.canMeasureQuietly) { Toggle(L("Show FPS"), isOn: $model.showStats).labelsHidden().toggleStyle(.switch) }
                if AppModel.canMeasureQuietly { Row(title: L("Measure the frame rate"), detail: L("For the summary at the top. The numbers stay on your Mac."), last: true) { Toggle(L("Measure the frame rate"), isOn: $model.measure).labelsHidden().toggleStyle(.switch).disabled(model.showStats) } }
            }
        }
    }

    @ViewBuilder private func lastSession(_ now: GameSettings?) -> some View {
        let s = model.session, advice = model.advice, before = s?.settings == now ? s?.before : nil
        Group2(title: L("Your last session")) {
            if let m = s?.map { part(L("Campaign map"), m, before?.map, last: s?.battle == nil && before == nil && advice == nil) }
            if let b = s?.battle { part(L("Battles and towns"), b, before?.battle, last: before == nil && advice == nil) }
            if let before, before.settings != now {
                Row(icon: "arrow.uturn.backward.circle.fill", title: L("Settings before that"), detail: L("%1$lld%% resolution, up to %2$lld soldiers.", before.settings.resolutionScale, GameSettings.battleSizes[min(max(0, before.settings.battleSize), GameSettings.battleSizes.count - 1)]), last: advice == nil) { Button(L("Change back")) { save(before.settings) }.disabled(model.phase != .idle) }
            }
            if let advice { AdviceRow(advice: advice, last: true) }
            if s == nil { Row(icon: "gauge.with.dots.needle.0percent", title: L("Nothing measured yet"), detail: AppModel.canMeasureQuietly && model.measure || model.showStats ? L("Play for a few minutes and your frame rate shows up here.") : L("Turn on the measurement below and play for a few minutes."), last: true) { EmptyView() } }
        }
    }
    private func part(_ title: String, _ p: PlaySession.Part, _ before: PlaySession.Part?, last: Bool) -> some View {
        let time = Duration.seconds(p.seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2))
        return Row(title: title, detail: before.map { L("%1$@, %2$lld FPS before you changed the settings", time, $0.average) } ?? time, last: last) { Text(L("%1$lld FPS on average, %2$lld in slow moments", p.average, p.low)).monospacedDigit() }
    }

    private func save(_ s: GameSettings) { model.apply(s); draft = nil }
    private func caps(_ s: GameSettings) -> [Int] { (GameSettings.frameCaps(refreshRate: model.mac.refreshRate) + [s.frameCap]).reduce(into: []) { if !$0.contains($1) { $0.append($1) } }.sorted() }
    private func name(_ p: GameSettings.Preset) -> String { switch p { case .smooth: L("Smooth battles"); case .balanced: L("Balanced"); case .sharp: L("Best picture") } }
    private func what(_ p: GameSettings.Preset) -> String { switch p { case .smooth: L("For large battles and sieges."); case .balanced: L("Aims for 60 FPS on the campaign map."); case .sharp: L("For screenshots and small battles.") } }
}
