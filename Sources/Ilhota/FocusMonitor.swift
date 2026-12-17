import AppKit

/// Follows Focus changes. macOS has no public API for the active mode and its database needs
/// Full Disk Access, but donotdisturbd logs every change, so this follows the system log
/// (administrator accounts can read it without extra permissions).
@MainActor
final class FocusMonitor: ObservableObject {
    @Published private(set) var mode: String?      // identifier; nil when off
    @Published private(set) var lastMode = "com.apple.donotdisturb.mode.default"
    var onChange: (() -> Void)?

    private var process: Process?

    var symbol: String {
        switch lastMode {
        case let m where m.contains("sleep"): return "bed.double.fill"
        case let m where m.contains("driving"): return "car.fill"
        case let m where m.contains("workout"): return "figure.run"
        case let m where m.contains("work"): return "person.lanyardcard.fill"
        case let m where m.contains("personal"): return "person.fill"
        case let m where m.contains("reading"): return "book.closed.fill"
        case let m where m.contains("gaming"): return "gamecontroller.fill"
        case let m where m.contains("mindfulness"): return "apple.meditate"
        case let m where m.contains("reduce-interruptions"): return "apple.intelligence"
        case let m where m.hasSuffix(".default"): return "moon.fill"
        case let m: return Self.customSymbol(m) ?? "moon.fill"
        }
    }

    private static var symbolCache: [String: String?] = [:]

    /// Custom modes are named after their icon without the dots ("…mode.building2fill" is
    /// building.2.fill), so try putting up to three dots back until a real symbol matches.
    static func customSymbol(_ id: String) -> String? {
        if let hit = symbolCache[id] { return hit }
        let name = Array(id.split(separator: ".").last ?? "")
        func search(_ prefix: String, _ from: Int, _ dots: Int) -> String? {
            let whole = prefix + String(name[from...])
            if NSImage(systemSymbolName: whole, accessibilityDescription: nil) != nil { return whole }
            guard dots > 0, from + 1 < name.count else { return nil }
            for i in (from + 1)..<name.count {
                if let s = search(prefix + String(name[from..<i]) + ".", i, dots - 1) { return s }
            }
            return nil
        }
        let found = name.isEmpty || name.count > 40 ? nil : search("", 0, 3)
        symbolCache[id] = found
        return found
    }

    func start() {
        guard process == nil else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/log")
        p.arguments = ["stream", "--style", "compact", "--predicate",
                       "subsystem == \"com.apple.donotdisturb\" AND eventMessage BEGINSWITH \"Delivering active mode update\""]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        let buffer = LineBuffer()
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            guard !chunk.isEmpty else { h.readabilityHandler = nil; return }
            let modes = buffer.append(chunk).compactMap { Self.parse(String(decoding: $0, as: UTF8.self)) }
            guard !modes.isEmpty else { return }
            DispatchQueue.main.async { modes.forEach { self?.apply($0) } }
        }
        do { try p.run(); process = p } catch { process = nil }
    }

    func stop() {
        process?.terminate()
        process = nil
    }

    /// "… activeModeIdentifier=com.apple.focus.work, connection=…" -> identifier, "" when off.
    nonisolated static func parse(_ line: String) -> String? {
        guard line.contains("Delivering active mode update"),
              let r = line.range(of: "activeModeIdentifier=") else { return nil }
        let id = String(line[r.upperBound...].prefix { $0 != "," })
        return id == "(null)" ? "" : id
    }

    private func apply(_ id: String) {
        let new = id.isEmpty ? nil : id
        guard new != mode else { return }       // the daemon logs one line per client
        mode = new
        if let new { lastMode = new }
        onChange?()
    }

    /// Debug: pretends a mode turned on.
    func preview() { mode = lastMode }
}
