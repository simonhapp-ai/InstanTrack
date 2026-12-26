import SwiftUI
import InstanTrackKit

/// From the camera to the diary in two steps on one screen: "Dein Essen" (what was recognised) → "Dein Teller" (summary,
/// send). The second slides in from the right and "Zurück" goes back – never a window on top of a window.
struct MealFlowView: View {
    enum Start: Identifiable {
        case analyze(MealInput)
        /// Barcode, search or the plate's key: nothing to recognise.
        case plate

        var id: String { if case .plate = self { "plate" } else { "analyze" } }
    }

    private enum Step: Hashable { case plate }

    @Environment(\.dismiss) private var dismiss
    let start: Start
    let switchMode: (CaptureMode) -> Void
    @State private var path: [Step] = []

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                switch start {
                case .analyze(let input):
                    MealAnalysisView(input: input, switchMode: switchMode, close: { dismiss() }) { path = [.plate] }
                case .plate:
                    ReviewView(isFirst: true) { dismiss() }
                }
            }
            .navigationDestination(for: Step.self) { _ in ReviewView(isFirst: false) { dismiss() } }
        }
    }
}
