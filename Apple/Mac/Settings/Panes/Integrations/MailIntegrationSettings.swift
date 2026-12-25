import Hanami
import SwiftUI

struct MailIntegrationSettings: View {

    @Environment(FeedManager.self) private var feedManager
    @AppStorage(MailProvider.loadRemoteImagesKey) private var loadRemoteImages = false
    @AppStorage(MailProvider.unwrapTrackingLinksKey) private var unwrapTrackingLinks = true

    @State private var accounts: [MailAccount] = []
    @State private var showingSetup = false
    @State private var pickerAccount: MailAccount?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !accounts.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(accounts) { account in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(account.email)
                                    .fontWeight(.medium)
                                Text(account.host)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button(IntegrationText.string("Mail.PickNewsletters") + "…") {
                                pickerAccount = account
                            }
                            Button(IntegrationText.string("Mail.RemoveAccount"), role: .destructive) {
                                MailAccountStore.shared.removeAccount(id: account.id)
                                accounts = MailAccountStore.shared.allAccounts()
                            }
                        }
                    }
                }
                Divider()
            }

            Button(IntegrationText.string("Mail.AddAccount") + "…") {
                showingSetup = true
            }

            SettingsNote(text: IntegrationText.string("Mail.Footer"))

            Divider()

            Toggle(IntegrationText.string("Mail.LoadRemoteImages"), isOn: $loadRemoteImages)
            Toggle(IntegrationText.string("Mail.UnwrapTrackingLinks"), isOn: $unwrapTrackingLinks)
            SettingsNote(text: IntegrationText.string("Mail.PrivacyFooter"))
        }
        .sheet(isPresented: $showingSetup) {
            MailAccountSetupView { addedAccount in
                accounts = MailAccountStore.shared.allAccounts()
                pickerAccount = addedAccount
            }
            .frame(width: 440, height: 420)
        }
        .sheet(item: $pickerAccount) { account in
            MailNewsletterPickerSheet(account: account)
                .environment(feedManager)
                .frame(width: 460, height: 500)
        }
        .task {
            accounts = MailAccountStore.shared.allAccounts()
        }
    }
}
