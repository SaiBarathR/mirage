import Foundation

/// How long to wait before trying to bring a display back.
public enum RetryPolicy {
    /// Fast attempts first, for a WindowServer hiccup.
    public static let fastDelays: [TimeInterval] = [1, 2, 4, 8, 16, 30, 30, 30, 30, 30]
    /// After the fast attempts, a display that should always be up (connect at
    /// launch) keeps being tried at this pace: on a closed-lid or remote Mac it
    /// may be the only screen, and nobody is there to switch it back on.
    public static let slowDelay: TimeInterval = 60
    /// How many times a refused set of modes is retried before it counts as
    /// a real refusal rather than a hiccup at login.
    public static let modeRefusalRetries = 3

    /// The delay before attempt `attempt` (0-based), or nil to give up.
    public static func delay(attempt: Int, keepsTrying: Bool) -> TimeInterval? {
        if attempt < fastDelays.count { return fastDelays[max(0, attempt)] }
        return keepsTrying ? slowDelay : nil
    }
}
