import ApplicationServices
import CoreBluetooth
import ServiceManagement
import SwiftUI

@MainActor
final class SettingsWindow {
    private var window: NSWindow?

    func show(model: NotchModel, section: SettingsSection = .general) {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 560),
                             styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = "Ajustes da Ilhota"
            w.titlebarAppearsTransparent = true
            w.isReleasedWhenClosed = false
            w.contentViewController = NSHostingController(rootView: SettingsView(model: model, section: section))
            w.setContentSize(NSSize(width: 700, height: 560))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}

enum SettingsSection: String, CaseIterable, Identifiable {
    case general, battery, connectivity, focus, display, sound, playing, calendar, timers
    var id: String { rawValue }

    static let alerts: [SettingsSection] = [.battery, .connectivity, .focus, .display, .sound]
    static let island: [SettingsSection] = [.playing, .calendar, .timers]

    var title: String {
        switch self {
        case .general: "Geral"
        case .battery: "Bateria"
        case .connectivity: "Conectividade"
        case .focus: "Foco"
        case .display: "Brilho"
        case .sound: "Volume"
        case .playing: "Tocando agora"
        case .calendar: "Calendário"
        case .timers: "Timers"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .battery: "bolt.fill"
        case .connectivity: "headphones"
        case .focus: "moon.fill"
        case .display: "sun.max.fill"
        case .sound: "speaker.wave.2.fill"
        case .playing: "play.fill"
        case .calendar: "calendar"
        case .timers: "timer"
        }
    }

    var color: Color {
        switch self {
        case .general: .gray
        case .battery: .green
        case .connectivity: .blue
        case .focus: .indigo
        case .display: .cyan
        case .sound: .pink
        case .playing: .purple
        case .calendar: .red
        case .timers: .orange
        }
    }
}

struct SettingsView: View {
    let model: NotchModel
    @State var section: SettingsSection

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { section }, set: { if let s = $0 { section = s } })) {
                row(.general)
                Section("Avisos") { ForEach(SettingsSection.alerts) { row($0) } }
                Section("Na ilha") { ForEach(SettingsSection.island) { row($0) } }
            }
            .frame(minWidth: 190)
            .navigationSplitViewColumnWidth(min: 190, ideal: 190, max: 190)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            Form { detail }
                .formStyle(.grouped)
                .navigationTitle(section.title)
        }
        .frame(minWidth: 700, minHeight: 560)
    }

    private func row(_ s: SettingsSection) -> some View {
        Label {
            Text(s.title)
        } icon: {
            Image(systemName: s.symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 5.5, style: .continuous).fill(s.color.gradient))
        }
        .tag(s)
    }

    @ViewBuilder private var detail: some View {
        switch section {
        case .general: GeneralSettings(model: model)
        case .battery: BatterySettings()
        case .connectivity: ConnectivitySettings()
        case .focus: FocusSettings()
        case .display: DisplaySettings()
        case .sound: SoundSettings()
        case .playing: PlayingSettings()
        case .calendar: CalendarSettings(calendar: model.calendar)
        case .timers: TimersSettings()
        }
    }
}

// MARK: - Building blocks

private struct FooterText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ValueSlider: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let format: (Double) -> String

    static func seconds(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double> = 1...8) -> ValueSlider {
        ValueSlider(title: title, value: value, range: range, step: 0.5) {
            $0.formatted(.number.precision(.fractionLength(1))) + " s"
        }
    }

    static func percent(_ title: String, _ value: Binding<Double>) -> ValueSlider {
        ValueSlider(title: title, value: value, range: 5...50, step: 5) { "\(Int($0))%" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(title) { Text(format(value)).monospacedDigit() }
            Slider(value: $value, in: range, step: step) { Text(title) }.labelsHidden()
        }
    }
}

private struct SoundToggle: View {
    let title: String
    let sound: AlertSound
    @Binding var isOn: Bool

    var body: some View {
        Toggle(isOn: $isOn) {
            HStack(spacing: 6) {
                Text(title)
                Button { sound.play() } label: { Image(systemName: "play.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Ouvir")
            }
        }
    }
}

private struct PermissionRow: View {
    let title: String
    let reason: String
    let granted: Bool
    let action: () -> Void

    var body: some View {
        LabeledContent {
            if granted {
                Label("Permitido", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Permitir…", action: action)
            }
        } label: {
            Text(title)
            Text(reason)
        }
    }
}

@MainActor
enum Permissions {
    static func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
    }
    static func openPrivacy(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

// MARK: - Sections

private struct GeneralSettings: View {
    let model: NotchModel
    @AppStorage(Prefs.openOnHover) var openOnHover
    @AppStorage(Prefs.hoverDelay) var hoverDelay
    @AppStorage(Prefs.haptics) var haptics
    @AppStorage(Prefs.blur) var blur
    @State private var login = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?
    @State private var accessibility = AXIsProcessTrusted()
    @State private var calendarAccess = false
    @State private var bluetooth = CBManager.authorization == .allowedAlways

    var body: some View {
        Section {
            Toggle("Abrir ao iniciar sessão", isOn: Binding(get: { login }, set: setLogin))
            if let loginError { Text(loginError).foregroundStyle(.red) }
        }
        Section("Comportamento") {
            Toggle("Abrir ao passar o mouse", isOn: $openOnHover)
            if openOnHover { ValueSlider.seconds("Espera antes de abrir", $hoverDelay, 0...2) }
            Toggle("Resposta tátil", isOn: $haptics)
            Toggle("Desfocar o fundo em volta da ilha", isOn: $blur)
        }
        Section("Permissões opcionais") {
            PermissionRow(title: "Acessibilidade", reason: "Esconde o aviso de volume e brilho do macOS.",
                          granted: accessibility) { Permissions.requestAccessibility() }
            PermissionRow(title: "Calendário", reason: "Mostra e avisa dos seus eventos.",
                          granted: calendarAccess) {
                model.calendar.requestAccess()
                Permissions.openPrivacy("Privacy_Calendars")
            }
            PermissionRow(title: "Bluetooth", reason: "Avisa quando um fone conecta.",
                          granted: bluetooth) { Permissions.openPrivacy("Privacy_Bluetooth") }
        }
        .task {
            // macOS doesn't tell us when a permission changes, so look while the page is open.
            while !Task.isCancelled {
                accessibility = AXIsProcessTrusted()
                calendarAccess = model.calendar.hasAccess
                bluetooth = CBManager.authorization == .allowedAlways
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        login = SMAppService.mainApp.status == .enabled
    }
}

private struct BatterySettings: View {
    @AppStorage(Prefs.battery) var enabled
    @AppStorage(Prefs.batteryDuration) var duration
    @AppStorage(Prefs.batteryWarn) var warn
    @AppStorage(Prefs.batteryThreshold) var threshold
    @AppStorage(Prefs.batterySound) var sound

    var body: some View {
        Section {
            Toggle("Avisar ao ligar e desligar o carregador", isOn: $enabled)
            ValueSlider.seconds("Duração", $duration)
        }
        Section {
            Toggle("Avisar com bateria fraca", isOn: $warn)
            Group {
                ValueSlider.percent("Limite", $threshold)
                SoundToggle(title: "Tocar som", sound: .lowBattery, isOn: $sound)
            }
            .disabled(!warn)
        } footer: { FooterText("O aviso se repete na metade do limite.") }
    }
}

private struct ConnectivitySettings: View {
    @AppStorage(Prefs.connectivity) var enabled
    @AppStorage(Prefs.connectivityDuration) var duration
    @AppStorage(Prefs.connectivityWarn) var warn
    @AppStorage(Prefs.connectivityThreshold) var threshold
    @AppStorage(Prefs.connectivitySound) var sound

    var body: some View {
        Section {
            Toggle("Avisar quando um fone conectar", isOn: $enabled)
            ValueSlider.seconds("Duração", $duration).disabled(!enabled)
        }
        Section {
            Toggle("Avisar com bateria do fone fraca", isOn: $warn)
            Group {
                ValueSlider.percent("Limite", $threshold)
                SoundToggle(title: "Tocar som", sound: .lowBattery, isOn: $sound)
            }
            .disabled(!warn)
        } footer: { FooterText("Alguns fones não informam a bateria ao Mac.") }
        .disabled(!enabled)
    }
}

private struct FocusSettings: View {
    @AppStorage(Prefs.focus) var enabled
    @AppStorage(Prefs.focusDuration) var duration

    var body: some View {
        Section {
            Toggle("Avisar quando o Foco mudar", isOn: $enabled)
            ValueSlider.seconds("Duração", $duration).disabled(!enabled)
        }
    }
}

private struct DisplaySettings: View {
    @AppStorage(Prefs.display) var enabled
    @AppStorage(Prefs.displayDuration) var duration
    @AppStorage(Prefs.displayPercent) var percent

    var body: some View {
        Section {
            Toggle("Mostrar o brilho na ilha", isOn: $enabled)
            Group {
                ValueSlider.seconds("Duração", $duration)
                Toggle("Mostrar porcentagem", isOn: $percent)
            }
            .disabled(!enabled)
        } footer: { FooterText("Só funciona com a Acessibilidade permitida, em Geral.") }
    }
}

private struct SoundSettings: View {
    @AppStorage(Prefs.sound) var enabled
    @AppStorage(Prefs.soundDuration) var duration
    @AppStorage(Prefs.soundPercent) var percent

    var body: some View {
        Section {
            Toggle("Mostrar o volume na ilha", isOn: $enabled)
            Group {
                ValueSlider.seconds("Duração", $duration)
                Toggle("Mostrar porcentagem", isOn: $percent)
            }
            .disabled(!enabled)
        } footer: {
            FooterText("Sem a Acessibilidade, o aviso do macOS aparece junto.")
        }
    }
}

private struct PlayingSettings: View {
    @AppStorage(Prefs.playing) var enabled
    @AppStorage(Prefs.playingPeek) var peek
    @AppStorage(Prefs.playingPeekDuration) var duration
    @AppStorage(Prefs.liveWaveform) var live
    @State private var audioCapture = AudioCapturePermission.isGranted

    var body: some View {
        Section { Toggle("Mostrar a música na ilha", isOn: $enabled) }
        Section {
            Toggle("Mostrar o título quando a faixa mudar", isOn: $peek)
            ValueSlider.seconds("Duração", $duration).disabled(!peek)
        }
        .disabled(!enabled)
        Section {
            Toggle("Waveform com o som real", isOn: $live)
            if live {
                PermissionRow(title: "Gravação do áudio do sistema", reason: "Usada só para mover as barras.",
                              granted: audioCapture) { Permissions.openPrivacy("Privacy_ScreenCapture") }
                    .task {
                        while !Task.isCancelled {
                            audioCapture = AudioCapturePermission.isGranted
                            try? await Task.sleep(for: .seconds(2))
                        }
                    }
            }
        } footer: {
            FooterText("O macOS pede permissão para gravar o áudio do sistema. O som é analisado na hora e nada é guardado. Sem a permissão, as barras seguem uma animação.")
        }
        .disabled(!enabled)
    }
}

private struct CalendarSettings: View {
    @ObservedObject var calendar: CalendarController
    @AppStorage(Prefs.calendar) var enabled
    @AppStorage(Prefs.calendarBefore) var before
    @AppStorage(Prefs.calendarLead) var lead
    @AppStorage(Prefs.calendarStart) var start
    @AppStorage(Prefs.calendarDuration) var duration
    @AppStorage(Prefs.calendarSound) var sound

    var body: some View {
        Section { Toggle("Mostrar o calendário na ilha", isOn: $enabled) }
        Section("Avisos") {
            Toggle("Antes do evento", isOn: $before)
            ValueSlider(title: "Antecedência", value: $lead, range: 5...60, step: 5) { "\(Int($0)) min" }.disabled(!before)
            Toggle("Quando o evento começar", isOn: $start)
            ValueSlider.seconds("Duração", $duration, 2...12)
            SoundToggle(title: "Tocar som", sound: .event, isOn: $sound)
        }
        .disabled(!enabled)
        if calendar.hasAccess {
            ForEach(accounts, id: \.self) { account in
                Section {
                    ForEach(calendar.calendars.filter { $0.account == account }) { c in
                        Toggle(isOn: Binding(get: { calendar.isShown(c) }, set: { calendar.setShown($0, c) })) {
                            HStack(spacing: 8) {
                                Circle().fill(Color(nsColor: c.color)).frame(width: 10, height: 10)
                                Text(c.title)
                            }
                        }
                    }
                } header: {
                    Text(account == accounts.first ? "Calendários · \(account)" : account)
                } footer: {
                    if account == accounts.last {
                        FooterText("Os eventos dos calendários desligados não aparecem na ilha nem geram avisos.")
                    }
                }
            }
            .disabled(!enabled)
        } else {
            Section("Calendários") {
                FooterText("Permita o acesso ao Calendário em Geral para escolher quais calendários aparecem.")
            }
        }
    }

    private var accounts: [String] {
        var seen = Set<String>()
        return calendar.calendars.map(\.account).filter { seen.insert($0).inserted }
    }
}

private struct TimersSettings: View {
    @AppStorage(Prefs.timers) var enabled
    @AppStorage(Prefs.timersSound) var sound

    var body: some View {
        Section {
            Toggle("Mostrar os timers na ilha", isOn: $enabled)
            SoundToggle(title: "Tocar som ao terminar", sound: .timer, isOn: $sound).disabled(!enabled)
        }
    }
}
