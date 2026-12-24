import Foundation

/// One change to the settings, worked out from how the last session really ran. The presets are a calculation from the chip and
/// the display; this corrects them. One change at a time, so the next session shows whether it helped.
public struct Advice: Equatable, Sendable {
    public enum Reason: Equatable, Sendable { case slowMap(Int), slowBattles(Int), lowMemory, roomToSpare(Int) }
    public enum Change: Equatable, Sendable { case resolution(from: Int, to: Int), soldiers(from: Int, to: Int), effects, textures }
    public var reason: Reason, change: Change, settings: GameSettings

    /// Nil when all is well, when too little was played, and when the settings are no longer the ones that were measured.
    public static func make(_ session: PlaySession?, now: GameSettings?) -> Advice? {
        guard let session, let now, session.settings == now else { return nil }
        // First, because everything else stutters while macOS moves memory to the disk
        if session.memoryShort ?? 0 > 0.25, let (change, settings) = simplerTextures(now) { return Advice(reason: .lowMemory, change: change, settings: settings) }
        let goal = Double(min(60, now.frameCap))
        // The first minutes stutter while the graphics layer translates the game's effects, so slow moments count only in a longer session.
        func isSlow(_ p: PlaySession.Part?, below share: Double) -> Bool { p.map { $0.seconds >= 120 && (Double($0.average) < goal * share || $0.seconds >= 300 && Double($0.low) < goal * 0.45) } ?? false }
        if let map = session.map, isSlow(map, below: 0.8) { return first(of: [lowerResolution, fewerEffects], .slowMap(map.average), now) { useless($0, session, \.map) } }
        // The map is mostly the graphics cores' work, battles are the processor's: fewer soldiers come first.
        if let battle = session.battle, isSlow(battle, below: 0.75) { return first(of: [fewerSoldiers, lowerResolution, fewerEffects], .slowBattles(battle.average), now) { useless($0, session, \.battle) } }
        let steady = [session.map, session.battle].allSatisfy { p in p.map { $0.seconds >= 300 && Double($0.average) >= goal - 2 && Double($0.low) >= goal * 0.9 } ?? false }
        if steady, session.memoryShort ?? 0 < 0.05, now.frameCap >= 60, now.resolutionScale < 100, session.before?.settings.resolutionScale ?? 0 <= now.resolutionScale {      // higher than now was tried and given up
            var s = now; s.resolutionScale = min(100, now.resolutionScale + 10); return Advice(reason: .roomToSpare(session.battle?.average ?? now.frameCap), change: .resolution(from: now.resolutionScale, to: s.resolutionScale), settings: s)
        }
        return nil
    }

    private typealias Step = (GameSettings) -> (Change, GameSettings)?
    private static func first(of steps: [Step], _ reason: Reason, _ now: GameSettings, skip: (GameSettings) -> Bool) -> Advice? {
        steps.lazy.compactMap { $0(now) }.first { !skip($0.1) }.map { Advice(reason: reason, change: $0.0, settings: $0.1) }
    }
    private static let lowerResolution: Step = { now in
        guard now.resolutionScale > 50 else { return nil }
        var s = now; s.resolutionScale = max(50, now.resolutionScale - 10); return (.resolution(from: now.resolutionScale, to: s.resolutionScale), s)
    }
    private static let fewerSoldiers: Step = { now in
        guard now.battleSize > 0, GameSettings.battleSizes.indices.contains(now.battleSize) else { return nil }
        var s = now; s.battleSize -= 1; return (.soldiers(from: GameSettings.battleSizes[now.battleSize], to: GameSettings.battleSizes[s.battleSize]), s)
    }
    private static let simplerTextures: Step = { now in
        var s = now; s.textureBudget = max(0, s.textureBudget - 1); s.textures = max(0, s.textures - 1); return s == now ? nil : (.textures, s)
    }
    private static let fewerEffects: Step = { now in
        var s = now; s.foliage = max(0, s.foliage - 1); s.shadows = max(0, s.shadows - 1); s.environment = max(0, s.environment - 1); s.ambientOcclusion = false
        return s == now ? nil : (.effects, s)
    }

    /// The same kind of change was made last time and moved nothing: what holds this Mac back is something else.
    private static func useless(_ next: GameSettings, _ session: PlaySession, _ part: KeyPath<PlaySession.Run, PlaySession.Part?>) -> Bool {
        guard let before = session.before, let was = before[keyPath: part], let now = session.settings, let is_ = session.run?[keyPath: part] else { return false }
        return differences(before.settings, now) == differences(now, next) && abs(was.average - is_.average) <= 3
    }
    private static func differences(_ a: GameSettings, _ b: GameSettings) -> Set<String> {
        var d: Set<String> = []
        if a.resolutionScale != b.resolutionScale { d.insert("resolution") }; if a.battleSize != b.battleSize { d.insert("soldiers") }; if a.frameCap != b.frameCap || a.textures != b.textures || a.textureBudget != b.textureBudget || a.characters != b.characters { d.insert("other") }
        if a.foliage != b.foliage || a.shadows != b.shadows || a.environment != b.environment || a.ambientOcclusion != b.ambientOcclusion { d.insert("effects") }
        return d
    }
}
