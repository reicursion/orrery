import AuthenticationServices
import UIKit
import WebKit

/// Shows the live Orrery, so web updates arrive here without installing the app again.
/// bridge.js runs inside the page before Orrery does, and talks to this class.
@MainActor
final class OrreryPage: NSObject, ObservableObject {
    static let shared = OrreryPage()

    @Published var trouble: String?
    let web: WKWebView
    /// Set when a reminder was tapped, until the page has asked for it.
    var tapped = false
    private let host: String
    private var fromCache = false
    private var saved: [ObjectIdentifier: URL] = [:]
    private var signing: ASWebAuthenticationSession?

    private override init() {
        host = Bundle.main.object(forInfoDictionaryKey: "OrreryHost") as? String ?? ""
        let setup = WKWebViewConfiguration()
        // Together with WKAppBoundDomains in Info.plist, this keeps iOS from clearing what the page saves here after a week unused.
        setup.limitsNavigationsToAppBoundDomains = true
        setup.allowsInlineMediaPlayback = true
        web = WKWebView(frame: .zero, configuration: setup)
        super.init()

        let scripts = web.configuration.userContentController
        if let file = Bundle.main.url(forResource: "bridge", withExtension: "js"), let bridge = try? String(contentsOf: file, encoding: .utf8) {
            scripts.addUserScript(WKUserScript(source: bridge, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        }
        scripts.addScriptMessageHandler(self, contentWorld: .page, name: "orrery")

        web.navigationDelegate = self
        web.uiDelegate = self
        web.isOpaque = false
        web.backgroundColor = .systemBackground
        web.scrollView.backgroundColor = .systemBackground
        web.scrollView.contentInsetAdjustmentBehavior = .never
        web.scrollView.bounces = false
        web.allowsLinkPreview = false
        web.isInspectable = true
        open()
    }

    /// Asks for the newest version first. Without internet, it opens the copy from last time if iOS still has it.
    func open(fromCache: Bool = false) {
        trouble = nil
        self.fromCache = fromCache
        guard let url = URL(string: "https://\(host)/") else { trouble = "The address in the app isn't right."; return }
        web.load(URLRequest(url: url, cachePolicy: fromCache ? .returnCacheDataElseLoad : .reloadRevalidatingCacheData, timeoutInterval: 20))
    }

    private func answer(_ body: [String: Any]) async throws -> Any? {
        switch body["do"] as? String {
        case "signIn": return try await signIn()
        case "theme":
            let theme = body["theme"] as? String
            web.window?.overrideUserInterfaceStyle = theme == "dark" ? .dark : theme == "light" ? .light : .unspecified
            return true
        case "about":
            return ["device": UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone", "allowed": await Reminders.shared.status(), "until": (Signing.ends?.timeIntervalSince1970 ?? 0) * 1000] as [String: Any]
        case "ask": return await Reminders.shared.ask()
        case "test": return await Reminders.shared.test()
        case "plan": return await Reminders.shared.replace(with: body["list"] as? [[String: Any]] ?? [])
        case "tapped":
            defer { tapped = false }
            return tapped
        case "settings":
            if let url = URL(string: UIApplication.openSettingsURLString) { _ = await UIApplication.shared.open(url) }
            return true
        default: return nil
        }
    }

    /// Google doesn't allow its sign-in inside an app's own page, so this opens it in Safari's sheet.
    /// The answer goes to this sheet only, and has to carry the same random state. Nothing comes back when it was closed.
    private func signIn() async throws -> [String: Any]? {
        signing?.cancel()
        let state = UUID().uuidString
        guard let url = URL(string: "https://hello-orrery.firebaseapp.com/app-signin.html?state=\(state)") else { return nil }
        let back: URL? = try await withCheckedThrowingContinuation { next in
            let sheet = ASWebAuthenticationSession(url: url, callbackURLScheme: "hello-orrery") { url, error in
                if let error, (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin { next.resume(throwing: error) } else { next.resume(returning: url) }
            }
            sheet.presentationContextProvider = self
            signing = sheet
            sheet.start() // when it can't open, it says so through the handler above
        }
        signing = nil
        guard let back else { return nil }
        let parts = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let field = { (name: String) in parts.first { $0.name == name }?.value ?? "" }
        guard field("state") == state, !field("id").isEmpty || !field("access").isEmpty else { throw URLError(.userAuthenticationRequired) }
        return ["id": field("id"), "access": field("access")]
    }

    func lookAtTap() {
        tapped = true
        web.evaluateJavaScript("window.orreryApp?.look(); 0", completionHandler: nil)
    }

    private func share(_ file: URL) {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = web
        sheet.popoverPresentationController?.sourceRect = CGRect(x: web.bounds.midX, y: web.bounds.midY, width: 1, height: 1)
        var top = web.window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        top?.present(sheet, animated: true)
    }
}

extension OrreryPage: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor { web.window ?? ASPresentationAnchor() }
}

extension OrreryPage: WKScriptMessageHandlerWithReply {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) async -> (Any?, String?) {
        guard message.frameInfo.isMainFrame, message.frameInfo.securityOrigin.host == host, let body = message.body as? [String: Any] else { return (nil, "Not allowed") }
        do { return (try await answer(body), nil) } catch { return (nil, error.localizedDescription) }
    }
}

extension OrreryPage: WKNavigationDelegate, WKUIDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        if action.shouldPerformDownload { return .download }
        if let frame = action.targetFrame, !frame.isMainFrame { return .allow }
        guard let url = action.request.url else { return .cancel }
        if action.targetFrame != nil, url.host == host || url.scheme == "about" { return .allow }
        if ["https", "http", "mailto"].contains(url.scheme ?? "") { _ = await UIApplication.shared.open(url) }
        return .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { trouble = nil }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let code = (error as NSError).code
        guard code != NSURLErrorCancelled, code != 102 else { return }
        if fromCache { trouble = error.localizedDescription } else { open(fromCache: true) }
    }

    // iOS can close the page to save memory.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { if webView.url == nil { open() } else { webView.reload() } }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
}

/// Backups and cutouts open the share sheet, where Save to Files and Save Image are.
extension OrreryPage: WKDownloadDelegate {
    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(suggestedFilename)
        saved[ObjectIdentifier(download)] = file
        return file
    }

    func downloadDidFinish(_ download: WKDownload) {
        if let file = saved.removeValue(forKey: ObjectIdentifier(download)) { share(file) }
    }
}
