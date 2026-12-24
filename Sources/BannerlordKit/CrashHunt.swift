import Foundation

/// Finds the mod that crashes the game at startup by starting it with fewer and fewer mods.
///
/// Mods are tried in load order and always from the top, so whatever a mod needs is there: requirements load first.
/// That makes it a search for the first mod whose arrival brings the game down, and halving finds it in a few starts.
public enum CrashHunt {
    public enum Outcome: Equatable, Sendable { case startsFine, crashesWithoutMods, culprit(String) }

    /// The mods in question: neither the game's own modules nor the shared libraries, which stay on.
    public static func suspects(plan: LoadPlan, library: Library) -> [String] { plan.order.filter { id in library.mods.contains { $0.id == id && !$0.isLibrary && !$0.isOfficial } } }
    /// All of them, none of them, then halving.
    public static func expectedStarts(_ count: Int) -> Int { count < 1 ? 1 : 2 + Int(ceil(log2(Double(count)))) }

    public static func run(_ mods: [String], isolation: isolated (any Actor)? = #isolation, starts: ([String]) async throws -> Bool) async throws -> Outcome {
        if try await starts(mods) { return .startsFine }
        guard !mods.isEmpty else { return .crashesWithoutMods }
        guard try await starts([]) else { return .crashesWithoutMods }
        var fine = 0, crashes = mods.count
        while crashes - fine > 1 { let middle = (fine + crashes) / 2; if try await starts(Array(mods.prefix(middle))) { fine = middle } else { crashes = middle } }
        return .culprit(mods[crashes - 1])
    }
}
