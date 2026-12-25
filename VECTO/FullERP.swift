import SwiftUI
import WebKit
import CryptoKit

// The complete ERP uses the same production origin and authorized account as native screens.
@MainActor
final class FullERPController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    struct Export: Identifiable {
        let id = UUID()
        let url: URL
    }

    private static let origin = "https://sklad.vectoapp.uz"
    @Published private(set) var webView: WKWebView?
    @Published private(set) var loading = false
    @Published var problem: String?
    @Published var export: Export?
    private var fingerprint: String?
    private var target: URL?
    private var loaded = false
    private var destinations: [ObjectIdentifier: URL] = [:]

    func open(_ route: String, session: WebSession?, dark: Bool) {
        let pages = ["dashboard", "materials", "products", "recipes", "purchases", "production", "sales", "counterparties", "salesOrders", "pos", "reports", "settings", "users", "chat", "tasks", "calendar"]
        let page = pages.contains(route) ? route : "dashboard"
        guard let url = URL(string: Self.origin + "/#/" + page) else { return }
        let identity = session.map { SHA256.hash(data: Data($0.token.utf8)).description } ?? "login"
        let sameRoute = target == url
        target = url
        problem = nil
        if fingerprint == identity, let webView {
            if loaded {
                if sameRoute { return }
                webView.load(URLRequest(url: url))
            } else {
                webView.load(URLRequest(url: url))
            }
            return
        }
        reset()
        target = url
        fingerprint = identity
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.allowsInlineMediaPlayback = true
        config.defaultWebpagePreferences.allowsContentJavaScript = true
        if let session,
           let account = try? JSONEncoder().encode(session.account),
           let token = try? JSONEncoder().encode(session.token) {
            let script = """
            (() => {
                if (location.origin !== 'https://sklad.vectoapp.uz') return;
                try {
                    if (sessionStorage.getItem('vecto_iphone_bootstrap')) return;
                    const decode = value => JSON.parse(new TextDecoder().decode(Uint8Array.from(atob(value), c => c.charCodeAt(0))));
                    localStorage.setItem('sklad_remember', '0');
                    localStorage.removeItem('sklad_token');
                    localStorage.removeItem('sklad_user');
                    sessionStorage.setItem('sklad_token', decode('\(token.base64EncodedString())'));
                    sessionStorage.setItem('sklad_user', JSON.stringify(decode('\(account.base64EncodedString())')));
                    sessionStorage.setItem('vecto_iphone_bootstrap', '1');
                    const key = 'vecto:ui-prefs:v1';
                    const prefs = JSON.parse(localStorage.getItem(key) || '{}');
                    prefs.theme = '\(dark ? "dark" : "light")';
                    localStorage.setItem(key, JSON.stringify(prefs));
                } catch (_) {}
            })();
            """
            config.userContentController.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.isOpaque = false
        view.backgroundColor = .clear
        view.scrollView.keyboardDismissMode = .interactive
        webView = view
        view.load(URLRequest(url: url))
    }

    func resume(session: WebSession?, dark: Bool) {
        let identity = session.map { SHA256.hash(data: Data($0.token.utf8)).description } ?? "login"
        if identity != fingerprint || webView == nil {
            let route = target?.fragment?.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? "dashboard"
            open(route, session: session, dark: dark)
        }
    }

    func reload() {
        problem = nil
        guard let webView else { return }
        if webView.url == nil, let target { webView.load(URLRequest(url: target)) }
        else { webView.reload() }
    }

    func reset() {
        webView?.stopLoading()
        webView?.configuration.userContentController.removeAllUserScripts()
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView = nil
        fingerprint = nil
        target = nil
        loaded = false
        loading = false
        problem = nil
        export = nil
    }

    private static func trusted(_ url: URL?) -> Bool {
        guard let url else { return false }
        return url.scheme == "https" && url.host?.lowercased() == "sklad.vectoapp.uz" &&
            (url.port == nil || url.port == 443) && url.user == nil && url.password == nil
    }

    private func downloadable(_ url: URL?) -> Bool {
        guard let url else { return false }
        return Self.trusted(url) || url.absoluteString.hasPrefix("blob:" + Self.origin + "/")
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = action.request.url
        if action.shouldPerformDownload && Self.trusted(action.sourceFrame.request.url) && downloadable(url) {
            decisionHandler(.download)
        } else if Self.trusted(url) {
            decisionHandler(.allow)
        } else if action.targetFrame?.isMainFrame == false && url?.absoluteString == "about:blank" {
            decisionHandler(.allow)
        } else {
            decisionHandler(.cancel)
        }
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if !response.isForMainFrame && response.response.url?.absoluteString == "about:blank" {
            decisionHandler(.allow); return
        }
        guard downloadable(response.response.url) else { decisionHandler(.cancel); return }
        let disposition = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        decisionHandler(!response.canShowMIMEType || disposition.lowercased().contains("attachment") ? .download : .allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if action.targetFrame == nil, Self.trusted(action.request.url) { webView.load(action.request) }
        return nil
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        loading = true; problem = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false; loaded = true
        // A real logout or reload must not restore a revoked session.
        webView.configuration.userContentController.removeAllUserScripts()
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failed(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded = false
        problem = "iPhone приостановил веб-раздел. Нажмите «Обновить»."
        loading = false
    }

    private func failed(_ error: Error) {
        if (error as NSError).code == NSURLErrorCancelled { return }
        loading = false
        problem = "Не удалось открыть раздел. Проверьте интернет и обновите."
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse,
                  suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        guard downloadable(response.url) else { completionHandler(nil); return }
        do {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let name = URL(fileURLWithPath: suggestedFilename).lastPathComponent
            guard !name.isEmpty, name != ".", name != ".." else { completionHandler(nil); return }
            let url = directory.appendingPathComponent(name, isDirectory: false)
            destinations[ObjectIdentifier(download)] = url
            completionHandler(url)
        } catch { completionHandler(nil) }
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let url = destinations.removeValue(forKey: ObjectIdentifier(download)) { export = Export(url: url) }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        destinations.removeValue(forKey: ObjectIdentifier(download))
        problem = "Не удалось скачать файл. Повторите загрузку."
    }

    private var presenter: UIViewController? {
        let root = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        var current = root
        while let next = current?.presentedViewController { current = next }
        return current
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        guard Self.trusted(frame.request.url), let presenter else { completionHandler(); return }
        let alert = UIAlertController(title: "VECTO", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Понятно", style: .default) { _ in completionHandler() })
        presenter.present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard Self.trusted(frame.request.url), let presenter else { completionHandler(false); return }
        let alert = UIAlertController(title: "VECTO", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "Подтвердить", style: .default) { _ in completionHandler(true) })
        presenter.present(alert, animated: true)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String,
                 defaultText: String?, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (String?) -> Void) {
        guard Self.trusted(frame.request.url), let presenter else { completionHandler(nil); return }
        let alert = UIAlertController(title: "VECTO", message: prompt, preferredStyle: .alert)
        alert.addTextField { $0.text = defaultText }
        alert.addAction(UIAlertAction(title: "Отмена", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "Готово", style: .default) { [weak alert] _ in
            completionHandler(alert?.textFields?.first?.text)
        })
        presenter.present(alert, animated: true)
    }
}

private struct ERPWebView: UIViewRepresentable {
    let view: WKWebView
    func makeUIView(context: Context) -> WKWebView { view }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

private struct FileShare: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

struct FullERPView: View {
    @ObservedObject var controller: FullERPController
    let close: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button(action: close) {
                    Label("Назад", systemImage: "chevron.left").font(.subheadline.weight(.semibold))
                        .frame(minHeight: 42)
                }
                Spacer()
                Text("Все функции").font(.subheadline.weight(.semibold))
                Spacer()
                Button { controller.reload() } label: {
                    Image(systemName: "arrow.clockwise").frame(width: 44, height: 44)
                }.accessibilityLabel("Обновить")
            }.padding(.horizontal, 16).background(.ultraThinMaterial)
            if controller.loading { ProgressView().progressViewStyle(.linear) }
            if let problem = controller.problem {
                Button { controller.reload() } label: {
                    Label(problem, systemImage: "wifi.slash").font(.footnote).padding(9)
                }.frame(maxWidth: .infinity).background(.ultraThinMaterial)
            }
            if let web = controller.webView { ERPWebView(view: web).id(ObjectIdentifier(web)) }
            else { Spacer(); ProgressView(); Spacer() }
        }.background(Backdrop()).tint(.copper)
            .sheet(item: $controller.export) { FileShare(url: $0.url) }
    }
}
