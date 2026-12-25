import SwiftUI
import BannerlordKit
@preconcurrency import Translation

/// Has macOS translate what mods say into the language the game is set to. All of it happens on this Mac.
@MainActor @Observable
final class Translator {
    enum State: Equatable { case idle, asking, working(done: Int, of: Int), failed(String) }
    private(set) var state = State.idle
    private(set) var language: GameLanguage?
    /// Sentences of the mods in use that nobody has translated: id -> English.
    private(set) var open: [String: String] = [:]
    private(set) var openMods = 0
    /// How many texts of each mod the player sees in our translation.
    private(set) var done: [String: Int] = [:]
    /// The game shows our translations, and new mods follow by themselves.
    private(set) var isOn = UserDefaults.standard.bool(forKey: "translateMods") { didSet { UserDefaults.standard.set(isOn, forKey: "translateMods") } }
    /// Somebody pressed Stop, or macOS did not get the language. What is done stays in the game; the rest waits for a click.
    private(set) var isPaused = UserDefaults.standard.bool(forKey: "translationPaused") { didSet { UserDefaults.standard.set(isPaused, forKey: "translationPaused") } }
    /// Set while macOS asks whether it may download the language. MainView shows the question.
    var download: TranslationSession.Configuration?

    @ObservationIgnored private let paths: Paths
    @ObservationIgnored private var work: TranslationWork?
    @ObservationIgnored private var texts = Translations()
    @ObservationIgnored private var names: [String] = []
    /// The language and the mods `work` was made for.
    @ObservationIgnored private var madeFor = ""
    @ObservationIgnored private var looking: Task<Void, Never>?
    @ObservationIgnored private var running: Task<Void, Never>?
    /// Goes up with every start and stop. macOS takes seconds to give up a batch, and its answer must not reach the next run.
    @ObservationIgnored private var run = 0
    /// The game needs the Mac for itself.
    @ObservationIgnored var isBusy: () -> Bool = { false }
    init(_ paths: Paths) { self.paths = paths }

    static var isPossible: Bool { if #available(macOS 26, *) { true } else { false } }
    /// "Turkish", in the language of this app.
    var languageName: String { language.map { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en").localizedString(forIdentifier: $0.code) ?? $0.id } ?? "" }

    private static func key(_ l: GameLanguage?, _ mods: [ModInfo], _ library: Library) -> String { (l?.id ?? "") + "|" + Engine.fingerprint(mods, game: library.gameVersion) }

    /// Looks what there is to do for these mods, when they or the language have changed.
    func look(_ mods: [ModInfo], _ library: Library) {
        guard Self.isPossible else { return }
        let p = paths, l = GameLanguage.current(p), now = Self.key(l, mods, library); guard now != madeFor else { return }
        madeFor = now; looking?.cancel()
        looking = Task {
            let found = await Task.detached { l.map { (TranslationWork.find(mods, official: library.official, $0), Translations.load($0, p)) } }.value
            guard !Task.isCancelled else { return }
            if l != language { halt(); texts = found?.1 ?? Translations() }      // a run in the same language goes on, and has newer texts than the disk
            language = l; work = found?.0; names = mods.map(\.name); count(); start()
        }
    }
    private func count() {
        open = work?.missing.filter { !texts.has($0.key, $0.value) } ?? [:]
        var mods: Set<String> = []; done = [:]
        for (id, mod) in work?.origin ?? [:] { if open[id] != nil { mods.insert(mod) }; if texts.texts[id] != nil { done[mod, default: 0] += 1 } }
        openMods = mods.count
    }

    /// For the game: the folder with the translations these mods need.
    func export(_ mods: [ModInfo], _ library: Library) -> URL? {
        guard isOn, Self.isPossible, let l = GameLanguage.current(paths) else { return nil }
        if let work, work.language == l, language == l, madeFor == Self.key(l, mods, library), names.sorted() == mods.map(\.name).sorted() { return try? texts.export(work.missing, l, paths) }
        return try? Translations.load(l, paths).export(TranslationWork.find(mods, official: library.official, l).missing, l, paths)
    }

    // MARK: Working

    /// A click on Translate or Try again.
    func resume() { isOn = true; isPaused = false; state = .idle; start() }
    func pause() { isPaused = true; halt() }
    func turn(on: Bool) { if on { resume() } else { isOn = false; isPaused = false; halt() } }
    private func halt() { run += 1; running?.cancel(); running = nil; download = nil; state = .idle }

    private func start() {
        guard #available(macOS 26, *), isOn, !isPaused, running == nil, download == nil, let work, !open.isEmpty else { return }
        run += 1; let mine = run; state = .working(done: 0, of: open.count)
        running = Task {
            let english = Locale.Language(identifier: "en"), target = Locale.Language(identifier: work.language.code)
            // macOS has two translators. The better one is not on every Mac, and has to be asked for by name.
            var good = false, there = LanguageAvailability.Status.unsupported
            if #available(macOS 26.4, *) { there = await LanguageAvailability(preferredStrategy: .highFidelity).status(from: english, to: target); good = there != .unsupported }
            if !good { there = await LanguageAvailability().status(from: english, to: target) }
            guard mine == run else { return }
            @MainActor func fail(_ why: String) { running = nil; isPaused = true; state = .failed(why) }
            switch there {
            case .installed: break
            case .supported:
                running = nil; state = .asking; if #available(macOS 26.4, *), good { download = .init(source: english, target: target, preferredStrategy: .highFidelity) } else { download = .init(source: english, target: target) }; return
            default: fail(L("macOS cannot translate into this language.")); return
            }
            func session(_ from: Locale.Language, _ to: Locale.Language) -> TranslationSession { if #available(macOS 26.4, *), good { .init(installedSource: from, target: to, preferredStrategy: .highFidelity) } else { .init(installedSource: from, target: to) } }
            do {
                try await translate(work, session(english, target), session(target, english), mine); guard mine == run else { return }
                running = nil; state = .idle; start()      // mods that were turned on meanwhile
            } catch { if mine == run { fail(error.localizedDescription) } }
        }
    }
    /// macOS has the language now, or somebody did not want it.
    func downloaded(_ ok: Bool) {
        guard download != nil else { return }; download = nil
        if ok { state = .idle; start() } else { isPaused = true; state = .failed(L("macOS does not have the language yet. You can also add it in System Settings, under Language & Region, Translation Languages.")) }
    }

    @available(macOS 26, *)
    private func translate(_ work: TranslationWork, _ there: TranslationSession, _ back: TranslationSession, _ mine: Int) async throws {
        let interpreter = Interpreter(work.language, official: work.official, names: names), all = open.sorted { $0.key < $1.key }, total = all.count
        func some(_ part: [String: String]) async throws -> (texts: [String: String], skipped: [String]) {
            try await interpreter.translate(part, ask: { try await Self.ask(there, $0) }, back: { try await Self.ask(back, $0.map { .init(text: $0, braces: false) }) })
        }
        for from in stride(from: 0, to: total, by: 24) {
            while isBusy() { try await Task.sleep(for: .seconds(5)) }
            let part = Dictionary(uniqueKeysWithValues: all[from..<min(from + 24, total)].map { ($0.key, $0.value) }); var r: (texts: [String: String], skipped: [String])
            do { r = try await some(part) } catch {
                // Perhaps it was only one of them. If all fail, it is macOS.
                r = ([:], []); var failed = 0
                for (id, text) in part { guard mine == run else { return }; if let one = try? await some([id: text]) { r.texts.merge(one.texts) { $1 }; r.skipped += one.skipped } else { r.skipped.append(id); failed += 1 } }
                if failed == part.count { throw error }
            }
            guard mine == run else { return }
            for (id, t) in r.texts { texts.texts[id] = .init(english: part[id]!, text: t) }; for id in r.skipped { texts.skipped[id] = part[id]!; texts.texts[id] = nil }
            try texts.save(work.language, paths); count(); state = .working(done: min(from + 24, total), of: total)
        }
    }
    @available(macOS 26, *)
    private static func ask(_ session: TranslationSession, _ phrases: [Interpreter.Phrase]) async throws -> [String?] {
        var out = [String?](repeating: nil, count: phrases.count), requests: [TranslationSession.Request] = []
        for (i, p) in phrases.enumerated() where p.text.contains(where: \.isLetter) {
            if !p.braces || Interpreter.kept(p.text).isEmpty { requests.append(.init(sourceText: p.text, clientIdentifier: "\(i)")) }
            else if #available(macOS 26.4, *) { requests.append(.init(sourceText: marked(p.text), clientIdentifier: "\(i)")) }      // before that, names in braces cannot be marked; they are numbered on the second try
        }
        guard !requests.isEmpty else { return out }
        for a in try await session.translations(from: requests) { if let i = a.clientIdentifier.flatMap(Int.init) { out[i] = a.targetText } }
        return out
    }
    @available(macOS 26.4, *)
    private static func marked(_ s: String) -> AttributedString {
        var a = AttributedString(s)
        for r in Interpreter.kept(s) { if let from = AttributedString.Index(r.lowerBound, within: a), let to = AttributedString.Index(r.upperBound, within: a) { a[from..<to].translation.skipsTranslation = true } }
        return a
    }
}

/// On the Mods page, while there is something to translate.
struct TranslationCard: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let t = model.translator
        if model.usesFastEngine { content(t) }      // the standard one cannot show them
    }
    @ViewBuilder private func content(_ t: Translator) -> some View {
        switch t.state {
        case .idle where (!t.isOn || t.isPaused) && !t.open.isEmpty:
            card("character.bubble", L("Mods not fully in %1$@: %2$lld", t.languageName, t.openMods), L("Your Mac can translate them, without the internet and for free. Neither the mods nor your saves are changed. Texts: %lld", t.open.count)) { Button(L("Translate")) { t.resume() }.buttonStyle(.borderedProminent) }
        case let .working(done, total):
            card("character.bubble", L("Translating your mods into %@", t.languageName), L("Texts done: %1$lld of %2$lld. You can play in the meantime; it goes on afterwards.", done, total)) { ProgressView(value: Double(done), total: Double(max(total, 1))).frame(width: 90).tint(.brass); Button(L("Stop")) { t.pause() } }
        case .asking: card("character.bubble", L("macOS needs the language first"), L("Allow the download in the window that opens.")) { ProgressView().controlSize(.small) }
        case let .failed(why): card("exclamationmark.triangle.fill", L("The mods could not be translated"), why) { Button(L("Try again")) { t.resume() }; Button(L("Dismiss")) { t.pause() } }
        default: EmptyView()
        }
    }
    private func card(_ icon: String, _ title: String, _ detail: String, @ViewBuilder _ buttons: () -> some View) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).foregroundStyle(Color.brass).font(.title2).frame(width: 28)
            VStack(alignment: .leading, spacing: 3) { Text(title).font(.headline); Text(detail).font(.callout).foregroundStyle(Color.muted).fixedSize(horizontal: false, vertical: true) }
            Spacer(minLength: 8); HStack(spacing: 10, content: buttons).fixedSize()
        }.padding(14).background(Color.raised, in: RoundedRectangle(cornerRadius: 10)).overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.line)).padding(.horizontal, 24).padding(.bottom, 14)
    }
}
