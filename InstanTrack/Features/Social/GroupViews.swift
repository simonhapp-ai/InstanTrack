import SwiftUI
import InstanTrackKit

/// Up to three overlapping initials for a group.
struct GroupAvatar: View {
    let group: ChatGroup
    var size: CGFloat = 50

    var body: some View {
        let shown = Array(group.members.prefix(3))
        let small = size * (shown.count > 1 ? 0.62 : 1)
        ZStack {
            if shown.isEmpty {
                Image(systemName: "person.2.fill").font(.system(size: size * 0.4, weight: .heavy)).foregroundStyle(.secondary)
                    .frame(width: size, height: size).background(Circle().fill(Theme.track))
            }
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, member in
                Avatar(friend: member, size: small)
                    .overlay(Circle().stroke(Theme.cardBackground, lineWidth: shown.count > 1 ? 2 : 0))
                    .offset(offset(index, of: shown.count, by: (size - small) / 2))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private func offset(_ index: Int, of count: Int, by distance: CGFloat) -> CGSize {
        switch (count, index) {
        case (1, _): .zero
        case (2, 0): CGSize(width: -distance, height: -distance)
        case (2, _): CGSize(width: distance, height: distance)
        case (_, 0): CGSize(width: 0, height: -distance)
        case (_, 1): CGSize(width: -distance, height: distance)
        default: CGSize(width: distance, height: distance)
        }
    }
}

struct GroupRow: View {
    @Environment(AppModel.self) private var model
    let group: ChatGroup

    var body: some View {
        let unopened = model.unopenedCount(with: group.id)
        HStack(spacing: 12) {
            GroupAvatar(group: group, size: 50)
            VStack(alignment: .leading, spacing: 4) {
                Text(group.name).font(.headline).lineLimit(1)
                ChatPreviewLine(partnerID: group.id, unopened: unopened)
                SlotDots(sent: model.groupDay(group.id, person: nil).sentSlots, color: Theme.accent)
            }
            Spacer(minLength: 6)
            Label("\(group.members.count + 1)", systemImage: "person.2.fill")
                .font(.subheadline.weight(.heavy)).foregroundStyle(.secondary)
                .accessibilityLabel("\(group.members.count + 1) Personen")
        }
        .padding(10)
        .contentShape(Rectangle())
    }
}

/// Who already sent what into the group today.
struct GroupTodayCard: View {
    @Environment(AppModel.self) private var model
    let group: ChatGroup

    var body: some View {
        Card {
            SectionLabel("Heute in der Gruppe")
            row("Du", day: model.groupDay(group.id, person: nil), color: Theme.accent)
            ForEach(group.members) { member in
                row(member.firstName, day: model.groupDay(group.id, person: member.id), color: Theme.teal)
            }
        }
    }

    private func row(_ name: String, day: PersonDay, color: Color) -> some View {
        HStack(spacing: 10) {
            Text(name).font(.subheadline.weight(.heavy)).lineLimit(1)
            Spacer(minLength: 8)
            SlotDots(sent: day.sentSlots, color: color)
            Image(systemName: day.goalMet ? "target" : "circle.dashed").foregroundStyle(day.goalMet ? Theme.teal : .secondary)
                .accessibilityLabel(day.goalMet ? "Ziel erreicht" : "Ziel offen")
        }
        .accessibilityElement(children: .combine)
    }
}

/// Friends as tiles to pick from.
struct FriendPicker: View {
    let friends: [Friend]
    @Binding var selection: Set<UUID>
    /// How many more people fit.
    let room: Int

    var body: some View {
        ForEach(friends) { friend in
            let selected = selection.contains(friend.id)
            Button {
                if selected { selection.remove(friend.id) } else { selection.insert(friend.id) }
            } label: {
                HStack(spacing: 12) {
                    Avatar(friend: friend, size: 38)
                    Text(friend.name).font(.headline).lineLimit(1)
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title2).foregroundStyle(selected ? Theme.accent : Theme.border)
                }
                .padding(10)
            }
            .buttonStyle(.tile(selected: selected))
            .disabled(!selected && selection.count >= room)
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }
}

private struct GroupNameField: View {
    @Binding var name: String

    var body: some View {
        TextField("z. B. Meal-Prep-Crew", text: $name)
            .font(.title3.weight(.heavy))
            .submitLabel(.done)
            .padding()
            .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .onChange(of: name) { _, value in
                if value.count > ChatGroup.maxNameLength { name = String(value.prefix(ChatGroup.maxNameLength)) }
            }
    }
}

/// New group: a name and at least one friend.
struct NewGroupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var onCreated: (UUID) -> Void
    @State private var name = ""
    @State private var selection: Set<UUID> = []
    @State private var isBusy = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    CardSection("Name") { GroupNameField(name: $name) }
                    CardSection("Wer ist dabei?") { FriendPicker(friends: model.friends, selection: $selection, room: ChatGroup.maxPeople - 1) }
                    if let message { Text(message).font(.footnote.weight(.semibold)).foregroundStyle(Theme.negative) }
                    Text("Alle in der Gruppe sehen die Namen der anderen und die Check-ins, die hineingeschickt werden – auch wenn sie untereinander nicht befreundet sind. Jede:r kann eigene Freunde dazuholen und jederzeit gehen.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Neue Gruppe")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Erstellen", action: create).fontWeight(.bold)
                        .disabled(isBusy || selection.isEmpty || ChatGroup.cleanName(name).isEmpty)
                }
            }
            .onAppear {
                if UIPreview.name == "group-new" {
                    name = "Meal-Prep-Crew"
                    selection = Set(model.friends.prefix(2).map(\.id))
                }
            }
        }
    }

    private func create() {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        Task {
            defer { isBusy = false }
            do {
                let id = try await model.createGroup(name: name, with: selection)
                dismiss()
                onCreated(id)
            } catch {
                message = error.localizedDescription
            }
        }
    }
}

/// Name, members, adding friends, leaving.
struct GroupInfoSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let group: ChatGroup
    @State private var name = ""
    @State private var selection: Set<UUID> = []
    @State private var isBusy = false
    @State private var message: String?
    @State private var confirmLeave = false
    @State private var blocking: Friend?

    var body: some View {
        let addable = model.friends.filter { friend in friend.isDemo == group.isDemo && !group.members.contains { $0.id == friend.id } }
        let room = ChatGroup.maxPeople - 1 - group.members.count
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    CardSection("Name") {
                        GroupNameField(name: $name).onSubmit(rename)
                        if ChatGroup.cleanName(name) != group.name, !ChatGroup.cleanName(name).isEmpty {
                            Button("Namen speichern", action: rename).buttonStyle(.chunky(.primary, fullWidth: true))
                        }
                    }
                    CardSection("Dabei · \(group.members.count + 1) von \(ChatGroup.maxPeople)") {
                        HStack(spacing: 12) {
                            IconTile(symbol: "person.fill", tint: Theme.accent, size: 38)
                            Text("Du").font(.headline)
                            Spacer()
                            if group.ownerID == model.account?.userID, group.ownerID != nil { SourceTag(text: "Verwaltet die Gruppe") }
                        }
                        ForEach(group.members) { memberRow($0) }
                    }
                    if !addable.isEmpty, room > 0 {
                        CardSection("Freunde dazuholen") {
                            FriendPicker(friends: addable, selection: $selection, room: room)
                            if !selection.isEmpty {
                                Button { run { try await model.add(selection, to: group.id); selection = [] } } label: {
                                    Label(selection.count == 1 ? "1 Person hinzufügen" : "\(selection.count) Personen hinzufügen", systemImage: "person.badge.plus")
                                }
                                .buttonStyle(.chunky(.teal, fullWidth: true))
                            }
                        }
                    }
                    if let message { Text(message).font(.footnote.weight(.semibold)).foregroundStyle(Theme.negative) }
                    Button { confirmLeave = true } label: {
                        Label("Gruppe verlassen", systemImage: "rectangle.portrait.and.arrow.right").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.secondary)
                }
                .padding(20)
                .disabled(isBusy)
            }
            .background(Theme.background)
            .navigationTitle("Gruppe")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton { dismiss() }
            .onAppear { if name.isEmpty { name = group.name } }
            .confirmationDialog("„\(group.name)“ verlassen?", isPresented: $confirmLeave, titleVisibility: .visible) {
                Button("Verlassen", role: .destructive) { run { try await model.leave(group: group.id); dismiss() } }
            } message: {
                Text("Der Chat verschwindet von deinem iPhone. Zurück kommst du nur, wenn dich jemand wieder hinzufügt.")
            }
            .confirmationDialog("\(blocking?.name ?? "") blockieren?", isPresented: Binding(get: { blocking != nil }, set: { if !$0 { blocking = nil } }),
                                titleVisibility: .visible, presenting: blocking) { person in
                Button("Blockieren", role: .destructive) { run { await model.block(person.id) } }
            } message: { person in
                Text("Ihr seht auch in gemeinsamen Gruppen keine neuen Nachrichten voneinander. Falls ihr befreundet seid, endet das, samt Flamme. \(person.firstName) erfährt nichts davon.")
            }
        }
    }

    private func memberRow(_ member: Friend) -> some View {
        HStack(spacing: 12) {
            Avatar(friend: member, size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text(member.name).font(.headline).lineLimit(1)
                if member.id == group.ownerID { Text("Verwaltet die Gruppe").font(.caption).foregroundStyle(.secondary) }
            }
            Spacer()
            if !group.isDemo || model.isOwner(of: group) {
                Menu {
                    if model.isOwner(of: group) {
                        Button("Aus der Gruppe entfernen", systemImage: "person.badge.minus") { run { try await model.remove(member.id, from: group.id) } }
                    }
                    if !group.isDemo {
                        Button("Melden", systemImage: "exclamationmark.bubble") {
                            if let url = model.reportURL(for: member, in: group) { openURL(url) }
                        }
                        Button("Blockieren", systemImage: "hand.raised", role: .destructive) { blocking = member }
                    }
                } label: {
                    Image(systemName: "ellipsis").font(.headline.weight(.heavy)).foregroundStyle(.secondary).frame(width: 44, height: 44)
                }
                .accessibilityLabel("Mehr zu \(member.name)")
            }
        }
    }

    private func rename() {
        run { try await model.rename(group: group.id, to: name) }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        Task {
            defer { isBusy = false }
            do { try await action() } catch { message = error.localizedDescription }
        }
    }
}
