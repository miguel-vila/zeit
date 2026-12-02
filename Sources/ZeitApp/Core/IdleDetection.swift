import Foundation
import IOKit

/// Detects system idle time using IOKit
enum IdleDetection {
    /// Get the system idle time in seconds
    /// Returns nil if unable to determine
    static func getIdleTimeSeconds() -> Double? {
        var iterator: io_iterator_t = 0

        let result = IOServiceGetMatchingServices(
            kIOMainPortDefault,
            IOServiceMatching("IOHIDSystem"),
            &iterator
        )

        guard result == KERN_SUCCESS else {
            return nil
        }

        defer { IOObjectRelease(iterator) }

        let entry = IOIteratorNext(iterator)
        guard entry != 0 else {
            return nil
        }

        defer { IOObjectRelease(entry) }

        var unmanagedDict: Unmanaged<CFMutableDictionary>?

        guard IORegistryEntryCreateCFProperties(
            entry,
            &unmanagedDict,
            kCFAllocatorDefault,
            0
        ) == KERN_SUCCESS else {
            return nil
        }

        guard let dict = unmanagedDict?.takeRetainedValue() as? [String: Any] else {
            return nil
        }

        // HIDIdleTime is in nanoseconds
        guard let idleTimeNS = dict["HIDIdleTime"] as? Int64 else {
            return nil
        }

        // Convert nanoseconds to seconds
        return Double(idleTimeNS) / 1_000_000_000.0
    }

    /// How long input must have been idle for a tick to record idle instead
    /// of capturing the screen.
    static let thresholdSeconds: Double = 300

    /// The reading when input has been idle past `thresholdSeconds`, or `nil`
    /// when the machine is in use.
    ///
    /// One call answers both questions a tick asks — whether to capture at
    /// all, and what to record if not — so the threshold cannot be applied in
    /// one place and the reading taken in another.
    ///
    /// A reading that cannot be taken reads as in use, so a machine whose HID
    /// timer is unreadable is still captured and classified rather than
    /// recorded as idle it was never known to be.
    static var idleSeconds: Int? {
        guard let idleTime = getIdleTimeSeconds(), idleTime > thresholdSeconds else {
            return nil
        }
        return Int(idleTime)
    }
}
