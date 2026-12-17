// Draws the Ilhota app icon: a little island with palm trees on a sunny day.
// Usage: swift Tools/icon.swift <output.png> [size]
import AppKit
import SwiftUI

private let trunkColor = Color(red: 0.56, green: 0.37, blue: 0.24)
private let leafLight = Color(red: 0.36, green: 0.80, blue: 0.38)
private let leafDark = Color(red: 0.14, green: 0.58, blue: 0.33)

/// A palm tree: a curved trunk from `base` to `top`, with drooping fronds.
private func palm(_ ctx: GraphicsContext, base: CGPoint, top: CGPoint, bend: CGFloat, frond: CGFloat) {
    var trunk = Path()
    let control = CGPoint(x: (base.x + top.x) / 2 + bend, y: (base.y + top.y) / 2)
    trunk.move(to: base)
    trunk.addQuadCurve(to: top, control: control)
    // Tapered trunk: wider strokes on the lower part.
    for i in 0..<8 {
        let to = 1 - Double(i) * 0.1
        ctx.stroke(trunk.trimmedPath(from: 0, to: to), with: .color(trunkColor),
                   style: StrokeStyle(lineWidth: 22 + CGFloat(i) * 1.6, lineCap: .round))
    }

    for (k, angle) in [-168.0, -138, -108, -74, -42, -12, 16, 196].enumerated() {
        let a = angle * .pi / 180
        let dir = CGPoint(x: cos(a), y: sin(a))
        let length = frond * (angle > 0 && angle < 180 ? 0.78 : 1)
        let droop = length * 0.45
        let tip = CGPoint(x: top.x + dir.x * length, y: top.y + dir.y * length + droop)
        let mid = CGPoint(x: (top.x + tip.x) / 2, y: (top.y + tip.y) / 2 - droop * 0.35)
        // Normal of the top→tip line, so every leaf has the same width whatever its direction.
        let dx = tip.x - top.x, dy = tip.y - top.y, len = max(1, (dx * dx + dy * dy).squareRoot())
        let n = CGPoint(x: -dy / len, y: dx / len), width: CGFloat = 26
        var leaf = Path()
        leaf.move(to: top)
        leaf.addQuadCurve(to: tip, control: CGPoint(x: mid.x + n.x * width, y: mid.y + n.y * width))
        leaf.addQuadCurve(to: top, control: CGPoint(x: mid.x - n.x * width, y: mid.y - n.y * width))
        ctx.fill(leaf, with: .linearGradient(Gradient(colors: k % 2 == 0 ? [leafLight, leafDark] : [leafDark, leafLight.opacity(0.95)]),
                                             startPoint: top, endPoint: tip))
    }
    ctx.fill(Path(ellipseIn: CGRect(x: top.x - 20, y: top.y - 14, width: 40, height: 32)), with: .color(trunkColor.opacity(0.9)))
}

struct Icon: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, horizon = h * 0.64
            // Sky.
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.16, green: 0.53, blue: 0.95), Color(red: 0.55, green: 0.84, blue: 1.0)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
            // Sun with a soft glow.
            let sun = CGPoint(x: w * 0.77, y: h * 0.20)
            ctx.fill(Path(ellipseIn: CGRect(x: sun.x - 190, y: sun.y - 190, width: 380, height: 380)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.97, blue: 0.7).opacity(0.55), .clear]),
                                           center: sun, startRadius: 70, endRadius: 190))
            ctx.fill(Path(ellipseIn: CGRect(x: sun.x - 82, y: sun.y - 82, width: 164, height: 164)),
                     with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.55), Color(red: 1, green: 0.78, blue: 0.25)]),
                                           startPoint: CGPoint(x: sun.x, y: sun.y - 82), endPoint: CGPoint(x: sun.x, y: sun.y + 82)))
            // Clouds.
            func cloud(_ x: CGFloat, _ y: CGFloat, _ s: CGFloat) {
                for (dx, dy, r) in [(-0.9, 0.15, 0.55), (-0.3, -0.2, 0.75), (0.4, -0.05, 0.62), (0.95, 0.2, 0.45)] {
                    let rr = r * s
                    ctx.fill(Path(ellipseIn: CGRect(x: x + dx * s - rr, y: y + dy * s - rr, width: rr * 2, height: rr * 2)), with: .color(.white.opacity(0.95)))
                }
                ctx.fill(Path(roundedRect: CGRect(x: x - 1.3 * s, y: y, width: 2.6 * s, height: 0.55 * s), cornerRadius: 0.27 * s), with: .color(.white.opacity(0.95)))
            }
            cloud(w * 0.17, h * 0.40, 40)
            cloud(w * 0.86, h * 0.47, 30)
            // Sea.
            ctx.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.12, green: 0.78, blue: 0.82), Color(red: 0.04, green: 0.42, blue: 0.66)]),
                startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)))
            // Little waves.
            for (x, y, lw) in [(0.18, 0.80, 90.0), (0.70, 0.84, 120), (0.40, 0.90, 70), (0.82, 0.74, 60), (0.12, 0.92, 60)] {
                ctx.fill(Path(roundedRect: CGRect(x: w * x - lw / 2, y: h * y, width: lw, height: 10), cornerRadius: 5), with: .color(.white.opacity(0.55)))
            }
            // Foam around the island, then the sand.
            ctx.fill(Path(ellipseIn: CGRect(x: w * 0.12, y: horizon - 10, width: w * 0.76, height: 44)), with: .color(.white.opacity(0.85)))
            var island = Path()
            island.move(to: CGPoint(x: w * 0.15, y: horizon + 10))
            island.addCurve(to: CGPoint(x: w * 0.85, y: horizon + 10),
                            control1: CGPoint(x: w * 0.30, y: horizon - 92), control2: CGPoint(x: w * 0.66, y: horizon - 92))
            island.closeSubpath()
            ctx.fill(island, with: .linearGradient(Gradient(colors: [Color(red: 1, green: 0.90, blue: 0.66), Color(red: 0.93, green: 0.76, blue: 0.48)]),
                                                   startPoint: CGPoint(x: 0, y: horizon - 70), endPoint: CGPoint(x: 0, y: horizon + 10)))
            // Palms.
            palm(ctx, base: CGPoint(x: w * 0.45, y: horizon - 52), top: CGPoint(x: w * 0.36, y: horizon - 380), bend: 36, frond: 150)
            palm(ctx, base: CGPoint(x: w * 0.55, y: horizon - 56), top: CGPoint(x: w * 0.66, y: horizon - 270), bend: -26, frond: 124)
        }
        .frame(width: 824, height: 824)
        .clipShape(RoundedRectangle(cornerRadius: 185, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 185, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 3))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 12)
        .frame(width: 1024, height: 1024)
    }
}

let args = CommandLine.arguments
let size = args.count > 2 ? Double(args[2])! : 1024
MainActor.assumeIsolated {
    let r = ImageRenderer(content: Icon().scaleEffect(size / 1024).frame(width: size, height: size))
    r.scale = 1
    guard let cg = r.cgImage else { fatalError("render failed") }
    try! NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[1]))
}
