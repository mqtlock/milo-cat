#if DEBUG
import AppKit
import Carbon.HIToolbox
import CatCore

/// Drives the real panel in-process, because sending real clicks would need Accessibility.
/// Debug builds only: MiloCat --self-check writes its report to MILO_REPORT.
@MainActor enum SelfCheck {
    private static var lines: [String] = []
    private static func check(_ ok: Bool, _ what: String) { lines.append("\(ok ? "PASS" : "FAIL") \(what)") }
    private static func pause(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }

    static func run(_ pet: Controller, _ app: AppDelegate) {
        let feedingBefore = Settings.feeding, snackBefore = Settings.snack
        Task {
            await pause(1)
            let p = pet.panel, cat = p.cat
            check(!NSApp.isActive && NSApp.keyWindow == nil && !p.canBecomeKey && !p.canBecomeMain, "never active or key")
            check(p.isVisible && p.ignoresMouseEvents, "visible and click-through by default")
            check(p.styleMask.contains(.nonactivatingPanel) && p.frame.width < 130, "small non-activating panel \(p.frame.size)")

            @MainActor func mouse(_ t: NSEvent.EventType, _ f: NSEvent.ModifierFlags) {
                p.sendEvent(NSEvent.mouseEvent(with: t, location: CGPoint(x: 48, y: 30), modifierFlags: f, timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: p.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!)
            }
            p.ignoresMouseEvents = false
            mouse(.leftMouseDown, []); check(pet.brain.state != .held, "plain click does not grab")
            mouse(.leftMouseDown, .option)
            // The real button is up, so the controller's missed-release safety net must let go at once.
            check(pet.brain.state != .held, "a grab with no button down lets go (\(pet.brain.state))")
            check(!NSApp.isActive && NSApp.keyWindow == nil, "clicks do not activate the app")
            await pause(3)
            check(pet.brain.isCalm && p.ignoresMouseEvents, "lands and is click-through again")

            let dir = FileManager.default.temporaryDirectory.appendingPathComponent("milo-check-\(UUID().uuidString)")
            try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let file = dir.appendingPathComponent("milo-snack-\(UUID().uuidString).txt")
            try! Data("snack".utf8).write(to: file)
            let drag = FakeDrag(p, [file])
            Settings.feeding = false
            _ = cat.draggingEntered(drag); await pause(0.8)
            check(cat.draggingUpdated(drag).isEmpty && !cat.performDragOperation(drag), "feeding off: file refused")
            Settings.feeding = true
            check(cat.draggingEntered(drag).isEmpty, "refused before 0.7 s")
            check(!cat.performDragOperation(drag) && FileManager.default.fileExists(atPath: file.path), "early drop leaves the file alone")
            _ = cat.draggingEntered(drag)
            await pause(0.8)
            check(cat.draggingUpdated(drag) == .generic && pet.brain.state == .mouthOpen, "mouth opens after 0.7 s")
            check(cat.performDragOperation(drag) && !FileManager.default.fileExists(atPath: file.path), "drop moves the file")
            check(pet.brain.state == .chew, "chews")
            if let s = Settings.snack {
                check(s.trashed.path.contains(".Trash"), "file is in the Trash")
                do { try Feeding.undo(s); check(FileManager.default.fileExists(atPath: file.path), "undo restores it") } catch { check(false, "undo: \(error)") }
            } else { check(false, "snack recorded") }
            let folder = FakeDrag(p, [dir])
            _ = cat.draggingEntered(folder); await pause(0.8)
            check(cat.draggingUpdated(folder).isEmpty, "folder refused")
            try? FileManager.default.removeItem(at: dir)
            Settings.feeding = feedingBefore; Settings.snack = snackBefore

            await pause(2.5)
            let hidden = Settings.hidden
            pet.toggleHidden(); check(!p.isVisible, "hides at once")
            let drawn = cat.framesDrawn
            await pause(1.5); check(cat.framesDrawn == drawn, "no rendering while hidden")
            pet.toggleHidden(); check(p.isVisible && !NSApp.isActive, "shows again without activating")
            var key: EventRef?
            CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &key)
            check(app.hotKey != nil, "Control-Option-C registered")
            SendEventToEventTarget(key, GetApplicationEventTarget()); check(!p.isVisible, "hot key event hides")
            SendEventToEventTarget(key, GetApplicationEventTarget()); check(p.isVisible, "hot key event shows")
            Settings.hidden = hidden
            let menu = NSMenu(); app.menuNeedsUpdate(menu)
            lines.append("MENU " + menu.items.map { $0.title + ($0.state == .on ? " [on]" : "") + ($0.submenu.map { " {" + $0.items.map { $0.title + ($0.state == .on ? " [on]" : "") }.joined(separator: ", ") + "}" } ?? "") }.joined(separator: " | "))
            try? lines.joined(separator: "\n").write(toFile: ProcessInfo.processInfo.environment["MILO_REPORT"]!, atomically: true, encoding: .utf8)
            NSApp.terminate(nil)
        }
    }
}

private final class FakeDrag: NSObject, NSDraggingInfo {
    let board = NSPasteboard.withUniqueName()
    weak var window: NSWindow?
    init(_ w: NSWindow, _ urls: [URL]) { window = w; super.init(); board.writeObjects(urls as [NSURL]) }
    var draggingDestinationWindow: NSWindow? { window }
    var draggingSourceOperationMask: NSDragOperation { [.copy, .generic] }
    var draggingLocation: NSPoint { NSPoint(x: 48, y: 30) }
    var draggedImageLocation: NSPoint { .zero }
    var draggedImage: NSImage? { nil }
    var draggingPasteboard: NSPasteboard { board }
    var draggingSource: Any? { nil }
    var draggingSequenceNumber: Int { 1 }
    func slideDraggedImage(to p: NSPoint) {}
    var draggingFormation: NSDraggingFormation = .default
    var animatesToDestination = false
    var numberOfValidItemsForDrop = 1
    func enumerateDraggingItems(options: NSDraggingItemEnumerationOptions, for view: NSView?, classes: [AnyClass],
                                searchOptions: [NSPasteboard.ReadingOptionKey: Any], using block: (NSDraggingItem, Int, UnsafeMutablePointer<ObjCBool>) -> Void) {}
    var springLoadingHighlight: NSSpringLoadingHighlight { .none }
    func resetSpringLoading() {}
}
#endif
