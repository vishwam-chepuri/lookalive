import Foundation

/// One recorded not-looking episode. Timestamps and durations only — never images.
public struct NotLookingRecord: Codable, Equatable, Sendable {
    public var start: TimeInterval   // wall-clock epoch seconds
    public var duration: TimeInterval

    public init(start: TimeInterval, duration: TimeInterval) {
        self.start = start
        self.duration = duration
    }
}

/// Aggregated stats for a single calendar day (local time).
public struct DailyStats: Codable, Equatable, Sendable {
    public var dayKey: String        // "yyyy-MM-dd"
    public var lookingSeconds: TimeInterval
    public var notLookingSeconds: TimeInterval
    public var awaySeconds: TimeInterval
    public var alertCount: Int
    public var events: [NotLookingRecord]

    public init(
        dayKey: String,
        lookingSeconds: TimeInterval = 0,
        notLookingSeconds: TimeInterval = 0,
        awaySeconds: TimeInterval = 0,
        alertCount: Int = 0,
        events: [NotLookingRecord] = []
    ) {
        self.dayKey = dayKey
        self.lookingSeconds = lookingSeconds
        self.notLookingSeconds = notLookingSeconds
        self.awaySeconds = awaySeconds
        self.alertCount = alertCount
        self.events = events
    }

    /// Total time we consider the user "present" (looking + not looking).
    public var presentSeconds: TimeInterval { lookingSeconds + notLookingSeconds }

    /// Fraction (0...1) of present time spent actually looking; 0 when no present time.
    public var focusFraction: Double {
        let present = presentSeconds
        return present > 0 ? lookingSeconds / present : 0
    }

    public mutating func addTime(_ state: RawGaze, seconds: TimeInterval) {
        guard seconds > 0 else { return }
        switch state {
        case .looking: lookingSeconds += seconds
        case .notLooking: notLookingSeconds += seconds
        case .away: awaySeconds += seconds
        }
    }

    public mutating func addAlert() { alertCount += 1 }

    /// Cap the retained log so it can't grow without bound.
    public mutating func addEvent(_ record: NotLookingRecord, cap: Int = 500) {
        events.append(record)
        if events.count > cap { events.removeFirst(events.count - cap) }
    }
}

/// Format a duration as a compact human string, e.g. "1h 05m", "12m 30s", "8s".
public func formatDuration(_ seconds: TimeInterval) -> String {
    let total = Int(seconds.rounded())
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 { return "\(h)h \(String(format: "%02d", m))m" }
    if m > 0 { return "\(m)m \(String(format: "%02d", s))s" }
    return "\(s)s"
}
