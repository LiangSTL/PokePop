import Foundation
import ImageIO
import PetCore

/// A frame's transparent margins encode motion relative to the other frames.
final class SpriteFrame {
    private let image: CGImage
    private let scale: CGFloat
    let dx, dy: CGFloat
    private var cached: CGImage?

    init(_ image: CGImage, scale: CGFloat? = nil, dx: CGFloat = 0, dy: CGFloat = 0) {
        self.image = image
        self.scale = scale ?? Self.fit(width: CGFloat(image.width), height: CGFloat(image.height))
        self.dx = dx.rounded()
        self.dy = dy.rounded()
    }

    /// How tall it is drawn, in points.
    var height: CGFloat { CGFloat(image.height) * scale }

    static func fit(width: CGFloat, height: CGFloat) -> CGFloat {
        let fit = min(176 / width, 152 / height)
        return fit < 1 ? fit : min(4, floor(fit))
    }

    /// SwiftUI can smooth a resizable image during window compositing on Retina.
    func pixels() -> CGImage {
        if let cached { return cached }
        let w = Int(CGFloat(image.width) * scale * 2), h = Int(CGFloat(image.height) * scale * 2)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return image }
        ctx.interpolationQuality = .none
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        cached = ctx.makeImage()
        return cached ?? image
    }
}

private struct Strip {
    let sheet: SpriteSheet
    let frames: [SpriteFrame]

    init?(_ sheet: SpriteSheet, png: CGImage, facing: SpriteMotion.Facing) {
        guard sheet.accepts(width: png.width, height: png.height) else { return nil }
        let w = sheet.width, h = sheet.height
        let y = png.height == h ? 0 : facing.rawValue * h
        guard let row = png.cropping(to: CGRect(x: 0, y: y, width: png.width, height: h)),
              let mask = CGContext(data: nil, width: row.width, height: h, bitsPerComponent: 8,
                                   bytesPerRow: row.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                   bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let bytes = mask.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        mask.draw(row, in: CGRect(x: 0, y: 0, width: row.width, height: h))
        var boxes = [CGRect](repeating: .null, count: sheet.frameCount)
        for j in 0..<h {
            for i in 0..<row.width where bytes[(j * row.width + i) * 4 + 3] != 0 {
                boxes[i / w] = boxes[i / w].union(CGRect(x: i % w, y: j, width: 1, height: 1))
            }
        }
        guard let first = boxes.firstIndex(where: { !$0.isNull }) else { return nil }
        let bounds = boxes.reduce(CGRect.null) { $0.union($1) }
        let width = boxes.map(\.width).max()!, height = boxes.map(\.height).max()!
        let scale = SpriteFrame.fit(width: width, height: height)
        // Compress only excess travel. Keep the Pokémon at the same scale throughout a jump.
        let xScale = min(scale, (176 - width * scale) / max(1, bounds.width - width))
        let yScale = min(scale, (152 - height * scale) / max(1, bounds.height - height))
        var frames: [SpriteFrame] = []
        for (index, box) in boxes.enumerated() {
            let column = box.isNull ? first : index
            let b = boxes[column]
            guard let image = row.cropping(to: b.offsetBy(dx: CGFloat(column * w), dy: 0)) else { return nil }
            let dx = (b.midX - bounds.midX) * xScale
            let dy = (b.maxY - bounds.maxY) * yScale
            frames.append(SpriteFrame(image, scale: scale, dx: dx, dy: dy))
        }
        self.sheet = sheet
        self.frames = frames
    }

    func image(at time: Double) -> SpriteFrame { frames[sheet.column(at: time)] }
}

@MainActor final class SpriteArt {
    private static let cache: NSCache<NSString, SpriteArt> = {
        let cache = NSCache<NSString, SpriteArt>()
        cache.countLimit = 12
        return cache
    }()
    static func load(_ who: Companion) -> SpriteArt {
        let key = who.id as NSString
        if let art = cache.object(forKey: key) { return art }
        let art = SpriteArt(who)
        cache.setObject(art, forKey: key)
        if art.sheets.isEmpty { ArtDownload.ensure(who.id) }
        return art
    }
    /// Drops what was read before, so newly downloaded artwork shows on the next frame.
    static func forget(_ id: String) { cache.removeObject(forKey: id as NSString) }

    private let sprite, portrait: URL
    fileprivate let sheets: [String: SpriteSheet]
    private var strips: [String: Strip] = [:]
    private var portraits: [String: SpriteFrame] = [:]
    private var missing: Set<String> = []

    private init(_ who: Companion) {
        sprite = Catalog.root.appendingPathComponent("sprite/\(who.id)")
        portrait = Catalog.root.appendingPathComponent("portrait/\(who.id)")
        sheets = (try? SpriteSheet.read(Data(contentsOf: sprite.appendingPathComponent("AnimData.xml")))) ?? [:]
    }

    private func png(_ file: URL) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int, let h = info[kCGImagePropertyPixelHeight] as? Int,
              (1...16384).contains(w), (1...4096).contains(h), w * h <= 16_777_216 else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    private func strip(_ sheet: SpriteSheet, facing: SpriteMotion.Facing) -> Strip? {
        let key = "\(sheet.name)-\(facing.rawValue)"
        if let strip = strips[key] { return strip }
        guard !missing.contains(key) else { return nil }
        guard let image = png(sprite.appendingPathComponent("\(sheet.name)-Anim.png")),
              let strip = Strip(sheet, png: image, facing: facing) else {
            missing.insert(key)
            return nil
        }
        strips[key] = strip
        return strip
    }

    func fullBody(_ motion: SpriteMotion) -> SpriteFrame? {
        for action in motion.actions + ["Idle", "Walk", "Sleep"] {
            if let sheet = sheets[action], let strip = strip(sheet, facing: motion.facing) {
                return strip.image(at: motion.time)
            }
        }
        for name in sheets.keys.sorted() {
            if let sheet = sheets[name], let strip = strip(sheet, facing: .front) {
                return strip.image(at: motion.time)
            }
        }
        return nil
    }

    func frame(_ motion: SpriteMotion, expression: String) -> SpriteFrame? {
        if let frame = fullBody(motion) { return frame }
        return portraitFrame(expression)
    }

    func portraitFrame(_ expression: String) -> SpriteFrame? {
        for name in [expression, "Normal", "Happy", "Determined", "Worried", "Sad"] {
            if let image = portraits[name] { return image }
            if missing.contains(name) { continue }
            if let image = png(portrait.appendingPathComponent("\(name).png")) {
                let frame = SpriteFrame(image)
                portraits[name] = frame
                return frame
            }
            missing.insert(name)
        }
        return nil
    }
}
