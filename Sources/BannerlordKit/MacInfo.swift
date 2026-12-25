import Foundation
import IOKit

/// What decides how well the game runs: the chip, its graphics cores, memory and the main display.
public struct MacInfo: Equatable, Sendable {
    public var chip: String          // "Apple M4 Pro"
    public var gpuCores: Int
    public var performanceCores: Int
    public var memoryGB: Int
    /// The size Wine reports to the game: points, not Retina pixels.
    public var displayWidth: Int
    public var displayHeight: Int
    public var refreshRate: Int
    /// 2 on a Retina display: that many of its pixels to a point, each way.
    public var pixelScale: Double

    public init(chip: String, gpuCores: Int, performanceCores: Int, memoryGB: Int, displayWidth: Int, displayHeight: Int, refreshRate: Int = 60, pixelScale: Double = 1) {
        self.chip = chip; self.gpuCores = gpuCores; self.performanceCores = performanceCores; self.memoryGB = memoryGB
        self.displayWidth = displayWidth; self.displayHeight = displayHeight; self.refreshRate = refreshRate; self.pixelScale = pixelScale
    }

    public static func current(displayWidth: Int, displayHeight: Int, refreshRate: Int, pixelScale: Double = 1) -> MacInfo {
        MacInfo(chip: sysctl("machdep.cpu.brand_string") ?? "Apple Silicon", gpuCores: gpuCoreCount() ?? 8, performanceCores: sysctlInt("hw.perflevel0.physicalcpu") ?? 4,
                memoryGB: Int((Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824).rounded()), displayWidth: displayWidth, displayHeight: displayHeight, refreshRate: refreshRate, pixelScale: pixelScale)
    }

    /// Chip generation: 4 for "Apple M4 Max". Unknown chips count as the newest we know.
    public var generation: Int { chip.firstMatch(of: #/M(\d+)/#).flatMap { Int($0.1) } ?? 5 }
    /// Graphics power, in M4 graphics cores.
    var graphicsPower: Double { Double(gpuCores) * ([1: 0.6, 2: 0.75, 3: 0.9, 4: 1.0][generation] ?? 1.15) }
    public var isRetina: Bool { pixelScale > 1 }
    /// What MetalFX takes from every frame to double the picture for a Retina display, in milliseconds. Measured: 1.6 on an M4 for 2940×1912.
    var sharpeningTime: Double { 1.6 * Double(displayWidth * displayHeight) * 4 / 5_621_280 * 10 / max(1, graphicsPower) }
    /// Worth it without asking: at 60 FPS a frame has 16.7 ms. With a 4K display, 2.4 ms, a battle on a warm M4 fell from 59 to 56 FPS.
    public var canSharpenEasily: Bool { isRetina && sharpeningTime < 2 }
    var megapixels: Double { max(0.5, Double(displayWidth * displayHeight) / 1_000_000) }

    /// macOS says so itself: 1 is normal, 2 and 4 mean it is squeezing or swapping memory.
    public static var isShortOfMemory: Bool { sysctlInt("kern.memorystatus_vm_pressure_level") ?? 1 > 1 }

    private static func sysctl(_ name: String) -> String? {
        var size = 0; guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: size); guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }
    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int32 = 0, size = MemoryLayout<Int32>.size
        return sysctlbyname(name, &value, &size, nil, 0) == 0 && value > 0 ? Int(value) : nil
    }
    private static func gpuCoreCount() -> Int? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("AGXAccelerator"), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let n = IORegistryEntryCreateCFProperty(service, "gpu-core-count" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int, n > 0 { return n }
        }
        return nil
    }
}

/// The game settings that matter on a Mac. Read from and written to the game's own files, while it is closed.
public struct GameSettings: Codable, Equatable, Sendable {
    public enum Preset: String, CaseIterable, Sendable { case smooth, balanced, sharp }

    public var resolutionScale: Int      // percent
    public var frameCap: Int
    public var battleSize: Int           // index into battleSizes
    public var foliage: Int, shadows: Int, characters: Int, environment: Int, textures: Int
    /// How much memory the game may fill with textures. On an M4 the lowest step took about 1 GB less than the highest; texture quality alone, 130 MB.
    public var textureBudget: Int
    public var ambientOcclusion: Bool

    public static let battleSizes = [200, 300, 400, 500, 600, 800, 1000]

    /// Based on what we measured: an M4 with 10 graphics cores renders about 1.6 megapixels at 60 FPS on the map.
    public static func recommended(_ preset: Preset, for mac: MacInfo) -> GameSettings {
        let factor = [Preset.smooth: 0.72, .balanced: 1, .sharp: 1.45][preset]!, power = mac.graphicsPower * factor
        let scale = (power * 0.16 / mac.megapixels).squareRoot() * 100
        let tier = power < 7 ? 0 : power < 14 ? 1 : power < 26 ? 2 : 3
        let crowd = mac.performanceCores <= 4 ? 1 : mac.performanceCores <= 6 ? 2 : 4   // battles are limited by the processor
        return GameSettings(resolutionScale: min(100, max(50, Int(scale / 5) * 5)), frameCap: frameCaps(refreshRate: mac.refreshRate).min { abs($0 - 60) < abs($1 - 60) } ?? 60,
                            battleSize: max(0, crowd + (preset == .smooth ? -1 : preset == .sharp ? 1 : 0)),
                            foliage: [0, 1, 3, 4][tier], shadows: [0, 1, 2, 3][tier], characters: [1, 2, 3, 4][tier], environment: [1, 2, 3, 4][tier],
                            textures: mac.memoryGB <= 8 ? 0 : mac.memoryGB < 24 ? 1 : 2, textureBudget: mac.memoryGB <= 8 ? 0 : mac.memoryGB < 24 ? 2 : 3, ambientOcclusion: tier >= 2)
    }

    private var engineValues: [(String, String)] {
        [("resolution_scale", String(format: "%.4f", locale: Locale(identifier: "en_US_POSIX"), Double(resolutionScale))), ("max_framerate", "\(frameCap)"), ("foliage_quality", "\(foliage)"),
         ("shadowmap_resolution", "\(shadows)"), ("character_detail", "\(characters)"), ("environment_detail", "\(environment)"), ("texture_quality", "\(textures)"), ("texture_budget", "\(textureBudget)"), ("occlusion_technique", ambientOcclusion ? "1" : "0")]
    }
    /// Not a matter of taste on a Mac: SMAA x2 shakes, dynamic resolution hangs, motion blur hides low frame rates badly.
    static let fixed = [("antialiasing_technique", "2"), ("enable_dynamic_resolution_scale", "0"), ("postfx_motion_blur", "0")]

    /// While the game runs, engine.sh lifts the game's own limit to this and keeps the real one in a file.
    static let liftedCap = 240
    static func realCap(_ paths: Paths) -> Int? { (try? String(contentsOf: paths.home.appending(path: "run/frame-limit"), encoding: .utf8)).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } }

    /// The limits a display can keep: every frame, every second one and so on. 60 and 30, or 144, 72, 48, 36 and 29.
    public static func frameCaps(refreshRate r: Int) -> [Int] { (1...8).map { Int((Double(max(r, 24)) / Double($0)).rounded(.up)) }.filter { $0 >= 29 }.reversed() }

    /// The frame rate macOS should hold for this limit, or nil when the game has to do it. The game waits for the next frame by turning
    /// in circles, which takes as much power as drawing without a limit; macOS lets the processor sleep. It can only show whole steps of
    /// the display, so a limit between two of them stays with the game.
    public static func pace(cap: Int, refreshRate: Int) -> Int? {
        guard cap > 0, refreshRate > 0 else { return nil }; if cap >= refreshRate { return refreshRate }
        let steps = (Double(refreshRate) / Double(cap)).rounded(), rate = Double(refreshRate) / steps
        return abs(rate - Double(cap)) <= Double(cap) * 0.05 ? Int(rate.rounded(.up)) : nil
    }

    public static func read(_ paths: Paths) -> GameSettings? {
        guard let engine = ConfigFile(paths.engineConfig, separator: " = "), let game = ConfigFile(paths.gameConfig, separator: "=") else { return nil }
        func n(_ key: String, _ fallback: Int) -> Int { engine[key].flatMap { Double($0) }.map { Int($0) } ?? fallback }
        let cap = n("max_framerate", 60)
        return GameSettings(resolutionScale: n("resolution_scale", 100), frameCap: cap == liftedCap ? realCap(paths) ?? cap : cap, battleSize: game["BattleSize"].flatMap { Int($0) } ?? 2, foliage: n("foliage_quality", 2),
                            shadows: n("shadowmap_resolution", 1), characters: n("character_detail", 2), environment: n("environment_detail", 2), textures: n("texture_quality", 1), textureBudget: n("texture_budget", 3), ambientOcclusion: n("occlusion_technique", 1) != 0)
    }

    /// What the game picks for itself on an M4 and this app does not tune. A key that is missing falls to the lowest value, even a small window.
    static let firstStart = [("first_time", "0"), ("display_mode", "1"), ("number_of_ragdolls", "2"), ("max_simultaneous_sound_event_count", "3"), ("texture_filtering", "3"), ("shader_quality", "1"),
        ("terrain_quality", "1"), ("particle_quality", "1"), ("particle_detail", "1"), ("lighting_quality", "2"), ("decal_quality", "2"), ("water_quality", "1"), ("shadowmap_type", "2"), ("shadowmap_filtering", "1"), ("animation_sampling_quality", "0"), ("enable_cloth_simulation", "1"), ("enable_flora_sway", "1"), ("enable_gpu_particle", "1"),
        ("postfx_dof", "1"), ("postfx_sssss", "1"), ("postfx_bloom", "1"), ("postfx_sunshafts", "1"), ("postfx_grain", "1")]
    /// The game's own names for its languages, by the app's language codes.
    static let languages = ["en": "English", "tr": "Türkçe", "de": "Deutsch", "fr": "Français", "it": "Italiano", "es": "Español (LA)", "pt-BR": "Português (BR)", "pl": "Polski", "ru": "Русский", "ja": "日本語", "ko": "한국어", "zh-Hans": "简体中文", "zh-Hant": "繁體中文"]

    /// Writes the settings before the very first start. Without `first_time = 0` the game replaces them with its own choice: smoothing
    /// that shakes, and motion blur. Does nothing once the game has files of its own.
    public func prepareFirstStart(_ paths: Paths, mac: MacInfo, language: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: paths.engineConfig.deletingLastPathComponent(), withIntermediateDirectories: true)
        func put(_ lines: [String], _ url: URL) throws { if !fm.fileExists(atPath: url.path) { try Data((lines.joined(separator: "\r\n") + "\r\n").utf8).write(to: url, options: .atomic) } }
        let values = Self.firstStart + [("display_width", "\(mac.displayWidth)"), ("display_height", "\(mac.displayHeight)")] + engineValues + Self.fixed
        try put(values.map { "\($0) = \($1)" }, paths.engineConfig)
        try put(["Language=\(Self.languages[language] ?? "English")", "BattleSize=\(battleSize)"], paths.gameConfig)
    }

    /// The game notes 0 when it reaches the menu and 1 when somebody quits it. After a crash or a forced end the 0 stays.
    public static func gameQuitNormally(_ paths: Paths) -> Bool { ConfigFile(paths.engineConfig, separator: " = ")?["safely_exited"].flatMap { Int($0) } == 1 }

    /// The game's own cheat keys. Not part of the presets, so switching it does not count as tuning.
    public static func cheats(_ paths: Paths) -> Bool? { ConfigFile(paths.engineConfig, separator: " = ").map { $0["cheat_mode"].flatMap { Int($0) } ?? 0 != 0 } }
    public static func setCheats(_ on: Bool, _ paths: Paths) throws { if var f = ConfigFile(paths.engineConfig, separator: " = ") { f["cheat_mode"] = on ? "1" : "0"; try f.save() } }

    /// Returns false when the game has not created its files yet: that happens on its first start.
    @discardableResult
    public func write(_ paths: Paths) throws -> Bool {
        guard var engine = ConfigFile(paths.engineConfig, separator: " = "), var game = ConfigFile(paths.gameConfig, separator: "=") else { return false }
        for (k, v) in engineValues + Self.fixed { engine[k] = v }
        game["BattleSize"] = "\(battleSize)"
        try engine.save(); try game.save(); return true
    }
}

/// `key = value` lines, kept byte for byte except the values that change. The game writes CRLF and repeats some keys.
struct ConfigFile {
    private let url: URL, separator: String
    private var lines: [String]
    init?(_ url: URL, separator: String) {
        guard let data = try? Data(contentsOf: url) else { return nil }
        self.url = url; self.separator = separator; lines = String(decoding: data, as: UTF8.self).components(separatedBy: "\r\n")
        if lines.count == 1 { lines = lines[0].components(separatedBy: "\n") }
    }
    subscript(_ key: String) -> String? {
        get { lines.first { $0.trimmingPrefix("\u{FEFF}").hasPrefix(key + separator) }.map { String($0.trimmingPrefix("\u{FEFF}").dropFirst(key.count + separator.count)) } }
        set {
            guard let newValue else { return }; var found = false
            for i in lines.indices where lines[i].hasPrefix(key + separator) { lines[i] = key + separator + newValue; found = true }
            if !found { lines.insert(key + separator + newValue, at: lines.last == "" ? lines.count - 1 : lines.count) }
        }
    }
    func save() throws { try Data(lines.joined(separator: "\r\n").utf8).write(to: url, options: .atomic) }
}
