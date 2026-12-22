import Foundation

struct CrewMotion: Equatable {
    static let frames = 14
    static let faceSize = 24
    static let bubbleHeight = 30
    static let tailHeight = 7

    let first: Int
    let count: Int
    let cabX: Int
    let cabY: Int
    let width: Int
    let tip: Int

    static let express = CrewMotion(first: 0, count: 3, cabX: 229, cabY: 3)
    static let local = CrewMotion(first: 3, count: 2, cabX: 193, cabY: 6)
    static let shop = CrewMotion(first: 5, count: 2, cabX: 24, cabY: 3)
    static let ix = CrewMotion(first: 5, count: 2, cabX: 184, cabY: 3)

    private static let delays = [280, 980, 1640, 450, 1280, 300, 1410]
    private static let reactions = [4, 3, 5, 6, 4, 3, 7]

    init(first: Int, count: Int, cabX: Int, cabY: Int) {
        self.first = first
        self.count = count
        self.cabX = cabX
        self.cabY = cabY
        self.width = count * 24 + 6 + (count - 1) * 2
        self.tip = self.width - 9
    }

    static func approachZoom(_ dist: Float) -> Float {
        RailRoute.ease(dist / 18.0)
    }

    static func expression(crewIndex i: Int, timeMs j: Int64) -> Int {
        guard i >= 0 && i < delays.count else { return 0 }
        let dt = j - Int64(delays[i])
        if dt < 0 { return 0 }
        let period = Int64(i * 113 + 7690)
        let phase = Int(dt % period)
        if phase < 590 {
            let r = reactions[i]
            if r == 5 && phase >= 180 && phase < 340 { return 0 }
            if r == 7 && phase >= 360 { return 3 }
            return r
        }
        let blink = phase - (i * 47 + 930)
        if blink >= 0 && blink < 224 {
            return (blink < 56 || blink >= 168) ? 1 : 2
        }
        if phase >= 2020 && phase < 2560 { return 6 }
        if phase >= 3380 && phase < 3880 && i % 2 == 0 { return 3 }
        if phase >= 5850 && phase < 6350 && (phase - 5850) % 300 < 175 && i % 2 != 0 { return 5 }
        if phase >= 4720 && phase < 4930 {
            return (phase < 4770 || phase >= 4880) ? 1 : 2
        }
        return 0
    }

    static func hearts(crewIndex i: Int, mood: Int) -> Bool {
        (i == 5 && mood == 1) || (i == 0 && mood == 2)
    }

    static func nod(timeMs j: Int64) -> Float {
        let mod = ((j % 13500) + 13500) % 13500
        let t = mod - 4200
        if t <= 0 || t >= 2900 { return 0 }
        return RailRoute.ease(Float(t) / 650.0) * RailRoute.ease(Float(2900 - t) / 450.0)
    }

    func approachTip(_ avail: Int) -> Int {
        max(8, min(tip, avail - 4))
    }

    func expressionAt(slot: Int, timeMs j: Int64) -> Int {
        let idx = first + slot
        if idx == 5 && self != .shop { return 3 }
        return Self.expression(crewIndex: idx, timeMs: j)
    }

    func left(_ trainX: Int) -> Int { cabX + trainX - tip }
    func top(_ trainY: Int) -> Int { cabY + trainY - Self.bubbleHeight - Self.tailHeight }

    func travelFace(slot: Int, timeMs j: Int64, mood: Int, wistful: Bool) -> Int {
        let idx = first + slot
        if mood == 3 { return idx == 5 ? 10 : 9 }
        if mood == 1 && idx == 0 && wistful { return 8 }
        if mood == 2 && idx == 0 { return 11 }
        if mood != 0 { return 3 }
        if idx == 3 {
            let n = Self.nod(timeMs: j)
            if n > 0 { return n > 0.36 ? 12 : 1 }
        }
        return expressionAt(slot: slot, timeMs: j)
    }
}
