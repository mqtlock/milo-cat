import AppKit
import CatCore

/// Joins the brain, the panel and the monitors, and decides how often to wake up.
@MainActor final class Controller: CatViewDelegate {
    let panel = PetPanel()
    private(set) var brain: Brain
    private(set) var world = World()
    private(set) var hiddenBecause: String?
    var onSnackChange: () -> Void = {}

    private var timer: Timer?
    private var pauses = Set<String>()
    private var lastTick = Date.distantPast, lastScan = Date.distantPast, lastSystem = Date.distantPast, lastMic = Date.distantPast, lastScreens = Date.distantPast
    private var clearSince: Date?
    private var fullscreen = false, micOn = false, plugged: Bool?
    private var senses = Senses()
    private var heat = HeatMeter()
    private var trail: [(Date, CGPoint)] = []
    private var dragCount = 0, hoverSince: Date?

    init() {
        let f = NSScreen.screens.first?.visibleFrame ?? .zero
        brain = Brain(at: CGPoint(x: f.maxX - 160, y: f.minY), scale: Settings.size, seed: .random(in: 0 ... .max))
        brain.restScale = Settings.restScale
        panel.cat.pet = self

        let ws = NSWorkspace.shared.notificationCenter
        func pause(_ c: NotificationCenter, _ on: NSNotification.Name, _ off: NSNotification.Name, _ why: String) {
            c.addObserver(forName: on, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.pause(why) } }
            c.addObserver(forName: off, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.resume(why) } }
        }
        pause(ws, NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, "display")
        pause(ws, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, "session")
        pause(DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked"), .init("com.apple.screenIsUnlocked"), "lock")
        for (c, n) in [(ws, NSWorkspace.activeSpaceDidChangeNotification), (.default, NSApplication.didChangeScreenParametersNotification)] {
            c.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.wake() } }
        }
    }

    // MARK: Showing and hiding

    func start() { if !Settings.hidden { wake() } }

    func toggleHidden() {
        Settings.hidden.toggle()
        if Settings.hidden { stop() } else { wake() }
    }

    private func stop() {
        timer?.invalidate(); timer = nil
        vanish()
    }

    private func vanish() {
        if brain.state == .held { brain.release(velocity: .zero) }
        hoverSince = nil
        panel.ignoresMouseEvents = true
        panel.orderOut(nil)
    }

    private func pause(_ why: String) { pauses.insert(why); timer?.invalidate(); timer = nil }
    private func resume(_ why: String) { pauses.remove(why); if pauses.isEmpty { wake() } }

    /// Re-reads everything now, for example after a Space or display change.
    func wake() {
        guard !Settings.hidden, pauses.isEmpty else { return }
        lastScan = .distantPast; lastMic = .distantPast; lastSystem = .distantPast; lastScreens = .distantPast
        tick()
    }

    // MARK: Tick

    private func tick() {
        timer?.invalidate()
        let now = Date(), dt = now.timeIntervalSince(lastTick)
        lastTick = now
        look(now)

        hiddenBecause = fullscreen ? "an app is fullscreen" : micOn ? "the microphone is in use" : nil
        if hiddenBecause != nil {
            clearSince = nil
            if panel.isVisible { vanish() }
            schedule(2); return
        }
        clearSince = clearSince ?? now
        if !panel.isVisible {
            // After an automatic hide, wait a moment in case the call or video is only being switched.
            if lastHideWasAutomatic, now.timeIntervalSince(clearSince!) < 3 { schedule(1); return }
            lastHideWasAutomatic = false
            brain.place(in: world)
            draw()
            panel.orderFrontRegardless() // shows without activating the app
        }

        let before = brain.state
        if brain.state == .held {
            if NSEvent.pressedMouseButtons & 1 == 0 { catReleased() } else { brain.drag(to: senses.cursor) }
        }
        brain.update(dt, senses, world)
        senses.justPluggedIn = false
        if brain.state == .rub, before != .rub { Sounds.playPurr() }
        updateMouseAcceptance()
        draw()
        schedule(interval())
    }
    private var lastHideWasAutomatic = false

    private func draw() {
        panel.move(feet: brain.pos, scale: brain.scale)
        panel.cat.use(scale: brain.scale)
        panel.cat.show(brain.anim, brain.frame, right: brain.facingRight)
    }

    private func schedule(_ t: Double) {
        guard !Settings.hidden, pauses.isEmpty else { return }
        if hiddenBecause != nil { lastHideWasAutomatic = true }
        let next = Timer(timeInterval: t, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        next.tolerance = t * 0.15
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    private var cursorIsNear: Bool { panel.frame.insetBy(dx: -40, dy: -40).contains(senses.cursor) }
    private var mightRide: Bool { senses.mouseDown && (brain.support ?? -1) > 0 }

    private func interval() -> Double {
        var t = brain.state == .sleep ? 0.5 : 0.25
        if let f = brain.frameInterval { t = min(t, f) }
        if cursorIsNear, senses.idle < 2 || senses.optionHeld { t = min(t, senses.optionHeld ? 1.0 / 30 : 1.0 / 12) }
        if senses.fileDrag { t = min(t, 1.0 / 12) }
        if mightRide { t = min(t, brain.sinceRide < 0.5 ? 1.0 / 30 : 1.0 / 12) }
        return t
    }

    // MARK: Senses

    private func look(_ now: Date) {
        senses.cursor = NSEvent.mouseLocation
        senses.mouseDown = NSEvent.pressedMouseButtons != 0
        senses.optionHeld = NSEvent.modifierFlags.intersection([.option, .command, .control]) == .option
        senses.typedAgo = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown)
        senses.idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        if brain.restScale < 1 { senses.idle = 0 } // measuring: stay awake with nobody at the keyboard
        senses.nap = now < Settings.napUntil
        senses.cursorPlay = Settings.cursorPlay
        senses.activity = Settings.activity
        senses.fileDrag = fileDragActive()

        if now.timeIntervalSince(lastScreens) >= 30 { lastScreens = now; screens = Monitors.screens() }
        let scanEvery = panel.isVisible ? (mightRide ? 0 : brain.state == .sleep || brain.state == .held ? 2 : brain.isCalm ? ((brain.support ?? -1) > 0 ? 0.5 : 1) : 0.25) : 2
        if now.timeIntervalSince(lastScan) >= scanEvery * 0.9 {
            lastScan = now
            let r = Monitors.windows(on: screens)
            fullscreen = r.fullscreen
            world = World(screens: screens, windows: r.windows, headroom: 32 * brain.scale)
        }
        if now.timeIntervalSince(lastMic) >= 1.9 { lastMic = now; micOn = Monitors.microphoneInUse() }
        if now.timeIntervalSince(lastSystem) >= 5 {
            lastSystem = now
            heat.sample(now)
            let p = Monitors.power(), hour = Calendar.current.component(.hour, from: now)
            if p.plugged, plugged == false { senses.justPluggedIn = true }
            plugged = p.plugged
            senses.lowBattery = p.low; senses.cpuHot = heat.hot
            senses.night = hour >= 23 || hour < 6
            senses.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        }
    }
    private var screens = Monitors.screens()

    /// The panel takes mouse events only while Option is held over the cat, while it is being
    /// carried, or while a file is dragged close to it with feeding on.
    private func updateMouseAcceptance() {
        let grab = senses.optionHeld && !senses.mouseDown && brain.bodyRect.contains(senses.cursor)
        let accept = brain.state == .held || grab || (senses.fileDrag && cursorIsNear)
        if panel.ignoresMouseEvents == accept { panel.ignoresMouseEvents = !accept }
    }

    func sizeChanged() { brain.scale = Settings.size; wake() }

    // MARK: Picking up and throwing

    func catPressed() { trail = [(Date(), NSEvent.mouseLocation)]; brain.grab(); tick() }

    func catDragged() {
        let now = Date()
        trail.append((now, NSEvent.mouseLocation))
        trail.removeAll { now.timeIntervalSince($0.0) > 0.1 }
    }

    func catReleased() {
        guard brain.state == .held else { return }
        var v = CGVector.zero
        // Only movement in the last moments counts, so pausing before letting go is a gentle drop.
        let recent = trail.filter { Date().timeIntervalSince($0.0) < 0.12 }
        if let a = recent.first, let b = recent.last, b.0.timeIntervalSince(a.0) > 0.01 {
            let t = b.0.timeIntervalSince(a.0)
            v = CGVector(dx: (b.1.x - a.1.x) / t, dy: (b.1.y - a.1.y) / t)
        }
        brain.release(velocity: v)
        lastScan = .distantPast
    }

    // MARK: Feeding

    /// A new entry on the drag pasteboard since the button went down means something is being dragged.
    private func fileDragActive() -> Bool {
        guard Settings.feeding else { return false }
        let board = NSPasteboard(name: .drag)
        if !senses.mouseDown { dragCount = board.changeCount; return false }
        return board.changeCount != dragCount && board.types?.contains(.fileURL) == true
    }

    func snackHovering(_ urls: [URL], at point: CGPoint) -> Bool {
        guard Settings.feeding, Feeding.refusal(urls) == nil, brain.bodyRect.contains(point) else { snackLeft(); return false }
        let since = hoverSince ?? Date()
        hoverSince = since
        return Date().timeIntervalSince(since) >= 0.7 && brain.openMouth()
    }

    func snackLeft() { hoverSince = nil; brain.closeMouth() }

    func snackDropped(_ urls: [URL], at point: CGPoint) -> Bool {
        guard snackHovering(urls, at: point), let snack = try? Feeding.eat(urls) else { snackLeft(); return false }
        hoverSince = nil
        Settings.snack = snack
        brain.chew()
        Sounds.playMew()
        onSnackChange()
        return true
    }
}
