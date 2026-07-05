import Foundation

/// Events emitted by `NotLookingTimer` as the not-looking episode evolves.
public enum NotLookingEvent: Equatable, Sendable {
    /// A new not-looking episode began (wall-clock epoch seconds).
    case started(at: TimeInterval)
    /// The episode crossed the alert threshold (continuous duration, seconds).
    case alert(duration: TimeInterval)
    /// The episode ended because the user looked back / left.
    case ended(start: TimeInterval, duration: TimeInterval)
}

/// Accumulates *continuous* not-looking time and fires once per episode when the
/// threshold is crossed. All time is injected, so it is fully deterministic in
/// tests. `monoNow` should be a monotonic clock (e.g. CACurrentMediaTime) for
/// durations; `wallNow` is epoch seconds used only for logging timestamps.
public struct NotLookingTimer {
    public var thresholdSeconds: Double

    private var episodeStartMono: TimeInterval?
    private var episodeStartWall: TimeInterval?
    private var hasAlerted: Bool

    public init(thresholdSeconds: Double) {
        self.thresholdSeconds = thresholdSeconds
        self.episodeStartMono = nil
        self.episodeStartWall = nil
        self.hasAlerted = false
    }

    public var isActive: Bool { episodeStartMono != nil }

    /// Current continuous not-looking duration, 0 when not in an episode.
    public func elapsed(now monoNow: TimeInterval) -> TimeInterval {
        guard let start = episodeStartMono else { return 0 }
        return max(0, monoNow - start)
    }

    /// Advance the timer for one tick. Returns any events produced this tick.
    @discardableResult
    public mutating func update(isNotLooking: Bool, monoNow: TimeInterval, wallNow: TimeInterval) -> [NotLookingEvent] {
        var events: [NotLookingEvent] = []
        if isNotLooking {
            if episodeStartMono == nil {
                episodeStartMono = monoNow
                episodeStartWall = wallNow
                hasAlerted = false
                events.append(.started(at: wallNow))
            }
            let duration = monoNow - (episodeStartMono ?? monoNow)
            if !hasAlerted && duration >= thresholdSeconds {
                hasAlerted = true
                events.append(.alert(duration: duration))
            }
        } else if let startMono = episodeStartMono {
            let duration = monoNow - startMono
            events.append(.ended(start: episodeStartWall ?? wallNow, duration: duration))
            episodeStartMono = nil
            episodeStartWall = nil
            hasAlerted = false
        }
        return events
    }

    /// Abandon any in-progress episode without emitting an `ended` event
    /// (e.g. when monitoring is paused).
    public mutating func reset() {
        episodeStartMono = nil
        episodeStartWall = nil
        hasAlerted = false
    }
}
