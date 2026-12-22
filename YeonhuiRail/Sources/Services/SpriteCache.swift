import UIKit
import SwiftUI

final class SpriteCache {
    static let shared = SpriteCache()
    private var uiCache: [String: UIImage] = [:]
    private var cgCache: [String: CGImage] = [:]
    private let lock = NSLock()

    func uiImage(_ name: String) -> UIImage? {
        lock.lock()
        if let hit = uiCache[name] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Sprites")
            ?? Bundle.main.url(forResource: name, withExtension: "png")
        guard let url, let data = try? Data(contentsOf: url), let img = UIImage(data: data) else {
            return nil
        }

        lock.lock()
        uiCache[name] = img
        if let cg = img.cgImage { cgCache[name] = cg }
        lock.unlock()
        return img
    }

    func cgImage(_ name: String) -> CGImage? {
        lock.lock()
        if let hit = cgCache[name] {
            lock.unlock()
            return hit
        }
        lock.unlock()
        return uiImage(name)?.cgImage
    }

    func croppedCG(_ name: String, rect: CGRect) -> CGImage? {
        guard let cg = cgImage(name) else { return nil }
        return cg.cropping(to: rect)
    }

    func crewPortrait(_ row: Int, frame: Int = 13) -> UIImage? {
        guard let sheet = cgImage("night_crew") else { return nil }
        let cell = sheet.width / 14
        let rect = CGRect(x: frame * cell, y: row * cell, width: cell, height: cell)
        guard let cropped = sheet.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cropped)
    }

    func consistCarThumbnail(_ car: ConsistCar) -> UIImage? {
        let name: String
        let cropRect: CGRect?
        switch car {
        case .mugunghwa:
            name = "mugunghwa"
            cropRect = CGRect(x: 159, y: 0, width: 321 - 159, height: 60)
        case .bidulgi:
            name = "bidulgi_train"
            cropRect = CGRect(x: 183, y: 0, width: 307 - 183, height: 60)
        case .steam:
            name = "hachiroku_train"
            cropRect = CGRect(x: 148, y: 0, width: 343 - 148, height: 60)
        case .kiha:
            name = "kiha"
            cropRect = nil
        case .ix:
            name = "ix_train"
            cropRect = CGRect(x: 164, y: 0, width: 316 - 164, height: 60)
        case .coachMugunghwa:
            name = "mugunghwa_run"
            cropRect = CGRect(x: 0, y: 0, width: 161, height: 60)
        case .coachBidulgi:
            name = "bidulgi_train_run"
            cropRect = CGRect(x: 0, y: 0, width: 183, height: 60)
        case .coachSteam:
            name = "hachiroku_train"
            cropRect = CGRect(x: 0, y: 0, width: 141, height: 60)
        case .coachIx:
            name = "ix_train"
            cropRect = CGRect(x: 0, y: 0, width: 82, height: 60)
        case .coal:
            name = "kiha_run"
            cropRect = CGRect(x: 0, y: 0, width: 82, height: 60)
        case .iron:
            name = "kiha_iron"
            cropRect = CGRect(x: 0, y: 0, width: 82, height: 60)
        case .limestone:
            name = "kiha_limestone"
            cropRect = CGRect(x: 0, y: 0, width: 82, height: 60)
        case .empty:
            name = "kiha_empty"
            cropRect = CGRect(x: 0, y: 0, width: 82, height: 60)
        }
        guard let cg = cgImage(name) else { return nil }
        if let rect = cropRect, let cropped = cg.cropping(to: rect) {
            return UIImage(cgImage: cropped)
        }
        return UIImage(cgImage: cg)
    }
}

struct PixelSprite: View {
    let name: String
    let size: CGFloat

    var body: some View {
        if let img = SpriteCache.shared.uiImage(name) {
            Image(uiImage: img)
                .interpolation(.none)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
        } else {
            Color.clear.frame(width: size, height: size)
        }
    }
}
