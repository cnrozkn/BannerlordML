import Foundation

/// A language the game can be played in, as its own files describe it.
public struct GameLanguage: Hashable, Sendable {
    /// The game's name for it, such as "Türkçe". Also what BannerlordConfig.txt says.
    public var id: String
    /// For macOS: "tr", "pt", "zh-Hans".
    public var code: String

    /// The language the game is set to. Nil for English, which is what mods are written in.
    public static func current(_ paths: Paths) -> GameLanguage? {
        guard let config = try? String(decoding: Data(contentsOf: paths.gameConfig), as: UTF8.self),
              let id = config.trimmingPrefix("\u{FEFF}").split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("Language=") })?.dropFirst(9).trimmingCharacters(in: .whitespaces), !id.isEmpty, id != "English" else { return nil }
        for file in TextFiles.languageData(in: paths.modules.appending(path: "Native")) where file.id == id { return GameLanguage(id: id, code: code(iso: file.iso)) }
        return nil
    }
    /// "tr,tur,tr-tr" -> "tr". Chinese needs its script: the game says zh-cn or zh-tw.
    static func code(iso: String) -> String {
        let all = iso.lowercased().split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        if all.contains(where: { $0.hasPrefix("zh") || $0 == "chi" || $0 == "zho" }) { return all.contains { $0.contains("tw") || $0.contains("hant") || $0.contains("hk") || $0 == "zht" } ? "zh-Hant" : "zh-Hans" }
        return all.first { $0.count == 2 } ?? all.first ?? "en"
    }
}

/// The game's language files: `ModuleData/Languages/<folder>/language_data.xml` names a language and the files that belong to it.
enum TextFiles {
    static func languageData(in module: URL) -> [(id: String, iso: String, files: [URL])] {
        let root = module.appending(path: "ModuleData/Languages"), fm = FileManager.default
        let folders = [root] + ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []).filter(\.hasDirectoryPath)
        return folders.compactMap { f in
            guard let data = try? Data(contentsOf: f.appending(path: "language_data.xml")) else { return nil }
            var id = "", iso = "", files: [URL] = []
            read(data) { name, a in
                if name == "LanguageData" { id = a["id"] ?? ""; iso = a["supported_iso"] ?? "" }
                if name == "LanguageFile", let p = a["xml_path"] { files.append(root.appending(path: p)) }
            }
            return id.isEmpty ? nil : (id, iso, files)
        }
    }
    /// id -> text of everything a module says in this language.
    static func strings(in module: URL, language: String) -> [String: String] {
        languageData(in: module).filter { $0.id == language }.flatMap(\.files).reduce(into: [:]) { $0.merge(strings(in: $1)) { $1 } }
    }
    static func strings(in file: URL) -> [String: String] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        var all: [String: String] = [:]; read(data) { name, a in if name == "string", let id = a["id"], let text = a["text"] { all[id] = text } }; return all
    }

    /// The same file in UTF-8 and without its first line, which often names an encoding the file is not in, the game's own too.
    /// The game goes by the first bytes instead.
    static func plain(_ d: Data) -> Data {
        var s = d.starts(with: [0xFF, 0xFE]) ? String(data: d.dropFirst(2), encoding: .utf16LittleEndian) ?? "" : d.starts(with: [0xFE, 0xFF]) ? String(data: d.dropFirst(2), encoding: .utf16BigEndian) ?? "" : String(decoding: d.starts(with: [0xEF, 0xBB, 0xBF]) ? d.dropFirst(3) : d, as: UTF8.self)
        if s.hasPrefix("<?xml"), let end = s.range(of: "?>") { s.removeSubrange(..<end.upperBound) }
        return Data(s.utf8)
    }

    /// Every element with its attributes, in order. What comes before a mistake in the file still counts.
    static func read(_ data: Data, text: ((String) -> Void)? = nil, element: @escaping (String, [String: String]) -> Void) {
        final class Reader: NSObject, XMLParserDelegate {
            let element: (String, [String: String]) -> Void, text: ((String) -> Void)?; var buffer = ""
            init(_ e: @escaping (String, [String: String]) -> Void, _ t: ((String) -> Void)?) { element = e; text = t }
            func parser(_ p: XMLParser, didStartElement n: String, namespaceURI: String?, qualifiedName: String?, attributes a: [String: String]) { flush(); element(n, a) }
            func parser(_ p: XMLParser, foundCharacters s: String) { if text != nil { buffer += s } }
            func parser(_ p: XMLParser, didEndElement n: String, namespaceURI: String?, qualifiedName: String?) { flush() }
            func flush() { if !buffer.isEmpty { text?(buffer); buffer = "" } }
        }
        let r = Reader(element, text), p = XMLParser(data: plain(data)); p.delegate = r; p.parse()
    }
}

/// The sentences of a mod. The game writes them "{=id}English text" and looks the id up in the player's language.
public enum ModTexts {
    /// id -> English, from the mod's programs and its XML files. Without what things are called there, swords and soldiers above all:
    /// a translator that sees "Seasoned Wolf" alone makes a spiced one of it.
    public static func english(of mod: ModInfo) -> [String: String] {
        var all: [String: String] = [:]
        func add(_ s: String) {
            guard s.hasPrefix("{="), let end = s.firstIndex(of: "}") else { return }
            let id = String(s[s.index(s.startIndex, offsetBy: 2)..<end]), text = String(s[s.index(after: end)...])
            if !id.isEmpty, id != "!", id != "*", all[id] == nil, text.contains(where: \.isLetter) { all[id] = text }
        }
        for file in files(in: mod.folder.appending(path: "bin/Win64_Shipping_Client"), ending: "dll") where !isShared(file.lastPathComponent) {
            if let d = try? Data(contentsOf: file, options: .mappedIfSafe) { constants(in: d).forEach(add) }
        }
        for file in files(in: mod.folder, ending: "xml") where !file.path.contains("/Languages/") {
            if let d = try? Data(contentsOf: file) { TextFiles.read(d, text: add) { _, a in for (key, value) in a where key.lowercased() != "name" { add(value) } } }
        }
        return all
    }
    /// Libraries many mods bring along. What they say is their author's business, and it is the same in every mod.
    static func isShared(_ dll: String) -> Bool { ["0harmony", "monomod", "mono.cecil", "system.", "microsoft.", "newtonsoft", "serilog", "butr.", "taleworlds.", "mcmv"].contains { dll.lowercased().hasPrefix($0) } }
    private static func files(in folder: URL, ending: String) -> [URL] {
        (FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []).filter { $0.pathExtension.lowercased() == ending }.sorted { $0.path < $1.path }
    }

    /// The texts in a .NET program: its constants, the "#US" part of the metadata (ECMA-335, II.24.2.4), and those in attributes, which
    /// is where mods write the names of their settings: [SettingPropertyBool("{=id}Heal the horse too")]. Attributes are in "#Blob".
    static func constants(in d: Data) -> [String] {
        let b = [UInt8](d)
        func n(_ at: Int, _ bytes: Int) -> Int? { guard at >= 0, at + bytes <= b.count else { return nil }; return (0..<bytes).reduce(0) { $0 | Int(b[at + $1]) << (8 * $1) } }
        guard b.count > 0x40, b[0] == 0x4D, b[1] == 0x5A, let pe = n(0x3C, 4), let sections = n(pe + 6, 2), let optional = n(pe + 20, 2), let magic = n(pe + 24, 2) else { return [] }
        func offset(_ rva: Int) -> Int? {
            for i in 0..<sections { let s = pe + 24 + optional + 40 * i; if let size = n(s + 8, 4), let start = n(s + 12, 4), let raw = n(s + 16, 4), let at = n(s + 20, 4), rva >= start, rva < start + max(size, raw) { return rva - start + at } }
            return nil
        }
        guard let cli = n(pe + 24 + (magic == 0x10B ? 208 : 224), 4), cli > 0, let header = offset(cli), let rva = n(header + 8, 4), let meta = offset(rva), n(meta, 4) == 0x424A5342,
              let version = n(meta + 12, 4), let count = n(meta + 18 + version, 2) else { return [] }
        var at = meta + 20 + version, out: [String] = []
        for _ in 0..<count {
            guard let start = n(at, 4), let size = n(at + 4, 4), let end = b[min(at + 8, b.count)...].firstIndex(of: 0) else { return out }
            let name = String(decoding: b[(at + 8)..<end], as: UTF8.self); at += 8 + ((end - at - 8) / 4 + 1) * 4
            if name == "#Blob" { out += attributeTexts(b[min(meta + start, b.count)..<min(meta + start + size, b.count)]) }
            guard name == "#US" else { continue }
            var p = meta + start + 1; let stop = min(meta + start + size, b.count)
            while p < stop {
                var length = Int(b[p]); p += 1
                if length & 0xC0 == 0x80, p < stop { length = (length & 0x3F) << 8 | Int(b[p]); p += 1 }
                else if length & 0xC0 == 0xC0, p + 2 < stop { length = (length & 0x1F) << 24 | Int(b[p]) << 16 | Int(b[p + 1]) << 8 | Int(b[p + 2]); p += 3 }
                guard length > 0, p + length <= stop else { continue }
                if length > 1 { out.append(String(decoding: stride(from: p, to: p + length - 1, by: 2).map { UInt16(b[$0]) | UInt16(b[$0 + 1]) << 8 }, as: UTF16.self)) }
                p += length
            }
        }
        return out
    }
    /// Texts that start with an id, each with its length in front of it, in UTF-8 (II.23.3).
    private static func attributeTexts(_ b: ArraySlice<UInt8>) -> [String] {
        var out: [String] = [], at = b.startIndex
        while let brace = b[at...].firstIndex(of: 0x7B) {
            at = brace + 1; guard at < b.endIndex, b[at] == 0x3D, brace > b.startIndex else { continue }
            let one = Int(b[brace - 1]), two = brace - 2 >= b.startIndex && b[brace - 2] & 0xC0 == 0x80 ? Int(b[brace - 2] & 0x3F) << 8 | one : 0
            for length in [two >= 0x80 ? two : 0, one < 0x80 ? one : 0] where length > 4 && brace + length <= b.endIndex {
                if let s = String(validatingUTF8: b[brace..<(brace + length)].map { CChar(bitPattern: $0) } + [0]), s.utf8.count == length, s.contains("}"), !s.unicodeScalars.contains(where: { $0.value < 9 }) { out.append(s); at = brace + length; break }
            }
        }
        return out
    }
}

/// What the app has translated, for one language. Kept outside the mods and the game.
public struct Translations: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var english: String, text: String
        /// Made by earlier rules. Good enough to play with until it is done again.
        var isOld: Bool?
        public init(english: String, text: String) { self.english = english; self.text = text }
    }
    /// Goes up when Interpreter learns something that makes it worth doing all texts again.
    static let rules = 1
    var rules = Translations.rules
    /// By the text's id: mods that share one share its translation.
    public var texts: [String: Entry] = [:]
    /// Sentences macOS could not translate without breaking them. They stay English until the mod changes them.
    public var skipped: [String: String] = [:]
    public init() {}

    static func folder(_ p: Paths) -> URL { p.home.appending(path: "translations") }
    static func file(_ l: GameLanguage, _ p: Paths) -> URL { folder(p).appending(path: "\(l.code).json") }
    public static func load(_ l: GameLanguage, _ p: Paths) -> Translations {
        guard var t = (try? Data(contentsOf: file(l, p))).flatMap({ try? JSONDecoder().decode(Translations.self, from: $0) }) else { return Translations() }
        if t.rules != rules { t.rules = rules; t.skipped = [:]; for id in t.texts.keys { t.texts[id]!.isOld = true } }
        return t
    }
    public func save(_ l: GameLanguage, _ p: Paths) throws { try FileManager.default.createDirectory(at: Self.folder(p), withIntermediateDirectories: true); try JSONEncoder().encode(self).write(to: Self.file(l, p), options: .atomic) }

    public func has(_ id: String, _ english: String) -> Bool { texts[id].map { $0.english == english && $0.isOld != true } ?? false || skipped[id] == english }

    /// Writes them the way a mod would bring them, and returns the folder for the game. Only what the mods in use say, and only
    /// where the sentence is still the one that was translated.
    public func export(_ wanted: [String: String], _ l: GameLanguage, _ p: Paths) throws -> URL? {
        let module = Self.folder(p).appending(path: "game"), languages = module.appending(path: "ModuleData/Languages/\(l.code)"), use = wanted.filter { texts[$0.key]?.english == $0.value }
        if FileManager.default.fileExists(atPath: module.path) { try FileManager.default.removeItem(at: module) }
        guard !use.isEmpty else { return nil }
        try FileManager.default.createDirectory(at: languages, withIntermediateDirectories: true)
        // Characters XML does not know would cost the game the whole file
        func x(_ s: String) -> String { String(String.UnicodeScalarView(s.unicodeScalars.filter { [9, 10, 13].contains($0.value) || $0.value >= 32 && $0.value != 0xFFFE && $0.value != 0xFFFF })).replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "\r", with: "&#13;").replacingOccurrences(of: "\n", with: "&#10;").replacingOccurrences(of: "\t", with: "&#9;") }
        let head = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"
        try (head + "<LanguageData id=\"\(x(l.id))\">\n  <LanguageFile xml_path=\"\(l.code)/mods.xml\"/>\n</LanguageData>\n").write(to: languages.appending(path: "language_data.xml"), atomically: true, encoding: .utf8)
        let lines = use.keys.sorted().map { "    <string id=\"\(x($0))\" text=\"\(x(texts[$0]!.text))\"/>" }
        try (head + "<base type=\"string\">\n  <tags><tag language=\"\(x(l.id))\"/></tags>\n  <strings>\n" + lines.joined(separator: "\n") + "\n  </strings>\n</base>\n").write(to: languages.appending(path: "mods.xml"), atomically: true, encoding: .utf8)
        return module
    }
}

/// What there is to translate, and the game's own wording to do it with.
public struct TranslationWork: Sendable {
    public var language: GameLanguage
    /// Every sentence of these mods that neither the game nor a mod has in this language: id -> English.
    public var missing: [String: String] = [:]
    /// The mod each of them comes from.
    public var origin: [String: String] = [:]
    /// The game's own translations, by the lower-cased English text.
    public var official: [String: String] = [:]

    public static func find(_ mods: [ModInfo], official modules: [ModInfo], _ language: GameLanguage) -> TranslationWork {
        var work = TranslationWork(language: language), known: Set<String> = [], unclear: Set<String> = []
        for m in modules {
            let there = TextFiles.strings(in: m.folder, language: language.id); known.formUnion(there.keys)
            let english = ((try? FileManager.default.contentsOfDirectory(at: m.folder.appending(path: "ModuleData/Languages"), includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension.lowercased() == "xml" }
            for f in english { for (id, text) in TextFiles.strings(in: f) { if let t = there[id], text.count < 60, !t.contains("{"), !text.contains("{") {
                // "Draw" is what one does with a sword, and how a battle ends. What the game translates in two ways says nothing about a mod.
                if let other = work.official.updateValue(t, forKey: text.lowercased()), other.lowercased() != t.lowercased() { unclear.insert(text.lowercased()) }
            } } }
        }
        for u in unclear { work.official[u] = nil }
        for m in mods { known.formUnion(TextFiles.strings(in: m.folder, language: language.id).keys) }
        for m in mods { for (id, text) in ModTexts.english(of: m) where !known.contains(id) && work.missing[id] == nil { work.missing[id] = text; work.origin[id] = m.id } }
        return work
    }
}
