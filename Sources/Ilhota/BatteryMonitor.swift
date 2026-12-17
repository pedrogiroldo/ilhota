import Foundation
import IOKit.ps

/// Battery level and charger state through the public IOPowerSources API.
@MainActor
final class BatteryMonitor: ObservableObject {
    @Published private(set) var level = 100
    @Published private(set) var isCharging = false
    @Published private(set) var onACPower = false
    @Published private(set) var hasBattery = false

    var onPowerSourceChange: (() -> Void)?
    var onLowBattery: (() -> Void)?

    private var started = false
    private var warnedAt: Set<Int> = []

    func start() {
        guard !started else { return }
        started = true
        read()
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let me = Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { me.changed() }
        }, ctx)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        }
    }

    private func changed() {
        let wasAC = onACPower
        read()
        if wasAC != onACPower { onPowerSourceChange?() }
        if onACPower { warnedAt.removeAll(); return }
        guard Prefs.batteryWarn.value else { return }
        let limit = Int(Prefs.batteryThreshold.value)
        for threshold in [limit / 2, limit] where level <= threshold && !warnedAt.contains(threshold) {
            warnedAt.formUnion([limit, threshold])   // jumping straight past both warns once
            onLowBattery?()
            break
        }
    }

    private func read() {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        for ps in list {
            guard let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            hasBattery = true
            let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = d[kIOPSMaxCapacityKey] as? Int ?? 100
            level = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
            isCharging = d[kIOPSIsChargingKey] as? Bool ?? false
            onACPower = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        }
    }
}
