import Foundation
import Network
import os

/// Whether this Mac has a way out at all. engine.sh finds out whether it leads to Steam.
enum Reach {
    private static let state = OSAllocatedUnfairLock(initialState: true)      // yes until macOS says no
    private static let monitor: NWPathMonitor = {
        let m = NWPathMonitor(); m.pathUpdateHandler = { p in state.withLock { $0 = p.status == .satisfied } }
        m.start(queue: .global(qos: .utility)); return m
    }()
    static func watch() { _ = monitor }
    static var isThere: Bool { ProcessInfo.processInfo.environment["STEAM_NET"].map { $0 == "up" } ?? state.withLock { $0 } }      // for tests, as in engine.sh
}
