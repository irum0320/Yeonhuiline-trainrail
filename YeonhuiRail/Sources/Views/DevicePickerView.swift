import SwiftUI
import UniformTypeIdentifiers

struct DevicePickerContent: View {
    @ObservedObject var app: AppCoordinator
    @Binding var selectedAgent: Int

    @State private var showAddSheet = false

    var body: some View {
        let theme = app.theme
        let models = app.store.devices.items

        VStack(spacing: 6) {
            ForEach(models) { model in
                let isSelected = (model.id == selectedAgent)
                HStack(spacing: 6) {
                    RetroButton(
                        title: model.title,
                        theme: theme,
                        selected: isSelected,
                        minHeight: 50
                    ) {
                        selectedAgent = model.id
                    }

                    if model.id >= DeviceModels.firstCustom {
                        RetroButton(title: "삭제", theme: theme, destructive: true, minHeight: 50) {
                            if app.store.removeDevice(id: model.id) {
                                if selectedAgent == model.id { selectedAgent = 0 }
                                app.showToast("기기를 삭제했습니다.")
                            } else {
                                app.showToast("기본값으로 사용 중인 기기는 삭제할 수 없습니다.")
                            }
                        }
                        .frame(width: 64)
                    }
                }
            }

            RetroButton(title: "＋ 기기 모델 추가", theme: theme, icon: "computer") {
                showAddSheet = true
            }
            .padding(.top, 4)
        }
        .padding(6)
        .retroBevel(theme, inset: true, fill: theme.vintage ? Color(hex: 0xDFCCBA) : Color(hex: 0xC6CBD3))
        .sheet(isPresented: $showAddSheet) {
            AddDeviceSheet(app: app, currentSelected: selectedAgent) { newId in
                selectedAgent = newId
                showAddSheet = false
            }
        }
    }
}

struct DevicePickerModal: View {
    @ObservedObject var app: AppCoordinator
    let selectedAgent: Int
    let onSelect: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var choice: Int = 0

    var body: some View {
        let theme = app.theme
        ZStack {
            theme.desktopBg.ignoresSafeArea()
            RetroWindow(title: "기기 선택", icon: "computer", theme: theme, onClose: { dismiss() }) {
                ScrollView {
                    VStack(spacing: 10) {
                        DevicePickerContent(app: app, selectedAgent: $choice)
                        RetroButton(title: "적용", theme: theme, primary: true) {
                            onSelect(choice)
                        }
                    }
                    .padding(12)
                }
            }
            .padding(10)
        }
        .onAppear { choice = selectedAgent }
    }
}

struct AddDeviceSheet: View {
    @ObservedObject var app: AppCoordinator
    let currentSelected: Int
    let onAdded: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var type: DeviceType = .android
    @State private var browser: DeviceBrowserApp = .webview
    @State private var name = ""
    @State private var code = ""
    @State private var os = "14"
    @State private var webView = ""
    @State private var chrome = "159.0.8154.81"
    @State private var samsung = "31.0.0.81"
    @State private var chromium = "148"
    @State private var tablet = false
    @State private var safari = "26.0"
    @State private var rawUA = ""
    @State private var importedFile: DeviceFileData? = nil
    @State private var warning = ""
    @State private var showFileImporter = false

    var body: some View {
        let theme = app.theme
        ZStack {
            theme.desktopBg.ignoresSafeArea()
            RetroWindow(title: "기기 모델 추가", icon: "computer", theme: theme, onClose: { dismiss() }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 5) {
                            ForEach(DeviceType.allCases) { t in
                                RetroButton(title: t.label, theme: theme, selected: type == t, minHeight: 38) {
                                    type = t
                                    warning = ""
                                }
                            }
                        }

                        Text("표시 이름").font(.system(size: 12)).foregroundColor(theme.muted)
                        RetroTextField(
                            placeholder: type == .raw ? "예) 테스트 브라우저" : (type == .iphone ? "예) 내 iPhone" : "예) 내 휴대폰"),
                            text: $name,
                            theme: theme
                        )

                        if type == .android {
                            HStack(spacing: 6) {
                                RetroButton(title: "기기 파일 불러오기", theme: theme, icon: "folder", minHeight: 38) {
                                    showFileImporter = true
                                }
                                RetroButton(title: "JSON 붙여넣기", theme: theme, minHeight: 38) {
                                    pasteJson()
                                }
                            }

                            Text("모델 번호").font(.system(size: 12)).foregroundColor(theme.muted)
                            RetroTextField(placeholder: "예) SM-S928N", text: $code, theme: theme)

                            Text("Android 버전").font(.system(size: 12)).foregroundColor(theme.muted)
                            RetroTextField(placeholder: "예) 16", text: $os, theme: theme)

                            RetroCheckbox(title: "태블릿으로 표시", isOn: $tablet, theme: theme)

                            Text("브라우저").font(.system(size: 12)).foregroundColor(theme.muted)
                            HStack(spacing: 5) {
                                ForEach(DeviceBrowserApp.allCases) { b in
                                    RetroButton(title: b.label, theme: theme, selected: browser == b, minHeight: 38) {
                                        browser = b
                                    }
                                }
                            }

                            if browser == .webview {
                                Text("WebView 버전 (선택)").font(.system(size: 12)).foregroundColor(theme.muted)
                                RetroTextField(placeholder: "비우면 기본 WebView 사용", text: $webView, theme: theme)
                            } else if browser == .chrome {
                                Text("Chrome 버전").font(.system(size: 12)).foregroundColor(theme.muted)
                                RetroTextField(placeholder: "159.0.8154.81", text: $chrome, theme: theme)
                            } else {
                                Text("삼성 인터넷 버전").font(.system(size: 12)).foregroundColor(theme.muted)
                                RetroTextField(placeholder: "31.0.0.81", text: $samsung, theme: theme)
                                Text("삼성 인터넷의 Chromium 주 버전").font(.system(size: 12)).foregroundColor(theme.muted)
                                RetroTextField(placeholder: "148", text: $chromium, theme: theme, keyboard: .numberPad)
                            }
                        } else if type == .iphone {
                            Text("Safari 버전").font(.system(size: 12)).foregroundColor(theme.muted)
                            RetroTextField(placeholder: "예) 26.0", text: $safari, theme: theme)
                        } else {
                            Text("User-Agent 값만 한 줄로 입력하세요.").font(.system(size: 12)).foregroundColor(theme.muted)
                            TextEditor(text: $rawUA)
                                .font(.system(size: 13, design: .monospaced))
                                .autocapitalization(.none)
                                .disableAutocorrection(true)
                                .scrollContentBackground(.hidden)
                                .frame(height: 110)
                                .padding(4)
                                .retroBevel(theme, inset: true, fill: .white)
                            HStack(spacing: 6) {
                                RetroButton(title: "선택값 불러오기", theme: theme, minHeight: 38) {
                                    let fallbackUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_6 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.6 Mobile/15E148 Safari/604.1"
                                    rawUA = app.store.devices.customUserAgent(for: currentSelected) ?? fallbackUA
                                }
                                RetroButton(title: "붙여넣기", theme: theme, minHeight: 38) {
                                    if let clip = UIPasteboard.general.string, !clip.isEmpty {
                                        rawUA = clip
                                    } else {
                                        app.showToast("복사한 텍스트가 없습니다.")
                                    }
                                }
                            }
                        }

                        if !warning.isEmpty {
                            Text(warning)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(theme.red)
                        }

                        HStack(spacing: 8) {
                            RetroButton(title: "취소", theme: theme) { dismiss() }
                            RetroButton(title: "추가하고 선택", theme: theme, primary: true) { saveDevice() }
                        }
                        .padding(.top, 4)
                    }
                    .padding(12)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(10)
        }
        .retroKeyboardToolbar()
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.item]) { res in
            switch res {
            case .success(let url):
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                if let str = try? String(contentsOf: url, encoding: .utf8),
                   let df = try? DeviceFileData.parse(str) {
                    applyDeviceFile(df)
                } else {
                    warning = "32KB 이하의 연희선 기기 정보 JSON 파일인지 확인하세요."
                }
            case .failure:
                break
            }
        }
    }

    private func applyDeviceFile(_ df: DeviceFileData) {
        importedFile = df
        name = df.name.isEmpty ? "\(df.model) · \(df.os)" : df.name
        code = df.model
        os = df.os
        webView = df.webView
        tablet = df.tablet
        if !df.chrome.isEmpty { chrome = df.chrome }
        if !df.samsung.isEmpty { samsung = df.samsung }
        if !df.engine.isEmpty { chromium = df.engine }
        warning = ""
    }

    private func pasteJson() {
        guard let str = UIPasteboard.general.string, !str.isEmpty,
              let df = try? DeviceFileData.parse(str) else {
            warning = "Android 모델과 버전이 있는 기기 정보 JSON을 복사하세요."
            return
        }
        applyDeviceFile(df)
    }

    private func saveDevice() {
        warning = ""
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            switch type {
            case .android:
                let bVer = browser == .chrome ? chrome.trimmingCharacters(in: .whitespaces)
                    : (browser == .samsung ? samsung.trimmingCharacters(in: .whitespaces) : webView.trimmingCharacters(in: .whitespaces))
                let eng = chromium.trimmingCharacters(in: .whitespaces)
                if browser != .webview && !DeviceModels.validBrowserVersion(bVer) {
                    throw ValidationError("브라우저 버전을 159.0.8154.81처럼 숫자 네 부분으로 입력하세요.")
                }
                if browser == .samsung && eng.range(of: #"^[1-9][0-9]{0,3}$"#, options: .regularExpression) == nil {
                    throw ValidationError("Chromium 주 버전을 정수로 입력하세요.")
                }
                let id = try app.store.addDevice(
                    name: trimmedName,
                    value: code.trimmingCharacters(in: .whitespaces),
                    type: .android,
                    os: os.trimmingCharacters(in: .whitespaces),
                    webView: webView.trimmingCharacters(in: .whitespaces),
                    tablet: tablet,
                    deviceFile: importedFile,
                    app: browser,
                    browserVer: bVer,
                    samsungEngine: eng
                )
                onAdded(id)
            case .iphone:
                let id = try app.store.addDevice(
                    name: trimmedName,
                    value: safari.trimmingCharacters(in: .whitespaces),
                    type: .iphone
                )
                onAdded(id)
            case .raw:
                let id = try app.store.addDevice(
                    name: trimmedName,
                    value: rawUA,
                    type: .raw
                )
                onAdded(id)
            }
        } catch {
            warning = error.localizedDescription
        }
    }
}

struct BrowserVersionSheet: View {
    @ObservedObject var store: RailStore
    let model: DeviceModel
    let theme: RailTheme
    let onSaved: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var selectedApp: DeviceBrowserApp = .webview
    @State private var chromeVer = ""
    @State private var samsungVer = ""
    @State private var chromiumVer = ""
    @State private var err = ""

    var body: some View {
        ZStack {
            theme.desktopBg.ignoresSafeArea()
            RetroWindow(title: "브라우저 선택", icon: "computer", theme: theme, onClose: { dismiss() }) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 5) {
                        ForEach(DeviceBrowserApp.allCases) { b in
                            RetroButton(title: b.label, theme: theme, selected: selectedApp == b, minHeight: 40) {
                                selectedApp = b
                                err = ""
                            }
                        }
                    }

                    if selectedApp == .chrome {
                        Text("Chrome 버전").font(.system(size: 12)).foregroundColor(theme.muted)
                        RetroTextField(placeholder: "159.0.8154.81", text: $chromeVer, theme: theme)
                    } else if selectedApp == .samsung {
                        Text("삼성 인터넷 버전").font(.system(size: 12)).foregroundColor(theme.muted)
                        RetroTextField(placeholder: "31.0.0.81", text: $samsungVer, theme: theme)
                        Text("Chromium 주 버전").font(.system(size: 12)).foregroundColor(theme.muted)
                        RetroTextField(placeholder: "148", text: $chromiumVer, theme: theme, keyboard: .numberPad)
                    } else {
                        Text("Android WebView 표기를 사용합니다.")
                            .font(.system(size: 13))
                            .foregroundColor(theme.muted)
                    }

                    if !err.isEmpty {
                        Text(err).font(.system(size: 13, weight: .bold)).foregroundColor(theme.red)
                    }

                    HStack(spacing: 8) {
                        RetroButton(title: "취소", theme: theme) { dismiss() }
                        RetroButton(title: "적용", theme: theme, primary: true) {
                            let c = chromeVer.trimmingCharacters(in: .whitespaces)
                            let s = samsungVer.trimmingCharacters(in: .whitespaces)
                            let e = chromiumVer.trimmingCharacters(in: .whitespaces)
                            if selectedApp == .chrome && !DeviceModels.validBrowserVersion(c) {
                                err = "Chrome 버전을 159.0.8154.81처럼 숫자 네 부분으로 입력하세요."
                                return
                            }
                            if selectedApp == .samsung {
                                if !DeviceModels.validBrowserVersion(s) {
                                    err = "삼성 인터넷 버전을 31.0.0.81처럼 숫자 네 부분으로 입력하세요."
                                    return
                                }
                                if e.range(of: #"^[1-9][0-9]{0,3}$"#, options: .regularExpression) == nil {
                                    err = "Chromium 주 버전을 정수로 입력하세요."
                                    return
                                }
                            }
                            model.app = selectedApp
                            if selectedApp == .chrome { model.chrome = c }
                            if selectedApp == .samsung { model.samsung = s; model.samsungEngine = e }
                            store.saveBrowser(model)
                            onSaved()
                        }
                    }
                }
                .padding(14)
            }
            .frame(maxWidth: 400)
            .padding(12)
        }
        .retroKeyboardToolbar()
        .onAppear {
            selectedApp = model.app
            chromeVer = model.chrome
            samsungVer = model.samsung
            chromiumVer = model.samsungEngine
        }
    }
}
