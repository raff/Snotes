/// When to autosave: shortly after typing stops, but never leaving an edit
/// unsaved for longer than `maximum`.
public struct SaveSchedule: Sendable {
    public var idle: Duration
    public var maximum: Duration
    private var firstUnsavedEdit: ContinuousClock.Instant?

    public init(idle: Duration = .seconds(1), maximum: Duration = .seconds(5)) {
        self.idle = idle
        self.maximum = maximum
    }

    /// Records an edit and returns the time by which to save.
    public mutating func deadline(afterEditAt now: ContinuousClock.Instant) -> ContinuousClock.Instant {
        let first = firstUnsavedEdit ?? now
        firstUnsavedEdit = first
        return min(now + idle, first + maximum)
    }

    public mutating func reset() {
        firstUnsavedEdit = nil
    }
}
