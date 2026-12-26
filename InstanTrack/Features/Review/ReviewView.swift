import SwiftUI
import InstanTrackKit

/// Second part of the flow: what's on the plate, organised in four calm blocks –
/// macros · foods (editable) · micros (top 5, expandable) · send to (logbook + friends).
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    /// Opened directly (not after "Dein Essen"): then "Später" keeps the plate (bar in Erfassen), otherwise the system's back key.
    let isFirst: Bool
    let close: () -> Void
    @State private var editing: LoggedFood?
    @State private var microsExpanded = false
    @State private var recipients: Set<UUID> = []
    @State private var didPreselect = false
    @State private var isSearching = false

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let photo = model.draftPhoto {
                    Image(uiImage: photo).resizable().scaledToFill()
                        .frame(maxWidth: .infinity).frame(height: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .accessibilityLabel("Foto deines Essens")
                }
                MealSummaryCard(meal: model.draftNutrients, dayBefore: model.nutrients(on: model.mealDay), goals: model.goals(on: model.mealDay))
                foodList
                FoodAddCard(title: "Fehlt etwas?", present: model.draft, showsRecent: false, isSearching: $isSearching, add: { model.addToDraft([$0]) }) { editing = $0 }
                MicrosCard(nutrients: model.draftNutrients, expanded: $microsExpanded)
                MealPickerCard()
                SendToSection(recipients: $recipients)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .foodAddScroll(isSearching, proxy)
        }
        .background(Theme.background)
        .navigationTitle("Dein Teller")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if isFirst { ToolbarItem(placement: .cancellationAction) { Button("Später", action: close) } }
            ToolbarItem(placement: .destructiveAction) {
                Button("Verwerfen", role: .destructive) { model.discardDraft(); close() }.foregroundStyle(Theme.negative)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button(action: send) {
                Label(sendTitle, systemImage: model.isAddingLater ? "checkmark" : "paperplane.fill").lineLimit(1).minimumScaleFactor(0.75)
            }
            .buttonStyle(.primary)
            .disabled(model.draft.isEmpty)
            .padding(.horizontal, 20).padding(.vertical, 8)
            .background(Theme.background)
        }
        .onAppear { if ["review-amount", "review-swap", "review-values"].contains(UIPreview.name) { editing = model.draft.first } }
        .sheet(item: $editing) { item in
            AmountSheet(food: item.food, origin: item.origin, existing: item) { updated in
                if model.draft.contains(where: { $0.id == updated.id }) { model.updateDraft(updated) } else { model.addToDraft([updated]) }
            }
        }
        .onAppear {
            guard !didPreselect else { return }
            didPreselect = true
            // Sending stays one tap.
            recipients = model.suggestedRecipients
        }
    }

    /// The key names the meal: whoever does not scroll down still sees where it goes.
    private var sendTitle: String {
        let slot = model.mealSlot.title
        if model.isAddingLater { return "\(slot) \(model.forDay(model.mealDay)) eintragen" }
        return recipients.isEmpty ? "\(slot) ins Tagebuch" : "\(slot) senden · Tagebuch + \(recipients.count)"
    }

    private var foodList: some View {
        CardSection(title: "Auf dem Teller") {
            Button(action: close) { Label("Kamera", systemImage: "camera.fill").font(.subheadline.weight(.bold)) }
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("Mit der Kamera mehr hinzufügen")
        } content: {
            if model.draft.isEmpty {
                EmptyHint(symbol: "fork.knife", title: "Noch leer", message: "Füg dein Essen über Foto, Barcode, Sprechen oder Suchen hinzu.")
            }
            EditableFoodList(items: model.draft, edit: { editing = $0 }, remove: { model.removeFromDraft($0.id) })
        }
    }

    private func send() {
        model.sendDraft(to: (model.groups.map(\.id) + model.friends.map(\.id)).filter(recipients.contains))
        close()
    }
}

/// This meal (calories and what they are made of), and below it where the day lands afterwards.
struct MealSummaryCard: View {
    let meal: Nutrients
    let dayBefore: Nutrients
    let goals: DailyGoals
    var dayTitle = "Dein Tag danach"

    var body: some View {
        let after = (dayBefore.kcal ?? 0) + (meal.kcal ?? 0)
        let left = goals.kcal.rounded() - after.rounded()
        Card {
            EnergySplitView(meal, note: "Diese Mahlzeit")
            Rectangle().fill(Theme.border).frame(height: 1.5)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Text(dayTitle).font(.subheadline.weight(.heavy))
                    Spacer(minLength: 6)
                    Text("\(after.kcalText) von \(goals.kcal.kcalText) kcal").font(.subheadline.weight(.heavy)).monospacedDigit()
                }
                .lineLimit(1).minimumScaleFactor(0.8)
                ChunkyProgressBar(value: after / goals.kcal, color: Theme.kcal, height: 12)
                Text(left >= 0 ? "noch \(left.kcalText) kcal frei" : "\((-left).kcalText) kcal über dem Ziel")
                    .font(.caption.weight(.bold)).foregroundStyle(left >= 0 ? .secondary : Theme.flame)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The five most significant micronutrients; tap anywhere on the card to see all (plus sugar, saturated fat, salt).
struct MicrosCard: View {
    let nutrients: Nutrients
    @Binding var expanded: Bool

    var body: some View {
        let all = MicroRanking.all(nutrients)
        Card {
            FoldHeader(symbol: "pills.fill", tint: Theme.fat, title: "Vitamine & Mineralstoffe",
                       detail: all.isEmpty ? "Für diese Lebensmittel nicht bekannt" : "\(all.count) Werte", isOpen: expanded, canOpen: !all.isEmpty) {
                expanded.toggle()
            }
            if expanded { MicroList(nutrients: nutrients) } else if !all.isEmpty {
                HStack(spacing: 6) { ForEach(all.prefix(5)) { MicroChip(value: $0) } }
            }
        }
    }
}

/// All known micronutrients with their share of the daily need.
struct MicroList: View {
    let nutrients: Nutrients

    var body: some View {
        VStack(spacing: 10) {
            ForEach(MicroRanking.all(nutrients)) { MicroRow(value: $0) }
            let extras: [(String, Double?)] = [("Zucker", nutrients.sugar), ("Gesättigte Fettsäuren", nutrients.saturatedFat), ("Salz", nutrients.salt)]
            ForEach(extras.filter { $0.1 != nil }, id: \.0) { name, value in
                HStack {
                    Text(name).font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(String(format: "%.1f g", value ?? 0).replacingOccurrences(of: ".", with: ",")).font(.subheadline).monospacedDigit()
                }
            }
            Text("% = Anteil am Tagesbedarf (EU-Referenzwerte). Richtwerte, keine Laboranalyse.")
                .font(.caption2).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct MicroChip: View {
    let value: MicroValue

    var body: some View {
        VStack(spacing: 4) {
            ProgressRing(value: value.fraction, color: value.nutrient.isVitamin ? Theme.teal : Theme.fat, lineWidth: 5) {
                Text("\(Int((value.fraction * 100).rounded()))").font(.system(size: 12, weight: .heavy, design: .rounded)).monospacedDigit()
            }
            .frame(width: 44, height: 44)
            Text(value.nutrient.title.replacingOccurrences(of: "Vitamin ", with: "Vit. "))
                .font(.system(size: 10, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(value.nutrient.title): \(Int((value.fraction * 100).rounded())) Prozent des Tagesbedarfs")
    }
}

struct MicroRow: View {
    let value: MicroValue

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(value.nutrient.title).font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(value.amountText) · \(Int((value.fraction * 100).rounded())) %").font(.subheadline).monospacedDigit().foregroundStyle(.secondary)
            }
            ChunkyProgressBar(value: value.fraction, color: value.nutrient.isVitamin ? Theme.teal : Theme.fat, height: 8)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Which meal this is, and for which day. Preselected, so sending stays one tap; the day unfolds only when needed.
struct MealPickerCard: View {
    @Environment(AppModel.self) private var model
    @State private var showsDays = UIPreview.name == "review-later"

    var body: some View {
        let day = model.mealDay
        CardSection("Welche Mahlzeit?") {
            SlotTiles(selection: Binding(get: { model.mealSlot }, set: { model.chosenSlot = $0 }), tracked: model.trackedSlots(on: day))
            FoldHeader(symbol: "calendar", tint: Theme.accent, title: model.forDay(day).replacing("für", with: "Für", maxReplacements: 1),
                       detail: model.isAddingLater ? "Steht nur in deinem Tagebuch" : "Etwas nachtragen? Tag ändern", isOpen: showsDays) { showsDays.toggle() }
            if showsDays {
                WeekStrip(selected: Binding(get: { day }, set: { model.chooseDay($0) }))
                Text("Ältere Tage findest du im Tagebuch über den Kalender.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// Frühstück · Mittag · Abend. A tick = there is already something in; another entry is fine.
struct SlotTiles: View {
    @Binding var selection: DaySlot
    let tracked: Set<DaySlot>

    var body: some View {
        HStack(spacing: 8) {
            ForEach(DaySlot.allCases, id: \.self) { slot in
                let isSelected = slot == selection
                Button { withAnimation(Theme.Motion.standard) { selection = slot } } label: {
                    VStack(spacing: 5) {
                        Image(systemName: slot.symbol).font(.title3.weight(.bold)).foregroundStyle(isSelected ? Theme.accent : .secondary).frame(height: 24)
                        Text(slot.title).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, minHeight: 66)
                    .overlay(alignment: .topTrailing) {
                        if tracked.contains(slot) {
                            Image(systemName: "checkmark.circle.fill").font(.caption.weight(.bold)).foregroundStyle(Theme.teal).padding(7)
                                .accessibilityHidden(true) // iOS reads a tick as "selected"
                        }
                    }
                }
                .buttonStyle(.tile(selected: isSelected, corner: 14))
                .accessibilityLabel(slot.title + (tracked.contains(slot) ? ", schon etwas eingetragen" : ""))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Who gets the check-in: always the logbook, plus the chosen friends (and the feed later). What is added later is only for the logbook.
struct SendToSection: View {
    @Environment(AppModel.self) private var model
    @Binding var recipients: Set<UUID>

    var body: some View {
        let slot = model.mealSlot, day = model.mealDay
        CardSection(model.isAddingLater ? "Eintragen in" : "Senden an") {
            HStack(spacing: 12) {
                IconTile(symbol: "book.closed.fill", tint: Theme.accent, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mein Tagebuch").font(.headline)
                    Text("\(slot.title), \(model.dayName(day))").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Theme.teal)
            }
            .accessibilityElement(children: .combine)
            if model.isAddingLater {
                Text("Nachgetragenes geht nicht an Freunde und ändert keine Flamme.").font(.caption).foregroundStyle(.secondary)
            } else {
                people(slot: slot, day: day)
            }
        }
    }

    @ViewBuilder
    private func people(slot: DaySlot, day: LocalDay) -> some View {
        if model.friends.isEmpty {
            Text("Füg Freunde hinzu, um Flammen zu sammeln – im Tab Freunde.").font(.caption).foregroundStyle(.secondary)
        } else {
            Rectangle().fill(Theme.border).frame(height: 1.5)
            if !model.groups.isEmpty {
                Text("Gruppen").font(.subheadline.weight(.bold))
                ForEach(model.groups) { group in
                    let selected = recipients.contains(group.id)
                    Button {
                        if selected { recipients.remove(group.id) } else { recipients.insert(group.id) }
                    } label: {
                        HStack(spacing: 12) {
                            GroupAvatar(group: group, size: 38)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(group.name).font(.headline).lineLimit(1)
                                Text(group.members.map(\.firstName).formatted(.list(type: .and))).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                                .font(.title2).foregroundStyle(selected ? Theme.accent : Theme.border)
                        }
                        .padding(10)
                    }
                    .buttonStyle(.tile(selected: selected))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            let friendIDs = Set(model.friends.map(\.id))
            let allSelected = friendIDs.isSubset(of: recipients)
            HStack {
                Text("Freunde").font(.subheadline.weight(.bold))
                Spacer()
                Button(allSelected ? "Keine" : "Alle") {
                    if allSelected { recipients.subtract(friendIDs) } else { recipients.formUnion(friendIDs) }
                }
                .font(.subheadline.weight(.bold))
            }
            ForEach(model.friends) { friend in
                let flame = model.flame(for: friend)
                let selected = recipients.contains(friend.id)
                Button {
                    if selected { recipients.remove(friend.id) } else { recipients.insert(friend.id) }
                } label: {
                    HStack(spacing: 12) {
                        Avatar(friend: friend, size: 38)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(friend.name).font(.headline)
                            Text(model.hasSent(slot, on: day, to: friend.id) ? "\(slot.title) schon gesendet" : "\(slot.title) fehlt noch für die Flamme")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        FlameBadge(count: flame.count, lit: flame.todayComplete, compact: true)
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .font(.title2).foregroundStyle(selected ? Theme.accent : Theme.border)
                    }
                    .padding(10)
                }
                .buttonStyle(.tile(selected: selected))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        Rectangle().fill(Theme.border).frame(height: 1.5)
        HStack(spacing: 12) {
            IconTile(symbol: "square.grid.2x2.fill", tint: Theme.fat, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text("Feed").font(.headline)
                Text("Food-Posts & Kochtipps – kommt bald").font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            SourceTag(text: "bald")
        }
        .opacity(0.6)
        .accessibilityElement(children: .combine)
    }
}
