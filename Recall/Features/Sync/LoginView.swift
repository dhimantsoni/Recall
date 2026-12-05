//
//  LoginView.swift
//  Recall
//
//  Created by Dhimant Soni on 12/5/26.
//

import SwiftUI

struct LoginView: View {
    @Environment(AnkiStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var username = ""
    @State private var password = ""
    @State private var isLoggingIn = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Email", text: $username)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    SecureField("Password", text: $password)
                        .textContentType(.password)
                        .onSubmit(login)
                } footer: {
                    Text("Uses your AnkiWeb account. Only a session key is stored on this device, in the Keychain.")
                }
                if let error {
                    Section {
                        Text(error).foregroundStyle(.red)
                    }
                }
            }
            .noTopEdgeEffect()
            .navigationTitle("AnkiWeb")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if isLoggingIn {
                        ProgressView()
                    } else {
                        Button("Log In", action: login)
                            .disabled(username.isEmpty || password.isEmpty)
                    }
                }
            }
            .disabled(isLoggingIn)
        }
    }

    private func login() {
        guard !username.isEmpty, !password.isEmpty else { return }
        isLoggingIn = true
        error = nil
        Task {
            defer { isLoggingIn = false }
            do {
                try await store.login(username: username.trimmingCharacters(in: .whitespaces), password: password)
                dismiss()
                await store.sync()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
