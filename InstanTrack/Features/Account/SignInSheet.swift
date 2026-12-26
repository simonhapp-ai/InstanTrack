import AuthenticationServices
import CryptoKit
import SwiftUI

/// The random nonce for "Sign in with Apple": Apple gets its SHA-256 hash, Supabase the raw value.
enum AppleNonce {
    static func random(length: Int = 32) -> String {
        let characters = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in characters[Int.random(in: 0..<characters.count, using: &generator)] })
    }

    static func sha256(_ input: String) -> String {
        SHA256.hash(data: Data(input.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// One Instan account for InstanTrack and InstanTrain: Apple, Google or e-mail.
/// Only the AI, friends and chat need it – the diary works without an account.
struct SignInSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var nonce = ""
    @State private var email = ""
    @State private var password = ""
    @State private var isNew = false
    @State private var isBusy = false
    @State private var message: String?
    @FocusState private var field: Field?

    private enum Field { case email, password }

    var body: some View {
        if model.needsAIAnswer {
            AIConsentPage { dismiss() }.transition(.move(edge: .trailing).combined(with: .opacity))
        } else {
            signIn
        }
    }

    private var signIn: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        LogoMark(size: 64)
                        Text("Dein Instan-Konto").font(.title.weight(.heavy))
                        Text("Ein Konto für InstanTrack und InstanTrain. Hast du schon eins aus InstanTrain, melde dich einfach damit an.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }

                    if model.canUseAccounts {
                        SignInWithAppleButton(.continue) { request in
                            nonce = AppleNonce.random()
                            request.requestedScopes = [.fullName, .email]
                            request.nonce = AppleNonce.sha256(nonce)
                        } onCompletion: { result in
                            handleApple(result)
                        }
                        .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                        .frame(height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .disabled(isBusy)

                        Button { run { try await model.signInWithGoogle() } } label: {
                            HStack(spacing: 10) {
                                Text("G").font(.title3.weight(.black)).foregroundStyle(Color(red: 0.26, green: 0.52, blue: 0.96))
                                Text("Mit Google fortfahren")
                            }
                        }
                        .buttonStyle(.chunky(.neutral, size: .large))
                        .disabled(isBusy)

                        HStack(spacing: 10) {
                            Rectangle().fill(Theme.border).frame(height: 2)
                            Text("oder mit E-Mail").font(.caption.weight(.heavy)).foregroundStyle(.secondary).fixedSize()
                            Rectangle().fill(Theme.border).frame(height: 2)
                        }
                        emailForm
                    } else {
                        Card {
                            Label("Konten sind in dieser Version nicht eingerichtet.", systemImage: "info.circle").font(.subheadline)
                            Text("Dein Tagebuch funktioniert trotzdem – alles bleibt auf diesem iPhone.").font(.footnote).foregroundStyle(.secondary)
                        }
                    }

                    if isBusy { ProgressView().frame(maxWidth: .infinity) }
                    if let message {
                        Text(message).font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Mit dem Fortfahren stimmst du der Datenschutzerklärung zu – auch ausdrücklich, dass Check-ins mit Nährwerten und Essensfotos, die du Freunden schickst, über unseren Server zugestellt werden (Art. 9 DSGVO). Widerruf jederzeit durch Löschen des Kontos.")
                        NavigationLink("Datenschutzerklärung lesen") { PrivacyPolicyView() }.font(.caption.weight(.bold))
                        Text("Dein Tagebuch bleibt auf dem iPhone. Auf den Server gehen nur dein Name, dein Profilbild, dein Track Score, dein Freundescode und Nachrichten an Freunde und Gruppen – bis ihre App sie abgeholt hat. Was die KI erkennen soll, geht nur dorthin, wenn du es gleich erlaubst.")
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
                .padding(24)
            }
            .background(Theme.background)
            .scrollDismissesKeyboard(.interactively)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
            }
            // Signed in: the one question about the AI follows right here, unless it was answered before.
            .onChange(of: model.account) { _, account in if account != nil, !model.needsAIAnswer { dismiss() } }
        }
    }

    private var emailForm: some View {
        VStack(spacing: 12) {
            TextField("E-Mail", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($field, equals: .email)
                .submitLabel(.next)
                .onSubmit { field = .password }
                .padding()
                .cardSurface(corner: 14)
            SecureField("Passwort (mind. 8 Zeichen)", text: $password)
                .textContentType(isNew ? .newPassword : .password)
                .focused($field, equals: .password)
                .submitLabel(.go)
                .onSubmit(submitEmail)
                .padding()
                .cardSurface(corner: 14)
            Button(isNew ? "Konto erstellen" : "Anmelden", action: submitEmail)
                .buttonStyle(.primary)
                .disabled(isBusy || !email.contains("@") || password.count < 8)
            Button(isNew ? "Ich habe schon ein Konto" : "Neu hier? Konto erstellen") {
                isNew.toggle()
                message = nil
            }
            .font(.subheadline.weight(.bold))
        }
    }

    private func submitEmail() {
        guard email.contains("@"), password.count >= 8 else { return }
        let (mail, secret, creating) = (email, password, isNew)
        run {
            if creating {
                if try await model.signUp(email: mail, password: secret) == false {
                    message = "Fast geschafft: Bestätige den Link in deiner E-Mail, dann geht's hier weiter."
                }
            } else {
                try await model.signIn(email: mail, password: secret)
            }
            password = ""
        }
    }

    private func handleApple(_ result: Result<ASAuthorization, Error>) {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                message = "Die Anmeldung mit Apple hat nicht geklappt. Versuch es noch einmal."
            }
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken, let idToken = String(data: tokenData, encoding: .utf8) else {
                message = "Apple hat keine Anmeldedaten geliefert."
                return
            }
            let name = credential.fullName.map { PersonNameComponentsFormatter.localizedString(from: $0, style: .default) }
            let rawNonce = nonce
            run { try await model.signInWithApple(idToken: idToken, nonce: rawNonce, fullName: name?.isEmpty == true ? nil : name) }
        }
    }

    private func run(_ action: @escaping () async throws -> Void) {
        isBusy = true
        message = nil
        Task {
            defer { isBusy = false }
            do {
                try await action()
            } catch is CancellationError {
                // Closed by the user – nothing to say.
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
