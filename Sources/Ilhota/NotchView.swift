import SwiftUI

/// Island outline: concave "ears" at the top corners that blend into the menu
/// bar, and continuous-looking rounded bottom corners.
struct NotchShape: Shape {
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(topRadius, bottomRadius) }
        set { topRadius = newValue.first; bottomRadius = newValue.second }
    }

    func path(in r: CGRect) -> Path {
        let t = topRadius, b = min(bottomRadius, r.height / 2)
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addQuadCurve(to: CGPoint(x: r.minX + t, y: r.minY + t), control: CGPoint(x: r.minX + t, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX + t, y: r.maxY - b))
        p.addCurve(to: CGPoint(x: r.minX + t + b, y: r.maxY),
                   control1: CGPoint(x: r.minX + t, y: r.maxY - b * 0.35),
                   control2: CGPoint(x: r.minX + t + b * 0.35, y: r.maxY))
        p.addLine(to: CGPoint(x: r.maxX - t - b, y: r.maxY))
        p.addCurve(to: CGPoint(x: r.maxX - t, y: r.maxY - b),
                   control1: CGPoint(x: r.maxX - t - b * 0.35, y: r.maxY),
                   control2: CGPoint(x: r.maxX - t, y: r.maxY - b * 0.35))
        p.addLine(to: CGPoint(x: r.maxX - t, y: r.minY + t))
        p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.maxX - t, y: r.minY))
        p.closeSubpath()
        return p
    }
}

// MARK: - Transitions

/// Content leaves/arrives blurred and slightly scaled, the way the island morphs.
struct BlurScale: ViewModifier {
    let active: Bool
    func body(content: Content) -> some View {
        content
            .blur(radius: active ? 10 : 0)
            .scaleEffect(active ? 0.8 : 1, anchor: .top)
            .opacity(active ? 0 : 1)
    }
}

/// Artwork turns around its vertical axis when the track changes.
struct Flip: ViewModifier {
    let angle: Double
    func body(content: Content) -> some View {
        content
            .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0), perspective: 0.5)
            .opacity(abs(angle) >= 90 ? 0 : 1)
    }
}

extension AnyTransition {
    static var blurScale: AnyTransition {
        .modifier(active: BlurScale(active: true), identity: BlurScale(active: false))
    }
    static var flip: AnyTransition {
        .asymmetric(insertion: .modifier(active: Flip(angle: -90), identity: Flip(angle: 0)),
                    removal: .modifier(active: Flip(angle: 90), identity: Flip(angle: 0)))
    }
}

// MARK: - Root

struct NotchRootView: View {
    @ObservedObject var model: NotchModel

    var body: some View {
        let mode = model.mode
        let size = model.currentSize
        let t = model.earRadius
        let b = model.bottomRadius
        let shape = NotchShape(topRadius: t, bottomRadius: b)

        let hint: CGFloat = model.skipHint == nil || mode == .expanded ? 0 : Metrics.skipHint
        let shift = model.skipHint == .previous ? -hint / 2 : hint / 2

        ZStack(alignment: .top) {
            if mode == .expanded && Prefs.blur.value {
                // Progressive blur of the desktop around the open island.
                BackdropBlur()
                    .frame(width: size.width + 120, height: size.height + 60)
                    .mask(alignment: .top) {
                        RoundedRectangle(cornerRadius: 40, style: .continuous)
                            .frame(width: size.width + 50, height: size.height + 60)
                            .offset(y: -36)
                            .blur(radius: 14)
                    }
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }

            shape
                .fill(Color.black)
                .overlay(shape.stroke(Color.white.opacity(mode == .expanded ? 0.09 : 0.0), lineWidth: 1))
                .frame(width: size.width + 2 * t + hint, height: size.height)
                .offset(x: shift)
                .shadow(color: .black.opacity(mode == .expanded ? 0.55 : 0), radius: 18, y: 6)

            content(for: mode)
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipShape(NotchShape(topRadius: 0, bottomRadius: b))

            if let dir = model.skipHint, mode != .expanded {
                Image(systemName: dir == .next ? "forward.end.fill" : "backward.end.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: hint, height: model.notchSize.height)
                    .offset(x: (dir == .next ? 1 : -1) * (size.width + hint) / 2)
                    .transition(.blurScale)
            }
        }
        // Top-aligned: the blur layer is taller than the island.
        .frame(width: size.width + 2 * t, height: size.height, alignment: .top)
        .contentShape(shape)
        .onTapGesture { model.toggleExpanded() }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder
    private func content(for mode: NotchMode) -> some View {
        switch mode {
        case .expanded:
            ExpandedView(model: model)
                .transition(.blurScale)
        case .peek(.track):
            TrackPeek(model: model, media: model.media)
                .transition(.blurScale)
        case .peek(.event):
            EventPeek(model: model, calendar: model.calendar)
                .transition(.blurScale)
        case .idle:
            Color.clear
        default:
            Wings(notchWidth: model.notchSize.width, wing: model.wingWidth(for: mode), height: model.notchSize.height) {
                WingLeft(model: model, mode: mode)
            } right: {
                WingRight(model: model, mode: mode)
            }
            .transition(.blurScale)
        }
    }
}

// MARK: - Collapsed / peek

struct Wings<L: View, R: View>: View {
    let notchWidth: CGFloat
    let wing: CGFloat
    let height: CGFloat
    @ViewBuilder var left: L
    @ViewBuilder var right: R

    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: wing, height: height, alignment: .leading)
            Spacer(minLength: notchWidth)
            right.frame(width: wing, height: height, alignment: .trailing)
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }
}

struct WingLeft: View {
    @ObservedObject var model: NotchModel
    let mode: NotchMode

    var body: some View {
        Group {
            switch mode {
            case .music:
                ArtworkView(media: model.media, size: 20, radius: 5)
            case .timer:
                Image(systemName: "timer").foregroundStyle(.orange)
            case .peek(.volume):
                Image(systemName: volumeSymbol).contentTransition(.symbolEffect(.replace))
            case .peek(.brightness):
                Image(systemName: "sun.max.fill")
            case .peek(.power):
                Text(model.battery.onACPower ? "Carregando" : "Na bateria")
                    .foregroundStyle(model.battery.onACPower ? .green : .white)
            case .peek(.lowBattery):
                Text("Bateria fraca").foregroundStyle(.red)
            case .peek(.timerDone):
                Image(systemName: "timer").foregroundStyle(.orange).symbolEffect(.bounce, options: .repeating)
            case .peek(.device), .peek(.deviceLow):
                Image(systemName: model.bluetooth.current?.symbol ?? "headphones").font(.system(size: 16))
            case .peek(.focus):
                Image(systemName: model.focus.symbol)
                    .foregroundStyle(model.focus.mode == nil ? Color.white.opacity(0.5) : .indigo)
            default:
                EmptyView()
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.leading, 8)
    }

    private var volumeSymbol: String {
        let v = model.volume.volume
        if model.volume.isMuted || v == 0 { return "speaker.slash.fill" }
        return v < 0.33 ? "speaker.wave.1.fill" : v < 0.66 ? "speaker.wave.2.fill" : "speaker.wave.3.fill"
    }
}

struct WingRight: View {
    @ObservedObject var model: NotchModel
    let mode: NotchMode

    var body: some View {
        Group {
            switch mode {
            case .music:
                Waveform(playing: model.media.isPlaying, color: model.media.accent).frame(width: 17, height: 12)
            case .timer:
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(TimerController.format(model.timer.remaining(at: ctx.date)))
                        .monospacedDigit().foregroundStyle(.orange)
                }
            case .peek(.volume):
                LevelBar(value: model.volume.isMuted ? 0 : Double(model.volume.volume), percent: Prefs.soundPercent.value)
            case .peek(.brightness):
                LevelBar(value: Double(model.brightness.brightness), percent: Prefs.displayPercent.value)
            case .peek(.power), .peek(.lowBattery):
                HStack(spacing: 5) {
                    Text("\(model.battery.level)%").monospacedDigit()
                    BatteryGlyph(level: model.battery.level, charging: model.battery.onACPower)
                }
            case .peek(.timerDone):
                Text("Acabou").foregroundStyle(.orange)
            case .peek(.device), .peek(.deviceLow):
                if let level = model.bluetooth.current?.battery {
                    HStack(spacing: 6) {
                        Text("\(level)%").monospacedDigit()
                        BatteryRing(level: level, low: Double(level) <= Prefs.connectivityThreshold.value)
                    }
                } else {
                    Text("Conectado")
                }
            case .peek(.focus):
                Text(model.focus.mode == nil ? "Desativado" : "Ativado")
                    .foregroundStyle(model.focus.mode == nil ? Color.white.opacity(0.5) : .indigo)
            default:
                EmptyView()
            }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(.white)
        .padding(.trailing, 8.5)
    }
}

/// Track-change peek: the island drops down with the new artwork and a
/// scrolling "title · artist" line.
struct TrackPeek: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var media: MediaController

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                ArtworkView(media: media, size: 28, radius: 7)
                Spacer()
                Waveform(playing: media.isPlaying, color: media.accent).frame(width: 20, height: 14)
            }
            .padding(.horizontal, 10)
            .frame(height: model.notchSize.height + 4)

            MarqueeText(text: "♪ \(media.title) · \(media.artist)", font: .system(size: 13, weight: .semibold),
                        alignment: .center)
                .foregroundStyle(.white.opacity(0.6))
                .padding(.horizontal, 16)
                .frame(maxHeight: .infinity)
        }
    }
}

/// Calendar alert: countdown beside the notch, event title below it.
struct EventPeek: View {
    @ObservedObject var model: NotchModel
    @ObservedObject var calendar: CalendarController

    var body: some View {
        if let e = calendar.announced {
            VStack(spacing: 0) {
                HStack {
                    Image(systemName: "calendar")
                    Spacer()
                    TimelineView(.periodic(from: .now, by: 5)) { ctx in
                        let minutes = Int((e.start.timeIntervalSince(ctx.date) / 60).rounded(.up))
                        Text(minutes > 60 ? "\(minutes / 60)h" : minutes > 0 ? "\(minutes)m" : "Já").monospacedDigit()
                    }
                }
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(nsColor: e.color))
                .padding(.horizontal, 14)
                .frame(height: model.notchSize.height + 4)

                MarqueeText(text: e.title, font: .system(size: 13, weight: .semibold), alignment: .center)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(maxHeight: .infinity)
            }
        }
    }
}

struct BatteryRing: View {
    let level: Int
    let low: Bool
    var body: some View {
        ZStack {
            Circle().stroke(.white.opacity(0.2), lineWidth: 2.5)
            Circle().trim(from: 0, to: CGFloat(level) / 100)
                .stroke(low ? Color.red : .green, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: 15, height: 15)
    }
}

struct LevelBar: View {
    let value: Double
    var percent = false
    var body: some View {
        HStack(spacing: 6) {
            bar
            if percent {
                Text("\(Int((value * 100).rounded()))%").font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .frame(width: 32, alignment: .trailing)
            }
        }
    }

    private var bar: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.2))
                Capsule().fill(.white).frame(width: max(0, geo.size.width * value))
            }
        }
        .frame(width: percent ? 48 : 72, height: 6)
        .animation(.spring(response: 0.25, dampingFraction: 0.9), value: value)
    }
}

struct BatteryGlyph: View {
    let level: Int
    let charging: Bool
    var body: some View {
        let color: Color = charging ? .green : level <= 20 ? .red : .white
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous).stroke(.white.opacity(0.45), lineWidth: 1)
                RoundedRectangle(cornerRadius: 2, style: .continuous).fill(color)
                    .frame(width: max(2, 19 * CGFloat(level) / 100)).padding(1.5)
            }
            .frame(width: 23, height: 11.5)
            RoundedRectangle(cornerRadius: 1).fill(.white.opacity(0.45)).frame(width: 1.5, height: 4)
        }
    }
}

/// Rounded bars in the artwork's accent color. They follow the Mac's audio when the live
/// waveform is on and has sound, and a looping animation otherwise.
struct Waveform: View {
    let playing: Bool
    let color: Color
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !playing)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            let live = playing ? LiveSpectrum.shared.current() : nil
            GeometryReader { geo in
                let n = 6
                let spacing = geo.size.width * 0.09
                let w = (geo.size.width - spacing * CGFloat(n - 1)) / CGFloat(n)
                HStack(alignment: .center, spacing: spacing) {
                    ForEach(0..<n, id: \.self) { i in
                        let base = [0.5, 0.75, 1.0, 0.85, 0.7, 0.45][i]
                        let wobble = 0.5 + 0.5 * sin(t * (5.3 + Double(i) * 1.37) + Double(i) * 2.1)
                        let idle = playing ? max(0.25, base * (0.55 + 0.45 * wobble)) : 0.22
                        let h = live.map { min(1, max(0.2, Double($0[i]))) } ?? idle
                        Capsule().fill(color)
                            .frame(width: w, height: max(w, geo.size.height * h))
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
        .animation(.easeOut(duration: 0.2), value: playing)
    }
}

/// Artwork that flips when the track (artwork) changes.
struct ArtworkView: View {
    @ObservedObject var media: MediaController
    let size: CGFloat
    let radius: CGFloat

    var body: some View {
        ZStack {
            Artwork(image: media.artwork, size: size, radius: radius)
                .id(media.artworkID)
                .transition(.flip)
        }
        .frame(width: size, height: size)
        .animation(.spring(response: 0.5, dampingFraction: 0.8), value: media.artworkID)
    }
}

struct Artwork: View {
    let image: NSImage?
    let size: CGFloat
    let radius: CGFloat
    var body: some View {
        Group {
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                ZStack {
                    Color.white.opacity(0.1)
                    Image(systemName: "music.note").font(.system(size: size * 0.42, weight: .medium))
                        .foregroundStyle(.white.opacity(0.5))
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

/// Single-line text that scrolls when it does not fit, with faded edges.
struct MarqueeText: View {
    let text: String
    let font: Font
    var speed: Double = 30      // points per second
    var gap: CGFloat = 36
    var pause: Double = 1.6
    var alignment: Alignment = .leading

    @State private var textWidth: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let fits = textWidth <= geo.size.width
            Group {
                if fits {
                    label.frame(width: geo.size.width, alignment: alignment)
                } else {
                    TimelineView(.animation) { ctx in
                        let cycle = Double(textWidth + gap) / speed
                        let t = ctx.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: cycle + pause)
                        let offset = t < pause ? 0 : -CGFloat((t - pause) * speed)
                        HStack(spacing: gap) { label; label }
                            .offset(x: offset)
                            .frame(width: geo.size.width, alignment: .leading)
                    }
                    .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.06),
                                                 .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                                         startPoint: .leading, endPoint: .trailing))
                }
            }
            .frame(height: geo.size.height)
        }
        .frame(height: 20)
        .background(label.fixedSize().hidden().background(GeometryReader { g in
            Color.clear.onAppear { textWidth = g.size.width }.onChange(of: text) { textWidth = g.size.width }
        }))
        .clipped()
    }

    private var label: some View {
        Text(text).font(font).lineLimit(1).fixedSize()
    }
}
