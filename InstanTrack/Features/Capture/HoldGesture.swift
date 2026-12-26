import SwiftUI
import UIKit

/// Press and hold (walkie-talkie): `began` when the finger has rested for a moment, `ended` when it lifts – also when a
/// call or an alert takes the touch away. A quick swipe over it still scrolls.
struct HoldGesture: UIGestureRecognizerRepresentable {
    var isEnabled: Bool
    let began: () -> Void
    let ended: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.15
        recognizer.allowableMovement = 24
        recognizer.isEnabled = isEnabled
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        // Switching it off cancels a running hold, which reports `ended`.
        if recognizer.isEnabled != isEnabled { recognizer.isEnabled = isEnabled }
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began: began()
        case .ended, .cancelled, .failed: ended()
        default: break
        }
    }
}
