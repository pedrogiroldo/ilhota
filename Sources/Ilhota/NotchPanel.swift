import AppKit
import Combine
import SwiftUI

/// Hosting view that reacts to the first click even though the panel never becomes key.
final class ClickThroughHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Transparent, borderless panel pinned to the top-center of the notch screen.
/// It ignores mouse events everywhere except over the visible island, so the
/// menu bar keeps working around it.
///
/// Interaction: click toggles open, leaving closes,
/// vertical swipe opens/closes, horizontal swipe skips tracks.
@MainActor
final class NotchPanel: NSPanel {
    static let canvas = CGSize(width: 760, height: 260)

    private let model: NotchModel
    private var monitors: [Any] = []
    private var closeWork: DispatchWorkItem?
    private var openWork: DispatchWorkItem?
    private var bag = Set<AnyCancellable>()

    private var scrollAccum = CGSize.zero
    private var scrollConsumed = false
    private var lastScroll: TimeInterval = 0

    init(model: NotchModel) {
        self.model = model
        super.init(contentRect: NSRect(origin: .zero, size: Self.canvas),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false

        contentView = ClickThroughHostingView(rootView: NotchRootView(model: model))

        reposition()
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reposition() }
        }

        let moved: (NSEvent) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.mouseMovedAnywhere() }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: moved) {
            monitors.append(g)
        }
        if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { e in
            moved(e); return e
        }) { monitors.append(l) }
        if let s = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel, handler: { [weak self] e in
            MainActor.assumeIsolated { self?.handleScroll(e) }
            return e
        }) { monitors.append(s) }

        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.mouseMovedAnywhere() }
            .store(in: &bag)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private var targetScreen: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    func reposition() {
        guard let screen = targetScreen else { return }
        let f = screen.frame
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            model.notchSize = CGSize(width: f.width - l.width - r.width, height: screen.safeAreaInsets.top)
        } else {
            let menuBar = f.maxY - screen.visibleFrame.maxY
            model.notchSize = CGSize(width: 179, height: max(24, menuBar))
        }
        setFrame(NSRect(x: f.midX - Self.canvas.width / 2, y: f.maxY - Self.canvas.height,
                        width: Self.canvas.width, height: Self.canvas.height), display: true)
    }

    /// Island rect in screen coordinates (including the top "ears").
    private func islandRect() -> NSRect {
        guard let screen = targetScreen else { return .zero }
        let s = model.currentSize
        let w = s.width + 2 * model.earRadius
        return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - s.height, width: w, height: s.height)
    }

    private func mouseMovedAnywhere() {
        let p = NSEvent.mouseLocation
        let rect = islandRect()
        let inside = rect.insetBy(dx: -2, dy: -2).contains(p)
        ignoresMouseEvents = !inside

        if inside != model.hovering {
            if inside && !model.expanded { Haptics.tap() }
            withAnimation(Metrics.open) { model.hovering = inside }
            openWork?.cancel(); openWork = nil
            if inside && !model.expanded && Prefs.openOnHover.value {
                let work = DispatchWorkItem { [weak self] in self?.model.setExpanded(true) }
                openWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + Prefs.hoverDelay.value, execute: work)
            }
        }

        if model.expanded && !model.pinned {
            if rect.insetBy(dx: -10, dy: -10).contains(p) {
                closeWork?.cancel(); closeWork = nil
            } else if closeWork == nil {
                let work = DispatchWorkItem { [weak self] in
                    self?.closeWork = nil
                    self?.model.setExpanded(false)
                }
                closeWork = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
            }
        }
    }

    private func handleScroll(_ e: NSEvent) {
        guard islandRect().contains(NSEvent.mouseLocation), e.momentumPhase.isEmpty else { return }
        // Mouse wheels send no phases: a pause starts a new gesture.
        if e.phase.isEmpty && e.timestamp - lastScroll > 0.35 { scrollAccum = .zero; scrollConsumed = false }
        lastScroll = e.timestamp
        if e.phase.contains(.began) { scrollAccum = .zero; scrollConsumed = false }
        if e.phase.contains(.ended) || e.phase.contains(.cancelled) { scrollAccum = .zero; scrollConsumed = false; return }
        guard !scrollConsumed else { return }
        scrollAccum.width += e.scrollingDeltaX
        scrollAccum.height += e.scrollingDeltaY
        let threshold: CGFloat = 28
        if abs(scrollAccum.width) > threshold && abs(scrollAccum.width) > abs(scrollAccum.height) {
            scrollConsumed = true
            guard model.media.hasMedia else { return }
            // Natural direction: fingers to the left move forward.
            model.skip(scrollAccum.width < 0 ? .next : .previous)
        } else if abs(scrollAccum.height) > threshold {
            scrollConsumed = true
            // Fingers down opens, then cycles pages; up closes.
            if scrollAccum.height < 0 { model.setExpanded(false) }
            else if model.expanded { model.nextPage() }
            else { model.setExpanded(true) }
        }
    }
}
