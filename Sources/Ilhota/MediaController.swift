import AppKit
import Foundation
import SwiftUI

/// Runs the signed media helper as a child process and mirrors its state.
@MainActor
final class MediaController: ObservableObject {
    @Published private(set) var title = ""
    @Published private(set) var artist = ""
    @Published private(set) var album = ""
    @Published private(set) var duration: Double = 0
    @Published private(set) var isPlaying = false
    @Published private(set) var bundleID = ""
    @Published private(set) var artwork: NSImage?
    @Published private(set) var accent: Color = .white
    @Published private(set) var helperError: String?
    /// MediaRemote shuffle mode: 0 unknown, 1 off, 2 albums, 3 tracks.
    @Published private(set) var shuffleMode = 0
    @Published private(set) var artworkID = ""
    var isShuffling: Bool { shuffleMode > 1 }

    private var elapsedAnchor: Double = 0
    private var timestampAnchor: Double = 0
    private var rate: Double = 0
    private var receivedFirstState = false

    private var process: Process?
    private var stdinPipe: Pipe?
    private var restartCount = 0
    private var stopping = false

    var onTrackChange: (() -> Void)?

    var hasMedia: Bool { !title.isEmpty }

    func elapsed(at date: Date = Date()) -> Double {
        var e = elapsedAnchor
        if isPlaying { e += (date.timeIntervalSince1970 - timestampAnchor) * max(rate, 0) }
        return duration > 0 ? min(max(e, 0), duration) : max(e, 0)
    }

    // MARK: Process

    private var helperURL: URL? {
        let fm = FileManager.default
        let inBundle = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/IlhotaMediaHelper")
        if fm.isExecutableFile(atPath: inBundle.path) { return inBundle }
        let sibling = Bundle.main.executableURL?.deletingLastPathComponent().appendingPathComponent("IlhotaMediaHelper")
        if let sibling, fm.isExecutableFile(atPath: sibling.path) { return sibling }
        return nil
    }

    func start() {
        guard process == nil else { return }
        guard let url = helperURL else { helperError = "Helper de mídia não encontrado"; return }
        stopping = false
        let p = Process()
        p.executableURL = url
        let outPipe = Pipe(), inPipe = Pipe()
        p.standardOutput = outPipe
        p.standardInput = inPipe
        p.standardError = FileHandle.nullDevice

        let buffer = LineBuffer()
        outPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let chunk = h.availableData
            guard !chunk.isEmpty else { h.readabilityHandler = nil; return }
            let lines = buffer.append(chunk)
            guard !lines.isEmpty else { return }
            DispatchQueue.main.async {
                for line in lines {
                    if let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any] {
                        self?.apply(obj)
                    }
                }
            }
        }
        p.terminationHandler = { [weak self] _ in
            DispatchQueue.main.async { self?.helperDidExit() }
        }
        do {
            try p.run()
            process = p
            stdinPipe = inPipe
            helperError = nil
        } catch {
            helperError = "Falha ao iniciar helper: \(error.localizedDescription)"
        }
    }

    func stop() {
        stopping = true
        process?.terminate()
        process = nil
        stdinPipe = nil
    }

    private func helperDidExit() {
        process = nil
        stdinPipe = nil
        guard !stopping, restartCount < 5 else { return }
        restartCount += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in self?.start() }
    }

    private func send(_ command: String) {
        stdinPipe?.fileHandleForWriting.write((command + "\n").data(using: .utf8)!)
    }

    // MARK: Commands

    func togglePlayPause() {
        isPlaying.toggle() // optimistic
        if !isPlaying { elapsedAnchor = elapsed(); timestampAnchor = Date().timeIntervalSince1970 }
        else { timestampAnchor = Date().timeIntervalSince1970 }
        send("toggle")
    }
    func next() { send("next") }
    func toggleShuffle() { shuffleMode = isShuffling ? 1 : 3; send("shuffle") }
    func previous() { send("prev") }
    func seek(to seconds: Double) {
        elapsedAnchor = seconds
        timestampAnchor = Date().timeIntervalSince1970
        objectWillChange.send()
        send("seek \(seconds)")
    }

    func openSourceApp() {
        guard !bundleID.isEmpty,
              let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }

    // MARK: State

    /// Demo track for screenshots, so they never show what is really playing.
    func loadDemo() {
        title = "Maré Alta"; artist = "Ilhota"; album = "Demo"
        duration = 214; isPlaying = true; rate = 1
        elapsedAnchor = 71; timestampAnchor = Date().timeIntervalSince1970
        bundleID = "com.apple.Music"; shuffleMode = 1
        let art = DemoArt.sunset(size: 600)
        artwork = art; accent = Color(nsColor: art.accentColor); artworkID = "demo"
        receivedFirstState = true
    }

    private func apply(_ obj: [String: Any]) {
        if obj["type"] as? String == "error" {
            helperError = obj["message"] as? String
            return
        }
        guard obj["type"] as? String == "state" else { return }
        restartCount = 0

        let newTitle = obj["title"] as? String ?? ""
        let trackChanged = newTitle != title || (obj["artist"] as? String ?? "") != artist
        title = newTitle
        artist = obj["artist"] as? String ?? ""
        album = obj["album"] as? String ?? ""
        duration = obj["duration"] as? Double ?? 0
        isPlaying = obj["playing"] as? Bool ?? false
        rate = obj["rate"] as? Double ?? 0
        if isPlaying && rate == 0 { rate = 1 }
        elapsedAnchor = obj["elapsed"] as? Double ?? 0
        timestampAnchor = obj["timestamp"] as? Double ?? Date().timeIntervalSince1970
        bundleID = obj["bundle"] as? String ?? ""
        shuffleMode = obj["shuffle"] as? Int ?? 0

        let newArtID = obj["artworkId"] as? String ?? ""
        if let b64 = obj["artwork"] as? String, let data = Data(base64Encoded: b64), let img = NSImage(data: data) {
            artwork = img
            accent = Color(nsColor: img.accentColor)
        } else if newArtID.isEmpty {
            artwork = nil
            accent = .white
        }
        artworkID = newArtID

        if receivedFirstState, trackChanged, hasMedia, isPlaying { onTrackChange?() }
        receivedFirstState = true
    }
}

/// Splits a byte stream into lines. Only touched from the pipe's serial handler queue.
final class LineBuffer: @unchecked Sendable {
    private var data = Data()
    func append(_ chunk: Data) -> [Data] {
        data.append(chunk)
        var lines: [Data] = []
        while let nl = data.firstIndex(of: 0x0A) {
            lines.append(Data(data[data.startIndex..<nl]))
            data.removeSubrange(data.startIndex...nl)
        }
        return lines
    }
}

extension NSImage {
    /// Average color of the image, lifted so it reads on a black background.
    var accentColor: NSColor {
        guard let cg = cgImage(forProposedRect: nil, context: nil, hints: nil) else { return .white }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let ctx = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return .white }
        ctx.interpolationQuality = .medium
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        let c = NSColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                        blue: CGFloat(pixel[2]) / 255, alpha: 1)
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.usingColorSpace(.deviceRGB)?.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return NSColor(hue: h, saturation: min(s * 1.2, 0.85), brightness: max(b, 0.75), alpha: 1)
    }
}

enum DemoArt {
    /// A sunset over the sea, drawn in code (no image files in the repo).
    static func sunset(size: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            NSGradient(colors: [NSColor(red: 0.98, green: 0.55, blue: 0.33, alpha: 1),
                                NSColor(red: 0.91, green: 0.27, blue: 0.48, alpha: 1),
                                NSColor(red: 0.36, green: 0.16, blue: 0.55, alpha: 1)])!.draw(in: r, angle: 90)
            NSColor(red: 1, green: 0.86, blue: 0.55, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: r.midX - r.width * 0.2, y: r.height * 0.3, width: r.width * 0.4, height: r.width * 0.4)).fill()
            NSGradient(colors: [NSColor(red: 0.13, green: 0.16, blue: 0.42, alpha: 1),
                                NSColor(red: 0.05, green: 0.07, blue: 0.22, alpha: 1)])!
                .draw(in: NSRect(x: 0, y: 0, width: r.width, height: r.height * 0.42), angle: -90)
            NSColor(red: 1, green: 0.8, blue: 0.6, alpha: 0.55).setFill()
            for (i, w) in [0.34, 0.24, 0.15].enumerated() {
                let y = r.height * (0.36 - Double(i) * 0.07)
                NSBezierPath(roundedRect: NSRect(x: r.midX - r.width * w / 2, y: y, width: r.width * w, height: r.height * 0.018),
                             xRadius: 4, yRadius: 4).fill()
            }
            return true
        }
    }
}
