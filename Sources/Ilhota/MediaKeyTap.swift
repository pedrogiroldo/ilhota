import AppKit
import ApplicationServices

/// Intercepts system-defined media key events (volume, mute, brightness) with a
/// CGEventTap. Consuming the event keeps macOS from showing its own HUD.
/// Requires the Accessibility permission.
final class MediaKeyTap {
    /// (keyCode, isDown, isRepeat, modifiers) -> consumed
    var handler: (@MainActor (Int, Bool, Bool, NSEvent.ModifierFlags) -> Bool)?
    fileprivate var tap: CFMachPort?

    var isRunning: Bool { tap != nil }

    @discardableResult
    func start() -> Bool {
        if tap != nil { return true }
        guard AXIsProcessTrusted() else { return false }

        let mask = CGEventMask(1 << 14) // NX_SYSDEFINED
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
                                          options: .defaultTap, eventsOfInterest: mask,
                                          callback: mediaKeyCallback, userInfo: refcon) else { return false }
        self.tap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }
}

private func mediaKeyCallback(proxy: CGEventTapProxy, type: CGEventType, event: CGEvent,
                               refcon: UnsafeMutableRawPointer?) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let me = Unmanaged<MediaKeyTap>.fromOpaque(refcon).takeUnretainedValue()

    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
        if let t = me.tap { CGEvent.tapEnable(tap: t, enable: true) }
        return Unmanaged.passUnretained(event)
    }
    guard type.rawValue == 14, let ns = NSEvent(cgEvent: event), ns.subtype.rawValue == 8 else {
        return Unmanaged.passUnretained(event)
    }
    let data1 = ns.data1
    let code = (data1 & 0xFFFF_0000) >> 16
    let flags = data1 & 0xFFFF
    let isDown = ((flags & 0xFF00) >> 8) == 0x0A
    let isRepeat = (flags & 0x1) == 1
    let mods = ns.modifierFlags

    let consumed = MainActor.assumeIsolated { me.handler?(code, isDown, isRepeat, mods) ?? false }
    return consumed ? nil : Unmanaged.passUnretained(event)
}
