import AppKit
import CatCore

/// Everything the menu can change, stored in UserDefaults.
@MainActor enum Settings {
    private static let d = UserDefaults.standard
    static func registerDefaults() {
        d.register(defaults: ["activity": Activity.lazy.rawValue, "size": 2.0, "cursorPlay": true, "restScale": 1.0])
    }
    static var hidden: Bool { get { d.bool(forKey: "hidden") } set { d.set(newValue, forKey: "hidden") } }
    static var napUntil: Date { get { d.object(forKey: "napUntil") as? Date ?? .distantPast } set { d.set(newValue, forKey: "napUntil") } }
    static var activity: Activity {
        get { Activity(rawValue: d.string(forKey: "activity") ?? "") ?? .lazy } set { d.set(newValue.rawValue, forKey: "activity") }
    }
    /// Points per sprite pixel.
    static let sizes: [(String, Double)] = [("Small", 1.5), ("Medium", 2), ("Large", 2.5)]
    static var size: Double { get { let v = d.double(forKey: "size"); return sizes.contains { $0.1 == v } ? v : 2 } set { d.set(newValue, forKey: "size") } }
    static var cursorPlay: Bool { get { d.bool(forKey: "cursorPlay") } set { d.set(newValue, forKey: "cursorPlay") } }
    static var feeding: Bool { get { d.bool(forKey: "feeding") } set { d.set(newValue, forKey: "feeding") } }
    static var sounds: Bool { get { d.bool(forKey: "sounds") } set { d.set(newValue, forKey: "sounds") } }
    static var snack: Snack? {
        get { d.data(forKey: "snack").flatMap { try? JSONDecoder().decode(Snack.self, from: $0) } }
        set { d.set(newValue.flatMap { try? JSONEncoder().encode($0) }, forKey: "snack") }
    }
    static var restScale: Double { d.double(forKey: "restScale") }
}

/// Two quiet synthesised sounds, created only when sounds are on.
@MainActor enum Sounds {
    private static let purr = make(1.6) { t in
        Float.random(in: -1...1) * 0.05 * Float(pow(max(0, sin(2 * .pi * 24 * t)), 2) * sin(.pi * t / 1.6)) + Float(sin(2 * .pi * 48 * t) * 0.06 * sin(.pi * t / 1.6))
    }
    private static let mew = make(0.3) { t in Float(sin(2 * .pi * (620 * t + 500 * t * t)) * 0.12 * sin(.pi * t / 0.3)) }
    static func playPurr() { if Settings.sounds { purr?.play() } }
    static func playMew() { if Settings.sounds { mew?.play() } }

    private static func make(_ seconds: Double, _ wave: (Double) -> Float) -> NSSound? {
        let rate = 22_050, n = Int(seconds * Double(rate))
        var data = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        data += Data("RIFF".utf8); put(UInt32(36 + n * 2)); data += Data("WAVEfmt ".utf8)
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        data += Data("data".utf8); put(UInt32(n * 2))
        for i in 0..<n { put(Int16(max(-1, min(1, wave(Double(i) / Double(rate)))) * 32_000)) }
        return NSSound(data: data)
    }
}
