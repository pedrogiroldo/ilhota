import AppKit

@MainActor
final class TimerController: ObservableObject {
    @Published private(set) var endDate: Date?
    @Published private(set) var total: TimeInterval = 0

    var onFinish: (() -> Void)?
    private var ticker: Timer?

    var isRunning: Bool { endDate != nil }

    func remaining(at date: Date = Date()) -> TimeInterval {
        guard let endDate else { return 0 }
        return max(0, endDate.timeIntervalSince(date))
    }

    func start(minutes: Double) {
        total = minutes * 60
        endDate = Date().addingTimeInterval(total)
        schedule()
    }

    func add(seconds: TimeInterval) {
        guard let e = endDate else { start(minutes: seconds / 60); return }
        endDate = e.addingTimeInterval(seconds)
        total += seconds
        schedule()
    }

    func cancel() {
        ticker?.invalidate()
        endDate = nil
    }

    private func schedule() {
        ticker?.invalidate()
        guard let endDate else { return }
        ticker = Timer(fire: endDate, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finish() }
        }
        RunLoop.main.add(ticker!, forMode: .common)
    }

    private func finish() {
        endDate = nil
        if Prefs.timersSound.value { AlertSound.timer.play() }
        onFinish?()
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t.rounded(.up))
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60)
                         : String(format: "%d:%02d", s / 60, s % 60)
    }
}
