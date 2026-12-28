import CryptoKit
import Foundation
import Security

/// Puts a newer version of this app where the running one is.
///
/// What was downloaded is only used when macOS would call it the same app: signed by whoever signed this copy. Everything that can
/// go wrong goes wrong before the last step, and that one swaps the two in a single move, so there is a working app at any moment.
public struct AppUpdate: Sendable {
    public enum Failure: Error, Equatable { case download, wrongFile, needsMacOS(String), place }

    let app: URL
    /// "The same app", in macOS's own words.
    let sameApp: String
    /// For tests: as if macOS had lost `hdiutil attach`.
    var withoutHdiutil = false

    /// Nil when this copy cannot replace itself: it was built on this Mac and has no signer to compare with, it runs from the disk
    /// image or from the read-only place macOS gives an app that was never moved, or somebody else has to install apps here.
    public init?(app: URL = Bundle.main.bundleURL) {
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"), FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path), FileManager.default.isWritableFile(atPath: app.path),
              let signer = Self.signer(of: app) else { return nil }
        self.app = app; sameApp = signer
    }
    init(app: URL, sameApp: String) { self.app = app; self.sameApp = sameApp }

    /// A new version, checked and ready to be put in place.
    public struct Ready: Sendable { let app: URL, folder: URL }

    /// Downloads and checks it. Nothing changes yet.
    public func fetch(_ release: AppRelease) async throws -> Ready {
        guard let file = release.file, let (image, response) = try? await URLSession(configuration: .ephemeral).download(from: file) else { throw Failure.download }
        defer { try? FileManager.default.removeItem(at: image) }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw Failure.download }
        return try await Task.detached { try unpack(image, release) }.value
    }

    /// The part without the internet.
    func unpack(_ image: URL, _ release: AppRelease) throws -> Ready {
        let fm = FileManager.default
        if let wanted = release.sha256 {
            guard let data = try? Data(contentsOf: image, options: .mappedIfSafe), SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == wanted.lowercased() else { throw Failure.wrongFile }
        }
        // On the same disk as the app, because only there two things can change places in one move.
        guard let work = try? fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true) else { throw Failure.place }
        // The image opens elsewhere: nothing can be mounted on a folder of an exFAT disk.
        let disk = fm.temporaryDirectory.appending(path: "BannerlordML-" + UUID().uuidString), new = work.appending(path: "BannerlordML.app")
        defer { try? fm.removeItem(at: disk) }
        do {
            do { try fm.createDirectory(at: disk, withIntermediateDirectories: false) } catch { throw Failure.place }
            guard attach(image, disk) else { throw Failure.wrongFile }
            let source = disk.appending(path: "BannerlordML.app"), isOurs = Self.isValid(source, sameApp), copied = Result { try fm.copyItem(at: source, to: new) }
            detach(disk)
            guard isOurs else { throw Failure.wrongFile }
            // Again, because the copy is what will run. Some disks cannot hold an app the way it was signed, exFAT for one.
            guard case .success = copied, Self.isValid(new, sameApp), let info = Self.info(of: new) else { throw Failure.place }
            guard info["CFBundleShortVersionString"] as? String == release.version else { throw Failure.wrongFile }      // or somebody could hand out an old one of ours
            if let least = info["LSMinimumSystemVersion"] as? String, AppRelease.isNewer(least, than: Self.macOS) { throw Failure.needsMacOS(least) }
        } catch { try? fm.removeItem(at: work); throw error }
        return Ready(app: new, folder: work)
    }

    /// Swaps the two at once. The old version goes to the Trash. The new one runs after `openAgain` and the end of this process.
    public func put(_ new: Ready, trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) throws {
        defer { drop(new) }
        guard renamex_np(new.app.path, app.path, UInt32(RENAME_SWAP)) == 0 else { throw Failure.place }
        try? trash(new.app)      // now the old version; if the Trash does not take it, it goes with the folder it is in
    }
    public func drop(_ new: Ready) { try? FileManager.default.removeItem(at: new.folder) }

    /// Opens the app once this process is gone. Call it right before quitting.
    public func openAgain() {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // `$0` is this process, the rest is for `open`. It gives up after a minute, in case something kept the app from quitting.
        p.arguments = ["-c", #"i=0; while /bin/kill -0 "$0" 2>/dev/null; do i=$((i+1)); [ $i -gt 300 ] && exit; /bin/sleep 0.2; done; exec /usr/bin/open "$@""#, "\(ProcessInfo.processInfo.processIdentifier)"]
            + (ProcessInfo.processInfo.environment["APP_HOME"].map { ["--env", "APP_HOME=\($0)"] } ?? []) + [app.path]
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        try? p.run()
    }

    /// macOS 27 calls the first way deprecated, and older ones may not know the second. An update that cannot open its image could never bring the fix for that.
    private func attach(_ image: URL, _ at: URL) -> Bool {
        !withoutHdiutil && run("/usr/bin/hdiutil", ["attach", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", at.path, image.path])
            || run("/usr/sbin/diskutil", ["image", "attach", "--readOnly", "--mountOptions", "nobrowse", "--mountPoint", at.path, image.path])
    }
    private func detach(_ disk: URL) {
        _ = run("/usr/bin/hdiutil", ["detach", disk.path]) || run("/usr/sbin/diskutil", ["eject", disk.path]) || run("/usr/bin/hdiutil", ["detach", "-force", disk.path])
    }

    // MARK: Signatures

    /// What macOS goes by to tell whether another app is this one. Nil without a developer's signature.
    static func signer(of app: URL) -> String? {
        var code: SecStaticCode?, all: CFDictionary?, rule: SecRequirement?, text: CFString?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &all) == errSecSuccess, (all as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] is String,
              SecCodeCopyDesignatedRequirement(code, [], &rule) == errSecSuccess, let rule, SecRequirementCopyString(rule, [], &text) == errSecSuccess else { return nil }
        return text as String?
    }
    /// Complete, unchanged, and signed as `rule` asks.
    static func isValid(_ app: URL, _ rule: String) -> Bool {
        var code: SecStaticCode?, requirement: SecRequirement?
        guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess, let requirement, SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return false }
        return SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate), requirement) == errSecSuccess
    }

    private static func info(of app: URL) -> [String: Any]? { (try? Data(contentsOf: app.appending(path: "Contents/Info.plist"))).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } }
    private static var macOS: String { let v = ProcessInfo.processInfo.operatingSystemVersion; return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)" }
    private func run(_ tool: String, _ arguments: [String]) -> Bool {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = arguments
        p.standardInput = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
        return (try? Ending(starting: p).wait()) == 0
    }
}
