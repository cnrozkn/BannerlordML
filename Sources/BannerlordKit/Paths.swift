import Foundation

/// Where everything lives. Injectable, so tests run against a temporary folder.
public struct Paths: Sendable {
    public var bottle: URL
    public var documents: URL
    public var data: URL
    public var logFile: URL

    public init(bottle: URL, documents: URL, data: URL, logFile: URL) {
        self.bottle = bottle; self.documents = documents; self.data = data; self.logFile = logFile
    }

    public static var standard: Paths {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return Paths(
            bottle: home.appending(path: "Library/Application Support/Highball/bottles/Bannerlord"),
            documents: home.appending(path: "Documents/Mount and Blade II Bannerlord"),
            data: ProcessInfo.processInfo.environment["BANNERLORD_MAC_DATA"].map { URL(fileURLWithPath: $0) } ?? home.appending(path: "Library/Application Support/bannerlord-mac"),
            logFile: home.appending(path: "Library/Logs/bannerlord-mac.log"))
    }

    public static let appID = "261550"
    public var driveC: URL { bottle.appending(path: "drive_c") }
    public var steam: URL { driveC.appending(path: "Program Files (x86)/Steam") }
    public var game: URL { steam.appending(path: "steamapps/common/Mount & Blade II Bannerlord") }
    public var modules: URL { game.appending(path: "Modules") }
    public var gameBin: URL { game.appending(path: "bin/Win64_Shipping_Client") }
    public var workshop: URL { steam.appending(path: "steamapps/workshop/content/\(Paths.appID)") }
    public var saves: URL { documents.appending(path: "Game Saves") }
    public var engineConfig: URL { documents.appending(path: "Configs/engine_config.txt") }
    public var gameLogs: URL { driveC.appending(path: "ProgramData/Mount and Blade II Bannerlord/logs") }
    public var profilesFile: URL { data.appending(path: "profiles.json") }
    public var installedFile: URL { data.appending(path: "installed.json") }
    public var saveBackups: URL { data.appending(path: "save-backups") }
    public var legacyModList: URL { data.appending(path: "modlar.txt") }
    public var dxmt: URL { data.appending(path: "dxmt") }
    public var blse: URL { gameBin.appending(path: "Bannerlord.BLSE.Standalone.exe") }

    /// `drive_c/...` as the game sees it: `C:\...`
    public func windowsPath(_ url: URL) -> String? {
        let root = driveC.standardizedFileURL.path + "/", path = url.standardizedFileURL.path
        guard path.hasPrefix(root) else { return nil }
        return "C:\\" + path.dropFirst(root.count).replacingOccurrences(of: "/", with: "\\")
    }
}
