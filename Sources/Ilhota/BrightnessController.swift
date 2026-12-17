import CoreGraphics
import Foundation

/// Built-in display brightness through the private DisplayServices framework
/// (the same calls the system brightness keys end up in).
@MainActor
final class BrightnessController: ObservableObject {
    @Published private(set) var brightness: Float = 0.5

    private typealias GetFn = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetFn = @convention(c) (CGDirectDisplayID, Float) -> Int32

    private let getFn: GetFn?
    private let setFn: SetFn?
    private let display: CGDirectDisplayID?

    init() {
        let h = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW)
        getFn = h.flatMap { dlsym($0, "DisplayServicesGetBrightness") }.map { unsafeBitCast($0, to: GetFn.self) }
        setFn = h.flatMap { dlsym($0, "DisplayServicesSetBrightness") }.map { unsafeBitCast($0, to: SetFn.self) }

        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        display = ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
        read()
    }

    var isAvailable: Bool { getFn != nil && setFn != nil && display != nil }

    private func read() {
        guard let getFn, let display else { return }
        var b: Float = 0
        if getFn(display, &b) == 0 { brightness = b }
    }

    func step(up: Bool, fine: Bool) {
        guard let setFn, let display else { return }
        read() // auto-brightness may have moved it
        let step: Float = fine ? 1 / 64 : 1 / 16
        var target = ((brightness + (up ? step : -step)) / step).rounded() * step
        target = min(max(target, 0), 1)
        _ = setFn(display, target)
        brightness = target
    }
}
