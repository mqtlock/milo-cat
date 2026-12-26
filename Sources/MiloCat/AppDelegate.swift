import AppKit
import Carbon.HIToolbox
import CatCore
import ServiceManagement

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private(set) var pet: Controller!
    private var status: NSStatusItem!
    private(set) var hotKey: EventHotKeyRef?
    private var note: String?

    func applicationDidFinishLaunching(_ n: Notification) {
        Settings.registerDefaults()
        pet = Controller()
        pet.onSnackChange = { [weak self] in self?.note = nil }

        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(cgImage: Sprites.menuIcon, size: NSSize(width: 18, height: 14.4))
        icon.isTemplate = true
        icon.accessibilityDescription = "Milo Cat"
        status.button?.image = icon
        status.menu = NSMenu()
        status.menu!.delegate = self
        status.menu!.autoenablesItems = false

        registerHotKey()
        pet.start()
        #if DEBUG
        if CommandLine.arguments.contains("--self-check") { SelfCheck.run(pet, self) }
        #endif
    }

    /// Carbon hot keys are the one global shortcut API that needs no permission.
    private func registerHotKey() {
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
            MainActor.assumeIsolated { (NSApp.delegate as? AppDelegate)?.pet.toggleHidden() }
            return noErr
        }, 1, &kind, nil, nil)
        let err = RegisterEventHotKey(UInt32(kVK_ANSI_C), UInt32(controlKey | optionKey), EventHotKeyID(signature: 0x4D49_4C4F, id: 1),
                                      GetApplicationEventTarget(), 0, &hotKey)
        if err != noErr { note = "Control-Option-C is taken by another app" }
    }

    // MARK: Menu, rebuilt each time it opens

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ title: String, to m: NSMenu? = nil, on: Bool = false, enabled: Bool = true, _ run: (() -> Void)? = nil) {
            let i = NSMenuItem(title: title, action: run == nil ? nil : #selector(choose), keyEquivalent: "")
            i.target = self; i.state = on ? .on : .off; i.isEnabled = enabled && run != nil; i.representedObject = run
            (m ?? menu).addItem(i)
        }
        func submenu(_ title: String, _ fill: (NSMenu) -> Void) {
            let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""), m = NSMenu()
            m.autoenablesItems = false; fill(m); i.submenu = m; menu.addItem(i)
        }

        if let note { add(note) }
        if !Settings.hidden, let why = pet.hiddenBecause { add("Hidden while \(why)") }
        add(Settings.hidden ? "Show Milo" : "Hide Milo") { [pet] in pet!.toggleHidden() }
        let hide = menu.items.last!
        hide.keyEquivalent = "c"; hide.keyEquivalentModifierMask = [.control, .option]
        let napping = Date() < Settings.napUntil
        add(napping ? "Wake Up" : "Nap for 1 Hour") { Settings.napUntil = napping ? .distantPast : Date().addingTimeInterval(3600) }
        menu.addItem(.separator())
        submenu("Activity") { m in
            for a in Activity.allCases { add(a.rawValue.capitalized, to: m, on: Settings.activity == a) { Settings.activity = a } }
        }
        submenu("Size") { m in
            for (name, v) in Settings.sizes { add(name, to: m, on: Settings.size == v) { [pet] in Settings.size = v; pet!.sizeChanged() } }
        }
        add("Cursor Play", on: Settings.cursorPlay) { Settings.cursorPlay.toggle() }
        add("Sounds", on: Settings.sounds) { Settings.sounds.toggle() }
        menu.addItem(.separator())
        add("File Feeding (moves files to Trash)", on: Settings.feeding) { Settings.feeding.toggle() }
        if let s = Settings.snack {
            add("Undo Last Snack: \(s.original.lastPathComponent)") { [weak self] in
                do { try Feeding.undo(s); Settings.snack = nil; self?.note = nil } catch {
                    self?.note = "Couldn't put back \(s.original.lastPathComponent). Look in the Trash."
                }
            }
        } else { add("Undo Last Snack") }
        menu.addItem(.separator())
        let login = SMAppService.mainApp
        add("Launch at Login", on: login.status == .enabled) { [weak self] in
            do { if login.status == .enabled { try login.unregister() } else { try login.register() }; self?.note = nil } catch {
                self?.note = "Couldn't change Launch at Login"
            }
        }
        add("Quit Milo") { NSApp.terminate(nil) }
    }

    @objc private func choose(_ item: NSMenuItem) { (item.representedObject as? () -> Void)?() }
}
