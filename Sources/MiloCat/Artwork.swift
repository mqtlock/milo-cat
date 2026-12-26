import AppKit
import CatCore
import ImageIO
import UniformTypeIdentifiers

/// Pictures made from the sprites. Run as: MiloCat --icon out.png | --contact-sheet out.png | --hero out.gif | --poses out.png
@MainActor enum Artwork {
    static let makers: [String: @MainActor () -> [CGImage]] = [
        "--icon": { [Sprites.appIcon()] },
        "--contact-sheet": { [Sprites.contactSheet()] },
        "--hero": hero,
        "--poses": { [poses()] },
    ]
    private static let frameTime = 0.1

    static func write(_ images: [CGImage], to path: String) {
        let type = images.count > 1 ? UTType.gif : .png
        guard let out = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, type.identifier as CFString, images.count, nil) else {
            fatalError("cannot write \(path)")
        }
        CGImageDestinationSetProperties(out, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for i in images { CGImageDestinationAddImage(out, i, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: frameTime]] as CFDictionary) }
        guard CGImageDestinationFinalize(out) else { fatalError("cannot write \(path)") }
    }

    private static func color(_ hex: Int) -> CGColor {
        CGColor(srgbRed: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
    }

    private static func draw(_ a: Anim, _ frame: Int, in c: CGContext, feet: CGPoint, pixel: CGFloat) {
        let g = Sprites.clips[a]!.frames[frame], w = CGFloat(g.columns) * pixel, h = CGFloat(g.rows) * pixel
        c.draw(g.image, in: CGRect(x: feet.x - w / 2, y: feet.y - 2 * pixel, width: w, height: h))
    }

    /// Milo walks along a window, sits, blinks, flicks his tail, grooms and walks off.
    private static func hero() -> [CGImage] {
        let size = CGSize(width: 880, height: 300), top: CGFloat = 84, pixel: CGFloat = 2
        var script: [(Anim, Int, CGFloat)] = []
        func play(_ a: Anim, _ seconds: Double, _ from: CGFloat, _ to: CGFloat) {
            let n = Int(seconds / frameTime)
            for i in 0..<n { script.append((a, Sprites.clips[a]!.index(at: Double(i) * frameTime), from + (to - from) * CGFloat(i) / CGFloat(n))) }
        }
        play(.walk, 5.6, -100, 440); play(.sit, 0.8, 440, 440); play(.blink, 0.4, 440, 440); play(.sit, 0.6, 440, 440)
        play(.tailFlick, 1, 440, 440); play(.groom, 2, 440, 440); play(.sit, 0.5, 440, 440); play(.walk, 5.6, 440, 980)
        return script.map { a, f, x in
            let c = Sprites.canvas(Int(size.width), Int(size.height))
            c.setFillColor(color(0xE9B58C)); c.fill(CGRect(origin: .zero, size: size))
            c.setFillColor(color(0xF2CBA6)); c.fillEllipse(in: CGRect(x: 600, y: 90, width: 170, height: 170))
            c.setFillColor(color(0xFAF6F0))
            c.addPath(CGPath(roundedRect: CGRect(x: 60, y: -40, width: 760, height: top + 40), cornerWidth: 14, cornerHeight: 14, transform: nil)); c.fillPath()
            for (i, hex) in [0xE8695E, 0xE9B44C, 0x6BB26B].enumerated() {
                c.setFillColor(color(hex)); c.fillEllipse(in: CGRect(x: 78 + CGFloat(i) * 20, y: top - 26, width: 12, height: 12))
            }
            draw(a, f, in: c, feet: CGPoint(x: x, y: top), pixel: pixel)
            return c.makeImage()!
        }
    }

    private static func poses() -> CGImage {
        let show: [(Anim, Int, String)] = [
            (.sit, 0, "sit"), (.groom, 4, "groom"), (.stretch, 5, "stretch"), (.walk, 1, "walk"),
            (.run, 0, "run"), (.jump, 0, "jump"), (.stalk, 1, "stalk"), (.held, 1, "held"),
            (.dizzy, 1, "dizzy"), (.loaf, 0, "loaf"), (.sleep, 0, "sleep"), (.hotFan, 0, "too hot"),
        ]
        let w = 220, h = 196, c = Sprites.canvas(w * 4, h * 3)
        c.setFillColor(color(0xF4E9DD)); c.fill(CGRect(x: 0, y: 0, width: w * 4, height: h * 3))
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        c.interpolationQuality = .none
        for (i, (a, f, name)) in show.enumerated() {
            let x = CGFloat(i % 4 * w + w / 2), y = CGFloat((2 - i / 4) * h)
            draw(a, f, in: c, feet: CGPoint(x: x, y: y + 38), pixel: 2)
            let text = NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 15, weight: .medium), .foregroundColor: NSColor(cgColor: color(0x6B5546))!])
            text.draw(at: CGPoint(x: x - text.size().width / 2, y: y + 10))
        }
        return c.makeImage()!
    }
}
