import Foundation

/// Debounces the raw per-frame gaze signal so brief glances don't trigger, while
/// letting a look-back reset the state immediately.
///
/// - Transitioning **into** `.notLooking` requires `confirmFrames` consecutive
///   not-looking frames (a short single glance is ignored).
/// - Transitioning to `.looking` is confirmed by a **single** frame, so the
///   not-looking timer resets the moment you look back. Transitioning to `.away`
///   is debounced too, so a one-frame face-detection dropout during a turned-away
///   stretch does not end (and reset) a not-looking episode.
public struct AttentionSmoother {
    public var confirmFrames: Int

    private var stable: RawGaze
    private var candidate: RawGaze
    private var candidateCount: Int

    public init(confirmFrames: Int, initial: RawGaze = .looking) {
        self.confirmFrames = max(1, confirmFrames)
        self.stable = initial
        self.candidate = initial
        self.candidateCount = 0
    }

    public var current: RawGaze { stable }

    /// Feed one raw classification, get back the current stable state.
    @discardableResult
    public mutating func update(_ raw: RawGaze) -> RawGaze {
        if raw == stable {
            candidate = raw
            candidateCount = 0
            return stable
        }
        if raw == candidate {
            candidateCount += 1
        } else {
            candidate = raw
            candidateCount = 1
        }
        // Only a look-back to `.looking` is instant. Entering `.notLooking` and
        // dropping to `.away` are both debounced, so a brief glance or a one-frame
        // face-detection dropout doesn't start or reset a not-looking episode.
        let needed = (raw == .looking) ? 1 : max(1, confirmFrames)
        if candidateCount >= needed {
            stable = raw
            candidateCount = 0
        }
        return stable
    }

    /// Reset to a known state (e.g. after resuming from pause).
    public mutating func reset(to state: RawGaze = .looking) {
        stable = state
        candidate = state
        candidateCount = 0
    }
}
