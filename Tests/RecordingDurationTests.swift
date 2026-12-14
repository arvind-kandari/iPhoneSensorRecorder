// Run: swiftc Sources/RecordingDuration.swift Tests/RecordingDurationTests.swift -o /tmp/recording-duration-tests && /tmp/recording-duration-tests
@main
enum RecordingDurationTests {
    static func main() {
        precondition(RecordingDuration.remaining(limitSeconds: 0, elapsed: 10_000) == nil)
        for limit in [30, 60, 120, 75] {
            precondition(RecordingDuration.remaining(limitSeconds: limit, elapsed: 0) == limit)
            precondition(RecordingDuration.remaining(limitSeconds: limit, elapsed: Double(limit) - 0.1) == 1)
            precondition(RecordingDuration.remaining(limitSeconds: limit, elapsed: Double(limit)) == 0)
            precondition(RecordingDuration.remaining(limitSeconds: limit, elapsed: Double(limit) + 1) == 0)
        }
        precondition(RecordingDuration.remaining(limitSeconds: 30, elapsed: -1) == 30)
        precondition(RecordingDuration.remaining(limitSeconds: 30, elapsed: .nan) == nil)
        precondition(RecordingDuration.remaining(limitSeconds: 30, elapsed: .infinity) == nil)
        precondition(RecordingDuration.customSeconds(" 75 ") == 75)
        precondition(RecordingDuration.customSeconds("86400") == 86400)
        for invalid in ["", "0", "-1", "1.5", "abc", "86401", "9999999999999999999999"] {
            precondition(RecordingDuration.customSeconds(invalid) == nil)
        }
        for remaining in [0, 11, 30] {
            precondition(RecordingDuration.announcement(remaining: remaining) == nil)
        }
        precondition(RecordingDuration.announcement(remaining: 10) == "10 seconds remaining")
        for remaining in 1...9 {
            precondition(RecordingDuration.announcement(remaining: remaining) == "\(remaining)")
        }
        // An unchanged active-recording timestamp during a pause leaves the remaining time unchanged.
        precondition(RecordingDuration.remaining(limitSeconds: 30, elapsed: 12) == 18)
        precondition(RecordingDuration.remaining(limitSeconds: 30, elapsed: 12) == 18)
        precondition(RecordingDuration.remaining(limitSeconds: 30, elapsed: 13) == 17)
        print("Passed recording-duration, custom-input, expiry, and spoken-warning tests.")
    }
}
