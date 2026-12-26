import CoreGraphics
import Testing
@testable import CatCore

let laptop = ScreenInfo(frame: CGRect(x: 0, y: 0, width: 1512, height: 982), visible: CGRect(x: 0, y: 89, width: 1512, height: 860),
                        notch: 32, dock: 300...1200)

@Suite struct GeometryTests {
    @Test func convertsTopLeftToBottomLeft() {
        #expect(Geometry.cocoa(fromCG: CGRect(x: 155, y: 163, width: 860, height: 499), primaryHeight: 982) == CGRect(x: 155, y: 320, width: 860, height: 499))
        // A display above the primary has negative CG y, one below has y past the primary height.
        #expect(Geometry.cocoa(fromCG: CGRect(x: 0, y: -1080, width: 1920, height: 1080), primaryHeight: 982).minY == 982)
        #expect(Geometry.cocoa(fromCG: CGRect(x: 0, y: 982, width: 100, height: 200), primaryHeight: 982).minY == -200)
    }

    @Test func fullscreenDetection() {
        // Values measured on macOS 27.3 with a 14" MacBook Pro.
        let below = CGRect(x: 0, y: 0, width: 1512, height: 949)
        #expect(Geometry.isFullscreen(below, on: laptop, dockWindowPresent: false))
        #expect(!Geometry.isFullscreen(below, on: laptop, dockWindowPresent: true)) // zoomed, Dock hidden
        #expect(Geometry.isFullscreen(laptop.frame, on: laptop, dockWindowPresent: true)) // borderless game
        #expect(!Geometry.isFullscreen(CGRect(x: 0, y: 90, width: 1512, height: 859), on: laptop, dockWindowPresent: false))
        #expect(!Geometry.isFullscreen(CGRect(x: 0, y: 0, width: 756, height: 949), on: laptop, dockWindowPresent: false))
    }

    @Test func windowTopsAreClippedByWindowsInFront() {
        let front = WindowInfo(id: 1, frame: CGRect(x: 400, y: 200, width: 300, height: 500))
        let back = WindowInfo(id: 2, frame: CGRect(x: 100, y: 200, width: 1000, height: 300))
        let w = World(screens: [laptop], windows: [front, back], headroom: 60)
        #expect(w.platforms.filter { $0.id == 1 } == [Platform(id: 1, minX: 400, maxX: 700, y: 700)])
        #expect(w.platforms.filter { $0.id == 2 } == [Platform(id: 2, minX: 100, maxX: 400, y: 500), Platform(id: 2, minX: 700, maxX: 1100, y: 500)])
    }

    @Test func noPlatformUnderTheMenuBarOrOffscreen() {
        let zoomed = WindowInfo(id: 1, frame: CGRect(x: 0, y: 89, width: 1512, height: 860))
        let offscreen = WindowInfo(id: 2, frame: CGRect(x: 1480, y: 200, width: 600, height: 400))
        let w = World(screens: [laptop], windows: [zoomed, offscreen], headroom: 60)
        #expect(w.platforms.allSatisfy { $0.isFloor })
    }

    @Test func floorHasDockAndBottomEdges() {
        let w = World(screens: [laptop], windows: [], headroom: 60)
        #expect(w.surface(below: CGPoint(x: 700, y: 500))?.y == 89)
        #expect(w.surface(below: CGPoint(x: 50, y: 500))?.y == 0)
        #expect(w.surface(below: CGPoint(x: 1400, y: 500))?.y == 0)
    }

    @Test func multipleDisplays() {
        let left = ScreenInfo(frame: CGRect(x: -1920, y: -100, width: 1920, height: 1080), visible: CGRect(x: -1920, y: -100, width: 1920, height: 1050))
        let w = World(screens: [laptop, left], windows: [WindowInfo(id: 9, frame: CGRect(x: -1000, y: 0, width: 500, height: 400))], headroom: 60)
        #expect(w.surface(below: CGPoint(x: -800, y: 800))?.id == 9)
        #expect(w.surface(below: CGPoint(x: -100, y: 800))?.y == -100)
        #expect(w.surface(below: CGPoint(x: 9000, y: 500))?.isFloor == true)
        #expect(Set(w.platforms.map(\.id)).count == w.platforms.count)
    }

    @Test func hopReachesItsTarget() {
        let a = CGPoint(x: 100, y: 89), b = CGPoint(x: 400, y: 300), g: CGFloat = 1800
        let v = Geometry.hop(from: a, to: b, gravity: g, clearance: 30)
        let t = (b.x - a.x) / v.dx
        #expect(abs(a.y + v.dy * t - g * t * t / 2 - b.y) < 0.001)
    }
}
