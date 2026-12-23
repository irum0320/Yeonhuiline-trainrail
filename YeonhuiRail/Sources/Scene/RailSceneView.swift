import SwiftUI
import UIKit

final class RailSceneController: ObservableObject {
    weak var canvasView: RailSceneUIView?
    @Published var playheadMs: Int = 0
    @Published var isPaused: Bool = false
    @Published var focusedCar: Int = 0

    func seek(to ms: Int) {
        playheadMs = ms
        canvasView?.seek(ms)
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        canvasView?.setPaused(paused)
    }

    func focusCar(_ index: Int) {
        focusedCar = index
        canvasView?.focusCar(index)
    }
}

struct RailSceneView: UIViewRepresentable {
    let mode: Int // 0 = express/home, 1 = local/omake, 2 = shop/depot
    let vintage: Bool
    let showLogo: Bool
    let departing: Bool
    let route: RailRoute?
    let train: ReplayTrain
    let consist: Consist?
    let kihaImage: String
    var controller: RailSceneController? = nil
    var onDiscovery: ((RouteStop) -> Void)? = nil

    func makeUIView(context: Context) -> RailSceneUIView {
        let v = RailSceneUIView()
        controller?.canvasView = v
        apply(to: v)
        return v
    }

    func updateUIView(_ uiView: RailSceneUIView, context: Context) {
        controller?.canvasView = uiView
        apply(to: uiView)
    }

    private func apply(to v: RailSceneUIView) {
        v.configure(
            mode: mode,
            vintage: vintage,
            showLogo: showLogo,
            departing: departing,
            route: route,
            train: train,
            consist: consist,
            kihaImage: kihaImage,
            onDiscovery: onDiscovery,
            onProgress: { [weak controller] ms, paused in
                guard let controller else { return }
                if controller.playheadMs != ms { controller.playheadMs = ms }
                if controller.isPaused != paused { controller.isPaused = paused }
            }
        )
    }
}

final class RailSceneUIView: UIView {
    private static let virtualW: CGFloat = 320
    private static let virtualH: CGFloat = 144

    private var mode: Int = 0
    private var vintage: Bool = false
    private var showLogo: Bool = false
    private var departing: Bool = false
    private var route: RailRoute?
    private var train: ReplayTrain = .ktx
    private var consist: Consist?
    private var kihaImage: String = "kiha"

    private var onDiscovery: ((RouteStop) -> Void)?
    private var onProgress: ((Int, Bool) -> Void)?

    private var displayLink: CADisplayLink?
    private var bgObserver: NSObjectProtocol?
    private var fgObserver: NSObjectProtocol?
    private var isInBackground: Bool = false
    private var startedAt: CFTimeInterval = 0
    private var lastFrameAt: CFTimeInterval = 0
    private var playheadMs: Int = 0
    private var isPaused: Bool = false
    private var focusCarIndex: Int = 0
    private var lastReportedBucket: Int = -1
    private var recordedStopLabel: String = ""

    // Frame transient state
    private var leftEdge: CGFloat = 0
    private var rightEdge: CGFloat = 320
    private var panorama: CGFloat = 0
    private var sceneTop: CGFloat = 0
    private var vehicleDx: CGFloat = 0
    private var vehicleDy: CGFloat = 0
    private var portraitZoom: CGFloat = 1
    private var bubbleX: Int = 0
    private var bubbleY: Int = 0
    private var bubbleTip: Int = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isOpaque = true
        contentMode = .redraw
        bgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.isInBackground = true
            self?.stopDisplayLink()
        }
        fgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            self.isInBackground = false
            self.lastFrameAt = 0
            if self.window != nil {
                self.startDisplayLink()
            }
        }
    }

    deinit {
        if let bgObserver { NotificationCenter.default.removeObserver(bgObserver) }
        if let fgObserver { NotificationCenter.default.removeObserver(fgObserver) }
        stopDisplayLink()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil && !isInBackground {
            startDisplayLink()
        } else {
            stopDisplayLink()
        }
    }

    private func startDisplayLink() {
        guard displayLink == nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(onTick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func onTick(_ link: CADisplayLink) {
        if startedAt == 0 { startedAt = link.timestamp }
        if let route, route.replayMs > 0 {
            if !isPaused && lastFrameAt > 0 {
                let dtMs = Int(max(0, (link.timestamp - lastFrameAt) * 1000.0))
                playheadMs = min(route.replayMs, playheadMs + dtMs)
                if playheadMs >= route.replayMs {
                    isPaused = true
                }
                let bucket = playheadMs / 100
                if bucket != lastReportedBucket || isPaused {
                    lastReportedBucket = bucket
                    onProgress?(playheadMs, isPaused)
                }
            }
            lastFrameAt = link.timestamp
            if !isPaused { setNeedsDisplay() }
        } else {
            lastFrameAt = link.timestamp
            if !isPaused { setNeedsDisplay() }
        }
    }

    func configure(
        mode: Int,
        vintage: Bool,
        showLogo: Bool,
        departing: Bool,
        route: RailRoute?,
        train: ReplayTrain,
        consist: Consist?,
        kihaImage: String,
        onDiscovery: ((RouteStop) -> Void)?,
        onProgress: ((Int, Bool) -> Void)?
    ) {
        let routeChanged = (self.route !== route)
        self.mode = mode
        self.vintage = vintage
        self.showLogo = showLogo
        self.departing = departing
        self.route = route
        self.train = train
        self.consist = consist
        self.kihaImage = kihaImage
        self.onDiscovery = onDiscovery
        self.onProgress = onProgress
        if routeChanged {
            self.playheadMs = 0
            self.lastFrameAt = 0
            self.lastReportedBucket = -1
            self.recordedStopLabel = ""
            self.focusCarIndex = 0
        }
        setNeedsDisplay()
    }

    func seek(_ ms: Int) {
        let maxMs = route?.replayMs ?? 0
        playheadMs = max(0, min(maxMs, ms))
        lastFrameAt = CACurrentMediaTime()
        onProgress?(playheadMs, isPaused)
        setNeedsDisplay()
    }

    func setPaused(_ paused: Bool) {
        isPaused = paused
        lastFrameAt = CACurrentMediaTime()
        onProgress?(playheadMs, isPaused)
        setNeedsDisplay()
    }

    func focusCar(_ index: Int) {
        focusCarIndex = max(0, index)
        setNeedsDisplay()
    }

    // MARK: - Helper drawing primitives (top-left Android coordinate space)
    private func argbColor(_ argb: Int32) -> CGColor {
        let u = UInt32(bitPattern: argb)
        let a = CGFloat((u >> 24) & 0xFF) / 255.0
        let r = CGFloat((u >> 16) & 0xFF) / 255.0
        let g = CGFloat((u >> 8) & 0xFF) / 255.0
        let b = CGFloat(u & 0xFF) / 255.0
        return UIColor(red: r, green: g, blue: b, alpha: a).cgColor
    }

    private func drawImage(_ ctx: CGContext, name: String, x: CGFloat, y: CGFloat, alpha: CGFloat = 1.0) {
        guard let cg = SpriteCache.shared.cgImage(name) else { return }
        let w = CGFloat(cg.width)
        let h = CGFloat(cg.height)
        ctx.saveGState()
        if alpha < 1.0 { ctx.setAlpha(alpha) }
        // Flip locally so CGContext.draw renders upright in UIKit top-left coords
        ctx.translateBy(x: x, y: y + h)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.restoreGState()
    }

    private func drawSubImage(_ ctx: CGContext, name: String, src: CGRect, dst: CGRect, alpha: CGFloat = 1.0) {
        guard let sub = SpriteCache.shared.croppedCG(name, rect: src) else { return }
        ctx.saveGState()
        if alpha < 1.0 { ctx.setAlpha(alpha) }
        ctx.translateBy(x: dst.minX, y: dst.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(sub, in: CGRect(x: 0, y: 0, width: dst.width, height: dst.height))
        ctx.restoreGState()
    }

    private func drawAtlas(_ ctx: CGContext, name: String, index: Int, tileW: Int, x: Int, tileH: Int = 116) {
        guard let cg = SpriteCache.shared.cgImage(name) else { return }
        let cols = max(1, cg.width / tileW)
        let sx = (index % cols) * tileW
        let sy = (index / cols) * tileH
        drawSubImage(
            ctx,
            name: name,
            src: CGRect(x: sx, y: sy, width: tileW, height: tileH),
            dst: CGRect(x: x, y: 0, width: tileW, height: tileH)
        )
    }

    private func fillRect(_ ctx: CGContext, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat, argb: Int32) {
        ctx.setFillColor(argbColor(argb))
        ctx.fill(CGRect(x: x, y: y, width: w, height: h))
    }

    private func strokeLine(_ ctx: CGContext, x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat, argb: Int32) {
        ctx.setStrokeColor(argbColor(argb))
        ctx.setLineWidth(1.0)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: x1 + 0.5, y: y1 + 0.5))
        ctx.addLine(to: CGPoint(x: x2 + 0.5, y: y2 + 0.5))
        ctx.strokePath()
    }

    private func drawCross(_ ctx: CGContext, x: Int, y: Int, r: Int, argb: Int32) {
        fillRect(ctx, x: CGFloat(x - r), y: CGFloat(y), w: CGFloat(r * 2 + 1), h: 1, argb: argb)
        fillRect(ctx, x: CGFloat(x), y: CGFloat(y - r), w: 1, h: CGFloat(r * 2 + 1), argb: argb)
    }

    private func drawTiles(_ ctx: CGContext, name: String, startX: CGFloat, y: CGFloat) {
        guard let cg = SpriteCache.shared.cgImage(name) else { return }
        let w = CGFloat(cg.width)
        guard w > 0 else { return }
        var px = startX
        while px > leftEdge { px -= w }
        while px < rightEdge {
            drawImage(ctx, name: name, x: px, y: y)
            px += w
        }
    }

    private func drawScroll(_ ctx: CGContext, name: String, offset: Double) {
        guard let cg = SpriteCache.shared.cgImage(name) else { return }
        let w = Double(cg.width)
        guard w > 0 else { return }
        let mod = offset.truncatingRemainder(dividingBy: w)
        drawTiles(ctx, name: name, startX: -CGFloat(mod < 0 ? mod + w : mod), y: 0)
    }

    private func drawBank(_ ctx: CGContext, name: String, offset: Double, scaleX: CGFloat) {
        guard let cg = SpriteCache.shared.cgImage(name) else { return }
        let w = CGFloat(cg.width)
        guard w > 0 else { return }
        let shift = (160.0 / scaleX) - 160.0
        ctx.saveGState()
        ctx.translateBy(x: 160, y: 116)
        ctx.scaleBy(x: scaleX, y: 1)
        ctx.translateBy(x: -160, y: -116)
        var px = -shift - CGFloat((offset - Double(shift) + Double(w)).truncatingRemainder(dividingBy: Double(w)))
        while px > (leftEdge / scaleX) - shift { px -= w }
        while px < rightEdge / scaleX {
            drawImage(ctx, name: name, x: px, y: 0)
            px += w
        }
        ctx.restoreGState()
    }

    // MARK: - Main Draw
    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext(), bounds.width > 0, bounds.height > 0 else { return }
        ctx.interpolationQuality = .none
        ctx.setShouldAntialias(false)

        let now = CACurrentMediaTime()
        if startedAt == 0 { startedAt = now }

        let nowMs: Int64
        let elapsedSinceStartMs: Int64
        if let route, route.replayMs > 0 {
            nowMs = Int64(playheadMs)
            elapsedSinceStartMs = Int64(playheadMs)
        } else {
            nowMs = Int64(now * 1000.0)
            elapsedSinceStartMs = Int64(max(0, (now - startedAt) * 1000.0))
        }

        let sec = Double(nowMs) / 1000.0
        let relSec = Double(elapsedSinceStartMs) / 1000.0

        route?.advance(nowMs: nowMs)

        let wide = CGFloat(route?.wide() ?? 0)
        let viewW = bounds.width
        let viewH = bounds.height
        let baseH = viewW * (Self.virtualH / Self.virtualW)
        let extraRatio = max(0, (viewH - baseH) / max(1, viewH))
        let minTop = min(102.0, extraRatio * 144.0) * (1.0 - wide)
        let spanW = 288.0 * wide + 320.0
        let scale = viewH / ((spanW * 144.0 / 320.0) + minTop)
        panorama = max(0, (viewW / scale) - spanW)
        leftEdge = -panorama - wide * 144.0
        rightEdge = 144.0 * wide + 320.0
        sceneTop = mode == 2 ? (0.46 * minTop) : (25.0 * wide + (1.0 - wide) * 2.0 + 0.84 * minTop)

        if let route, panorama > 0 {
            route.frameStation(Float(panorama / (0.9 * wide + 1.0)))
        }

        ctx.saveGState()
        ctx.clip(to: bounds)
        ctx.translateBy(x: -leftEdge * scale, y: sceneTop * scale)
        ctx.scaleBy(x: scale, y: scale)

        if mode == 2 {
            drawWorkshop(ctx, d: sec)
        } else if let route {
            drawJourney(ctx, route: route, d: sec, relSec: relSec, fast: mode == 0)
            // Discovery check
            if let stop = route.stop, route.canDiscover(), stop.label != recordedStopLabel {
                recordedStopLabel = stop.label
                DispatchQueue.main.async { [weak self] in
                    self?.onDiscovery?(stop)
                }
            }
        } else {
            drawSky(ctx, d: sec)
            drawLand(ctx, region: .mainland, dist: sec * 73.0, d: sec, stop: nil)
            drawWires(ctx, dist: sec * 73.0)
            drawRollingStock(ctx, d: sec, relSec: 0, fast: false, route: nil)
        }

        // Logo overlay on Home/Intro
        if showLogo, let route, route.logoOpacity() > 0 {
            let alpha = CGFloat(route.logoOpacity())
            if let logoCG = SpriteCache.shared.cgImage("rail_logo") {
                let lw = CGFloat(logoCG.width)
                let lx = ((leftEdge + rightEdge - lw) * 0.5 - CGFloat(1.0 - RailRoute.ease(Float(panorama / 90.0))) * 19.0).rounded()
                let ly = (5.0 - sceneTop * 0.57).rounded()
                drawImage(ctx, name: "rail_logo", x: lx, y: ly, alpha: alpha)
                let sparkR = (Int(sec * 2.0) & 1) + 2
                let sparkArgb = Int32(bitPattern: (UInt32(alpha * 255) << 24) | 0x00FFF2BB)
                drawCross(ctx, x: Int(lx + lw) + 5, y: Int(ly) + 5, r: sparkR, argb: sparkArgb)
            }
        }

        // Station signboard label
        if let route, let stop = route.stop, CGFloat(route.x) >= leftEdge - 40 && CGFloat(route.x) <= rightEdge + 40 {
            ctx.saveGState()
            ctx.setShouldAntialias(true)
            let color = vintage ? UIColor(red: 0x55/255, green: 0x1D/255, blue: 0x38/255, alpha: 1) : UIColor(red: 0x12/255, green: 0x2A/255, blue: 0x67/255, alpha: 1)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: 11.5),
                .foregroundColor: color
            ]
            let text = stop.label as NSString
            let sz = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: CGFloat(route.position) - sz.width / 2, y: 17.6 - sz.height * 0.8), withAttributes: attrs)
            ctx.restoreGState()
        }

        // Crew speech bubble portraits
        let activeCrew: CrewMotion? = (consist != nil) ? nil : (showLogo ? nil : (mode == 2 ? (vintage ? .shop : nil) : train.crew))
        if let crew = activeCrew, portraitZoom > 0 {
            ctx.saveGState()
            let shiftX = vehicleDx - (mode == 2 ? panorama / 2.0 : 0)
            ctx.translateBy(x: shiftX, y: vehicleDy)
            let anchorX = CGFloat(bubbleX + bubbleTip)
            let anchorY = CGFloat(bubbleY + 37)
            ctx.translateBy(x: anchorX, y: anchorY)
            ctx.scaleBy(x: portraitZoom, y: portraitZoom)
            ctx.translateBy(x: -anchorX, y: -anchorY)
            drawFaces(ctx, timeMs: mode == 0 ? elapsedSinceStartMs : nowMs, crew: crew, route: route)
            ctx.restoreGState()
        }

        ctx.restoreGState()
    }

    // MARK: - Sky & Land
    private func drawSky(_ ctx: CGContext, d: Double) {
        let skyName = vintage ? "sky_wide_dusk" : "sky_wide_day"
        let cloudName = vintage ? "sunset_cloud" : "han_cloud"
        // Base upper sky & lower horizon fills prevent black bars on wide landscape iPhones
        fillRect(ctx, x: leftEdge - 2, y: -sceneTop - 4, w: (rightEdge - leftEdge) + 4, h: 120 + sceneTop, argb: vintage ? Int32(bitPattern: 0xFF532A4E) : Int32(bitPattern: 0xFF4598DC))
        fillRect(ctx, x: leftEdge - 2, y: 108, w: (rightEdge - leftEdge) + 4, h: 160, argb: vintage ? -10600 : -4198657)
        drawTiles(ctx, name: skyName, startX: -144, y: -96)
        let cx = -CGFloat((3.0 * d).truncatingRemainder(dividingBy: 320.0))
        let cy = -max(0, sceneTop - 25) * 0.36
        drawTiles(ctx, name: cloudName, startX: cx, y: cy)
    }

    private func drawLand(_ ctx: CGContext, region: RouteRegion, dist: Double, d: Double, stop: RouteStop?) {
        let bend = route == nil ? 0.0 : Double(route!.panoramaOrigin + 160) - Double(route!.bend())
        switch region {
        case .jeju:
            drawScroll(ctx, name: vintage ? "jeju_ridge_dusk" : "jeju_ridge_day", offset: 0.051 * dist + bend)
            let tOff = (0.16 * dist + bend).truncatingRemainder(dividingBy: 320.0)
            for idx in 0..<2 {
                var tx = CGFloat(idx * 68 + 72) - CGFloat(tOff < 0 ? tOff + 320 : tOff)
                if tx < -20 { tx += 320 }
                while tx >= leftEdge - 20 {
                    drawTurbine(ctx, x: Int(tx), y: idx * 7 + 42, d: d + Double(idx) * 0.7)
                    tx -= 320
                }
            }
            drawScroll(ctx, name: vintage ? "jeju_wall_dusk" : "jeju_wall_day", offset: 0.37 * dist + bend)
        case .ulleung:
            drawScroll(ctx, name: vintage ? "ulleung_rocks_dusk" : "ulleung_rocks_day", offset: 0.081 * dist + bend)
            drawScroll(ctx, name: vintage ? "ulleung_port_dusk" : "ulleung_port_day", offset: 0.37 * dist + bend)
        case .mainland:
            let foreshort = CGFloat(route?.foreshortening() ?? 1.0)
            let townName: String
            if stop?.north == true {
                townName = vintage ? "sunset_town_unlit" : "han_town_unlit"
            } else {
                townName = vintage ? "sunset_town" : "han_town"
            }
            drawBank(ctx, name: townName, offset: 0.075 * dist + bend, scaleX: foreshort)
            drawBank(ctx, name: vintage ? "sunset_tree" : "han_tree", offset: 0.27 * dist + bend, scaleX: 1.0 - (1.0 - foreshort) * 0.55)
        }
        drawScroll(ctx, name: vintage ? "sunset_track" : "han_track", offset: dist)
        if region != .ulleung {
            drawScroll(ctx, name: vintage ? "verge_dusk" : "verge_day", offset: dist)
        }
        if region == .jeju {
            drawScroll(ctx, name: vintage ? "jeju_basalt_dusk" : "jeju_basalt_day", offset: dist)
        } else if region == .ulleung {
            drawScroll(ctx, name: vintage ? "ulleung_surf_dusk" : "ulleung_surf_day", offset: dist)
        }
    }

    private func drawTurbine(_ ctx: CGContext, x: Int, y: Int, d: Double) {
        fillRect(ctx, x: CGFloat(x - 1), y: CGFloat(y), w: 3, h: CGFloat(87 - y), argb: -15395019)
        fillRect(ctx, x: CGFloat(x), y: CGFloat(y), w: 1, h: CGFloat(87 - y), argb: -2613)
        for i in 0..<3 {
            let ang = 1.75 * d + Double(i) * 2.0 * .pi / 3.0
            let rx = x + Int((cos(ang) * 16.0).rounded())
            let ry = y + Int((sin(ang) * 16.0).rounded())
            strokeLine(ctx, x1: CGFloat(x), y1: CGFloat(y), x2: CGFloat(rx), y2: CGFloat(ry), argb: -1)
            fillRect(ctx, x: CGFloat(rx), y: CGFloat(ry), w: 2, h: 2, argb: -40126)
        }
        fillRect(ctx, x: CGFloat(x - 2), y: CGFloat(y - 2), w: 5, h: 5, argb: -15395019)
        fillRect(ctx, x: CGFloat(x - 1), y: CGFloat(y - 1), w: 3, h: 3, argb: -2613)
    }

    private func drawWires(_ ctx: CGContext, dist: Double) {
        guard !vintage else { return }
        guard let cg = SpriteCache.shared.cgImage("catenary") else { return }
        let w = Double(cg.width)
        let mod = dist.truncatingRemainder(dividingBy: w)
        drawTiles(ctx, name: "catenary", startX: -CGFloat(mod < 0 ? mod + w : mod), y: vehicleDy)
    }

    // MARK: - Journey (Sea Crossing, Mountain Pass, Station, Weather, Rolling Stock)
    private func drawJourney(_ ctx: CGContext, route: RailRoute, d: Double, relSec: Double, fast: Bool) {
        let dist = d * (fast ? 154.0 : 73.0) + route.extraTravel + Double(route.cameraLead)
        let pullback = CGFloat(route.pullback())
        let ridgeZoom = CGFloat(route.ridgeZoom())
        vehicleDy = 87.0 * pullback - 30.0 * ridgeZoom
        portraitZoom = 0.45 * pullback + 1.0 + 0.23 * ridgeZoom

        drawSky(ctx, d: d)

        let mountainPass = route.mountainPass()
        let subPx = CGFloat(route.position - Float(route.x))
        let bStart = route.bridgeStart()
        let bEnd = route.bridgeEnd()
        let islandVis = route.islandArrival && route.bridgePosition() < 1360 && route.islandBlend() > 0
        let seaVis = route.crossesSea && bStart < 416 && (CGFloat(bEnd) > leftEdge - 96 || islandVis)

        if seaVis {
            drawSeaCrossing(ctx, route: route, d: d, islandVis: islandVis)
            if CGFloat(bStart) > leftEdge {
                drawShore(ctx, region: route.from, edgeX: bStart, dir: -1, dist: dist, d: d, subPx: subPx)
            }
            if islandVis {
                let coastX = CGFloat(bEnd) + subPx - 84
                if coastX < 464 {
                    drawImage(ctx, name: vintage ? "ulleung_landing_dusk" : "ulleung_landing_day", x: coastX, y: vehicleDy)
                }
            } else if bEnd < 320, let s = route.stop {
                drawShore(ctx, region: s.region, edgeX: bEnd, dir: 1, dist: dist, d: d, subPx: subPx)
            }
        } else if mountainPass < 1.0 {
            let activeRegion = (!route.crossesSea || bStart < 320) ? (route.stop?.region ?? .mainland) : route.from
            drawLand(ctx, region: activeRegion, dist: dist, d: d, stop: route.stop)
        }

        if mountainPass > 0 {
            drawOverlook(ctx, route: route, d: d, dist: dist)
        }

        if let stop = route.stop {
            drawStation(ctx, route: route, stop: stop, d: d)
        }
        drawWires(ctx, dist: dist)
        drawRollingStock(ctx, d: d, relSec: relSec, fast: fast, route: route)

        if let stop = route.stop {
            ctx.saveGState()
            ctx.translateBy(x: subPx, y: 0)
            drawPlatformEdge(ctx, route: route, stop: stop)
            ctx.restoreGState()
        }
    }

    private func drawSeaCrossing(_ ctx: CGContext, route: RailRoute, d: Double, islandVis: Bool) {
        let subPx = CGFloat(route.position - Float(route.x))
        let bStart = CGFloat(route.bridgeStart()) + subPx
        let bEnd = CGFloat(route.bridgeEnd()) + subPx
        ctx.saveGState()
        ctx.clip(to: CGRect(x: bStart - 60, y: -25, width: (islandVis ? 464 : bEnd + 60) - (bStart - 60), height: 276))

        let seaName: String
        if route.viaUlleung {
            seaName = vintage ? "sea_dusk" : "sea_day"
        } else {
            seaName = vintage ? "south_sea_dusk" : "south_sea_day"
        }
        drawTiles(ctx, name: seaName, startX: -144, y: 0)

        // Bridge pylons
        ctx.clip(to: CGRect(x: bStart, y: -25, width: max(0, bEnd - bStart), height: 276))
        ctx.translateBy(x: 0, y: vehicleDy)
        let span: CGFloat = route.viaUlleung ? 112 : 180
        let pylonName = route.viaUlleung ? (vintage ? "suspension_dusk" : "suspension_day") : (vintage ? "cable_dusk" : "cable_day")
        let mod = CGFloat(((route.bridgeX() + 18) % Int(span) + Int(span)) % Int(span))
        var px = mod + subPx - span / 2.0
        while px > leftEdge { px -= span }
        while px < 464 {
            drawImage(ctx, name: pylonName, x: px, y: 0)
            let beaconY = route.viaUlleung ? 22 : 8
            drawCross(ctx, x: Int(px + span / 2), y: beaconY, r: 1, argb: -2613)
            px += span
        }
        ctx.restoreGState()
    }

    private func drawShore(_ ctx: CGContext, region: RouteRegion, edgeX: Int, dir: Int, dist: Double, d: Double, subPx: CGFloat) {
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(edgeX) + subPx, y: vehicleDy)
        ctx.scaleBy(x: CGFloat(-dir), y: 1)
        drawImage(ctx, name: vintage ? "cape_dusk" : "cape_day", x: -96, y: 0)
        drawCross(ctx, x: -40, y: 28, r: Int(sin(5.0 * d) + 1.0) + 1, argb: -2613)
        ctx.restoreGState()
    }

    private func drawOverlook(_ ctx: CGContext, route: RailRoute, d: Double, dist: Double) {
        guard let stop = route.stop else { return }
        let isNorth = stop.north
        let mp = CGFloat(route.mountainPass())
        let alt = CGFloat(route.altitude())
        let rz = CGFloat(route.ridgeZoom())
        let pos = CGFloat(route.position)
        let offsetY = (38.0 - (1.0 - mp) * 14.0) * (alt - 1.0)
        let bgName = isNorth ? (vintage ? "pungso_dusk" : "pungso_day") : (vintage ? "jinan_dusk" : "jinan_day")
        drawImage(ctx, name: bgName, x: (pos - 1480) * 0.056 - 240, y: -25 + offsetY)
        let hillName = isNorth ? (vintage ? "taiga_dusk" : "taiga_day") : (vintage ? "foothill_dusk" : "foothill_day")
        drawTiles(ctx, name: hillName, startX: -144 - CGFloat((0.31 * dist).truncatingRemainder(dividingBy: 640)), y: 55 * alt - 22 + 175 * rz)

        ctx.saveGState()
        ctx.translateBy(x: 0, y: vehicleDy)
        let vStart = pos - 2030
        let vEnd = pos - 610
        if vStart < rightEdge && vEnd > leftEdge {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: vStart, y: 116, width: max(0, vEnd - vStart), height: 184))
            drawTiles(ctx, name: vintage ? "viaduct_dusk" : "viaduct_day", startX: -144 - CGFloat(dist.truncatingRemainder(dividingBy: 192)), y: 120)
            ctx.restoreGState()
        }
        ctx.restoreGState()
    }

    private func drawStation(_ ctx: CGContext, route: RailRoute, stop: RouteStop, d: Double) {
        let cov = route.coverage()
        if cov > 0 {
            let tc = CGFloat(route.townCentre())
            let ts = CGFloat(route.townScale())
            if stop.ruin {
                drawImage(ctx, name: vintage ? "gloom_dusk" : "gloom_day", x: CGFloat(route.gloomCentre()) - 320, y: 0)
            }
            if stop.isCity {
                ctx.saveGState()
                ctx.translateBy(x: CGFloat(route.horizonCentre()), y: 40)
                ctx.scaleBy(x: 0.54, y: 0.54)
                drawAtlas(ctx, name: vintage ? "skyline_dusk" : "skyline_day", index: stop.cityRow, tileW: 640, x: -320)
                ctx.restoreGState()
            }
            ctx.saveGState()
            ctx.clip(to: CGRect(x: leftEdge, y: 0, width: rightEdge - leftEdge, height: 116))
            ctx.translateBy(x: tc, y: stop.isCity ? 34 : 36)
            ctx.scaleBy(x: ts, y: ts)
            if stop.isCity {
                drawAtlas(ctx, name: vintage ? "street_dusk" : "street_day", index: stop.cityRow, tileW: 1024, x: -512, tileH: 134)
            } else {
                drawAtlas(ctx, name: vintage ? "places_dusk" : "places_day", index: stop.row, tileW: 672, x: -336, tileH: 134)
            }
            ctx.restoreGState()

            let groveName = vintage ? "grove_dusk" : "grove_day"
            for side in [-1, 1] {
                let gx = tc + CGFloat((stop.isCity ? 400 : 224) * side) * ts
                let fx = (gx - 160) * 0.16 + gx - 76
                if fx + 152 >= leftEdge && fx <= rightEdge {
                    ctx.saveGState()
                    ctx.translateBy(x: fx, y: 0)
                    drawAtlas(ctx, name: groveName, index: stop.row * 2 + (side + 1) / 2, tileW: 152, x: 0)
                    ctx.restoreGState()
                }
            }
            drawWeather(ctx, stop: stop, coverage: cov, d: d)
        }

        let sx = route.x
        guard CGFloat(sx) >= leftEdge - 192 && CGFloat(sx) <= rightEdge + 192 else { return }
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(route.position - Float(sx)), y: 0)
        if stop.isCity {
            drawAtlas(ctx, name: vintage ? "terminal_dusk" : "terminal_day", index: stop.cityRow, tileW: 384, x: sx - 192)
        } else if stop.parade {
            drawAtlas(ctx, name: vintage ? "rason_dusk" : "rason_day", index: 0, tileW: 306, x: sx - 153)
        } else if stop.showpiece {
            drawAtlas(ctx, name: "showcase", index: 0, tileW: 306, x: sx - 153)
        } else if stop.restricted {
            drawAtlas(ctx, name: vintage ? "hwadae_dusk" : "hwadae_day", index: 0, tileW: 218, x: sx - 109)
            if sin(4.0 * d) > 0 { drawCross(ctx, x: sx - 84, y: 19, r: 2, argb: -39616) }
        } else {
            let idx = stop.size + (stop.ruin ? (stop.row % 3) * 5 : 0)
            let bldg = stop.ruin ? (vintage ? "weathered_dusk" : "weathered") : (vintage ? "station_dusk" : "station_day")
            drawAtlas(ctx, name: bldg, index: idx, tileW: 264, x: sx - 132)
            if stop.weather == .snow || stop.weather == .ice || stop.weather == .frost {
                drawAtlas(ctx, name: stop.ruin ? "weathered_snow" : "station_snow", index: idx, tileW: 264, x: sx - 132)
            }
        }
        if !stop.restricted {
            drawAtlas(ctx, name: vintage ? "emblems_dusk" : "emblems_day", index: stop.row, tileW: 264, x: sx - 132)
        }
        ctx.restoreGState()
    }

    private func drawWeather(_ ctx: CGContext, stop: RouteStop, coverage: Float, d: Double) {
        let a = UInt32(max(0, min(255, Int(220.0 * coverage))))
        let whiteSnow = Int32(bitPattern: (a << 24) | 0x00E7F6FF)
        switch stop.weather {
        case .snow, .ice, .frost:
            let cnt = stop.weather == .snow ? 68 : 25
            for i in 0..<cnt {
                let y = Int((Double(i * 37) + Double((i % 11) + 8) * d).truncatingRemainder(dividingBy: 95)) - 4
                let x = 336 - Int((Double(i * 47) + Double(stop.weather == .snow ? 28 : 16) * d + sin(Double(i) + 1.7 * d) * 4).truncatingRemainder(dividingBy: 352))
                let sz: CGFloat = i % 4 == 0 ? 2 : 1
                fillRect(ctx, x: CGFloat(x), y: CGFloat(y), w: sz, h: sz, argb: whiteSnow)
            }
        case .shower:
            let rainColor = Int32(bitPattern: (UInt32(136 * coverage) << 24) | 0x00BFFCFF)
            for i in 0..<48 {
                let y = Int((Double((i % 13) + 71) * d + Double(i * 37)).truncatingRemainder(dividingBy: 108))
                let x = 330 - Int((Double(i * 43) + 40.0 * d).truncatingRemainder(dividingBy: 340))
                strokeLine(ctx, x1: CGFloat(x), y1: CGFloat(y), x2: CGFloat(x - 2), y2: CGFloat(y + 4), argb: rainColor)
            }
        case .wind, .breeze:
            let spd: Double = stop.weather == .wind ? 97 : 46
            for i in 0..<12 {
                let x = 364 - Int((Double(i * 97) + spd * d).truncatingRemainder(dividingBy: 402))
                let y = (i * 7) % 56 + 8 + Int(sin(2.0 * d + Double(i)) * 4.0)
                fillRect(ctx, x: CGFloat(x), y: CGFloat(y), w: CGFloat(i % 5 + 5), h: 1, argb: whiteSnow)
            }
        default:
            break
        }
    }

    private func drawPlatformEdge(_ ctx: CGContext, route: RailRoute, stop: RouteStop) {
        let half = stop.halfPlatform
        let left = route.x - half
        let w = half * 2
        guard CGFloat(left) <= rightEdge && CGFloat(left + w) >= leftEdge else { return }
        if stop.ruin {
            fillRect(ctx, x: CGFloat(left), y: 133, w: CGFloat(w), h: 11, argb: -12896704)
            return
        }
        fillRect(ctx, x: CGFloat(left), y: 132, w: CGFloat(w), h: 12, argb: -15395019)
        fillRect(ctx, x: CGFloat(left + 1), y: 133, w: CGFloat(w - 2), h: 11, argb: vintage ? -6133131 : -7823944)
        fillRect(ctx, x: CGFloat(left + 1), y: 133, w: CGFloat(w - 2), h: 2, argb: -2613)
        fillRect(ctx, x: CGFloat(left + 2), y: 137, w: CGFloat(w - 4), h: 4, argb: -16061)
    }

    // MARK: - Rolling Stock & Custom Consists
    private func drawRollingStock(_ ctx: CGContext, d: Double, relSec: Double, fast: Bool, route: RailRoute?) {
        let baseImgName = train.imageName
        let runImgName: String = (train == .kiha ? kihaImage : (train.runImageName ?? baseImgName))
        let baseW = SpriteCache.shared.cgImage(baseImgName)?.width ?? 320
        let runW = SpriteCache.shared.cgImage(runImgName)?.width ?? baseW

        var xPos = Double(fast ? (292 - baseW) : (vintage ? 54 : -20)) + sin(d * 0.88) * Double(fast ? 13 : 19)
        let centerX = Double(320 - baseW) / 2.0
        if consist != nil || !fast {
            xPos = min(centerX, centerX * 2.0 - 5.0) + sin(d * 0.88) * max(4.0, min(19.0, centerX - 1.0))
        }
        if let route {
            let pull = Double(route.pullback())
            let targetPull = (Double(320 - baseW) * 0.3 - 128.0) + sin(0.88 * d) * 6.0
            xPos = xPos + (targetPull - xPos) * pull - Double(route.cameraLead)
            if departing {
                xPos = route.departureX(elapsedSec: relSec, base: xPos, trainWidth: baseW, extendedWidth: runW, panorama: Double(panorama))
            }
        }

        if let consist {
            drawCustomConsist(ctx, consist: consist, frontX: Float(xPos) + Float(baseW), d: d)
            return
        }

        let roundX = Int(xPos.rounded())
        vehicleDx = CGFloat(xPos - Double(roundX))
        ctx.saveGState()
        ctx.translateBy(x: vehicleDx, y: vehicleDy)

        let isIx = (train == .ix)
        if train.engineOffset > 0 {
            drawPlume(ctx, d: d, x: roundX + train.engineOffset + 100, y: 60 + (isIx ? 1 : 4))
        }
        let wheelDist = Double(fast ? 154 : 73) * d
        drawImage(ctx, name: runImgName, x: CGFloat(roundX + baseW - runW), y: 60)
        if isIx {
            drawCarriageWheels(ctx, x: roundX, y: 60, dist: wheelDist, count: 4)
        }
        if train.engineOffset > 0 {
            drawRods(ctx, x: roundX + train.engineOffset, y: 60, dist: wheelDist, isIx: isIx)
        }
        if (Int(3.0 * d) & 3) == 0 {
            drawCross(ctx, x: roundX + train.lampX, y: 60 + train.lampY, r: 3, argb: -32)
        }
        if !showLogo, let crew = train.crew {
            drawBubble(ctx, trainX: roundX, trainY: 60, crew: crew)
        }
        ctx.restoreGState()
    }

    private func drawCustomConsist(_ ctx: CGContext, consist: Consist, frontX: Float, d: Double) {
        struct PlacedCar {
            let car: ConsistCar
            let imageName: String
            let cropX: Int
            let width: Int
            let left: Int
            let engine: ReplayTrain?
        }
        var placed: [PlacedCar] = []
        var cursor = 0
        for i in 0..<consist.size {
            let car = consist.at(i)
            if car.isPowered, let eng = ReplayTrain(rawValue: car.rawValue) {
                let imgW = SpriteCache.shared.cgImage(eng.imageName)?.width ?? 160
                let crop = eng.headLeft
                let w = imgW - crop
                let left = cursor - w
                placed.append(PlacedCar(car: car, imageName: eng.imageName, cropX: crop, width: w, left: left, engine: eng))
                cursor = left - 4
            } else {
                let (imgName, w, crop): (String, Int, Int) = {
                    switch car {
                    case .coachMugunghwa: return ("mugunghwa_run", 161, i == consist.size - 1 ? 0 : 166)
                    case .coachBidulgi: return ("bidulgi_train_run", 183, i == consist.size - 1 ? 0 : 189)
                    case .coachSteam: return ("hachiroku_train", 141, 0)
                    case .coachIx: return ("ix_train", 82, (i & 1) * 82)
                    case .coal: return ("kiha_run", 82, 0)
                    case .iron: return ("kiha_iron", 82, 0)
                    case .limestone: return ("kiha_limestone", 82, 0)
                    default: return ("kiha_empty", 82, 0)
                    }
                }()
                let left = cursor - w
                placed.append(PlacedCar(car: car, imageName: imgName, cropX: crop, width: w, left: left, engine: nil))
                cursor = left - 4
            }
        }
        let clampedFocus = min(max(0, focusCarIndex), placed.count - 1)
        let focusCar = placed[clampedFocus]
        let actualFront: CGFloat = clampedFocus == 0
            ? CGFloat(frontX)
            : ((320.0 - panorama - CGFloat(focusCar.width)) * 0.5 - CGFloat(focusCar.left) + CGFloat(sin(0.88 * d) * 4.0))
        let roundFront = Int(actualFront.rounded())
        vehicleDx = actualFront - CGFloat(roundFront)

        ctx.saveGState()
        ctx.translateBy(x: vehicleDx, y: vehicleDy)
        for (idx, p) in placed.enumerated() {
            let x = roundFront + p.left
            if CGFloat(x) > rightEdge + 10 { continue }
            if CGFloat(x + p.width) < leftEdge - 2 { break }
            if idx + 1 < placed.count {
                fillRect(ctx, x: CGFloat(x - 4), y: 107, w: 6, h: 3, argb: -15722175)
            }
            let baseX = x - p.cropX
            if let eng = p.engine, eng.engineOffset > 0 {
                drawPlume(ctx, d: d + Double(idx) * 0.137, x: baseX + eng.engineOffset + 100, y: 60 + (eng == .ix ? 1 : 4))
            }
            drawSubImage(
                ctx,
                name: p.imageName,
                src: CGRect(x: p.cropX, y: 0, width: p.width, height: 60),
                dst: CGRect(x: x, y: 60, width: p.width, height: 60)
            )
            let wDist = 73.0 * d + Double(p.left)
            if let eng = p.engine {
                if eng.engineOffset > 0 {
                    drawRods(ctx, x: baseX + eng.engineOffset, y: 60, dist: wDist, isIx: eng == .ix)
                }
                if idx == 0 && (Int(3.0 * d) & 3) == 0 {
                    drawCross(ctx, x: baseX + eng.lampX, y: 60 + eng.lampY, r: 3, argb: -32)
                }
            } else if p.car == .coachIx {
                drawCarriageWheels(ctx, x: x, y: 60, dist: wDist, count: 2)
            }
        }
        ctx.restoreGState()
    }

    // MARK: - Workshop Depot Scene
    private func drawWorkshop(_ ctx: CGContext, d: Double) {
        let depotName = vintage ? "depot_evening" : "depot_day"
        ctx.saveGState()
        ctx.translateBy(x: -panorama / 2.0, y: 0)
        let tiles = Int(ceil(panorama / 640.0))
        for i in (-tiles)...tiles {
            drawImage(ctx, name: depotName, x: CGFloat(i * 320), y: 0)
        }
        let tImg = train.imageName
        let tw = SpriteCache.shared.cgImage(tImg)?.width ?? 233
        let tx = (320 - tw) / 2
        let ty = 57
        let craneX = Int((vintage ? 207.0 : 150.0) + sin(d * 0.63) * (vintage ? 81.0 : 99.0))
        let hookY = Int((cos(d * 1.26) + 1.0) * 10.0) + 32
        fillRect(ctx, x: CGFloat(craneX - 12), y: 13, w: 25, h: 12, argb: -15395019)
        fillRect(ctx, x: CGFloat(craneX - 10), y: 15, w: 21, h: 8, argb: -411341)
        fillRect(ctx, x: CGFloat(craneX - 3), y: 24, w: 1, h: CGFloat(hookY - 23), argb: -15395019)
        fillRect(ctx, x: CGFloat(craneX + 3), y: 24, w: 1, h: CGFloat(hookY - 23), argb: -15395019)
        fillRect(ctx, x: CGFloat(craneX - 5), y: CGFloat(hookY), w: 11, h: 7, argb: -15395019)

        vehicleDy = CGFloat(cos(d * 1.26) * 2.0)
        ctx.saveGState()
        ctx.translateBy(x: 0, y: vehicleDy)
        drawImage(ctx, name: tImg, x: CGFloat(tx), y: CGFloat(ty))
        if train.engineOffset > 0 {
            drawRods(ctx, x: tx + train.engineOffset, y: ty, dist: 9.0, isIx: train == .ix)
        }
        if vintage {
            drawBubble(ctx, trainX: tx, trainY: ty, crew: .shop)
        }
        ctx.restoreGState()

        let mechX = vintage ? 126 : 92
        drawImage(ctx, name: "mechanic", x: CGFloat(mechX), y: CGFloat(Int(sin(4.0 * d).rounded()) + 104))
        drawImage(ctx, name: "tools_cart", x: CGFloat(mechX - 34), y: 110)
        if d.truncatingRemainder(dividingBy: 2.7) < 1.75 {
            drawCross(ctx, x: mechX + 24, y: 119, r: (Int(15.0 * d) % 3) + 2, argb: -4468)
        }
        ctx.restoreGState()
    }

    // MARK: - Mechanical & Crew Details
    private func drawPlume(_ ctx: CGContext, d: Double, x: Int, y: Int) {
        for i in stride(from: 9, through: 0, by: -1) {
            let t = (1.06 * d + Double(i) * 0.1).truncatingRemainder(dividingBy: 1.0)
            let py = y - Int(49.0 * t + sin(10.0 * t + Double(i)) * 3.0)
            let px = x - Int(83.0 * t)
            let r = Int(8.0 * t) + 2
            let h = r / 2 + 2
            let alpha = UInt32((1.0 - t) * 230.0) << 24
            fillRect(ctx, x: CGFloat(px - r + 1), y: CGFloat(py - h), w: CGFloat(r * 2), h: CGFloat(h * 2), argb: Int32(bitPattern: alpha | 0x00FFD2BA))
            fillRect(ctx, x: CGFloat(px - r - 1), y: CGFloat(py - h + 2), w: CGFloat(r * 2 + 4), h: CGFloat(h * 2 - 3), argb: Int32(bitPattern: alpha | 0x00FFF8E2))
        }
    }

    private func drawRods(_ ctx: CGContext, x: Int, y: Int, dist: Double, isIx: Bool) {
        let radius = isIx ? 8 : 9
        let cy = y + 59 - radius
        let ang = dist / Double(radius)
        for w in 0..<3 {
            let cx = x + 35 + w * 20
            ctx.setFillColor(argbColor(-15197389))
            let r = CGFloat(radius) - 1.5
            ctx.fillEllipse(in: CGRect(x: CGFloat(cx) + 0.5 - r, y: CGFloat(cy) + 0.5 - r, width: r * 2, height: r * 2))
            for sp in 0..<4 {
                let sa = ang + Double(sp) * .pi / 4.0
                let dx = Int((Double(radius - 2) * cos(sa)).rounded())
                let dy = Int((Double(radius - 2) * sin(sa)).rounded())
                strokeLine(ctx, x1: CGFloat(cx - dx), y1: CGFloat(cy - dy), x2: CGFloat(cx + dx), y2: CGFloat(cy + dy), argb: -10129012)
            }
            fillRect(ctx, x: CGFloat(cx - 1), y: CGFloat(cy - 1), w: 3, h: 3, argb: -5654584)
        }
        let rx = x + 35 + Int((cos(ang) * 4.0).rounded())
        let ry = cy + Int((sin(ang) * 4.0).rounded())
        fillRect(ctx, x: CGFloat(rx), y: CGFloat(ry - 1), w: 41, h: 4, argb: -15395019)
        fillRect(ctx, x: CGFloat(rx), y: CGFloat(ry), w: 41, h: 2, argb: -3154191)
        strokeLine(ctx, x1: CGFloat(rx + 20), y1: CGFloat(ry), x2: CGFloat(rx + 59), y2: CGFloat(y + 48), argb: -2613)
    }

    private func drawCarriageWheels(_ ctx: CGContext, x: Int, y: Int, dist: Double, count: Int) {
        for sp in 0..<4 {
            let ang = dist / 8.0 + Double(sp) * .pi / 4.0
            let dx = Int((cos(ang) * 6.0).rounded())
            let dy = Int((sin(ang) * 6.0).rounded())
            for w in 0..<count {
                let cx = x + 18 + (w / 2) * 82 + (w % 2) * 40
                let cy = y + 51
                strokeLine(ctx, x1: CGFloat(cx - dx), y1: CGFloat(cy - dy), x2: CGFloat(cx + dx), y2: CGFloat(cy + dy), argb: -4425664)
                fillRect(ctx, x: CGFloat(cx - 1), y: CGFloat(cy - 1), w: 3, h: 3, argb: -604309)
            }
        }
    }

    private func drawBubble(_ ctx: CGContext, trainX: Int, trainY: Int, crew: CrewMotion) {
        bubbleTip = crew.tip
        bubbleX = trainX + crew.cabX - bubbleTip
        bubbleY = crew.top(trainY)
        let w = crew.width
        fillRect(ctx, x: CGFloat(bubbleX + 2), y: CGFloat(bubbleY), w: CGFloat(w - 4), h: 30, argb: -13231047)
        fillRect(ctx, x: CGFloat(bubbleX), y: CGFloat(bubbleY + 2), w: CGFloat(w), h: 26, argb: -13231047)
        fillRect(ctx, x: CGFloat(bubbleX + 2), y: CGFloat(bubbleY + 1), w: CGFloat(w - 4), h: 28, argb: -2081)
        fillRect(ctx, x: CGFloat(bubbleX + 1), y: CGFloat(bubbleY + 2), w: CGFloat(w - 2), h: 26, argb: -2081)
        // Pointer tail
        fillRect(ctx, x: CGFloat(bubbleX + bubbleTip - 2), y: CGFloat(bubbleY + 29), w: 5, h: 6, argb: -13231047)
        fillRect(ctx, x: CGFloat(bubbleX + bubbleTip - 1), y: CGFloat(bubbleY + 29), w: 3, h: 5, argb: -2081)
    }

    private func drawFaces(_ ctx: CGContext, timeMs: Int64, crew: CrewMotion, route: RailRoute?) {
        guard let sheet = SpriteCache.shared.cgImage("night_crew") else { return }
        let cell = sheet.width / 14
        let mood = route?.mood() ?? 0
        let wistful = route?.wistful() ?? false
        for slot in 0..<crew.count {
            let row = crew.first + slot
            let frame = crew.travelFace(slot: slot, timeMs: timeMs, mood: mood, wistful: wistful)
            let fx = bubbleX + 3 + slot * 26
            var fy = bubbleY + 3
            if frame == 3 || frame == 7 { fy -= 1 }
            drawSubImage(
                ctx,
                name: "night_crew",
                src: CGRect(x: frame * cell, y: row * cell, width: cell, height: cell),
                dst: CGRect(x: fx, y: fy, width: 24, height: 24)
            )
        }
    }
}
