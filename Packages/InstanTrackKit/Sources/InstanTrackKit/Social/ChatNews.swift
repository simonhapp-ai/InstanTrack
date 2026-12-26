import Foundation

/// What waits in a chat: check-ins are opened one by one as big cards ("snaps", pink), plain messages are simply there when
/// the chat opens (blue).
public struct ChatNews: Hashable, Sendable {
    public var snaps: Int
    public var texts: Int

    public init(snaps: Int = 0, texts: Int = 0) {
        self.snaps = snaps
        self.texts = texts
    }

    public init(_ messages: [ChatMessage]) {
        let new = messages.filter(\.isUnopened)
        snaps = new.count(where: \.isSnap)
        texts = new.count - snaps
    }

    public var total: Int { snaps + texts }

    /// More than nine is just "a lot".
    public static func label(_ count: Int) -> String { count > 9 ? "9+" : "\(count)" }
}

extension ChatMessage {
    /// Shown as a big card before the chat: a check-in, or the goal reached with it.
    public var isSnap: Bool {
        switch kind {
        case .checkIn, .goalReached: true
        case .text, .reacted: false
        }
    }
}

extension CheckInSnapshot {
    /// How the check-in was captured, also for messages from older app versions.
    public var style: CaptureOrigin { photoFile != nil ? .photo : origin ?? .manual }
}

/// Where the foods lie on the plate: one in the middle, a few in a ring, many around a middle one. All in units of the plate's
/// diameter, (0, 0) = its centre.
public enum PlateLayout {
    public struct Spot: Hashable, Sendable {
        public var x: Double
        public var y: Double
        public var size: Double
        /// Degrees – a little crooked looks served, not sorted.
        public var tilt: Double
    }

    /// `weights`: the share of each food (kcal), nil = unknown. More of something is drawn a little bigger.
    public static func spots(weights: [Double?]) -> [Spot] {
        let count = weights.count
        guard count > 0 else { return [] }
        let hasMiddle = count == 1 || count > 5
        let ring = hasMiddle ? count - 1 : count
        let (radius, size): (Double, Double) = switch count {
        case 1: (0, 0.46)
        case 2: (0.17, 0.33)
        case 3: (0.19, 0.29)
        case 4: (0.21, 0.27)
        case 5: (0.235, 0.24)
        case 6: (0.265, 0.24)
        default: (0.275, 0.215)
        }
        let known = weights.compactMap { $0 }.filter { $0 > 0 }
        let mean = known.isEmpty ? 0 : known.reduce(0, +) / Double(known.count)
        return weights.enumerated().map { index, weight in
            // Square root: twice the kcal is not twice as wide.
            let factor = weight.map { mean > 0 ? min(1.15, max(0.8, ($0 / mean).squareRoot())) : 1 } ?? 1
            let tilt = count == 1 ? 0 : [-9.0, 7, -4, 10, -7, 5, -10, 8][index % 8]
            if hasMiddle, index == 0 { return Spot(x: 0, y: 0, size: size * factor, tilt: tilt) }
            let position = Double(hasMiddle ? index - 1 : index) / Double(ring)
            // Two lie side by side, otherwise the first one is on top.
            let angle = position * 2 * .pi + (count == 2 ? .pi * 0.92 : -.pi / 2)
            return Spot(x: cos(angle) * radius, y: sin(angle) * radius, size: size * factor, tilt: tilt)
        }
    }
}
