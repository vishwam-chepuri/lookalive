#if DEBUG
import Foundation
import AppKit

/// Dev-only: renders the app icon (an eye glyph on a blue gradient squircle) at all
/// required sizes into an `.iconset` directory. `Scripts/make_icon.sh` then runs
/// `iconutil` to produce `AppIcon.icns`. Excluded from release builds.
enum IconGen {
    static func writeIconset(to dir: String) {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let specs: [(String, Int)] = [
            ("icon_16x16", 16), ("icon_16x16@2x", 32),
            ("icon_32x32", 32), ("icon_32x32@2x", 64),
            ("icon_128x128", 128), ("icon_128x128@2x", 256),
            ("icon_256x256", 256), ("icon_256x256@2x", 512),
            ("icon_512x512", 512), ("icon_512x512@2x", 1024)
        ]
        for (name, px) in specs {
            if let data = png(size: px) {
                try? data.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
            }
        }
        print("wrote iconset to \(dir)")
    }

    private static func png(size px: Int) -> Data? {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ), let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        let s = CGFloat(px)
        let rect = NSRect(x: 0, y: 0, width: s, height: s)

        // Rounded-square background with a blue gradient (macOS icon corner ≈ 0.2237).
        let bg = NSBezierPath(roundedRect: rect.insetBy(dx: s * 0.06, dy: s * 0.06),
                              xRadius: s * 0.2237, yRadius: s * 0.2237)
        bg.addClip()
        NSGradient(colors: [
            NSColor(calibratedRed: 0.24, green: 0.58, blue: 0.98, alpha: 1),
            NSColor(calibratedRed: 0.10, green: 0.30, blue: 0.78, alpha: 1)
        ])?.draw(in: rect, angle: -90)

        // White "eye" glyph, centered.
        if let base = NSImage(systemSymbolName: "eye.fill", accessibilityDescription: nil) {
            let cfg = NSImage.SymbolConfiguration(pointSize: s * 0.5, weight: .semibold)
                .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
            let img = base.withSymbolConfiguration(cfg) ?? base
            let w = s * 0.62
            let h = w * (img.size.height / max(img.size.width, 1))
            img.draw(in: NSRect(x: (s - w) / 2, y: (s - h) / 2, width: w, height: h),
                     from: .zero, operation: .sourceOver, fraction: 1.0)
        }

        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])
    }
}
#endif
