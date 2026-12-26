import AVFoundation
import Speech
import InstanTrackKit

/// Something important the app does not know yet. It never interrupts: a small red "!" on the tab and the profile leads there.
/// A clear "no" is an answer – only what was never answered counts.
enum OpenPoint: String, CaseIterable, Identifiable {
    case ai, goal, microphone
    var id: Self { self }

    var title: String {
        switch self {
        case .ai: "Darf die KI dein Essen erkennen?"
        case .goal: "Dein Alltag fehlt noch"
        case .microphone: "Mikrofon noch nicht erlaubt"
        }
    }

    var reason: String {
        switch self {
        case .ai: "Ohne deine Antwort erkennt die App keine Fotos."
        case .goal: "Ohne diese Angabe stimmt dein Tagesziel nicht genau."
        case .microphone: "Damit du Essen einfach einsprechen kannst."
        }
    }
}

extension AppModel {
    var openPoints: [OpenPoint] {
        OpenPoint.allCases.filter { point in
            switch point {
            case .ai: needsAIAnswer
            case .goal: data.profile?.everyday == nil
            case .microphone: UIPreview.name == nil && Self.microphoneNeverAsked
            }
        }
    }

    private static var microphoneNeverAsked: Bool {
        SFSpeechRecognizer.authorizationStatus() == .notDetermined || AVAudioApplication.shared.recordPermission == .undetermined
    }
}
