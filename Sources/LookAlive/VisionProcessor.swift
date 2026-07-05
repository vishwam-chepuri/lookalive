import Foundation
import Vision
import CoreVideo
import ImageIO
import LookAliveCore

/// The result of analyzing one frame. Pose axes are individually optional because
/// Vision can populate them independently.
struct FaceReading {
    let faceDetected: Bool
    let yawDegrees: Double?
    let pitchDegrees: Double?
    let rollDegrees: Double?
    /// Normalized face rect in Vision coordinates (origin bottom-left), for overlay.
    let boundingBox: CGRect?

    /// For the UI readout: present only when both yaw and pitch are known.
    var pose: HeadPose? {
        guard let yaw = yawDegrees, let pitch = pitchDegrees else { return nil }
        return HeadPose(yawDegrees: yaw, pitchDegrees: pitch, rollDegrees: rollDegrees ?? 0)
    }
}

/// Runs Vision head-pose detection on a single pixel buffer.
///
/// Uses `VNDetectFaceRectanglesRequest` revision 3, which computes yaw, pitch and
/// roll (lighter than the landmarks request). `pitch` is optional and may be nil;
/// callers treat a face with nil pose as "looking" (see `classifyGaze`).
final class VisionProcessor {
    func process(pixelBuffer: CVPixelBuffer,
                 orientation: CGImagePropertyOrientation = .up) -> FaceReading {
        let request = VNDetectFaceRectanglesRequest()
        request.revision = VNDetectFaceRectanglesRequestRevision3

        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer,
                                            orientation: orientation,
                                            options: [:])
        do {
            try handler.perform([request])
        } catch {
            return FaceReading(faceDetected: false, yawDegrees: nil, pitchDegrees: nil, rollDegrees: nil, boundingBox: nil)
        }

        let results = request.results ?? []
        // Use the largest face (closest / most likely the user).
        guard let obs = results.max(by: { faceArea($0) < faceArea($1) }) else {
            return FaceReading(faceDetected: false, yawDegrees: nil, pitchDegrees: nil, rollDegrees: nil, boundingBox: nil)
        }
        return FaceReading(
            faceDetected: true,
            yawDegrees: obs.yaw.map { radiansToDegrees($0.doubleValue) },
            pitchDegrees: obs.pitch.map { radiansToDegrees($0.doubleValue) },
            rollDegrees: obs.roll.map { radiansToDegrees($0.doubleValue) },
            boundingBox: obs.boundingBox
        )
    }

    private func faceArea(_ o: VNFaceObservation) -> CGFloat {
        o.boundingBox.width * o.boundingBox.height
    }
}
