import Foundation
import NaturalLanguage

/// Gets a mod's sentences through a translator that knows nothing of the game, and brings them back whole.
///
/// Texts carry names in braces that the game fills in, `{?PLAYER.GENDER}her{?}his{\?}` choices and line breaks. One damaged brace shows
/// up as rubbish on the player's screen, so every answer is checked, asked for a second time in another form, and thrown away if it
/// still is not right. The sentence then stays English.
public struct Interpreter: Sendable {
    /// What the translator is asked: one line without a break. `braces`: the text still has its names in braces, which the
    /// translator should leave alone. They help it with the grammar. Otherwise they are numbered: ⟦0⟧.
    public struct Phrase: Sendable, Equatable { public var text: String, braces: Bool; public init(text: String, braces: Bool) { self.text = text; self.braces = braces } }
    /// Answers in the same order; nil where there is none.
    public typealias Ask = ([Phrase]) async throws -> [String?]

    let language: GameLanguage, official: [String: String], names: [String], terms: [String: String], locale: Locale
    /// `names`: what the mods are called. A term inside a name is part of the name.
    public init(_ language: GameLanguage, official: [String: String], names: [String] = []) {
        self.language = language; self.official = official; self.names = names.filter { $0.contains(" ") }.map { $0.hasSuffix("s") ? String($0.dropLast()) : $0 }; terms = Self.terms[language.code] ?? [:]; locale = Locale(identifier: language.code)
    }

    /// `english` and the answers are by id. `back` turns answers into English again: without a sentence around it a word is easily
    /// taken for another one, and that shows on the way back.
    public func translate(_ english: [String: String], isolation: isolated (any Actor)? = #isolation, ask: Ask, back: ([String]) async throws -> [String?]) async throws -> (texts: [String: String], skipped: [String]) {
        var recipes: [String: Recipe] = [:], skipped: [String] = [], lines: Set<String> = []
        for (id, text) in english { if let r = Recipe(text) { recipes[id] = r; lines.formUnion(r.lines) } else { skipped.append(id) } }
        var done: [String: String] = [:], open: [String] = []
        for l in lines.sorted() { if let known = known(l) { done[l] = known } else { open.append(l) } }
        for braces in [true, false] where !open.isEmpty {
            let masks = open.map { Mask($0, braces: braces) { useTerms($0) } }, answers = try await ask(masks.map(\.phrase))
            var again: [String] = []
            for (i, l) in open.enumerated() { if i < answers.count, let a = answers[i], let whole = masks[i].undo(a) { done[l] = polish(whole, like: l) } else { again.append(l) } }
            open = again
        }
        let short = done.keys.filter { known($0) == nil && Self.isShort($0) }.sorted(), english = try await back(short.map { done[$0]! })
        for (i, l) in short.enumerated() where i >= english.count || english[i].map({ Self.distance(l, $0) }) ?? 9 > Self.farthest || Self.isHalf(done[l]!, of: l) { done[l] = nil }
        var texts: [String: String] = [:]
        for (id, r) in recipes { if let t = r.build(done) { texts[id] = t } else { skipped.append(id) } }
        return (texts, skipped.sorted())
    }

    /// One or two words. Longer texts explain themselves.
    static func isShort(_ line: String) -> Bool { line.split(separator: " ").count <= 2 && Mask.spans(line).isEmpty }
    /// "yeğen-in-law": gave up in the middle.
    static func isHalf(_ answer: String, of line: String) -> Bool {
        let a = answer.lowercased().split { !$0.isLetter }, b = line.lowercased().split { !$0.isLetter }
        return a != b && zip(b, b.dropFirst()).contains { x, y in zip(a, a.dropFirst()).contains { $0 == x && $1 == y } }
    }
    /// How far apart two English texts are in meaning: 0 for the same, about 1 for something else. Of 95 short texts from real mods,
    /// the right translations were nearly all below this and the wrong ones above it.
    static let farthest = 0.72
    static func distance(_ a: String, _ b: String) -> Double {
        let a = a.lowercased(), b = b.lowercased().trimmingCharacters(in: .whitespaces); if a == b { return 0 }
        if let e = NLEmbedding.sentenceEmbedding(for: .english) { return e.distance(between: a, and: b) }
        let x = Set(a.split { !$0.isLetter }), y = Set(b.split { !$0.isLetter }); return 1 - Double(x.intersection(y).count) / Double(max(1, max(x.count, y.count)))
    }

    /// The game has this very text itself.
    private func known(_ line: String) -> String? {
        guard line.contains(where: \.isLetter), Mask.spans(line).reduce(line, { $0.replacingOccurrences(of: $1, with: "") }).contains(where: \.isLetter) else { return line }
        if let t = terms[line.lowercased()] { return polish(t, like: line) }      // alone as in a sentence
        if let t = official[line.lowercased()] { return polish(t, like: line) }
        if line.hasSuffix(":"), let t = official[line.dropLast().lowercased()] { return polish(t, like: line) + ":" }
        return nil
    }

    /// The parts of a text that must come back as they are.
    public static func kept(_ s: String) -> [Range<String.Index>] { s.matches(of: Mask.pattern).map(\.range) }

    // MARK: Taking a text apart

    /// The lines of a text, and how to put it together again.
    struct Recipe {
        private var variants: [[(before: String, line: String, after: String)]] = [], condition: String?
        var lines: Set<String> { Set(variants.joined().map(\.line).filter { !$0.isEmpty }) }

        /// Nil for texts with more than one choice in them: too much to keep apart.
        init?(_ text: String) {
            let text = text.replacing(#/\{@[^{}]*\}[^{}]*\{\\@\}/#, with: "")        // the plural of a noun, which the translator cannot know
            let choice = #/\{\?([^{}]+)\}((?:(?!\{\?).)*?)(?:\{\?\}((?:(?!\{\?).)*?))?\{\\\?\}/#.dotMatchesNewlines()
            let all = text.matches(of: choice)
            if let first = all.first {
                guard all.allSatisfy({ $0.1 == first.1 }) else { return nil }
                condition = String(first.1); variants = [Self.split(text.replacing(choice) { $0.2 }), Self.split(text.replacing(choice) { $0.3 ?? "" })]
            } else { variants = [Self.split(text)] }
            if variants.joined().contains(where: { l in ["{?", "{\\?", "{:"].contains(where: l.line.contains) }) { return nil }
        }
        private static func split(_ text: String) -> [(before: String, line: String, after: String)] {
            var out: [(before: String, line: String, after: String)] = [], rest = text[...]
            func add(_ s: Substring, _ end: Substring) {
                let a = s.prefix { $0.isWhitespace }, b = String(s.dropFirst(a.count).reversed().prefix { $0.isWhitespace }.reversed()), line = s.dropFirst(a.count).dropLast(b.count)
                out.append((String(a), String(line), b + end))
            }
            let end = #/\r?\n|\{newline\}|\{NL\}|\\n/#.matchingSemantics(.unicodeScalar)
            while let m = rest.firstMatch(of: end) { add(rest[..<m.range.lowerBound], rest[m.range]); rest = rest[m.range.upperBound...] }
            add(rest, ""); return out
        }
        func build(_ done: [String: String]) -> String? {
            var out: [String] = []
            for v in variants { var s = ""; for p in v { if p.line.isEmpty { s += p.before + p.after } else if let t = done[p.line] { s += p.before + t + p.after } else { return nil } }; out.append(s) }
            guard let condition else { return out[0] }; return out[0] == out[1] ? out[0] : "{?\(condition)}\(out[0]){?}\(out[1]){\\?}"
        }
    }

    // MARK: One line

    struct Mask {
        let phrase: Phrase; private let kept: [String], length: Int, isList: Bool
        /// Names in braces, markup, short tags such as [HoK], what a face does in a dialogue ([if:convo_shocked]), and addresses.
        static let pattern = #/\{[^{}]*\}|<[^<>]*>|\[(?:if|ib|rf|rb):[^\[\]]*\]|\[[A-Za-z][A-Za-z0-9]{0,5}\]|https?:\/\/\S+/#
        static func spans(_ s: String) -> [String] { s.matches(of: pattern).map { String($0.0) } }

        init(_ line: String, braces: Bool, terms: (Substring) -> String) {
            var out = "", kept: [String] = [], at = line.startIndex
            for m in line.matches(of: Self.pattern) { out += terms(line[at..<m.range.lowerBound]) + (braces ? String(m.0) : "⟦\(kept.count)⟧"); kept.append(String(m.0)); at = m.range.upperBound }
            phrase = Phrase(text: out + terms(line[at...]), braces: braces); self.kept = kept; length = line.count; isList = line.hasPrefix("-")
        }
        /// The answer with everything in its place, or nil when something is missing, doubled or changed.
        func undo(_ answer: String) -> String? {
            let answer = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            guard answer.contains(where: \.isLetter), !answer.contains("\n"), isList || !answer.hasPrefix("-"), answer.count < length * 4 + 24 else { return nil }
            if phrase.braces { return Self.spans(answer).sorted() == kept.sorted() && !answer.replacing(Self.pattern, with: "").contains(where: { "{}⟦⟧".contains($0) }) ? answer : nil }
            var out = answer
            for (i, k) in kept.enumerated() { guard out.ranges(of: "⟦\(i)⟧").count == 1 else { return nil }; out = out.replacingOccurrences(of: "⟦\(i)⟧", with: k) }
            return out.contains("⟦") || out.contains("⟧") ? nil : out
        }
    }

    /// Puts the game's own word for a term into the English sentence. The translator then keeps it and inflects it:
    /// "Your birlik has no food left" -> "Birliğinizde yiyecek kalmadı". Left to itself it takes a party for a celebration.
    func useTerms(_ part: Substring) -> String {
        let s = String(part), named = names.flatMap { s.ranges(of: $0) }
        return s.replacing(#/\b[A-Za-z]+\b/#) { m in
            let word = String(m.0); guard let term = terms[word.lowercased()] ?? Self.plain[word.lowercased()], !named.contains(where: { $0.overlaps(m.range) }) else { return word }
            // "garrison your troops", "she recruits prisoners": verbs
            let next = s[m.range.upperBound...].prefixMatch(of: #/\s+([A-Za-z]+)/#).map { $0.1.lowercased() } ?? ""
            if ["garrison", "recruits", "influence"].contains(word.lowercased()), ["a", "an", "the", "your", "their", "his", "her", "its", "my", "our", "this", "that", "these", "those", "how", "him", "them", "it", "me", "you", "prisoners", "troops", "units", "soldiers", "new"].contains(next) { return word }
            if s[..<m.range.lowerBound].lowercased().hasSuffix("third ") { return word }
            return word.first!.isUppercase ? term.prefix(1).uppercased(with: locale) + term.dropFirst() : term
        }
    }

    private func polish(_ s: String, like english: String) -> String {
        var t = s
        let words = english.replacing(Mask.pattern, with: "")
        if words.count(where: \.isLetter) > 2, words == words.uppercased() {      // but not what is in the braces
            var out = "", at = t.startIndex; for m in t.matches(of: Mask.pattern) { out += t[at..<m.range.lowerBound].uppercased(with: locale) + m.0; at = m.range.upperBound }; t = out + t[at...].uppercased(with: locale)
        }
        if let last = english.last, !".!?…".contains(last), let end = t.last, ".。".contains(end), !t.hasSuffix("..") { t.removeLast() }
        if let a = english.first, let b = t.first, a.isLetter, b.isLetter {
            if a.isUppercase, b.isLowercase { t = t.prefix(1).uppercased(with: locale) + t.dropFirst() }
            else if a.isLowercase, b.isUppercase, language.code != "de", t.dropFirst().first?.isUppercase != true { t = t.prefix(1).lowercased(with: locale) + t.dropFirst() }
        }
        if ["ja", "zh-Hans", "zh-Hant"].contains(language.code) { t = t.replacing(#/([\u{3040}-\u{30FF}\u{3400}-\u{9FFF}]) +(?=[\u{3040}-\u{30FF}\u{3400}-\u{9FFF}])/#) { String($0.1) } }
        if language.code == "tr" { t = Self.turkishEndings(t) }
        return t
    }
    /// The game picks the right ending for a name it fills in, if it is told which case is meant: {TOWN}'{.den} becomes Batanya'dan or
    /// Sibir'den. The translator had to guess.
    static func turkishEndings(_ s: String) -> String {
        let cases: [(Regex<(Substring, Substring)>, String)] = [(#/(\})['’]n?[ıiuü]n(?!\p{L})/#, "nin"), (#/(\})['’][dt][ae]n(?!\p{L})/#, "den"), (#/(\})['’][dt][ae](?=ki|\P{L}|$)/#, "de"), (#/(\})['’][yn]?[ae](?!\p{L})/#, "e"), (#/(\})['’][yn]?[ıiuü](?!\p{L})/#, "i")]
        let s = s.replacing(#/([Bb]irli)k(?=[ieİE])/#) { "\($0.1)ğ" }      // the term's last letter softens, which the translator sometimes forgets
        return cases.reduce(s) { t, c in t.replacing(c.0) { "\($0.1)'{.\(c.1)}" } }
    }

    /// Words mods use in a sense the translator does not think of: "Disabled prisoner recruitment" became one for disabled prisoners in
    /// Japanese, "Vanilla training" is about ice cream in most languages, and friendly troops are kind ones.
    static let plain = ["disable": "turn off", "disables": "turns off", "disabled": "turned off", "disabling": "turning off", "enable": "turn on", "enables": "turns on", "enabled": "turned on", "enabling": "turning on", "vanilla": "standard", "friendly": "allied", "leech": "drain"]

    /// The game's own words for what the translator gets wrong. Found by comparing the game's English with its other languages, and
    /// only kept where a test showed that the word was wrong without this and right with it.
    static let terms: [String: [String: String]] = [
        "tr": ["party": "birlik", "parties": "birlikler", "fief": "tımar", "fiefs": "tımarlar", "garrison": "garnizon", "perk": "getiri", "perks": "getiriler", "influence": "nüfuz", "denars": "dinar", "companions": "yoldaşlar", "recruits": "acemi askerler", "troops": "askerler", "tier": "kademe", "settlement": "yerleşke", "settlements": "yerleşkeler", "caravan": "kervan", "caravans": "kervanlar"],
        "de": ["party": "Trupp", "parties": "Trupps", "garrison": "Garnison", "renown": "Ansehen", "denars": "Denar", "companion": "Gefährte", "companions": "Gefährten", "troops": "Truppen", "governor": "Statthalter", "tier": "Rang"],
        "fr": ["party": "groupe", "parties": "groupes", "perk": "atout", "perks": "atouts", "denars": "deniers", "settlement": "colonie"],
        "it": ["party": "gruppo", "parties": "gruppi", "perk": "beneficio", "perks": "benefici", "renown": "prestigio", "tier": "grado"],
        "es": ["party": "grupo", "parties": "grupos", "companion": "acompañante", "companions": "acompañantes", "governor": "administrador", "tier": "categoría"],
        "pt": ["party": "grupo", "parties": "grupos", "denars": "denários", "tier": "categoria", "settlement": "povoamento"],
        "pl": ["party": "grupa", "parties": "grupy", "fief": "lenno", "fiefs": "lenna", "garrison": "garnizon", "perk": "talent", "perks": "talenty", "governor": "zarządca", "tier": "ranga", "settlement": "osiedle"],
        "ru": ["party": "отряд", "parties": "отряды", "fief": "владение", "fiefs": "владения", "garrison": "гарнизон", "perk": "умение", "perks": "умения", "renown": "известность", "companion": "спутник", "recruits": "новобранцы", "governor": "наместник", "tier": "класс"],
        "ja": ["party": "部隊", "parties": "部隊", "garrison": "駐屯地", "perk": "パーク", "perks": "パーク", "influence": "影響力", "renown": "名声", "denars": "デナール", "companion": "仲間", "recruits": "新兵", "troops": "兵士", "governor": "統治者"],
        "ko": ["party": "부대", "parties": "부대", "fief": "봉지", "fiefs": "봉지", "garrison": "주둔군", "perk": "특성", "perks": "특성", "denars": "데나르", "companion": "동료", "companions": "동료", "recruits": "신병", "troops": "병사", "governor": "총독", "tier": "등급"],
        "zh-Hans": ["party": "部队", "parties": "部队", "garrison": "驻军", "perk": "特长", "perks": "特长", "influence": "影响力", "renown": "声望", "companion": "同伴", "companions": "同伴", "recruits": "新兵", "troops": "士兵", "governor": "总督", "tier": "等级"],
        "zh-Hant": ["party": "部隊", "parties": "部隊", "fief": "領地", "fiefs": "領地", "garrison": "駐軍", "perk": "專精", "perks": "專精", "renown": "聲望", "companion": "同伴", "companions": "同伴", "recruits": "新兵", "troops": "士兵", "governor": "總督", "tier": "等級"],
    ]
}
