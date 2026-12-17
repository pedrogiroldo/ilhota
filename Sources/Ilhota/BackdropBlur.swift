import AppKit
import SwiftUI

/// Untinted blur of whatever is behind the window. NSVisualEffectView always adds a
/// tint, so this uses the window server's CABackdropLayer (private) and degrades to
/// an empty layer if the class or filter is missing.
struct BackdropBlur: NSViewRepresentable {
    var radius: CGFloat = 8

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        view.wantsLayer = true
        guard let layerClass = NSClassFromString("CABackdropLayer") as? CALayer.Type,
              let filterClass = NSClassFromString("CAFilter") as? NSObject.Type else { return view }
        let make = NSSelectorFromString("filterWithType:")
        guard filterClass.responds(to: make),
              let filter = filterClass.perform(make, with: "gaussianBlur")?.takeUnretainedValue() as? NSObject
        else { return view }
        filter.setValue(radius, forKey: "inputRadius")
        let layer = layerClass.init()
        if layer.responds(to: NSSelectorFromString("setWindowServerAware:")) {
            layer.setValue(true, forKey: "windowServerAware")
        }
        layer.filters = [filter]
        view.layer = layer
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
