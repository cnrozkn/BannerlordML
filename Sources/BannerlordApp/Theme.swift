import SwiftUI
import BannerlordKit

/// Looks a sentence up in the app's language files. The key is the English text.
func L(_ key: String, _ args: CVarArg...) -> String {
    let text = Bundle.main.localizedString(forKey: key, value: key, table: nil)
    return args.isEmpty ? text : String(format: text, locale: .current, arguments: args)
}

/// "85%" or "%85": the way the app's language writes it, which is not always the way the Mac's region does.
func percent(_ share: Double) -> String { share.formatted(.percent.precision(.fractionLength(0)).locale(Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en"))) }

/// One dark palette: people come here on their way into a dark, full-screen game. Every text pair is at least 4.5:1.
extension Color {
    init(hex: UInt32) { self.init(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
    static let ink = Color(hex: 0x17110F), panel = Color(hex: 0x201815), raised = Color(hex: 0x2B211C), line = Color(hex: 0x3E322B)
    static let cream = Color(hex: 0xF3EADB), muted = Color(hex: 0xBBAE9C), brass = Color(hex: 0xDDA94F), onBrass = Color(hex: 0x24180A)
    static let alarm = Color(hex: 0xEF7B69), caution = Color(hex: 0xE8B25A), good = Color(hex: 0x9CC285)
}

extension Font {
    /// Page and campaign titles only. Controls and data stay in the system face.
    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold, design: .serif) }
}

struct PlayButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 17, weight: .semibold)).foregroundStyle(Color.onBrass).padding(.horizontal, 34).frame(height: 48)
            .background(Color.brass.mix(with: .white, by: hover && enabled ? 0.12 : 0).mix(with: .black, by: configuration.isPressed ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 10))
            .opacity(enabled ? 1 : 0.45).onHover { hover = $0 }.animation(.easeOut(duration: 0.15), value: hover)
    }
}
extension ButtonStyle where Self == PlayButtonStyle { static var play: PlayButtonStyle { PlayButtonStyle() } }

/// Stands next to the play button: same height, no colour of its own.
struct QuietButtonStyle: ButtonStyle {
    @State private var hover = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size: 15, weight: .medium)).foregroundStyle(Color.cream).padding(.horizontal, 20).frame(height: 48)
            .background(Color.ink.opacity(configuration.isPressed ? 0.8 : hover ? 0.35 : 0.55), in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.cream.opacity(0.28)))
            .onHover { hover = $0 }.animation(.easeOut(duration: 0.15), value: hover)
    }
}
extension ButtonStyle where Self == QuietButtonStyle { static var quiet: QuietButtonStyle { QuietButtonStyle() } }

/// A pop-up menu in the app's own colours; the system one stays white on this background.
struct Choice<Value: Hashable>: View {
    let label: String, values: [Value], text: (Value) -> String
    @Binding var value: Value
    var body: some View {
        Menu { Picker(label, selection: $value) { ForEach(values, id: \.self) { Text(text($0)).tag($0) } }.pickerStyle(.inline).labelsHidden() } label: { MenuLabel(text: text(value)) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().accessibilityLabel(label).accessibilityValue(text(value))
    }
}
struct MenuLabel: View {
    @Environment(\.isEnabled) private var enabled
    let text: String
    var body: some View {
        HStack(spacing: 7) { Text(text).monospacedDigit(); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Color.muted) }
            .padding(.horizontal, 10).frame(height: 24).background(Color.raised, in: RoundedRectangle(cornerRadius: 6)).overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.line)).opacity(enabled ? 1 : 0.5).contentShape(Rectangle())
    }
}

struct SearchField: View {
    @Binding var text: String
    var prompt: String?
    @FocusState private var focused: Bool
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted)
            TextField(prompt ?? L("Search"), text: $text).textFieldStyle(.plain).focused($focused)
            if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain).foregroundStyle(Color.muted).accessibilityLabel(L("Clear")) }
        }.padding(.horizontal, 10).frame(height: 30).background(Color.raised, in: RoundedRectangle(cornerRadius: 7)).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(focused ? Color.brass : .line))
            .onAppear { DispatchQueue.main.async { focused = false } }
    }
}

private extension Color {
    func mix(with other: Color, by amount: Double) -> Color {
        guard amount > 0, let a = NSColor(self).usingColorSpace(.sRGB), let b = NSColor(other).usingColorSpace(.sRGB), let m = a.blended(withFraction: amount, of: b) else { return self }
        return Color(nsColor: m)
    }
}

/// A page: title, optional actions, scrolling content at one readable width.
struct Page<Actions: View, Content: View>: View {
    let title: String
    @ViewBuilder var actions: Actions
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(alignment: .firstTextBaseline) { Text(title).font(.title(28)).accessibilityAddTraits(.isHeader); Spacer(); actions }
                content
            }.padding(.horizontal, 36).padding(.top, 30).padding(.bottom, 40).frame(maxWidth: 900, alignment: .leading).frame(maxWidth: .infinity)
        }.background(Color.ink)
    }
}

struct Group2<Content: View>: View {
    let title: String
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.headline).foregroundStyle(Color.cream).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 0) { content }.background(Color.panel, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.line))
        }
    }
}

/// One line of a group: a fact on the left, its control or state on the right.
struct Row<Trailing: View>: View {
    var icon: String?
    var banner: Banner?
    var tint = Color.muted
    let title: String
    var detail: String?
    var last = false
    @ViewBuilder var trailing: Trailing
    var body: some View {
        HStack(spacing: 14) {
            if let icon { Image(systemName: icon).font(.system(size: 15, weight: .medium)).foregroundStyle(tint).frame(width: 22) }
            if let banner { BannerIcon(banner: banner, size: 28).frame(width: 22) }
            VStack(alignment: .leading, spacing: 3) {
                Text(title).foregroundStyle(Color.cream)
                if let detail { Text(detail).font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true) }
            }.layoutPriority(1)
            Spacer(minLength: 16); HStack(spacing: 10) { trailing }.fixedSize().layoutPriority(2)   // long languages wrap the text, never the button
        }
        .padding(.horizontal, 16).padding(.vertical, 12).frame(minHeight: 50)
        .overlay(alignment: .bottom) { if !last { Rectangle().fill(Color.line).frame(height: 1).padding(.leading, icon == nil && banner == nil ? 16 : 52) } }
    }
}

// MARK: Banners

extension Banner.Field {
    var color: Color {
        switch self { case .red: Color(hex: 0xB5362A); case .blue: Color(hex: 0x2F639B); case .green: Color(hex: 0x3F7D4F); case .gold: Color(hex: 0xC48F2C); case .purple: Color(hex: 0x744E98); case .teal: Color(hex: 0x2A8283); case .black: Color(hex: 0x3B3431) }
    }
    var name: String { switch self { case .red: L("Red"); case .blue: L("Blue"); case .green: L("Green"); case .gold: L("Gold"); case .purple: L("Purple"); case .teal: L("Teal"); case .black: L("Black") } }
}
extension Banner.Charge { var name: String { switch self { case .chevron: L("Chevron"); case .cross: L("Cross"); case .saltire: L("Saltire"); case .bend: L("Bend"); case .bar: L("Bar"); case .quarters: L("Quarters") } } }

/// Draws a hanging banner. `sway` bends the cloth: nothing at the crossbar, most at the tails.
struct BannerCloth {
    let banner: Banner
    func draw(in c: inout GraphicsContext, _ r: CGRect, sway: Double = 0, border: Bool = true) {
        func map(_ x: Double, _ y: Double) -> CGPoint {   // unit square, y down
            let give = pow(y, 1.6), bend = sin(sway + y * 2.4) * 0.055 * give + sin(sway * 0.6 + x * 3) * 0.012 * give
            return CGPoint(x: r.minX + (x + bend) * r.width, y: r.minY + y * r.height)
        }
        func shape(_ points: [(Double, Double)]) -> Path {
            Path { p in
                for (i, a) in points.enumerated() {
                    let b = points[(i + 1) % points.count]
                    for s in 0..<12 { let t = Double(s) / 12, q = map(a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t); if i == 0 && s == 0 { p.move(to: q) } else { p.addLine(to: q) } }
                }; p.closeSubpath()
            }
        }
        let cream = banner.sign.map { Color(hex: $0) } ?? Color(hex: 0xF1E5CC), color = banner.cloth.map { Color(hex: $0) } ?? banner.field.color
        let cloth = shape([(0, 0), (1, 0), (1, 1), (0.5, 0.78), (0, 1)]); c.fill(cloth, with: .color(border ? cream : color))
        let m = border ? 0.075 : 0.0, field = shape([(m, m * 0.85), (1 - m, m * 0.85), (1 - m, 1 - m * 1.35), (0.5, 0.78 - m * 0.75), (m, 1 - m * 1.35)])
        c.drawLayer { l in
            l.clip(to: field); l.fill(field, with: .color(color)); let ink = GraphicsContext.Shading.color(cream)
            switch banner.charge {
            case .chevron: l.fill(shape([(0, 0.52), (0.5, 0.26), (1, 0.52), (1, 0.70), (0.5, 0.44), (0, 0.70)]), with: ink)
            case .cross: l.fill(shape([(0.41, 0), (0.59, 0), (0.59, 1), (0.41, 1)]), with: ink); l.fill(shape([(0, 0.33), (1, 0.33), (1, 0.47), (0, 0.47)]), with: ink)
            case .saltire: l.fill(shape([(0, 0), (0.16, 0), (1, 0.80), (1, 0.94), (0.84, 0.94), (0, 0.14)]), with: ink); l.fill(shape([(1, 0), (0.84, 0), (0, 0.80), (0, 0.94), (0.16, 0.94), (1, 0.14)]), with: ink)
            case .bend: l.fill(shape([(0, 0), (0.24, 0), (1, 0.72), (1, 0.96), (0, 0.22)]), with: ink)
            case .bar: l.fill(shape([(0, 0.30), (1, 0.30), (1, 0.54), (0, 0.54)]), with: ink)
            case .quarters: l.fill(shape([(0.5, 0), (1, 0), (1, 0.42), (0.5, 0.42)]), with: ink); l.fill(shape([(0, 0.42), (0.5, 0.42), (0.5, 1), (0, 1)]), with: ink)
            }
            if r.width > 60 { for (x, w) in [(0.2, 0.11), (0.52, 0.14), (0.82, 0.11)] {
                let x2 = x + sin(sway) * 0.02
                l.fill(shape([(x2 - w, 0), (x2 + w, 0), (x2 + w, 1), (x2 - w, 1)]), with: .linearGradient(Gradient(colors: [.black.opacity(0), .black.opacity(0.17), .black.opacity(0)]), startPoint: CGPoint(x: r.minX + (x2 - w) * r.width, y: 0), endPoint: CGPoint(x: r.minX + (x2 + w) * r.width, y: 0)))
            } }
        }
    }
}

struct BannerIcon: View {
    let banner: Banner; var size: CGFloat = 22
    var body: some View { Canvas { c, s in BannerCloth(banner: banner).draw(in: &c, CGRect(x: 0, y: 0, width: s.width, height: s.height), border: size > 30) }.frame(width: size * 0.78, height: size).accessibilityHidden(true) }
}

/// The home page's scene: your banner over a marching column at dusk. Drawn here, so nothing comes from the game.
struct DuskScene: View {
    let banner: Banner
    var moves = true
    @Environment(\.accessibilityReduceMotion) private var still
    @Environment(\.controlActiveState) private var window
    var body: some View {
        if !moves { Canvas { c, s in paint(&c, s, 0.8) }.accessibilityHidden(true) } else { moving }
    }
    private var moving: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: still || window == .inactive)) { time in
            Canvas(rendersAsynchronously: true) { c, s in paint(&c, s, still ? 0.8 : time.date.timeIntervalSinceReferenceDate) }
        }.accessibilityHidden(true)
    }

    private func paint(_ c: inout GraphicsContext, _ s: CGSize, _ t: Double) {
        let w = s.width, h = s.height, sun = CGPoint(x: w * 0.84, y: h * 0.62)
        c.fill(Path(CGRect(origin: .zero, size: s)), with: .linearGradient(Gradient(stops: [.init(color: Color(hex: 0x1C1416), location: 0), .init(color: Color(hex: 0x48211F), location: 0.42), .init(color: Color(hex: 0xA5502F), location: 0.66), .init(color: Color(hex: 0xE0954F), location: 0.80)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: h)))
        c.fill(Path(ellipseIn: CGRect(x: sun.x - 210, y: sun.y - 210, width: 420, height: 420)), with: .radialGradient(Gradient(colors: [Color(hex: 0xFFD9A0).opacity(0.55), .clear]), center: sun, startRadius: 8, endRadius: 210))
        c.fill(Path(ellipseIn: CGRect(x: sun.x - 27, y: sun.y - 27, width: 54, height: 54)), with: .color(Color(hex: 0xFFE3B4)))
        func ridge(_ base: Double, _ amp: Double, _ seed: Double, _ x: Double) -> Double { h * (base + amp * (sin(x * 0.0042 + seed) * 0.6 + sin(x * 0.0111 + seed * 2.3) * 0.3 + sin(x * 0.027 + seed * 4.1) * 0.1)) }
        func hill(_ base: Double, _ amp: Double, _ seed: Double, _ color: UInt32) {
            c.fill(Path { p in p.move(to: CGPoint(x: 0, y: h)); for x in stride(from: 0, through: w + 6, by: 6) { p.addLine(to: CGPoint(x: x, y: ridge(base, amp, seed, x))) }; p.addLine(to: CGPoint(x: w, y: h)); p.closeSubpath() }, with: .color(Color(hex: color)))
        }
        hill(0.68, 0.10, 1.2, 0x7A3A2B); hill(0.75, 0.07, 3.1, 0x532721)
        // The column: spears along the near ridge, a banner every few files
        let near = (0.84, 0.05, 5.0)
        for i in 0..<Int(w / 9) {
            let x = Double(i) * 9 + 4, jitter = sin(Double(i) * 12.9898) * 43758.5453, r = jitter - floor(jitter); guard x > w * 0.30 else { continue }
            let foot = ridge(near.0, near.1, near.2, x) + 2, tall = 15 + r * 9
            c.stroke(Path { $0.move(to: CGPoint(x: x, y: foot)); $0.addLine(to: CGPoint(x: x + 0.6, y: foot - tall)) }, with: .color(Color(hex: 0x22110F)), lineWidth: 1.1)
            c.fill(Path(ellipseIn: CGRect(x: x - 2.6, y: foot - 8.5, width: 5.2, height: 9)), with: .color(Color(hex: 0x22110F)))
            if i % 8 == 3, x > w * 0.78 {   // clear of the title
                c.stroke(Path { $0.move(to: CGPoint(x: x, y: foot)); $0.addLine(to: CGPoint(x: x, y: foot - 44)) }, with: .color(Color(hex: 0x22110F)), lineWidth: 1.6)
                BannerCloth(banner: banner).draw(in: &c, CGRect(x: x + 1, y: foot - 43, width: 13, height: 19), sway: t * 1.5 + Double(i), border: false)
            }
        }
        hill(near.0, near.1, near.2, 0x22110F)
        // Your banner
        let bw = min(168, w * 0.19), bh = bw * 1.24, bx = w * 0.055 + 12, by = h * 0.13, pole = bx + bw / 2
        let metal = GraphicsContext.Shading.linearGradient(Gradient(colors: [Color(hex: 0x8A5A24), Color(hex: 0xF0CF8A), Color(hex: 0x8A5A24)]), startPoint: CGPoint(x: pole - 4, y: 0), endPoint: CGPoint(x: pole + 4, y: 0))
        c.fill(Path(roundedRect: CGRect(x: pole - 3.5, y: by - 14, width: 7, height: h), cornerRadius: 3), with: metal)
        c.fill(Path { p in p.move(to: CGPoint(x: pole, y: by - 48)); p.addQuadCurve(to: CGPoint(x: pole + 9, y: by - 22), control: CGPoint(x: pole + 9, y: by - 36)); p.addLine(to: CGPoint(x: pole, y: by - 12)); p.addLine(to: CGPoint(x: pole - 9, y: by - 22)); p.addQuadCurve(to: CGPoint(x: pole, y: by - 48), control: CGPoint(x: pole - 9, y: by - 36)) }, with: metal)
        c.drawLayer { l in l.addFilter(.shadow(color: .black.opacity(0.45), radius: 12, y: 8)); BannerCloth(banner: banner).draw(in: &l, CGRect(x: bx, y: by, width: bw, height: bh), sway: t * 0.9) }
        c.fill(Path(roundedRect: CGRect(x: bx - 12, y: by - 5, width: bw + 24, height: 9), cornerRadius: 4.5), with: .linearGradient(Gradient(colors: [Color(hex: 0xF0CF8A), Color(hex: 0x8A5A24)]), startPoint: CGPoint(x: 0, y: by - 5), endPoint: CGPoint(x: 0, y: by + 4)))
    }
}
