import Hanami
import SwiftUI

struct MailAccountSetupView: View {

    @Environment(\.dismiss) private var dismiss
    let onAccountAdded: (MailAccount) -> Void

    @State private var email = ""
    @State private var password = ""
    @State private var host = ""
    @State private var portText = "993"
    @State private var username = ""
    @State private var showServerDetails = false
    @State private var isConnecting = false
    @State private var errorMessage: String?

    private var detectedPreset: MailProviderPreset? {
        MailProviderPreset.detect(forEmail: email)
    }

    private var isUnsupportedMicrosoft: Bool {
        detectedPreset?.isUnsupportedMicrosoft == true
    }

    private var resolvedHost: String {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return detectedPreset?.imapHost ?? ""
    }

    private var resolvedPort: Int {
        Int(portText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 993
    }

    private var canSubmit: Bool {
        !isConnecting
            && !isUnsupportedMicrosoft
            && email.contains("@")
            && !password.isEmpty
            && !resolvedHost.isEmpty
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    emailField
                    if !isUnsupportedMicrosoft {
                        SecureField(
                            String(localized: "Mail.Setup.Password", table: "Integrations"),
                            text: $password
                        )
                    }
                } header: {
                    Text(String(localized: "Mail.Setup.AccountSection", table: "Integrations"))
                } footer: {
                    Text(String(localized: "Mail.Setup.OnDeviceFooter", table: "Integrations"))
                }

                if isUnsupportedMicrosoft {
                    Section {
                        Label {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(String(localized: "Mail.Setup.MicrosoftUnsupported.Title", table: "Integrations"))
                                    .fontWeight(.semibold)
                                Text(String(localized: "Mail.Setup.MicrosoftUnsupported.Message", table: "Integrations"))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                    }
                } else if let preset = detectedPreset {
                    Section {
                        LabeledContent(
                            String(localized: "Mail.Setup.Provider", table: "Integrations"),
                            value: preset.providerName
                        )
                        LabeledContent(
                            String(localized: "Mail.Setup.Server", table: "Integrations"),
                            value: "\(preset.imapHost):\(preset.imapPort)"
                        )
                        if let appPasswordURL = preset.appPasswordURL {
                            Link(
                                String(localized: "Mail.Setup.CreateAppPassword", table: "Integrations"),
                                destination: appPasswordURL
                            )
                        }
                    } footer: {
                        if preset.requiresAppPassword {
                            Text(String(localized: "Mail.Setup.AppPasswordFooter", table: "Integrations"))
                        }
                    }
                }

                if !isUnsupportedMicrosoft {
                    Section {
                        DisclosureGroup(
                            String(localized: "Mail.Setup.ServerSettings", table: "Integrations"),
                            isExpanded: $showServerDetails
                        ) {
                            serverHostField
                            TextField(
                                String(localized: "Mail.Setup.Port", table: "Integrations"),
                                text: $portText
                            )
                            TextField(
                                String(localized: "Mail.Setup.UsernameOptional", table: "Integrations"),
                                text: $username
                            )
                        }
                    }
                }

                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle(String(localized: "Mail.AddAccount", table: "Integrations"))
            .inlineNavigationTitle()
            .sheetActions {
                Button(role: .cancel) {
                    dismiss()
                }
            } trailing: {
                if isConnecting {
                    ProgressView()
                } else {
                    Button(role: .confirm) {
                        connectAndSave()
                    }
                    .disabled(!canSubmit)
                }
            }
            .onChange(of: email) { previousEmail, newEmail in
                errorMessage = nil
                if let previous = MailProviderPreset.detect(forEmail: previousEmail), host == previous.imapHost {
                    host = ""
                    portText = "993"
                }
                if let preset = MailProviderPreset.detect(forEmail: newEmail), !preset.isUnsupportedMicrosoft {
                    host = preset.imapHost
                    portText = String(preset.imapPort)
                } else if newEmail.contains("@"), MailProviderPreset.detect(forEmail: newEmail) == nil {
                    showServerDetails = true
                }
            }
        }
    }

    @ViewBuilder
    private var emailField: some View {
        let field = TextField(
            String(localized: "Mail.Setup.EmailPlaceholder", table: "Integrations"),
            text: $email
        )
        #if os(iOS)
        field
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        #else
        field
            .autocorrectionDisabled()
        #endif
    }

    @ViewBuilder
    private var serverHostField: some View {
        let field = TextField(
            String(localized: "Mail.Setup.HostPlaceholder", table: "Integrations"),
            text: $host
        )
        #if os(iOS)
        field
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
        #else
        field
            .autocorrectionDisabled()
        #endif
    }

    private func connectAndSave() {
        isConnecting = true
        errorMessage = nil
        let account = MailAccount(
            email: email,
            username: username.isEmpty ? nil : username,
            host: resolvedHost,
            port: resolvedPort,
            displayName: detectedPreset?.providerName
        )
        let enteredPassword = password
        Task {
            do {
                try await MailProvider.verifyConnection(account: account, password: enteredPassword)
                MailAccountStore.shared.save(MailAccountCredentials(account: account, password: enteredPassword))
                onAccountAdded(account)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
            isConnecting = false
        }
    }
}
