import SwiftUI

/// Open island: one page at a time, all 345 x 174 pt. Pages must keep the area
/// behind the physical notch (top center, `notchSize`) free of content.
struct ExpandedView: View {
    @ObservedObject var model: NotchModel

    var body: some View {
        ZStack {
            switch model.page {
            case .player: PlayerView(media: model.media).transition(.blurScale)
            case .calendar: CalendarPage(calendar: model.calendar).transition(.blurScale)
            case .timers: TimersPage(timer: model.timer).transition(.blurScale)
            }
        }
        .frame(width: Metrics.openSize.width, height: Metrics.openSize.height)
        .foregroundStyle(.white)
    }
}

// MARK: - Player

struct PlayerView: View {
    @ObservedObject var media: MediaController

    var body: some View {
        VStack(spacing: 0) {
            // Header: artwork 56 pt at (18, 18), title/artist, waveform.
            // Text is bottom-aligned with the artwork so it stays below the
            // physical notch, which hides the top of the island.
            HStack(alignment: .bottom, spacing: 16) {
                Button(action: media.openSourceApp) {
                    ArtworkView(media: media, size: 56, radius: 12)
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 0) {
                    MarqueeText(text: media.hasMedia ? media.title : "Nada tocando",
                                font: .system(size: 13, weight: .semibold), gap: 40)
                        .frame(height: 16)
                    Text(media.hasMedia ? media.artist : (media.helperError ?? "Dê play em algum app"))
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.5))
                        .lineLimit(1)
                        .frame(height: 16)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Waveform(playing: media.isPlaying, color: media.accent)
                    .frame(width: 22, height: 15)
                    .padding(.bottom, 20)
            }
            .padding(.top, 18)
            .padding(.horizontal, 18)
            .frame(height: 18 + 56)

            ProgressRow(media: media)
                .padding(.horizontal, 18)
                .padding(.top, 13)

            Controls(media: media)
                .padding(.horizontal, 10)
                .padding(.top, 16)
            Spacer(minLength: 0)
        }
    }
}

struct ProgressRow: View {
    @ObservedObject var media: MediaController
    @State private var dragValue: Double?
    @State private var hovering = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { ctx in
            let duration = max(media.duration, 1)
            let current = dragValue ?? media.elapsed(at: ctx.date)
            HStack(spacing: 10) {
                Text(format(current))
                    .fixedSize()
                    .frame(minWidth: 25, alignment: .leading)
                GeometryReader { geo in
                    let active = hovering || dragValue != nil
                    ZStack(alignment: .leading) {
                        Capsule().fill(.white.opacity(0.17))
                        Capsule().fill(.white.opacity(active ? 0.95 : 0.5))
                            .frame(width: max(6, geo.size.width * current / duration))
                    }
                    .frame(height: active ? 9 : 6)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onHover { h in withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) { hovering = h } }
                    .gesture(DragGesture(minimumDistance: 0)
                        .onChanged { v in dragValue = min(max(0, v.location.x / geo.size.width), 1) * duration }
                        .onEnded { _ in
                            if let d = dragValue { media.seek(to: d) }
                            dragValue = nil
                        })
                }
                .frame(height: 14)
                Text("-" + format(max(0, duration - current)))
                    .fixedSize()
                    .frame(minWidth: 31, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .medium).monospacedDigit())
            .foregroundStyle(.white.opacity(0.5))
            .opacity(media.hasMedia && media.duration > 0 ? 1 : 0.35)
        }
    }

    private func format(_ t: Double) -> String {
        let s = Int(t)
        return String(format: "%d:%02d", s / 60, s % 60)
    }
}

struct Controls: View {
    @ObservedObject var media: MediaController

    var body: some View {
        HStack(spacing: 0) {
            ControlButton(symbol: "shuffle", size: 17, weight: .semibold,
                          tint: media.isShuffling ? media.accent : .white.opacity(0.5), action: media.toggleShuffle)
            ControlButton(symbol: "backward.fill", size: 17, action: media.previous)
            ControlButton(symbol: media.isPlaying ? "pause.fill" : "play.fill", size: 27, action: media.togglePlayPause)
            ControlButton(symbol: "forward.fill", size: 17, action: media.next)
            ControlButton(symbol: "laptopcomputer", size: 18, weight: .regular, tint: .white.opacity(0.5)) {
                AudioOutputs.showMenu()
            }
        }
    }
}

struct ControlButton: View {
    let symbol: String
    let size: CGFloat
    var weight: Font.Weight = .bold
    var tint: Color = .white
    let action: () -> Void
    @State private var hovering = false
    @State private var pressed = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: weight))
                .foregroundStyle(tint)
                .contentTransition(.symbolEffect(.replace.downUp))
                .frame(width: 44, height: 36)
                .background(Circle().fill(.white.opacity(hovering ? 0.1 : 0)).frame(width: 36, height: 36))
                .scaleEffect(pressed ? 0.85 : 1)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hovering = h } }
        .simultaneousGesture(DragGesture(minimumDistance: 0)
            .onChanged { _ in withAnimation(.spring(response: 0.2, dampingFraction: 0.6)) { pressed = true } }
            .onEnded { _ in withAnimation(.spring(response: 0.3, dampingFraction: 0.5)) { pressed = false } })
    }
}

// MARK: - Timers

struct TimersPage: View {
    @ObservedObject var timer: TimerController

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Image(systemName: "timer").foregroundStyle(.orange)
                Spacer()
                Text("TIMER").foregroundStyle(.white.opacity(0.5)).font(.system(size: 10.5, weight: .semibold))
            }
            .font(.system(size: 13, weight: .semibold))
            .frame(height: 14)

            Spacer(minLength: 0)
            if timer.isRunning {
                HStack {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        Text(TimerController.format(timer.remaining(at: ctx.date)))
                            .font(.system(size: 46, weight: .light).monospacedDigit())
                            .foregroundStyle(.orange)
                    }
                    Spacer()
                    RoundIcon(symbol: "plus", tint: .orange) { timer.add(seconds: 60) }
                    RoundIcon(symbol: "xmark", tint: .white) { timer.cancel() }
                }
            } else {
                HStack(spacing: 0) {
                    ForEach([1, 5, 10, 25], id: \.self) { m in
                        TimerPreset(minutes: m) { timer.start(minutes: Double(m)) }
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 18)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }
}

struct RoundIcon: View {
    let symbol: String
    let tint: Color
    let action: () -> Void
    @State private var hovering = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 42, height: 42)
                .background(Circle().fill(tint.opacity(hovering ? 0.3 : 0.2)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}

struct TimerPreset: View {
    let minutes: Int
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: -2) {
                Text("\(minutes)").font(.system(size: 22, weight: .medium))
                Text("min").font(.system(size: 10, weight: .semibold)).opacity(0.7)
            }
            .foregroundStyle(.orange)
            .frame(width: 58, height: 58)
            .background(Circle().fill(.orange.opacity(hovering ? 0.28 : 0.16)))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }
}
