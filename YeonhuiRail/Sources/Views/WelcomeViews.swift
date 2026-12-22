import SwiftUI

struct WelcomeView: View {
    @ObservedObject var app: AppCoordinator

    var body: some View {
        let theme = app.theme
        VStack {
            Spacer()
            RetroWindow(title: "연희선 철도", icon: "train_icon", theme: theme) {
                VStack(spacing: 14) {
                    HStack(spacing: 14) {
                        PixelSprite(name: "question", size: 40)
                        Text("오덕 테마를 쓰실래요?")
                            .font(.system(size: 16))
                            .foregroundColor(theme.ink)
                        Spacer()
                    }
                    HStack(spacing: 8) {
                        RetroButton(title: "네", theme: theme) {
                            app.store.firstTheme(vintage: false)
                            app.page = .intro
                        }
                        RetroButton(title: "아니오", theme: theme) {
                            app.store.firstTheme(vintage: true)
                            app.page = .themeNotice
                        }
                    }
                    RetroButton(title: "백업에서 불러오기", theme: theme, icon: "folder") {
                        app.showBackupSheet = true
                    }
                }
                .padding(16)
            }
            .frame(maxWidth: 380)
            Spacer()
        }
    }
}

struct ThemeNoticeView: View {
    @ObservedObject var app: AppCoordinator

    var body: some View {
        let theme = app.theme
        VStack {
            Spacer()
            RetroWindow(
                title: "연희선 철도",
                icon: "train_icon",
                theme: theme,
                onClose: { app.page = .intro }
            ) {
                VStack(spacing: 16) {
                    HStack(spacing: 14) {
                        PixelSprite(name: "notice", size: 40)
                        Text("그럼 씹덕이시니 25덕 테마를 드립니다")
                            .font(.system(size: 16))
                            .foregroundColor(theme.ink)
                        Spacer()
                    }
                    RetroButton(title: "확인", theme: theme) {
                        app.page = .intro
                    }
                    .frame(maxWidth: 140)
                }
                .padding(16)
            }
            .frame(maxWidth: 380)
            Spacer()
        }
    }
}

struct IntroView: View {
    @ObservedObject var app: AppCoordinator

    private let descriptions = [
        "저장한 사이트로 바로 갑니다.\nVPN을 쓰면 서버 연결을 확인한 뒤 출발합니다.",
        "VPN, 위치, 에이전트를 고른 뒤\n검증을 거쳐 사이트로 출발합니다.",
        "기본값과 테마를 정합니다. 앱을 열면 바로\n직행렬차를 타도록 설정할 수 있습니다."
    ]

    var body: some View {
        let theme = app.theme
        RetroWindow(title: "연희선 철도 · 승차 안내", icon: "train_icon", theme: theme) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    RailSceneView(
                        mode: 0,
                        vintage: theme.vintage,
                        showLogo: true,
                        departing: false,
                        route: app.homeRoute,
                        train: app.store.assignedTrain(mode: 0),
                        consist: nil,
                        kihaImage: app.store.kihaImage,
                        onDiscovery: { app.store.discover($0) }
                    )
                    .aspectRatio(320.0 / 144.0, contentMode: .fit)
                    .retroBevel(theme, inset: true, fill: .black)

                    VStack(alignment: .leading, spacing: 12) {
                        Text("원캐슬역에 오신 것을 환영합니다")
                            .font(.system(size: 19, weight: .bold))
                            .foregroundColor(theme.accent)
                        Text("모의 좌표나 실제 위치로 웹사이트를 테스트합니다.\nVPN은 필요할 때만 켜세요.")
                            .font(.system(size: 13))
                            .foregroundColor(theme.muted)

                        ForEach(0..<3, id: \.self) { i in
                            HStack(alignment: .top, spacing: 11) {
                                MenuTrainIcon(mode: i, train: app.store.assignedTrain(mode: i), theme: theme, size: 36)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(RailStore.modeTitles[i])
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundColor(theme.ink)
                                    Text(descriptions[i])
                                        .font(.system(size: 13))
                                        .foregroundColor(theme.muted)
                                }
                            }
                        }

                        HStack(spacing: 8) {
                            RetroButton(title: "설정 도움말", theme: theme) {
                                app.helpTopic = "start"
                            }
                            RetroButton(title: "승강장으로", theme: theme, trailingArrow: true, primary: true) {
                                app.store.finishIntro()
                                app.goHome()
                            }
                        }
                        .padding(.top, 4)

                        FleetBoardCard(store: app.store, theme: theme)
                    }
                    .padding(10)
                }
            }
        }
    }
}

struct SetupHelpPage: Decodable, Identifiable {
    let key: String
    let label: String
    let sections: [[String]]
    var id: String { key }
}

struct SetupHelpSheet: View {
    let initialKey: String
    let theme: RailTheme
    let onClose: () -> Void

    @State private var selectedKey: String = "start"
    @State private var pages: [SetupHelpPage] = []

    var body: some View {
        ZStack {
            theme.desktopBg.ignoresSafeArea()
            RetroWindow(title: "iOS 설정 도움말", icon: "train_icon", theme: theme, onClose: onClose) {
                VStack(spacing: 6) {
                    HStack(spacing: 4) {
                        ForEach(pages) { page in
                            RetroButton(
                                title: page.label,
                                theme: theme,
                                selected: selectedKey == page.key,
                                minHeight: 38
                            ) {
                                selectedKey = page.key
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.top, 6)

                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            if let active = pages.first(where: { $0.key == selectedKey }) ?? pages.first {
                                ForEach(Array(active.sections.enumerated()), id: \.offset) { idx, sec in
                                    if idx > 0 { RetroRule() }
                                    Text(sec.first ?? "")
                                        .font(.system(size: 16, weight: .bold))
                                        .foregroundColor(theme.accent)
                                    Text(sec.count > 1 ? sec[1] : "")
                                        .font(.system(size: 14))
                                        .foregroundColor(theme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(theme.vintage ? Color(hex: 0xFFF7E7) : Color(hex: 0xFFFEF8))
                    .retroBevel(theme, inset: true, fill: theme.vintage ? Color(hex: 0xFFF7E7) : Color(hex: 0xFFFEF8))

                    RetroButton(title: "닫기", theme: theme) {
                        onClose()
                    }
                    .padding(6)
                }
            }
            .padding(10)
        }
        .onAppear {
            selectedKey = initialKey
            loadPages()
        }
    }

    private func loadPages() {
        guard let url = Bundle.main.url(forResource: "setup-help", withExtension: "json", subdirectory: "WebAssets")
            ?? Bundle.main.url(forResource: "setup-help", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([SetupHelpPage].self, from: data) else { return }
        pages = decoded
    }
}
