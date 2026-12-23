import SwiftUI
import InstanTrackKit

/// Second part of the flow: what's on the plate, organised in four calm blocks –
/// macros · micros (top 5, expandable) · foods (editable) · send to (logbook + friends).
struct ReviewView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var editing: LoggedFood?
    @State private var microsExpanded = false
    @State private var recipients: Set<UUID> = []
    @State private var didPreselect = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let photo = model.draftPhoto {
                        Image(uiImage: photo).resizable().scaledToFill()
                            .frame(maxWidth: .infinity).frame(height: 180)
                            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                            .accessibilityLabel("Foto deines Essens")
                    }
                    MealSummaryCard(meal: model.draftNutrients, dayBefore: model.nutrients(on: model.today), goals: model.goals(on: model.today))
                    MicrosCard(nutrients: model.draftNutrients, expanded: $microsExpanded)
                    foodList
                    SendToSection(recipients: $recipients)
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Dein Teller")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Zurück") { dismiss() } }
                ToolbarItem(placement: .destructiveAction) {
                    Button("Verwerfen", role: .destructive) { model.discardDraft(); dismiss() }.foregroundStyle(Theme.negative)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button(action: send) {
                    Label(recipients.isEmpty ? "Ins Tagebuch" : "Senden · Tagebuch + \(recipients.count)", systemImage: "paperplane.fill")
                }
                .buttonStyle(.primary)
                .disabled(model.draft.isEmpty)
                .padding(.horizontal, 20).padding(.vertical, 8)
                .background(Theme.background)
            }
            .sheet(item: $editing) { item in
                AmountSheet(food: item.food, origin: item.origin, existing: item) { model.updateDraft($0) }
            }
            .onAppear {
                guard !didPreselect else { return }
                didPreselect = true
                // Friends of the last check-in are preselected – sending stays one tap.
                let last = model.data.meals.max { $0.date < $1.date }?.sentTo ?? []
                let friends = Set(model.friends.map(\.id))
                recipients = last.isEmpty ? friends : Set(last).intersection(friends.union(model.groups.map(\.id)))
            }
        }
    }

    private var foodList: some View {
        CardSection(title: "Auf dem Teller") {
            Button { dismiss() } label: { Label("Mehr", systemImage: "plus").font(.subheadline.weight(.bold)) }
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("Mehr hinzufügen")
        } content: {
            if model.draft.isEmpty {
                EmptyHint(symbol: "fork.knife", title: "Noch leer", message: "Füg dein Essen über Foto, Barcode, Sprechen oder Suchen hinzu.")
            }
            ForEach(Array(model.draft.enumerated()), id: \.element.id) { index, item in
                HStack(spacing: 8) {
                    Button { editing = item } label: { FoodRow(item: item) }.buttonStyle(.plain)
                        .accessibilityHint("Menge ändern")
                    Button { withAnimation(Theme.Motion.standard) { model.removeFromDraft(item.id) } } label: {
                        Image(systemName: "trash").font(.subheadline.weight(.bold)).foregroundStyle(Theme.negative).frame(width: 36, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(item.food.name) entfernen")
                }
                if index < model.draft.count - 1 { Rectangle().fill(Theme.border).frame(height: 1.5) }
            }
        }
    }

    private func send() {
        model.sendDraft(to: (model.groups.map(\.id) + model.friends.map(\.id)).filter(recipients.contains))
        dismiss()
    }
}

/// kcal + macros of this meal, and where the day lands afterwards.
struct MealSummaryCard: View {
    let meal: Nutrients
    let dayBefore: Nutrients
    let goals: DailyGoals

    var body: some View {
        let after = (dayBefore.kcal ?? 0) + (meal.kcal ?? 0)
        Card {
            HStack(alignment: .center, spacing: 16) {
                ProgressRing(value: after / goals.kcal, color: Theme.kcal, lineWidth: 11) {
                    VStack(spacing: 0) {
                        Text((meal.kcal ?? 0).kcalText).font(.title2.weight(.heavy)).monospacedDigit()
                        Text("kcal").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 104, height: 104)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Heute danach").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
                    Text("\(after.kcalText) / \(goals.kcal.kcalText) kcal").font(.headline.weight(.heavy)).monospacedDigit()
                    let left = goals.kcal.rounded() - after.rounded()
                    Text(left >= 0 ? "noch \(left.kcalText) kcal frei" : "\((-left).kcalText) kcal über dem Ziel")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(left >= 0 ? Theme.teal : Theme.flame)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 12) {
                MacroColumn(title: "Eiweiß", value: meal.protein, goal: goals.protein, color: Theme.protein)
                MacroColumn(title: "Kohlenh.", value: meal.carbs, goal: goals.carbs, color: Theme.carbs)
                MacroColumn(title: "Fett", value: meal.fat, goal: goals.fat, color: Theme.fat)
            }
        }
    }
}

/// The five most significant micronutrients as a pill; tap to see all (plus sugar, saturated fat, salt).
struct MicrosCard: View {
    let nutrients: Nutrients
    @Binding var expanded: Bool

    var body: some View {
        let all = MicroRanking.all(nutrients)
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(Theme.Motion.focus) { expanded.toggle() } } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        SectionLabel("Mikros")
                        Spacer()
                        if !all.isEmpty {
                            Label(expanded ? "Weniger" : "Alle \(all.count)", systemImage: expanded ? "chevron.up" : "chevron.down")
                                .font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
                        }
                    }
                    if all.isEmpty {
                        Text("Für diese Lebensmittel sind keine Mikronährstoffe bekannt.").font(.subheadline).foregroundStyle(.secondary)
                    } else if !expanded {
                        HStack(spacing: 6) {
                            ForEach(all.prefix(5)) { MicroChip(value: $0) }
                        }
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(all.isEmpty)

            if expanded {
                VStack(spacing: 10) {
                    ForEach(all) { MicroRow(value: $0) }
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
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: expanded ? Theme.corner : 30, style: .continuous).fill(Theme.cardBackground))
        .overlay(RoundedRectangle(cornerRadius: expanded ? Theme.corner : 30, style: .continuous).strokeBorder(Theme.border, lineWidth: 2))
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

/// Who gets the check-in: always the logbook, plus the chosen friends (and the feed later).
struct SendToSection: View {
    @Environment(AppModel.self) private var model
    @Binding var recipients: Set<UUID>

    var body: some View {
        let slot = DaySlot(date: model.now(), calendar: model.calendar)
        CardSection("Senden an") {
            HStack(spacing: 12) {
                IconTile(symbol: "book.closed.fill", tint: Theme.accent, size: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Mein Tagebuch").font(.headline)
                    Text("\(slot.title)s-Check-in").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Theme.teal)
            }
            .accessibilityElement(children: .combine)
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
                                Text(flame.todayMine.sentSlots.contains(slot) ? "\(slot.title) schon gesendet" : "\(slot.title) fehlt noch für die Flamme")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            FlameBadge(count: flame.count, atRisk: flame.atRisk, compact: true)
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
}
