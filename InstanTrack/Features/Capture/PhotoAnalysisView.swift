import SwiftUI
import InstanTrackKit

/// After the shutter: the photo, what the AI recognised (editable), then "Weiter" to the review.
/// Without AI the photo is kept for the check-in and the food is searched or spoken instead.
struct PhotoAnalysisView: View {
    enum Phase: Equatable {
        case analyzing
        case results
        case failed(String)
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let image: UIImage
    let switchMode: (CaptureMode) -> Void
    let done: () -> Void

    @State private var phase: Phase = .analyzing
    @State private var items: [LoggedFood] = []
    @State private var editing: LoggedFood?
    private let ai = AppleFoodAI()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: 280)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .accessibilityLabel("Dein Foto")
                    switch phase {
                    case .analyzing:
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Ich schaue mir dein Essen an …").font(.headline)
                        }
                        .frame(maxWidth: .infinity, minHeight: 80)
                    case .results:
                        CardSection("Erkannt") {
                            ForEach(items) { item in
                                Button { editing = item } label: { FoodRow(item: item) }.buttonStyle(.plain)
                                    .contextMenu { Button("Entfernen", role: .destructive) { items.removeAll { $0.id == item.id } } }
                            }
                        }
                        Text("Mengen sind geschätzt – tippe auf eine Zeile, um sie anzupassen.").font(.caption).foregroundStyle(.secondary)
                    case .failed(let reason):
                        Card {
                            Label(reason, systemImage: "sparkles").font(.subheadline.weight(.semibold))
                            Text("Dein Foto bleibt für den Check-in dabei – such das Essen oder sprich es ein.")
                                .font(.subheadline).foregroundStyle(.secondary)
                            HStack(spacing: 10) {
                                Button { keepPhoto(then: .search) } label: { Label("Suchen", systemImage: "magnifyingglass") }
                                    .buttonStyle(.chunky(.neutral, size: .large))
                                Button { keepPhoto(then: .voice) } label: { Label("Sprechen", systemImage: "mic.fill") }
                                    .buttonStyle(.chunky(.neutral, size: .large))
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Dein Essen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Weiter", action: accept).fontWeight(.bold).disabled(items.isEmpty)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if phase == .results {
                    Button("Weiter", action: accept).buttonStyle(.primary).disabled(items.isEmpty).padding(.horizontal, 20).padding(.bottom, 8)
                }
            }
            .sheet(item: $editing) { item in
                AmountSheet(food: item.food, origin: .photo, existing: item) { updated in
                    if let index = items.firstIndex(where: { $0.id == updated.id }) { items[index] = updated }
                }
            }
        }
        .task { await analyze() }
    }

    private func analyze() async {
        guard ai.supportsPhotos else {
            phase = .failed(ai.availability.isReady ? "Fotos erkennt die KI auf dem iPhone ab iOS 27." : reason)
            return
        }
        do {
            let recognized = try await ai.recognize(photo: image)
            items = FoodResolver.resolve(recognized, known: model.data.knownFoods, origin: .photo)
            phase = .results
        } catch {
            phase = .failed((error as? LocalizedError)?.errorDescription ?? "Die Erkennung hat nicht geklappt.")
        }
    }

    private var reason: String {
        if case .unavailable(let text) = ai.availability { return text }
        return "Die KI ist gerade nicht verfügbar."
    }

    private func keepPhoto(then mode: CaptureMode) {
        model.draftPhoto = image
        switchMode(mode)
        dismiss()
    }

    private func accept() {
        model.draftPhoto = image
        model.addToDraft(items)
        done()
        dismiss()
    }
}

/// A food line: emoji, name, amount, source, kcal.
struct FoodRow: View {
    let item: LoggedFood
    var showsChevron = true

    var body: some View {
        HStack(spacing: 12) {
            Text(item.food.emoji).font(.title2).frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.background))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.food.name).font(.headline).lineLimit(1)
                HStack(spacing: 6) {
                    Text(item.amountText).font(.caption).foregroundStyle(.secondary)
                    if item.food.source == .aiEstimate { SourceTag(text: "geschätzt", color: Theme.gold) }
                }
            }
            Spacer(minLength: 6)
            Text(item.nutrients.kcal.map { "\($0.kcalText) kcal" } ?? "? kcal")
                .font(.subheadline.weight(.heavy)).monospacedDigit()
            if showsChevron { Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
