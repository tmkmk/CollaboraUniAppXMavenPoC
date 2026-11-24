import Foundation
import CoreFoundation
@_implementationOnly import CollaboraRuntimeManager

@objcMembers public final class CollaboraEditorBridge: NSObject {
    public static let shared = CollaboraEditorBridge()
    private let worker = DispatchQueue(label: "collabora.document.prepare", qos: .userInitiated)
    private var locator: ResourceLocator?
    private var coordinator: ResourceRuntimeCoordinator?
    private var prepared: [String: DocumentWorkspace] = [:]
    var active: DocumentWorkspace?
    private var savedOutput: String?
    private var confirmedSave = false
    private var saveFailed = false
    private var dirty = false
    private var initialized = false
    private var initializationBase: String?
    private var initializationCallbacks: [(String?) -> Void] = []
    private let maxDocumentBytes: Int64 = 100 * 1024 * 1024
    private override init() { super.init() }

    public func initialize(_ resourceBaseUrl: String, _ progress: @escaping (String, NSNumber, NSNumber, NSNumber, String) -> Void,
                           _ completion: @escaping (String?) -> Void) {
        DispatchQueue.main.async {
            if let current = self.initializationBase {
                guard current == resourceBaseUrl else { completion(BridgeError.invalidConfiguration.localizedDescription); return }
                if self.initialized { completion(nil) } else { self.initializationCallbacks.append(completion) }
                return
            }
            self.initializationBase = resourceBaseUrl
            self.initializationCallbacks.append(completion)
            let finish: (String?) -> Void = { error in
                if error != nil { self.initializationBase = nil }
                let callbacks = self.initializationCallbacks; self.initializationCallbacks.removeAll()
                callbacks.forEach { $0(error) }
            }
            do {
                guard let base = URL(string: resourceBaseUrl), let configURL = Bundle(for: Self.self).url(forResource: "CollaboraBuildConfig", withExtension: "json") else { throw BridgeError.invalidConfiguration }
                let config = try JSONDecoder().decode(BuildConfig.self, from: Data(contentsOf: configURL))
                guard let key = Data(base64Encoded: config.publicKey), key.count == 32 else { throw BridgeError.invalidConfiguration }
                let locator = try ResourceLocator(bundle: Bundle(for: Self.self))
                let coordinator = self.coordinator ?? ResourceRuntimeCoordinator(locator: locator)
                self.locator = locator; self.coordinator = coordinator
                coordinator.initialize(baseURL: base, engineBuildID: config.engineBuildId, webBuildID: config.webBuildId, publicKey: key, allowedMounts: Set(config.allowedMounts), progress: { phase, loaded, total in
                    let percent = total > 0 ? min(99, Double(loaded) / Double(total) * 100) : 0
                    progress(phase, NSNumber(value: percent), NSNumber(value: loaded), NSNumber(value: total), "")
                }, completion: { result in
                    do {
                        let resources = try result.get()
                        try ResourceFontRegistrar.register(resources.fontDirectories)
                        let profile = try locator.profile(engine: config.engineBuildId)
                        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
                        progress("load", 0, 0, 0, "")
                        CENativeEngine.shared().initialize(withProfile: profile) { error in
                            if let error = error { finish(error.localizedDescription); return }
                            self.initialized = true
                            progress("ready", 100, 0, 0, "")
                            finish(nil)
                        }
                    } catch { finish(error.localizedDescription) }
                })
            } catch { finish(error.localizedDescription) }
        }
    }

    public func prepareDocument(_ address: String, _ completion: @escaping (String?, String?) -> Void) {
        DispatchQueue.main.async {
            guard self.initialized, let locator = self.locator else { completion(nil, BridgeError.notReady.localizedDescription); return }
            guard let url = Self.documentURL(address) else { completion(nil, BridgeError.invalidAddress.localizedDescription); return }
            let urlExtension = url.pathExtension.lowercased()
            let knownExtension = ["doc", "docx"].contains(urlExtension) ? urlExtension : nil
            guard !url.isFileURL || knownExtension != nil else { completion(nil, BridgeError.invalidDocument.localizedDescription); return }
            let done: (Result<URL, Error>) -> Void = { result in
                self.worker.async {
                    do {
                        var input = try result.get()
                        let scopedURL = input
                        let scoped = scopedURL.startAccessingSecurityScopedResource()
                        defer { if scoped { scopedURL.stopAccessingSecurityScopedResource() } }
                        defer { if !url.isFileURL { try? FileManager.default.removeItem(at: input) } }
                        let ext = try knownExtension ?? DocumentWorkspace.detectWordExtension(input)
                        if knownExtension == nil {
                            let named = input.deletingPathExtension().appendingPathExtension(ext)
                            try FileManager.default.moveItem(at: input, to: named)
                            input = named
                        }
                        try self.validateDocument(input, ext: ext)
                        let workspace = DocumentWorkspace(locator: locator)
                        let output = try workspace.importLocalDocument(input)
                        try self.validateDocument(output, ext: ext)
                        DispatchQueue.main.async { self.prepared[output.standardizedFileURL.path] = workspace; completion(output.absoluteString, nil) }
                    } catch { DispatchQueue.main.async { completion(nil, error.localizedDescription) } }
                }
            }
            if url.isFileURL { done(.success(url)); return }
            let destination = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + (knownExtension ?? "download"))
            DocumentTransfer(url: url, destination: destination, maxBytes: self.maxDocumentBytes, completion: done).start()
        }
    }

    public func openDocument(_ filePath: String, _ sourceUri: String?, _ userName: String, _ mode: String,
                             _ webOptionsJSON: String?, _ enableTrackChanges: Bool, _ event: @escaping (String) -> Void) throws {
        if !Thread.isMainThread {
            return try DispatchQueue.main.sync { try self.openDocument(filePath, sourceUri, userName, mode, webOptionsJSON, enableTrackChanges, event) }
        }
        guard initialized else { throw BridgeError.notReady }
        guard active == nil, let url = Self.documentURL(filePath), url.isFileURL,
              let workspace = prepared[url.standardizedFileURL.path], ["edit", "readonly", "revision"].contains(mode),
              mode != "revision" || (!userName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && enableTrackChanges) else { throw BridgeError.invalidSession }
        guard (sourceUri == nil || sourceUri == ""), !(mode == "readonly" && enableTrackChanges) else { throw BridgeError.invalidConfiguration }
        var options: [String: Any] = [:]
        if let json = webOptionsJSON {
            guard let data = json.data(using: .utf8), let parsed = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw BridgeError.invalidConfiguration }
            guard parsed.keys.allSatisfy({ $0 == "collaboraFinalView" }) else { throw BridgeError.invalidConfiguration }
            if let value = parsed["collaboraFinalView"] {
                guard CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID() else { throw BridgeError.invalidConfiguration }
            }
            options = parsed
        }
        options["enableTrackChanges"] = enableTrackChanges
        active = workspace; savedOutput = nil; confirmedSave = false; saveFailed = false; dirty = false
        do {
            try CENativeEngine.shared().openWorkingFile(url, author: userName, mode: mode, webOptions: options) { [weak self] native in
                DispatchQueue.main.async { self?.handle(native, workspace: workspace, event: event) }
            }
            prepared.removeValue(forKey: url.standardizedFileURL.path)
        } catch { active = nil; throw error }
    }
    public func sendCommand(_ requestJSON: String) throws -> String {
        if !Thread.isMainThread { return try DispatchQueue.main.sync { try self.sendCommand(requestJSON) } }
        guard active != nil, let data = requestJSON.data(using: .utf8),
              let request = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { throw BridgeError.invalidSession }
        return try CENativeEngine.shared().executeRequest(request)
    }
    func handle(_ raw: [AnyHashable: Any], workspace: DocumentWorkspace, event: @escaping (String) -> Void) {
        guard active === workspace else { return }
        var payload: [String: Any] = [:]
        for (key, value) in raw { if let key = key as? String { payload[key] = value } }
        let type = payload["type"] as? String ?? ""
        if type == "modifiedStatus", payload["modified"] as? Bool == true { dirty = true; savedOutput = nil }
        if type == "saveCompleted", payload["success"] as? Bool == true {
            do {
                guard let path = payload["workingPath"] as? String, let returned = Self.documentURL(path),
                      returned.standardizedFileURL.path == workspace.workingURL?.standardizedFileURL.path else { throw BridgeError.invalidSession }
                let output = try workspace.exportAcknowledgedSave().absoluteString
                savedOutput = output; confirmedSave = true; saveFailed = false; dirty = false; payload["outputPath"] = output
            } catch { payload["success"] = false; payload["errorMsg"] = error.localizedDescription; savedOutput = nil; saveFailed = true }
        } else if type == "saveCompleted" {
            if payload["result"] as? String == "unmodified" {
                saveFailed = false
                dirty = false
            } else {
                saveFailed = true
                savedOutput = nil
            }
        }
        if type == "returned" || type == "closed" {
            if let pending = payload["dirty"] as? Bool { dirty = pending }
            let modified = payload["modified"] as? Bool ?? false
            var returnError: String?
            if payload["success"] as? Bool != true || dirty || saveFailed {
                returnError = payload["errorMsg"] as? String
                if returnError?.isEmpty != false { returnError = "编辑已结束，但未确认可用的保存文件" }
            } else if modified {
                do {
                    guard confirmedSave, let path = payload["workingPath"] as? String,
                          let returned = Self.documentURL(path), returned.isFileURL,
                          returned.standardizedFileURL.path == workspace.workingURL?.standardizedFileURL.path else { throw BridgeError.invalidSession }
                    if savedOutput == nil { savedOutput = try workspace.exportAcknowledgedSave().absoluteString }
                    payload["outputPath"] = savedOutput
                } catch { returnError = error.localizedDescription }
            } else { payload["outputPath"] = "" }
            if let error = returnError {
                payload["type"] = "error"
                payload["sessionClosed"] = true
                payload["errorMsg"] = error
            }
            active = nil
        }
        payload.removeValue(forKey: "workingPath")
        if JSONSerialization.isValidJSONObject(payload), let data = try? JSONSerialization.data(withJSONObject: payload), let text = String(data: data, encoding: .utf8) { event(text) }
    }
    func validateDocument(_ url: URL, ext: String) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0, Int64(size) <= maxDocumentBytes else { throw BridgeError.invalidDocument }
        let handle = try FileHandle(forReadingFrom: url); defer { try? handle.close() }
        let header = try handle.read(upToCount: 8) ?? Data()
        let expected = ext == "doc" ? Data([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]) : Data([0x50, 0x4b, 0x03, 0x04])
        guard header.starts(with: expected) else { throw BridgeError.invalidDocument }
    }
    static func documentURL(_ address: String) -> URL? {
        if address.hasPrefix("/") { return URL(fileURLWithPath: address) }
        guard let url = URL(string: address), let scheme = url.scheme?.lowercased(), ["file", "http", "https"].contains(scheme), url.user == nil, url.password == nil, url.fragment == nil else { return nil }
        if scheme != "file" && url.host == nil { return nil }
        return url
    }
    private struct BuildConfig: Decodable { let engineBuildId: String; let webBuildId: String; let publicKey: String; let allowedMounts: [String] }
    private enum BridgeError: LocalizedError {
        case invalidConfiguration, notReady, invalidAddress, invalidDocument, invalidSession
        var errorDescription: String? {
            switch self {
            case .invalidConfiguration: return "资源构建配置无效"
            case .notReady: return "引擎尚未就绪"
            case .invalidAddress: return "UNSUPPORTED_SCHEME 或文档地址无效"
            case .invalidDocument: return "文档格式无效或超过大小限制"
            case .invalidSession: return "文档会话无效或保存未确认"
            }
        }
    }
}

private final class DocumentTransfer: NSObject, URLSessionDataDelegate {
    let url: URL; let destination: URL; let maxBytes: Int64; let completion: (Result<URL, Error>) -> Void
    private var session: URLSession?; private var handle: FileHandle?; private var received: Int64 = 0; private var failure: Error?
    init(url: URL, destination: URL, maxBytes: Int64, completion: @escaping (Result<URL, Error>) -> Void) { self.url = url; self.destination = destination; self.maxBytes = maxBytes; self.completion = completion }
    func start() {
        guard FileManager.default.createFile(atPath: destination.path, contents: nil, attributes: [.posixPermissions: 0o600]), let handle = try? FileHandle(forWritingTo: destination) else { completion(.failure(CocoaError(.fileWriteUnknown))); return }
        self.handle = handle
        let config = URLSessionConfiguration.ephemeral; config.urlCache = nil; config.httpCookieStorage = nil; config.urlCredentialStorage = nil
        let queue = OperationQueue(); queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: config, delegate: self, delegateQueue: queue); self.session = session
        var request = URLRequest(url: url); request.setValue("identity", forHTTPHeaderField: "Accept-Encoding"); session.dataTask(with: request).resume()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let next = request.url, next.scheme?.lowercased() == url.scheme?.lowercased(), next.host?.lowercased() == url.host?.lowercased(), (next.port ?? (next.scheme == "https" ? 443 : 80)) == (url.port ?? (url.scheme == "https" ? 443 : 80)), next.user == nil, next.password == nil, next.fragment == nil else { failure = URLError(.redirectToNonExistentLocation); completionHandler(nil); return }
        var safe = request; safe.setValue(nil, forHTTPHeaderField: "Authorization"); safe.setValue(nil, forHTTPHeaderField: "Cookie"); completionHandler(safe)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, response.expectedContentLength < 0 || response.expectedContentLength <= maxBytes else { failure = URLError(.badServerResponse); completionHandler(.cancel); return }; completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard Int64(data.count) <= maxBytes - received else { failure = URLError(.dataLengthExceedsMaximum); dataTask.cancel(); return }
        do { try handle?.write(contentsOf: data); received += Int64(data.count) } catch { failure = error; dataTask.cancel() }
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        try? handle?.close(); handle = nil; session.finishTasksAndInvalidate()
        if let failure = failure ?? error { try? FileManager.default.removeItem(at: destination); completion(.failure(failure)) }
        else { completion(.success(destination)) }
    }
}
