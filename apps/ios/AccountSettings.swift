import SwiftUI

enum AccountProfile {
    static let displayNameKey = "account.displayName"

    static var invitationName: String? {
        UserDefaults.standard.string(forKey: displayNameKey).flatMap(ChatQRCode.normalizedName)
    }
}

struct AccountSettings: View {
    let serverAllowed: Bool
    let onAccountChange: () -> Void
    @AppStorage(AccountProfile.displayNameKey) private var displayName = ""
    @State private var showingQR = false
    @State private var confirmingLogout = false
    @State private var apiKey = ""
    @State private var username = ""
    @State private var password = ""
    @State private var saved: RelayAccount?
    @State private var relayID: String?
    @State private var status: String?
    @State private var working = false

    var body: some View {
        Section("Account") {
            TextField("Name", text: $displayName, prompt: Text("Name shared in invitations"))
                .textContentType(.name)
                .onChange(of: displayName) { _, name in
                    displayName = String(name.prefix(80).prefix { !$0.isNewline })
                }
            if !displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               ChatQRCode.normalizedName(displayName) == nil {
                Text("Use a name of up to 240 UTF-8 bytes without control characters.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button("Show my QR code", systemImage: "qrcode") { showingQR = true }
                .disabled(saved == nil || !serverAllowed)
            if let saved {
                LabeledContent("Signed-in account", value: saved.username)
            }
            if let relayID {
                LabeledContent("Relay user ID") { Text(relayID).textSelection(.enabled) }
            }
            TextField("Username", text: $username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            SecureField(saved == nil ? "Password" : "New password (optional)", text: $password)
            SecureField(saved == nil ? "Relay API key" : "New relay API key (optional)", text: $apiKey)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button(saved == nil ? "Sign in" : "Update account") { save() }
                .disabled(working || !serverAllowed || formAccount == nil)
            if saved != nil {
                Button("Log out", role: .destructive) { confirmingLogout = true }
                    .disabled(working)
            }
            if let status { Text(status).font(.footnote).foregroundStyle(.secondary) }
        }
        .sheet(isPresented: $showingQR) {
            AccountContactQRView()
        }
        .alert("Log out?", isPresented: $confirmingLogout) {
            Button("Cancel", role: .cancel) {}
            Button("Log out", role: .destructive, action: logOut)
        } message: {
            Text("To sign in again as \(saved?.username ?? username), you’ll need your Tinode password and relay API key.")
        }
        .task {
            do {
                _ = try PairedChats.rooms()
                saved = try RelayAccount.load()
                if username.isEmpty { username = saved?.username ?? "" }
            } catch {
                status = error.localizedDescription
            }
        }
    }

    private var formAccount: RelayAccount? {
        let user = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let enteredKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = enteredKey.isEmpty ? saved?.apiKey ?? "" : enteredKey
        let secret = password.isEmpty && user == saved?.username ? saved?.password ?? "" : password
        guard !user.isEmpty, !key.isEmpty, !secret.isEmpty else { return nil }
        return RelayAccount(apiKey: key, username: user, password: secret)
    }

    private func logOut() {
        do {
            try RelayAccount.removeSavedCredentials()
            username = saved?.username ?? username
            saved = nil
            relayID = nil
            password = ""
            apiKey = ""
            status = "Logged out on this device."
            onAccountChange()
        } catch {
            status = "Could not log out. \(error.localizedDescription)"
        }
    }

    private func save() {
        guard let account = formAccount, serverAllowed, !working else { return }
        status = nil
        working = true
        Task {
            defer {
                working = false
                password = ""
                apiKey = ""
            }
            do {
                let (relay, user) = try await account.signIn()
                await relay.close()
                try account.save()
                saved = account
                relayID = user
                status = "Account saved on this device."
                onAccountChange()
            } catch {
                status = (error as? LocalizedError)?.errorDescription ?? "Could not sign in to the relay."
            }
        }
    }
}

private struct AccountContactQRView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var code: ChatQRCode?
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                if let code {
                    Section {
                        ChatQRCodeCard(code: code)
                        Text("Let the person you want to chat with scan this code.")
                            .font(.footnote)
                    }
                } else if let error {
                    Text(error).foregroundStyle(.secondary)
                } else {
                    SwiftUI.ProgressView()
                }
            }
            .navigationTitle("My QR code")
            .toolbar { Button("Done") { dismiss() } }
            .task {
                do { code = try await PairedChats.contact() }
                catch {
                    if !Task.isCancelled { self.error = error.localizedDescription }
                }
            }
        }
    }
}
