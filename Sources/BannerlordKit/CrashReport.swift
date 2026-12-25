import Foundation

public struct CrashReport: Identifiable, Hashable, Sendable {
    public var id = UUID()
    public var date: Date
    /// The mod the evidence points at. Nil when the log names none.
    public var culprit: String?
    public var message: String
    public var details: String
    public var duringStartup: Bool

    /// Reads the last session. Returns nil when it ended normally.
    public static func latest(_ paths: Paths, enabled: [ModInfo], since: Date = .distantPast) -> CrashReport? {
        let logs = ((try? FileManager.default.contentsOfDirectory(at: paths.gameLogs, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { $0.lastPathComponent.range(of: #"^rgl_log_\d+\.txt$"#, options: .regularExpression) != nil }
        func date(_ u: URL) -> Date { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast }
        let log = logs.filter { date($0) >= since }.max { date($0) < date($1) }   // an older session's crash is old news
        let game = log.flatMap { try? String(decoding: Data(contentsOf: $0), as: UTF8.self) } ?? ""
        let app = (try? String(decoding: Data(contentsOf: paths.logFile), as: UTF8.self)) ?? ""
        return analyze(gameLog: game, appLog: app, enabled: enabled, date: log.map(date) ?? date(paths.logFile))
    }

    public static func analyze(gameLog: String, appLog: String, enabled: [ModInfo], date: Date) -> CrashReport? {
        var evidence: [String] = []
        let game = gameLog.split(whereSeparator: \.isNewline).map(String.init)
        for (i, line) in game.enumerated() where line.contains("OnSubModuleLoad failed for") || line.contains("Exception occurred inside") {
            evidence += game[i..<min(i + 6, game.count)]
        }
        let app = appLog.split(whereSeparator: \.isNewline).map(String.init)
        if let i = app.firstIndex(where: { l in ["Unhandled Exception", "FATAL UNHANDLED EXCEPTION", "Unhandled exception.", "Process terminated.", "Stack overflow."].contains(where: l.contains) }) {
            let end = app[(i + 1)...].firstIndex { $0.hasPrefix("@") } ?? app.count      // ours start with it
            evidence += app[i..<min(i + 300, end)]
        }
        guard !evidence.isEmpty else { return nil }
        let startup = !gameLog.contains("GauntletInitialScreen::HandleInitialize")
        return CrashReport(date: date, culprit: culprit(in: evidence, enabled: enabled), message: headline(evidence),
                           details: evidence.joined(separator: "\n"), duringStartup: startup)
    }

    /// The mod whose code is named earliest. Shared libraries appear in nearly every trace, so they only count alone.
    static func culprit(in evidence: [String], enabled: [ModInfo]) -> String? {
        func first(_ mods: [ModInfo]) -> String? {
            for line in evidence where !line.contains("   also changed by ") {      // Runtime.cs lists these for people to read
                for mod in mods where names(mod).contains(where: { mentions(line, $0) }) { return mod.id }
            }
            return nil
        }
        return first(enabled.filter { !$0.isLibrary && !$0.isOfficial }) ?? first(enabled.filter(\.isLibrary))
    }

    /// Namespaces and DLL names a mod's code can show up under.
    static func names(_ mod: ModInfo) -> Set<String> {
        var result: Set<String> = [mod.id]
        let foreign = ["0harmony", "mcmv5", "newtonsoft", "system.", "microsoft.", "mono.", "monomod", "bannerlord.butterlib", "bannerlord.uiextenderex"]
        for dll in mod.dllNames {
            var name = dll; if name.lowercased().hasSuffix(".dll") { name.removeLast(4) }
            name = name.replacingOccurrences(of: "Bannerlord.ModuleLoader.", with: "")
            name = name.replacingOccurrences(of: #"\.v?\d+(\.\d+)*$"#, with: "", options: .regularExpression)
            if !mod.isLibrary, foreign.contains(where: { name.lowercased().hasPrefix($0) }) { continue }
            if name.count > 3 { result.insert(name) }
        }
        return result
    }

    static func mentions(_ line: String, _ name: String) -> Bool {
        line.range(of: #"(?<![\w.])(Bannerlord\.ModuleLoader\.)?"# + NSRegularExpression.escapedPattern(for: name) + #"(?=[.,)\s'`"]|$)"#, options: .regularExpression) != nil
    }

    static func headline(_ evidence: [String]) -> String {
        let inner = evidence.first { $0.hasPrefix("Inner message:") }.map { String($0.dropFirst(14)) }
        let line = inner ?? evidence.first { $0.contains("Exception:") } ?? evidence[0]
        let text = line.replacingOccurrences(of: #"^\[[0-9:.]+\]\s*"#, with: "", options: .regularExpression).trimmingCharacters(in: .whitespaces)
        return text.count > 220 ? text.prefix(220) + "…" : text
    }
}
