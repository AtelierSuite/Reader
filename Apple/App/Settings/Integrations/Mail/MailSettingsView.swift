import Hanami
import SwiftUI

struct MailSettingsView: View {

    @Environment(FeedManager.self) private var feedManager
    @AppStorage(MailProvider.loadRemoteImagesKey) private var loadRemoteImages = false
    @AppStorage(MailProvider.unwrapTrackingLinksKey) private var unwrapTrackingLinks = true

    @State private var accounts: [MailAccount] = []
    @State private var showingSetup = false
    @State private var pickerAccount: MailAccount?

    var body: some View {
        List {
            Section {
                ForEach(accounts) { account in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(account.email)
                            .fontWeight(.medium)
                        Text(account.host)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: 16) {
                            Button(String(localized: "Mail.PickNewsletters", table: "Integrations")) {
                                pickerAccount = account
                            }
                            .buttonStyle(.borderless)

                            Button(String(localized: "Mail.RemoveAccount", table: "Integrations"), role: .destructive) {
                                removeAccount(account)
                            }
                            .buttonStyle(.borderless)
                        }
                        .font(.subheadline)
                        .padding(.top, 2)
                    }
                    .padding(.vertical, 2)
                }

                Button(String(localized: "Mail.AddAccount", table: "Integrations")) {
                    showingSetup = true
                }
            } header: {
                Text(String(localized: "Mail.AccountsSection", table: "Integrations"))
            } footer: {
                Text(String(localized: "Mail.Footer", table: "Integrations"))
            }

            Section {
                Toggle(
                    String(localized: "Mail.LoadRemoteImages", table: "Integrations"),
                    isOn: $loadRemoteImages
                )
                Toggle(
                    String(localized: "Mail.UnwrapTrackingLinks", table: "Integrations"),
                    isOn: $unwrapTrackingLinks
                )
            } header: {
                Text(String(localized: "Mail.PrivacySection", table: "Integrations"))
            } footer: {
                Text(String(localized: "Mail.PrivacyFooter", table: "Integrations"))
            }
        }
        .settingsListStyle()
        .navigationTitle(String(localized: "Mail", table: "Integrations"))
        .toolbarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingSetup) {
            MailAccountSetupView { addedAccount in
                accounts = MailAccountStore.shared.allAccounts()
                pickerAccount = addedAccount
            }
        }
        .sheet(item: $pickerAccount) { account in
            MailNewsletterPickerSheet(account: account)
                .environment(feedManager)
        }
        .task {
            accounts = MailAccountStore.shared.allAccounts()
        }
    }

    private func removeAccount(_ account: MailAccount) {
        MailAccountStore.shared.removeAccount(id: account.id)
        accounts = MailAccountStore.shared.allAccounts()
    }
}
