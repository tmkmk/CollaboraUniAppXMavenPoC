import Foundation
import CryptoKit

/// One transfer per instance. Output is a verified archive, not an activated runtime.
public final class ResourceDownloader: NSObject, URLSessionDownloadDelegate {
    public enum DownloadError: Error {
        case invalidAddress, invalidResponse, sizeMismatch, hashMismatch, redirectRejected
    }

    private let source: URL
    private let destination: URL
    private let expectedBytes: Int64
    private let expectedHash: String
    private let progress: (Int64, Int64) -> Void
    private let completion: (Result<URL, Error>) -> Void
    private var session: URLSession?
    private var outcome: Result<URL, Error>?

    public init(source: URL, destination: URL, expectedBytes: Int64, expectedHash: String,
                progress: @escaping (Int64, Int64) -> Void,
                completion: @escaping (Result<URL, Error>) -> Void) throws {
        guard source.scheme?.lowercased() == "https", source.host != nil,
              source.user == nil, source.password == nil, source.fragment == nil,
              destination.isFileURL, expectedBytes > 0, expectedBytes <= 512 * 1024 * 1024,
              expectedHash.utf8.count == 64,
              expectedHash.unicodeScalars.allSatisfy({ CharacterSet(charactersIn: "0123456789abcdef").contains($0) }) else {
            throw DownloadError.invalidAddress
        }
        self.source = source
        self.destination = destination
        self.expectedBytes = expectedBytes
        self.expectedHash = expectedHash
        self.progress = progress
        self.completion = completion
    }

    /// Start once, on the caller's serial initialization queue.
    public func start() {
        guard session == nil else { return }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 1800
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let transfer = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        session = transfer
        var request = URLRequest(url: source)
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        transfer.downloadTask(with: request).resume()
    }

    public func cancel() {
        session?.invalidateAndCancel()
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask,
                           willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest,
                           completionHandler: @escaping (URLRequest?) -> Void) {
        guard let url = request.url, url.scheme?.lowercased() == "https",
              url.host?.lowercased() == source.host?.lowercased(), url.fragment == nil,
              (url.port ?? 443) == (source.port ?? 443), url.user == nil, url.password == nil,
              task.countOfBytesReceived <= expectedBytes else {
            outcome = .failure(DownloadError.redirectRejected)
            completionHandler(nil)
            task.cancel()
            return
        }
        var safeRequest = request
        safeRequest.setValue(nil, forHTTPHeaderField: "Authorization")
        safeRequest.setValue(nil, forHTTPHeaderField: "Cookie")
        completionHandler(safeRequest)
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                           didWriteData bytesWritten: Int64, totalBytesWritten: Int64,
                           totalBytesExpectedToWrite: Int64) {
        guard totalBytesWritten <= expectedBytes,
              totalBytesExpectedToWrite < 0 || totalBytesExpectedToWrite == expectedBytes else {
            outcome = .failure(DownloadError.sizeMismatch)
            downloadTask.cancel()
            return
        }
        progress(totalBytesWritten, expectedBytes)
    }

    public func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                           didFinishDownloadingTo location: URL) {
        guard outcome == nil else { return }
        do {
            guard let response = downloadTask.response as? HTTPURLResponse, response.statusCode == 200 else {
                throw DownloadError.invalidResponse
            }
            let size = try location.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard Int64(size ?? -1) == expectedBytes else { throw DownloadError.sizeMismatch }
            let input = try FileHandle(forReadingFrom: location)
            defer { try? input.close() }
            var hash = SHA256()
            while let bytes = try input.read(upToCount: 1024 * 1024), !bytes.isEmpty {
                hash.update(data: bytes)
            }
            let digest = hash.finalize().map { String(format: "%02x", $0) }.joined()
            guard digest == expectedHash else { throw DownloadError.hashMismatch }
            // Caller supplies a unique plugin staging location. Never overwrite an existing file.
            try FileManager.default.moveItem(at: location, to: destination)
            outcome = .success(destination)
        } catch {
            outcome = .failure(error)
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let result = outcome ?? .failure(error ?? DownloadError.invalidResponse)
        // Break URLSession's delegate retain cycle after every completed or cancelled transfer.
        session.finishTasksAndInvalidate()
        completion(result)
    }
}
