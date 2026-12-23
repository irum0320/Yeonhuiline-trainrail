import SwiftUI
import UniformTypeIdentifiers

// MARK: - Local Train 5-Step Wizard
struct LocalWizardStepView: View {
    @ObservedObject var app: AppCoordinator
    let step: Int // 0=VPN, 1=Location, 2=Agent, 3=Site

    @State private var draftVpn: Bool = false
    @State private var draftProfile: String = ""
    @State private var draftReal: Bool = false
    @State private var draftJitter: Bool = false
    @State private var draftLat: String = ""
    @State private var draftLon: String = ""
    @State private var draftAgent: Int = 0
    @State private var draftSite: String = ""
    @State private var errorMsg: String = ""

    private var timelineIndex: Int {
        step == 3 ? 4 : step
    }

    private var helpKey: String {
        step == 0 ? "vpn" : (step == 1 ? "location" : "web")
    }

    var body: some View {
        let theme = app.theme
        RetroWindow(
            title: RailStore.modeTitles[1],
            icon: "train_icon",
            theme: theme,
            onHelp: { app.helpTopic = helpKey },
            onClose: { app.goHome() }
        ) {
            ScrollView {
                VStack(spacing: 10) {
                    RailSceneView(
                        mode: 1,
                        vintage: theme.vintage,
                        showLogo: false,
                        departing: false,
                        route: app.localRoute,
                        train: app.store.assignedTrain(mode: 1),
                        consist: nil,
                        kihaImage: app.store.kihaImage,
                        onDiscovery: { app.store.discover($0) }
                    )
                    .aspectRatio(320.0 / 144.0, contentMode: .fit)
                    .retroBevel(theme, inset: true, fill: .black)

                    VStack(alignment: .leading, spacing: 10) {
                        RetroTimeline(activeStep: timelineIndex, theme: theme)

                        TripStepFormBody(
                            app: app,
                            step: step,
                            isLocal: true,
                            draftVpn: $draftVpn,
                            draftProfile: $draftProfile,
                            draftReal: $draftReal,
                            draftJitter: $draftJitter,
                            draftLat: $draftLat,
                            draftLon: $draftLon,
                            draftAgent: $draftAgent,
                            draftSite: $draftSite,
                            errorMsg: $errorMsg,
                            returnPageForVpnEditor: .localForm(step: 0)
                        )

                        if !errorMsg.isEmpty {
                            Text(errorMsg)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(theme.red)
                        }

                        HStack(spacing: 8) {
                            RetroButton(title: step == 0 ? "승강장" : "이전", theme: theme) {
                                if step == 0 { app.goHome() }
                                else if step == 3 { app.page = .verify }
                                else { app.page = .localForm(step: step - 1) }
                            }
                            .frame(width: 96)

                            RetroButton(title: step == 3 ? "출발" : "다음", theme: theme, trailingArrow: true, primary: true) {
                                submitStep()
                            }
                        }
                        .padding(.top, 4)

                        TicketSummaryCard(
                            title: "이번 승차권",
                            trip: previewTrip,
                            editingStep: step,
                            isLocal: true,
                            store: app.store,
                            theme: theme,
                            onSelectStep: { target in
                                if target < step && applyDraftToRide() {
                                    app.page = .localForm(step: target)
                                }
                            }
                        )
                    }
                    .padding(10)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { syncFromRide() }
        .onChange(of: step) { _, _ in syncFromRide() }
    }

    private var previewTrip: Trip {
        var t = app.ride
        if step == 0 {
            t.vpn = draftVpn
            t.profile = draftProfile
        } else if step == 1 {
            t.real = draftReal
            t.jitter = draftJitter
            if let lat = Double(draftLat), let lon = Double(draftLon) {
                t.lat = lat; t.lon = lon
            }
        } else if step == 2 {
            t.agent = draftAgent
        } else if step == 3 {
            let trimmed = draftSite.trimmingCharacters(in: .whitespacesAndNewlines)
            t.site = trimmed.isEmpty ? Trip.testURL : (Trip.https(trimmed).isEmpty ? trimmed : Trip.https(trimmed))
        }
        return t
    }

    private func syncFromRide() {
        errorMsg = ""
        draftVpn = app.ride.vpn
        draftProfile = app.ride.profile.isEmpty ? app.store.vpnCatalog.selected : app.ride.profile
        draftReal = app.ride.real
        draftJitter = app.ride.jitter
        draftLat = String(app.ride.lat)
        draftLon = String(app.ride.lon)
        draftAgent = app.ride.agent
        draftSite = app.ride.site == Trip.testURL ? "" : app.ride.site
    }

    private func applyDraftToRide() -> Bool {
        errorMsg = ""
        switch step {
        case 0:
            if draftVpn && !app.store.vpnCatalog.has(draftProfile) {
                errorMsg = "WireGuard 프로필을 선택하거나 ‘사용 안 함’을 선택하세요."
                return false
            }
            app.ride.vpn = draftVpn
            app.ride.profile = draftProfile
            return true
        case 1:
            if !draftReal {
                do {
                    let (lat, lon) = try Trip.parseCoordinates(latText: draftLat, lonText: draftLon)
                    app.ride.lat = lat
                    app.ride.lon = lon
                } catch {
                    errorMsg = error.localizedDescription
                    return false
                }
            }
            app.ride.real = draftReal
            app.ride.jitter = draftJitter
            return true
        case 2:
            guard app.store.devices.valid(draftAgent) else {
                errorMsg = "표시할 기기를 선택하세요."
                return false
            }
            app.ride.agent = draftAgent
            return true
        case 3:
            let trimmed = draftSite.trimmingCharacters(in: .whitespacesAndNewlines)
            let https = Trip.https(trimmed)
            if !trimmed.isEmpty && https.isEmpty {
                errorMsg = "올바른 HTTPS 주소를 입력하세요."
                return false
            }
            app.ride.site = trimmed.isEmpty ? Trip.testURL : https
            return true
        default:
            return true
        }
    }

    private func submitStep() {
        guard applyDraftToRide() else { return }
        if step == 1 && app.ride.real {
            app.location.requestPermission { allowed in
                if allowed {
                    app.page = .localForm(step: 2)
                } else {
                    app.showToast("실제 위치 권한을 허용하거나 모의 좌표를 선택하세요.")
                }
            }
            return
        }
        if step == 0 { app.page = .localForm(step: 1) }
        else if step == 1 { app.page = .localForm(step: 2) }
        else if step == 2 { app.page = .verify }
        else { app.page = .depart(local: true) }
    }
}

// MARK: - Shared Step Form Body (Used by both Local Wizard and Shop)
struct TripStepFormBody: View {
    @ObservedObject var app: AppCoordinator
    let step: Int
    let isLocal: Bool
    @Binding var draftVpn: Bool
    @Binding var draftProfile: String
    @Binding var draftReal: Bool
    @Binding var draftJitter: Bool
    @Binding var draftLat: String
    @Binding var draftLon: String
    @Binding var draftAgent: Int
    @Binding var draftSite: String
    @Binding var errorMsg: String
    let returnPageForVpnEditor: AppPage

    @State private var showProfilePicker = false
    @State private var showSaveLocSheet = false
    @State private var saveLocCoords: (Double, Double) = (0, 0)
    @State private var showLocListSheet = false
    @State private var showSaveSiteSheet = false
    @State private var showSiteListSheet = false
    @State private var capturingGps = false
    @State private var showBrowserDialog = false

    var body: some View {
        let theme = app.theme
        switch step {
        case 0:
            vpnStep(theme: theme)
        case 1:
            locationStep(theme: theme)
        case 2:
            agentStep(theme: theme)
        default:
            siteStep(theme: theme)
        }
    }

    @ViewBuilder
    private func vpnStep(theme: RailTheme) -> some View {
        let names = app.store.vpnCatalog.names
        let saved = !names.isEmpty

        VStack(alignment: .leading, spacing: 10) {
            RetroSectionHeader(title: "VPN을 사용할까요?", trailing: "WireGuard", theme: theme)
            HStack(spacing: 6) {
                RetroButton(title: "사용 안 함", theme: theme, selected: !draftVpn) {
                    draftVpn = false
                    errorMsg = ""
                }
                RetroButton(title: "사용", theme: theme, selected: draftVpn) {
                    draftVpn = true
                    errorMsg = ""
                }
            }

            if saved {
                Text(isLocal ? "이번 탑승에 사용할 프로필" : "기본 프로필")
                    .font(.system(size: 12))
                    .foregroundColor(theme.muted)
                RetroButton(title: names.contains(draftProfile) ? draftProfile : "프로필 선택", theme: theme) {
                    showProfilePicker = true
                }
            }

            Button {
                app.ride.vpn = draftVpn
                app.ride.profile = draftProfile
                app.openVpnEditor(profile: draftProfile, localSelection: isLocal, returnTo: returnPageForVpnEditor)
            } label: {
                HStack(spacing: 8) {
                    PixelSprite(name: saved ? "conf" : "folder", size: 22)
                    Text("WireGuard 설정")
                        .font(.system(size: 14, weight: .bold))
                        .foregroundColor(theme.ink)
                    Spacer()
                    Text(saved ? "추가 · 편집" : "설정하기")
                        .font(.system(size: 13))
                        .foregroundColor(theme.accent)
                    Text("›").font(.system(size: 18, weight: .bold)).foregroundColor(theme.accent)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 12)
                .retroBevel(theme, inset: true, fill: .white)
            }
            .buttonStyle(.plain)

            Text("사용을 선택하면 서버의 응답을 기다립니다. 사용 안 함으로 출발하면 이 앱이 켠 VPN은 꺼집니다.")
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
        }
        .confirmationDialog("WireGuard 프로필", isPresented: $showProfilePicker, titleVisibility: .visible) {
            ForEach(names, id: \.self) { name in
                Button(name) {
                    draftProfile = name
                    draftVpn = true
                    errorMsg = ""
                }
            }
            Button("취소", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func locationStep(theme: RailTheme) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            RetroSectionHeader(title: "어느 위치를 보낼까요?", trailing: "", theme: theme)
            HStack(spacing: 6) {
                RetroButton(title: "모의 좌표", theme: theme, selected: !draftReal) {
                    draftReal = false
                    errorMsg = ""
                }
                RetroButton(title: "실제 위치", theme: theme, selected: draftReal) {
                    draftReal = true
                    errorMsg = ""
                }
            }

            if draftReal {
                Text("실제 위치를 선택하면 웹뷰의 HTTPS 사이트가 요청할 때 별도 확인 없이 기기 위치를 제공합니다. iOS 위치 권한이 필요합니다.")
                    .font(.system(size: 13))
                    .foregroundColor(theme.muted)

                if app.location.isDenied {
                    RetroButton(title: "iOS 위치 설정 열기", theme: theme, icon: "settings") {
                        app.location.openAppSettings()
                    }
                }

                if !isLocal {
                    RetroButton(title: capturingGps ? "현재 좌표 확인 중…" : "현재 좌표 저장", theme: theme, icon: "pin", disabled: capturingGps) {
                        capturingGps = true
                        app.location.captureOnce { res in
                            capturingGps = false
                            switch res {
                            case .success(let loc):
                                saveLocCoords = (loc.coordinate.latitude, loc.coordinate.longitude)
                                showSaveLocSheet = true
                            case .failure(let err):
                                errorMsg = err.localizedDescription
                            }
                        }
                    }
                    Text("현재 위치를 확인한 뒤 이름을 붙여 모의 좌표의 저장 목록에 추가합니다.")
                        .font(.system(size: 12))
                        .foregroundColor(theme.muted)
                }
            } else {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("위도").font(.system(size: 12)).foregroundColor(theme.muted)
                        RetroTextField(placeholder: "위도", text: $draftLat, theme: theme, keyboard: .numbersAndPunctuation)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("경도").font(.system(size: 12)).foregroundColor(theme.muted)
                        RetroTextField(placeholder: "경도", text: $draftLon, theme: theme, keyboard: .numbersAndPunctuation)
                    }
                }
                RetroCheckbox(title: "좌표 흔들림 · 최대 5 m, 3초 간격", isOn: $draftJitter, theme: theme)
                HStack(spacing: 7) {
                    RetroButton(title: "좌표 저장", theme: theme, icon: "disk") {
                        do {
                            saveLocCoords = try Trip.parseCoordinates(latText: draftLat, lonText: draftLon)
                            showSaveLocSheet = true
                        } catch {
                            errorMsg = error.localizedDescription
                        }
                    }
                    RetroButton(title: "저장 목록", theme: theme, icon: "folder") {
                        if app.store.savedLocations().isEmpty {
                            app.showToast("‘좌표 저장’으로 위치를 먼저 저장하세요.")
                        } else {
                            showLocListSheet = true
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showSaveLocSheet) {
            SaveLocationSheet(lat: saveLocCoords.0, lon: saveLocCoords.1, store: app.store, theme: theme) {
                showSaveLocSheet = false
                app.showToast("좌표를 저장했습니다.")
            }
        }
        .sheet(isPresented: $showLocListSheet) {
            SavedLocationsSheet(store: app.store, theme: theme) { loc in
                draftLat = String(loc.lat)
                draftLon = String(loc.lon)
                errorMsg = ""
                showLocListSheet = false
            }
        }
    }

    @ViewBuilder
    private func agentStep(theme: RailTheme) -> some View {
        let model = app.store.devices.get(draftAgent)
        VStack(alignment: .leading, spacing: 8) {
            RetroSectionHeader(title: "어떤 기기로 표시할까요?", trailing: "", theme: theme)
            DevicePickerContent(app: app, selectedAgent: $draftAgent)
            HStack(spacing: 6) {
                RetroCheckbox(
                    title: "PWA 모드",
                    isOn: Binding(
                        get: { app.store.pwa(for: draftAgent) },
                        set: { app.store.setPwa(for: draftAgent, enabled: $0) }
                    ),
                    theme: theme
                )
                .frame(width: 112)

                RetroButton(
                    title: "브라우저 · \(model.browserName)",
                    theme: theme,
                    disabled: !model.supportsBrowserChoice
                ) {
                    showBrowserDialog = true
                }
            }
        }
        .sheet(isPresented: $showBrowserDialog) {
            BrowserVersionSheet(store: app.store, model: model, theme: theme) {
                showBrowserDialog = false
            }
        }
    }

    @ViewBuilder
    private func siteStep(theme: RailTheme) -> some View {
        let last = app.store.lastUrl
        VStack(alignment: .leading, spacing: 10) {
            RetroSectionHeader(title: "어디로 갈까요?", trailing: "HTTPS", theme: theme)
            RetroTextField(placeholder: "https://", text: $draftSite, theme: theme, keyboard: .URL)

            HStack(spacing: 7) {
                RetroButton(title: "사이트 저장", theme: theme, icon: "disk") {
                    showSaveSiteSheet = true
                }
                RetroButton(title: "저장 목록", theme: theme, icon: "folder") {
                    showSiteListSheet = true
                }
            }

            if isLocal {
                Text("주소를 비워 두면 내장 위치 테스트를 엽니다.")
                    .font(.system(size: 12))
                    .foregroundColor(theme.muted)
                RetroButton(title: "내장 테스트로 변경", theme: theme, icon: "house") {
                    draftSite = ""
                    errorMsg = ""
                }
            } else {
                Text("직행렬차에 탈 때 자동으로 열 HTTPS 사이트입니다. 비워 두면 완행렬차만 이용할 수 있습니다.")
                    .font(.system(size: 12))
                    .foregroundColor(theme.muted)
                RetroButton(title: "주소 지우기", theme: theme) {
                    draftSite = ""
                    errorMsg = ""
                }
            }

            if !last.isEmpty {
                RetroButton(title: "최근 주소 불러오기", theme: theme) {
                    draftSite = last
                    errorMsg = ""
                }
            }
        }
        .sheet(isPresented: $showSaveSiteSheet) {
            SavedSitesSheet(store: app.store, theme: theme, initialUrl: draftSite, startInAddMode: true) { picked in
                draftSite = picked
                errorMsg = ""
                showSaveSiteSheet = false
            }
        }
        .sheet(isPresented: $showSiteListSheet) {
            SavedSitesSheet(store: app.store, theme: theme, initialUrl: draftSite, startInAddMode: false) { picked in
                draftSite = picked
                errorMsg = ""
                showSiteListSheet = false
            }
        }
    }
}

// MARK: - Step 04 Verification View
struct VerificationStepView: View {
    @ObservedObject var app: AppCoordinator
    @ObservedObject var wg: WireGuardManager
    @StateObject private var webCtrl = RailWebController()

    @State private var isWaitingNetwork = false
    @State private var showVerifyWeb = false
    @State private var statusText = "바로 다음 단계로 넘어가도 됩니다."
    @State private var isError = false
    @State private var beganAt: Date = Date()
    @State private var pollTimer: Timer?
    @State private var verifyKey = UUID()

    init(app: AppCoordinator) {
        self.app = app
        self.wg = app.wg
    }

    var body: some View {
        let theme = app.theme
        let model = app.store.devices.get(app.ride.agent)

        Group {
            if showVerifyWeb {
                RetroWindow(
                    title: "완행렬차 · 검증",
                    icon: "train_icon",
                    theme: theme,
                    onHelp: { app.helpTopic = "web" },
                    onClose: { stopTimer(); app.goHome() }
                ) {
                    VStack(spacing: 6) {
                        RailWKWebView(
                            controller: webCtrl,
                            store: app.store,
                            location: app.location,
                            trip: app.ride,
                            proxyConfig: wg.proxyConfiguration,
                            isVerifyMode: true,
                            silentVerify: false,
                            expectedIp: wg.expectedIp,
                            onLastUrl: nil,
                            onNonHttpsBlocked: nil
                        )
                        .id(verifyKey)
                        .retroBevel(theme, inset: true, fill: .white)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        HStack(spacing: 5) {
                            RetroButton(title: "이전", theme: theme) {
                                showVerifyWeb = false
                                app.page = .localForm(step: 2)
                            }
                            RetroButton(title: "다시 검증", theme: theme) {
                                verifyKey = UUID()
                            }
                            RetroButton(title: "다음", theme: theme, trailingArrow: true, primary: true) {
                                app.page = .localForm(step: 3)
                            }
                        }
                    }
                    .padding(4)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .onChange(of: wg.state) { _, newState in
                    if app.ride.vpn && (newState == .off || newState == .failed || newState == .revoked) {
                        showVerifyWeb = false
                        isError = true
                        statusText = "VPN 연결이 끊겨 검증을 종료했습니다."
                    }
                }
            } else {
                RetroWindow(
                    title: "완행렬차",
                    icon: "train_icon",
                    theme: theme,
                    onHelp: { app.helpTopic = "web" },
                    onClose: { stopTimer(); app.goHome() }
                ) {
                    ScrollView {
                        VStack(spacing: 10) {
                            RailSceneView(
                                mode: 1,
                                vintage: theme.vintage,
                                showLogo: false,
                                departing: false,
                                route: app.localRoute,
                                train: app.store.assignedTrain(mode: 1),
                                consist: nil,
                                kihaImage: app.store.kihaImage,
                                onDiscovery: { app.store.discover($0) }
                            )
                            .aspectRatio(320.0 / 144.0, contentMode: .fit)
                            .retroBevel(theme, inset: true, fill: .black)

                            VStack(alignment: .leading, spacing: 10) {
                                RetroTimeline(activeStep: 3, theme: theme)
                                RetroSectionHeader(title: "출발 전 검증", trailing: app.ride.vpn ? "VPN 사용" : "VPN 사용 안 함", theme: theme)

                                Text("\(model.summary) · \(model.browserName)\(app.store.pwa(for: model.id) ? " · PWA" : "")")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(theme.accent)
                                Text(app.ride.real ? "현재 위치 · 기기 위치 권한 사용" : "모의 좌표 · \(app.ride.lat), \(app.ride.lon)")
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.muted)
                                Text("검증 실행 시 선택한 VPN 설정을 적용합니다. ipify에 접속해 외부 IPv4와 IPv6를 확인합니다. 접속 IP와 일반 요청 헤더가 전달되며 위치와 기기 진단 결과는 이 화면에서만 확인합니다.")
                                    .font(.system(size: 12))
                                    .foregroundColor(theme.muted)

                                Text(statusText)
                                    .font(.system(size: 14, weight: isError ? .bold : .regular))
                                    .foregroundColor(isError ? theme.red : theme.accent)

                                RetroButton(title: isWaitingNetwork ? "확인 중…" : "검증 실행", theme: theme, disabled: isWaitingNetwork) {
                                    beginVerification()
                                }

                                HStack(spacing: 8) {
                                    RetroButton(title: "이전", theme: theme) {
                                        stopTimer()
                                        app.page = .localForm(step: 2)
                                    }
                                    .frame(width: 96)
                                    RetroButton(title: "다음", theme: theme, trailingArrow: true, primary: true) {
                                        stopTimer()
                                        app.page = .localForm(step: 3)
                                    }
                                }

                                TicketSummaryCard(title: "검증할 승차권", trip: app.ride, editingStep: -1, isLocal: true, store: app.store, theme: theme)
                            }
                            .padding(10)
                        }
                    }
                }
            }
        }
        .onDisappear { stopTimer() }
    }

    private func beginVerification() {
        if app.ride.real && !app.location.isAuthorized {
            isError = true
            statusText = "위치 권한을 허용한 뒤 다시 시도하세요."
            return
        }
        isError = false
        isWaitingNetwork = true
        beganAt = Date()
        statusText = "네트워크 상태를 확인하고 있습니다…"

        if app.ride.vpn {
            if app.ride.profile.isEmpty { app.ride.profile = app.store.vpnCatalog.selected }
            if !wg.isConfirmed(profile: app.ride.profile) {
                app.requestVpn(profile: app.ride.profile)
            }
        } else {
            wg.stop()
        }

        stopTimer()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            let elapsedMs = Int64(Date().timeIntervalSince(beganAt) * 1000)
            let vpnConfirmed = app.ride.vpn && wg.isConfirmed(profile: app.ride.profile)
            let vpnFailed = app.ride.vpn && (wg.state == .failed || wg.state == .revoked)
            let res = Boarding.check(
                requireIntroDelay: false,
                needsVpn: app.ride.vpn,
                vpnConfirmed: vpnConfirmed,
                vpnStopped: wg.isStopped,
                vpnFailed: vpnFailed,
                elapsedMs: elapsedMs
            )
            switch res {
            case .block:
                stopTimer()
                isWaitingNetwork = false
                isError = true
                statusText = wg.lastError.isEmpty ? "선택한 VPN 상태를 확인할 수 없습니다. 검증을 실행하지 않았습니다." : wg.lastError
            case .open:
                stopTimer()
                isWaitingNetwork = false
                verifyKey = UUID()
                showVerifyWeb = true
            case .wait:
                break
            }
        }
    }

    private func stopTimer() {
        pollTimer?.invalidate()
        pollTimer = nil
    }
}

// MARK: - Departure View (Express & Local)
struct DepartView: View {
    @ObservedObject var app: AppCoordinator
    @ObservedObject var wg: WireGuardManager
    let isLocal: Bool

    @StateObject private var silentWebCtrl = RailWebController()
    @State private var departRoute: RailRoute?
    @State private var beganAt = Date()
    @State private var statusText = "출발 준비 중…"
    @State private var failureMsg: String? = nil
    @State private var showInspectorModal = false
    @State private var inspectorRow: Int = 0
    @State private var runSilentVerify = false
    @State private var checkingVerdict = false
    @State private var verifyStartAt: Date? = nil
    @State private var pollTimer: Timer?

    init(app: AppCoordinator, isLocal: Bool) {
        self.app = app
        self.wg = app.wg
        self.isLocal = isLocal
    }

    var body: some View {
        let theme = app.theme
        let modeIdx = isLocal ? 1 : 0
        let train = app.store.assignedTrain(mode: modeIdx)

        ZStack {
            RetroWindow(
                title: RailStore.modeTitles[modeIdx],
                icon: "train_icon",
                theme: theme,
                onClose: { cancelDeparture() }
            ) {
                ScrollView {
                    VStack(spacing: 10) {
                        RailSceneView(
                            mode: modeIdx,
                            vintage: theme.vintage,
                            showLogo: false,
                            departing: !isLocal,
                            route: departRoute ?? app.localRoute,
                            train: train,
                            consist: nil,
                            kihaImage: app.store.kihaImage,
                            onDiscovery: { app.store.discover($0) }
                        )
                        .aspectRatio(320.0 / 144.0, contentMode: .fit)
                        .retroBevel(theme, inset: true, fill: .black)

                        VStack(alignment: .leading, spacing: 10) {
                            RetroSectionHeader(title: "목적지", trailing: app.ride.vpn ? "VPN 사용" : "VPN 사용 안 함", theme: theme)
                            Text(app.ride.destination)
                                .font(.system(size: 20, weight: .bold))
                                .foregroundColor(theme.ink)
                                .lineLimit(2)

                            Text(failureMsg != nil ? "\(failureMsg!)\n사이트를 열지 않았습니다." : statusText)
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(failureMsg != nil ? theme.red : theme.accent)

                            if failureMsg == nil {
                                ProgressView()
                                    .progressViewStyle(.linear)
                                    .tint(theme.accent)
                            }

                            if failureMsg != nil {
                                RetroButton(title: "다시 시도", theme: theme) {
                                    startDeparture()
                                }
                            }
                            if isLocal && app.ride.vpn {
                                RetroButton(title: "VPN 없이 계속", theme: theme) {
                                    app.ride.vpn = false
                                    startDeparture()
                                }
                            }
                            RetroButton(title: "승강장으로", theme: theme) {
                                cancelDeparture()
                            }

                            TicketSummaryCard(title: "출발 승차권", trip: app.ride, editingStep: -1, isLocal: isLocal, store: app.store, theme: theme)
                        }
                        .padding(10)
                    }
                }
            }

            // Hidden on-screen WebView for Express Silent Verification (outside ScrollView so iOS WebKit never throttles it)
            if runSilentVerify {
                RailWKWebView(
                    controller: silentWebCtrl,
                    store: app.store,
                    location: app.location,
                    trip: app.ride,
                    proxyConfig: wg.proxyConfiguration,
                    isVerifyMode: true,
                    silentVerify: true,
                    expectedIp: wg.expectedIp,
                    onLastUrl: nil,
                    onNonHttpsBlocked: nil
                )
                .frame(width: 2, height: 2)
                .opacity(0.01)
                .allowsHitTesting(false)
            }

            // Express Inspector Failure Dialog ("표 좀 봅시다" / "손님, 표 좀 보여주시겠습니까?")
            if showInspectorModal {
                Color.black.opacity(0.45).ignoresSafeArea()
                RetroWindow(title: "승차권 확인", icon: "train_icon", theme: theme) {
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            if theme.vintage, let face = SpriteCache.shared.crewPortrait(inspectorRow, frame: 13) {
                                Image(uiImage: face)
                                    .interpolation(.none)
                                    .resizable()
                                    .frame(width: 72, height: 72)
                            } else {
                                PixelSprite(name: "notice", size: 38)
                            }
                            Text(theme.vintage ? "손님, 표 좀 보여주시겠습니까?" : "표 좀 봅시다")
                                .font(.system(size: theme.vintage ? 16 : 18, weight: .bold))
                                .foregroundColor(theme.accent)
                                .multilineTextAlignment(.center)
                                .frame(maxWidth: .infinity)
                                .padding(12)
                                .retroBevel(theme, inset: true, fill: .white)
                        }
                        RetroButton(title: "확인", theme: theme) {
                            showInspectorModal = false
                        }
                    }
                    .padding(14)
                }
                .frame(maxWidth: 360)
                .padding(16)
            }
        }
        .onAppear {
            departRoute = isLocal ? app.localRoute : RailRoute(deck: app.store.deck, fast: true, logo: false)
            inspectorRow = train.inspectorRow()
            startDeparture()
        }
        .onDisappear {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }

    private func cancelDeparture() {
        pollTimer?.invalidate()
        pollTimer = nil
        runSilentVerify = false
        checkingVerdict = false
        app.goHome()
    }

    private func fail(_ msg: String) {
        guard failureMsg == nil else { return }
        pollTimer?.invalidate()
        pollTimer = nil
        runSilentVerify = false
        checkingVerdict = false
        failureMsg = msg
        if !isLocal {
            showInspectorModal = true
        }
    }

    private func startDeparture() {
        failureMsg = nil
        runSilentVerify = false
        checkingVerdict = false
        verifyStartAt = nil
        beganAt = Date()
        statusText = "출발 준비 중…"

        if app.ride.real && !app.location.isAuthorized {
            app.location.requestPermission { allowed in
                if allowed {
                    beginNetworkAndTick()
                } else {
                    fail("위치 권한이 없어 출발하지 못했습니다.")
                }
            }
        } else {
            beginNetworkAndTick()
        }
    }

    private func beginNetworkAndTick() {
        beganAt = Date()
        if app.ride.vpn {
            if app.ride.profile.isEmpty { app.ride.profile = app.store.vpnCatalog.selected }
            if !wg.isConfirmed(profile: app.ride.profile) {
                app.requestVpn(profile: app.ride.profile)
            }
        } else {
            wg.stop()
        }

        pollTimer?.invalidate()
        pollTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
            tickDeparture()
        }
    }

    private func tickDeparture() {
        guard failureMsg == nil else { return }
        let elapsedMs = Int64(Date().timeIntervalSince(beganAt) * 1000)
        let vpnConfirmed = app.ride.vpn && wg.isConfirmed(profile: app.ride.profile)
        let vpnFailed = app.ride.vpn && (wg.state == .failed || wg.state == .revoked)

        if runSilentVerify {
            if (app.ride.vpn && !vpnConfirmed) || (!app.ride.vpn && !wg.isStopped) {
                fail("검증 중 VPN 연결 상태가 바뀌었습니다.")
                return
            }
            if let vStart = verifyStartAt, Date().timeIntervalSince(vStart) >= 16.0 {
                fail("검증 응답 시간이 지났습니다.")
                return
            }
            guard !checkingVerdict else { return }
            checkingVerdict = true
            silentWebCtrl.readVerifyVerdict { verdict in
                checkingVerdict = false
                guard runSilentVerify, failureMsg == nil else { return }
                guard let verdict else { return }
                if verdict.isEmpty {
                    pollTimer?.invalidate()
                    pollTimer = nil
                    runSilentVerify = false
                    if !app.openBrowser(trip: app.ride) {
                        fail("검증 후 네트워크 상태가 바뀌었습니다.")
                    }
                } else {
                    fail(verdict)
                }
            }
            return
        }

        let res = Boarding.check(
            requireIntroDelay: !isLocal,
            needsVpn: app.ride.vpn,
            vpnConfirmed: vpnConfirmed,
            vpnStopped: wg.isStopped,
            vpnFailed: vpnFailed,
            elapsedMs: elapsedMs
        )
        switch res {
        case .block:
            fail(vpnFailed ? (wg.lastError.isEmpty ? "VPN을 시작하지 못했습니다." : wg.lastError) : "VPN 확인 시간이 지났습니다.")
        case .wait:
            if app.ride.vpn && !vpnConfirmed {
                statusText = "VPN 연결 확인 중…  \(elapsedMs / 1000)초"
            } else if !app.ride.vpn && !wg.isStopped {
                statusText = "VPN 종료 중…"
            } else {
                statusText = isLocal ? "완행렬차가 출발합니다." : "직행렬차가 출발합니다."
            }
        case .open:
            if app.ride.real && !app.location.isAuthorized {
                fail("위치 권한이 필요합니다.")
                return
            }
            if isLocal {
                pollTimer?.invalidate()
                pollTimer = nil
                if !app.openBrowser(trip: app.ride) {
                    fail("네트워크 상태가 바뀌었습니다.")
                }
            } else {
                statusText = "승차권 확인 중…"
                verifyStartAt = Date()
                runSilentVerify = true
            }
        }
    }
}

// MARK: - Saved Locations & Sites Sheets
struct SaveLocationSheet: View {
    let lat: Double
    let lon: Double
    let store: RailStore
    let theme: RailTheme
    let onDone: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var err = ""

    var body: some View {
        ZStack {
            theme.desktopBg.ignoresSafeArea()
            RetroWindow(title: "좌표 저장", icon: "pin", theme: theme, onClose: { dismiss() }) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("위도 \(lat)  ·  경도 \(lon)")
                        .font(.system(size: 13))
                        .foregroundColor(theme.muted)
                    RetroTextField(placeholder: "예) 서울역", text: $name, theme: theme)
                    if !err.isEmpty {
                        Text(err).font(.system(size: 12, weight: .bold)).foregroundColor(theme.red)
                    }
                    RetroButton(title: "저장", theme: theme, icon: "disk", primary: true) {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { err = "이름을 입력하세요."; return }
                        var list = store.savedLocations()
                        list.append(SavedLocation(name: trimmed, lat: lat, lon: lon))
                        store.saveLocations(list)
                        onDone()
                    }
                }
                .padding(14)
            }
            .frame(maxWidth: 380)
            .padding(14)
        }
        .retroKeyboardToolbar()
    }
}

struct SavedLocationsSheet: View {
    @ObservedObject var store: RailStore
    let theme: RailTheme
    let onPick: (SavedLocation) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let items = store.savedLocations()
        ZStack {
            theme.desktopBg.ignoresSafeArea()
            RetroWindow(title: "저장한 좌표", icon: "folder", theme: theme, onClose: { dismiss() }) {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(Array(items.enumerated()), id: \.offset) { idx, loc in
                            HStack(spacing: 6) {
                                RetroButton(title: "\(loc.name)\n\(loc.lat), \(loc.lon)", theme: theme) {
                                    onPick(loc)
                                }
                                RetroButton(title: "삭제", theme: theme, destructive: true) {
                                    var updated = items
                                    updated.remove(at: idx)
                                    store.saveLocations(updated)
                                    if updated.isEmpty { dismiss() }
                                }
                                .frame(width: 68)
                            }
                        }
                    }
                    .padding(12)
                }
            }
            .padding(12)
        }
    }
}

struct SavedSitesSheet: View {
    @ObservedObject var store: RailStore
    let theme: RailTheme
    let initialUrl: String
    let startInAddMode: Bool
    let onPick: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var editingIndex: Int? = nil // -1 = add new, >=0 = edit existing, nil = list
    @State private var nameText = ""
    @State private var urlText = ""
    @State private var err = ""

    var body: some View {
        let catalog = store.savedSitesCatalog()
        ZStack {
            theme.desktopBg.ignoresSafeArea()
            RetroWindow(title: "저장한 사이트", icon: "globe", theme: theme, onClose: { dismiss() }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        if let idx = editingIndex {
                            Text(idx < 0 ? "사이트 추가" : "사이트 편집")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(theme.accent)
                            Text("사이트 이름").font(.system(size: 12)).foregroundColor(theme.muted)
                            RetroTextField(placeholder: "예) 연희역", text: $nameText, theme: theme)
                            Text("접속 주소 · HTTPS").font(.system(size: 12)).foregroundColor(theme.muted)
                            RetroTextField(placeholder: "https://", text: $urlText, theme: theme, keyboard: .URL)
                            if !err.isEmpty {
                                Text(err).font(.system(size: 13, weight: .bold)).foregroundColor(theme.red)
                            }
                            HStack(spacing: 8) {
                                RetroButton(title: "취소", theme: theme) {
                                    if startInAddMode { dismiss() } else { editingIndex = nil }
                                }
                                RetroButton(title: "저장", theme: theme, icon: "disk", primary: true) {
                                    var cat = store.savedSitesCatalog()
                                    do {
                                        try cat.put(index: idx, name: nameText, url: urlText)
                                        store.saveSitesCatalog(cat)
                                        let saved = cat.sites[idx < 0 ? cat.sites.count - 1 : idx]
                                        if startInAddMode {
                                            onPick(saved.url)
                                        } else {
                                            editingIndex = nil
                                        }
                                    } catch {
                                        err = error.localizedDescription
                                    }
                                }
                            }
                            if idx >= 0 {
                                RetroButton(title: "목록에서 삭제", theme: theme, destructive: true) {
                                    var cat = store.savedSitesCatalog()
                                    if idx < cat.sites.count {
                                        cat.sites.remove(at: idx)
                                        store.saveSitesCatalog(cat)
                                    }
                                    editingIndex = nil
                                }
                            }
                        } else {
                            HStack {
                                Text("사이트 목록 · \(catalog.sites.count) / 100")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(theme.accent)
                                Spacer()
                                if catalog.sites.count < SavedSitesCatalog.limit {
                                    RetroButton(title: "추가", theme: theme, minHeight: 36) {
                                        nameText = ""; urlText = ""; err = ""
                                        editingIndex = -1
                                    }
                                    .frame(width: 72)
                                }
                            }
                            if catalog.sites.isEmpty {
                                Text("자주 가는 사이트에 이름을 붙여 저장하면 정비와 완행렬차에서 불러올 수 있습니다.")
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.muted)
                            } else {
                                Text("사이트를 누르면 접속할 주소에 입력됩니다.")
                                    .font(.system(size: 12))
                                    .foregroundColor(theme.muted)
                                VStack(spacing: 0) {
                                    let activeIdx = catalog.find(url: initialUrl)
                                    ForEach(Array(catalog.sites.enumerated()), id: \.offset) { idx, site in
                                        if idx > 0 { Divider() }
                                        HStack(spacing: 6) {
                                            Button {
                                                onPick(site.url)
                                            } label: {
                                                VStack(alignment: .leading, spacing: 2) {
                                                    Text(site.name)
                                                        .font(.system(size: 15, weight: .bold))
                                                        .foregroundColor(theme.accent)
                                                        .lineLimit(1)
                                                    Text(site.hostDisplay)
                                                        .font(.system(size: 12))
                                                        .foregroundColor(theme.muted)
                                                        .lineLimit(1)
                                                }
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                                .padding(.vertical, 8)
                                                .padding(.horizontal, 8)
                                            }
                                            .buttonStyle(.plain)

                                            RetroButton(title: "편집", theme: theme, minHeight: 36) {
                                                nameText = site.name
                                                urlText = site.url
                                                err = ""
                                                editingIndex = idx
                                            }
                                            .frame(width: 64)
                                            .padding(.trailing, 4)
                                        }
                                        .background(idx == activeIdx ? theme.highlightRow : Color.white)
                                    }
                                }
                                .retroBevel(theme, inset: true, fill: .white)
                            }
                            RetroButton(title: "닫기", theme: theme) { dismiss() }
                        }
                    }
                    .padding(12)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(12)
        }
        .retroKeyboardToolbar()
        .onAppear {
            if startInAddMode {
                let cat = store.savedSitesCatalog()
                if let existing = cat.find(url: initialUrl) {
                    editingIndex = existing
                    nameText = cat.sites[existing].name
                    urlText = cat.sites[existing].url
                } else {
                    editingIndex = -1
                    nameText = ""
                    urlText = initialUrl
                }
            }
        }
    }
}
