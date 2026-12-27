import Foundation

/// Takes everything setup brought off the Mac again, except what cannot be downloaded a second time: saves, their backups,
/// settings and mod profiles. They stay in the same folder and setup.sh puts them back when the game is installed again.
public enum Removal {
    /// Goes to the Trash, so a mistake can be undone. The space is free once the Trash is emptied.
    public static func run(_ paths: Paths, trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) throws {
        let fm = FileManager.default
        // The game's settings stay, so its own frame limit has to be in them
        if let cap = GameSettings.realCap(paths), var f = ConfigFile(paths.engineConfig, separator: " = "), f["max_framerate"] == "\(GameSettings.liftedCap)" { f["max_framerate"] = "\(cap)"; try f.save() }
        if fm.fileExists(atPath: paths.documents.path) {
            if fm.fileExists(atPath: paths.kept.path) { try trash(paths.kept) }
            try fm.moveItem(at: paths.documents, to: paths.kept)
        }
        // By name, never the folder itself: somebody may have chosen one with other things in it.
        for name in ["prefix", "runtime", "runtime.new", "runtime.new.dx", "runtime.old", "mods.new", "cache", "run", "logs", "mod-history", "translations"] {
            let item = paths.home.appending(path: name); if fm.fileExists(atPath: item.path) { try trash(item) }
        }
    }
}
