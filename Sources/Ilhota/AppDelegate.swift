import AppKit
import ApplicationServices

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let model = NotchModel()
    private var panel: NotchPanel?
    private var statusItem: NSStatusItem?
    private let keyTap = MediaKeyTap()
    private var axTimer: Timer?
    private var termSource: DispatchSourceSignal?
    private let settings = SettingsWindow()
    private var paused = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        panel = NotchPanel(model: model)
        panel?.orderFrontRegardless()

        if ProcessInfo.processInfo.arguments.contains("--demo") {
            model.media.loadDemo()
            model.calendar.loadDemo()
        } else {
            model.media.start()
            model.calendar.start()
        }
        model.volume.start()
        model.battery.start()

        keyTap.handler = { [weak self] code, down, isRepeat, mods in
            self?.handleKey(code: code, down: down, isRepeat: isRepeat, mods: mods) ?? false
        }
        startKeyTapWhenTrusted()
        setupStatusItem()

        model.applyPreferences()
        watchAlcove()
        terminateCleanlyOnSignal()
        runDebugArguments()
    }

    /// Screenshot hooks, e.g. `--pin-expanded --calendar` or `--peek focus`.
    private func runDebugArguments() {
        let args = ProcessInfo.processInfo.arguments
        guard args.count > 1 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [self] in
            if args.contains("--pin-expanded") {
                model.pinned = true
                model.setExpanded(true)
                if args.contains("--calendar") { model.show(.calendar) }
                if args.contains("--timers") { model.show(.timers) }
            }
            if args.contains("--skip-hint") { model.previewSkipHint() }
            if let i = args.firstIndex(of: "--settings") {
                settings.show(model: model, section: args.dropFirst(i + 1).first.flatMap(SettingsSection.init) ?? .general)
            }
            if let i = args.firstIndex(of: "--peek"), let name = args.dropFirst(i + 1).first {
                let peeks: [String: Peek] = ["track": .track, "volume": .volume, "battery": .lowBattery, "power": .power,
                                             "device": .device, "focus": .focus, "event": .event, "timer": .timerDone]
                model.bluetooth.preview()
                model.focus.preview()
                model.calendar.preview()
                if let peek = peeks[name] { model.showPeek(peek, duration: 30) }
            }
        }
    }

    /// `kill` and the install script send SIGTERM; child processes must go with the app.
    private func terminateCleanlyOnSignal() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
        source.resume()
        termSource = source
    }

    // MARK: Alcove running at the same time

    /// Both apps draw on the notch, so Ilhota steps aside while Alcove is open.
    /// Debug: prints the six waveform levels, or "-" while no sound is being captured.
    private func logSpectrum() {
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { _ in
            let line = LiveSpectrum.shared.current()?.map { String(format: "%.2f", $0) }.joined(separator: " ") ?? "-"
            FileHandle.standardError.write(Data((line + "\n").utf8))
        }
    }

    private var appsObservation: NSKeyValueObservation?

    private func watchAlcove() {
        // The launch and quit notifications skip menu bar apps like Alcove; this list doesn't.
        appsObservation = NSWorkspace.shared.observe(\.runningApplications) { [weak self] _, _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.updatePause() } }
        }
        updatePause()
        if ProcessInfo.processInfo.arguments.contains("--log-spectrum") { logSpectrum() }
    }

    private var alcove: NSRunningApplication? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.henrikruscon.Alcove").first { !$0.isTerminated }
    }

    private func updatePause() {
        let pause = alcove != nil && !ProcessInfo.processInfo.arguments.contains("--ignore-alcove")
        guard pause != paused else { return }
        paused = pause
        statusItem?.button?.appearsDisabled = pause
        if pause { panel?.orderOut(nil) } else { panel?.orderFrontRegardless() }
    }

    @objc private func quitAlcove() { alcove?.terminate() }
    @objc private func openSettings() { settings.show(model: model) }

    func applicationWillTerminate(_ notification: Notification) {
        model.media.stop()
        model.focus.stop()
        model.bluetooth.stop()
    }

    // MARK: Media keys

    private func startKeyTapWhenTrusted() {
        if keyTap.start() { return }
        axTimer?.invalidate()
        axTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { t.invalidate(); return }
                if self.keyTap.start() { t.invalidate() }
            }
        }
    }

    /// Returns true when the key was handled and the system HUD must be suppressed.
    private func handleKey(code: Int, down: Bool, isRepeat: Bool, mods: NSEvent.ModifierFlags) -> Bool {
        guard !paused else { return false }
        let fine = mods.contains(.shift) && mods.contains(.option)
        switch code {
        case 0, 1: // NX_KEYTYPE_SOUND_UP / DOWN
            guard Prefs.sound.value, model.volume.canSetVolume else { return false }
            if down { model.volume.step(up: code == 0, fine: fine); model.showPeek(.volume, duration: Prefs.soundDuration.value) }
            return true
        case 7: // NX_KEYTYPE_MUTE
            guard Prefs.sound.value, model.volume.canSetVolume else { return false }
            if down && !isRepeat { model.volume.toggleMute(); model.showPeek(.volume, duration: Prefs.soundDuration.value) }
            return true
        case 2, 3: // NX_KEYTYPE_BRIGHTNESS_UP / DOWN
            guard Prefs.display.value, model.brightness.isAvailable else { return false }
            if down { model.brightness.step(up: code == 2, fine: fine); model.showPeek(.brightness, duration: Prefs.displayDuration.value) }
            return true
        default:
            return false
        }
    }

    // MARK: Status item

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "capsule.fill", accessibilityDescription: "Ilhota")
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let title = NSMenuItem(title: "Ilhota", action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())

        if paused {
            let note = NSMenuItem(title: "Em pausa: o Alcove está aberto", action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
            menu.addItem(item("Encerrar o Alcove e usar a Ilhota", #selector(quitAlcove)))
            menu.addItem(.separator())
        }
        menu.addItem(item("Ajustes…", #selector(openSettings), key: ","))
        menu.addItem(item("Reiniciar helper de mídia", #selector(restartMedia)))
        menu.addItem(.separator())
        menu.addItem(item("Sair", #selector(quit), key: "q"))
    }

    private func item(_ title: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: title, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    @objc private func restartMedia() { model.media.stop(); model.media.start() }
    @objc private func quit() { NSApp.terminate(nil) }
}
