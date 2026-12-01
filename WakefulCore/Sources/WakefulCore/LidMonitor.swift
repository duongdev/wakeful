import Foundation
import IOKit

/// Calls `onClose` on the main queue each time the lid closes.
public final class LidMonitor {
    /// `kIOPMMessageClamshellStateChange`: `iokit_family_msg(sub_iokit_powermanagement, 0x100)`.
    private static let clamshellStateChange: UInt32 = 0xE003_4100
    private let port = IONotificationPortCreate(kIOMainPortDefault)
    private var notification: io_object_t = 0
    private let onClose: @MainActor () -> Void

    public init(onClose: @escaping @MainActor () -> Void) {
        self.onClose = onClose
        IONotificationPortSetDispatchQueue(port, .main)
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        defer { IOObjectRelease(root) }
        IOServiceAddInterestNotification(port, root, kIOGeneralInterest, { refcon, _, type, argument in
            guard type == LidMonitor.clamshellStateChange, let refcon,
                  Int(bitPattern: argument) & Int(kClamshellStateBit) != 0 else { return }
            let address = UInt(bitPattern: refcon)
            MainActor.assumeIsolated {
                Unmanaged<LidMonitor>.fromOpaque(UnsafeRawPointer(bitPattern: address)!).takeUnretainedValue().onClose()
            }
        }, Unmanaged.passUnretained(self).toOpaque(), &notification)
    }

    deinit {
        IOObjectRelease(notification)
        IONotificationPortDestroy(port)
    }
}
