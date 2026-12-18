import AppKit
import SwiftUI

/// One user setting: its UserDefaults key and the value used until it is changed.
struct Pref<Value> {
    let key: String
    let fallback: Value
    var value: Value { UserDefaults.standard.object(forKey: key) as? Value ?? fallback }
}

enum Prefs {
    static let openOnHover = Pref(key: "openOnHover", fallback: false)
    static let hoverDelay = Pref(key: "hoverDelay", fallback: 0.3)
    static let haptics = Pref(key: "haptics", fallback: true)
    static let blur = Pref(key: "blur", fallback: true)

    static let battery = Pref(key: "battery.enabled", fallback: true)
    static let batteryDuration = Pref(key: "battery.duration", fallback: 3.0)
    static let batteryWarn = Pref(key: "battery.warn", fallback: true)
    static let batteryThreshold = Pref(key: "battery.threshold", fallback: 20.0)
    static let batterySound = Pref(key: "battery.sound", fallback: true)

    static let connectivity = Pref(key: "connectivity.enabled", fallback: true)
    static let connectivityDuration = Pref(key: "connectivity.duration", fallback: 5.0)
    static let connectivityWarn = Pref(key: "connectivity.warn", fallback: true)
    static let connectivityThreshold = Pref(key: "connectivity.threshold", fallback: 20.0)
    static let connectivitySound = Pref(key: "connectivity.sound", fallback: true)

    static let focus = Pref(key: "focus.enabled", fallback: true)
    static let focusDuration = Pref(key: "focus.duration", fallback: 3.0)

    static let display = Pref(key: "display.enabled", fallback: true)
    static let displayDuration = Pref(key: "display.duration", fallback: 1.6)
    static let displayPercent = Pref(key: "display.percent", fallback: false)

    static let sound = Pref(key: "sound.enabled", fallback: true)
    static let soundDuration = Pref(key: "sound.duration", fallback: 1.6)
    static let soundPercent = Pref(key: "sound.percent", fallback: false)

    static let playing = Pref(key: "playing.enabled", fallback: true)
    static let playingPeek = Pref(key: "playing.peek", fallback: true)
    static let playingPeekDuration = Pref(key: "playing.peekDuration", fallback: 3.0)
    static let liveWaveform = Pref(key: "playing.liveWaveform", fallback: false)

    static let calendar = Pref(key: "calendar.enabled", fallback: true)
    static let calendarBefore = Pref(key: "calendar.before", fallback: true)
    static let calendarLead = Pref(key: "calendar.lead", fallback: 10.0)
    static let calendarStart = Pref(key: "calendar.start", fallback: true)
    static let calendarDuration = Pref(key: "calendar.duration", fallback: 6.0)
    static let calendarSound = Pref(key: "calendar.sound", fallback: true)
    static let calendarHidden = Pref(key: "calendar.hidden", fallback: [String]())

    static let timers = Pref(key: "timers.enabled", fallback: true)
    static let timersSound = Pref(key: "timers.sound", fallback: true)
}

extension AppStorage where Value == Bool {
    init(_ pref: Pref<Bool>) { self.init(wrappedValue: pref.fallback, pref.key) }
}
extension AppStorage where Value == Double {
    init(_ pref: Pref<Double>) { self.init(wrappedValue: pref.fallback, pref.key) }
}

/// Alerts use the sounds that ship with macOS.
enum AlertSound: String {
    case lowBattery = "Submarine", event = "Ping", timer = "Glass"
    func play() { NSSound(named: rawValue)?.play() }
}
