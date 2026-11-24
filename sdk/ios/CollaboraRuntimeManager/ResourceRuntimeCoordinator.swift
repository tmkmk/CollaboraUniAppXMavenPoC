import Foundation

/// Resource readiness only; the native engine must be initialized separately.
public final class ResourceRuntimeCoordinator {
    public enum CoordinatorError: Error { case invalidURL, invalidResponse, tooLarge, insufficientStorage }
    public struct Ready { public let root: URL; public let fontDirectories: [URL] }
    private let locator: ResourceLocator
    private let queue = DispatchQueue(label: "collabora.resource.coordinator")
    private var waiting: [(Result<Ready, Error>) -> Void] = []
    private var inFlight = false
    private var configurationKey: String?
    private var fetch: BoundedFetch?
    private var downloader: ResourceDownloader?
    public init(locator: ResourceLocator) { self.locator = locator }

    /// baseURL is the HTTPS directory containing manifest.json and manifest.sig.
    /// Only one configuration may be initializing at a time.
    public func initialize(baseURL: URL, engineBuildID: String, webBuildID: String, publicKey: Data,
                           allowedMounts: Set<String>, progress: @escaping (String, Int64, Int64) -> Void,
                           completion: @escaping (Result<Ready, Error>) -> Void) {
        queue.async {
            let key = baseURL.absoluteString + "|" + engineBuildID + "|" + webBuildID + "|" + publicKey.base64EncodedString() + "|" + allowedMounts.sorted().joined(separator: ",")
            if self.inFlight {
                if self.configurationKey == key { self.waiting.append(completion) }
                else { DispatchQueue.main.async { completion(.failure(CoordinatorError.invalidResponse)) } }
                return
            }
            self.inFlight = true
            self.configurationKey = key
            self.waiting = [completion]
            let verifier = ResourceManifestVerifier(publicKey: publicKey, engineBuildID: engineBuildID, webBuildID: webBuildID, allowedMounts: allowedMounts)
            let installer = ResourceInstaller(locator: self.locator, verifier: verifier)
            let finish: (Result<Ready, Error>) -> Void = { result in
                self.queue.async {
                    self.inFlight = false; self.configurationKey = nil; self.fetch = nil; self.downloader = nil
                    let callbacks = self.waiting; self.waiting.removeAll()
                    DispatchQueue.main.async { callbacks.forEach { $0(result) } }
                }
            }
            func ready(_ root: URL) throws -> Ready {
                // Only signed pack mounts may reach CoreText, even if another allowed
                // mount happens to exist on disk.
                let manifestURL = try self.locator.containedURL(".manifest.json", under: root)
                let signatureURL = try self.locator.containedURL(".manifest.sig", under: root)
                let signed = try verifier.verify(bytes: Data(contentsOf: manifestURL), signature: Data(contentsOf: signatureURL))
                let fonts = signed.packs.filter { $0.mount.split(separator: "/").first == "fonts" }.compactMap { pack -> URL? in
                    guard let url = try? self.locator.containedURL(pack.mount, under: root), FileManager.default.fileExists(atPath: url.path) else { return nil }
                    return url
                }
                return Ready(root: root, fontDirectories: fonts)
            }
            guard baseURL.scheme?.lowercased() == "https", baseURL.host != nil, baseURL.user == nil,
                  baseURL.password == nil, baseURL.query == nil, baseURL.fragment == nil else { finish(.failure(CoordinatorError.invalidURL)); return }
            if let root = try? installer.activeResources(), let cached = try? ready(root) { finish(.success(cached)); return }
            let base = baseURL.absoluteString.hasSuffix("/") ? baseURL : baseURL.appendingPathComponent("", isDirectory: true)
            let manifestURL = base.appendingPathComponent("manifest.json")
            self.get(manifestURL, limit: 8 * 1024 * 1024) { result in
                switch result {
                case .failure(let error): finish(.failure(error))
                case .success(let bytes):
                    self.get(base.appendingPathComponent("manifest.sig"), limit: 64) { signatureResult in
                        do {
                            let signature = try signatureResult.get()
                            let manifest = try verifier.verify(bytes: bytes, signature: signature)
                            try self.locator.prepareDirectories()
                            let packs = manifest.packs.filter { $0.required }
                            let requiredBytes = packs.reduce(Int64(0)) { $0 + $1.expandedBytes + 2 * $1.compressedBytes }
                            let available = try self.locator.writableRoot.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
                            guard let free = available, Int64(free) >= requiredBytes else { throw CoordinatorError.insufficientStorage }
                            let stage = self.locator.writableRoot.appendingPathComponent("staging/" + UUID().uuidString, isDirectory: true)
                            try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
                            var archives: [String: URL] = [:]
                            func next(_ index: Int) {
                                if index == packs.count {
                                    DispatchQueue.main.async { progress("install", 0, 0) }
                                    do {
                                        let root = try installer.install(manifestBytes: bytes, signature: signature, archives: archives)
                                        try? FileManager.default.removeItem(at: stage)
                                        finish(.success(try ready(root)))
                                    } catch { try? FileManager.default.removeItem(at: stage); finish(.failure(error)) }
                                    return
                                }
                                let pack = packs[index]
                                let source = base.appendingPathComponent(pack.url)
                                let destination = stage.appendingPathComponent(UUID().uuidString + ".part")
                                do {
                                    let download = try ResourceDownloader(source: source, destination: destination, expectedBytes: pack.compressedBytes, expectedHash: pack.sha256, progress: { done, total in DispatchQueue.main.async { progress("download", done, total) } }, completion: { result in
                                        self.queue.async {
                                            switch result {
                                            case .failure(let error): try? FileManager.default.removeItem(at: stage); finish(.failure(error))
                                            case .success(let url): archives[pack.id] = url; next(index + 1)
                                            }
                                        }
                                    })
                                    self.downloader = download; download.start()
                                } catch { try? FileManager.default.removeItem(at: stage); finish(.failure(error)) }
                            }
                            next(0)
                        } catch { finish(.failure(error)) }
                    }
                }
            }
        }
    }
    private func get(_ url: URL, limit: Int, completion: @escaping (Result<Data, Error>) -> Void) {
        let fetcher = BoundedFetch(url: url, limit: limit) { result in self.queue.async { completion(result) } }
        fetch = fetcher
        fetcher.start()
    }
}

private final class BoundedFetch: NSObject, URLSessionDataDelegate {
    let url: URL; let limit: Int; let completion: (Result<Data, Error>) -> Void
    var data = Data(); var session: URLSession?; var failure: Error?
    init(url: URL, limit: Int, completion: @escaping (Result<Data, Error>) -> Void) { self.url = url; self.limit = limit; self.completion = completion }
    func start() {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil; config.urlCredentialStorage = nil; config.urlCache = nil
        let q = OperationQueue(); q.maxConcurrentOperationCount = 1
        let s = URLSession(configuration: config, delegate: self, delegateQueue: q); session = s
        var request = URLRequest(url: url); request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        s.dataTask(with: request).resume()
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard let next = request.url, next.scheme?.lowercased() == "https", next.host?.lowercased() == url.host?.lowercased(), (next.port ?? 443) == (url.port ?? 443), next.user == nil, next.password == nil, next.fragment == nil else { failure = ResourceRuntimeCoordinator.CoordinatorError.invalidURL; completionHandler(nil); return }
        var safe = request; safe.setValue(nil, forHTTPHeaderField: "Authorization"); safe.setValue(nil, forHTTPHeaderField: "Cookie"); completionHandler(safe)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        guard let http = response as? HTTPURLResponse, http.statusCode == 200, response.expectedContentLength < 0 || response.expectedContentLength <= Int64(limit) else { failure = ResourceRuntimeCoordinator.CoordinatorError.invalidResponse; completionHandler(.cancel); return }
        completionHandler(.allow)
    }
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive bytes: Data) {
        guard bytes.count <= limit - data.count else { failure = ResourceRuntimeCoordinator.CoordinatorError.tooLarge; dataTask.cancel(); return }
        data.append(bytes)
    }
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let result: Result<Data, Error> = failure.map { .failure($0) } ?? error.map { .failure($0) } ?? .success(data)
        session.finishTasksAndInvalidate(); completion(result)
    }
}
