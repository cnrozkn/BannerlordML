import AppKit
import BannerlordKit
import Charts
import SwiftUI

/// A campaign from its first noted day to the last: denars, troops and fiefs, and when something happened for the first time.
struct ChronicleView: View {
    @Environment(AppModel.self) private var model
    @State private var chosen: String?

    /// One save per campaign, the newest, and only campaigns there is something to draw for.
    private var campaigns: [SaveFile] {
        var seen = Set<String>(); return model.saves.filter { s in s.game.map { seen.insert($0).inserted && model.journal.course($0).count > 1 } ?? false }
    }
    var body: some View {
        let all = campaigns, save = all.first { $0.game == chosen } ?? all.first
        Group2(title: L("Chronicle")) {
            if let save { card(save, all) }
            else { Row(icon: "chart.xyaxis.line", title: L("Your chronicle starts with your next saves"), detail: L("Gold, troops and fiefs are drawn here, day by day."), last: true) { EmptyView() } }
        }
    }

    private func card(_ save: SaveFile, _ all: [SaveFile]) -> some View {
        let course = model.journal.course(save.game), marks = Journal.milestones(course)
        return VStack(alignment: .leading, spacing: 20) {
            HStack(spacing: 14) {
                BannerIcon(banner: model.banner(of: save), size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    if all.count > 1 { Choice(label: L("Campaign"), values: all.compactMap(\.game), text: { g in all.first { $0.game == g }?.character ?? "" }, value: Binding(get: { save.game ?? "" }, set: { chosen = $0 })) } else { Text(save.character).font(.headline) }
                    Text(L("Day %1$lld to %2$lld", course.first?.day ?? 0, course.last?.day ?? 0)).font(.callout).foregroundStyle(Color.muted)
                }
                Spacer(); Button(L("Save as picture…")) { Poster(save: save, banner: model.banner(of: save), course: course).export(model) }
            }
            HStack(alignment: .top, spacing: 24) { ForEach(Measure.allCases, id: \.self) { Curve(course: course, measure: $0) } }
            if !marks.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), alignment: .leading)], alignment: .leading, spacing: 8) {
                    ForEach(marks.indices, id: \.self) { i in HStack(spacing: 8) { Image(systemName: marks[i].what.symbol).foregroundStyle(Color.brass).frame(width: 18); Text(marks[i].what.text); Text(L("day %lld", marks[i].day)).foregroundStyle(Color.muted) }.font(.callout) }
                }
            }
        }.padding(18)
    }
}

enum Measure: CaseIterable {
    case gold, troops, fiefs
    var name: String { switch self { case .gold: L("Money"); case .troops: L("Troops"); case .fiefs: L("Fiefs") } }
    func value(_ e: Journal.Entry) -> Int { switch self { case .gold: e.gold; case .troops: e.troops; case .fiefs: e.fiefs } }
    func text(_ n: Int) -> String { n < 1_000_000 ? n.formatted() : n.formatted(.number.notation(.compactName).precision(.significantDigits(1...3))) }
}
extension Journal.Milestone {
    var text: String { switch self { case let .level(n): L("level %lld", n); case let .gold(n): L("%@ gold", n.formatted()); case let .troops(n): L("%@ troops", n.formatted()); case .firstFief: L("first fief") } }
    var symbol: String { switch self { case .level: "star.fill"; case .gold: "centsign.circle.fill"; case .troops: "person.3.fill"; case .firstFief: "building.columns.fill" } }
}

struct Curve: View {
    let course: [Journal.Entry], measure: Measure
    var height: CGFloat = 84
    var body: some View {
        let top = max(1, course.map(measure.value).max() ?? 1), days = (course.first?.day ?? 0)...max((course.first?.day ?? 0) + 1, course.last?.day ?? 1)
        VStack(alignment: .leading, spacing: 6) {
            Text(measure.name).font(.callout).foregroundStyle(Color.muted)
            Text(measure.text(course.last.map(measure.value) ?? 0)).font(.title(22)).monospacedDigit()
            Chart(course, id: \.self) { e in
                AreaMark(x: .value("day", e.day), y: .value("n", measure.value(e))).interpolationMethod(line).foregroundStyle(LinearGradient(colors: [Color.brass.opacity(0.32), Color.brass.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                LineMark(x: .value("day", e.day), y: .value("n", measure.value(e))).interpolationMethod(line).foregroundStyle(Color.brass).lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            }
            .chartXScale(domain: days).chartYScale(domain: 0...Double(top) * 1.08)
            .chartYAxis(.hidden).chartXAxis { AxisMarks(values: .automatic(desiredCount: 3)) { AxisValueLabel().foregroundStyle(Color.muted) } }
            .frame(height: height).accessibilityLabel(measure.name).accessibilityValue(measure.text(course.last.map(measure.value) ?? 0))
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    /// Land changes hands on one day; money and men come and go.
    private var line: InterpolationMethod { measure == .fiefs ? .stepEnd : .monotone }
}

/// The same as a picture to show around. Drawn here, with nothing from the game in it.
struct Poster: View {
    let save: SaveFile, banner: Banner, course: [Journal.Entry]
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            DuskScene(banner: banner, moves: false)
            LinearGradient(stops: [.init(color: .clear, location: 0.34), .init(color: Color.ink.opacity(0.9), location: 0.78), .init(color: .ink, location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 26) {
                Spacer()
                VStack(alignment: .leading, spacing: 6) {
                    Text(save.character).font(.title(62))
                    Text([save.level.map { L("level %lld", $0) }, save.day.map { L("day %lld", $0) }].compactMap { $0 }.joined(separator: ", ")).font(.system(size: 25)).foregroundStyle(Color(hex: 0xDCCDB9))
                }.padding(.leading, 250)
                HStack(alignment: .top, spacing: 44) { ForEach(Measure.allCases, id: \.self) { Curve(course: course, measure: $0, height: 120) } }
                Text(verbatim: "Mount & Blade II: Bannerlord, BannerlordML").font(.system(size: 14)).foregroundStyle(Color.muted)
            }.padding(.horizontal, 56).padding(.bottom, 34)
        }.frame(width: 1200, height: 675).background(Color.ink).foregroundStyle(Color.cream).environment(\.colorScheme, .dark)
    }

    @MainActor var png: Data? {
        let r = ImageRenderer(content: self); r.scale = 2
        return r.cgImage.flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }
    }
    @MainActor func export(_ model: AppModel) {
        let panel = NSSavePanel(); panel.allowedContentTypes = [.png]; panel.nameFieldStringValue = save.character.replacingOccurrences(of: "/", with: "-") + ".png"
        guard let png, panel.runModal() == .OK, let url = panel.url else { return }
        do { try png.write(to: url, options: .atomic) } catch { model.notice = .init(title: L("The picture could not be saved"), text: error.localizedDescription) }
    }
}
