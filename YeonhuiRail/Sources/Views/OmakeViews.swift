import SwiftUI

// MARK: - Omake Station Collection Screen
struct OmakeCollectionView: View {
    @ObservedObject var app: AppCoordinator
    @ObservedObject var store: RailStore

    @State private var trainTapCount = 0

    init(app: AppCoordinator) {
        self.app = app
        self.store = app.store
    }

    private var filteredStops: (stops: [RouteStop], seen: Int, total: Int) {
        let country = store.omakeCountry
        let order = store.omakeOrder
        let unlockedAll = store.allReplaysUnlocked
        var seen = 0
        var total = 0
        var list: [RouteStop] = []

        for s in store.deck.stops where country.matches(s) {
            total += 1
            let isSeen = store.firstSeen(s) > 0
            if isSeen { seen += 1 }
            if isSeen || unlockedAll { list.append(s) }
        }

        list.sort { a, b in
            switch order {
            case .name:
                return a.label < b.label
            case .size:
                if a.size != b.size { return a.size > b.size }
                if a.people != b.people { return a.people > b.people }
                return a.label < b.label
            case .rarity:
                if a.weight != b.weight { return a.weight < b.weight }
                return a.label < b.label
            case .recent:
                let ta = store.firstSeen(a)
                let tb = store.firstSeen(b)
                if ta != tb { return ta > tb }
                return a.label < b.label
            }
        }
        return (list, seen, total)
    }

    var body: some View {
        let theme = app.theme
        let data = filteredStops
        let activeTrain = store.replayTrain
        let activeConsist = store.consist(for: activeTrain)

        RetroWindow(
            title: "오마케 · 쓸데없는 도전과제",
            icon: "ticket",
            theme: theme,
            onClose: { app.goHome() }
        ) {
            VStack(spacing: 8) {
                RailSceneView(
                    mode: 1,
                    vintage: theme.vintage,
                    showLogo: false,
                    departing: false,
                    route: nil,
                    train: activeTrain,
                    consist: activeConsist,
                    kihaImage: store.kihaImage
                )
                .aspectRatio(320.0 / 144.0, contentMode: .fit)
                .retroBevel(theme, inset: true, fill: .black)
                .onTapGesture {
                    guard !store.allReplaysUnlocked else { return }
                    trainTapCount += 1
                    if trainTapCount == 10 {
                        store.unlockAllReplays()
                        app.showAlert(
                            title: "전 역 자유이용권",
                            message: "렬차를 열 번이나 두드리셨군요! 모든 역을 다시 볼 수 있습니다. 직접 발견한 기록은 그대로입니다."
                        )
                    }
                }

                VStack(spacing: 6) {
                    RetroSectionHeader(
                        title: store.allReplaysUnlocked ? "전 역 해금" : "발견한 역",
                        trailing: "\(store.allReplaysUnlocked ? "직접 발견 " : "")\(data.seen) / \(data.total)역",
                        theme: theme
                    )
                    ProgressView(value: Double(data.seen), total: Double(max(1, data.total)))
                        .tint(theme.accent)

                    HStack(spacing: 4) {
                        ForEach(RouteCountry.allCases) { c in
                            RetroButton(title: c.label, theme: theme, selected: store.omakeCountry == c, minHeight: 34) {
                                store.setOmakeCountry(c)
                            }
                        }
                    }
                    HStack(spacing: 4) {
                        ForEach(RouteOrder.allCases) { o in
                            RetroButton(title: o.label, theme: theme, selected: store.omakeOrder == o, minHeight: 34) {
                                store.setOmakeOrder(o)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)

                ScrollView {
                    VStack(spacing: 0) {
                        if data.stops.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(store.omakeCountry == .all ? "아직 빈 승차권입니다." : "아직 발견한 \(store.omakeCountry.label) 역이 없습니다.")
                                    .font(.system(size: 15, weight: .bold))
                                    .foregroundColor(theme.accent)
                                Text("승강장이나 운행 화면에서 역명판을 만나면 여기에 한 장씩 모입니다.")
                                    .font(.system(size: 13))
                                    .foregroundColor(theme.muted)
                            }
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        } else {
                            if data.seen == store.deck.count {
                                Text("전 역 통과! 정비에서 메뉴별 렬차를 고를 수 있습니다.")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundColor(theme.accent)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                Divider()
                            }
                            ForEach(Array(data.stops.enumerated()), id: \.element.id) { idx, stop in
                                if idx > 0 { Divider() }
                                Button {
                                    store.rollReplay()
                                    app.page = .replay(stop: stop)
                                } label: {
                                    HStack(spacing: 8) {
                                        PixelSprite(name: stop.weight == 1 ? "ticket" : "train_icon", size: 23)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 5) {
                                                Text(stop.label)
                                                    .font(.system(size: 15, weight: .bold))
                                                    .foregroundColor(theme.accent)
                                                if store.allReplaysUnlocked && store.firstSeen(stop) == 0 {
                                                    Text("미발견")
                                                        .font(.system(size: 11))
                                                        .foregroundColor(theme.muted)
                                                }
                                                Spacer()
                                                Text(stop.rarity)
                                                    .font(.system(size: 11, weight: .bold))
                                                    .foregroundColor(stop.weight <= 2 ? .white : theme.ink)
                                                    .padding(.horizontal, 6)
                                                    .padding(.vertical, 2)
                                                    .background(stop.weight == 1 ? Color(hex: 0x8A3559) : (stop.weight == 2 ? theme.accent : theme.paper))
                                            }
                                            Text(stop.details)
                                                .font(.system(size: 12))
                                                .foregroundColor(theme.ink)
                                            Text("\(stop.highlight.isEmpty ? "" : "\(stop.highlight) · ")\(stop.scenery)")
                                                .font(.system(size: 12))
                                                .foregroundColor(theme.muted)
                                                .lineLimit(1)
                                        }
                                        Text("›").font(.system(size: 19, weight: .bold)).foregroundColor(theme.accent)
                                    }
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 8)
                                    .background(Color.white)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                .retroBevel(theme, inset: true, fill: .white)
                .padding(.horizontal, 6)

                RetroButton(title: "승강장으로", theme: theme) {
                    app.goHome()
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Omake Station Replay Screen
struct OmakeReplayView: View {
    @ObservedObject var app: AppCoordinator
    @ObservedObject var store: RailStore
    let stop: RouteStop

    @StateObject private var sceneCtrl = RailSceneController()
    @State private var replayRoute: RailRoute
    @State private var showConsistEditor = false

    init(app: AppCoordinator, stop: RouteStop) {
        self.app = app
        self.store = app.store
        self.stop = stop
        self._replayRoute = State(initialValue: RailRoute(replayStop: stop))
    }

    var body: some View {
        let theme = app.theme
        let train = store.replayTrain
        let consist = store.consist(for: train)
        let maxMs = max(1, replayRoute.replayMs)

        RetroWindow(
            title: "오마케 · \(stop.label)",
            icon: "ticket",
            theme: theme,
            onClose: { app.page = .omake }
        ) {
            ScrollView {
                VStack(spacing: 10) {
                    RailSceneView(
                        mode: 1,
                        vintage: theme.vintage,
                        showLogo: false,
                        departing: false,
                        route: replayRoute,
                        train: train,
                        consist: consist,
                        kihaImage: store.kihaImage,
                        controller: sceneCtrl
                    )
                    .aspectRatio(320.0 / 144.0, contentMode: .fit)
                    .retroBevel(theme, inset: true, fill: .black)

                    VStack(alignment: .leading, spacing: 10) {
                        // Station info
                        HStack {
                            Text(stop.label)
                                .font(.system(size: 17, weight: .bold))
                                .foregroundColor(theme.accent)
                            Spacer()
                            Text(stop.rarity)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(stop.weight <= 2 ? .white : theme.ink)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(stop.weight == 1 ? Color(hex: 0x8A3559) : (stop.weight == 2 ? theme.accent : theme.paper))
                        }
                        Text("\(stop.details) · \(stop.people.formatted())명")
                            .font(.system(size: 13))
                            .foregroundColor(theme.ink)
                        Text("\(stop.highlight.isEmpty ? "" : "\(stop.highlight) · ")\(stop.scenery)")
                            .font(.system(size: 13))
                            .foregroundColor(theme.muted)

                        // Scrubber & Playback buttons
                        Slider(
                            value: Binding(
                                get: { Double(sceneCtrl.playheadMs) },
                                set: { sceneCtrl.seek(to: Int($0)) }
                            ),
                            in: 0...Double(maxMs)
                        )
                        .tint(theme.accent)

                        HStack(spacing: 7) {
                            RetroButton(
                                title: sceneCtrl.playheadMs >= maxMs ? "다시 재생" : (sceneCtrl.isPaused ? "재생" : "일시정지"),
                                theme: theme
                            ) {
                                if sceneCtrl.playheadMs >= maxMs { sceneCtrl.seek(to: 0) }
                                sceneCtrl.setPaused(!sceneCtrl.isPaused)
                            }
                            RetroButton(title: "처음부터", theme: theme) {
                                sceneCtrl.seek(to: 0)
                                sceneCtrl.setPaused(false)
                            }
                        }

                        if replayRoute.crossesSea || stop.isHighland {
                            RetroButton(title: replayRoute.crossesSea ? "해상교 건너뛰기" : "고산 전망 건너뛰기", theme: theme) {
                                sceneCtrl.seek(to: replayRoute.stationApproachMs())
                                sceneCtrl.setPaused(false)
                            }
                        }

                        RetroRule()

                        // Train Picker + Consist Editor
                        HStack {
                            Text("렬차 선택")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(theme.accent)
                            Spacer()
                            if train.canChangeConsist {
                                Text(consist == nil ? "기본 편성" : (consist!.size == 1 ? "단독" : "\(consist!.size)량"))
                                    .font(.system(size: 12))
                                    .foregroundColor(theme.muted)
                                RetroButton(title: "자율 편성", theme: theme, minHeight: 34) {
                                    showConsistEditor = true
                                }
                                .frame(width: 86)
                            }
                        }

                        // Day fleet + KTX Random
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                            ForEach(ReplayTrain.fleet(vintage: false)) { t in
                                RetroButton(title: t.omakeDisplayName, theme: theme, selected: !store.isReplayRandom && train == t, minHeight: 38) {
                                    store.setReplayTrain(t)
                                    sceneCtrl.focusCar(0)
                                }
                            }
                            RetroButton(title: "KTX 랜덤", theme: theme, selected: store.isReplayRandom, minHeight: 38) {
                                store.setReplayRandom()
                                sceneCtrl.focusCar(0)
                            }
                        }
                        // Night fleet
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 3), spacing: 4) {
                            ForEach(ReplayTrain.fleet(vintage: true)) { t in
                                RetroButton(title: t.omakeDisplayName, theme: theme, selected: !store.isReplayRandom && train == t, minHeight: 38) {
                                    store.setReplayTrain(t)
                                    sceneCtrl.focusCar(0)
                                }
                            }
                        }

                        // Camera Car Focus Selector (when custom consist has >1 car)
                        if let consist, consist.size > 1 {
                            RetroRule()
                            Text("카메라 시점")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(theme.accent)
                            Text(sceneCtrl.focusedCar == 0
                                 ? "선두를 따라가는 중 · \(consist.at(0).label) (기본 시점)"
                                 : "화면 중앙 · \(sceneCtrl.focusedCar + 1)호차 · \(consist.at(sceneCtrl.focusedCar).label)")
                                .font(.system(size: 12))
                                .foregroundColor(theme.muted)

                            ScrollView(.horizontal, showsIndicators: true) {
                                HStack(spacing: 5) {
                                    ForEach((0..<consist.size).reversed(), id: \.self) { idx in
                                        let car = consist.at(idx)
                                        let label = idx == 0 ? "선두 따라가기" : "\(idx + 1)호차 · \(car.label)"
                                        RetroButton(title: label, theme: theme, selected: sceneCtrl.focusedCar == idx, minHeight: 38) {
                                            sceneCtrl.focusCar(idx)
                                        }
                                        .fixedSize()
                                    }
                                }
                                .padding(.vertical, 4)
                            }
                        }

                        RetroButton(title: "발견한 역으로", theme: theme) {
                            app.page = .omake
                        }
                        .padding(.top, 4)
                    }
                    .padding(10)
                }
            }
        }
        .sheet(isPresented: $showConsistEditor) {
            ConsistEditorSheet(
                initialConsist: consist,
                theme: theme
            ) { updated in
                store.saveConsist(for: train, consist: updated)
                sceneCtrl.focusCar(0)
                showConsistEditor = false
            }
        }
    }
}

// MARK: - Consist Editor Sheet (up to 64 cars!)
struct ConsistEditorSheet: View {
    let initialConsist: Consist?
    let theme: RailTheme
    let onApply: (Consist?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var cars: [ConsistCar] = []
    @State private var cursor: Int = 0
    @State private var adding: Bool = true
    @State private var group: Int = 0

    var body: some View {
        ZStack {
            theme.desktopBg.ignoresSafeArea()
            RetroWindow(title: "오마케 · 자율 편성", icon: "train_icon", theme: theme, onClose: { dismiss() }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 4) {
                            Text("\(cars.count)/\(Consist.maxCars)량")
                                .font(.system(size: 13, weight: .bold))
                                .foregroundColor(theme.accent)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            RetroButton(title: "선두", theme: theme, selected: !adding && cursor == 0, minHeight: 34, disabled: cars.isEmpty) {
                                focus(0, adding: false)
                            }
                            .frame(width: 50)
                            RetroButton(title: "＋추가", theme: theme, selected: adding && cursor == cars.count && !cars.isEmpty, minHeight: 34, disabled: cars.isEmpty || cars.count >= Consist.maxCars) {
                                focus(cars.count, adding: true)
                            }
                            .frame(width: 62)
                            RetroButton(title: "비우기", theme: theme, minHeight: 34, disabled: cars.isEmpty) {
                                cars.removeAll()
                                focus(0, adding: true)
                            }
                            .frame(width: 58)
                        }

                        // Consist Strip (right-to-left: lead car at right, matching Android!)
                        ScrollView(.horizontal, showsIndicators: true) {
                            HStack(spacing: 4) {
                                if adding && cursor == cars.count {
                                    slotBadge(title: "＋ \(cars.count + 1)호차", selected: true) {}
                                }
                                ForEach((0..<cars.count).reversed(), id: \.self) { idx in
                                    let car = cars[idx]
                                    slotBadge(
                                        title: idx == 0 ? "선두\n\(car.label)" : "\(idx + 1)호차\n\(car.label)",
                                        car: car,
                                        selected: !adding && cursor == idx
                                    ) {
                                        focus(idx, adding: false)
                                    }
                                    if adding && cursor == idx {
                                        slotBadge(title: "＋ 삽입", selected: true) {}
                                    }
                                }
                            }
                            .padding(6)
                        }
                        .frame(minHeight: 74)
                        .retroBevel(theme, inset: true, fill: .white)

                        Text(statusText)
                            .font(.system(size: 14, weight: .bold))
                            .foregroundColor(theme.accent)

                        if adding {
                            Text(cars.isEmpty
                                 ? "선두가 될 동력차를 고르세요. 렬차는 오른쪽으로 달립니다."
                                 : "차량을 고르면 바로 연결됩니다. 편성표를 눌러 교체하거나 순서를 바꾸세요.")
                                .font(.system(size: 12))
                                .foregroundColor(theme.muted)
                        } else {
                            let nextPowered = cursor + 1 < cars.count && cars[cursor + 1].isPowered
                            let canMoveBack = cursor + 1 < cars.count && (cursor > 0 || nextPowered)
                            let canMoveFront = cursor > 0 && (cursor > 1 || cars[cursor].isPowered)
                            let canDelete = cursor > 0 || cars.count == 1 || nextPowered
                            HStack(spacing: 4) {
                                RetroButton(title: "← 뒤로", theme: theme, minHeight: 36, disabled: !canMoveBack) {
                                    cars.swapAt(cursor, cursor + 1)
                                    focus(cursor + 1, adding: false)
                                }
                                RetroButton(title: "앞으로 →", theme: theme, minHeight: 36, disabled: !canMoveFront) {
                                    cars.swapAt(cursor, cursor - 1)
                                    focus(cursor - 1, adding: false)
                                }
                                RetroButton(title: "뒤에 삽입", theme: theme, minHeight: 36, disabled: cars.count >= Consist.maxCars) {
                                    focus(cursor + 1, adding: true)
                                }
                                RetroButton(title: "삭제", theme: theme, destructive: true, minHeight: 36, disabled: !canDelete) {
                                    cars.remove(at: cursor)
                                    focus(cursor, adding: cursor == cars.count)
                                }
                            }
                        }

                        // Group Tabs
                        HStack(spacing: 4) {
                            ForEach(0..<ConsistCar.groupNames.count, id: \.self) { g in
                                let disabled = (cursor == 0 && g != 0)
                                RetroButton(title: ConsistCar.groupNames[g], theme: theme, selected: group == g, minHeight: 36, disabled: disabled) {
                                    group = g
                                }
                            }
                        }

                        // Car Palette
                        let options = ConsistCar.allCases.filter { $0.categoryIndex == group }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 2), spacing: 5) {
                            ForEach(options) { car in
                                Button {
                                    choose(car)
                                } label: {
                                    VStack(spacing: 4) {
                                        if let img = SpriteCache.shared.consistCarThumbnail(car) {
                                            Image(uiImage: img)
                                                .interpolation(.none)
                                                .resizable()
                                                .aspectRatio(contentMode: .fit)
                                                .frame(height: 28)
                                        }
                                        Text(car.label)
                                            .font(.system(size: 13, weight: .bold))
                                            .foregroundColor(theme.ink)
                                    }
                                    .padding(6)
                                    .frame(maxWidth: .infinity)
                                    .retroBevel(theme)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        HStack(spacing: 6) {
                            RetroButton(title: "기본 편성", theme: theme) {
                                onApply(nil)
                            }
                            RetroButton(title: "취소", theme: theme) {
                                dismiss()
                            }
                            RetroButton(title: "적용", theme: theme, primary: true, disabled: cars.isEmpty) {
                                onApply(Consist(cars))
                            }
                        }
                        .padding(.top, 4)
                    }
                    .padding(12)
                }
            }
            .padding(10)
        }
        .onAppear {
            if let initC = initialConsist {
                cars = initC.cars
                focus(cars.count < Consist.maxCars ? cars.count : 0, adding: cars.count < Consist.maxCars)
            } else {
                cars = []
                focus(0, adding: true)
            }
        }
    }

    private var statusText: String {
        if adding {
            if cars.isEmpty { return "첫 차량 선택" }
            return cursor == cars.count ? "\(cars.count + 1)호차 추가" : "\(cursor + 1)호차 자리에 삽입"
        }
        return "\(cursor + 1)호차 · \(cars[cursor].label) 교체"
    }

    private func focus(_ idx: Int, adding isAdding: Bool) {
        cursor = idx
        adding = isAdding
        if !isAdding && idx < cars.count {
            group = cars[idx].categoryIndex
        }
        if idx == 0 { group = 0 }
    }

    private func choose(_ car: ConsistCar) {
        if adding {
            cars.insert(car, at: cursor)
            if cursor == cars.count - 1 && cars.count < Consist.maxCars {
                focus(cars.count, adding: true)
                return
            }
        } else {
            cars[cursor] = car
        }
        focus(cursor, adding: false)
    }

    @ViewBuilder
    private func slotBadge(title: String, car: ConsistCar? = nil, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 2) {
                if let car, let img = SpriteCache.shared.consistCarThumbnail(car) {
                    Image(uiImage: img)
                        .interpolation(.none)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(height: 22)
                }
                Text(title)
                    .font(.system(size: 11, weight: .bold))
                    .multilineTextAlignment(.center)
                    .foregroundColor(selected ? .white : theme.ink)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .retroBevel(theme, inset: selected, primary: selected)
        }
        .buttonStyle(.plain)
    }
}
