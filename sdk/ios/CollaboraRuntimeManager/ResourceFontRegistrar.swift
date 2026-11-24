import Foundation
import CoreText

/// Call once, before the engine first builds its system font list.
public enum ResourceFontRegistrar {
    public enum RegistrationError: LocalizedError {
        case invalidDirectory, invalidFile, registrationFailures([String])
        public var errorDescription: String? {
            switch self {
            case .invalidDirectory: return "Font resource directory is unavailable"
            case .invalidFile: return "Font resource contains an invalid file"
            case let .registrationFailures(failures): return "CoreText font registration failed (\(failures.count)): " + failures.prefix(8).joined(separator: " | ")
            }
        }
    }
    public struct ReusedFont {
        public let relativePath: String
        public let postScriptNames: [String]
        public let source: String
        public let actualURLs: [String]
    }
    private static let lock = NSLock()
    private static var registeredPaths = Set<String>()
    @discardableResult public static func register(_ directories: [URL]) throws -> [ReusedFont] {
        lock.lock()
        defer { lock.unlock() }
        let manager = FileManager.default
        var registered: [URL] = []
        var reused: [ReusedFont] = []
        var failures: [String] = []
        do {
            for directory in directories {
                let rootValues = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
                var enumerationError: Error?
                guard rootValues.isDirectory == true, rootValues.isSymbolicLink != true,
                      let enumerator = manager.enumerator(at: directory, includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey], options: [], errorHandler: { _, error in enumerationError = error; return false }) else { throw RegistrationError.invalidDirectory }
                for case let url as URL in enumerator {
                    let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey])
                    guard values.isSymbolicLink != true else { throw RegistrationError.invalidFile }
                    if values.isDirectory == true { continue }
                    guard values.isRegularFile == true, ["ttf", "otf", "ttc"].contains(url.pathExtension.lowercased()) else { throw RegistrationError.invalidFile }
                    let path = url.resolvingSymlinksInPath().standardizedFileURL.path
                    if registeredPaths.contains(path) { continue }
                    var error: Unmanaged<CFError>?
                    guard CTFontManagerRegisterFontsForURL(url as CFURL, .process, &error) else {
                        let detail = error?.takeRetainedValue() as Error? as NSError?
                        let root = directory.resolvingSymlinksInPath().standardizedFileURL.path
                        let prefix = root.hasSuffix("/") ? root : root + "/"
                        let fullPath = url.resolvingSymlinksInPath().standardizedFileURL.path
                        let relative = fullPath.hasPrefix(prefix) ? String(fullPath.dropFirst(prefix.count)) : url.lastPathComponent
                        let domain = detail?.domain ?? "CoreText"
                        let code = detail?.code ?? -1
                        let expected = descriptorNames(url)
                        let available = Set((CTFontManagerCopyAvailablePostScriptNames() as? [String]) ?? [])
                        if let faces = matchingAvailableNames(url, domain: domain, code: code, available: available) {
                            let names = faces.map { $0.name }
                            let urls = faces.map { $0.url?.absoluteString ?? "unknown" }
                            let source = names.allSatisfy { available.contains($0) } ? "available-list" : "exact-match-unlisted"
                            reused.append(ReusedFont(relativePath: relative, postScriptNames: names, source: source, actualURLs: urls))
                            NSLog("Collabora font reuse: %@; PostScript=%@; source=%@; actualURLs=%@", relative, names.joined(separator: ","), source, urls.joined(separator: ","))
                            continue
                        }
                        let missing = expected.filter { name in
                            let font = CTFontCreateWithName(name as CFString, 12, nil)
                            return (CTFontCopyPostScriptName(font) as String) != name
                        }
                        let notListed = expected.filter { !available.contains($0) }
                        let rawInfo = detail?.userInfo.map { "\($0.key)=\($0.value)" }.sorted().joined(separator: "; ") ?? ""
                        let info = String(rawInfo.replacingOccurrences(of: prefix, with: "<font-dir>/")
                            .replacingOccurrences(of: directory.absoluteString, with: "<font-dir>/").prefix(2048))
                        let failure = "\(relative) [\(domain):\(code)] expected=\(expected) missing=\(missing) notListed=\(notListed) userInfo=\(info)"
                        NSLog("Collabora font registration failure: %@", failure)
                        failures.append(failure)
                        continue
                    }
                    registered.append(url)
                }
                if let error = enumerationError { throw error }
            }
            if !failures.isEmpty { throw RegistrationError.registrationFailures(failures) }
            for url in registered { registeredPaths.insert(url.resolvingSymlinksInPath().standardizedFileURL.path) }
            return reused
        } catch {
            for url in registered { CTFontManagerUnregisterFontsForURL(url as CFURL, .process, nil) }
            throw error
        }
    }

    struct ResolvedFace { let name: String; let url: URL? }
    private static func descriptorNames(_ url: URL) -> [String] {
        guard let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], !descriptors.isEmpty else { return [] }
        return descriptors.compactMap { CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String }.filter { !$0.isEmpty }
    }
    /// Do not trust CoreText's best-match fallback: verify each actual PostScript name.
    static func matchingAvailableNames(_ url: URL, domain: String, code: Int, available: Set<String>,
                                       resolve: (String) -> ResolvedFace = { name in
        let font = CTFontCreateWithName(name as CFString, 12, nil)
        return ResolvedFace(name: CTFontCopyPostScriptName(font) as String,
                            url: CTFontCopyAttribute(font, kCTFontURLAttribute) as? URL)
    }) -> [ResolvedFace]? {
        guard domain == (kCTFontManagerErrorDomain as String), code == 105 || code == 305,
              let descriptors = CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor], !descriptors.isEmpty else { return nil }
        var matches: [ResolvedFace] = []
        for descriptor in descriptors {
            guard let expected = CTFontDescriptorCopyAttribute(descriptor, kCTFontNameAttribute) as? String,
                  !expected.isEmpty else { return nil }
            let actual = resolve(expected)
            guard actual.name == expected else { return nil }
            matches.append(actual)
        }
        return matches
    }
}
