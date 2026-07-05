import Foundation

/// Tunable thresholds that decide whether a head pose counts as "facing the screen".
///
/// `*Offset` values re-center the pose so a webcam that sits below eye level (a
/// persistent pitch bias) can be calibrated to read ~0 when you look straight on.
public struct GazeThresholds: Equatable, Sendable, Codable {
    public var yawDegrees: Double
    public var pitchDegrees: Double
    public var yawOffsetDegrees: Double
    public var pitchOffsetDegrees: Double

    public init(
        yawDegrees: Double = 20,
        pitchDegrees: Double = 10,
        yawOffsetDegrees: Double = 0,
        pitchOffsetDegrees: Double = 0
    ) {
        self.yawDegrees = yawDegrees
        self.pitchDegrees = pitchDegrees
        self.yawOffsetDegrees = yawOffsetDegrees
        self.pitchOffsetDegrees = pitchOffsetDegrees
    }

    // Tolerate missing keys from older persisted settings.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = GazeThresholds()
        yawDegrees = try c.decodeIfPresent(Double.self, forKey: .yawDegrees) ?? d.yawDegrees
        pitchDegrees = try c.decodeIfPresent(Double.self, forKey: .pitchDegrees) ?? d.pitchDegrees
        yawOffsetDegrees = try c.decodeIfPresent(Double.self, forKey: .yawOffsetDegrees) ?? d.yawOffsetDegrees
        pitchOffsetDegrees = try c.decodeIfPresent(Double.self, forKey: .pitchOffsetDegrees) ?? d.pitchOffsetDegrees
    }
}

/// Pure classification from the individually-optional pose axes. No state, no side
/// effects — trivially testable.
///
/// - No face → `.away`.
/// - Face but neither axis known → `.looking` (benefit of the doubt: never nag
///   when we truly can't tell).
/// - Otherwise evaluate whichever axes ARE known; a missing axis is treated as
///   satisfied so a single dropped axis can't hide a turn on the known axis, and
///   can't cause a false not-looking via a calibration offset on the missing axis.
public func classifyGaze(faceDetected: Bool, yaw: Double?, pitch: Double?, thresholds: GazeThresholds) -> RawGaze {
    guard faceDetected else { return .away }
    guard yaw != nil || pitch != nil else { return .looking }
    let yawOK = yaw.map { abs($0 - thresholds.yawOffsetDegrees) <= thresholds.yawDegrees } ?? true
    let pitchOK = pitch.map { abs($0 - thresholds.pitchOffsetDegrees) <= thresholds.pitchDegrees } ?? true
    return (yawOK && pitchOK) ? .looking : .notLooking
}

/// Convenience overload from a fully-known `HeadPose` (or none).
public func classifyGaze(faceDetected: Bool, pose: HeadPose?, thresholds: GazeThresholds) -> RawGaze {
    classifyGaze(faceDetected: faceDetected, yaw: pose?.yawDegrees, pitch: pose?.pitchDegrees, thresholds: thresholds)
}
