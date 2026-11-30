import SwiftUI

struct LoginView: View {
    @Environment(AppModel.self) private var model
    @State private var email = ""
    @State private var password = ""
    @State private var isRegistering = false
    @State private var isBusy = false
    @State private var message: String?
    @FocusState private var focusedField: Field?

    private enum Field { case email, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "chart.bar.fill")
                        .font(.system(size: 44))
                        .foregroundStyle(Theme.accent)
                        .accessibilityHidden(true)
                    Text(model.configuration.appName).font(.largeTitle.bold())
                    Text("You train. We remember everything.")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 48)

                if model.isCloudAvailable {
                    credentialsForm
                } else {
                    Card {
                        Label("Accounts aren't configured in this build.", systemImage: "info.circle")
                            .font(.subheadline)
                        Text("Try the full app in Demo mode – everything stays on this device.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }

                Button {
                    model.startDemo()
                } label: {
                    Label("Try the demo", systemImage: "play.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.secondary)
                .accessibilityHint("Starts with sample training data stored only on this device")
            }
            .padding(24)
        }
        .background(Theme.background)
        .scrollDismissesKeyboard(.interactively)
    }

    private var credentialsForm: some View {
        VStack(spacing: 12) {
            TextField("E-mail", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focusedField, equals: .email)
                .submitLabel(.next)
                .onSubmit { focusedField = .password }
                .padding()
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 12))

            SecureField("Password", text: $password)
                .textContentType(isRegistering ? .newPassword : .password)
                .focused($focusedField, equals: .password)
                .submitLabel(.go)
                .onSubmit(submit)
                .padding()
                .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 12))

            if let message {
                Text(message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityLabel("Message: \(message)")
            }

            Button(action: submit) {
                if isBusy {
                    ProgressView().tint(.white)
                } else {
                    Text(isRegistering ? "Create account" : "Sign in")
                }
            }
            .buttonStyle(.primary)
            .disabled(isBusy || email.isEmpty || password.isEmpty)

            Button(isRegistering ? "I already have an account" : "Create a new account") {
                isRegistering.toggle()
                message = nil
            }
            .font(.subheadline)
            .padding(.top, 4)
        }
    }

    private func submit() {
        guard !isBusy else { return }
        isBusy = true
        message = nil
        Task {
            defer { isBusy = false }
            do {
                if isRegistering {
                    let outcome = try await model.signUp(email: email, password: password)
                    if outcome == .confirmationRequired {
                        message = "Check your inbox to confirm your e-mail, then sign in."
                        isRegistering = false
                    }
                } else {
                    try await model.signIn(email: email, password: password)
                }
                password = ""
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
