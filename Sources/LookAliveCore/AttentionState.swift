import Foundation

/// The raw, per-decision classification produced from a single (smoothed) signal.
public enum RawGaze: String, Equatable, Sendable {
    case away          // no face detected
    case looking       // face detected AND facing the screen
    case notLooking    // face detected BUT turned away
}

/// The user-facing state surfaced by the engine (adds `paused`).
public enum AttentionState: String, Equatable, Sendable {
    case away
    case looking
    case notLooking
    case paused

    public init(_ raw: RawGaze) {
        switch raw {
        case .away: self = .away
        case .looking: self = .looking
        case .notLooking: self = .notLooking
        }
    }
}
