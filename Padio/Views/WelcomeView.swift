import SwiftUI

/// First-launch screen: sign in with Nuvio, or carry on with a local account.
struct WelcomeView: View {
    @ObservedObject private var settings = Settings.shared
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error = ""
    @FocusState private var focus: Field?
    private enum Field { case email, password }

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            ScrollView {
                VStack(spacing: 28) {
                    Spacer(minLength: 40)
                    VStack(spacing: 14) {
                        Image(systemName: "play.rectangle.on.rectangle.fill")
                            .font(.system(size: 54, weight: .semibold))
                            .foregroundColor(Theme.accent)
                        Text("Padio").font(.system(size: 38, weight: .bold)).foregroundColor(.white)
                        Text("Sign in with your Nuvio account to bring your addons along.")
                            .font(.system(size: 16)).foregroundColor(.white.opacity(0.6))
                            .multilineTextAlignment(.center)
                    }
                    VStack(spacing: 12) {
                        field { TextField("Email", text: $email)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .keyboardType(.emailAddress).textContentType(.username)
                            .focused($focus, equals: .email).submitLabel(.next)
                            .onSubmit { focus = .password } }
                        field { SecureField("Password", text: $password)
                            .textContentType(.password)
                            .focused($focus, equals: .password).submitLabel(.go)
                            .onSubmit(signIn) }
                        if !error.isEmpty {
                            Text(error).font(.footnote).foregroundColor(.red.opacity(0.9))
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Button(action: signIn) {
                            Group {
                                if busy { ProgressView().tint(.white) } else { Text("Sign in").fontWeight(.semibold) }
                            }
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(Capsule().fill(Theme.accent))
                            .foregroundColor(.white)
                        }
                        .disabled(busy || email.isEmpty || password.isEmpty)
                        .opacity(email.isEmpty || password.isEmpty ? 0.5 : 1)
                    }
                    Button {
                        settings.onboarded = true
                    } label: {
                        Text("Use local account")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity).padding(.vertical, 15)
                            .background(Capsule().fill(Theme.card))
                            .overlay(Capsule().stroke(Color.white.opacity(0.12)))
                            .foregroundColor(.white)
                    }
                    Text("You can sign in later from Settings → Account.")
                        .font(.footnote).foregroundColor(.white.opacity(0.4))
                    Spacer(minLength: 20)
                }
                .padding(.horizontal, 28)
            }
        }
        .preferredColorScheme(.dark)
    }

    private func field<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
            .foregroundColor(.white)
    }

    private func signIn() {
        guard !busy, !email.isEmpty, !password.isEmpty else { return }
        busy = true; error = ""; focus = nil
        Task {
            let result = await NuvioAccount.shared.signInAndPull(email: email.trimmingCharacters(in: .whitespaces), password: password)
            await MainActor.run {
                busy = false
                if let result { error = result } else { settings.onboarded = true }
            }
        }
    }
}
