import SwiftUI
import InstanTrackKit

/// Add a friend: share your own code (or link) or type theirs. A code adds the friendship for both at once.
struct AddFriendSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var initialCode = ""
    @State private var code = ""
    @State private var isBusy = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let mine = model.account?.friendCode {
                        CardSection("Dein Code") {
                            Text(Self.spaced(mine))
                                .font(.system(size: 34, weight: .heavy, design: .rounded)).monospaced()
                                .foregroundStyle(Theme.accent)
                                .frame(maxWidth: .infinity)
                                .textSelection(.enabled)
                                .accessibilityLabel("Dein Code \(mine.map(String.init).joined(separator: " "))")
                            ShareLink(item: model.inviteLink(code: mine),
                                      message: Text("Lass uns zusammen tracken und Flammen sammeln 🔥 Über den Link holst du dir InstanTrack und fügst mich hinzu.")) {
                                Label("Einladung schicken", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.primary)
                            Text("Der Link öffnet eine Seite mit zwei Knöpfen: App laden und dich hinzufügen.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    CardSection("Code von deinem Freund") {
                        TextField("z. B. K7PX4M2Q", text: $code)
                            .font(.title3.weight(.heavy)).monospaced()
                            .textInputAutocapitalization(.characters)
                            .autocorrectionDisabled()
                            .submitLabel(.done)
                            .onSubmit(add)
                            .padding()
                            .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                            .onChange(of: code) { _, value in
                                let clean = String(value.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(8))
                                if clean != value { code = clean }
                            }
                        if let message {
                            Text(message).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                        }
                        Button(action: add) {
                            if isBusy { ProgressView() } else { Label("Hinzufügen", systemImage: "person.badge.plus").frame(maxWidth: .infinity) }
                        }
                        .buttonStyle(.chunky(.teal, size: .large))
                        .disabled(isBusy || code.count != 8)
                    }
                    Text("Ihr seht danach gegenseitig nur euren Namen, euer Profilbild, euren Track Score und die Check-ins, die ihr euch schickt – nie Gewicht oder Körperdaten.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Freund hinzufügen")
            .navigationBarTitleDisplayMode(.inline)
            .doneButton { dismiss() }
            .onAppear { if code.isEmpty { code = initialCode } }
        }
    }

    static func spaced(_ code: String) -> String {
        code.count == 8 ? "\(code.prefix(4)) \(code.suffix(4))" : code
    }

    private func add() {
        guard code.count == 8, !isBusy else { return }
        isBusy = true
        message = nil
        Task {
            defer { isBusy = false }
            do {
                try await model.addFriend(code: code)
                dismiss()
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
