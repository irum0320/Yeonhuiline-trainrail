import SwiftUI

enum AppPage: Equatable {
    case welcome
    case themeNotice
    case intro
    case home
    case manualVpn
    case vpnEditor(editingProfile: String, localSelection: Bool)
    case shop(editStep: Int?) // nil = menu, 0..3 = editing VPN/Location/Agent/Site
    case quiz
    case dispatch
    case icons
    case localForm(step: Int) // 0=VPN, 1=Location, 2=Agent, 3=Site
    case verify
    case depart(local: Bool)
    case browser
    case omake
    case replay(stop: RouteStop)
}

final class AppCoordinator: ObservableObject {
    @Published var page: AppPage = .home
    @Published var ride: Trip
    @Published var autoExpressDraft: Bool
    @Published var toastMessage: String? = nil
    @Published var helpTopic: String? = nil
    @Published var alertDialog: AlertInfo? = nil
    @Published var showBackupSheet: Bool = false

    let store: RailStore
    let wg: WireGuardManager
    let location: LocationService

    var homeRoute: RailRoute
    var localRoute: RailRoute

    private var toastTask: DispatchWorkItem?
    private var vpnEditorReturnPage: AppPage = .manualVpn

    struct AlertInfo: Identifiable {
        let id = UUID()
        let title: String
        let message: String
    }

    init() {
        let store = RailStore()
        self.store = store
        self.wg = WireGuardManager()
        self.location = LocationService()
        self.ride = store.readTrip()
        self.autoExpressDraft = store.autoExpress
        self.homeRoute = RailRoute(deck: store.deck, fast: true, logo: true)
        self.localRoute = RailRoute(deck: store.deck, fast: false, logo: false)

        if store.needsThemeChoice {
            self.page = .welcome
        } else if !store.introduced {
            self.page = .intro
        } else if store.autoExpress {
            startExpress()
        } else {
            self.page = .home
            if store.autoVpn, let entry = store.vpnCatalog.entry(named: nil), !wg.state.isRunning {
                wg.start(entry: entry)
            }
        }
    }

    var theme: RailTheme {
        RailTheme(vintage: store.vintage)
    }

    func showToast(_ msg: String) {
        toastTask?.cancel()
        toastMessage = msg
        let task = DispatchWorkItem { [weak self] in
            withAnimation { self?.toastMessage = nil }
        }
        toastTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4, execute: task)
    }

    func showAlert(title: String, message: String) {
        alertDialog = AlertInfo(title: title, message: message)
    }

    func goHome() {
        store.newPlatform()
        ride = store.readTrip()
        homeRoute = RailRoute(deck: store.deck, fast: true, logo: true)
        page = .home
    }

    func startExpress() {
        ride = store.readTrip()
        let miss = ride.missing(saved: store.saved, validProfile: store.vpnCatalog.has(ride.profile), devices: store.devices)
        if miss.isEmpty {
            page = .depart(local: false)
        } else {
            goHome()
            showToast(miss)
        }
    }

    func startLocal() {
        localRoute = RailRoute(deck: store.deck, fast: false, logo: false)
        store.kihaImage = store.drawKiha()
        ride = store.readTrip()
        if !store.saved && wg.state.isRunning {
            ride.vpn = true
            if !wg.activeProfile.isEmpty { ride.profile = wg.activeProfile }
        }
        page = .localForm(step: 0)
    }

    func openShop(step: Int? = nil) {
        if case .home = page {
            ride = store.readTrip()
            autoExpressDraft = store.autoExpress
        }
        page = .shop(editStep: step)
    }

    func openVpnEditor(profile: String = "", localSelection: Bool = false, returnTo: AppPage) {
        vpnEditorReturnPage = returnTo
        page = .vpnEditor(editingProfile: profile, localSelection: localSelection)
    }

    func closeVpnEditor(selectedProfile: String? = nil) {
        if let sel = selectedProfile {
            ride.profile = sel
        }
        page = vpnEditorReturnPage
    }

    func openBrowser(trip: Trip) -> Bool {
        if trip.vpn && !wg.isConfirmed(profile: trip.profile) {
            return false
        }
        if !trip.vpn && !wg.isStopped {
            return false
        }
        store.applyToBrowser(trip: trip)
        ride = trip
        page = .browser
        return true
    }

    func requestVpn(profile: String? = nil) {
        let name = (profile == nil || profile!.isEmpty) ? store.vpnCatalog.selected : profile!
        guard let entry = store.vpnCatalog.entry(named: name) else {
            showToast("WireGuard 프로필을 다시 선택하세요.")
            return
        }
        wg.start(entry: entry)
    }

    func afterBackupRestore() {
        wg.stop()
        ride = store.readTrip()
        autoExpressDraft = store.autoExpress
        if store.needsThemeChoice {
            page = .welcome
        } else if store.introduced {
            goHome()
        } else {
            page = .intro
        }
        showToast("백업을 복원했습니다.")
    }
}

@main
struct YeonhuiRailApp: App {
    @StateObject private var app = AppCoordinator()

    var body: some Scene {
        WindowGroup {
            RootContainerView(app: app)
                .preferredColorScheme(.light)
        }
    }
}

struct RootContainerView: View {
    @ObservedObject var app: AppCoordinator
    @ObservedObject var store: RailStore
    @ObservedObject var wg: WireGuardManager

    init(app: AppCoordinator) {
        self.app = app
        self.store = app.store
        self.wg = app.wg
    }

    var body: some View {
        let theme = app.theme
        ZStack {
            theme.desktopBg.ignoresSafeArea()

            Group {
                switch app.page {
                case .welcome:
                    WelcomeView(app: app)
                case .themeNotice:
                    ThemeNoticeView(app: app)
                case .intro:
                    IntroView(app: app)
                case .home:
                    HomeView(app: app)
                case .manualVpn:
                    ManualVpnView(app: app)
                case .vpnEditor(let profile, let localSel):
                    VpnEditorView(app: app, initialProfile: profile, localSelection: localSel)
                case .shop(let editStep):
                    ShopView(app: app, editStep: editStep)
                case .quiz:
                    ThemeExamView(app: app)
                case .dispatch:
                    DispatchView(app: app)
                case .icons:
                    IconPickerView(app: app)
                case .localForm(let step):
                    LocalWizardStepView(app: app, step: step)
                case .verify:
                    VerificationStepView(app: app)
                case .depart(let isLocal):
                    DepartView(app: app, isLocal: isLocal)
                case .browser:
                    BrowserScreenView(app: app)
                case .omake:
                    OmakeCollectionView(app: app)
                case .replay(let stop):
                    OmakeReplayView(app: app, stop: stop)
                        .id(stop.id)
                }
            }
            .padding(app.page == .browser ? 4 : 8)
            .retroKeyboardToolbar()

            // Toast overlay
            if let toast = app.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(Color.black.opacity(0.84))
                        .overlay(Rectangle().stroke(Color.white.opacity(0.4), lineWidth: 1))
                        .padding(.bottom, 24)
                        .padding(.horizontal, 20)
                }
                .transition(.opacity)
                .allowsHitTesting(false)
            }
        }
        .sheet(item: Binding(
            get: { app.helpTopic.map { HelpTopicWrapper(key: $0) } },
            set: { app.helpTopic = $0?.key }
        )) { item in
            SetupHelpSheet(initialKey: item.key, theme: theme) {
                app.helpTopic = nil
            }
        }
        .sheet(isPresented: $app.showBackupSheet) {
            BackupSheetView(app: app)
        }
        .alert(item: $app.alertDialog) { info in
            Alert(
                title: Text(info.title),
                message: Text(info.message),
                dismissButton: .default(Text("확인"))
            )
        }
    }
}

private struct HelpTopicWrapper: Identifiable {
    let key: String
    var id: String { key }
}
