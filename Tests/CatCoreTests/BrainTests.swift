import CoreGraphics
import Testing
@testable import CatCore

@Suite struct BrainTests {
    let floor = World(screens: [laptop], windows: [], headroom: 60)
    func world(_ frame: CGRect) -> World { World(screens: [laptop], windows: [WindowInfo(id: 7, frame: frame)], headroom: 60) }
    let win = CGRect(x: 300, y: 200, width: 700, height: 400)

    func cat(at p: CGPoint = CGPoint(x: 700, y: 89), in w: World, seed: UInt64 = 1) -> Brain {
        var b = Brain(at: p, scale: 2, seed: seed); b.place(in: w); return b
    }
    @discardableResult
    func run(_ b: inout Brain, _ seconds: Double, _ s: Senses, _ w: World, dt: Double = 1.0 / 30, until: (Brain) -> Bool = { _ in false }) -> Bool {
        for _ in 0..<Int(seconds / dt) { b.update(dt, s, w); if until(b) { return true } }
        return false
    }

    @Test(arguments: Activity.allCases) func calmAtLeast80Percent(_ a: Activity) {
        let w = world(win)
        for seed in 1...4 as ClosedRange<UInt64> {
            var b = cat(in: w, seed: seed), s = Senses(), calm = 0, total = 0, longest = 0.0, burst = 0.0
            s.activity = a
            for _ in 0..<(4 * 3600 * 10) {
                b.update(0.1, s, w); total += 1
                if b.isCalm { calm += 1; burst = 0 } else { burst += 0.1; longest = max(longest, burst) }
            }
            #expect(Double(calm) / Double(total) > 0.8, "\(a) seed \(seed)")
            #expect(Double(calm) / Double(total) < 0.9999, "never moved")
            #expect(longest < 20, "\(a) burst of \(longest) s")
        }
    }

    @Test func staysInsideTheDisplay() {
        let w = world(win)
        for seed in 1...6 as ClosedRange<UInt64> {
            var b = cat(in: w, seed: seed), s = Senses(); s.activity = .playful
            for _ in 0..<60_000 {
                b.update(1.0 / 15, s, w)
                #expect(laptop.frame.insetBy(dx: -1, dy: -1).contains(b.pos))
                #expect(b.pos.y + 60 <= laptop.visible.maxY + 60)
            }
        }
    }

    /// Every hop must end on the surface it aimed at (a hop off the Dock may clip its corner).
    @Test func hopsLandWhereTheyAim() {
        let w = world(CGRect(x: 150, y: 120, width: 1200, height: 182))
        var hops = 0, onWindow = 0
        for seed in 1...10 as ClosedRange<UInt64> {
            var b = cat(in: w, seed: seed), s = Senses(), aim: Int?; s.activity = .playful; s.cursorPlay = false
            b.restScale = 0.02
            for _ in 0..<(300 * 30) {
                b.update(1.0 / 30, s, w)
                if case .jump(let id) = b.state { aim = id }
                else if let a = aim { hops += 1; aim = nil; #expect(b.support == a || (a < 0 && (b.support ?? 0) < 0), "seed \(seed) aimed \(a), \(b.state) at \(b.pos)") }
                if b.support == 7 { onWindow += 1 }
            }
        }
        #expect(hops > 20 && onWindow > 9_000)
    }

    @Test func ridesMovingWindow() {
        var b = cat(at: CGPoint(x: 600, y: 700), in: world(win)); let s = Senses()
        #expect(b.support == 7 && b.pos.y == 600)
        b.update(0.03, s, world(win.offsetBy(dx: 40, dy: 25)))
        #expect(b.support == 7 && b.pos == CGPoint(x: 640, y: 625))
    }

    @Test func fallsWhenWindowClosesAndLandsOnItsFeet() {
        var b = cat(at: CGPoint(x: 600, y: 700), in: world(win)); let s = Senses()
        b.update(0.03, s, floor)
        #expect(b.state == .fall)
        let landed = run(&b, 3, s, floor) { $0.state == .land }; #expect(landed)
        #expect(b.pos.y == 89)
        run(&b, 1, s, floor)
        #expect(b.state == .sit)
    }

    @Test func fallsWhenItsSpotGetsCovered() {
        let cover = WindowInfo(id: 8, frame: CGRect(x: 500, y: 300, width: 300, height: 500))
        var b = cat(at: CGPoint(x: 600, y: 700), in: world(win))
        b.update(0.03, Senses(), World(screens: [laptop], windows: [cover, WindowInfo(id: 7, frame: win)], headroom: 60))
        #expect(b.state == .fall)
    }

    @Test func hardThrowMakesItDizzyGentleDropDoesNot() {
        for (v, dizzy) in [(CGVector(dx: 2200, dy: 500), true), (CGVector(dx: 100, dy: 50), false)] {
            var b = cat(in: floor); b.grab(); b.drag(to: CGPoint(x: 700, y: 500)); #expect(b.state == .held)
            b.release(velocity: v)
            let got = run(&b, 6, Senses(), floor) { $0.state == .dizzy }; #expect(got == dizzy)
            run(&b, 5, Senses(), floor)
            #expect(b.isCalm && laptop.frame.contains(b.pos))
        }
    }

    @Test func throwsNeverEscape() {
        for i in 0..<200 {
            var b = cat(in: world(win), seed: UInt64(i)); b.grab(); b.drag(to: CGPoint(x: Double(i * 7 % 1500), y: Double(i * 13 % 900)))
            b.release(velocity: CGVector(dx: Double(i * 997 % 8000) - 4000, dy: Double(i * 769 % 8000) - 4000))
            run(&b, 12, Senses(), world(win), dt: 1.0 / 20)
            #expect(b.support != nil && laptop.frame.insetBy(dx: -1, dy: -1).contains(b.pos), "throw \(i)")
        }
    }

    @Test func sleepsWhenIdleOrNapping() {
        var idle = Senses(); idle.idle = 200
        var nap = Senses(); nap.nap = true
        for s in [idle, nap] {
            var b = cat(in: floor); run(&b, 60, s, floor)
            #expect(b.state == .sleep)
            #expect(b.frameInterval == nil, "a settled sleeper needs no frames")
        }
    }

    @Test func movesAwayFromCursorWhileTyping() {
        var b = cat(in: floor), s = Senses(); s.typedAgo = 0.5; s.cursor = CGPoint(x: 720, y: 110)
        run(&b, 15, s, floor)
        #expect(abs(b.pos.x - 720) > 200)
        #expect(b.isCalm)
    }

    /// Runs until a stalk starts, or the time is up.
    func stalks(_ s: Senses, hours: Double) -> [Double] {
        var b = cat(in: floor), t = 0.0, out: [Double] = [], was = false
        while t < hours * 3600 {
            var now = s; now.cursor = CGPoint(x: b.pos.x < 750 ? b.pos.x + 200 : b.pos.x - 200, y: 150)
            b.update(0.1, now, floor); t += 0.1
            var is_ = false; if case .stalk = b.state { is_ = true }
            if is_ && !was { out.append(t) }
            was = is_
        }
        return out
    }

    @Test func pouncesAtMostEveryTenMinutes() {
        var s = Senses(); s.activity = .playful
        let t = stalks(s, hours: 6)
        #expect(t.count > 3)
        #expect(t.first! >= 600)
        #expect(zip(t, t.dropFirst()).allSatisfy { $1 - $0 >= 600 })
    }

    @Test func neverPouncesWhenTypingDraggingOrOff() {
        var a = Senses(), b = Senses(), c = Senses(), d = Senses()
        a.typedAgo = 1; b.mouseDown = true; c.cursorPlay = false; d.lowBattery = true
        for var s in [a, b, c, d] { s.activity = .playful; #expect(stalks(s, hours: 2).isEmpty) }
    }

    @Test func slowRubbingMakesItLeanInFastSwipesDoNot() {
        for (speed, happy) in [(120.0, true), (2000.0, false)] {
            var b = cat(in: floor), s = Senses(), x = 0.0, dir = 1.0, rubbed = false
            for _ in 0..<60 {
                x += dir * speed / 12; if abs(x) > 24 { dir = -dir }
                s.cursor = CGPoint(x: b.pos.x + x, y: b.pos.y + 30)
                b.update(1.0 / 12, s, floor); rubbed = rubbed || b.state == .rub
            }
            #expect(rubbed == happy)
        }
    }

    @Test func reactsToHeatAndPower() {
        var b = cat(in: floor), s = Senses(); s.cpuHot = true
        b.update(0.1, s, floor); #expect(b.state == .hot)
        s.cpuHot = false; b.update(0.1, s, floor); #expect(b.state == .sit)
        s.justPluggedIn = true; b.update(0.1, s, floor); #expect(b.state == .stretch)
    }

    @Test func reduceMotionNeverMovesOrAnimates() {
        let w = world(win)
        var b = cat(in: w), s = Senses(); s.reduceMotion = true; s.activity = .playful; s.cpuHot = false
        for _ in 0..<72_000 { b.update(0.1, s, w); #expect(b.isCalm && b.frameInterval == nil && b.frame == 0) }
        var r = cat(at: CGPoint(x: 600, y: 700), in: w)
        r.update(0.1, s, floor) // window closes: it is simply on the floor
        #expect(r.isCalm && r.pos.y == 89)
    }

    @Test func survivesDisplayBeingUnplugged() {
        let ext = ScreenInfo(frame: CGRect(x: 1512, y: 0, width: 1920, height: 1080), visible: CGRect(x: 1512, y: 0, width: 1920, height: 1055))
        var b = cat(at: CGPoint(x: 2500, y: 500), in: World(screens: [laptop, ext], windows: [], headroom: 60))
        #expect(b.pos.x == 2500)
        b.update(0.1, Senses(), floor)
        #expect(laptop.frame.contains(b.pos) && b.support != nil)
    }

    @Test func opensMouthOnlyWhenGrounded() {
        var b = cat(in: floor), s = Senses(); s.fileDrag = true; s.mouseDown = true
        let opened = b.openMouth(); #expect(opened); b.update(0.1, s, floor); #expect(b.state == .mouthOpen)
        b.chew(); #expect(b.state == .chew)
        b.grab(); let midair = b.openMouth(); #expect(!midair)
    }

    @Test func everyAnimationDrawsInsideItsCanvas() {
        for (a, c) in Sprites.clips {
            #expect(!c.frames.isEmpty)
            for f in c.frames { #expect(f.bounds.width > 20 && f.bounds.maxY >= 35, "\(a)") }
        }
    }
}
