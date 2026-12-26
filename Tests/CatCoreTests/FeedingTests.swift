import Foundation
import Testing
@testable import CatCore

@Suite struct FeedingTests {
    let dir: URL
    init() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("milo-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    func file(_ n: String) throws -> URL { let u = dir.appendingPathComponent(n); try Data("x".utf8).write(to: u); return u }

    @Test func acceptsOnePlainFile() throws { #expect(Feeding.refusal([try file("a.txt")]) == nil) }

    @Test func refusesAnythingElse() throws {
        let a = try file("a.txt"), b = try file("b.txt")
        #expect(Feeding.refusal([]) == .notOneFile)
        #expect(Feeding.refusal([a, b]) == .notOneFile)
        #expect(Feeding.refusal([dir]) == .folder)
        #expect(Feeding.refusal([dir.appendingPathComponent("missing")]) == .unreadable)
        #expect(Feeding.refusal([URL(string: "https://example.com/a.txt")!]) == .unreadable)
        #expect(Feeding.refusal([URL(fileURLWithPath: "/System/Applications/Calculator.app")]) == .app)
        let link = dir.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: a)
        #expect(Feeding.refusal([link]) == .notRegularFile)
        let app = dir.appendingPathComponent("Fake.app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        #expect(Feeding.refusal([app]) == .app)
    }

    @Test func refusesExternalNetworkAndUnknownVolumes() {
        let changes: [(inout FileFacts) -> Void] = [
            { $0.isInternal = false }, { $0.isInternal = nil }, { $0.isLocal = false }, { $0.isLocal = nil },
            { $0.isRemovable = true }, { $0.isRemovable = nil }, { $0.isEjectable = true }, { $0.isEjectable = nil },
            { $0.path = "/Users/me/Library/CloudStorage/Dropbox/a.txt" },
        ]
        for c in changes { var f = FileFacts(); c(&f); #expect(Feeding.refusal(f) == .externalOrNetwork) }
        var t = FileFacts(); t.path = "/Users/me/.Trash/a.txt"
        #expect(Feeding.refusal(t) == .alreadyInTrash)
    }

    @Test func eatThenUndoRestoresTheFile() throws {
        let a = try file("snack-\(UUID().uuidString).txt")
        let s = try Feeding.eat([a])
        #expect(!FileManager.default.fileExists(atPath: a.path))
        #expect(s.trashed.path.contains(".Trash"))
        try Feeding.undo(s)
        #expect(try Data(contentsOf: a) == Data("x".utf8))
    }

    @Test func undoNeverOverwrites() throws {
        let a = try file("snack-\(UUID().uuidString).txt")
        let s = try Feeding.eat([a])
        try Data("new".utf8).write(to: a)
        #expect(throws: (any Error).self) { try Feeding.undo(s) }
        #expect(try Data(contentsOf: a) == Data("new".utf8))
        try FileManager.default.removeItem(at: a)
        try Feeding.undo(s) // leave nothing behind in the real Trash
    }

    @Test func eatRefusesFolders() {
        #expect(throws: Refusal.folder) { try Feeding.eat([dir]) }
        #expect(FileManager.default.fileExists(atPath: dir.path))
    }
}
