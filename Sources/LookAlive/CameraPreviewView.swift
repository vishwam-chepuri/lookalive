import SwiftUI
import CoreGraphics
import LookAliveCore

/// Live camera preview with a face container box and a head-direction line
/// overlaid, colored by the current looking/not-looking state. Mirrored (natural
/// selfie view); box + line are drawn in the same normalized space as the frame
/// and mirrored together, so they always line up with the face.
struct CameraPreviewView: View {
    @ObservedObject var engine: MonitorEngine

    private let mirrored = true

    var body: some View {
        ZStack {
            Color.black   // flexible anchor so aspectRatio sizes to full width

            if let img = engine.previewImage {
                GeometryReader { geo in
                    ZStack {
                        Image(decorative: img, scale: 1.0, orientation: .up)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                        overlay(in: geo.size)
                    }
                    .frame(width: geo.size.width, height: geo.size.height)
                    .scaleEffect(x: mirrored ? -1 : 1, y: 1)   // mirror frame + overlay together
                }
            } else {
                ProgressView().controlSize(.small).tint(.white)
            }

            // HUD (not mirrored, so text stays readable).
            VStack {
                Spacer()
                HStack(alignment: .bottom) {
                    statusPill
                    Spacer()
                    if let pose = engine.currentPose {
                        Text(String(format: "%.0f°, %.0f°", pose.yawDegrees, pose.pitchDegrees))
                            .font(.system(size: 10, weight: .medium, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.white)
                            .padding(.horizontal, 6).padding(.vertical, 3)
                            .background(.black.opacity(0.45), in: Capsule())
                    }
                }
            }
            .padding(8)
        }
        // Fill the popover width with a fixed height (~4:3 at the 276pt content
        // width). Explicit sizing avoids aspectRatio collapsing under MenuBarExtra's
        // measurement pass. scaledToFill keeps it edge-to-edge with no letterbox.
        .frame(maxWidth: .infinity)
        .frame(height: 208)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private var statusPill: some View {
        HStack(spacing: 5) {
            Circle().fill(StateDisplay.color(for: engine)).frame(width: 7, height: 7)
            Text(StateDisplay.shortText(for: engine))
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
        }
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(.black.opacity(0.5), in: Capsule())
    }

    @ViewBuilder
    private func overlay(in size: CGSize) -> some View {
        if let b = engine.faceBox {
            // Vision box: normalized, origin bottom-left → flip Y into view space.
            let rect = CGRect(
                x: b.minX * size.width,
                y: (1 - b.maxY) * size.height,
                width: b.width * size.width,
                height: b.height * size.height
            )
            let color = StateDisplay.color(for: engine)

            RoundedRectangle(cornerRadius: 8)
                .stroke(color, lineWidth: 2.5)
                .frame(width: rect.width, height: rect.height)
                .position(x: rect.midX, y: rect.midY)

            if let pose = engine.currentPose {
                let len = min(rect.width, rect.height) * 0.55
                let dx = CGFloat(clampUnit(pose.yawDegrees / 45)) * len
                let dy = CGFloat(clampUnit(pose.pitchDegrees / 45)) * len   // +pitch = down
                Path { p in
                    p.move(to: CGPoint(x: rect.midX, y: rect.midY))
                    p.addLine(to: CGPoint(x: rect.midX + dx, y: rect.midY + dy))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 3, lineCap: .round))

                Circle().fill(color).frame(width: 7, height: 7)
                    .position(x: rect.midX, y: rect.midY)
            }
        }
    }

    private func clampUnit(_ v: Double) -> Double { min(max(v, -1), 1) }
}
