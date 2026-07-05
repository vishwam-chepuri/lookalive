import Foundation

/// Convert radians (as reported by Vision) to degrees.
@inlinable public func radiansToDegrees(_ r: Double) -> Double { r * 180.0 / .pi }

/// Head orientation, in **degrees**, as derived from a Vision face observation.
///
/// Sign conventions vary with camera mirroring, so the classifier compares
/// absolute values against thresholds — do not depend on the sign of these.
public struct HeadPose: Equatable, Sendable {
    public var yawDegrees: Double
    public var pitchDegrees: Double
    public var rollDegrees: Double

    public init(yawDegrees: Double, pitchDegrees: Double, rollDegrees: Double = 0) {
        self.yawDegrees = yawDegrees
        self.pitchDegrees = pitchDegrees
        self.rollDegrees = rollDegrees
    }
}
