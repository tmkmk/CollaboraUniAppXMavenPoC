import Foundation
import CryptoKit
import ZIPFoundation

/// Installs only signed, enumerated data files into a private immutable version directory.
public final class ResourceInstaller {
    public enum InstallError: Error { case invalidArchive, invalidEntry, sizeMismatch, hashMismatch, invalidContent, existingVersion, insufficientSpace, invalidCache }
    private let locator: ResourceLocator
    private let verifier: ResourceManifestVerifier
    private let fm = FileManager.default
    public init(locator: ResourceLocator, verifier: ResourceManifestVerifier) {
        self.locator = locator
        self.verifier = verifier
    }

    /// Archives must already have passed ResourceDownloader's compressed size and hash checks.
    /// Rechecks them here so callers cannot bypass the installer trust boundary.
    public func install(manifestBytes: Data, signature: Data, archives: [String: URL]) throws -> URL {
        let manifest = try verifier.verify(bytes: manifestBytes, signature: signature)
        try locator.prepareDirectories()
        let stage = locator.writableRoot.appendingPathComponent("staging/" + UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }
        let contents = stage.appendingPathComponent("contents", isDirectory: true)
        try fm.createDirectory(at: contents, withIntermediateDirectories: true)
        let selected = manifest.packs.filter { $0.required || archives[$0.id] != nil }
        let needed = selected.reduce(Int64(0)) { $0 + $1.expandedBytes + $1.compressedBytes }
        let available = try locator.writableRoot.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        guard let free = available, Int64(free) >= needed else { throw InstallError.insufficientSpace }
        for pack in selected {
            guard let zip = archives[pack.id] else { throw InstallError.invalidArchive }
            try verifyFile(zip, size: pack.compressedBytes, hash: pack.sha256)
            let root = try locator.containedURL(pack.mount, under: contents)
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let expected = Dictionary(uniqueKeysWithValues: pack.files.map { ($0.path, $0) })
            var seen = Set<String>()
            var archivePaths = Set<String>()
            let archive = try Archive(url: zip, accessMode: .read)
            var count = 0
            for entry in archive {
                count += 1
                guard count <= 40000 else { throw InstallError.invalidEntry }
                let path = entry.path
                let normalized = path.hasSuffix("/") ? String(path.dropLast()) : path
                guard archivePaths.insert(normalized.lowercased()).inserted else { throw InstallError.invalidEntry }
                if entry.type == .directory {
                    let directoryPath = path.hasSuffix("/") ? String(path.dropLast()) : path
                    _ = try locator.containedURL(directoryPath, under: root)
                    continue
                }
                guard entry.type == .file, let file = expected[path], seen.insert(path).inserted,
                      entry.uncompressedSize == UInt64(file.size), allowed(path: path, mount: pack.mount) else { throw InstallError.invalidEntry }
                let destination = try locator.containedURL(path, under: root)
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                guard fm.createFile(atPath: destination.path, contents: nil, attributes: [.posixPermissions: 0o600]) else { throw InstallError.invalidEntry }
                let handle = try FileHandle(forWritingTo: destination)
                var written: Int64 = 0
                var sha = SHA256()
                do {
                    _ = try archive.extract(entry) { data in
                        written += Int64(data.count)
                        guard written <= file.size else { throw InstallError.sizeMismatch }
                        sha.update(data: data)
                        try handle.write(contentsOf: data)
                    }
                    try handle.close()
                } catch { try? handle.close(); throw error }
                guard written == file.size else { throw InstallError.sizeMismatch }
                guard sha.finalize().map({ String(format: "%02x", $0) }).joined() == file.sha256 else { throw InstallError.hashMismatch }
                try validateContent(destination)
            }
            guard seen.count == expected.count else { throw InstallError.invalidArchive }
        }
        try manifestBytes.write(to: contents.appendingPathComponent(".manifest.json"), options: .atomic)
        try signature.write(to: contents.appendingPathComponent(".manifest.sig"), options: .atomic)
        let installed = try locator.installedResources(engine: manifest.engineBuildId, version: manifest.resourceVersion)
        try fm.createDirectory(at: installed.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: installed.path) {
            var corrupt = false
            do {
                let oldBytes = try readSmall(try locator.containedURL(".manifest.json", under: installed), limit: 8 * 1024 * 1024)
                let oldSignature = try readSmall(try locator.containedURL(".manifest.sig", under: installed), limit: 64)
                let oldManifest = try verifier.verify(bytes: oldBytes, signature: oldSignature)
                guard oldManifest.engineBuildId == manifest.engineBuildId, oldManifest.resourceVersion == manifest.resourceVersion else { throw InstallError.invalidCache }
                try verifyInstalled(oldManifest, root: installed)
                // A valid immutable version must never be silently replaced with different signed data.
                guard oldBytes == manifestBytes, oldSignature == signature else { throw InstallError.existingVersion }
            } catch InstallError.existingVersion { throw InstallError.existingVersion }
            catch { corrupt = true }
            if corrupt {
                // Preserve damaged data inside the plugin cache. Both renames are on the same filesystem.
                let quarantine = try locator.containedURL("resources/.quarantine/" + UUID().uuidString, under: locator.writableRoot)
                try fm.createDirectory(at: quarantine.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: installed, to: quarantine)
                do { try fm.moveItem(at: contents, to: installed) }
                catch {
                    // Best effort rollback; if interrupted, the quarantined copy remains available.
                    try? fm.moveItem(at: quarantine, to: installed)
                    throw error
                }
            }
        } else {
            try fm.moveItem(at: contents, to: installed)
        }
        let record = try JSONEncoder().encode(Active(engine: manifest.engineBuildId, version: manifest.resourceVersion))
        try record.write(to: locator.writableRoot.appendingPathComponent("active.json"), options: .atomic)
        return installed
    }

    /// Verifies the cached signature and every required file before offline use.
    public func activeResources() throws -> URL {
        let activeURL = try locator.containedURL("active.json", under: locator.writableRoot)
        let record = try JSONDecoder().decode(Active.self, from: readSmall(activeURL, limit: 4096))
        let root = try locator.installedResources(engine: record.engine, version: record.version)
        let bytes = try readSmall(try locator.containedURL(".manifest.json", under: root), limit: 8 * 1024 * 1024)
        let signature = try readSmall(try locator.containedURL(".manifest.sig", under: root), limit: 64)
        let manifest = try verifier.verify(bytes: bytes, signature: signature)
        guard manifest.engineBuildId == record.engine, manifest.resourceVersion == record.version else { throw InstallError.invalidCache }
        try verifyInstalled(manifest, root: root)
        return root
    }
    private func verifyInstalled(_ manifest: ResourceManifest, root: URL) throws {
        for pack in manifest.packs {
            let mount = try locator.containedURL(pack.mount, under: root)
            if !pack.required && !fm.fileExists(atPath: mount.path) { continue }
            let expectedPaths = Set(pack.files.map { $0.path })
            var observedPaths = Set<String>()
            let canonicalMount = mount.resolvingSymlinksInPath().standardizedFileURL.path
            let mountPrefix = canonicalMount.hasSuffix("/") ? canonicalMount : canonicalMount + "/"
            var enumerationError: Error?
            guard let enumerator = fm.enumerator(at: mount, includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey], options: [], errorHandler: { _, error in enumerationError = error; return false }) else { throw InstallError.invalidCache }
            for case let item as URL in enumerator {
                let values = try item.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey])
                guard values.isSymbolicLink != true else { throw InstallError.invalidCache }
                if values.isDirectory == true { continue }
                let canonicalItem = item.resolvingSymlinksInPath().standardizedFileURL.path
                guard values.isRegularFile == true, canonicalItem.hasPrefix(mountPrefix) else { throw InstallError.invalidCache }
                let relative = String(canonicalItem.dropFirst(mountPrefix.count))
                guard expectedPaths.contains(relative), observedPaths.insert(relative).inserted else { throw InstallError.invalidCache }
            }
            if let error = enumerationError { throw error }
            guard observedPaths == expectedPaths else { throw InstallError.invalidCache }
            for file in pack.files {
                guard allowed(path: file.path, mount: pack.mount) else { throw InstallError.invalidCache }
                let url = try locator.containedURL(file.path, under: mount)
                try verifyFile(url, size: file.size, hash: file.sha256)
                try validateContent(url)
            }
        }
    }
    private func readSmall(_ url: URL, limit: Int) throws -> Data {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size >= 0, size <= limit else { throw InstallError.invalidCache }
        let bytes = try Data(contentsOf: url)
        guard bytes.count <= limit else { throw InstallError.invalidCache }
        return bytes
    }
    private struct Active: Codable { let engine: String; let version: String }
    private func verifyFile(_ url: URL, size: Int64, hash: String) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true, Int64(values.fileSize ?? -1) == size else { throw InstallError.sizeMismatch }
        let input = try FileHandle(forReadingFrom: url)
        defer { try? input.close() }
        var digest = SHA256()
        while let data = try input.read(upToCount: 1024 * 1024), !data.isEmpty { digest.update(data: data) }
        guard digest.finalize().map({ String(format: "%02x", $0) }).joined() == hash else { throw InstallError.hashMismatch }
    }
    private func allowed(path: String, mount: String) -> Bool {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        let first = mount.split(separator: "/").first.map(String.init) ?? ""
        return (first == "fonts" && ["ttf", "otf", "ttc"].contains(ext)) ||
            (first == "dictionaries" && ["dic", "aff"].contains(ext))
    }
    private func validateContent(_ url: URL) throws {
        let ext = url.pathExtension.lowercased()
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let prefix = try handle.read(upToCount: 4) ?? Data()
        if ["ttf", "otf", "ttc"].contains(ext) {
            guard [Data([0, 1, 0, 0]), Data("OTTO".utf8), Data("ttcf".utf8), Data("true".utf8)].contains(prefix) else { throw InstallError.invalidContent }
        } else {
            // Dictionary resources are data; reject binary executables and embedded NUL bytes.
            guard !prefix.contains(0) else { throw InstallError.invalidContent }
            while let chunk = try handle.read(upToCount: 1024 * 1024), !chunk.isEmpty {
                guard !chunk.contains(0) else { throw InstallError.invalidContent }
            }
        }
    }
}
