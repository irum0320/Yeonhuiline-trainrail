import SwiftUI

struct HomeView: View {
    @ObservedObject var app: AppCoordinator
    @ObservedObject var store: RailStore
    @ObservedObject var wg: WireGuardManager

    init(app: AppCoordinator) {
        self.app = app
        self.store = app.store
        self.wg = app.wg
    }

    private var vpnStatusLabel: String {
        if wg.state == .connected && !wg.isConfirmed {
            return "확인 중"
        }
        return wg.state.rawValue
    }

    var body: some View {
        let theme = app.theme
        let ride = store.readTrip()
        let missing = ride.missing(saved: store.saved, validProfile: store.vpnCatalog.has(ride.profile), devices: store.devices)

        RetroWindow(
            title: "연희선 철도",
            icon: "train_icon",
            theme: theme,
            onHelp: { app.page = .intro }
        ) {
            ScrollView {
                VStack(spacing: 10) {
                    RailSceneView(
                        mode: 0,
                        vintage: theme.vintage,
                        showLogo: true,
                        departing: false,
                        route: app.homeRoute,
                        train: store.assignedTrain(mode: 0),
                        consist: nil,
                        kihaImage: store.kihaImage,
                        onDiscovery: { store.discover($0) }
                    )
                    .aspectRatio(320.0 / 144.0, contentMode: .fit)
                    .retroBevel(theme, inset: true, fill: .black)

                    VStack(spacing: 10) {
                        RetroSectionHeader(
                            title: "출발 안내",
                            trailing: RailStore.themeTitles[theme.vintage ? 1 : 0],
                            theme: theme
                        )

                        RouteMenuCard(
                            mode: 0,
                            subtitle: missing.isEmpty ? ride.destination : missing,
                            enabled: missing.isEmpty,
                            store: store,
                            theme: theme
                        ) {
                            app.startExpress()
                        }

                        RouteMenuCard(
                            mode: 1,
                            subtitle: "한 단계씩 선택",
                            enabled: true,
                            store: store,
                            theme: theme
                        ) {
                            app.startLocal()
                        }

                        RouteMenuCard(
                            mode: 2,
                            subtitle: "기본값과 테마 설정",
                            enabled: true,
                            store: store,
                            theme: theme
                        ) {
                            app.openShop()
                        }

                        HStack(spacing: 6) {
                            RetroButton(title: "VPN \(vpnStatusLabel)", theme: theme, icon: "network") {
                                app.page = .manualVpn
                            }
                            RetroButton(title: "오마케", theme: theme, icon: "ticket") {
                                app.page = .omake
                            }
                        }

                        DiscoveryProgressCard(store: store, theme: theme) { stop in
                            app.page = .replay(stop: stop)
                        }

                        TicketSummaryCard(
                            title: "탑승 기본값",
                            trip: ride,
                            editingStep: -1,
                            isLocal: false,
                            store: store,
                            theme: theme,
                            onSelectStep: { step in
                                app.openShop(step: step)
                            }
                        )

                        RetroStatusFooter(
                            text: (store.autoExpress && missing.isEmpty) ? "원캐슬역   ·   직행 자동 탑승" : "원캐슬역   ·   승강장",
                            theme: theme
                        )
                    }
                    .padding(.horizontal, 8)
                    .padding(.bottom, 8)
                }
            }
        }
    }
}

struct RouteMenuCard: View {
    let mode: Int
    let subtitle: String
    let enabled: Bool
    @ObservedObject var store: RailStore
    let theme: RailTheme
    let action: () -> Void

    var body: some View {
        let train = store.assignedTrain(mode: mode)
        let detail = store.allStationsDiscovered ? "\(train.label) · \(subtitle)" : subtitle
        Button(action: action) {
            HStack(spacing: 11) {
                MenuTrainIcon(mode: mode, train: train, theme: theme, size: 38)
                VStack(alignment: .leading, spacing: 3) {
                    Text(RailStore.modeTitles[mode])
                        .font(.system(size: 17, weight: .bold))
                        .foregroundColor(enabled ? theme.accent : theme.muted)
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundColor(theme.muted)
                        .lineLimit(2)
                }
                Spacer()
                if enabled {
                    Text("›")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(theme.accent)
                } else {
                    Text("준비 전")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(theme.muted)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 10)
            .retroBevel(theme)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1.0 : 0.78)
    }
}

struct DiscoveryProgressCard: View {
    @ObservedObject var store: RailStore
    let theme: RailTheme
    var onReplay: ((RouteStop) -> Void)? = nil

    private var latestStop: RouteStop? {
        store.deck.stops
            .filter { store.firstSeen($0) > 0 }
            .max { store.firstSeen($0) < store.firstSeen($1) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            RetroSectionHeader(
                title: "발견한 역",
                trailing: "\(store.discoveredCount) / \(store.deck.count)역",
                theme: theme
            )
            ProgressView(value: Double(store.discoveredCount), total: Double(max(1, store.deck.count)))
                .tint(theme.accent)

            if let stop = latestStop {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(stop.label) · \(stop.rarity)")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(theme.accent)
                        Text(stop.scenery)
                            .font(.system(size: 12))
                            .foregroundColor(theme.muted)
                            .lineLimit(2)
                    }
                    Spacer()
                    if let onReplay {
                        RetroButton(title: "다시 보기", theme: theme, minHeight: 36) {
                            onReplay(stop)
                        }
                        .frame(width: 88)
                    }
                }
            } else {
                Text("주행 중 역명판이 보이면 이곳에서 바로 다시 볼 수 있습니다.")
                    .font(.system(size: 12))
                    .foregroundColor(theme.muted)
            }
        }
        .padding(8)
        .retroBevel(theme, inset: true)
    }
}

struct TicketSummaryCard: View {
    let title: String
    let trip: Trip
    let editingStep: Int
    let isLocal: Bool
    @ObservedObject var store: RailStore
    let theme: RailTheme
    var onSelectStep: ((Int) -> Void)? = nil

    var body: some View {
        let model = store.devices.get(trip.agent)
        let profName = trip.profile.isEmpty ? store.vpnCatalog.selected : trip.profile
        let vpnText = trip.vpn ? (profName.isEmpty ? "설정 필요" : profName) : "사용 안 함"
        let destText = (isLocal && trip.site.isEmpty) ? "내장 테스트" : trip.destination
        let rows: [(String, String, String)] = [
            ("network", "VPN", vpnText),
            ("pin", "위치", trip.locationName),
            ("computer", "에이전트", model.summary),
            ("globe", "사이트", destText)
        ]

        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                PixelSprite(name: "ticket", size: 20)
                Text(title)
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                if editingStep >= 0 {
                    Text("편집 중")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(LinearGradient(colors: theme.boardGradient, startPoint: .leading, endPoint: .trailing))

            VStack(spacing: 0) {
                ForEach(0..<rows.count, id: \.self) { i in
                    if i > 0 { Divider() }
                    let isEditing = (i == editingStep)
                    let canTap = onSelectStep != nil && !isEditing && !(isLocal && editingStep >= 0 && i >= editingStep)
                    Button {
                        if canTap { onSelectStep?(i) }
                    } label: {
                        HStack(spacing: 7) {
                            PixelSprite(name: rows[i].0, size: 19)
                            Text(rows[i].1)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(theme.ink)
                            Spacer()
                            Text(rows[i].2)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(theme.accent)
                                .lineLimit(1)
                            if canTap {
                                Text("›")
                                    .font(.system(size: 17, weight: .bold))
                                    .foregroundColor(theme.accent)
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 10)
                        .background(isEditing ? theme.highlightRow : Color.white)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canTap)
                }
            }
            .retroBevel(theme, inset: true, fill: .white)

            Text("\(model.browserName)   ·   \(store.pwa(for: model.id) ? "PWA 모드" : "일반 모드")")
                .font(.system(size: 12))
                .foregroundColor(theme.muted)
        }
    }
}

struct FleetBoardCard: View {
    @ObservedObject var store: RailStore
    let theme: RailTheme

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                PixelSprite(name: "train_icon", size: 20)
                Text("오늘의 배정")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                Spacer()
                Text(RailStore.themeTitles[theme.vintage ? 1 : 0])
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(LinearGradient(colors: theme.boardGradient, startPoint: .leading, endPoint: .trailing))

            VStack(spacing: 0) {
                ForEach(0..<3, id: \.self) { i in
                    if i > 0 { Divider() }
                    let t = store.assignedTrain(mode: i)
                    let badge = store.randomAssignment(mode: i) ? "KTX 랜덤" : (store.fixedTrain(mode: i) != nil ? "직접 배정" : (i == 0 && !theme.vintage ? "기본 추첨" : "기본 배정"))
                    HStack(spacing: 8) {
                        MenuTrainIcon(mode: i, train: t, theme: theme, size: 26)
                        Text(RailStore.modeTitles[i])
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(theme.ink)
                        Spacer()
                        VStack(spacing: 2) {
                            if let img = SpriteCache.shared.uiImage(t.imageName) {
                                Image(uiImage: img)
                                    .interpolation(.none)
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 86, height: 18)
                            }
                            Text(badge)
                                .font(.system(size: 11))
                                .foregroundColor(theme.accent)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                }
            }
            .retroBevel(theme, inset: true, fill: .white)

            if !store.allStationsDiscovered {
                let remaining = max(0, store.deck.count - store.discoveredCount)
                Text("역을 \(remaining)곳 더 발견하면 메뉴별 렬차를 고를 수 있습니다.")
                    .font(.system(size: 12))
                    .foregroundColor(theme.muted)
            }
        }
    }
}
