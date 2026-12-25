// Lists the windows a program shows, and fails if there is no real one. Run: swift scripts/windows.swift PID
import CoreGraphics
import Foundation

let pid = Int(CommandLine.arguments.dropFirst().first ?? "") ?? 0
let all = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
let sizes = all.filter { $0[kCGWindowOwnerPID as String] as? Int == pid }.compactMap { w -> CGSize? in
    guard let bounds = w[kCGWindowBounds as String] as? NSDictionary else { return nil }
    return CGRect(dictionaryRepresentation: bounds)?.size
}
print("Windows of \(pid):", sizes.map { "\(Int($0.width))x\(Int($0.height))" }.joined(separator: ", "))
exit(sizes.contains { $0.width > 600 && $0.height > 400 } ? 0 : 1)
