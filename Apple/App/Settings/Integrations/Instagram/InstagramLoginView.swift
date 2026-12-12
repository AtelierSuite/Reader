import SwiftUI
import WebKit
import Hanami

/// Web view presenting the Instagram login page; cookies persist for InstagramProvider.
struct InstagramLoginView: View {

    @Environment(\.dismiss) var dismiss
    @State private var isLoggedIn = false

    var body: some View {
        NavigationStack {
            InstagramLoginWebView(isLoggedIn: $isLoggedIn)
                .ignoresSafeArea(edges: .bottom)
                .navigationTitle(String(localized: "InstagramLogin.Title", table: "Integrations"))
                .inlineNavigationTitle()
                .compatibleSoftScrollEdgeEffectStyle()
                .toolbar {
                    ToolbarItem(placement: .sheetClose) {
                        Button(role: .close) {
                            dismiss()
                        }
                    }
                }
                .onChange(of: isLoggedIn) { _, loggedIn in
                    if loggedIn {
                        dismiss()
                    }
                }
        }
    }
}

private struct InstagramLoginWebView: WebViewRepresentable {

    @Binding var isLoggedIn: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoggedIn: $isLoggedIn)
    }

    func makeWebView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        webView.customUserAgent = sakuraUserAgent
        context.coordinator.observeCookieStore(config.websiteDataStore.httpCookieStore)

        if let loginURL = URL(string: "https://www.instagram.com/accounts/login/") {
            webView.load(URLRequest(url: loginURL))
        }
        return webView
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKHTTPCookieStoreObserver {
        @Binding var isLoggedIn: Bool
        private var checkTask: Task<Void, Never>?
        private weak var observedCookieStore: WKHTTPCookieStore?

        init(isLoggedIn: Binding<Bool>) {
            _isLoggedIn = isLoggedIn
        }

        func observeCookieStore(_ cookieStore: WKHTTPCookieStore) {
            observedCookieStore = cookieStore
            cookieStore.add(self)
        }

        func cookiesDidChange(in cookieStore: WKHTTPCookieStore) {
            scheduleSessionCheck()
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            scheduleSessionCheck()
        }

        private func scheduleSessionCheck() {
            guard !isLoggedIn else { return }
            checkTask?.cancel()
            checkTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }

                await InstagramProvider.syncCookiesFromWebKit()

                if InstagramProvider.hasSession() {
                    observedCookieStore?.remove(self)
                    self.isLoggedIn = true
                }
            }
        }
    }
}
