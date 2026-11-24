import XCTest
import Foundation
import CryptoKit
import CoreText
import ZIPFoundation
@testable import CollaboraRuntimeManager

final class ResourceTests: XCTestCase {
    func testInstallOfflineAndTampering() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let zip = root.appendingPathComponent("pack.zip")
        let archive = try Archive(url: zip, accessMode: .create)
        let contents = Data([0, 1, 0, 0, 42])
        try archive.addEntry(with: "font.ttf", type: .file, uncompressedSize: Int64(contents.count)) { position, size in
            contents.subdata(in: Int(position)..<(Int(position) + size))
        }
        let archiveData = try Data(contentsOf: zip)
        func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
        let manifest: [String: Any] = ["schemaVersion": 1, "platform": "ios", "bridgeProtocol": 1, "engineBuildId": "engine", "resourceVersion": "v1", "webBuildId": "web", "packs": [["id": "font", "required": true, "kind": "data", "url": "font.zip", "compressedBytes": archiveData.count, "expandedBytes": contents.count, "sha256": digest(archiveData), "mount": "fonts/main", "files": [["path": "font.ttf", "size": contents.count, "sha256": digest(contents)]]]]]
        let bytes = try JSONSerialization.data(withJSONObject: manifest)
        let key = Curve25519.Signing.PrivateKey()
        let signature = try key.signature(for: bytes)
        let locator = ResourceLocator(bundledRoot: root, writableRoot: root.appendingPathComponent("private"))
        let verifier = ResourceManifestVerifier(publicKey: key.publicKey.rawRepresentation, engineBuildID: "engine", webBuildID: "web", allowedMounts: ["fonts/main"])
        let installer = ResourceInstaller(locator: locator, verifier: verifier)
        let installed = try installer.install(manifestBytes: bytes, signature: signature, archives: ["font": zip])
        XCTAssertEqual(try installer.activeResources().path, installed.path)
        try FileManager.default.removeItem(at: locator.writableRoot.appendingPathComponent("active.json"))
        XCTAssertEqual(try installer.install(manifestBytes: bytes, signature: signature, archives: ["font": zip]).path, installed.path)
        XCTAssertEqual(try installer.activeResources().path, installed.path)
        let unlistedMount = installed.appendingPathComponent("fonts/extra")
        try FileManager.default.createDirectory(at: unlistedMount, withIntermediateDirectories: true)
        try contents.write(to: unlistedMount.appendingPathComponent("not-signed.ttf"))
        let coordinator = ResourceRuntimeCoordinator(locator: locator)
        let first = expectation(description: "first cached initialization")
        let second = expectation(description: "concurrent cached initialization")
        let base = URL(string: "https://example.com/resources/")!
        for expectation in [first, second] {
            coordinator.initialize(baseURL: base, engineBuildID: "engine", webBuildID: "web", publicKey: key.publicKey.rawRepresentation, allowedMounts: ["fonts/main", "fonts/extra"], progress: { _, _, _ in }, completion: { result in
                XCTAssertEqual(try? result.get().root.path, installed.path)
                XCTAssertEqual(try? result.get().fontDirectories.count, 1)
                XCTAssertTrue(Thread.isMainThread)
                expectation.fulfill()
            })
        }
        wait(for: [first, second], timeout: 5)
        let extra = installed.appendingPathComponent("fonts/main/unlisted.ttf")
        try contents.write(to: extra)
        XCTAssertThrowsError(try installer.activeResources())
        try FileManager.default.removeItem(at: extra)
        try Data([0]).write(to: installed.appendingPathComponent("fonts/main/font.ttf"))
        XCTAssertThrowsError(try installer.activeResources())
        let repaired = try installer.install(manifestBytes: bytes, signature: signature, archives: ["font": zip])
        XCTAssertEqual(try installer.activeResources().path, repaired.path)
        let quarantine = locator.writableRoot.appendingPathComponent("resources/.quarantine")
        let preserved = try FileManager.default.contentsOfDirectory(at: quarantine, includingPropertiesForKeys: nil)
        XCTAssertEqual(preserved.count, 1)
        XCTAssertEqual(try Data(contentsOf: preserved[0].appendingPathComponent("fonts/main/font.ttf")), Data([0]))
        XCTAssertThrowsError(try verifier.verify(bytes: bytes, signature: Data(repeating: 0, count: 64)))
    }
    func testRejectUnsafeArchivesAndKeepOldCache() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let key = Curve25519.Signing.PrivateKey()
        let data = Data([0, 1, 0, 0, 42])
        func hash(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
        let locator = ResourceLocator(bundledRoot: root, writableRoot: root.appendingPathComponent("private"))
        let verifier = ResourceManifestVerifier(publicKey: key.publicKey.rawRepresentation, engineBuildID: "engine", webBuildID: "web", allowedMounts: ["fonts/main"])
        let installer = ResourceInstaller(locator: locator, verifier: verifier)
        func run(version: String, paths: [(String, Entry.EntryType)], badHash: Bool = false, badSize: Bool = false) throws -> URL {
            let zip = root.appendingPathComponent(version + ".zip")
            let archive = try Archive(url: zip, accessMode: .create)
            for (path, type) in paths {
                try archive.addEntry(with: path, type: type, uncompressedSize: Int64(data.count)) { position, size in
                    data.subdata(in: Int(position)..<(Int(position) + size))
                }
            }
            let archiveData = try Data(contentsOf: zip)
            let manifest: [String: Any] = ["schemaVersion": 1, "platform": "ios", "bridgeProtocol": 1, "engineBuildId": "engine", "resourceVersion": version, "webBuildId": "web", "packs": [["id": "font", "required": true, "kind": "data", "url": "font.zip", "compressedBytes": archiveData.count + (badSize ? 1 : 0), "expandedBytes": data.count, "sha256": badHash ? String(repeating: "0", count: 64) : hash(archiveData), "mount": "fonts/main", "files": [["path": "font.ttf", "size": data.count, "sha256": hash(data)]]]]]
            let bytes = try JSONSerialization.data(withJSONObject: manifest)
            return try installer.install(manifestBytes: bytes, signature: key.signature(for: bytes), archives: ["font": zip])
        }
        let old = try run(version: "v1", paths: [("font.ttf", .file)])
        XCTAssertThrowsError(try run(version: "v2", paths: [("../font.ttf", .file)]))
        XCTAssertThrowsError(try run(version: "v3", paths: [("font.ttf", .symlink)]))
        XCTAssertThrowsError(try run(version: "v4", paths: [("font.ttf", .file), ("FONT.ttf", .file)]))
        XCTAssertThrowsError(try run(version: "v5", paths: [("font.ttf", .file)], badHash: true))
        XCTAssertThrowsError(try run(version: "v6", paths: [("font.ttf", .file)], badSize: true))
        XCTAssertEqual(try installer.activeResources().path, old.path)
    }

    func testRealHTTPSDownloadWhenEnabled() throws {
        guard ProcessInfo.processInfo.environment["COLLABORA_NETWORK_TEST"] == "1" else { throw XCTSkip("explicit network opt-in required") }
        let url = URL(string: "https://www.apple.com/robots.txt")!
        let fetched = expectation(description: "fetch baseline via system TLS")
        var baseline: Data?
        URLSession.shared.dataTask(with: url) { data, _, _ in baseline = data; fetched.fulfill() }.resume()
        wait(for: [fetched], timeout: 30)
        guard let bytes = baseline, !bytes.isEmpty else { XCTFail("baseline HTTPS request failed"); return }
        let hash = SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let completed = expectation(description: "verified HTTPS download")
        var result: Result<URL, Error>?
        let transfer = try ResourceDownloader(source: url, destination: root.appendingPathComponent("one.part"), expectedBytes: Int64(bytes.count), expectedHash: hash, progress: { _, _ in }, completion: { value in result = value; completed.fulfill() })
        transfer.start()
        wait(for: [completed], timeout: 30)
        XCTAssertEqual(try Data(contentsOf: result!.get()), bytes)
        let rejected = expectation(description: "wrong hash rejected")
        var failed = false
        let bad = try ResourceDownloader(source: url, destination: root.appendingPathComponent("two.part"), expectedBytes: Int64(bytes.count), expectedHash: String(repeating: "0", count: 64), progress: { _, _ in }, completion: { value in if case .failure = value { failed = true }; rejected.fulfill() })
        bad.start()
        wait(for: [rejected], timeout: 30)
        XCTAssertTrue(failed)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("two.part").path))
        let cancelled = expectation(description: "cancelled transfer completes")
        var cancelledResult: Result<URL, Error>?
        let cancelTransfer = try ResourceDownloader(source: url, destination: root.appendingPathComponent("cancel.part"), expectedBytes: Int64(bytes.count), expectedHash: hash, progress: { _, _ in }, completion: { value in cancelledResult = value; cancelled.fulfill() })
        cancelTransfer.start(); cancelTransfer.cancel()
        wait(for: [cancelled], timeout: 30)
        if case .success = cancelledResult { XCTFail("cancelled request must not succeed") }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("cancel.part").path))
    }

    func testPublishedFontFixtureWhenEnabled() throws {
        guard let path = ProcessInfo.processInfo.environment["COLLABORA_PUBLISH_FIXTURE"] else { throw XCTSkip("explicit publisher fixture required") }
        let source = URL(fileURLWithPath: path, isDirectory: true)
        let bytes = try Data(contentsOf: source.appendingPathComponent("out/manifest.json"))
        let signature = try Data(contentsOf: source.appendingPathComponent("out/manifest.sig"))
        let key = try Data(contentsOf: source.appendingPathComponent("public.key"))
        let verifier = ResourceManifestVerifier(publicKey: key, engineBuildID: "engine", webBuildID: "web", allowedMounts: ["fonts/truetype"])
        let manifest = try verifier.verify(bytes: bytes, signature: signature)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let locator = ResourceLocator(bundledRoot: root, writableRoot: root)
        let installer = ResourceInstaller(locator: locator, verifier: verifier)
        let pack = manifest.packs[0]
        let installed = try installer.install(manifestBytes: bytes, signature: signature, archives: [pack.id: source.appendingPathComponent("out/" + pack.url)])
        XCTAssertEqual(try installer.activeResources().path, installed.path)
    }

    func testRealPublishedFontsWhenEnabled() throws {
        guard let path = ProcessInfo.processInfo.environment["COLLABORA_REAL_PACKAGE"],
              let configPath = ProcessInfo.processInfo.environment["COLLABORA_REAL_CONFIG"] else { throw XCTSkip("explicit real package required") }
        let source = URL(fileURLWithPath: path, isDirectory: true)
        let bytes = try Data(contentsOf: source.appendingPathComponent("manifest.json"))
        let signature = try Data(contentsOf: source.appendingPathComponent("manifest.sig"))
        let config = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: configPath))) as! [String: Any]
        let key = Data(base64Encoded: config["publicKey"] as! String)!
        let verifier = ResourceManifestVerifier(publicKey: key, engineBuildID: config["engineBuildId"] as! String, webBuildID: config["webBuildId"] as! String, allowedMounts: Set(config["allowedMounts"] as! [String]))
        let manifest = try verifier.verify(bytes: bytes, signature: signature)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let locator = ResourceLocator(bundledRoot: root, writableRoot: root)
        let installer = ResourceInstaller(locator: locator, verifier: verifier)
        let pack = manifest.packs[0]
        let installed = try installer.install(manifestBytes: bytes, signature: signature, archives: [pack.id: source.appendingPathComponent(pack.url)])
        XCTAssertEqual(try installer.activeResources().path, installed.path)
        try ResourceFontRegistrar.register([installed.appendingPathComponent(pack.mount)])
        try ResourceFontRegistrar.register([installed.appendingPathComponent(pack.mount)])
    }

    func testDeployedResourceServiceWhenEnabled() throws {
        guard let baseText = ProcessInfo.processInfo.environment["COLLABORA_SERVICE_URL"], let base = URL(string: baseText),
              let configPath = ProcessInfo.processInfo.environment["COLLABORA_REAL_CONFIG"] else { throw XCTSkip("explicit deployed service required") }
        let config = try JSONSerialization.jsonObject(with: Data(contentsOf: URL(fileURLWithPath: configPath))) as! [String: Any]
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let locator = ResourceLocator(bundledRoot: root, writableRoot: root)
        let coordinator = ResourceRuntimeCoordinator(locator: locator)
        let ready = expectation(description: "deployed signed resources ready")
        var received: Result<ResourceRuntimeCoordinator.Ready, Error>?
        coordinator.initialize(baseURL: base, engineBuildID: config["engineBuildId"] as! String, webBuildID: config["webBuildId"] as! String, publicKey: Data(base64Encoded: config["publicKey"] as! String)!, allowedMounts: Set(config["allowedMounts"] as! [String]), progress: { _, _, _ in }, completion: { result in received = result; ready.fulfill() })
        wait(for: [ready], timeout: 600)
        let result = try XCTUnwrap(received).get()
        XCTAssertEqual(result.fontDirectories.count, 1)
        try ResourceFontRegistrar.register(result.fontDirectories)
        let verifier = ResourceManifestVerifier(publicKey: Data(base64Encoded: config["publicKey"] as! String)!, engineBuildID: config["engineBuildId"] as! String, webBuildID: config["webBuildId"] as! String, allowedMounts: Set(config["allowedMounts"] as! [String]))
        XCTAssertEqual(try ResourceInstaller(locator: locator, verifier: verifier).activeResources().path, result.root.path)
    }

    func testDetectExtensionlessWordContainers() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let docx = root.appendingPathComponent("word-download")
        let zip = try Archive(url: docx, accessMode: .create)
        for name in ["[Content_Types].xml", "word/document.xml"] {
            let data = Data("<xml/>".utf8)
            try zip.addEntry(with: name, type: .file, uncompressedSize: Int64(data.count)) { position, size in
                data.subdata(in: Int(position)..<(Int(position) + size))
            }
        }
        XCTAssertEqual(try DocumentWorkspace.detectWordExtension(docx), "docx")
        let wrong = root.appendingPathComponent("not-word")
        let otherZip = try Archive(url: wrong, accessMode: .create)
        let content = Data("data".utf8)
        try otherZip.addEntry(with: "other.xml", type: .file, uncompressedSize: Int64(content.count)) { position, size in
            content.subdata(in: Int(position)..<(Int(position) + size))
        }
        XCTAssertThrowsError(try DocumentWorkspace.detectWordExtension(wrong))
        var ole = Data(repeating: 0, count: 2048)
        ole.replaceSubrange(0..<8, with: [0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1])
        ole[28] = 0xfe; ole[29] = 0xff; ole[30] = 9; ole[44] = 1
        ole.replaceSubrange(76..<512, with: Data(repeating: 0xff, count: 436))
        ole[76] = 2; ole[77] = 0; ole[78] = 0; ole[79] = 0
        ole.replaceSubrange(1536..<2048, with: Data(repeating: 0xff, count: 512))
        ole.replaceSubrange(1536..<1540, with: [1, 0, 0, 0])
        ole.replaceSubrange(1540..<1544, with: [0xfe, 0xff, 0xff, 0xff])
        ole.replaceSubrange(1544..<1548, with: [0xfd, 0xff, 0xff, 0xff])
        let name = Data("WordDocument".utf16.flatMap { [UInt8($0 & 0xff), UInt8($0 >> 8)] })
        ole.replaceSubrange(1024..<(1024 + name.count), with: name)
        ole[1024 + 64] = UInt8(name.count + 2); ole[1024 + 66] = 2
        let doc = root.appendingPathComponent("word-binary")
        try ole.write(to: doc)
        XCTAssertEqual(try DocumentWorkspace.detectWordExtension(doc), "doc")
        ole.replaceSubrange(1024..<(1024 + name.count), with: Data(repeating: 0, count: name.count))
        try ole.write(to: doc)
        XCTAssertThrowsError(try DocumentWorkspace.detectWordExtension(doc))
    }

    func testRealWordContainersWhenEnabled() throws {
        guard let doc = ProcessInfo.processInfo.environment["COLLABORA_DOC_FIXTURE"],
              let docx = ProcessInfo.processInfo.environment["COLLABORA_DOCX_FIXTURE"] else { throw XCTSkip("explicit upstream fixtures required") }
        XCTAssertEqual(try DocumentWorkspace.detectWordExtension(URL(fileURLWithPath: doc)), "doc")
        XCTAssertEqual(try DocumentWorkspace.detectWordExtension(URL(fileURLWithPath: docx)), "docx")
    }

    func testFontRegistrationFailureReportsFontAndCoreTextDetails() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try Data([0, 1, 0, 0, 42]).write(to: root.appendingPathComponent("invalid.ttf"))
        try Data([0, 1, 0, 0, 43]).write(to: root.appendingPathComponent("second.ttf"))
        XCTAssertThrowsError(try ResourceFontRegistrar.register([root])) { error in
            let message = error.localizedDescription
            XCTAssertTrue(message.contains("invalid.ttf"))
            XCTAssertTrue(message.contains("second.ttf"))
            XCTAssertTrue(message.contains("CoreText"))
            XCTAssertTrue(message.contains("userInfo="))
            XCTAssertFalse(message.contains(root.path))
        }
    }

    func testDuplicateFontRequiresEveryExactPostScriptName() throws {
        guard let path = ProcessInfo.processInfo.environment["COLLABORA_DUPLICATE_FONT_FIXTURE"] else { throw XCTSkip("explicit font fixture required") }
        let url = URL(fileURLWithPath: path)
        let descriptors = try XCTUnwrap(CTFontManagerCreateFontDescriptorsFromURL(url as CFURL) as? [CTFontDescriptor])
        let names = try descriptors.map { try XCTUnwrap(CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String) }
        XCTAssertFalse(names.isEmpty)
        let domain = kCTFontManagerErrorDomain as String
        let exact: (String) -> ResourceFontRegistrar.ResolvedFace = { name in .init(name: name, url: nil) }
        let fallback: (String) -> ResourceFontRegistrar.ResolvedFace = { _ in .init(name: "FallbackFont", url: nil) }
        XCTAssertEqual(ResourceFontRegistrar.matchingAvailableNames(url, domain: domain, code: 305, available: [], resolve: exact)?.map { $0.name }, names)
        XCTAssertEqual(ResourceFontRegistrar.matchingAvailableNames(url, domain: domain, code: 105, available: Set(names), resolve: exact)?.map { $0.name }, names)
        XCTAssertNil(ResourceFontRegistrar.matchingAvailableNames(url, domain: domain, code: 305, available: Set(names), resolve: fallback))
        XCTAssertNil(ResourceFontRegistrar.matchingAvailableNames(url, domain: domain, code: 103, available: Set(names), resolve: exact))
        XCTAssertNil(ResourceFontRegistrar.matchingAvailableNames(url, domain: "other", code: 305, available: Set(names), resolve: exact))
        if names.count > 1 {
            let partial: (String) -> ResourceFontRegistrar.ResolvedFace = { name in .init(name: name == names.last ? "FallbackFont" : name, url: nil) }
            XCTAssertNil(ResourceFontRegistrar.matchingAvailableNames(url, domain: domain, code: 305, available: Set(names), resolve: partial))
        }
    }

    func testRealCoreTextMatchingRejectsFallback() throws {
        let systemFont = URL(fileURLWithPath: "/System/Library/Fonts/Helvetica.ttc")
        guard FileManager.default.fileExists(atPath: systemFont.path) else { throw XCTSkip("macOS system font fixture required") }
        let available = Set((CTFontManagerCopyAvailablePostScriptNames() as? [String]) ?? [])
        let faces = try XCTUnwrap(ResourceFontRegistrar.matchingAvailableNames(systemFont, domain: kCTFontManagerErrorDomain as String, code: 305, available: available))
        XCTAssertFalse(faces.isEmpty)
        for face in faces { XCTAssertFalse(face.name.isEmpty) }
        let fallback = CTFontCreateWithName("Collabora-Nonexistent-Unique-PostScript-Name" as CFString, 12, nil)
        XCTAssertNotEqual(CTFontCopyPostScriptName(fallback) as String, "Collabora-Nonexistent-Unique-PostScript-Name")
    }

    func testBatchFailureRollsBackSuccessfulRegistrations() throws {
        guard let path = ProcessInfo.processInfo.environment["COLLABORA_DUPLICATE_FONT_FIXTURE"] else { throw XCTSkip("explicit font fixture required") }
        let source = URL(fileURLWithPath: path)
        let descriptors = try XCTUnwrap(CTFontManagerCreateFontDescriptorsFromURL(source as CFURL) as? [CTFontDescriptor])
        let names = Set(try descriptors.map { try XCTUnwrap(CTFontDescriptorCopyAttribute($0, kCTFontNameAttribute) as? String) })
        let before = Set((CTFontManagerCopyAvailablePostScriptNames() as? [String]) ?? [])
        if !names.isDisjoint(with: before) { throw XCTSkip("fixture names already registered") }
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.copyItem(at: source, to: root.appendingPathComponent("valid.ttf"))
        try Data([0, 1, 0, 0, 42]).write(to: root.appendingPathComponent("invalid.ttf"))
        XCTAssertThrowsError(try ResourceFontRegistrar.register([root]))
        let after = Set((CTFontManagerCopyAvailablePostScriptNames() as? [String]) ?? [])
        XCTAssertTrue(names.isDisjoint(with: after))
    }

}
