import Foundation
import UniformTypeIdentifiers

public struct FileFacts: Sendable {
    public var path = "", isFileURL = true
    public var isRegularFile = true, isDirectory = false, isPackage = false, isApp = false
    /// Unknown volume properties stay nil, and unknown is refused.
    public var isInternal: Bool? = true, isLocal: Bool? = true, isRemovable: Bool? = false, isEjectable: Bool? = false
    public init() {}

    public init(url: URL) throws {
        isFileURL = url.isFileURL
        guard isFileURL else { return }
        path = url.standardizedFileURL.path
        let v = try url.resourceValues(forKeys: [
            .isRegularFileKey, .isDirectoryKey, .isPackageKey, .isApplicationKey, .contentTypeKey,
            .volumeIsInternalKey, .volumeIsLocalKey, .volumeIsRemovableKey, .volumeIsEjectableKey,
        ])
        isRegularFile = v.isRegularFile ?? false
        isDirectory = v.isDirectory ?? true
        isPackage = v.isPackage ?? true
        isApp = v.isApplication ?? false || v.contentType?.conforms(to: .application) ?? false || url.pathExtension.lowercased() == "app"
        isInternal = v.volumeIsInternal; isLocal = v.volumeIsLocal
        isRemovable = v.volumeIsRemovable; isEjectable = v.volumeIsEjectable
    }
}

public enum Refusal: Error, Equatable, Sendable { case notOneFile, unreadable, folder, app, notRegularFile, externalOrNetwork, alreadyInTrash }

public struct Snack: Codable, Equatable, Sendable { public var original, trashed: URL }

public enum Feeding {
    public static func refusal(_ f: FileFacts) -> Refusal? {
        if !f.isFileURL { return .unreadable }
        if f.isApp { return .app }
        if f.isDirectory || f.isPackage { return .folder }
        if !f.isRegularFile { return .notRegularFile } // symlinks, sockets, devices
        if f.isInternal != true || f.isLocal != true || f.isRemovable != false || f.isEjectable != false { return .externalOrNetwork }
        // Google Drive, Dropbox and similar are mounted here and would sync the deletion.
        if f.path.contains("/Library/CloudStorage/") { return .externalOrNetwork }
        if f.path.contains("/.Trash/") { return .alreadyInTrash }
        return nil
    }

    public static func refusal(_ urls: [URL]) -> Refusal? {
        guard urls.count == 1 else { return .notOneFile }
        guard let facts = try? FileFacts(url: urls[0]) else { return .unreadable }
        return refusal(facts)
    }

    /// Re-checks the rules, then moves the file to the Trash. Never deletes.
    public static func eat(_ urls: [URL]) throws -> Snack {
        if let r = refusal(urls) { throw r }
        var out: NSURL?
        try FileManager.default.trashItem(at: urls[0], resultingItemURL: &out)
        guard let trashed = out as URL? else { throw CocoaError(.fileNoSuchFile) }
        return Snack(original: urls[0], trashed: trashed)
    }

    /// `moveItem` fails rather than overwriting if something new is at the original path.
    public static func undo(_ s: Snack) throws { try FileManager.default.moveItem(at: s.trashed, to: s.original) }
}
