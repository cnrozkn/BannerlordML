import Foundation

/// The text people paste into a bug report. It must not carry names, folders or Steam ids.
public enum Diagnostics {
    public static func report(app: String, mac: MacInfo, macOS: String, freeGB: Int, state: SetupState, library: Library, plan: LoadPlan, settings: GameSettings?, session: PlaySession? = nil, crash: CrashReport?, paths: Paths) -> String {
        var out = ["BannerlordML \(app)", "\(mac.chip), \(mac.gpuCores) GPU cores, \(mac.memoryGB) GB, macOS \(macOS)", "Display \(mac.displayWidth)x\(mac.displayHeight) at \(mac.refreshRate) Hz\(mac.isRetina ? " Retina" : ""), \(freeGB) GB free"]
        let runtime = (try? String(contentsOf: paths.runtime.appending(path: ".version"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
        out.append("Environment \(runtime ?? "missing"), signed in \(state.signedIn), game \(state.game), mod support \(state.modSupport)")
        out.append("Bannerlord \(library.gameVersion?.short ?? "?"), update \(GameUpdate.read(paths))")
        if let ran = Engine(paths: paths, script: paths.home).lastRuntime() { out.append("Last start on the \(ran == .own ? "fast engine (the game's .NET)" : "standard engine (Wine Mono)")") }
        if let s = settings { out.append("Settings scale \(s.resolutionScale), cap \(s.frameCap), battle \(s.battleSize), shadows \(s.shadows), textures \(s.textures)") }
        if let s = session { out.append("Last session at scale \(s.settings?.resolutionScale ?? 0), memory short \(Int((s.memoryShort ?? 0) * 100)) %, battle size \(s.settings.map { GameSettings.battleSizes[min(max(0, $0.battleSize), GameSettings.battleSizes.count - 1)] } ?? 0): " + [s.map.map { "map \($0.average) FPS, slow \($0.low), \($0.seconds) s" }, s.battle.map { "battles and towns \($0.average) FPS, slow \($0.low), \($0.seconds) s" }].compactMap { $0 }.joined(separator: "; ")) }
        out.append("\nMods in load order:"); out += plan.order.compactMap { id in library.mods.first { $0.id == id } }.map { "  \($0.name) \($0.version)\($0.source == .manual ? " (by hand)" : "")" }
        let trouble = plan.issues.filter { id, _ in plan.order.contains(id) }.sorted { $0.key < $1.key }; if !trouble.isEmpty { out.append("Warnings:"); out += trouble.map { "  \($0.key): \($0.value.map { "\($0)" }.joined(separator: ", "))" } }
        if let crash { out.append("\nLast crash (\(crash.duringStartup ? "startup" : "playing"), points at \(crash.culprit ?? "nothing")):\n\(crash.details)") }
        let log = ((try? String(decoding: Data(contentsOf: paths.logFile), as: UTF8.self)) ?? "").split(whereSeparator: \.isNewline).filter { !$0.contains("metal-HUD") && !$0.contains("[libMTLHud]") }.suffix(25)
        if !log.isEmpty { out.append("\nLaunch log, last lines:\n" + log.joined(separator: "\n")) }
        return redact(out.joined(separator: "\n"))
    }

    static func redact(_ text: String, home: String = NSHomeDirectory(), user: String = NSUserName()) -> String {
        var t = text.replacingOccurrences(of: home, with: "~")
        for pattern in [#"\b7656119\d{10}\b"#, #"\[U:1:\d+\]"#] { t = t.replacingOccurrences(of: pattern, with: "<steam id>", options: .regularExpression) }
        if user.count > 2 { t = t.replacingOccurrences(of: user, with: "<user>", options: .caseInsensitive) }
        return t.replacingOccurrences(of: #"(?m)(Computer: ).*$"#, with: "$1<hidden>", options: .regularExpression)
    }
}
