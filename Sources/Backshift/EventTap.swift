import CoreGraphics
import Foundation

/// Sees key presses before apps do. It runs on the main run loop and returns quickly, so typing
/// never waits on anything slow.
final class EventTap {
    /// Tags on events Backshift posts, so it can tell them from the user's.
    enum Tag: Int64 {
        case typed = 0x4253_0001     // our own typing: pass through untouched
        case replay = 0x4253_0002    // the user's key, held during a fix and now released
        case fence = 0x4253_0003     // everything posted before this has arrived
    }

    /// Return nil to swallow the event.
    var handler: (CGEventType, CGEvent) -> CGEvent? = { $1 }
    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    var isRunning: Bool { port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func start() -> Bool {
        guard port == nil else { return true }
        let types: [CGEventType] = [
            .keyDown, .keyUp, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let callback: CGEventTapCallBack = { _, type, event, info in
            let tap = Unmanaged<EventTap>.fromOpaque(info!).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let port = tap.port { CGEvent.tapEnable(tap: port, enable: true) }
                return Unmanaged.passUnretained(event)
            }
            guard let out = tap.handler(type, event) else { return nil }
            return out === event ? Unmanaged.passUnretained(event) : Unmanaged.passRetained(out)
        }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask, callback: callback,
            userInfo: Unmanaged.passUnretained(self).toOpaque())
        else { return false }
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        self.port = port
        self.source = source
        return true
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        if let port {
            CGEvent.tapEnable(tap: port, enable: false)
            CFMachPortInvalidate(port)
        }
        port = nil
        source = nil
    }
}

extension CGEvent {
    var tag: EventTap.Tag? {
        get { EventTap.Tag(rawValue: getIntegerValueField(.eventSourceUserData)) }
        set { setIntegerValueField(.eventSourceUserData, value: newValue?.rawValue ?? 0) }
    }
}
