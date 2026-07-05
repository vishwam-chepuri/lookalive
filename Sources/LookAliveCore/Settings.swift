import Foundation

/// User-configurable settings. Codable for persistence; decoding tolerates missing
/// keys so adding a field never invalidates a previously saved config.
public struct Settings: Codable, Equatable, Sendable {
    /// Continuous not-looking time before an alert fires (seconds).
    public var thresholdSeconds: Double
    /// Yaw/pitch thresholds + calibration offsets.
    public var thresholds: GazeThresholds
    /// Consecutive not-looking frames required before the timer starts.
    public var confirmationFrames: Int
    /// Target seconds between processed frames (0.25 ≈ 4 fps).
    public var frameIntervalSeconds: Double
    /// Play a sound when an alert fires.
    public var soundEnabled: Bool
    /// Named system sound to play (e.g. "Submarine", "Glass").
    public var soundName: String
    /// Keep re-playing the sound until the user looks back.
    public var repeatAlert: Bool
    /// Seconds between repeated alert sounds while looking away.
    public var repeatSeconds: Double
    /// Monitoring paused (camera off).
    public var isPaused: Bool

    public init(
        thresholdSeconds: Double = 10,
        thresholds: GazeThresholds = GazeThresholds(),
        confirmationFrames: Int = 10,
        frameIntervalSeconds: Double = 0.25,
        soundEnabled: Bool = true,
        soundName: String = "Alarm",
        repeatAlert: Bool = true,
        repeatSeconds: Double = 5,
        isPaused: Bool = false
    ) {
        self.thresholdSeconds = thresholdSeconds
        self.thresholds = thresholds
        self.confirmationFrames = confirmationFrames
        self.frameIntervalSeconds = frameIntervalSeconds
        self.soundEnabled = soundEnabled
        self.soundName = soundName
        self.repeatAlert = repeatAlert
        self.repeatSeconds = repeatSeconds
        self.isPaused = isPaused
    }

    public static let `default` = Settings()

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Settings.default
        thresholdSeconds = try c.decodeIfPresent(Double.self, forKey: .thresholdSeconds) ?? d.thresholdSeconds
        thresholds = try c.decodeIfPresent(GazeThresholds.self, forKey: .thresholds) ?? d.thresholds
        confirmationFrames = try c.decodeIfPresent(Int.self, forKey: .confirmationFrames) ?? d.confirmationFrames
        frameIntervalSeconds = try c.decodeIfPresent(Double.self, forKey: .frameIntervalSeconds) ?? d.frameIntervalSeconds
        soundEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundEnabled) ?? d.soundEnabled
        soundName = try c.decodeIfPresent(String.self, forKey: .soundName) ?? d.soundName
        repeatAlert = try c.decodeIfPresent(Bool.self, forKey: .repeatAlert) ?? d.repeatAlert
        repeatSeconds = try c.decodeIfPresent(Double.self, forKey: .repeatSeconds) ?? d.repeatSeconds
        isPaused = try c.decodeIfPresent(Bool.self, forKey: .isPaused) ?? d.isPaused
    }

    /// Clamp values to sane ranges so a hand-edited/corrupt config can't misbehave.
    public mutating func sanitize() {
        thresholdSeconds = min(max(thresholdSeconds, 3), 3600)
        confirmationFrames = min(max(confirmationFrames, 1), 60)
        frameIntervalSeconds = min(max(frameIntervalSeconds, 0.05), 2.0)
        thresholds.yawDegrees = min(max(thresholds.yawDegrees, 3), 89)
        thresholds.pitchDegrees = min(max(thresholds.pitchDegrees, 3), 89)
        thresholds.yawOffsetDegrees = min(max(thresholds.yawOffsetDegrees, -45), 45)
        thresholds.pitchOffsetDegrees = min(max(thresholds.pitchOffsetDegrees, -45), 45)
        if soundName.trimmingCharacters(in: .whitespaces).isEmpty { soundName = "Alarm" }
        repeatSeconds = min(max(repeatSeconds, 1), 60)
    }
}
