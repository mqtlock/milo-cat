import CoreGraphics

/// Cocoa coordinates throughout: origin at the bottom-left of the primary display, y up.
public struct ScreenInfo: Sendable, Equatable {
    public var frame, visible: CGRect
    /// Height of the camera housing area, 0 on displays without a notch.
    public var notch: CGFloat
    /// Horizontal extent of a bottom Dock, nil if there is none here.
    public var dock: ClosedRange<CGFloat>?
    public init(frame: CGRect, visible: CGRect, notch: CGFloat = 0, dock: ClosedRange<CGFloat>? = nil) {
        self.frame = frame; self.visible = visible; self.notch = notch; self.dock = dock
    }
}

public struct WindowInfo: Sendable, Equatable {
    public var id: Int
    public var frame: CGRect
    public init(id: Int, frame: CGRect) { self.id = id; self.frame = frame }
}

public struct Platform: Sendable, Equatable {
    /// Window number, or a negative number for the floor of a display.
    public var id: Int
    public var minX, maxX, y: CGFloat
    public init(id: Int, minX: CGFloat, maxX: CGFloat, y: CGFloat) { self.id = id; self.minX = minX; self.maxX = maxX; self.y = y }
    public var isFloor: Bool { id < 0 }
}

public enum Geometry {
    /// CGWindowList uses a top-left origin on the primary display; AppKit uses bottom-left.
    public static func cocoa(fromCG r: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }

    /// Fullscreen = a normal window covering a whole display. On a notched display it stops below
    /// the camera housing, where a zoomed window with a hidden Dock looks identical, except that
    /// fullscreen Spaces have no Dock window.
    public static func isFullscreen(_ window: CGRect, on s: ScreenInfo, dockWindowPresent: Bool) -> Bool {
        guard window.minX <= s.frame.minX + 1, window.maxX >= s.frame.maxX - 1, window.minY <= s.frame.minY + 1 else { return false }
        if window.maxY >= s.frame.maxY - 1 { return true }
        return s.notch > 0 && !dockWindowPresent && window.maxY >= s.frame.maxY - s.notch - 8
    }

    /// Launch velocity for a ballistic hop that peaks `clearance` above the higher end.
    public static func hop(from a: CGPoint, to b: CGPoint, gravity g: CGFloat, clearance: CGFloat) -> CGVector {
        let peak = max(a.y, b.y) + clearance
        let up = (2 * (peak - a.y) / g).squareRoot(), down = (2 * (peak - b.y) / g).squareRoot()
        return CGVector(dx: (b.x - a.x) / (up + down), dy: g * up)
    }
}

public struct World: Sendable {
    public private(set) var screens: [ScreenInfo] = []
    public private(set) var platforms: [Platform] = []
    /// Top-left corner of each window, for riding along when it moves.
    public private(set) var origins: [Int: CGPoint] = [:]

    public init() {}

    /// `windows` must be ordered front to back.
    public init(screens: [ScreenInfo], windows: [WindowInfo], headroom: CGFloat, minWidth: CGFloat = 80) {
        self.screens = screens
        for (i, s) in screens.enumerated() {
            let id = -(i * 3 + 1), v = s.visible
            if let d = s.dock {
                platforms.append(Platform(id: id, minX: d.lowerBound, maxX: d.upperBound, y: v.minY))
                platforms.append(Platform(id: id - 1, minX: v.minX, maxX: d.lowerBound, y: s.frame.minY))
                platforms.append(Platform(id: id - 2, minX: d.upperBound, maxX: v.maxX, y: s.frame.minY))
            } else {
                platforms.append(Platform(id: id, minX: v.minX, maxX: v.maxX, y: v.minY))
            }
        }
        for (n, w) in windows.enumerated() {
            origins[w.id] = CGPoint(x: w.frame.minX, y: w.frame.maxY)
            let y = w.frame.maxY
            for s in screens where y > s.visible.minY + 20 && y + headroom <= s.visible.maxY {
                var spans = [(max(w.frame.minX, s.visible.minX), min(w.frame.maxX, s.visible.maxX))]
                for f in windows[..<n] where f.frame.minY < y && f.frame.maxY > y {
                    spans = spans.flatMap { [($0.0, min($0.1, f.frame.minX)), (max($0.0, f.frame.maxX), $0.1)] }
                }
                platforms += spans.filter { $0.1 - $0.0 >= minWidth }.map { Platform(id: w.id, minX: $0.0, maxX: $0.1, y: y) }
            }
        }
    }

    public func screen(at p: CGPoint) -> ScreenInfo? {
        screens.first { $0.frame.insetBy(dx: -1, dy: -1).contains(p) }
    }

    public func nearestScreen(to p: CGPoint) -> ScreenInfo? {
        func gap(_ r: CGRect) -> CGFloat {
            hypot(max(r.minX - p.x, 0, p.x - r.maxX), max(r.minY - p.y, 0, p.y - r.maxY))
        }
        return screens.min { gap($0.frame) < gap($1.frame) }
    }

    public func platform(_ id: Int, at x: CGFloat) -> Platform? {
        platforms.first { $0.id == id && $0.minX - 2 <= x && x <= $0.maxX + 2 }
    }

    /// Highest surface at or below the point; if there is none, the floor of the nearest display.
    public func surface(below p: CGPoint) -> Platform? {
        guard let s = nearestScreen(to: p) else { return nil }
        let x = min(max(p.x, s.visible.minX), s.visible.maxX)
        let here = platforms.filter { $0.minX <= x && x <= $0.maxX && $0.y >= s.frame.minY && $0.y <= s.frame.maxY }
        return here.filter { $0.y <= p.y + 1 }.max { $0.y < $1.y } ?? here.filter(\.isFloor).min { $0.y < $1.y }
    }
}
