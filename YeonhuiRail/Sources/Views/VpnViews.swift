import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct ManualVpnView: View {
    @ObservedObject var app: AppCoordinator
    @ObservedObject var store: RailStore
    @ObservedObject var wg: WireGuardManager

    init(app: AppCoordinator) {
        self.app = app
        self.store = app.store
        self.wg = app.wg
    }

    private var statusDisplay: String {
        let base = (wg.state == .connected && !wg.isConfirmed) ? "확인 중" : wg.state.rawValue
        if wg.state.isRunning && !wg.activeProfile.isEmpty {
            return "\(base) · \(wg.activeProfile)"
        }
        return base
    }

    var body: some View {
        let theme = app.theme
        let saved = !store.vpnCatalog.isEmpty

        RetroWindow(
            title: "VPN 관리",
            icon: "train_icon",
            theme: theme,
            onHelp: { app.helpTopic = "vpn" },
            onClose: { app.goHome() }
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
                        RetroSectionHeader(title: "WireGuard VPN", trailing: "앱 내 터널", theme: theme)

                        Text(statusDisplay)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(wg.state == .connected ? theme.green : (wg.state == .failed ? theme.red : theme.accent))

                        if !wg.lastError.isEmpty {
                            Text(wg.lastError)
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(theme.red)
                        }

                        if wg.state == .connected {
                            Text("수신 \(formatBytes(wg.rxBytes)) · 송신 \(formatBytes(wg.txBytes)) · 로컬 프록시 :\(wg.proxyPort)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundColor(theme.muted)
                        }

                        RetroButton(
                            title: wg.state.isRunning ? "끄기" : "켜기",
                            theme: theme,
                            primary: !wg.state.isRunning,
                            disabled: wg.state == .stopping
                        ) {
                            if wg.state.isRunning {
                                wg.stop()
                            } else if saved {
                                app.requestVpn()
                            } else {
                                app.openVpnEditor(profile: "", localSelection: false, returnTo: .manualVpn)
                            }
                        }

                        Button {
                            app.openVpnEditor(profile: store.vpnCatalog.selected, localSelection: false, returnTo: .manualVpn)
                        } label: {
                            HStack(spacing: 8) {
                                PixelSprite(name: saved ? "conf" : "folder", size: 22)
                                Text("WireGuard 설정")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(theme.ink)
                                Spacer()
                                Text(saved ? "기본 · \(store.vpnCatalog.selected)" : "설정하기")
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.accent)
                                Text("›").font(.system(size: 18, weight: .bold)).foregroundColor(theme.accent)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 12)
                            .retroBevel(theme, inset: true, fill: .white)
                        }
                        .buttonStyle(.plain)

                        Text("iOS 사이드로드 호환을 위해 앱 내부 WireGuard 터널로 연희선 철도 웹뷰 통신을 암호화합니다. IPv4 전체 터널에 IPv6 경로가 없으면 IPv6를 차단합니다. ‘연결됨’은 최근 핸드셰이크를 뜻합니다.")
                            .font(.system(size: 12))
                            .foregroundColor(theme.muted)

                        RetroCheckbox(
                            title: "승강장에서 VPN 자동 시작",
                            isOn: Binding(
                                get: { store.autoVpn },
                                set: { val in
                                    if val && !saved {
                                        app.showToast("먼저 VPN 설정을 저장하세요.")
                                    } else {
                                        store.setAutoVpn(val)
                                    }
                                }
                            ),
                            theme: theme
                        )

                        Text("직행 자동 탑승을 켜면 정비에서 저장한 VPN 선택이 우선합니다.")
                            .font(.system(size: 12))
                            .foregroundColor(theme.muted)

                        // Saved profile list board
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                PixelSprite(name: "network", size: 19)
                                Text("WireGuard 프로필")
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundColor(.white)
                                Spacer()
                                Text("\(store.vpnCatalog.names.count)개")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundColor(.white)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(LinearGradient(colors: theme.boardGradient, startPoint: .leading, endPoint: .trailing))

                            VStack(spacing: 0) {
                                if store.vpnCatalog.entries.isEmpty {
                                    Text("프로필을 등록하면 여기에서 기본 연결을 선택할 수 있습니다.")
                                        .font(.system(size: 12))
                                        .foregroundColor(theme.muted)
                                        .padding(10)
                                } else {
                                    ForEach(Array(store.vpnCatalog.entries.enumerated()), id: \.element.id) { idx, entry in
                                        if idx > 0 { Divider() }
                                        Button {
                                            app.openVpnEditor(profile: entry.name, localSelection: false, returnTo: .manualVpn)
                                        } label: {
                                            HStack(spacing: 8) {
                                                PixelSprite(name: "conf", size: 20)
                                                Text(entry.name)
                                                    .font(.system(size: 14, weight: .bold))
                                                    .foregroundColor(theme.ink)
                                                Spacer()
                                                Text(entry.name == store.vpnCatalog.selected ? "기본" : "편집")
                                                    .font(.system(size: 13))
                                                    .foregroundColor(theme.accent)
                                                Text("›").font(.system(size: 18, weight: .bold)).foregroundColor(theme.accent)
                                            }
                                            .padding(.horizontal, 10)
                                            .padding(.vertical, 10)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .retroBevel(theme, inset: true, fill: .white)
                        }

                        RetroButton(title: "승강장으로", theme: theme) {
                            app.goHome()
                        }
                    }
                    .padding(10)
                }
            }
        }
    }

    private func formatBytes(_ n: Int64) -> String {
        if n < 1024 { return "\(n) B" }
        if n < 1024 * 1024 { return String(format: "%.1f KB", Double(n) / 1024.0) }
        return String(format: "%.2f MB", Double(n) / (1024.0 * 1024.0))
    }
}

struct VpnEditorView: View {
    @ObservedObject var app: AppCoordinator
    let initialProfile: String
    let localSelection: Bool

    @State private var editingName: String = ""
    @State private var nameInput: String = ""
    @State private var confInput: String = ""
    @State private var expectedIpInput: String = ""
    @State private var errorMsg: String = ""
    @State private var showProfilePicker = false
    @State private var showConfImporter = false
    @State private var showDeleteConfirm = false

    private var statusHeader: String {
        if editingName.isEmpty {
            return app.store.vpnCatalog.isEmpty ? "첫 프로필 추가" : "새 프로필 추가"
        }
        return editingName == app.store.vpnCatalog.selected ? "기본 프로필 · \(editingName)" : "프로필 수정 · \(editingName)"
    }

    var body: some View {
        let theme = app.theme
        let names = app.store.vpnCatalog.names

        RetroWindow(
            title: "WireGuard 설정",
            icon: "network",
            theme: theme,
            onHelp: { app.helpTopic = "vpn" },
            onClose: { app.closeVpnEditor() }
        ) {
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    Text(statusHeader)
                        .font(.system(size: 15, weight: .bold))
                        .foregroundColor(theme.accent)

                    HStack(spacing: 6) {
                        RetroButton(title: "프로필 목록", theme: theme, disabled: names.isEmpty) {
                            showProfilePicker = true
                        }
                        RetroButton(title: "＋ 새 프로필", theme: theme) {
                            loadBlank(first: false)
                        }
                    }

                    Text("프로필 이름").font(.system(size: 13, weight: .bold)).foregroundColor(theme.ink)
                    RetroTextField(placeholder: "예) 집, 회사", text: $nameInput, theme: theme)
                    Text("이름, WireGuard 구성, 희망 IP를 기기에 안전하게 저장합니다.")
                        .font(.system(size: 12))
                        .foregroundColor(theme.muted)

                    HStack(spacing: 6) {
                        RetroButton(title: "conf 파일 가져오기", theme: theme, icon: "folder") {
                            hideKeyboard()
                            showConfImporter = true
                        }
                        RetroButton(title: "붙여넣기", theme: theme) {
                            hideKeyboard()
                            if let clip = UIPasteboard.general.string, !clip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                confInput = clip
                                errorMsg = ""
                                app.showToast("클립보드에서 붙여넣었습니다.")
                            } else {
                                app.showToast("복사한 텍스트가 없습니다.")
                            }
                        }
                        .frame(width: 92)
                    }

                    TextEditor(text: $confInput)
                        .font(.system(size: 12.5, design: .monospaced))
                        .autocapitalization(.none)
                        .disableAutocorrection(true)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 180)
                        .padding(4)
                        .retroBevel(theme, inset: true, fill: .white)

                    Text("희망 IP (선택)").font(.system(size: 15, weight: .bold)).foregroundColor(theme.accent)
                    RetroTextField(placeholder: "예) 203.0.113.10 또는 2001:db8::1", text: $expectedIpInput, theme: theme, keyboard: .asciiCapable)
                    Text("VPN 출구의 공인 IP 하나를 입력하세요. 직행은 ipify에서 같은 주소가 확인돼야 출발합니다. 비우면 IP 비교를 생략합니다.")
                        .font(.system(size: 12))
                        .foregroundColor(theme.muted)

                    if !errorMsg.isEmpty {
                        Text(errorMsg)
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(theme.red)
                    }

                    RetroButton(title: "설정 저장", theme: theme, icon: "disk", primary: true) {
                        saveProfile()
                    }

                    Text(localSelection
                         ? "새 프로필을 저장하거나 선택해도 기존 기본 프로필은 유지됩니다. 첫 프로필은 기본값이 됩니다."
                         : "설정을 저장하면 이 프로필을 기본값으로 사용합니다.")
                        .font(.system(size: 12))
                        .foregroundColor(theme.muted)

                    HStack(spacing: 6) {
                        RetroButton(
                            title: localSelection ? "이 프로필 선택" : "기본으로 사용",
                            theme: theme,
                            disabled: editingName.isEmpty
                        ) {
                            useProfile()
                        }
                        RetroButton(
                            title: "삭제",
                            theme: theme,
                            destructive: true,
                            disabled: editingName.isEmpty
                        ) {
                            showDeleteConfirm = true
                        }
                        .frame(width: 80)
                    }
                }
                .padding(12)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            if let existing = app.store.vpnCatalog.entry(named: initialProfile) {
                loadEntry(existing)
            } else {
                loadBlank(first: app.store.vpnCatalog.isEmpty)
            }
        }
        .confirmationDialog("WireGuard 프로필", isPresented: $showProfilePicker, titleVisibility: .visible) {
            ForEach(names, id: \.self) { name in
                Button(name == app.store.vpnCatalog.selected ? "\(name) · 기본" : name) {
                    if let entry = app.store.vpnCatalog.entry(named: name) {
                        loadEntry(entry)
                    }
                }
            }
            Button("취소", role: .cancel) {}
        }
        .fileImporter(isPresented: $showConfImporter, allowedContentTypes: [.item]) { res in
            switch res {
            case .success(let url):
                let granted = url.startAccessingSecurityScopedResource()
                defer { if granted { url.stopAccessingSecurityScopedResource() } }
                if let data = try? Data(contentsOf: url), data.count <= 131_072,
                   var str = String(data: data, encoding: .utf8) {
                    if str.hasPrefix("\u{FEFF}") { str.removeFirst() }
                    confInput = str
                    if nameInput.trimmingCharacters(in: .whitespaces).isEmpty {
                        nameInput = url.deletingPathExtension().lastPathComponent
                    }
                    errorMsg = ""
                } else {
                    errorMsg = "128 KB 이하의 UTF-8 설정 파일을 선택하세요."
                }
            case .failure:
                break
            }
        }
        .alert("프로필 삭제", isPresented: $showDeleteConfirm) {
            Button("취소", role: .cancel) {}
            Button("삭제", role: .destructive) { deleteProfile() }
        } message: {
            Text("‘\(editingName)’ 프로필과 저장된 희망 IP를 삭제할까요?")
        }
    }

    private func loadEntry(_ e: VpnEntry) {
        editingName = e.name
        nameInput = e.name
        confInput = e.profile
        expectedIpInput = e.expectedIp
        errorMsg = ""
    }

    private func loadBlank(first: Bool) {
        editingName = ""
        nameInput = first ? VpnCatalog.originalName : ""
        confInput = ""
        expectedIpInput = ""
        errorMsg = ""
    }

    private func saveProfile() {
        errorMsg = ""
        let trimmedName = nameInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else {
            errorMsg = "프로필 이름을 입력하세요."
            return
        }
        var cat = app.store.vpnCatalog
        do {
            try cat.save(
                originalName: editingName,
                newName: trimmedName,
                profile: confInput,
                expectedIp: expectedIpInput,
                makeDefault: !localSelection
            )
            try app.store.saveVpnCatalog(cat)
            app.wg.stop()
            app.showToast("WireGuard 설정을 저장했습니다.")
            app.closeVpnEditor(selectedProfile: trimmedName)
        } catch {
            errorMsg = error.localizedDescription
        }
    }

    private func useProfile() {
        guard !editingName.isEmpty else { return }
        if !localSelection && editingName != app.store.vpnCatalog.selected {
            var cat = app.store.vpnCatalog
            do {
                try cat.select(named: editingName)
                try app.store.saveVpnCatalog(cat)
                app.wg.stop()
            } catch {
                errorMsg = error.localizedDescription
                return
            }
        }
        app.closeVpnEditor(selectedProfile: editingName)
    }

    private func deleteProfile() {
        guard !editingName.isEmpty else { return }
        var cat = app.store.vpnCatalog
        do {
            let nextSel = try cat.delete(named: editingName)
            try app.store.saveVpnCatalog(cat)
            app.wg.stop()
            app.showToast("프로필을 삭제했습니다.")
            app.closeVpnEditor(selectedProfile: nextSel)
        } catch {
            errorMsg = error.localizedDescription
        }
    }
}
