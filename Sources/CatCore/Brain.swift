import CoreGraphics

public enum Activity: String, CaseIterable, Sendable {
    case lazy, normal, playful
    var rest: ClosedRange<Double> { switch self { case .lazy: 240...480; case .normal: 120...300; case .playful: 60...150 } }
    var moves: ClosedRange<Int> { switch self { case .lazy: 1...2; case .normal: 1...3; case .playful: 2...4 } }
    var pounce: Double { switch self { case .lazy: 0.25; case .normal: 0.4; case .playful: 0.7 } }
}

/// Everything the cat can perceive in one tick.
public struct Senses: Sendable {
    public var cursor = CGPoint(x: -99_999, y: -99_999)
    /// Seconds since the last key press, and since any input.
    public var typedAgo = 999.0, idle = 0.0
    public var mouseDown = false, optionHeld = false, fileDrag = false
    public var cpuHot = false, lowBattery = false, justPluggedIn = false
    public var night = false, nap = false, reduceMotion = false, cursorPlay = true
    public var activity = Activity.lazy
    public init() {}
    var busy: Bool { typedAgo < 5 || mouseDown }
}

/// The cat's behaviour and physics. Knows nothing about AppKit, rendering or how senses are gathered.
public struct Brain {
    public enum State: Equatable, Sendable {
        case sit, loaf, groom, sleep, stretch, hot
        case walk(CGFloat), run(CGFloat), stalk(CGFloat), wiggle
        case jump(Int), fall, land, held, dizzy
        case rub, mouthOpen, chew
    }

    public static let gravity: CGFloat = 1800
    public static let pounceCooldown = 600.0
    static let shyDistance: CGFloat = 110, safeDistance: CGFloat = 210

    public private(set) var state = State.sit
    public private(set) var stateTime = 0.0
    /// Point between the feet.
    public private(set) var pos: CGPoint
    public private(set) var velocity = CGVector.zero
    public private(set) var facingRight = false
    public private(set) var support: Int?
    public private(set) var sinceRide = 999.0
    public private(set) var sincePounce = 0.0
    /// Points per sprite pixel.
    public var scale: CGFloat
    /// Below 1, resting time passes faster. Only measurements change it.
    public var restScale = 1.0

    private var supportOrigin: CGPoint?
    private var restLeft = 0.0, poseLeft = 8.0, movesLeft = 0
    private var micro: Anim?, microTime = 0.0, microWait = 5.0
    private var hardThrow = false, shyWait = 0.0
    private var rubCharge = 0.0, lastCursor = CGPoint.zero
    private var still = false, night = false, activity = Activity.lazy
    private var rng: SplitMix

    public init(at p: CGPoint, scale: CGFloat, seed: UInt64) {
        pos = p; self.scale = scale; rng = SplitMix(state: seed)
        restLeft = rng.pick(20...40)
    }

    // MARK: Appearance

    public var anim: Anim {
        if let micro { return micro }
        switch state {
        case .sit: return .sit
        case .loaf: return .loaf
        case .groom: return .groom
        case .sleep: return .sleep
        case .stretch: return .stretch
        case .hot: return .hot
        case .walk: return .walk
        case .run: return .run
        case .stalk: return .stalk
        case .wiggle: return .wiggle
        case .jump: return .jump
        case .fall: return .fall
        case .land: return .land
        case .held: return .held
        case .dizzy: return .dizzy
        case .rub: return .rub
        case .mouthOpen: return .mouthOpen
        case .chew: return .chew
        }
    }

    public var frame: Int { still ? 0 : Sprites.clips[anim]!.index(at: micro == nil ? stateTime : microTime) }

    /// Seconds until the picture or position next needs updating; nil means nothing is animating.
    public var frameInterval: Double? {
        switch state {
        case .walk, .stalk: return 1.0 / 12 // in step with the sprites; every window move costs CPU
        case .run, .jump, .fall, .held: return 1.0 / 30
        default: break
        }
        let c = Sprites.clips[anim]!, t = micro == nil ? stateTime : microTime
        if still || c.frames.count == 1 || (!c.loops && t > c.duration) { return nil }
        return 1 / c.fps
    }

    public var bodyRect: CGRect {
        CGRect(x: pos.x - 16 * scale, y: pos.y, width: 32 * scale, height: 30 * scale)
    }
    public var isAirborne: Bool { if case .jump = state { return true }; return state == .fall }
    public var isCalm: Bool { [.sit, .loaf, .groom, .sleep, .stretch, .hot].contains(state) }
    private var half: CGFloat { 18 * scale }
    private var center: CGPoint { CGPoint(x: pos.x, y: pos.y + 14 * scale) }

    // MARK: Interaction

    public mutating func grab() { support = nil; movesLeft = 0; set(.held) }

    public mutating func drag(to cursor: CGPoint) {
        guard state == .held else { return }
        if abs(cursor.x - pos.x) > 3 { facingRight = cursor.x > pos.x }
        pos = CGPoint(x: cursor.x, y: cursor.y - 24 * scale) // hangs by the scruff
    }

    public mutating func release(velocity v: CGVector) {
        guard state == .held else { return }
        let speed = hypot(v.dx, v.dy), k = min(1, 2400 / max(speed, 1))
        velocity = CGVector(dx: v.dx * k, dy: v.dy * k)
        hardThrow = speed > 1300
        set(.fall)
    }

    /// Returns false if the cat is in no position to eat.
    public mutating func openMouth() -> Bool {
        guard support != nil, state != .held else { return false }
        if state != .mouthOpen { set(.mouthOpen) }
        return true
    }
    public mutating func closeMouth() { if state == .mouthOpen { settle() } }
    public mutating func chew() { set(.chew) }

    /// Puts the cat on the nearest surface below, sitting, without any animation.
    public mutating func place(in w: World) {
        guard let p = w.surface(below: pos) else { return }
        velocity = .zero; hardThrow = false
        land(on: p, w)
        movesLeft = 0
        set(.sit)
    }

    // MARK: Tick

    public mutating func update(_ rawDt: Double, _ s: Senses, _ w: World) {
        let dt = min(max(rawDt, 0), 1)
        stateTime += dt; microTime += dt; sinceRide += dt; sincePounce += dt
        shyWait -= dt
        still = s.reduceMotion; night = s.night; activity = s.activity
        feelRub(dt, s)
        guard state != .held, !w.screens.isEmpty else { return }
        if w.screen(at: pos) == nil { place(in: w); return } // display was unplugged or rearranged
        if isAirborne {
            if s.reduceMotion { place(in: w) } else { fly(min(dt, 0.05), w) }
            return
        }
        guard stayOnSupport(w, s) else { return }

        switch state {
        case .walk(let x), .run(let x), .stalk(let x): travel(to: x, dt, s, w)
        case .wiggle:
            if pounceSpoiled(s) { settle() } else if stateTime > 0.8 { pounce(s, w) }
        case .land:
            if stateTime > 0.25 {
                if hardThrow { hardThrow = false; set(.dizzy) } else { arrived() }
            }
        case .dizzy: if stateTime > 2.5 { settle() }
        case .chew: if stateTime > 1.6 { settle() }
        case .mouthOpen: if !s.fileDrag { settle() }
        case .rub: if rubCharge <= 0 { settle() }
        case .sit, .loaf, .groom, .sleep, .stretch, .hot, .jump, .fall, .held: rest(dt, s, w)
        }
        beShy(s, w)
    }

    private mutating func set(_ n: State) { state = n; stateTime = 0; micro = nil; microWait = rng.pick(3...9) }

    private mutating func feelRub(_ dt: Double, _ s: Senses) {
        defer { lastCursor = s.cursor }
        guard dt > 0 else { return }
        let speed = hypot(s.cursor.x - lastCursor.x, s.cursor.y - lastCursor.y) / dt
        let rubbing = bodyRect.contains(s.cursor) && (8...600).contains(speed)
            && !s.mouseDown && !s.optionHeld && s.typedAgo > 2 && !s.nap
        rubCharge = rubbing ? min(rubCharge + dt, 1.2) : max(rubCharge - dt * 0.8, 0)
        if rubCharge > 0.5, isCalm, support != nil {
            facingRight = s.cursor.x >= pos.x
            set(.rub)
        }
    }

    // MARK: Resting

    private mutating func settle() {
        movesLeft = 0; poseLeft = rng.pick(4...12)
        restLeft = rng.pick(activity.rest) * (night ? 2 : 1)
        set(.sit)
    }

    private mutating func arrived() {
        movesLeft -= 1
        if movesLeft > 0 { set(.sit); poseLeft = rng.pick(1.5...4) } else { settle() }
    }

    private mutating func rest(_ dt: Double, _ s: Senses, _ w: World) {
        restLeft -= dt / restScale; poseLeft -= dt / restScale
        if s.justPluggedIn, !s.reduceMotion { set(.stretch); poseLeft = Sprites.clips[.stretch]!.duration; return }
        if state == .stretch, poseLeft > 0 { return }
        if s.nap || s.idle > 180 {
            if state != .sleep { set(.sleep) }
            poseLeft = max(poseLeft, rng.pick(20...60)) // doze a little longer once the user is back
            return
        }
        if s.cpuHot, state != .sleep {
            if state != .hot { set(.hot); microWait = 1 }
            idleMotion(dt, [.hotFan], for: 3, every: 12...20)
            return
        }
        if state == .hot { settle() }
        if state == .sit { idleMotion(dt, [.blink, .blink, .tailFlick], for: nil, every: 3...9) }
        guard poseLeft <= 0, !s.fileDrag else { return }
        if movesLeft > 0 { nextMove(s, w); return }
        if restLeft <= 0, !s.reduceMotion { movesLeft = rng.pick(s.activity.moves); nextMove(s, w); return }
        nextPose(s)
    }

    private mutating func nextPose(_ s: Senses) {
        if state == .sleep, !s.reduceMotion { set(.stretch); poseLeft = Sprites.clips[.stretch]!.duration; return }
        let r = rng.pick(0.0...1.0), sleepy = s.night ? 0.6 : 0.2
        if r < sleepy { set(.sleep); poseLeft = rng.pick(60...180) }
        else if r < sleepy + 0.1, !s.reduceMotion { set(.groom); poseLeft = rng.pick(4...8) }
        else if r < sleepy + 0.4 { set(.loaf); poseLeft = rng.pick(40...100) }
        else { set(.sit); poseLeft = rng.pick(25...70) }
    }

    private mutating func idleMotion(_ dt: Double, _ options: [Anim], for length: Double?, every gap: ClosedRange<Double>) {
        if still { micro = nil; return }
        if let m = micro {
            if microTime > length ?? Sprites.clips[m]!.duration { micro = nil; microWait = rng.pick(gap) }
        } else {
            microWait -= dt
            if microWait <= 0 { micro = options[rng.pick(0...options.count - 1)]; microTime = 0 }
        }
    }

    // MARK: Moving

    private func isClear(_ p: CGPoint, of s: Senses) -> Bool {
        hypot(p.x - s.cursor.x, p.y + 14 * scale - s.cursor.y) >= Self.safeDistance
    }

    private func room(_ p: Platform) -> ClosedRange<CGFloat>? {
        p.maxX - p.minX >= 2 * half ? (p.minX + half)...(p.maxX - half) : nil
    }

    private mutating func nextMove(_ s: Senses, _ w: World) {
        guard let id = support, let here = w.platform(id, at: pos.x) else { settle(); return }
        if canPounce(s, on: here), rng.pick(0.0...1.0) < s.activity.pounce {
            sincePounce = 0
            let side: CGFloat = pos.x < s.cursor.x ? -1 : 1
            set(.stalk(s.cursor.x + side * 110)); return
        }
        var options: [State] = []
        if let r = room(here) {
            for _ in 0..<6 {
                var x = pos.x + rng.pick(60...360) * (rng.pick(0...1) == 0 ? -1 : 1)
                if here.isFloor, rng.pick(0...1) == 0 { x = rng.pick(0...1) == 0 ? r.lowerBound : r.upperBound } // likes edges
                x = min(max(x, r.lowerBound, pos.x - 360), r.upperBound, pos.x + 360) // short strolls only
                let clear = isClear(CGPoint(x: x, y: here.y), of: s) && !(s.busy && (pos.x < s.cursor.x) != (x < s.cursor.x))
                if abs(x - pos.x) > 40, clear {
                    options.append(s.activity != .lazy && !s.lowBattery && !s.busy && options.count % 3 == 2 ? .run(x) : .walk(x))
                }
            }
        }
        var hops = s.busy ? [] : hopTargets(s, w)
        hops += hops.filter { !$0.0.isFloor } + hops.filter { !$0.0.isFloor } // window tops are favourites
        let n = options.count / 2 + hops.count
        guard n > 0 || !options.isEmpty else { settle(); return }
        let i = rng.pick(0...max(n - 1, 0))
        if i < hops.count { leap(to: hops[i].0, x: hops[i].1) } else { set(options[(i - hops.count) % options.count]) }
    }

    private mutating func hopTargets(_ s: Senses, _ w: World) -> [(Platform, CGFloat)] {
        var out: [(Platform, CGFloat)] = []
        for p in w.platforms where p.id != support {
            guard let r = room(p), p.y - pos.y < 340 else { continue }
            let x = min(max(pos.x + rng.pick(-120...120), r.lowerBound), r.upperBound)
            guard abs(x - pos.x) < 420, w.screen(at: CGPoint(x: x, y: p.y)) != nil, isClear(CGPoint(x: x, y: p.y), of: s) else { continue }
            out.append((p, x))
        }
        return out
    }

    private mutating func leap(to p: Platform, x: CGFloat) {
        velocity = Geometry.hop(from: pos, to: CGPoint(x: x, y: p.y), gravity: Self.gravity, clearance: 34)
        if abs(x - pos.x) > 1 { facingRight = x > pos.x }
        support = nil; hardThrow = false
        set(.jump(p.id))
    }

    private mutating func travel(to target: CGFloat, _ dt: Double, _ s: Senses, _ w: World) {
        var speed: CGFloat = 45 * scale / 2
        if case .run = state { speed *= 3.6 }
        if case .stalk = state {
            speed *= 0.6
            if pounceSpoiled(s) { settle(); return }
        }
        if s.lowBattery { speed *= 0.5 }
        guard let id = support, let r = w.platform(id, at: pos.x).flatMap(room), !s.reduceMotion else { settle(); return }
        let x = min(max(target, r.lowerBound), r.upperBound), step = speed * min(dt, 0.1)
        if abs(x - pos.x) <= step {
            pos.x = x
            if case .stalk = state { facingRight = s.cursor.x > pos.x; set(.wiggle) } else { arrived() }
        } else {
            facingRight = x > pos.x
            pos.x += facingRight ? step : -step
        }
    }

    /// While the user is typing or clicking near the cat, it gets out of the way.
    private mutating func beShy(_ s: Senses, _ w: World) {
        guard s.busy, !s.fileDrag, !s.optionHeld, shyWait <= 0, sinceRide > 1, let id = support,
              hypot(center.x - s.cursor.x, center.y - s.cursor.y) < Self.shyDistance else { return }
        if case .land = state { return }
        shyWait = 6
        let here = w.platform(id, at: pos.x)
        let spots = here.flatMap(room).map { r in
            [s.cursor.x - Self.safeDistance - 20, s.cursor.x + Self.safeDistance + 20].filter(r.contains)
        } ?? []
        let sameSide = spots.first { ($0 < s.cursor.x) == (pos.x < s.cursor.x) }
        movesLeft = 1
        if let x = sameSide ?? spots.first {
            if s.reduceMotion { pos.x = x; settle() } else { set(.walk(x)) }
        } else if let (p, x) = hopTargets(s, w).first {
            if s.reduceMotion { pos.x = x; land(on: p, w); settle() } else { leap(to: p, x: x) }
        }
    }

    // MARK: Cursor play

    private func canPounce(_ s: Senses, on p: Platform) -> Bool {
        s.cursorPlay && sincePounce >= Self.pounceCooldown && !pounceSpoiled(s) && s.idle < 20
            && !s.lowBattery && !s.reduceMotion && !s.nap
            && s.cursor.x > p.minX + half && s.cursor.x < p.maxX - half
            && (100...500).contains(abs(s.cursor.x - pos.x))
    }

    private func pounceSpoiled(_ s: Senses) -> Bool {
        s.typedAgo < 10 || s.mouseDown || s.optionHeld || !s.cursorPlay
            || !(-20...220).contains(s.cursor.y - pos.y) || abs(s.cursor.x - pos.x) > 600
    }

    private mutating func pounce(_ s: Senses, _ w: World) {
        guard let id = support, let p = w.platform(id, at: pos.x), let r = room(p) else { settle(); return }
        let side: CGFloat = pos.x < s.cursor.x ? -1 : 1
        // Lands just short of the cursor, never further than a short hop.
        let x = min(max(s.cursor.x + side * 30, pos.x - 180), pos.x + 180)
        movesLeft = 1
        leap(to: p, x: min(max(x, r.lowerBound), r.upperBound))
    }

    // MARK: Physics

    private mutating func land(on p: Platform, _ w: World) {
        pos = CGPoint(x: min(max(pos.x, p.minX), p.maxX), y: p.y)
        if let s = w.nearestScreen(to: pos), s.visible.width > 2 * half {
            pos.x = min(max(pos.x, s.visible.minX + half), s.visible.maxX - half)
        }
        velocity = .zero
        support = p.id; supportOrigin = w.origins[p.id]
        // Pulling in from a display edge can step past the end of a narrow strip.
        if w.platform(p.id, at: pos.x) == nil { pos.x = min(max(pos.x, p.minX), p.maxX) }
        set(.land)
    }

    /// Rides along with a moving window. Returns false if the surface is gone and the cat starts falling.
    private mutating func stayOnSupport(_ w: World, _ s: Senses) -> Bool {
        if let id = support {
            if let old = supportOrigin, let now = w.origins[id], old != now {
                let dx = now.x - old.x
                pos.x += dx; pos.y += now.y - old.y
                supportOrigin = now; sinceRide = 0
                switch state {
                case .walk(let x): state = .walk(x + dx)
                case .run(let x): state = .run(x + dx)
                default: break
                }
            }
            if let p = w.platform(id, at: pos.x) { pos.y = p.y; return true }
        }
        support = nil; movesLeft = 0; velocity = .zero; hardThrow = false
        if s.reduceMotion { place(in: w) } else { set(.fall) }
        return false
    }

    private mutating func fly(_ dtIn: Double, _ w: World) {
        let dt = CGFloat(dtIn), g = Self.gravity
        var next = CGPoint(x: pos.x + velocity.dx * dt, y: pos.y + velocity.dy * dt - g * dt * dt / 2)
        velocity.dy -= g * dt
        if let s = w.screen(at: pos) {
            let lo = s.frame.minX + half, hi = s.frame.maxX - half
            let beyond = CGPoint(x: next.x < pos.x ? s.frame.minX - 5 : s.frame.maxX + 5, y: pos.y)
            if (next.x < lo && velocity.dx < 0) || (next.x > hi && velocity.dx > 0), w.screen(at: beyond) == nil {
                next.x = min(max(next.x, lo), hi); velocity.dx *= -0.4
            }
            let ceiling = s.visible.maxY - 30 * scale
            if next.y > ceiling, velocity.dy > 0, w.screen(at: CGPoint(x: next.x, y: s.frame.maxY + 5)) == nil {
                next.y = max(min(pos.y, ceiling), min(next.y, ceiling)); velocity.dy = 0
            }
        }
        if velocity.dy < 0 {
            if case .jump(let id) = state {
                if let p = w.platform(id, at: next.x) {
                    if next.y <= p.y {
                        if pos.y >= p.y - 1 { pos.x = next.x; land(on: p, w); return }
                        state = .fall
                    }
                } else if !w.platforms.contains(where: { $0.id == id }) { state = .fall }
            }
            // Falls land on the first surface crossed. A jump passes others by, but not the floor.
            let crossed = w.platforms.filter {
                (state == .fall || $0.isFloor) && $0.minX <= next.x && next.x <= $0.maxX && $0.y <= pos.y + 0.5 && next.y <= $0.y
            }
            if let p = crossed.max(by: { $0.y < $1.y }) { pos.x = next.x; land(on: p, w); return }
            if w.screen(at: next) == nil, let p = w.surface(below: next) { pos = next; land(on: p, w); return }
        }
        pos = next
    }
}

struct SplitMix: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func pick(_ r: ClosedRange<Double>) -> Double { .random(in: r, using: &self) }
    mutating func pick(_ r: ClosedRange<Int>) -> Int { .random(in: r, using: &self) }
}
