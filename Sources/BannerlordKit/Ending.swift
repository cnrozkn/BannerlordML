import Foundation

/// Starts a program and waits for its end.
/// Not `waitUntilExit`: it runs a run loop, and away from the main thread it misses the end of some programs and then waits for ever.
struct Ending: @unchecked Sendable {
    private let process: Process, done = DispatchSemaphore(value: 0)
    init(starting process: Process) throws {
        self.process = process
        process.terminationHandler = { [done] _ in done.signal() }
        try process.run()
    }
    /// Blocks the calling thread. Returns the exit status.
    func wait() -> Int32 { done.wait(); done.signal(); return process.terminationStatus }
}
