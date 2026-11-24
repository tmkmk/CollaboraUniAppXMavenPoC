import Foundation
import CryptoKit

public struct ResourceManifest: Decodable {
    public struct Entry: Decodable {
        public let path: String
        public let size: Int64
        public let sha256: String
    }
    public struct Pack: Decodable {
        public let id: String
        public let required: Bool
        public let kind: String
        public let url: String
        public let compressedBytes: Int64
        public let expandedBytes: Int64
        public let sha256: String
        public let mount: String
        public let files: [Entry]
    }
    public let schemaVersion: Int
    public let platform: String
    public let bridgeProtocol: Int
    public let engineBuildId: String
    public let resourceVersion: String
    public let webBuildId: String
    public let packs: [Pack]
}

/// Verifies original manifest bytes before decoding. No network or activation side effects.
public struct ResourceManifestVerifier {
    public enum VerificationError: Error {
        case oversizedManifest, invalidSignature, incompatibleBuild, invalidPack, invalidFile
    }
    public let publicKey: Data
    public let engineBuildID: String
    public let webBuildID: String
    public let allowedMounts: Set<String>

    public init(publicKey: Data, engineBuildID: String, webBuildID: String, allowedMounts: Set<String>) {
        self.publicKey = publicKey
        self.engineBuildID = engineBuildID
        self.webBuildID = webBuildID
        self.allowedMounts = allowedMounts
    }

    public func verify(bytes: Data, signature: Data) throws -> ResourceManifest {
        guard bytes.count <= 8 * 1024 * 1024 else { throw VerificationError.oversizedManifest }
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKey)
        guard key.isValidSignature(signature, for: bytes) else { throw VerificationError.invalidSignature }
        let manifest = try JSONDecoder().decode(ResourceManifest.self, from: bytes)
        guard manifest.schemaVersion == 1, manifest.platform == "ios", manifest.bridgeProtocol == 1,
              manifest.engineBuildId == engineBuildID, manifest.webBuildId == webBuildID,
              safePath(manifest.engineBuildId), !manifest.engineBuildId.contains("/"),
              safePath(manifest.resourceVersion), !manifest.resourceVersion.contains("/") else {
            throw VerificationError.incompatibleBuild
        }
        var ids = Set<String>()
        var mounts = Set<String>()
        guard !manifest.packs.isEmpty, manifest.packs.count <= 32 else { throw VerificationError.invalidPack }
        for pack in manifest.packs {
            guard safePath(pack.id), !pack.id.contains("/"), ids.insert(pack.id).inserted,
                  pack.kind == "data", allowedMounts.contains(pack.mount), safePath(pack.mount),
                  !mounts.contains(where: { $0 == pack.mount.lowercased() || $0.hasPrefix(pack.mount.lowercased() + "/") || pack.mount.lowercased().hasPrefix($0 + "/") }),
                  mounts.insert(pack.mount.lowercased()).inserted,
                  safePath(pack.url), !pack.url.contains("%"), !pack.url.contains(":"),
                  !pack.url.contains("?"), !pack.url.contains("#"), pack.url.hasSuffix(".zip"),
                  validHash(pack.sha256), pack.compressedBytes > 0, pack.compressedBytes <= 512 * 1024 * 1024,
                  pack.expandedBytes > 0, pack.expandedBytes <= 2 * 1024 * 1024 * 1024,
                  !pack.files.isEmpty, pack.files.count <= 20000 else { throw VerificationError.invalidPack }
            var paths = Set<String>()
            var size: Int64 = 0
            for file in pack.files {
                // Actual installer must additionally inspect contents and reject symlink entries.
                guard safePath(file.path), paths.insert(file.path.lowercased()).inserted,
                      file.size >= 0, file.size <= pack.expandedBytes, validHash(file.sha256) else {
                    throw VerificationError.invalidFile
                }
                let next = size.addingReportingOverflow(file.size)
                guard !next.overflow, next.partialValue <= pack.expandedBytes else {
                    throw VerificationError.invalidFile
                }
                size = next.partialValue
            }
            guard size == pack.expandedBytes else { throw VerificationError.invalidPack }
        }
        return manifest
    }

    private func validHash(_ text: String) -> Bool {
        return text.utf8.count == 64 && text.unicodeScalars.allSatisfy {
            CharacterSet(charactersIn: "0123456789abcdef").contains($0)
        }
    }

    private func safePath(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return !path.isEmpty && path.utf8.count <= 512 && !path.contains("\\") &&
            !path.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) &&
            parts.allSatisfy { !$0.isEmpty && $0 != "." && $0 != ".." }
    }
}
