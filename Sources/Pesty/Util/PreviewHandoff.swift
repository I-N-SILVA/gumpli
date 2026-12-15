import Foundation
import Darwin

enum PreviewHandoff {
    /// Called before NSApplication exists, so a preview and real instance never
    /// register their windows/shortcuts concurrently. A cancelled quit is bounded.
    static func waitForExit(of parent:pid_t, timeout:TimeInterval = 5) -> Bool {
        guard parent > 1, parent != getpid() else {return false}
        let deadline=Date().addingTimeInterval(timeout)
        while kill(parent,0) == 0, Date() < deadline {Thread.sleep(forTimeInterval:0.05)}
        return kill(parent,0) != 0
    }
}
