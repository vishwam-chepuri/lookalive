#if DEBUG
import SwiftUI
import AppKit
import CoreGraphics
import LookAliveCore

/// Offline UI renderer: produces PNG screenshots of the popover with mock state,
/// so the layout can be reviewed without a camera or opening the menu bar.
/// Invoked via `LookAlive --render-ui`.
enum RenderUI {
    @MainActor
    static func run() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)

        let store = SettingsStore()
        store.settings = .default
        let engine = MonitorEngine(store: store)
        engine.applyRenderMock(
            state: .looking,
            pose: HeadPose(yawDegrees: -7, pitchDegrees: 2),
            box: CGRect(x: 0.367, y: 0.3125, width: 0.266, height: 0.4375),
            image: makeMockFrame(),
            stats: DailyStats(dayKey: "today", lookingSeconds: 910, notLookingSeconds: 137, awaySeconds: 0, alertCount: 5)
        )

        render(PopoverView(engine: engine, store: store, startExpanded: false), to: "/tmp/lookalive_ui_compact.png")
        render(PopoverView(engine: engine, store: store, startExpanded: true), to: "/tmp/lookalive_ui_settings.png")
        print("rendered /tmp/lookalive_ui_compact.png and /tmp/lookalive_ui_settings.png")
    }

    @MainActor
    private static func render<V: View>(_ view: V, to path: String) {
        // Render the popover as-used (it sets its own width), so the layout matches
        // live. A plain background avoids changing the size proposal.
        let container = view
            .background(Color(nsColor: .windowBackgroundColor))
            .environment(\.colorScheme, .dark)

        let renderer = ImageRenderer(content: container)
        renderer.scale = 2.0
        guard let nsImage = renderer.nsImage,
              let tiff = nsImage.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            print("render failed for \(path)")
            return
        }
        try? png.write(to: URL(fileURLWithPath: path))
    }

    private static func makeMockFrame() -> CGImage? {
        let w = 640, h = 480
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: cs,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 0.13, green: 0.15, blue: 0.18, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        // A simple "face" oval so the overlay box/line have something to sit on.
        ctx.setFillColor(CGColor(red: 0.80, green: 0.66, blue: 0.55, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: 235, y: 150, width: 170, height: 210))
        return ctx.makeImage()
    }
}
#endif
