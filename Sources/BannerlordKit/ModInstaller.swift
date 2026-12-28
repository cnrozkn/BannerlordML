import Foundation

/// Installs archives downloaded by hand (Nexus Mods and the like) into the game's Modules folder.
public struct ModInstaller: Sendable {
    public enum Failure: Error, Equatable {
        case unreadableArchive, noModule, unsafeArchive, officialModule(String), notRemovable
    }
    public struct Installed: Hashable, Sendable { public var mod: ModInfo; public var replaced: Bool }

    let paths: Paths
    let discard: @Sendable (URL) throws -> Void
    /// `discard` is where replaced and removed mods go: the Trash, unless a test says otherwise.
    public init(_ paths: Paths, discard: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        self.paths = paths; self.discard = discard
    }

    public static let archiveTypes = ["zip", "7z", "rar"]

    public func install(_ archive: URL) throws -> [Installed] {
        let fm = FileManager.default
        let temp = fm.temporaryDirectory.appending(path: "bannerlordml-" + UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: temp) }

        var isFolder: ObjCBool = false
        if fm.fileExists(atPath: archive.path, isDirectory: &isFolder), isFolder.boolValue {
            try fm.copyItem(at: archive, to: temp.appending(path: archive.lastPathComponent))
        } else {
            // The later parts of a split archive open without an error, and only what happens to be in them would be installed.
            guard !archive.lastPathComponent.contains(#/\.part\d+\.rar$/#.ignoresCase()) else { throw Failure.unreadableArchive }
            let names = try run("/usr/bin/bsdtar", ["-tf", archive.path])
            guard !names.split(whereSeparator: \.isNewline).contains(where: { $0.hasPrefix("/") || $0.split(whereSeparator: { "/\\".contains($0) }).contains("..") })
            else { throw Failure.unsafeArchive }
            _ = try run("/usr/bin/bsdtar", ["-xf", archive.path, "-C", temp.path])
        }

        let folders = try moduleFolders(in: temp)
        guard !folders.isEmpty else { throw Failure.noModule }
        let parsed = try folders.map { folder -> (URL, ModInfo) in
            guard let mod = ModInfo.parse(folder: folder, source: .manual) else { throw Failure.noModule }
            if ModInfo.officialOrder.contains(mod.id) || mod.id == "Multiplayer" { throw Failure.officialModule(mod.id) }
            return (folder, mod)
        }

        try fm.createDirectory(at: paths.modules, withIntermediateDirectories: true)
        return try parsed.map { folder, mod in
            // An update goes where the old copy is, whatever its folder is called.
            let old = Library.scan(paths).mods.first { $0.id == mod.id && $0.source == .manual }?.folder
            var name = folder.lastPathComponent
            if folder.standardizedFileURL == temp.standardizedFileURL || Library.officialFolders.contains(name.lowercased()) { name = mod.id }
            let target = old ?? paths.modules.appending(path: name)
            let replaced = fm.fileExists(atPath: target.path)
            if replaced { try discard(target) }
            try fm.moveItem(at: folder, to: target)
            guard let final = ModInfo.parse(folder: target, source: .manual) else { throw Failure.noModule }
            return Installed(mod: final, replaced: replaced)
        }
    }

    /// Moves a hand-installed mod to the Trash. Workshop mods belong to Steam: unsubscribe there.
    public func remove(_ mod: ModInfo) throws {
        guard mod.source == .manual, mod.folder.standardizedFileURL.path.hasPrefix(paths.modules.standardizedFileURL.path + "/"),
              !Library.officialFolders.contains(mod.folder.lastPathComponent.lowercased()) else { throw Failure.notRemovable }
        try discard(mod.folder)
    }

    private func moduleFolders(in root: URL) throws -> [URL] {
        guard let walk = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.isSymbolicLinkKey]) else { throw Failure.unreadableArchive }
        var found: [URL] = []
        for case let item as URL in walk {
            if (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { throw Failure.unsafeArchive }
            if item.lastPathComponent.caseInsensitiveCompare("SubModule.xml") == .orderedSame { found.append(item.deletingLastPathComponent()) }
        }
        // A module inside another module's folder is that module's own business.
        return found.filter { f in !found.contains { $0 != f && f.path.hasPrefix($0.path + "/") } }.sorted { $0.path < $1.path }
    }

    private func run(_ tool: String, _ arguments: [String]) throws -> String {
        let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments
        p.standardOutput = out; p.standardError = FileHandle.nullDevice
        let ending = try Ending(starting: p), data = out.fileHandleForReading.readDataToEndOfFile()
        guard ending.wait() == 0 else { throw Failure.unreadableArchive }
        return String(decoding: data, as: UTF8.self)
    }
}
