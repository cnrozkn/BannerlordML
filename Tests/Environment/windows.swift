// Prints the number of the first window on the screen that belongs to Wine and is at least WIDTH points wide: windows WIDTH
import CoreGraphics

let width = Double(CommandLine.arguments.dropFirst().first ?? "") ?? 0
for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? [] {
    let owner = w[kCGWindowOwnerName as String] as? String ?? "", size = w[kCGWindowBounds as String] as? [String: Double] ?? [:]
    if ["wine", "steam"].contains(where: owner.lowercased().contains), (size["Width"] ?? 0) >= width, (size["Height"] ?? 0) >= 400 { print(w[kCGWindowNumber as String] ?? 0); break }
}
