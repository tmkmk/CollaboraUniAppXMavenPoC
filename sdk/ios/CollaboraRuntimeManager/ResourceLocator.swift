import Foundation

/// Only plugin-owned directories may be created here. No host tmp cleanup.
public struct ResourceLocator {
    public enum LocationError: Error {
        case invalidIdentifier
        case invalidRelativePath
        case pathEscapesRoot
        case missingResource
    }

    public let bundledRoot: URL
    public let writableRoot: URL
    private let manager: FileManager

    public init(bundle: Bundle, manager: FileManager = .default) throws {
        guard let resources = bundle.resourceURL else {
            throw LocationError.missingResource
        }
        bundledRoot = resources
        let support = try manager.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                      appropriateFor: nil, create: true)
        writableRoot = support.appendingPathComponent("Collabora", isDirectory: true)
        self.manager = manager
    }

    public init(bundledRoot: URL, writableRoot: URL, manager: FileManager = .default) {
        self.bundledRoot = bundledRoot
        self.writableRoot = writableRoot
        self.manager = manager
    }

    public func prepareDirectories() throws {
        try manager.createDirectory(at: writableRoot, withIntermediateDirectories: true)
        for name in ["resources", "staging", "profiles", "sessions", "exports"] {
            var directory = try containedURL(name, under: writableRoot)
            try manager.createDirectory(at: directory, withIntermediateDirectories: true)
            // Editable documents and profiles are not disposable download caches.
            if name == "resources" || name == "staging" {
                var attributes = URLResourceValues()
                attributes.isExcludedFromBackup = true
                try directory.setResourceValues(attributes)
            }
        }
    }

    public func installedResources(engine: String, version: String) throws -> URL {
        try validateIdentifier(engine)
        try validateIdentifier(version)
        return try containedURL("resources/\(engine)/\(version)", under: writableRoot)
    }

    public func profile(engine: String) throws -> URL {
        try validateIdentifier(engine)
        return try containedURL("profiles/\(engine)", under: writableRoot)
    }

    public func session(_ id: UUID) throws -> URL {
        return try containedURL("sessions/\(id.uuidString)", under: writableRoot)
    }

    public func exportDirectory(_ id: UUID) throws -> URL {
        return try containedURL("exports/\(id.uuidString)", under: writableRoot)
    }

    /// The installer must additionally reject links and duplicate archive entries.
    public func containedURL(_ path: String, under root: URL) throws -> URL {
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard !path.isEmpty, !path.contains("\\"), !path.contains("\0"),
              components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else {
            throw LocationError.invalidRelativePath
        }
        let resolvedRoot = root.resolvingSymlinksInPath().standardizedFileURL
        var candidate = resolvedRoot
        for component in components {
            candidate.appendPathComponent(String(component))
            if let values = try? candidate.resourceValues(forKeys: [.isSymbolicLinkKey]), values.isSymbolicLink == true {
                throw LocationError.pathEscapesRoot
            }
        }
        let destination = candidate.resolvingSymlinksInPath().standardizedFileURL
        guard destination.path.hasPrefix(resolvedRoot.path + "/") else {
            throw LocationError.pathEscapesRoot
        }
        return destination
    }

    private func validateIdentifier(_ value: String) throws {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.")
        guard !value.isEmpty, value.count <= 128, value != ".", value != "..",
              value.unicodeScalars.allSatisfy({ allowed.contains($0) }) else {
            throw LocationError.invalidIdentifier
        }
    }
}
