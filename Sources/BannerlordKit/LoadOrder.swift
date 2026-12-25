import Foundation

public enum ModIssue: Hashable, Sendable {
    case missing(String)            // required, not installed
    case disabled(String)           // required, installed but off
    case incompatible(String)
    case duplicate
    case cycle
    case builtForOlder(String)      // may still work
    case crashesOnMac               // on the standard engine; known, see KnownIssues

    public var blocksLaunch: Bool {
        switch self { case .missing, .disabled, .incompatible, .cycle: true; default: false }
    }
}

/// Mods we have seen fail on Wine Mono. Checked by version, since an update may fix them.
public enum KnownIssues {
    static let crashes: [String: Set<String>] = ["Bannerlord.MoreTraitInfo": ["v1.3.1.1"]]
    public static func crashesOnMac(_ mod: ModInfo) -> Bool { crashes[mod.id]?.contains(mod.version) ?? false }
}

public struct LoadPlan: Sendable {
    /// Every module in launch order, official ones included.
    public var order: [String]
    public var issues: [String: [ModIssue]]
    public init(order: [String] = [], issues: [String: [ModIssue]] = [:]) { self.order = order; self.issues = issues }
    public var canLaunch: Bool { !issues.values.joined().contains { $0.blocksLaunch } }

    /// The game's own argument syntax.
    public var moduleArgument: String { "_MODULES_*" + order.joined(separator: "*") + "*_MODULES_" }

    public static func make(library: Library, enabled: [String]) -> LoadPlan {
        let on = enabled.filter { id in library.mods.contains { $0.id == id } }
        let nodes = library.official + on.compactMap { id in library.mods.first { $0.id == id } }
        let ids = Set(nodes.map(\.id))

        // Rank: libraries, official modules, then the user's own order. Edges override it.
        var rank: [String: Int] = [:]
        for (i, id) in ModInfo.libraries.enumerated() { rank[id] = i }
        for m in library.official { rank[m.id] = 100 + (ModInfo.officialOrder.firstIndex(of: m.id) ?? 50) }
        for (i, id) in on.enumerated() where rank[id] == nil { rank[id] = 1000 + i }

        var before: [String: Set<String>] = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, []) })
        for m in nodes {
            for other in m.loadsAfter where ids.contains(other) && other != m.id { before[m.id]!.insert(other) }
            for other in m.loadsBefore where ids.contains(other) && other != m.id { before[other]!.insert(m.id) }
        }

        var order: [String] = [], left = ids, issues: [String: [ModIssue]] = [:]
        while !left.isEmpty {
            let sorted = left.sorted { (rank[$0] ?? 0, $0) < (rank[$1] ?? 0, $1) }
            let next: String
            if let ready = sorted.first(where: { before[$0]!.isDisjoint(with: left) }) { next = ready }
            else {  // A loop of rules: break it where the rank says, and tell the user.
                next = sorted[0]; issues[next, default: []].append(.cycle)
            }
            order.append(next); left.remove(next)
        }

        for m in library.mods {
            var found: [ModIssue] = []
            if ids.contains(m.id) {
                for r in m.required where !ids.contains(r) { found.append(library.mod(r) == nil ? .missing(r) : .disabled(r)) }
                for x in m.incompatible.sorted() where ids.contains(x) { found.append(.incompatible(x)) }
            }
            if library.duplicates.contains(m.id) { found.append(.duplicate) }
            if KnownIssues.crashesOnMac(m) { found.append(.crashesOnMac) }
            if let old = olderTarget(m, game: library.gameVersion) { found.append(.builtForOlder(old)) }
            if !found.isEmpty { issues[m.id, default: []].append(contentsOf: found) }
        }
        return LoadPlan(order: order, issues: issues)
    }

    /// The declared version, if it is a full minor release behind and no DLL names the running one.
    static func olderTarget(_ mod: ModInfo, game: ModVersion?) -> String? {
        guard let game, let built = mod.builtFor, built.majorMinor.lexicographicallyPrecedes(game.majorMinor) else { return nil }
        let minor = game.majorMinor.map(String.init).joined(separator: ".")
        if mod.dllNames.contains(where: { $0.contains(".\(minor).") || $0.contains("v\(minor).") }) { return nil }
        return built.short
    }

    /// Enabled mods that do not name the running version anywhere. After a game update these are the ones to watch.
    public static func unconfirmed(_ mods: [ModInfo], game: ModVersion) -> [ModInfo] {
        mods.filter { mod in
            if mod.isLibrary || mod.isOfficial || mod.dllNames.contains(where: { $0.contains(game.short) }) || ModVersion(mod.version)?.short == game.short { return false }
            return mod.builtFor.map { $0 < game } ?? true
        }
    }

    /// `id` plus every installed mod it needs, so one click turns on a working set.
    public static func withRequirements(_ id: String, library: Library) -> [String] {
        var result: [String] = [], queue = [id]
        while let next = queue.popLast() {
            guard !result.contains(next), let mod = library.mods.first(where: { $0.id == next }) else { continue }
            result.append(next); queue.append(contentsOf: mod.required)
        }
        return result.reversed()
    }
}
