import Foundation

enum RecordingDuration {
    static let maximumSeconds = 24 * 60 * 60

    static func customSeconds(_ text: String) -> Int? {
        guard let seconds = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
              (1...maximumSeconds).contains(seconds) else { return nil }
        return seconds
    }

    static func remaining(limitSeconds: Int, elapsed: TimeInterval) -> Int? {
        guard (1...maximumSeconds).contains(limitSeconds), elapsed.isFinite else { return nil }
        return Int(ceil(max(0, Double(limitSeconds) - max(0, elapsed))))
    }

    static func announcement(remaining: Int) -> String? {
        switch remaining {
        case 10: return "10 seconds remaining"
        case 1...9: return "\(remaining)"
        default: return nil
        }
    }
}
