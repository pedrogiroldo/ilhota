// Draws the DMG window background (640 x 400 pt): sky and sea like the icon, an arrow and a hint.
// Usage: swift Tools/dmg-background.swift <output.png> <scale>
import AppKit
import SwiftUI

struct Background: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, horizon = h * 0.78
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.36, green: 0.66, blue: 0.98), Color(red: 0.78, green: 0.92, blue: 1.0)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
            ctx.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)), with: .linearGradient(
                Gradient(colors: [Color(red: 0.20, green: 0.82, blue: 0.86), Color(red: 0.07, green: 0.50, blue: 0.72)]),
                startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)))
            for (x, y, lw) in [(0.15, 0.86, 50.0), (0.72, 0.90, 70), (0.45, 0.94, 40), (0.88, 0.84, 36)] {
                ctx.fill(Path(roundedRect: CGRect(x: w * x - lw / 2, y: h * y, width: lw, height: 5), cornerRadius: 2.5), with: .color(.white.opacity(0.5)))
            }
            // Arrow from the app slot (x 170) to Applications (x 470), at the icons' height (y 190).
            var arrow = Path()
            arrow.move(to: CGPoint(x: 262, y: 190))
            arrow.addQuadCurve(to: CGPoint(x: 372, y: 190), control: CGPoint(x: 317, y: 160))
            ctx.stroke(arrow, with: .color(.white), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            var head = Path()
            head.move(to: CGPoint(x: 356, y: 172)); head.addLine(to: CGPoint(x: 374, y: 191)); head.addLine(to: CGPoint(x: 351, y: 200))
            ctx.stroke(head, with: .color(.white), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        }
        .overlay(alignment: .top) {
            Text("Arraste a Ilhota para Aplicativos")
                .font(.system(size: 17, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
                .padding(.top, 52)
        }
        .frame(width: 640, height: 400)
    }
}

let args = CommandLine.arguments
let scale = Double(args[2])!
MainActor.assumeIsolated {
    let r = ImageRenderer(content: Background())
    r.scale = scale
    let rep = NSBitmapImageRep(cgImage: r.cgImage!)
    rep.size = NSSize(width: 640, height: 400)   // so Finder lays it out in points
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[1]))
}
