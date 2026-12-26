import SwiftUI

/// The one question about the AI, asked once right after signing in – photos and spoken text together.
struct AIConsentPage: View {
    @Environment(AppModel.self) private var model
    let done: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Darf die KI dein\nEssen erkennen?").font(.largeTitle.weight(.heavy)).fixedSize(horizontal: false, vertical: true)
                        Text("Wir fragen das nur einmal. Ändern kannst du es jederzeit im Profil.").foregroundStyle(.secondary)
                    }
                    Card {
                        row("camera.fill", Theme.accent, "Deine Essensfotos", "Verkleinert und ohne Ort.")
                        row("mic.fill", Theme.fat, "Was du sagst oder tippst", "Nur der Text, nie deine Stimme.")
                        row("cloud.fill", Theme.teal, "Unser Server und Cloudflare", "Auch in den USA. Gespeichert wird dort nichts.")
                    }
                    Text("Essen kann etwas über deine Gesundheit verraten, deshalb brauchen wir dein ausdrückliches Ja. Ohne die KI suchst du dein Essen selbst oder scannst den Barcode.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                .padding(24)
            }
            HStack(spacing: 10) {
                Button("Nein danke") { answer(false) }.buttonStyle(.chunky(.neutral, size: .large))
                Button("Erlauben") { answer(true) }.buttonStyle(.primary)
            }
            .padding(.horizontal, 24).padding(.vertical, 12)
        }
        .background(Theme.background)
    }

    private func answer(_ allowed: Bool) {
        model.answerAIConsent(allowed)
        done()
    }

    private func row(_ symbol: String, _ tint: Color, _ title: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            IconTile(symbol: symbol, tint: tint, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
