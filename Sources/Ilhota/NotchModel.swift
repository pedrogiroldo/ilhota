import AppKit
import Combine
import SwiftUI

enum Peek: Equatable {
    case volume, brightness, power, lowBattery, track, timerDone, device, deviceLow, focus, event

    /// Peeks that drop below the notch with a line of text.
    var isTall: Bool { self == .track || self == .event }
}

/// Pages of the open island, cycled by swiping down.
enum Page: CaseIterable { case player, calendar, timers }

enum SkipHint { case previous, next }

enum NotchMode: Equatable {
    case idle
    case music
    case timer
    case peek(Peek)
    case expanded
}

/// Layout constants, tuned by measuring screen recordings on a
/// 14" MacBook (notch 179 x 32 pt). All values are in points.
enum Metrics {
    static let musicWing: CGFloat = 36          // collapsed live activity wing
    static let timerWing: CGFloat = 64
    static let hudWing: CGFloat = 104
    static let openSize = CGSize(width: 345, height: 174)
    static let skipHint: CGFloat = 30           // extra width on the swiped side
    static let trackPeekSize = CGSize(width: 272, height: 74)
    static let earClosed: CGFloat = 6
    static let earOpen: CGFloat = 18
    static let bottomRadiusClosed: CGFloat = 10
    static let bottomRadiusPeek: CGFloat = 20
    static let bottomRadiusOpen: CGFloat = 38
    static let hoverGrow = CGSize(width: 14, height: 3)

    static let open = Animation.spring(response: 0.34, dampingFraction: 0.8)
    static let close = Animation.spring(response: 0.3, dampingFraction: 0.9)
}

@MainActor
final class NotchModel: ObservableObject {
    let media = MediaController()
    let volume = VolumeController()
    let brightness = BrightnessController()
    let battery = BatteryMonitor()
    let calendar = CalendarController()
    let timer = TimerController()
    let bluetooth = BluetoothMonitor()
    let focus = FocusMonitor()

    @Published private(set) var expanded = false
    @Published var hovering = false
    /// Debug: keep the current state regardless of the mouse (launch with --pin-expanded).
    var pinned = false
    @Published private(set) var peek: Peek?
    /// Physical notch size of the current screen (or a simulated one).
    @Published var notchSize = CGSize(width: 179, height: 32)
    @Published private(set) var page: Page = .player
    @Published private(set) var skipHint: SkipHint?
    private var skipWork: DispatchWorkItem?

    private var peekWork: DispatchWorkItem?
    private var bag = Set<AnyCancellable>()

    init() {
        for publisher in [media.objectWillChange, volume.objectWillChange, brightness.objectWillChange,
                          battery.objectWillChange, calendar.objectWillChange, timer.objectWillChange,
                          bluetooth.objectWillChange, focus.objectWillChange] {
            publisher.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &bag)
        }
        volume.onExternalChange = { [weak self] in
            if Prefs.sound.value { self?.showPeek(.volume, duration: Prefs.soundDuration.value) }
        }
        battery.onPowerSourceChange = { [weak self] in
            if Prefs.battery.value { self?.showPeek(.power, duration: Prefs.batteryDuration.value) }
        }
        battery.onLowBattery = { [weak self] in
            self?.showPeek(.lowBattery, duration: max(4, Prefs.batteryDuration.value))
            if Prefs.batterySound.value { AlertSound.lowBattery.play() }
        }
        media.onTrackChange = { [weak self] in
            guard Prefs.playing.value, Prefs.playingPeek.value else { return }
            self?.showPeek(.track, duration: Prefs.playingPeekDuration.value)
        }
        timer.onFinish = { [weak self] in self?.showPeek(.timerDone, duration: 5) }
        bluetooth.onConnect = { [weak self] in
            self?.showPeek(.device, duration: Prefs.connectivityDuration.value)
        }
        bluetooth.onLowBattery = { [weak self] in
            self?.showPeek(.deviceLow, duration: Prefs.connectivityDuration.value)
            if Prefs.connectivitySound.value { AlertSound.lowBattery.play() }
        }
        focus.onChange = { [weak self] in self?.showPeek(.focus, duration: Prefs.focusDuration.value) }
        calendar.onAnnounce = { [weak self] in
            self?.showPeek(.event, duration: Prefs.calendarDuration.value)
            if Prefs.calendarSound.value { AlertSound.event.play() }
        }
        NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.applyPreferences()
                self?.objectWillChange.send()
            }
            .store(in: &bag)
        media.$isPlaying.removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.applyPreferences() }
            .store(in: &bag)
    }

    /// Starts or stops the sources that only run while their setting is on.
    func applyPreferences() {
        Prefs.connectivity.value ? bluetooth.start() : bluetooth.stop()
        Prefs.focus.value ? focus.start() : focus.stop()
        LiveSpectrum.shared.setRunning(Prefs.playing.value && Prefs.liveWaveform.value && media.isPlaying)
    }

    var pages: [Page] {
        let on = Page.allCases.filter {
            switch $0 {
            case .player: return Prefs.playing.value
            case .calendar: return Prefs.calendar.value
            case .timers: return Prefs.timers.value
            }
        }
        return on.isEmpty ? [.player] : on
    }

    var mode: NotchMode {
        if expanded { return .expanded }
        if let peek { return .peek(peek) }
        if timer.isRunning { return .timer }
        if media.isPlaying && media.hasMedia && Prefs.playing.value { return .music }
        return .idle
    }

    func wingWidth(for mode: NotchMode) -> CGFloat {
        switch mode {
        case .idle, .expanded: return 0
        case .music: return Metrics.musicWing
        case .timer: return Metrics.timerWing
        case .peek(let p):
            switch p {
            case .volume, .brightness: return Metrics.hudWing
            case .power, .lowBattery: return 104
            case .device, .deviceLow, .focus: return 92
            case .track, .event: return (Metrics.trackPeekSize.width - notchSize.width) / 2
            case .timerDone: return 84
            }
        }
    }

    var currentSize: CGSize {
        let m = mode
        switch m {
        case .expanded:
            return Metrics.openSize
        case .peek(let p) where p.isTall:
            return CGSize(width: max(Metrics.trackPeekSize.width, notchSize.width + 2 * 46),
                          height: Metrics.trackPeekSize.height)
        default:
            let grow = hovering && (m == .idle || m == .music || m == .timer)
            return CGSize(width: notchSize.width + 2 * wingWidth(for: m) + (grow ? Metrics.hoverGrow.width : 0),
                          height: notchSize.height + (grow ? Metrics.hoverGrow.height : 0))
        }
    }

    var earRadius: CGFloat { mode == .expanded ? Metrics.earOpen : Metrics.earClosed }

    var bottomRadius: CGFloat {
        switch mode {
        case .expanded: return Metrics.bottomRadiusOpen
        case .peek(let p) where p.isTall: return Metrics.bottomRadiusPeek
        default: return Metrics.bottomRadiusClosed
        }
    }

    func showPeek(_ p: Peek, duration: TimeInterval = 1.6) {
        guard !expanded else { return }
        peekWork?.cancel()
        withAnimation(Metrics.open) { peek = p }
        let work = DispatchWorkItem { [weak self] in
            withAnimation(Metrics.close) { self?.peek = nil }
        }
        peekWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
    }

    func setExpanded(_ value: Bool) {
        guard expanded != value else { return }
        if value {
            peekWork?.cancel()
            peek = nil
            let preferred: Page = timer.isRunning ? .timers : media.hasMedia ? .player : .calendar
            page = pages.contains(preferred) ? preferred : pages[0]
            Haptics.tap()
        }
        withAnimation(value ? Metrics.open : Metrics.close) { expanded = value }
    }

    func nextPage() {
        let pages = pages
        guard pages.count > 1 else { return }
        show(pages[((pages.firstIndex(of: page) ?? -1) + 1) % pages.count])
    }

    func show(_ p: Page) {
        Haptics.tap()
        withAnimation(Metrics.open) { page = p }
    }

    /// Skips a track and stretches the closed island toward the swipe.
    func skip(_ hint: SkipHint) {
        Haptics.tap()
        if hint == .next { media.next() } else { media.previous() }
        guard !expanded else { return }
        skipWork?.cancel()
        withAnimation(Metrics.open) { skipHint = hint }
        let work = DispatchWorkItem { [weak self] in withAnimation(Metrics.close) { self?.skipHint = nil } }
        skipWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7, execute: work)
    }

    /// Debug: shows the hint without changing the track.
    func previewSkipHint() { withAnimation(Metrics.open) { skipHint = .next } }

    func toggleExpanded() { setExpanded(!expanded) }
}

enum Haptics {
    static func tap() {
        guard Prefs.haptics.value else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
}
