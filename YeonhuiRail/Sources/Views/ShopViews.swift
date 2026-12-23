import SwiftUI
import UniformTypeIdentifiers

// MARK: - Maintenance / Shop Screen
struct ShopView: View {
    @ObservedObject var app: AppCoordinator
    @ObservedObject var store: RailStore
    let editStep: Int?

    @State private var draftVpn: Bool = false
    @State private var draftProfile: String = ""
    @State private var draftReal: Bool = false
    @State private var draftJitter: Bool = false
    @State private var draftLat: String = ""
    @State private var draftLon: String = ""
    @State private var draftAgent: Int = 0
    @State private var draftSite: String = ""
    @State private var errorMsg: String = ""

    init(app: AppCoordinator, editStep: Int?) {
        self.app = app
        self.store = app.store
        self.editStep = editStep
    }

    private var helpKey: String {
        guard let step = editStep else { return "start" }
        return step == 0 ? "vpn" : (step == 1 ? "location" : "web")
    }

    var body: some View {
        let theme = app.theme
        let customDeviceCount = store.devices.items.filter { $0.id >= DeviceModels.firstCustom }.count

        RetroWindow(
            title: RailStore.modeTitles[2],
            icon: "train_icon",
            theme: theme,
            onHelp: { app.helpTopic = helpKey },
            onClose: {
                if editStep != nil { app.page = .shop(editStep: nil) }
                else { app.goHome() }
            }
        ) {
            ScrollView {
                VStack(spacing: 10) {
                    RailSceneView(
                        mode: 2,
                        vintage: theme.vintage,
                        showLogo: false,
                        departing: false,
                        route: nil,
                        train: store.assignedTrain(mode: 2),
                        consist: nil,
                        kihaImage: store.kihaImage
                    )
                    .aspectRatio(320.0 / 144.0, contentMode: .fit)
                    .retroBevel(theme, inset: true, fill: .black)

                    VStack(alignment: .leading, spacing: 10) {
                        if let step = editStep {
                            TripStepFormBody(
                                app: app,
                                step: step,
                                isLocal: false,
                                draftVpn: $draftVpn,
                                draftProfile: $draftProfile,
                                draftReal: $draftReal,
                                draftJitter: $draftJitter,
                                draftLat: $draftLat,
                                draftLon: $draftLon,
                                draftAgent: $draftAgent,
                                draftSite: $draftSite,
                                errorMsg: $errorMsg,
                                returnPageForVpnEditor: .shop(editStep: 0)
                            )

                            if !errorMsg.isEmpty {
                                Text(errorMsg)
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(theme.red)
                            }

                            HStack(spacing: 8) {
                                RetroButton(title: "취소", theme: theme) {
                                    app.page = .shop(editStep: nil)
                                }
                                .frame(width: 96)
                                RetroButton(title: "적용", theme: theme, trailingArrow: true, primary: true) {
                                    if applyEditStep(step) {
                                        app.page = .shop(editStep: nil)
                                    }
                                }
                            }
                        } else {
                            // Main Shop Menu
                            TicketSummaryCard(
                                title: "탑승 기본값",
                                trip: app.ride,
                                editingStep: -1,
                                isLocal: false,
                                store: store,
                                theme: theme,
                                onSelectStep: { step in
                                    syncDrafts()
                                    app.page = .shop(editStep: step)
                                }
                            )

                            RetroCheckbox(
                                title: "앱 시작 시 바로 직행렬차 탑승",
                                isOn: $app.autoExpressDraft,
                                theme: theme
                            )

                            RetroButton(title: "기본값 저장", theme: theme, icon: "disk", primary: true) {
                                saveShopDefaults()
                            }

                            RetroRule()

                            // Theme Switcher
                            RetroSectionHeader(
                                title: "테마",
                                trailing: store.themeLocked ? "5덕 자격시험 필요" : RailStore.themeTitles[theme.vintage ? 1 : 0],
                                theme: theme
                            )
                            HStack(spacing: 6) {
                                RetroButton(title: "5덕", theme: theme, selected: !theme.vintage) {
                                    if theme.vintage {
                                        if store.themeLocked {
                                            app.page = .quiz
                                        } else {
                                            store.setVintage(false)
                                        }
                                    }
                                }
                                RetroButton(title: "25덕", theme: theme, selected: theme.vintage) {
                                    if !theme.vintage {
                                        store.setVintage(true)
                                    }
                                }
                            }

                            RetroRule()

                            // Customization & Backup Actions
                            RetroSectionHeader(title: "차량 · 아이콘 · 백업", trailing: "", theme: theme)

                            if store.allStationsDiscovered {
                                RetroButton(title: "메뉴별 렬차 배정", theme: theme, icon: "train_icon") {
                                    app.page = .dispatch
                                }
                            }

                            RetroButton(title: "앱 아이콘", theme: theme, icon: store.currentHomeIcon.previewSpriteName) {
                                app.page = .icons
                            }

                            RetroButton(title: "백업 · 복원 (.yhr)", theme: theme, icon: "folder") {
                                app.showBackupSheet = true
                            }

                            // Storage Summary
                            VStack(alignment: .leading, spacing: 4) {
                                Text("저장 현황")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(theme.accent)
                                HStack {
                                    Text("VPN 프로필 \(store.vpnCatalog.names.count)개 · 좌표 \(store.savedLocations().count)곳")
                                    Spacer()
                                }
                                HStack {
                                    Text("추가한 기기 \(customDeviceCount)개 · 사이트 \(store.savedSitesCatalog().sites.count)곳")
                                    Spacer()
                                }
                            }
                            .font(.system(size: 12))
                            .foregroundColor(theme.ink)
                            .padding(8)
                            .retroBevel(theme, inset: true, fill: .white)

                            FleetBoardCard(store: store, theme: theme)

                            RetroButton(title: "승강장으로", theme: theme) {
                                app.goHome()
                            }
                        }
                    }
                    .padding(10)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear { syncDrafts() }
        .onChange(of: editStep) { _, _ in syncDrafts() }
    }

    private func syncDrafts() {
        errorMsg = ""
        draftVpn = app.ride.vpn
        draftProfile = app.ride.profile.isEmpty ? store.vpnCatalog.selected : app.ride.profile
        draftReal = app.ride.real
        draftJitter = app.ride.jitter
        draftLat = String(app.ride.lat)
        draftLon = String(app.ride.lon)
        draftAgent = app.ride.agent
        draftSite = app.ride.site == Trip.testURL ? "" : app.ride.site
    }

    private func applyEditStep(_ step: Int) -> Bool {
        errorMsg = ""
        switch step {
        case 0:
            if draftVpn && !store.vpnCatalog.has(draftProfile) {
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
                    app.ride.lat = lat; app.ride.lon = lon
                } catch {
                    errorMsg = error.localizedDescription
                    return false
                }
            }
            app.ride.real = draftReal
            app.ride.jitter = draftJitter
            return true
        case 2:
            app.ride.agent = draftAgent
            return true
        case 3:
            let trimmed = draftSite.trimmingCharacters(in: .whitespacesAndNewlines)
            let https = Trip.https(trimmed)
            if !trimmed.isEmpty && https.isEmpty {
                errorMsg = "올바른 HTTPS 주소를 입력하세요."
                return false
            }
            app.ride.site = https
            return true
        default:
            return true
        }
    }

    private func saveShopDefaults() {
        let validProf = store.vpnCatalog.has(app.ride.profile)
        let miss = app.ride.missing(saved: true, validProfile: validProf, devices: store.devices)
        if (app.ride.vpn && !validProf) || (!miss.isEmpty && (app.autoExpressDraft || !app.ride.site.isEmpty)) {
            app.showAlert(title: "기본값 확인", message: miss)
            return
        }
        store.saveDefaults(trip: app.ride, autoExpress: app.autoExpressDraft)
        app.showToast("탑승 기본값을 저장했습니다.")
        app.goHome()
    }
}

// MARK: - 5덕 Certification Quiz (ThemeExam.java)
struct ThemeExamView: View {
    @ObservedObject var app: AppCoordinator
    @State private var round: QuizRound?
    @State private var questionStep: Int = 0
    @State private var wrongQuestion: QuizQuestion?
    @State private var wrongAnswer: String = ""
    @State private var passedExam = false

    var body: some View {
        let theme = app.theme
        RetroWindow(
            title: "철도 5덕 자격시험",
            icon: "ticket",
            theme: theme,
            onClose: { app.page = .shop(editStep: nil) }
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if passedExam {
                        HStack(spacing: 10) {
                            PixelSprite(name: "ticket", size: 36)
                            Text("철도 5덕으로 인정합니다!")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(theme.accent)
                        }
                        Text("세 문제 모두 정답입니다. 5덕 테마를 적용했습니다.")
                            .font(.system(size: 15))
                            .foregroundColor(theme.ink)
                        Text("이제 정비에서 시험 없이 두 테마를 자유롭게 바꿀 수 있습니다.")
                            .font(.system(size: 13))
                            .foregroundColor(theme.muted)
                        RetroButton(title: "정비로", theme: theme, trailingArrow: true, primary: true) {
                            app.page = .shop(editStep: nil)
                        }
                    } else if let wq = wrongQuestion, let r = round {
                        HStack(spacing: 10) {
                            PixelSprite(name: "notice", size: 36)
                            Text("아직은 25덕이십니다.")
                                .font(.system(size: 18, weight: .bold))
                                .foregroundColor(theme.red)
                        }
                        Text("\(r.score + 1)번 문제에서 틀렸습니다. 새 문제로 처음부터 다시 도전하세요.")
                            .font(.system(size: 14))
                            .foregroundColor(theme.ink)
                        RetroRule()
                        Text(wq.prompt)
                            .font(.system(size: 15, weight: .bold))
                            .foregroundColor(theme.ink)
                        Text("선택한 답  \(wrongAnswer)")
                            .font(.system(size: 13))
                            .foregroundColor(theme.muted)
                        Text("정답  \(wq.correct)")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(theme.green)
                        Text(wq.explanation)
                            .font(.system(size: 14))
                            .foregroundColor(theme.ink)
                        HStack(spacing: 8) {
                            RetroButton(title: "정비로", theme: theme) {
                                app.page = .shop(editStep: nil)
                            }
                            .frame(width: 96)
                            RetroButton(title: "다시 도전", theme: theme, trailingArrow: true, primary: true) {
                                startNewRound()
                            }
                        }
                    } else if let r = round, let q = r.current {
                        VStack(alignment: .leading, spacing: 12) {
                            RetroSectionHeader(title: q.topic, trailing: "\(r.score + 1) / 3", theme: theme)
                            HStack(spacing: 4) {
                                ForEach(0..<3, id: \.self) { i in
                                    Rectangle()
                                        .fill(i < r.score ? theme.green : (i == r.score ? theme.accent : Color(hex: 0xB1B3BA)))
                                        .frame(height: 6)
                                }
                            }
                            Text(q.prompt)
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(theme.ink)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .retroBevel(theme, inset: true, fill: Color(hex: 0xFFFCF0))

                            ForEach(Array(r.options.enumerated()), id: \.offset) { idx, opt in
                                let letter = String(UnicodeScalar(65 + idx)!)
                                HStack(spacing: 6) {
                                    Text(letter)
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundColor(theme.accent)
                                        .frame(width: 24)
                                    RetroButton(title: opt, theme: theme, minHeight: 48) {
                                        if r.answer(question: q, choice: opt) {
                                            if r.failed {
                                                wrongQuestion = q
                                                wrongAnswer = opt
                                            } else if r.passed {
                                                app.store.certify(round: r)
                                                passedExam = true
                                            } else {
                                                questionStep += 1
                                            }
                                        }
                                    }
                                }
                            }

                            RetroRule()
                            Text(r.score == 0
                                 ? "세 문제를 연속으로 맞히면 5덕으로 바꿀 수 있습니다. 한 문제라도 틀리면 처음부터 다시 도전하세요."
                                 : "정답입니다! \(r.score)문제 연속 정답 · 남은 문제 \(3 - r.score)개")
                                .font(.system(size: 12))
                                .foregroundColor(theme.muted)

                            RetroButton(title: "정비로", theme: theme) {
                                app.page = .shop(editStep: nil)
                            }
                        }
                        .id(questionStep)
                    }
                }
                .padding(12)
            }
        }
        .onAppear { startNewRound() }
    }

    private func startNewRound() {
        wrongQuestion = nil
        wrongAnswer = ""
        passedExam = false
        questionStep = 0
        round = app.store.quizBank.draw()
    }
}

// MARK: - Dispatch Trains Screen
struct DispatchView: View {
    @ObservedObject var app: AppCoordinator
    @ObservedObject var store: RailStore
    @State private var previewMode: Int = 0

    init(app: AppCoordinator) {
        self.app = app
        self.store = app.store
    }

    var body: some View {
        let theme = app.theme
        let fleet = ReplayTrain.fleet(vintage: theme.vintage)

        RetroWindow(
            title: "정비 · 메뉴별 렬차",
            icon: "train_icon",
            theme: theme,
            onClose: { app.page = .shop(editStep: nil) }
        ) {
            ScrollView {
                VStack(spacing: 10) {
                    RailSceneView(
                        mode: 1,
                        vintage: theme.vintage,
                        showLogo: false,
                        departing: false,
                        route: nil,
                        train: store.assignedTrain(mode: previewMode),
                        consist: nil,
                        kihaImage: store.kihaImage
                    )
                    .aspectRatio(320.0 / 144.0, contentMode: .fit)
                    .retroBevel(theme, inset: true, fill: .black)

                    VStack(alignment: .leading, spacing: 10) {
                        RetroSectionHeader(
                            title: "\(RailStore.themeTitles[theme.vintage ? 1 : 0]) 배정",
                            trailing: "선택 즉시 저장",
                            theme: theme
                        )

                        ForEach(0..<3, id: \.self) { m in
                            Text(RailStore.modeTitles[m])
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(theme.accent)
                            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                                ForEach(fleet) { train in
                                    let isSel = !store.randomAssignment(mode: m) && store.assignedTrain(mode: m) == train
                                    RetroButton(title: train.label, theme: theme, selected: isSel, minHeight: 40) {
                                        store.assignTrain(mode: m, train: train)
                                        previewMode = m
                                    }
                                }
                                if !theme.vintage {
                                    RetroButton(title: "KTX 랜덤", theme: theme, selected: store.randomAssignment(mode: m), minHeight: 40) {
                                        store.assignRandomKtx(mode: m)
                                        previewMode = m
                                    }
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            RetroButton(title: "기본 배정", theme: theme) {
                                store.resetTrains()
                                previewMode = 0
                            }
                            RetroButton(title: "정비로", theme: theme, trailingArrow: true, primary: true) {
                                app.page = .shop(editStep: nil)
                            }
                        }
                    }
                    .padding(10)
                }
            }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

// MARK: - App Icon Picker (14 Native iOS Alternate Icons!)
struct IconPickerView: View {
    @ObservedObject var app: AppCoordinator
    @ObservedObject var store: RailStore

    @State private var followTheme: Bool = true
    @State private var selectedTab: HomeIconGroup = .day
    @State private var manualChoice: HomeIcon = .ktx

    init(app: AppCoordinator) {
        self.app = app
        self.store = app.store
    }

    private var activeIcon: HomeIcon {
        followTheme ? HomeIcon.automatic(vintage: store.vintage) : manualChoice
    }

    var body: some View {
        let theme = app.theme
        let unlocked = store.allStationsDiscovered

        RetroWindow(
            title: "정비 · 앱 아이콘",
            icon: "train_icon",
            theme: theme,
            onClose: { app.page = .shop(editStep: nil) }
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    RetroSectionHeader(
                        title: "홈 화면 미리보기",
                        trailing: "현재 테마 · \(RailStore.themeTitles[theme.vintage ? 1 : 0])",
                        theme: theme
                    )

                    HStack(spacing: 13) {
                        PixelSprite(name: activeIcon.previewSpriteName, size: 68)
                            .clipShape(RoundedRectangle(cornerRadius: 15))
                        VStack(alignment: .leading, spacing: 4) {
                            Text("연희선 철도")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(.white)
                            Text("\(activeIcon.displayName)\n\(followTheme ? "테마 자동 설정" : "직접 선택") · \(activeIcon.isPortrait ? "승무원" : activeIcon.group.title)")
                                .font(.system(size: 13))
                                .foregroundColor(Color(hex: 0xF5EBDF))
                        }
                        Spacer()
                    }
                    .padding(12)
                    .retroBevel(theme, inset: true, fill: theme.vintage ? Color(hex: 0x55334D) : Color(hex: 0x006C71))

                    RetroCheckbox(
                        title: "테마에 따라 기본 아이콘 사용",
                        isOn: $followTheme,
                        theme: theme,
                        disabled: !unlocked
                    )

                    if unlocked {
                        Text("체크를 풀고 원하는 그림을 고르세요. 적용한 그림은 테마를 바꿔도 유지됩니다.")
                            .font(.system(size: 12))
                            .foregroundColor(theme.muted)
                    } else {
                        Text("모든 역을 직접 발견하면 아이콘을 고를 수 있습니다.")
                            .font(.system(size: 12))
                            .foregroundColor(theme.muted)
                        RetroSectionHeader(title: "발견한 역", trailing: "\(store.discoveredCount) / \(store.deck.count)역", theme: theme)
                        ProgressView(value: Double(store.discoveredCount), total: Double(max(1, store.deck.count)))
                            .tint(theme.accent)
                    }

                    HStack(spacing: 4) {
                        ForEach(HomeIconGroup.allCases) { grp in
                            let active = (followTheme ? activeIcon.group : selectedTab) == grp
                            RetroButton(title: grp.title, theme: theme, selected: active, minHeight: 38, disabled: followTheme) {
                                selectedTab = grp
                            }
                        }
                    }

                    let visibleTab = followTheme ? activeIcon.group : selectedTab
                    let icons = HomeIcon.allCases.filter { $0.group == visibleTab }
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                        ForEach(icons) { icon in
                            let isSel = (activeIcon == icon)
                            Button {
                                if !followTheme { manualChoice = icon }
                            } label: {
                                PixelSprite(name: icon.previewSpriteName, size: 54)
                                    .clipShape(RoundedRectangle(cornerRadius: 11))
                                    .padding(6)
                                    .frame(maxWidth: .infinity)
                                    .retroBevel(theme, inset: isSel, fill: isSel ? (followTheme ? theme.muted : theme.accent) : theme.paper)
                            }
                            .buttonStyle(.plain)
                            .disabled(followTheme)
                            .opacity((followTheme && !isSel) ? 0.65 : 1.0)
                        }
                    }
                    .padding(8)
                    .retroBevel(theme, inset: true, fill: .white)

                    HStack(spacing: 8) {
                        RetroButton(title: "취소", theme: theme) {
                            app.page = .shop(editStep: nil)
                        }
                        .frame(width: 96)
                        RetroButton(title: "적용", theme: theme, trailingArrow: true, primary: true) {
                            if followTheme || unlocked {
                                store.setHomeIcon(followTheme: followTheme, manualChoice: manualChoice) { ok in
                                    if !ok {
                                        app.showToast("설정은 저장했으나 iOS에서 아이콘 변경이 지원되지 않습니다.")
                                    }
                                }
                                app.page = .shop(editStep: nil)
                            }
                        }
                    }
                }
                .padding(12)
            }
        }
        .onAppear {
            followTheme = store.automaticHomeIcon
            manualChoice = store.savedHomeIcon ?? HomeIcon.automatic(vintage: store.vintage)
            selectedTab = manualChoice.group
        }
    }
}

// MARK: - Encrypted .yhr Backup & Restore Sheet (Cross-Compatible with Android!)
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.data] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        self.data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupSheetView: View {
    @ObservedObject var app: AppCoordinator
    @Environment(\.dismiss) private var dismiss

    @State private var mode: Int = 0 // 0 = menu, 1 = export password, 2 = import password, 3 = confirm restore
    @State private var pass1 = ""
    @State private var pass2 = ""
    @State private var err = ""
    @State private var busy = false

    @State private var exportDoc: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false
    @State private var importedRaw: Data?
    @State private var decodedPayload: BackupPayload?

    var body: some View {
        let theme = app.theme
        ZStack {
            theme.desktopBg.ignoresSafeArea()
            RetroWindow(title: "백업 · 복원", icon: "folder", theme: theme, onClose: { dismiss() }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if mode == 0 {
                            Text("Android 연희선 철도와 호환되는 암호화 백업(.yhr)을 저장하거나 불러옵니다. WireGuard 프로필, 발견한 역, 기기 목록, 좌표, 사이트가 모두 포함됩니다.")
                                .font(.system(size: 13))
                                .foregroundColor(theme.muted)

                            RetroButton(title: "백업 파일 저장 (.yhr)", theme: theme, icon: "disk", primary: true) {
                                pass1 = ""; pass2 = ""; err = ""
                                mode = 1
                            }

                            RetroButton(title: "백업에서 불러오기", theme: theme, icon: "folder") {
                                err = ""
                                showImporter = true
                            }
                        } else if mode == 1 {
                            Text("백업 파일을 암호화할 비밀번호를 입력하세요 (8자 이상).")
                                .font(.system(size: 13))
                                .foregroundColor(theme.muted)
                            RetroTextField(placeholder: "백업 암호 (8~256자)", text: $pass1, theme: theme, secure: true)
                            RetroTextField(placeholder: "암호 확인", text: $pass2, theme: theme, secure: true)
                            if !err.isEmpty {
                                Text(err).font(.system(size: 13, weight: .bold)).foregroundColor(theme.red)
                            }
                            HStack(spacing: 8) {
                                RetroButton(title: "취소", theme: theme) { mode = 0 }
                                RetroButton(title: busy ? "암호화 중…" : "저장", theme: theme, primary: true, disabled: busy) {
                                    startExport()
                                }
                            }
                        } else if mode == 2 {
                            Text("백업 파일의 암호를 입력하세요.")
                                .font(.system(size: 13))
                                .foregroundColor(theme.muted)
                            RetroTextField(placeholder: "백업 암호", text: $pass1, theme: theme, secure: true)
                            if !err.isEmpty {
                                Text(err).font(.system(size: 13, weight: .bold)).foregroundColor(theme.red)
                            }
                            HStack(spacing: 8) {
                                RetroButton(title: "취소", theme: theme) { mode = 0 }
                                RetroButton(title: busy ? "확인 중…" : "열기", theme: theme, primary: true, disabled: busy) {
                                    unlockImport()
                                }
                            }
                        } else if mode == 3, let payload = decodedPayload {
                            Text("이 백업을 복원할까요?")
                                .font(.system(size: 16, weight: .bold))
                                .foregroundColor(theme.accent)
                            Text(formatDate(payload.createdAtMs))
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(theme.ink)
                            Text(payload.summaryText)
                                .font(.system(size: 13))
                                .foregroundColor(theme.ink)
                            RetroRule()
                            Text("현재 설정과 발견 기록을 백업 내용으로 교체합니다.")
                                .font(.system(size: 12))
                                .foregroundColor(theme.muted)
                            if !err.isEmpty {
                                Text(err).font(.system(size: 13, weight: .bold)).foregroundColor(theme.red)
                            }
                            HStack(spacing: 8) {
                                RetroButton(title: "취소", theme: theme) { mode = 0 }
                                RetroButton(title: "복원", theme: theme, primary: true) {
                                    do {
                                        try app.store.restoreBackup(payload)
                                        dismiss()
                                        app.afterBackupRestore()
                                    } catch {
                                        err = error.localizedDescription
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(12)
        }
        .retroKeyboardToolbar()
        .fileExporter(
            isPresented: $showExporter,
            document: exportDoc,
            contentType: .data,
            defaultFilename: defaultBackupFilename()
        ) { res in
            if case .success = res {
                app.showToast("백업을 저장했습니다.")
                dismiss()
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.item]) { res in
            if case .success(let url) = res {
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                if let d = try? Data(contentsOf: url), d.count <= 8_388_608 {
                    importedRaw = d
                    pass1 = ""; err = ""
                    mode = 2
                } else {
                    app.showAlert(title: "불러오기 실패", message: "8MB 이하의 .yhr 파일을 선택하세요.")
                }
            }
        }
    }

    private func startExport() {
        err = ""
        guard pass1.count >= 8 else { err = "암호를 8자 이상 입력하세요."; return }
        guard pass1 == pass2 else { err = "두 암호가 일치하지 않습니다."; return }
        busy = true
        let snap = app.store.createBackupSnapshot()
        let pw = pass1
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let encoded = try BackupCodec.encode(snap, password: pw)
                DispatchQueue.main.async {
                    busy = false
                    exportDoc = BackupDocument(data: encoded)
                    showExporter = true
                }
            } catch {
                DispatchQueue.main.async {
                    busy = false
                    err = error.localizedDescription
                }
            }
        }
    }

    private func unlockImport() {
        guard let raw = importedRaw else { return }
        err = ""
        guard pass1.count >= 8 else { err = "암호를 8자 이상 입력하세요."; return }
        busy = true
        let pw = pass1
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let payload = try BackupCodec.decode(raw, password: pw)
                DispatchQueue.main.async {
                    busy = false
                    decodedPayload = payload
                    mode = 3
                }
            } catch {
                DispatchQueue.main.async {
                    busy = false
                    err = "암호가 다르거나 지원하지 않는 파일입니다."
                }
            }
        }
    }

    private func defaultBackupFilename() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        return "YeonhuiRail-\(f.string(from: Date())).yhr"
    }

    private func formatDate(_ ms: Int64) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy.MM.dd  HH:mm"
        return f.string(from: Date(timeIntervalSince1970: Double(ms) / 1000.0))
    }
}
