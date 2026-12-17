import AppKit
import IOBluetooth

/// Reports Bluetooth audio devices as they connect, with battery when the device shares it.
/// Battery comes from undocumented IOBluetoothDevice properties; each is checked before use.
@MainActor
final class BluetoothMonitor: NSObject, ObservableObject {
    struct Device: Equatable {
        var name: String
        var symbol: String
        var battery: Int?
    }

    @Published private(set) var current: Device?
    var onConnect: (() -> Void)?
    var onLowBattery: (() -> Void)?

    private var connectToken: IOBluetoothUserNotification?
    private var connected: [String: IOBluetoothDevice] = [:]
    private var warned: Set<String> = []
    private var startedAt = Date.distantPast
    private var timer: Timer?

    func start() {
        guard connectToken == nil else { return }
        startedAt = Date()
        connectToken = IOBluetoothDevice.register(forConnectNotifications: self, selector: #selector(didConnect(_:device:)))
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkLowBattery() }
        }
    }

    func stop() {
        connectToken?.unregister()
        connectToken = nil
        timer?.invalidate()
        connected.removeAll()
    }

    @objc private func didConnect(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        guard device.deviceClassMajor == 4, let address = device.addressString, connected[address] == nil else { return }
        connected[address] = device
        device.register(forDisconnectNotification: self, selector: #selector(didDisconnect(_:device:)))
        // Devices already connected at launch are reported too; only new ones deserve an alert.
        guard Date().timeIntervalSince(startedAt) > 3 else { return }
        current = describe(device)
        onConnect?()
        // Battery usually arrives a few seconds after the connection.
        for delay in [1.0, 2, 3, 4] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.connected[address] != nil else { return }
                let updated = self.describe(device)
                if updated != self.current { self.current = updated }
            }
        }
    }

    @objc private func didDisconnect(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        note.unregister()
        guard let address = device.addressString else { return }
        connected[address] = nil
        warned.remove(address)
    }

    private func checkLowBattery() {
        guard Prefs.connectivityWarn.value else { return }
        for (address, device) in connected {
            let info = describe(device)
            guard let level = info.battery else { continue }
            if Double(level) > Prefs.connectivityThreshold.value { warned.remove(address); continue }
            guard warned.insert(address).inserted else { continue }
            current = info
            onLowBattery?()
        }
    }

    private func describe(_ d: IOBluetoothDevice) -> Device {
        Device(name: d.name ?? "Fone", symbol: Self.symbol(for: d), battery: Self.battery(of: d))
    }

    private static func number(_ d: IOBluetoothDevice, _ key: String) -> Int? {
        guard d.responds(to: NSSelectorFromString(key)), let n = d.value(forKey: key) as? Int, n > 0 else { return nil }
        return n
    }

    private static func battery(of d: IOBluetoothDevice) -> Int? {
        let buds = ["batteryPercentLeft", "batteryPercentRight"].compactMap { number(d, $0) }
        let level = buds.min() ?? number(d, "batteryPercentSingle") ?? number(d, "batteryPercentCombined")
            ?? number(d, "headsetBattery")
        return level.flatMap { (1...100).contains($0) ? $0 : nil }
    }

    private static func symbol(for d: IOBluetoothDevice) -> String {
        let byProduct: [Int: String] = [
            0x2002: "airpods", 0x200F: "airpods", 0x2013: "airpods.gen3", 0x2019: "airpods.gen4", 0x201B: "airpods.gen4",
            0x200E: "airpods.pro", 0x2014: "airpods.pro", 0x2024: "airpods.pro", 0x2027: "airpods.pro",
            0x200A: "airpods.max", 0x201F: "airpods.max",
        ]
        let name = (d.name ?? "").lowercased()
        let guess = number(d, "productID").flatMap { byProduct[$0] }
            ?? (name.contains("airpods max") ? "airpods.max" : name.contains("airpods pro") ? "airpods.pro"
                : name.contains("airpods") ? "airpods" : name.contains("buds") ? "earbuds" : "headphones")
        return NSImage(systemSymbolName: guess, accessibilityDescription: nil) == nil ? "headphones" : guess
    }

    /// Debug: fills in a sample device.
    func preview() { current = Device(name: "AirPods Pro", symbol: "airpods.pro", battery: 82) }
}
