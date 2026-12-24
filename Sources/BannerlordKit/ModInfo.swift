import Foundation

/// A version such as `v1.5.7`, `e1.2.10.0` or `v1.4.*`.
public struct ModVersion: Hashable, Sendable, Comparable {
    public let parts: [Int]
    public let hasWildcard: Bool
    public init?(_ text: String?) {
        guard let text else { return nil }
        let body = text.trimmingCharacters(in: .whitespaces).drop { !$0.isNumber }
        var parts: [Int] = [], wild = false
        for piece in body.split(separator: ".") {
            if piece == "*" { wild = true; break }
            guard let n = Int(piece.prefix { $0.isNumber }) else { break }
            parts.append(n)
        }
        guard !parts.isEmpty else { return nil }
        self.parts = parts; hasWildcard = wild
    }
    public var majorMinor: [Int] { [parts[0], parts.count > 1 ? parts[1] : 0] }
    public var short: String { parts.prefix(3).map(String.init).joined(separator: ".") }
    public static func < (a: ModVersion, b: ModVersion) -> Bool {
        for i in 0..<max(a.parts.count, b.parts.count) {
            let x = i < a.parts.count ? a.parts[i] : 0, y = i < b.parts.count ? b.parts[i] : 0
            if x != y { return x < y }
        }
        return false
    }
}

public struct ModInfo: Identifiable, Hashable, Sendable {
    public enum Source: Hashable, Sendable { case official, workshop(String), manual }

    public var id: String
    public var name: String
    public var version: String
    public var source: Source
    public var folder: URL
    public var url: URL?
    public var isMultiplayerOnly = false
    /// Must be installed and enabled.
    public var required: [String] = []
    /// If enabled, these load before this mod.
    public var loadsAfter: Set<String> = []
    /// If enabled, these load after this mod.
    public var loadsBefore: Set<String> = []
    public var incompatible: Set<String> = []
    public var dllNames: [String] = []
    /// The game version the author declared, when it is an exact one.
    public var builtFor: ModVersion?

    /// "Bannerlord.MoreTraitInfo" as people would type it: "More Trait Info".
    public static func readable(_ id: String) -> String {
        id.replacing(#/^Bannerlord\.|^MB2?\./#, with: "").replacing(#/[._]/#, with: " ").replacing(#/([a-z0-9])([A-Z])/#) { "\($0.1) \($0.2)" }.replacing(#/([A-Z])([A-Z][a-z])/#) { "\($0.1) \($0.2)" }
    }

    public var isOfficial: Bool { source == .official }
    public var isLibrary: Bool { ModInfo.libraries.contains(id) }
    /// Shared libraries nearly every mod builds on, in the order they load.
    public static let libraries = ["Bannerlord.Harmony", "Bannerlord.ButterLib", "Bannerlord.UIExtenderEx", "Bannerlord.MBOptionScreen"]
    public static let officialOrder = ["Native", "SandBoxCore", "BirthAndDeath", "CustomBattle", "Sandbox", "StoryMode", "NavalDLC"]

    public var pageURL: URL? {
        if case let .workshop(item) = source { return URL(string: "https://steamcommunity.com/sharedfiles/filedetails/?id=\(item)") }
        return url
    }

    public static func parse(folder: URL, source: Source) -> ModInfo? {
        // Some mods write submodule.xml; that matters on a case-sensitive disk.
        let file = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.first { $0.caseInsensitiveCompare("SubModule.xml") == .orderedSame } ?? "SubModule.xml"
        guard let data = try? Data(contentsOf: folder.appending(path: file)),
              let root = (try? XMLDocument(data: data, options: []))?.rootElement(),
              let id = root.child("Id")?.value("value"), !id.isEmpty else { return nil }
        var mod = ModInfo(id: id, name: root.child("Name")?.value("value") ?? id,
                          version: root.child("Version")?.value("value") ?? "", source: source, folder: folder)
        mod.url = root.child("Url")?.value("value").flatMap { URL(string: $0) }
        mod.isMultiplayerOnly = root.child("ModuleCategory")?.value("value")?.lowercased().hasPrefix("multiplayer") ?? false
        for d in root.child("DependedModules")?.children(named: "DependedModule") ?? [] {
            guard let dep = d.value("Id") else { continue }
            mod.loadsAfter.insert(dep)
            if d.value("Optional")?.lowercased() != "true" { mod.required.append(dep) }
            if dep == "Native" { mod.builtFor = ModVersion(d.value("DependentVersion")).flatMap { $0.hasWildcard ? nil : $0 } }
        }
        for m in root.child("ModulesToLoadAfterThis")?.children(named: "Module") ?? [] {
            if let other = m.value("Id") { mod.loadsBefore.insert(other) }
        }
        for m in root.child("IncompatibleModules")?.children(named: "Module") ?? [] {
            if let other = m.value("Id") { mod.incompatible.insert(other) }
        }
        for m in root.child("DependedModuleMetadatas")?.children(named: "DependedModuleMetadata") ?? [] {
            guard let other = m.value("id") else { continue }
            if m.value("incompatible")?.lowercased() == "true" { mod.incompatible.insert(other); continue }
            let optional = m.value("optional")?.lowercased() == "true"
            switch m.value("order")?.lowercased() {
            case "loadbeforethis":
                mod.loadsAfter.insert(other); mod.loadsBefore.remove(other)
                if !optional, !mod.required.contains(other) { mod.required.append(other) }
            case "loadafterthis":
                mod.loadsBefore.insert(other); mod.loadsAfter.remove(other)
            default: break
            }
        }
        for s in root.child("SubModules")?.children(named: "SubModule") ?? [] {
            if let dll = s.child("DLLName")?.value("value") { mod.dllNames.append(dll) }
        }
        let bin = folder.appending(path: "bin/Win64_Shipping_Client")
        for f in (try? FileManager.default.contentsOfDirectory(atPath: bin.path)) ?? []
        where f.lowercased().hasSuffix(".dll") && !mod.dllNames.contains(f) { mod.dllNames.append(f) }
        return mod
    }
}

extension XMLElement {
    func child(_ name: String) -> XMLElement? { children(named: name).first }
    func children(named name: String) -> [XMLElement] {
        (children ?? []).compactMap { $0 as? XMLElement }.filter { $0.name?.caseInsensitiveCompare(name) == .orderedSame }
    }
    /// Attribute lookup that ignores case: mods in the wild write `Id`, `id` and `ID`.
    func value(_ name: String) -> String? {
        (attributes ?? []).first { $0.name?.caseInsensitiveCompare(name) == .orderedSame }?.stringValue
    }
}

public struct Library: Sendable {
    public var official: [ModInfo] = []
    public var mods: [ModInfo] = []
    /// Ids found both in Modules and in the Workshop; the copy in Modules is the one listed.
    public var duplicates: Set<String> = []
    /// The Workshop copies of those, which the game does not load.
    public var shadowed: [ModInfo] = []
    public var gameVersion: ModVersion?

    public init(official: [ModInfo] = [], mods: [ModInfo] = [], duplicates: Set<String> = [], gameVersion: ModVersion? = nil) {
        self.official = official; self.mods = mods; self.duplicates = duplicates; self.gameVersion = gameVersion
    }
    public func mod(_ id: String) -> ModInfo? { mods.first { $0.id == id } ?? official.first { $0.id == id } }

    public static let officialFolders: Set<String> = ["native", "sandboxcore", "sandbox", "storymode", "custombattle", "birthanddeath", "multiplayer", "navaldlc"]

    public static func scan(_ paths: Paths) -> Library {
        var lib = Library()
        for folder in subfolders(paths.modules) {
            let official = officialFolders.contains(folder.lastPathComponent.lowercased())
            guard let mod = ModInfo.parse(folder: folder, source: official ? .official : .manual) else { continue }
            if official { lib.official.append(mod) } else { lib.mods.append(mod) }
        }
        for folder in subfolders(paths.workshop) {
            guard let mod = ModInfo.parse(folder: folder, source: .workshop(folder.lastPathComponent)) else { continue }
            if lib.mods.contains(where: { $0.id == mod.id }) { lib.duplicates.insert(mod.id); lib.shadowed.append(mod) } else { lib.mods.append(mod) }
        }
        lib.official.removeAll { $0.isMultiplayerOnly }
        lib.mods.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        lib.gameVersion = lib.official.first { $0.id == "Native" }.flatMap { ModVersion($0.version) }
        return lib
    }

    private static func subfolders(_ url: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? [])
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }
}
