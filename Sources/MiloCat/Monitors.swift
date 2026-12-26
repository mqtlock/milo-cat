import AppKit
import CatCore
import CoreAudio
import IOKit.ps

/// Read-only looks at the system. None of these need a permission.
enum Monitors {
    static func windows(on screens: [ScreenInfo]) -> (windows: [WindowInfo], fullscreen: Bool) {
        guard let primary = screens.first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[CFString: Any]]
        else { return ([], false) }
        let me = Int(getpid()), dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        var out: [WindowInfo] = [], docks: [CGRect] = []
        for w in list {
            guard let layer = w[kCGWindowLayer] as? Int, layer == 0 || layer == dockLevel,
                  w[kCGWindowOwnerPID] as? Int != me, (w[kCGWindowAlpha] as? Double ?? 1) > 0.1,
                  let id = w[kCGWindowNumber] as? Int, let b = w[kCGWindowBounds] as? NSDictionary,
                  let cg = CGRect(dictionaryRepresentation: b) else { continue }
            let r = Geometry.cocoa(fromCG: cg, primaryHeight: primary.frame.height)
            if layer == dockLevel { docks.append(r) }
            else if r.width >= 160, r.height >= 80 { out.append(WindowInfo(id: id, frame: r)) }
        }
        let full = screens.contains { s in
            let dock = docks.contains { $0.intersects(s.frame) }
            return out.contains { Geometry.isFullscreen($0.frame, on: s, dockWindowPresent: dock) }
        }
        return (out, full)
    }

    @MainActor static func screens() -> [ScreenInfo] {
        NSScreen.screens.map { s in
            let height = s.visibleFrame.minY - s.frame.minY
            var dock: ClosedRange<CGFloat>?
            if height > 20 {
                let w = min(dockWidth(height: height), s.frame.width)
                dock = (s.frame.midX - w / 2)...(s.frame.midX + w / 2)
            }
            return ScreenInfo(frame: s.frame, visible: s.visibleFrame, notch: s.safeAreaInsets.top, dock: dock)
        }
    }

    /// shortcut: estimate from Dock preferences and running apps, because the exact width needs
    /// Accessibility permission. Ratios measured on macOS 27.3.
    @MainActor private static func dockWidth(height: CGFloat) -> CGFloat {
        let d = UserDefaults(suiteName: "com.apple.dock")
        func apps(_ key: String) -> [String] {
            (d?.array(forKey: key) as? [[String: Any]] ?? []).map { ($0["tile-data"] as? [String: Any])?["bundle-identifier"] as? String ?? UUID().uuidString }
        }
        var tiles = Set(apps("persistent-apps"))
        if d?.object(forKey: "show-recents") as? Bool ?? true { tiles.formUnion(apps("recent-apps")) }
        tiles.formUnion(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.compactMap(\.bundleIdentifier))
        tiles.insert("com.apple.finder")
        let count = tiles.count + (d?.array(forKey: "persistent-others")?.count ?? 0) + 1 // Trash
        return CGFloat(count) * height * 0.753 + height * 0.9
    }

    /// True if any process is recording audio input right now.
    static func microphoneInUse() -> Bool {
        func address(_ s: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
            AudioObjectPropertyAddress(mSelector: s, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        }
        let system = AudioObjectID(kAudioObjectSystemObject)
        func any(_ list: AudioObjectPropertySelector, _ flag: AudioObjectPropertySelector) -> Bool {
            var all = address(list), size: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(system, &all, 0, nil, &size) == noErr, size > 0 else { return false }
            var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
            guard AudioObjectGetPropertyData(system, &all, 0, nil, &size, &ids) == noErr else { return false }
            var on = address(flag)
            return ids.contains { id in
                var v: UInt32 = 0, n = UInt32(MemoryLayout<UInt32>.size)
                return AudioObjectGetPropertyData(id, &on, 0, nil, &n, &v) == noErr && v != 0
            }
        }
        // Asking the few devices first is much cheaper than asking every audio process.
        return any(kAudioHardwarePropertyDevices, kAudioDevicePropertyDeviceIsRunningSomewhere)
            && any(kAudioHardwarePropertyProcessObjectList, kAudioProcessPropertyIsRunningInput)
    }

    static func power() -> (plugged: Bool, low: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return (false, false) }
        for s in list {
            guard let d = IOPSGetPowerSourceDescription(info, s)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            let plugged = d[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
            return (plugged, !plugged && (d[kIOPSCurrentCapacityKey] as? Int ?? 100) <= 20)
        }
        return (false, false)
    }
}

/// Whole-machine CPU load, hot after 30 s above 70 % and until it drops below 50 %.
struct HeatMeter {
    private var last: (busy: UInt64, total: UInt64)?
    private var hotSince: Date?
    private(set) var hot = false

    mutating func sample(_ now: Date) {
        var info = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let ok = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &n) }
        }
        guard ok == KERN_SUCCESS else { return }
        let t = info.cpu_ticks, busy = UInt64(t.0) + UInt64(t.1) + UInt64(t.3), total = busy + UInt64(t.2)
        defer { last = (busy, total) }
        guard let last, total > last.total, busy >= last.busy else { return }
        let load = Double(busy - last.busy) / Double(total - last.total)
        if load > 0.7 { hotSince = hotSince ?? now } else if load < 0.5 { hotSince = nil }
        hot = hotSince.map { now.timeIntervalSince($0) >= 30 } ?? false
    }
}
