import Foundation

public nonisolated struct MailAccount: Codable, Hashable, Identifiable, Sendable {
    public let id: String
    public var email: String
    public var username: String
    public var host: String
    public var port: Int
    public var displayName: String?

    public init(
        id: String = UUID().uuidString.lowercased(),
        email: String,
        username: String? = nil,
        host: String,
        port: Int = 993,
        displayName: String? = nil
    ) {
        self.id = id
        self.email = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedUser = (username ?? email).trimmingCharacters(in: .whitespacesAndNewlines)
        self.username = resolvedUser.isEmpty ? self.email : resolvedUser
        self.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        self.port = port
        self.displayName = displayName
    }
}

public nonisolated struct MailProviderPreset: Equatable, Sendable {
    public let providerName: String
    public let imapHost: String
    public let imapPort: Int
    public let appPasswordURL: URL?
    public let requiresAppPassword: Bool
    public let isUnsupportedMicrosoft: Bool

    public init(
        providerName: String,
        imapHost: String,
        imapPort: Int = 993,
        appPasswordURL: URL? = nil,
        requiresAppPassword: Bool = false,
        isUnsupportedMicrosoft: Bool = false
    ) {
        self.providerName = providerName
        self.imapHost = imapHost
        self.imapPort = imapPort
        self.appPasswordURL = appPasswordURL
        self.requiresAppPassword = requiresAppPassword
        self.isUnsupportedMicrosoft = isUnsupportedMicrosoft
    }

    private static let microsoftDomains: Set<String> = [
        "outlook.com", "hotmail.com", "live.com", "msn.com",
        "outlook.jp", "outlook.co.uk", "outlook.de", "outlook.fr", "outlook.es",
        "outlook.it", "outlook.kr", "outlook.com.au", "outlook.com.br", "outlook.ca",
        "hotmail.co.uk", "hotmail.fr", "hotmail.de", "hotmail.it", "hotmail.es",
        "hotmail.co.jp", "live.co.uk", "live.jp", "live.fr", "live.de", "passport.com"
    ]

    public static func detect(forEmail email: String) -> MailProviderPreset? {
        let parts = email.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .split(separator: "@", maxSplits: 1)
        guard parts.count == 2 else { return nil }
        let domain = String(parts[1])
        guard !domain.isEmpty else { return nil }

        if microsoftDomains.contains(domain) || domain.hasPrefix("outlook.") || domain.hasSuffix(".onmicrosoft.com") {
            return MailProviderPreset(
                providerName: "Microsoft",
                imapHost: "",
                isUnsupportedMicrosoft: true
            )
        }

        switch domain {
        case "icloud.com", "me.com", "mac.com":
            return MailProviderPreset(
                providerName: "iCloud Mail",
                imapHost: "imap.mail.me.com",
                appPasswordURL: URL(string: "https://account.apple.com/account/manage"),
                requiresAppPassword: true
            )
        case "gmail.com", "googlemail.com":
            return MailProviderPreset(
                providerName: "Gmail",
                imapHost: "imap.gmail.com",
                appPasswordURL: URL(string: "https://myaccount.google.com/apppasswords"),
                requiresAppPassword: true
            )
        case "yahoo.co.jp", "ymail.ne.jp":
            return MailProviderPreset(
                providerName: "Yahoo! JAPAN Mail",
                imapHost: "imap.mail.yahoo.co.jp",
                appPasswordURL: URL(string: "https://support.yahoo-net.jp/PccMail/s/article/H000007321"),
                requiresAppPassword: true
            )
        case "yahoo.com", "ymail.com", "rocketmail.com":
            return MailProviderPreset(
                providerName: "Yahoo Mail",
                imapHost: "imap.mail.yahoo.com",
                appPasswordURL: URL(string: "https://login.yahoo.com/myaccount/security/app-password/"),
                requiresAppPassword: true
            )
        case "aol.com":
            return MailProviderPreset(
                providerName: "AOL Mail",
                imapHost: "imap.aol.com",
                appPasswordURL: URL(string: "https://login.aol.com/myaccount/security/app-password/"),
                requiresAppPassword: true
            )
        case "fastmail.com", "fastmail.fm", "fastmail.org", "messagingengine.com":
            return MailProviderPreset(
                providerName: "Fastmail",
                imapHost: "imap.fastmail.com",
                appPasswordURL: URL(string: "https://app.fastmail.com/settings/security/apps"),
                requiresAppPassword: true
            )
        case "zoho.com", "zohomail.com":
            return MailProviderPreset(
                providerName: "Zoho Mail",
                imapHost: "imap.zoho.com",
                appPasswordURL: URL(string: "https://accounts.zoho.com/home#security/security_pwd"),
                requiresAppPassword: true
            )
        case "zoho.eu", "zohomail.eu":
            return MailProviderPreset(
                providerName: "Zoho Mail",
                imapHost: "imap.zoho.eu",
                appPasswordURL: URL(string: "https://accounts.zoho.eu/home#security/security_pwd"),
                requiresAppPassword: true
            )
        case "zoho.jp":
            return MailProviderPreset(
                providerName: "Zoho Mail",
                imapHost: "imap.zoho.jp",
                appPasswordURL: URL(string: "https://accounts.zoho.jp/home#security/security_pwd"),
                requiresAppPassword: true
            )
        case "gmx.com", "gmx.de", "gmx.net", "gmx.at", "gmx.ch":
            return MailProviderPreset(
                providerName: "GMX",
                imapHost: "imap.gmx.net",
                appPasswordURL: URL(string: "https://www.gmx.com/mail/imap-pop3/")
            )
        case "web.de":
            return MailProviderPreset(
                providerName: "WEB.DE",
                imapHost: "imap.web.de",
                appPasswordURL: URL(string: "https://hilfe.web.de/pop-imap/einschalten.html")
            )
        case "yandex.com", "yandex.ru", "ya.ru":
            return MailProviderPreset(
                providerName: "Yandex Mail",
                imapHost: "imap.yandex.com",
                appPasswordURL: URL(string: "https://id.yandex.com/security/app-passwords"),
                requiresAppPassword: true
            )
        case "mailbox.org":
            return MailProviderPreset(
                providerName: "mailbox.org",
                imapHost: "imap.mailbox.org"
            )
        case "posteo.de", "posteo.net", "posteo.org":
            return MailProviderPreset(
                providerName: "Posteo",
                imapHost: "posteo.de"
            )
        case "migadu.com":
            return MailProviderPreset(
                providerName: "Migadu",
                imapHost: "imap.migadu.com"
            )
        default:
            if domain.hasPrefix("yahoo.") {
                return MailProviderPreset(
                    providerName: "Yahoo Mail",
                    imapHost: "imap.mail.yahoo.com",
                    appPasswordURL: URL(string: "https://login.yahoo.com/myaccount/security/app-password/"),
                    requiresAppPassword: true
                )
            }
            return nil
        }
    }
}
