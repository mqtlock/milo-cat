import CoreGraphics
import Foundation

public enum Anim: String, CaseIterable, Sendable {
    case sit, blink, tailFlick, groom, stretch, walk, run, jump, fall, land, held, dizzy, loaf, sleep
    case stalk, wiggle, rub, mouthOpen, chew, hot, hotFan
}

/// One pixel-art frame. Drawn in units of 48 x 38 with y growing downwards; `detail` is pixels per unit.
/// The cat faces right and its feet rest on the bottom of `groundRow`.
public struct Grid: Sendable {
    public static let width = 48, height = 38, groundRow = 36
    static let ground = Double(groundRow + 1)

    enum Ink: UInt8 {
        case clear, fur0, fur1, fur2, fur3, fur4, fur5
        case eye, eyeShade, pupil, nose, ear, mouth, light, star, whisker, outline
    }
    static let palette: [Ink: (UInt8, UInt8, UInt8, UInt8)] = [
        .clear: (0, 0, 0, 0),
        .fur0: (11, 11, 15, 255), .fur1: (19, 19, 25, 255), .fur2: (29, 29, 37, 255),
        .fur3: (43, 43, 54, 255), .fur4: (62, 63, 77, 255), .fur5: (88, 90, 106, 255),
        .eye: (248, 250, 252, 255), .eyeShade: (190, 197, 210, 255), .pupil: (8, 8, 12, 255),
        .nose: (142, 104, 112, 255), .ear: (92, 68, 78, 255), .mouth: (196, 92, 104, 255),
        .star: (236, 190, 84, 255),
        .light: (240, 238, 230, 255), .whisker: (205, 209, 220, 150), .outline: (222, 226, 238, 120),
    ]

    let detail: Double
    public let columns, rows: Int
    var ink: [Ink]

    init(detail: Double) {
        self.detail = detail
        columns = Int(Double(Grid.width) * detail); rows = Int(Double(Grid.height) * detail)
        ink = Array(repeating: .clear, count: columns * rows)
    }

    /// Calls `body` with each pixel index in a box and its centre in units.
    private func pixels(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ body: (Int, Double, Double) -> Void) {
        let c0 = max(0, Int(x0 * detail)), c1 = min(columns - 1, Int(x1 * detail) + 1)
        let r0 = max(0, Int(y0 * detail)), r1 = min(Int(Grid.ground * detail) - 1, Int(y1 * detail) + 1)
        guard c0 <= c1, r0 <= r1 else { return }
        for r in r0...r1 { for c in c0...c1 { body(r * columns + c, (Double(c) + 0.5) / detail, (Double(r) + 0.5) / detail) } }
    }

    private mutating func fill(_ x0: Double, _ y0: Double, _ x1: Double, _ y1: Double, _ color: Ink, _ inside: (Double, Double) -> Bool) {
        var hit: [Int] = []
        pixels(x0, y0, x1, y1) { i, x, y in if inside(x, y) { hit.append(i) } }
        for i in hit { ink[i] = color }
    }

    typealias Joint = (x: Double, y: Double, r: Double)

    /// A tapered body part along a smooth curve through the joints, lit from above.
    mutating func tube(_ j: [Joint], tone: Double = 0) {
        func at(_ i: Int) -> Joint { j[min(max(i, 0), j.count - 1)] }
        func curve(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ t: Double) -> Double {
            0.5 * (2 * b + (c - a) * t + (2 * a - 5 * b + 4 * c - d) * t * t + (3 * b - a - 3 * c + d) * t * t * t)
        }
        var depth: [Int: (Double, Double)] = [:] // pixel: how far inside, light
        for i in 0..<max(j.count - 1, 1) {
            let (a, b, c, d) = (at(i - 1), at(i), at(i + 1), at(i + 2))
            for s in 0...14 {
                let t = Double(s) / 14
                let x = curve(a.x, b.x, c.x, d.x, t), y = curve(a.y, b.y, c.y, d.y, t), r = max(b.r + (c.r - b.r) * t, 0.3)
                pixels(x - r, y - r, x + r, y + r) { i, px, py in
                    let nx = (px - x) / r, ny = (py - y) / r, inside = 1 - (nx * nx + ny * ny).squareRoot()
                    if inside > 0, inside > depth[i]?.0 ?? 0 { depth[i] = (inside, -ny * 0.85 + nx * 0.25) }
                }
            }
        }
        for (i, v) in depth { ink[i] = fur(1.9 + tone + v.1 * 1.9 * (1 - v.0 * 0.6), i) }
    }

    /// Light level to fur colour, with a light dither that reads as texture.
    private func fur(_ level: Double, _ i: Int) -> Ink {
        let c = i % columns, r = i / columns
        let v = level + ((c + r) % 2 == 0 ? 0.1 : -0.1)
        return Ink(rawValue: UInt8(min(max(v.rounded(), 0), 5)) + 1)!
    }

    enum Eyes { case open, half, closed, happy, dizzy, wide }
    enum Mouth { case shut, open, tongue }

    /// Three-quarter head centred at (x, y).
    mutating func head(_ hx: Double, _ hy: Double, _ eyes: Eyes = .open, _ mouth: Mouth = .shut) {
        let x = (hx * detail).rounded() / detail, y = (hy * detail).rounded() / detail // keeps both eyes identical
        for side in [-1.0, 1.0] {
            let bx = x + side * 3.0, by = y - 2.4, tipX = x + side * 5.1, tipY = y - 8.4
            func ear(_ grow: Double, _ px: Double, _ py: Double) -> Bool {
                let t = (py - tipY - grow * 1.6) / (by - tipY) // 0 at the tip, 1 at the base
                guard t >= 0, py <= by + 0.8, abs(px - x) < 5.8 || py < by - 1.5 else { return false }
                return abs(px - (tipX + (bx - tipX) * t)) <= 0.3 + (2.9 - grow) * t
            }
            var hit: [(Int, Bool)] = []
            pixels(x - 9, tipY, x + 9, by + 1) { i, px, py in if ear(0, px, py) { hit.append((i, ear(1.2, px, py))) } }
            for (i, inner) in hit { ink[i] = inner ? .ear : fur(side < 0 ? 2.6 : 3.1, i) }
        }
        tube([(x - 0.8, y - 0.2, 5.3), (x + 0.8, y - 0.2, 5.3)], tone: 0.25)
        tube([(x - 2.7, y + 1.4, 3.2), (x + 2.7, y + 1.4, 3.2)], tone: 0.2)
        tube([(x - 0.6, y + 2.9, 2.0), (x + 1.6, y + 2.9, 2.0)], tone: 0.75)

        let mid = x + 1 / detail // the face is turned slightly towards where it is going
        for side in [-1.0, 1.0] {
            let ex = mid + side * (3 * detail).rounded() / detail, ey = y, tilt = eyes == .half ? 0 : 0.14
            func lid(_ w: Double, _ up: Double, _ down: Double, _ px: Double, _ py: Double) -> Bool {
                let dx = (px - ex) / w, dy = py - ey + (px - ex) * side * tilt // outer corners tilt up
                return abs(dx) < 1 && dy > -up * (1 - dx * dx) && dy < down * (1 - dx * dx)
            }
            func stroke(_ curve: Double) {
                fill(ex - 2.2, ey - 2, ex + 2.2, ey + 2, .eyeShade) { px, py in
                    let dx = (px - ex) / 1.9
                    return abs(dx) < 1 && abs(py - (ey + 0.4 + curve * (1 - dx * dx))) < 0.3
                }
            }
            switch eyes {
            case .open, .wide, .half:
                let up = eyes == .half ? 0.6 : eyes == .wide ? 1.9 : 1.55, down = eyes == .wide ? 1.7 : 1.35, w = 2.05
                fill(ex - 3, ey - 3, ex + 3, ey + 3, .fur0) { lid(w + 0.45, up + 0.5, down + 0.5, $0, $1) }
                fill(ex - 3, ey - 3, ex + 3, ey + 3, .eye) { lid(w, up, down, $0, $1) }
                fill(ex - 3, ey - 3, ex + 3, ey - up * 0.45, .eyeShade) { lid(w, up, down, $0, $1) && $1 < ey - up * 0.5 }
                let pw = eyes == .wide ? 0.95 : 0.55
                fill(ex - 1, ey - 2, ex + 1.6, ey + 2, .pupil) { px, py in
                    let dx = (px - ex) / pw, dy = (py - ey) / 1.5
                    return dx * dx + dy * dy < 1 && lid(w, up, down, px, py)
                }
            case .closed: stroke(0.7)
            case .happy: stroke(-1.1)
            case .dizzy:
                fill(ex - 1.7, ey - 1.7, ex + 1.7, ey + 1.7, .eye) { px, py in
                    abs(abs(px - ex) - abs(py - ey)) < 0.36 && abs(px - ex) < 1.6
                }
            }
        }
        fill(mid - 1, y + 1.7, mid + 1, y + 2.8, .nose) { abs($0 - mid) < 0.85 - ($1 - y - 1.9) * 0.75 && $1 > y + 1.8 }
        switch mouth {
        case .shut:
            fill(mid - 2, y + 2.8, mid + 2, y + 4, .fur0) { px, py in abs(py - (y + 3.75 - abs(abs(px - mid) - 0.8) * 0.7)) < 0.27 && abs(px - mid) < 1.6 }
        case .open:
            fill(mid - 2.4, y + 2.6, mid + 2.4, y + 7, .mouth) { px, py in
                let dx = (px - mid) / 1.9, dy = (py - y - 4.4) / 1.9
                return dx * dx + dy * dy < 1
            }
            for side in [-1.0, 1.0] { fill(mid - 2, y + 2.8, mid + 2, y + 4.2, .light) { abs($0 - mid - side * 1.05) < 0.3 && $1 > y + 3 && $1 < y + 4 } }
        case .tongue:
            fill(mid - 1, y + 3.2, mid + 1, y + 5, .mouth) { abs($0 - mid) < 0.65 && $1 > y + 3.3 && $1 < y + 4.7 }
        }
        whiskers.append((x + 0.5, y + 2.6))
    }
    private var whiskers: [(Double, Double)] = []

    mutating func star(_ x: Double, _ y: Double) {
        fill(x - 2, y - 2, x + 2, y + 2, .star) { abs($0 - x) + abs($1 - y) < 1 || (abs($0 - x) < 0.28 && abs($1 - y) < 1.6) || (abs($1 - y) < 0.28 && abs($0 - x) < 1.6) }
    }

    /// A little paper fan with its centre at (x, y).
    mutating func paperFan(_ x: Double, _ y: Double) {
        fill(x - 4, y - 4, x + 4, y + 4, .light) { hypot($0 - x, $1 - y) < 3.4 }
        fill(x - 4, y - 4, x + 4, y + 4, .nose) { hypot($0 - x, $1 - y) < 3.4 && abs(sin(atan2($1 - y - 3, $0 - x + 2) * 9)) < 0.35 }
    }

    /// Adds the soft light outline, then whiskers on top.
    func finished() -> Grid {
        var out = self
        for r in 0..<rows { for c in 0..<columns where ink[r * columns + c] == .clear {
            let near = [(1, 0), (-1, 0), (0, 1), (0, -1)].contains { d in
                let x = c + d.0, y = r + d.1
                return x >= 0 && x < columns && y >= 0 && y < rows && ink[y * columns + x] != .clear
            }
            if near { out.ink[r * columns + c] = .outline }
        } }
        for (x, y) in whiskers { for side in [-1.0, 1.0] { for (k, slope) in [(0.0, -0.10), (1.0, 0.12)] {
            for s in 0..<Int(5.4 * detail) {
                let along = Double(s) / detail, px = x + side * (3.4 + along), py = y + k * 0.9 + slope * along + along * along * 0.018
                let c = Int(px * detail), r = Int(py * detail)
                if c >= 0, c < columns, r >= 0, r < rows { out.ink[r * columns + c] = .whisker }
            }
        } } }
        return out
    }

    /// Bounding box of the drawn pixels, in units.
    public var bounds: CGRect {
        var r = CGRect.null
        for i in ink.indices where ink[i] != .clear {
            r = r.union(CGRect(x: Double(i % columns) / detail, y: Double(i / columns) / detail, width: 1 / detail, height: 1 / detail))
        }
        return r
    }

    public var image: CGImage {
        var px = [UInt8]()
        px.reserveCapacity(ink.count * 4)
        for i in ink {
            let (r, g, b, a) = Grid.palette[i]!
            func pre(_ v: UInt8) -> UInt8 { UInt8(Int(v) * Int(a) / 255) }
            px += [pre(r), pre(g), pre(b), a]
        }
        return CGImage(
            width: columns, height: rows, bitsPerComponent: 8, bitsPerPixel: 32,
            bytesPerRow: columns * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: CGDataProvider(data: Data(px) as CFData)!, decode: nil,
            shouldInterpolate: false, intent: .defaultIntent)!
    }
}

public struct Clip: Sendable {
    public let frames: [Grid]
    public let fps: Double
    public let loops: Bool
    public var duration: Double { Double(frames.count) / fps }

    public func index(at t: Double) -> Int {
        let i = Int(max(0, t) * fps)
        return loops ? i % frames.count : min(i, frames.count - 1)
    }
}

public enum Sprites {
    /// Medium size; also the source of clip timing.
    public static let clips = render(detail: 2)

    /// One pixel is always one point, so larger cats get more detail rather than bigger pixels.
    public static func render(detail: Double) -> [Anim: Clip] {
        Dictionary(uniqueKeysWithValues: Anim.allCases.map { ($0, make($0, detail)) })
    }

    // MARK: Poses

    private static let far = -0.75 // legs on the far side are darker

    private static func paw(_ g: inout Grid, _ x: Double, _ y: Double, tone: Double) {
        g.tube([(x - 0.2, y, 1.3), (x + 1.5, y + 0.15, 1.25)], tone: tone + 0.5)
    }

    private static func hindLeg(_ g: inout Grid, hip: (Double, Double), foot: (Double, Double), tone: Double = 0) {
        let k = ((hip.0 + foot.0) / 2 + 2.2, (hip.1 + foot.1) / 2 - 0.6)
        g.tube([(hip.0, hip.1, 4.0), (k.0, k.1, 2.4), (foot.0 - 1.5, foot.1 - 3.4, 1.35), (foot.0, foot.1, 1.2)], tone: tone)
        paw(&g, foot.0, foot.1, tone: tone)
    }

    private static func frontLeg(_ g: inout Grid, shoulder: (Double, Double), foot: (Double, Double), tone: Double = 0) {
        let e = ((shoulder.0 + foot.0) / 2 - 0.7, (shoulder.1 + foot.1) / 2 - 0.3)
        g.tube([(shoulder.0, shoulder.1, 3.0), (e.0, e.1, 1.75), (foot.0 - 0.2, foot.1 - 2, 1.25), (foot.0, foot.1, 1.2)], tone: tone)
        paw(&g, foot.0, foot.1, tone: tone)
    }

    private static func sitBody(_ g: inout Grid, tail t: Double = 0, frontLegs: Bool = true) {
        g.tube([(12, 34.6, 1.9), (7, 35.6, 1.5), (4 - t * 0.4, 32, 1.4), (4.6 + t * 0.5, 27.5, 1.25), (7 + t, 24.5, 0.9)])
        if frontLegs { frontLeg(&g, shoulder: (26.5, 25), foot: (28.6, 35.4), tone: far) }
        g.tube([(15.5, 31.5, 5.4), (18, 28.6, 6.2), (22.4, 24, 5.2), (25.2, 20, 4.1), (26.6, 16.5, 3.5)])
        if frontLegs { frontLeg(&g, shoulder: (24.6, 25), foot: (25.6, 35.6)) }
        g.tube([(15.8, 30.6, 4.6), (18.4, 32.4, 3.8), (20, 34.4, 2.2)], tone: 0.35)
        paw(&g, 20.4, 35.6, tone: 0.1)
    }

    private static func sit(_ g: inout Grid, _ eyes: Grid.Eyes = .open, _ mouth: Grid.Mouth = .shut, tail: Double = 0, dx: Double = 0, dy: Double = 0) {
        sitBody(&g, tail: tail)
        g.head(28 + dx, 14 + dy, eyes, mouth)
    }

    /// Standing or moving; feet are far hind, near hind, far front, near front.
    private static func stand(_ g: inout Grid, feet f: [(Double, Double)], bob b: Double = 0, reach: Double = 0,
                              tail: [Grid.Joint], eyes: Grid.Eyes = .open) {
        hindLeg(&g, hip: (13, 24.5 + b), foot: f[0], tone: far)
        frontLeg(&g, shoulder: (28, 25 + b), foot: f[2], tone: far)
        g.tube([(10.5 - reach, 22.6 + b, 1.9)] + tail)
        g.tube([(11 - reach, 23.6 + b, 3.7), (15, 23 + b, 4.4), (21, 24 + b, 4.2), (26.5, 23 + b, 4.6), (30.5 + reach, 20 + b, 3.6), (33 + reach, 17.4 + b, 3.0)])
        hindLeg(&g, hip: (12.5, 24.5 + b), foot: f[1])
        frontLeg(&g, shoulder: (27, 25 + b), foot: f[3])
        g.head(35 + reach, 15 + b, eyes)
    }

    private static func crouch(_ g: inout Grid, sway: Double, step: Double, eyes: Grid.Eyes, lift: Double = 0) {
        g.tube([(8 + sway, 30.5, 1.9), (4, 34.4, 1.4), (2.6, 31.5, 1.2), (3 + sway, 28.5, 0.9)])
        hindLeg(&g, hip: (13 + sway, 30.5 - lift), foot: (15 - step, 35.6), tone: far)
        frontLeg(&g, shoulder: (28, 31 - lift), foot: (32 + step, 35.6), tone: far)
        g.tube([(10 + sway, 30.6 - lift, 4.0), (14 + sway, 28.6 - lift, 4.8), (21, 30.4 - lift, 4.2), (27, 29.6 - lift, 4.4), (31, 27.6 - lift, 3.3)])
        hindLeg(&g, hip: (12.5 + sway, 31 - lift), foot: (13 + step, 35.6))
        frontLeg(&g, shoulder: (26.5, 31 - lift), foot: (29 - step, 35.6))
        g.head(34.5, 25.4 - lift, eyes)
    }

    private static func flat(_ g: inout Grid, fan: Int?) {
        g.tube([(8, 34.8, 1.8), (4.6, 35.2, 1.4), (3, 32.6, 1.2), (4, 30, 0.9)])
        g.tube([(10, 33.4, 3.5), (16, 32.8, 4.2), (23, 33.2, 3.8), (28, 32, 3.4)])
        g.tube([(13, 33.4, 3.4), (10, 35.4, 1.5), (7, 35.7, 1.2)], tone: 0.3)
        g.tube([(24, 34.4, 2.2), (30, 35.6, 1.4), (35, 35.7, 1.2)], tone: 0.3)
        g.head(29.5, 28.6, .half, .tongue)
        if let fan {
            let tip = [(41.5, 24.0), (43.0, 26.6), (43.2, 29.6)][fan]
            g.tube([(33, 34, 1.9), (37, 34.4, 1.4), (39.6, 32.8, 1.3)], tone: 0.4)
            g.tube([(39.8, 32.6, 0.4), (tip.0, tip.1, 0.4)], tone: 1.5)
            g.paperFan(tip.0, tip.1)
        }
    }

    private static func make(_ a: Anim, _ detail: Double) -> Clip {
        func clip(_ fps: Double, _ loops: Bool, _ n: Int, _ draw: (inout Grid, Int) -> Void) -> Clip {
            Clip(frames: (0..<n).map { i in var g = Grid(detail: detail); draw(&g, i); return g.finished() }, fps: fps, loops: loops)
        }
        switch a {
        case .sit: return clip(12, false, 1) { g, _ in sit(&g) }
        case .blink:
            let e: [Grid.Eyes] = [.half, .closed, .closed, .half]
            return clip(12, false, 4) { g, i in sit(&g, e[i]) }
        case .tailFlick:
            let t: [Double] = [0, 1, 2.2, 3, 2, 0.5, -1, -2, -1.4, -0.5, 0.6, 0]
            return clip(12, false, t.count) { g, i in sit(&g, tail: t[i]) }
        case .groom:
            let lift = [0.0, 0.4, 1, 1.6, 2, 1.6, 1, 0.4]
            return clip(8, true, 8) { g, i in
                sitBody(&g, frontLegs: false)
                frontLeg(&g, shoulder: (24.6, 25), foot: (25.6, 35.6))
                g.head(28, 15 + lift[i] * 0.4, .closed, .tongue)
                g.tube([(26.5, 25.5, 2.8), (32, 27.5, 1.9), (33, 23.5, 1.4), (30.6, 21.6 - lift[i] * 0.8, 1.5)], tone: 0.5)
            }
        case .stretch:
            let d: [Double] = [0, 0.25, 0.5, 0.75, 1, 1, 1, 1, 1, 1, 0.75, 0.5, 0.25, 0]
            return clip(8, false, d.count) { g, i in
                let k = d[i]
                hindLeg(&g, hip: (13, 24), foot: (14, 35.6), tone: far)
                frontLeg(&g, shoulder: (28, 25 + k * 6), foot: (30 + k * 8, 35.6), tone: far)
                g.tube([(10.5, 22, 1.9), (6, 19, 1.5), (5, 14 - k * 2, 1.3), (7.5, 10 - k * 2, 0.9)])
                g.tube([(11, 23, 4), (15, 22, 4.5), (21, 24 + k * 3, 4.2), (26.5, 23.5 + k * 6.5, 4.3), (30.5, 20 + k * 9, 3.4)])
                hindLeg(&g, hip: (12.5, 24), foot: (11.5, 35.6))
                frontLeg(&g, shoulder: (27, 25 + k * 6), foot: (28 + k * 7, 35.6))
                g.head(35 - k, 15 + k * 13, k > 0.6 ? .closed : .half)
            }
        case .walk:
            return clip(10, true, 8) { g, i in
                let q = Double(i) / 8 * 2 * .pi
                func foot(_ x: Double, _ phase: Double) -> (Double, Double) {
                    let p = q + phase * 2 * .pi
                    return (x + 3.8 * cos(p), 35.6 - max(0, -2.4 * sin(p)))
                }
                stand(&g, feet: [foot(13, 0.5), foot(12, 0), foot(29, 0.25), foot(28, 0.75)], bob: 0.35 * cos(2 * q),
                      tail: [(6, 20.6, 1.6), (4 + 0.4 * sin(q), 15.5, 1.4), (5.6 + 0.8 * sin(q), 11, 1.0)])
            }
        case .run:
            let poses: [([(Double, Double)], Double, Double)] = [
                ([(6, 33), (4.5, 34.4), (37, 32), (39, 33.4)], 0, 1.6), ([(11, 35.2), (9, 35.6), (34, 35.2), (36, 35)], 0.8, 0.8),
                ([(20, 34.6), (18, 35.4), (23, 34.2), (25, 35.2)], -0.4, 0), ([(15, 35.4), (13, 35.6), (30, 31.6), (32, 33)], -1, 0.6),
            ]
            return clip(12, true, 4) { g, i in
                stand(&g, feet: poses[i].0, bob: poses[i].1 + 1, reach: poses[i].2,
                      tail: [(6, 23, 1.5), (3.4, 21.5 + Double(i % 2), 1.2), (2.4, 19 + Double(i % 2), 0.9)])
            }
        case .jump:
            return clip(12, false, 2) { g, i in
                let s = Double(i)
                g.tube([(10, 28, 1.9), (6, 31, 1.5), (3.6, 30, 1.3), (2.4, 27.4, 0.9)])
                hindLeg(&g, hip: (13, 28), foot: (8 - s, 34.4), tone: far)
                frontLeg(&g, shoulder: (29, 21), foot: (37, 20.4 - s), tone: far)
                g.tube([(11, 28.4, 3.8), (15, 26.4, 4.4), (21, 24, 4.1), (27, 20, 4.3), (30, 17, 3.3)])
                hindLeg(&g, hip: (12.6, 28.6), foot: (5.6 - s, 33.4))
                frontLeg(&g, shoulder: (28, 21.4), foot: (35.6, 23.6 - s))
                g.head(33.5, 12.4, .wide)
            }
        case .fall:
            return clip(8, true, 2) { g, i in
                let s = Double(i)
                stand(&g, feet: [(13 - s, 33.4), (9 - s, 34.6), (34 + s, 32.6), (30 + s, 34.4)], bob: -1.6,
                      tail: [(6.4, 17, 1.6), (6 + s, 12, 1.4), (8 + s * 1.6, 8, 1.0)], eyes: .wide)
            }
        case .land: return clip(12, false, 3) { g, i in crouch(&g, sway: 0, step: 1, eyes: .half, lift: Double(i) * 1.2) }
        case .held:
            return clip(6, true, 4) { g, i in
                let s = [0.0, 1, 0, -1][i]
                g.tube([(20.5, 29, 1.9), (15, 32, 1.5), (11 - s, 30, 1.3), (10 - s * 2, 26, 0.9)])
                g.tube([(25, 15, 3.4), (24.4, 19, 4.4), (24, 24, 5), (23.6, 28, 5)])
                for side in [-1.0, 1.0] {
                    g.tube([(23.8 + side * 3, 28.5, 3.4), (24 + side * 4.4 + s * 0.4, 32, 2), (24 + side * 3.6 + s * 0.8, 34.6, 1.5)], tone: 0.3)
                    g.tube([(24.6 + side * 2.6, 19, 2.4), (24.4 + side * 3.2, 22.4, 1.7), (24.4 + side * 1.9 + s * 0.4, 24.6, 1.5)], tone: 0.5)
                }
                g.head(24.5, 12, .wide)
            }
        case .dizzy:
            return clip(8, true, 8) { g, i in
                let p = Double(i) / 8 * 2 * .pi
                sit(&g, .dizzy, dx: sin(p) * 1.2, dy: 1.6)
                for k in 0..<3 {
                    let q = p + Double(k) * 2 * .pi / 3
                    g.star(28 + cos(q) * 10, 5 + sin(q) * 2.2)
                }
            }
        case .loaf:
            return clip(12, false, 1) { g, _ in
                g.tube([(10, 30.4, 5), (15, 29.2, 6.2), (22, 29.6, 6), (27, 28.6, 5), (29, 25.4, 3.8)])
                g.tube([(14, 32.4, 4.3), (24, 33.2, 3.7), (29, 33.6, 2.8)], tone: -0.1)
                g.tube([(8.6, 34, 1.9), (13, 35.6, 1.4), (19, 35.5, 1.3), (23, 34.8, 0.9)], tone: 0.7)
                g.head(31, 20.6, .half)
            }
        case .sleep:
            // Two slow breaths, then the last frame holds so rendering can stop.
            return clip(1.5, false, 5) { g, i in
                let b = i % 2 == 1 ? 0.5 : 0
                g.tube([(13, 31, 5), (17, 29 - b, 6.4 + b * 0.6), (24, 29 - b, 6.6 + b * 0.6), (30, 31, 5)])
                g.tube([(14, 32, 4.4), (17, 34, 2.6)], tone: 0.4)
                g.head(31, 29.6, .closed)
                g.tube([(10, 31.4, 2), (9, 34.4, 1.9), (15, 35.6, 1.5), (23, 35.6, 1.4), (28.5, 35.4, 1.1)], tone: 0.9)
            }
        case .stalk: return clip(6, true, 4) { g, i in crouch(&g, sway: 0, step: [0.0, 1.6, 0, -1.6][i], eyes: .wide) }
        case .wiggle: return clip(10, true, 4) { g, i in crouch(&g, sway: [0.0, 1, 0, -1][i], step: 0, eyes: .wide) }
        case .rub: return clip(3, true, 4) { g, i in sit(&g, .happy, tail: [0, 0.8, 1.6, 0.8][i], dx: [1.6, 2.4, 3, 2.4][i], dy: [0.2, 0.7, 1, 0.7][i]) }
        case .mouthOpen: return clip(12, false, 1) { g, _ in sit(&g, .wide, .open) }
        case .chew: return clip(6, true, 2) { g, i in sit(&g, .happy, i == 0 ? .shut : .tongue, dy: Double(i) * 0.6) }
        case .hot: return clip(12, false, 1) { g, _ in flat(&g, fan: nil) }
        case .hotFan: return clip(8, true, 4) { g, i in flat(&g, fan: [0, 1, 2, 1][i]) }
        }
    }

    // MARK: Pictures

    /// Head silhouette with see-through eyes, 15 x 12 pixels, for the menu bar.
    public static let menuIcon: CGImage = {
        let rows = [
            ".#...........#.", ".##.........##.", ".###.......###.", ".#############.", ".#############.", "###############",
            "##..#######..##", "##...#####...##", "###..#####..###", "#######.#######", ".#############.", "...#########...",
        ]
        let px = rows.joined().flatMap { [0, 0, 0, $0 == "#" ? 255 : 0] as [UInt8] }
        return CGImage(width: 15, height: 12, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: 60, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: CGDataProvider(data: Data(px) as CFData)!,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }()

    public static func canvas(_ w: Int, _ h: Int) -> CGContext {
        let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.interpolationQuality = .none
        return c
    }

    public static func appIcon() -> CGImage {
        let ctx = canvas(1024, 1024)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil))
        ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.70, blue: 0.50, alpha: 1)); ctx.fillPath()
        ctx.draw(clips[.sit]!.frames[0].image, in: CGRect(x: 180, y: 180, width: Grid.width * 16, height: Grid.height * 16))
        return ctx.makeImage()!
    }

    public static func contactSheet(detail: Double = 2) -> CGImage {
        let all = render(detail: detail), first = all[.sit]!.frames[0]
        let cols = all.values.map(\.frames.count).max()!, cw = first.columns * 2, ch = first.rows * 2
        let ctx = canvas(cw * cols, ch * Anim.allCases.count)
        for (r, a) in Anim.allCases.enumerated() {
            for c in 0..<cols {
                let v: CGFloat = (c + r) % 2 == 0 ? 0.92 : 0.12 // alternate light and dark backdrops
                let cell = CGRect(x: c * cw, y: ctx.height - (r + 1) * ch, width: cw, height: ch)
                ctx.setFillColor(CGColor(srgbRed: v, green: v, blue: v, alpha: 1)); ctx.fill(cell)
                let f = all[a]!.frames
                if c < f.count { ctx.draw(f[c].image, in: cell) }
            }
        }
        return ctx.makeImage()!
    }
}
