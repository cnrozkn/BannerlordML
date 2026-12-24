import Foundation

/// Where everything lives. Everything this app creates is under `home`; tests point it at a temporary folder.
public struct Paths: Sendable {
    public var home: URL
    public var logFile: URL
    var user = NSUserName()

    public init(home: URL, logFile: URL? = nil) {
        self.home = home; self.logFile = logFile ?? home.appending(path: "logs/game.log")
    }

    public static var standard: Paths {
        Paths(home: (ProcessInfo.processInfo.environment["APP_HOME"] ?? UserDefaults.standard.string(forKey: "home")).map { URL(fileURLWithPath: $0) }
              ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Library/Application Support/BannerlordML"))
    }

    /// The name of the external disk this folder is on, when that disk is not connected.
    public var missingDisk: String? {
        let p = home.pathComponents; guard p.count > 2, p[1] == "Volumes" else { return nil }
        return FileManager.default.fileExists(atPath: "/Volumes/" + p[2]) ? nil : p[2]
    }

    public static let appID = "261550"
    public var runtime: URL { home.appending(path: "runtime") }
    public var driveC: URL { home.appending(path: "prefix/drive_c") }
    public var steam: URL { driveC.appending(path: "Program Files (x86)/Steam") }
    public var steamApps: URL { steam.appending(path: "steamapps") }
    public var manifest: URL { steamApps.appending(path: "appmanifest_\(Paths.appID).acf") }
    public var downloading: URL { steamApps.appending(path: "downloading/\(Paths.appID)") }
    public var game: URL { steamApps.appending(path: "common/Mount & Blade II Bannerlord") }
    public var modules: URL { game.appending(path: "Modules") }
    public var gameBin: URL { game.appending(path: "bin/Win64_Shipping_Client") }
    public var workshop: URL { steamApps.appending(path: "workshop/content/\(Paths.appID)") }
    public var documents: URL { driveC.appending(path: "users/\(user)/Documents/Mount and Blade II Bannerlord") }
    public var saves: URL { documents.appending(path: "Game Saves") }
    public var engineConfig: URL { documents.appending(path: "Configs/engine_config.txt") }
    public var gameConfig: URL { documents.appending(path: "Configs/BannerlordConfig.txt") }
    public var gameLogs: URL { driveC.appending(path: "ProgramData/Mount and Blade II Bannerlord/logs") }
    public var profilesFile: URL { home.appending(path: "profiles.json") }
    public var saveBackups: URL { home.appending(path: "save-backups") }
    /// Saves and settings that outlived a removed game.
    public var kept: URL { home.appending(path: "kept") }
    public var nexusFile: URL { home.appending(path: "nexus.json") }
    public var sessionFile: URL { home.appending(path: "last-session.json") }
    public var blse: URL { gameBin.appending(path: "Bannerlord.BLSE.Standalone.exe") }

    /// `drive_c/...` as the game sees it: `C:\\...`
    public func windowsPath(_ url: URL) -> String? {
        let root = driveC.standardizedFileURL.path + "/", path = url.standardizedFileURL.path
        guard path.hasPrefix(root) else { return nil }
        return "C:\\" + path.dropFirst(root.count).replacingOccurrences(of: "/", with: "\\")
    }
}
