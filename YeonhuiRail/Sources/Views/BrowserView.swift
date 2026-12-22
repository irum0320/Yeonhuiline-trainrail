import SwiftUI
import WebKit
import Network
import CoreLocation

// MARK: - Local Asset HTML Builder (keeps https://appassets.androidplatform.net origin for Geolocation & mock-location.js!)
enum WebAssetLoader {
    static let baseURL = URL(string: "https://appassets.androidplatform.net/assets/")!

    static func readAsset(_ name: String, ext: String) -> String {
        guard let url = Bundle.main.url(forResource: name, withExtension: ext, subdirectory: "WebAssets")
            ?? Bundle.main.url(forResource: name, withExtension: ext),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text.replacingOccurrences(of: "\r\n", with: "\n")
    }

    static func testPageHTML(vintage: Bool) -> String {
        var html = readAsset("test", ext: "html")
        let reportJS = readAsset("device-report", ext: "js")
        let testJS = readAsset("test", ext: "js")
        html = html.replacingOccurrences(of: "script-src 'self'", with: "script-src 'self' 'unsafe-inline'")
        if vintage {
            html = html.replacingOccurrences(of: "<html lang=\"ko\">", with: "<html lang=\"ko\" class=\"sunset\">")
        }
        let inlineBlock = "<script>\(reportJS)\n\(testJS)</script>"
        html = html.replacingOccurrences(of: "<script src=\"device-report.js\"></script>\n<script src=\"test.js\"></script>", with: inlineBlock)
        return html
    }

    static func verifyPageHTML(planJSON: String) -> String {
        var html = readAsset("verify", ext: "html")
        let reportJS = readAsset("device-report", ext: "js")
        let verifyJS = readAsset("verify", ext: "js")
        html = html.replacingOccurrences(of: "script-src 'self'", with: "script-src 'self' 'unsafe-inline'")
        let inlineBlock = "<script>window.__railVerify=\(planJSON);\n\(reportJS)\n\(verifyJS)</script>"
        html = html.replacingOccurrences(of: "<script src=\"device-report.js\"></script><script src=\"verify.js\"></script>", with: inlineBlock)
        return html
    }

    static func documentStartScript(
        store: RailStore,
        agentId: Int,
        realLocation: Bool,
        lat: Double,
        lon: Double,
        jitter: Bool
    ) -> String {
        var chunks: [String] = []
        if store.pwa(for: agentId) {
            chunks.append(readAsset("standalone", ext: "js"))
        }
        let model = store.devices.get(agentId)
        if model.type == .android, let code = model.value {
            let engVer = model.engineVersion.isEmpty ? "135.0.7049.111" : model.engineVersion
            let isSamsung = model.app == .samsung
            let brandName = isSamsung ? "Samsung Browser" : (model.app == .chrome ? "Google Chrome" : "Android WebView")
            let brandVer = isSamsung ? model.samsung : engVer
            let hintsObj: [String: Any] = [
                "model": code,
                "platformVersion": model.platformVersion,
                "mobile": !model.tablet,
                "uaFullVersion": engVer,
                "fullVersionList": [
                    ["brand": "Chromium", "version": engVer],
                    ["brand": brandName, "version": brandVer]
                ]
            ]
            if let data = try? JSONSerialization.data(withJSONObject: hintsObj),
               let jsonStr = String(data: data, encoding: .utf8) {
                let tpl = readAsset("android-hints", ext: "js")
                chunks.append(tpl.replacingOccurrences(of: "RAIL_ANDROID_HINTS", with: jsonStr))
            }
        }
        if !realLocation {
            let tpl = readAsset("mock-location", ext: "js")
            let script = tpl
                .replacingOccurrences(of: "MOCK_LATITUDE", with: String(lat))
                .replacingOccurrences(of: "MOCK_LONGITUDE", with: String(lon))
                .replacingOccurrences(of: "MOCK_JITTER", with: jitter ? "true" : "false")
            chunks.append(script)
        }
        return chunks.joined(separator: "\n")
    }

    static func verifyPlanJSON(
        trip: Trip,
        store: RailStore,
        expectedIp: String,
        silent: Bool,
        defaultUA: String
    ) -> String {
        let model = store.devices.get(trip.agent)
        var obj: [String: Any] = [
            "expectedIp": trip.vpn ? expectedIp : "",
            "silent": silent,
            "vpn": trip.vpn,
            "mock": !trip.real,
            "pwa": store.pwa(for: model.id),
            "name": model.summary,
            "night": store.vintage,
            "jitter": trip.jitter,
            "ua": store.devices.userAgent(for: model.id, defaultAgent: defaultUA)
        ]
        if !trip.real {
            obj["lat"] = trip.lat
            obj["lon"] = trip.lon
        }
        if model.type == .android {
            if let code = model.value {
                obj["model"] = code
                obj["version"] = model.platformVersion
                obj["mobile"] = !model.tablet
            }
            let engVer = model.engineVersion.isEmpty ? "135.0.7049.111" : model.engineVersion
            let isSamsung = model.app == .samsung
            let brandName = isSamsung ? "Samsung Browser" : (model.app == .chrome ? "Google Chrome" : "Android WebView")
            obj["brands"] = [
                ["brand": brandName, "version": isSamsung ? model.samsung : engVer],
                ["brand": "Chromium", "version": engVer]
            ]
        }
        if let data = try? JSONSerialization.data(withJSONObject: obj),
           let str = String(data: data, encoding: .utf8) {
            return str
        }
        return "{}"
    }
}

// MARK: - Reusable WKWebView Wrapper
final class RailWebController: ObservableObject {
    weak var webView: WKWebView?
    @Published var currentURL: String = ""
    @Published var isLoading: Bool = false
    @Published var progress: Double = 0
    @Published var pageStatus: String = "불러오는 중…"
    @Published var errorBanner: String = ""
    @Published var canGoBack: Bool = false
    @Published var canGoForward: Bool = false
    @Published var viewportText: String = ""

    var activeDataStore: WKWebsiteDataStore = .default()
    var defaultUserAgent: String = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1"

    func load(urlString: String, vintage: Bool) {
        guard let wv = webView else { return }
        errorBanner = ""
        if urlString == Trip.testURL || urlString == "내장 테스트" || urlString.isEmpty {
            let html = WebAssetLoader.testPageHTML(vintage: vintage)
            wv.loadHTMLString(html, baseURL: URL(string: Trip.testURL + (vintage ? "#sunset" : "")))
            currentURL = "내장 테스트"
        } else if let url = URL(string: urlString) {
            wv.load(URLRequest(url: url))
        }
    }

    func loadVerify(planJSON: String) {
        guard let wv = webView else { return }
        let html = WebAssetLoader.verifyPageHTML(planJSON: planJSON)
        wv.loadHTMLString(html, baseURL: URL(string: Trip.verifyURL))
    }

    func updateMockInPage(lat: Double, lon: Double, jitter: Bool) {
        let js = "window.__locationWebTestUpdate && window.__locationWebTestUpdate(\(lat),\(lon),\(jitter ? "true" : "false"));"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    func reinstallScripts(store: RailStore, trip: Trip) {
        guard let wv = webView else { return }
        let ucc = wv.configuration.userContentController
        ucc.removeAllUserScripts()
        let src = WebAssetLoader.documentStartScript(
            store: store,
            agentId: trip.agent,
            realLocation: trip.real,
            lat: trip.lat,
            lon: trip.lon,
            jitter: trip.jitter
        )
        if !src.isEmpty {
            ucc.addUserScript(WKUserScript(source: src, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        wv.customUserAgent = store.devices.userAgent(for: trip.agent, defaultAgent: defaultUserAgent)
    }

    func reload(vintage: Bool) {
        if currentURL == "내장 테스트" {
            load(urlString: Trip.testURL, vintage: vintage)
        } else {
            webView?.reload()
        }
    }

    func probeLocation(completion: @escaping (String) -> Void) {
        guard let wv = webView else {
            completion("웹뷰가 준비되지 않았습니다.")
            return
        }
        let startJS = """
        window.__locationWebTestProbe = {state:'waiting'};
        try {
          navigator.geolocation.getCurrentPosition(
            p => window.__locationWebTestProbe = {state:'ok',lat:p.coords.latitude,lon:p.coords.longitude,accuracy:p.coords.accuracy},
            e => window.__locationWebTestProbe = {state:'error',message:e.message}
          );
        } catch(e) { window.__locationWebTestProbe = {state:'error',message:String(e)}; }
        """
        wv.evaluateJavaScript(startJS, completionHandler: nil)
        pollProbe(remaining: 15, completion: completion)
    }

    private func pollProbe(remaining: Int, completion: @escaping (String) -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
            guard let self, let wv = self.webView else { return }
            wv.evaluateJavaScript("JSON.stringify(window.__locationWebTestProbe || {state:'missing'})") { res, _ in
                guard let str = res as? String,
                      let data = str.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                    completion("페이지에서 응답을 읽지 못했습니다. 페이지가 열린 뒤 다시 시도하세요.")
                    return
                }
                let state = obj["state"] as? String ?? "error"
                if state == "waiting" && remaining > 1 {
                    self.pollProbe(remaining: remaining - 1, completion: completion)
                    return
                }
                if state == "ok",
                   let lat = obj["lat"] as? Double,
                   let lon = obj["lon"] as? Double,
                   let acc = obj["accuracy"] as? Double {
                    completion(String(format: "현재 페이지가 받은 위치\n\n위도   %.6f\n경도   %.6f\n정확도   %.1f m", lat, lon, acc))
                } else {
                    let msg = obj["message"] as? String ?? state
                    completion("위치를 확인하지 못했습니다: \(msg)\n페이지가 완전히 열린 뒤 다시 시도하세요.")
                }
            }
        }
    }

    func readVerifyVerdict(completion: @escaping (String?) -> Void) {
        guard let wv = webView else { completion(nil); return }
        wv.evaluateJavaScript("window.__railResult ? JSON.stringify(window.__railResult) : null") { res, _ in
            guard let str = res as? String,
                  let data = str.data(using: .utf8),
                  let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                completion(nil)
                return
            }
            let ok = obj["ok"] as? Bool ?? false
            let issues = obj["issues"] as? [String] ?? []
            if ok && issues.isEmpty {
                completion("")
            } else if !issues.isEmpty {
                completion(issues.map { "• \($0)" }.joined(separator: "\n"))
            } else {
                completion("검증 결과를 확인할 수 없습니다.")
            }
        }
    }
}

struct RailWKWebView: UIViewRepresentable {
    let controller: RailWebController
    let store: RailStore
    let trip: Trip
    let proxyConfig: ProxyConfiguration?
    let isVerifyMode: Bool
    let silentVerify: Bool
    let expectedIp: String
    let onLastUrl: ((String) -> Void)?
    let onNonHttpsBlocked: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        // Use persistent store for normal browsing, non-persistent for verify sandbox
        let dataStore: WKWebsiteDataStore = isVerifyMode ? .nonPersistent() : .default()
        if trip.vpn, let proxy = proxyConfig {
            dataStore.proxyConfigurations = [proxy]
        } else {
            dataStore.proxyConfigurations = []
        }
        config.websiteDataStore = dataStore
        config.allowsInlineMediaPlayback = true

        let ucc = WKUserContentController()
        let script = WebAssetLoader.documentStartScript(
            store: store,
            agentId: trip.agent,
            realLocation: trip.real,
            lat: trip.lat,
            lon: trip.lon,
            jitter: trip.jitter
        )
        if !script.isEmpty {
            ucc.addUserScript(WKUserScript(source: script, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }
        config.userContentController = ucc

        let wv = WKWebView(frame: .zero, configuration: config)
        wv.navigationDelegate = context.coordinator
        wv.uiDelegate = context.coordinator
        wv.allowsBackForwardNavigationGestures = !isVerifyMode
        wv.customUserAgent = store.devices.userAgent(for: trip.agent, defaultAgent: controller.defaultUserAgent)

        controller.webView = wv
        controller.activeDataStore = dataStore
        context.coordinator.observe(wv)

        if isVerifyMode {
            let planJSON = WebAssetLoader.verifyPlanJSON(
                trip: trip,
                store: store,
                expectedIp: expectedIp,
                silent: silentVerify,
                defaultUA: controller.defaultUserAgent
            )
            controller.loadVerify(planJSON: planJSON)
        } else {
            let target = trip.site.isEmpty ? Trip.testURL : trip.site
            controller.load(urlString: target, vintage: store.vintage)
        }
        return wv
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {
        let w = Int(uiView.bounds.width.rounded())
        let h = Int(uiView.bounds.height.rounded())
        if w > 0 && h > 0 {
            let txt = "웹뷰 영역  \(w) × \(h) pt"
            if controller.viewportText != txt {
                DispatchQueue.main.async { controller.viewportText = txt }
            }
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let parent: RailWKWebView
        private var progObs: NSKeyValueObservation?

        init(_ parent: RailWKWebView) {
            self.parent = parent
        }

        func observe(_ wv: WKWebView) {
            progObs = wv.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.parent.controller.progress = wv.estimatedProgress
                    if wv.estimatedProgress < 1.0 {
                        self.parent.controller.pageStatus = "불러오는 중  \(Int(wv.estimatedProgress * 100))%"
                    }
                }
            }
        }

        func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            guard let url = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            let s = url.absoluteString
            if s.hasPrefix("https://appassets.androidplatform.net/assets/") || s == "about:blank" {
                decisionHandler(.allow)
                return
            }
            if parent.isVerifyMode {
                decisionHandler(.cancel)
                return
            }
            if url.scheme?.lowercased() == "https" {
                decisionHandler(.allow)
            } else {
                DispatchQueue.main.async { self.parent.onNonHttpsBlocked?() }
                decisionHandler(.cancel)
            }
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async {
                self.parent.controller.isLoading = true
                self.parent.controller.errorBanner = ""
                self.parent.controller.pageStatus = "불러오는 중…"
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async {
                let urlStr = webView.url?.absoluteString ?? ""
                let isTest = urlStr.hasPrefix(Trip.testURL)
                self.parent.controller.isLoading = false
                self.parent.controller.canGoBack = webView.canGoBack
                self.parent.controller.canGoForward = webView.canGoForward
                self.parent.controller.currentURL = isTest ? "내장 테스트" : urlStr
                self.parent.controller.pageStatus = isTest ? "내장 테스트" : "페이지 열림"
                if !isTest && urlStr.hasPrefix("https://") && !self.parent.isVerifyMode {
                    self.parent.onLastUrl?(urlStr)
                }
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            handleError(error)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            handleError(error)
        }

        private func handleError(_ error: Error) {
            let ns = error as NSError
            if ns.code == NSURLErrorCancelled { return }
            DispatchQueue.main.async {
                self.parent.controller.isLoading = false
                self.parent.controller.pageStatus = "페이지 오류"
                self.parent.controller.errorBanner = "페이지를 열지 못했습니다: \(error.localizedDescription)"
            }
        }

        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if navigationAction.targetFrame == nil, let url = navigationAction.request.url, url.scheme?.lowercased() == "https" {
                webView.load(navigationAction.request)
            }
            return nil
        }
    }
}

// MARK: - Full Browser Screen
struct BrowserScreenView: View {
    @ObservedObject var app: AppCoordinator
    @ObservedObject var wg: WireGuardManager
    @StateObject private var webCtrl = RailWebController()

    @State private var urlInput: String = ""
    @State private var showTools: Bool = false
    @State private var showSettings: Bool = false
    @State private var showDevicePicker: Bool = false
    @State private var showBrowserVersionDialog: Bool = false

    @State private var latText: String = ""
    @State private var lonText: String = ""
    @State private var showSaveLocSheet: Bool = false
    @State private var saveLocCoords: (Double, Double) = (0, 0)
    @State private var showLocListSheet: Bool = false

    init(app: AppCoordinator) {
        self.app = app
        self.wg = app.wg
    }

    var body: some View {
        let theme = app.theme
        let trip = app.ride

        RetroWindow(
            title: "연희선 철도 · 웹뷰",
            icon: "train_icon",
            theme: theme,
            onHelp: { app.helpTopic = "web" },
            onClose: { app.goHome() }
        ) {
            VStack(spacing: 4) {
                // Address Bar
                HStack(spacing: 4) {
                    Button {
                        webCtrl.load(urlString: Trip.testURL, vintage: theme.vintage)
                    } label: {
                        PixelSprite(name: "house", size: 20)
                            .frame(width: 38, height: 38)
                            .retroBevel(theme)
                    }
                    .buttonStyle(.plain)

                    RetroTextField(placeholder: "HTTPS 주소", text: $urlInput, theme: theme, keyboard: .URL)
                        .onSubmit { navigateToInput() }

                    RetroButton(title: "이동", theme: theme, minHeight: 38) {
                        navigateToInput()
                    }
                    .frame(width: 56)

                    Button {
                        webCtrl.reload(vintage: theme.vintage)
                    } label: {
                        PixelSprite(name: "refresh", size: 20)
                            .frame(width: 38, height: 38)
                            .retroBevel(theme)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)

                if !webCtrl.errorBanner.isEmpty {
                    Text(webCtrl.errorBanner)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(theme.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 6)
                }

                // WebView
                RailWKWebView(
                    controller: webCtrl,
                    store: app.store,
                    trip: trip,
                    proxyConfig: wg.proxyConfiguration,
                    isVerifyMode: false,
                    silentVerify: false,
                    expectedIp: wg.expectedIp,
                    onLastUrl: { app.store.setLastUrl($0) },
                    onNonHttpsBlocked: { app.showToast("HTTPS 주소만 열 수 있습니다.") }
                )
                .retroBevel(theme, inset: true, fill: .white)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Collapsible Tools Drawer
                if showTools {
                    browserToolsDrawer(theme: theme)
                }

                // Bottom Bar
                HStack(spacing: 5) {
                    RetroButton(title: "승강장 · VPN \(wg.state.rawValue)", theme: theme, icon: "train_icon", minHeight: 40) {
                        app.goHome()
                    }
                    RetroButton(title: trip.real ? "실제 위치 · 설정" : "모의 위치 · 설정", theme: theme, icon: "settings", minHeight: 40) {
                        latText = String(trip.lat)
                        lonText = String(trip.lon)
                        if trip.real { app.location.startUpdating() }
                        showSettings = true
                    }
                    RetroButton(title: showTools ? "도구 숨기기" : "도구 보기", theme: theme, minHeight: 40) {
                        withAnimation(.easeInOut(duration: 0.15)) { showTools.toggle() }
                    }
                    .frame(width: 90)
                }
            }
            .padding(2)
        }
        .onChange(of: webCtrl.currentURL) { _, newVal in
            urlInput = newVal
        }
        .onChange(of: wg.state) { _, newState in
            if app.ride.vpn && !newState.isRunning {
                app.goHome()
                app.showAlert(title: "VPN 연결 확인 필요", message: "VPN 연결을 확인할 수 없어 웹뷰를 닫았습니다. 연결을 확인하고 다시 탑승하세요.")
            }
        }
        .sheet(isPresented: $showSettings) {
            browserSettingsSheet(theme: theme)
        }
        .sheet(isPresented: $showDevicePicker) {
            DevicePickerModal(app: app, selectedAgent: app.ride.agent) { newId in
                showDevicePicker = false
                if app.ride.agent != newId {
                    app.ride.agent = newId
                    app.store.applyToBrowser(trip: app.ride)
                    webCtrl.reinstallScripts(store: app.store, trip: app.ride)
                    webCtrl.reload(vintage: theme.vintage)
                    app.showToast("기기를 변경했습니다.")
                }
            }
        }
    }

    private func navigateToInput() {
        let trimmed = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed == "내장 테스트" || trimmed == Trip.testURL {
            webCtrl.load(urlString: Trip.testURL, vintage: app.theme.vintage)
            return
        }
        let norm = Trip.https(trimmed)
        guard !norm.isEmpty else {
            app.showToast("올바른 HTTPS 주소를 입력하세요.")
            return
        }
        if app.ride.vpn && !wg.isConfirmed(profile: app.ride.profile) {
            app.showToast("VPN 연결을 확인할 수 없습니다.")
            return
        }
        webCtrl.load(urlString: norm, vintage: app.theme.vintage)
    }

    @ViewBuilder
    private func browserToolsDrawer(theme: RailTheme) -> some View {
        let model = app.store.devices.get(app.ride.agent)
        VStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    PixelSprite(name: "computer", size: 18)
                    Text(webCtrl.pageStatus)
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(theme.accent)
                    Spacer()
                    Text(webCtrl.viewportText)
                        .font(.system(size: 11))
                        .foregroundColor(theme.muted)
                }
                Text("VPN · \(wg.state.rawValue)   |   \(app.ride.real ? "실제 위치" : (app.ride.jitter ? "모의 위치 · 흔들림 켜짐" : "모의 위치"))")
                    .font(.system(size: 12))
                    .foregroundColor(theme.ink)
                Text("\(model.summary) · \(model.browserName) · PWA \(app.store.pwa(for: model.id) ? "켜짐" : "꺼짐")")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(theme.muted)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .retroBevel(theme, inset: true, fill: .white)

            HStack(spacing: 5) {
                RetroButton(title: "← 뒤로", theme: theme, minHeight: 38, disabled: !webCtrl.canGoBack) {
                    webCtrl.webView?.goBack()
                }
                RetroButton(title: "앞으로 →", theme: theme, minHeight: 38, disabled: !webCtrl.canGoForward) {
                    webCtrl.webView?.goForward()
                }
                RetroButton(title: "위치 확인", theme: theme, icon: "pin", minHeight: 38) {
                    app.showToast("위치를 확인하는 중…")
                    webCtrl.probeLocation { msg in
                        app.showAlert(title: "위치 확인 결과", message: msg)
                    }
                }
                RetroButton(title: "기기 선택", theme: theme, icon: "computer", minHeight: 38) {
                    showDevicePicker = true
                }
            }
        }
        .padding(4)
        .retroBevel(theme)
    }

    @ViewBuilder
    private func browserSettingsSheet(theme: RailTheme) -> some View {
        let model = app.store.devices.get(app.ride.agent)
        ZStack {
            theme.desktopBg.ignoresSafeArea()
            RetroWindow(
                title: "웹뷰 설정",
                icon: "settings",
                theme: theme,
                onHelp: { app.helpTopic = "web" },
                onClose: {
                    app.location.stopUpdating()
                    showSettings = false
                }
            ) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            PixelSprite(name: "pin", size: 20)
                            Text("모의 위치")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(theme.accent)
                            Spacer()
                            if !app.ride.real {
                                Text("● 사용 중")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(theme.green)
                            }
                        }

                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("위도").font(.system(size: 12)).foregroundColor(theme.muted)
                                RetroTextField(placeholder: "-90 ~ 90", text: $latText, theme: theme, keyboard: .numbersAndPunctuation)
                            }
                            VStack(alignment: .leading, spacing: 3) {
                                Text("경도").font(.system(size: 12)).foregroundColor(theme.muted)
                                RetroTextField(placeholder: "-180 ~ 180", text: $lonText, theme: theme, keyboard: .numbersAndPunctuation)
                            }
                        }

                        RetroCheckbox(
                            title: "좌표 흔들림 · 반경 5 m 이내, 3초 간격",
                            isOn: Binding(
                                get: { app.ride.jitter },
                                set: { val in
                                    app.ride.jitter = val
                                    app.store.applyToBrowser(trip: app.ride)
                                    if !app.ride.real {
                                        webCtrl.reinstallScripts(store: app.store, trip: app.ride)
                                        webCtrl.updateMockInPage(lat: app.ride.lat, lon: app.ride.lon, jitter: val)
                                    }
                                }
                            ),
                            theme: theme
                        )

                        RetroButton(title: "모의 좌표 적용", theme: theme, primary: true) {
                            do {
                                let (lat, lon) = try Trip.parseCoordinates(latText: latText, lonText: lonText)
                                let wasReal = app.ride.real
                                app.ride.lat = lat
                                app.ride.lon = lon
                                app.ride.real = false
                                app.store.applyToBrowser(trip: app.ride)
                                webCtrl.reinstallScripts(store: app.store, trip: app.ride)
                                if wasReal {
                                    webCtrl.reload(vintage: theme.vintage)
                                } else {
                                    webCtrl.updateMockInPage(lat: lat, lon: lon, jitter: app.ride.jitter)
                                }
                                showSettings = false
                                app.showToast("좌표를 적용했습니다.")
                            } catch {
                                app.showToast(error.localizedDescription)
                            }
                        }

                        HStack(spacing: 8) {
                            RetroButton(title: "좌표 저장", theme: theme, icon: "disk") {
                                if let (lat, lon) = try? Trip.parseCoordinates(latText: latText, lonText: lonText) {
                                    saveLocCoords = (lat, lon)
                                    showSaveLocSheet = true
                                } else {
                                    app.showToast("위도와 경도를 숫자로 입력하세요.")
                                }
                            }
                            RetroButton(title: "저장 목록", theme: theme, icon: "folder") {
                                showLocListSheet = true
                            }
                        }

                        RetroRule()

                        Text(app.ride.real ? "실제 위치 · 사용 중" : "실제 위치")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(theme.accent)
                        Text("켜면 열린 HTTPS 사이트가 요청할 때 실제 위치를 제공합니다.")
                            .font(.system(size: 12))
                            .foregroundColor(theme.muted)

                        if !app.ride.real || !app.location.isAuthorized {
                            RetroButton(title: "실제 위치 사용", theme: theme) {
                                app.location.requestPermission { allowed in
                                    if allowed {
                                        app.ride.real = true
                                        app.store.applyToBrowser(trip: app.ride)
                                        webCtrl.reinstallScripts(store: app.store, trip: app.ride)
                                        webCtrl.reload(vintage: theme.vintage)
                                        app.location.startUpdating()
                                        app.showToast("실제 위치를 사용합니다.")
                                    } else {
                                        app.showToast("위치 권한을 허용하지 않아 기존 설정을 유지합니다.")
                                    }
                                }
                            }
                        }

                        if app.ride.real {
                            if let loc = app.location.latestLocation {
                                Text(String(format: "현재 실제 위치\n위도: %.6f\n경도: %.6f\n정확도: %.0f m", loc.coordinate.latitude, loc.coordinate.longitude, loc.horizontalAccuracy))
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.ink)
                                RetroButton(title: "현재 실제 위치 저장", theme: theme, icon: "disk") {
                                    saveLocCoords = (loc.coordinate.latitude, loc.coordinate.longitude)
                                    showSaveLocSheet = true
                                }
                            } else {
                                Text("실제 위치를 확인하는 중…")
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.muted)
                            }
                        }

                        RetroRule()

                        Text("기기 및 페이지")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(theme.accent)

                        RetroButton(title: model.title, theme: theme, icon: "computer") {
                            showSettings = false
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                                showDevicePicker = true
                            }
                        }

                        if model.type == .android {
                            RetroButton(title: "브라우저 · \(model.browserName)", theme: theme) {
                                showBrowserVersionDialog = true
                            }
                        }

                        RetroCheckbox(
                            title: "PWA 모드",
                            isOn: Binding(
                                get: { app.store.pwa(for: model.id) },
                                set: { val in
                                    app.store.setPwa(for: model.id, enabled: val)
                                    webCtrl.reinstallScripts(store: app.store, trip: app.ride)
                                    webCtrl.reload(vintage: theme.vintage)
                                }
                            ),
                            theme: theme
                        )

                        RetroButton(title: "현재 페이지 위치 확인", theme: theme, icon: "pin") {
                            showSettings = false
                            webCtrl.probeLocation { msg in
                                app.showAlert(title: "위치 확인 결과", message: msg)
                            }
                        }
                    }
                    .padding(12)
                }
            }
            .padding(10)
        }
        .sheet(isPresented: $showSaveLocSheet) {
            SaveLocationSheet(lat: saveLocCoords.0, lon: saveLocCoords.1, store: app.store, theme: theme) {
                showSaveLocSheet = false
                app.showToast("좌표를 저장했습니다.")
            }
        }
        .sheet(isPresented: $showLocListSheet) {
            SavedLocationsSheet(store: app.store, theme: theme) { loc in
                latText = String(loc.lat)
                lonText = String(loc.lon)
                showLocListSheet = false
            }
        }
        .sheet(isPresented: $showBrowserVersionDialog) {
            BrowserVersionSheet(store: app.store, model: model, theme: theme) {
                showBrowserVersionDialog = false
                webCtrl.reinstallScripts(store: app.store, trip: app.ride)
                webCtrl.reload(vintage: theme.vintage)
            }
        }
    }
}
