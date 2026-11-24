import Foundation

public final class AcceptanceDiagnostics {
    private static let scenarioName = "collabora-acceptance-scenario.json"
    private static let resultName = "collabora-acceptance-result.json"

    public static func readScenario() -> String {
        let source = URL(fileURLWithPath: NSHomeDirectory() + "/Documents/").appendingPathComponent(scenarioName)
        guard FileManager.default.fileExists(atPath: source.path) else { return "{}" }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: source.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular,
                  let size = attributes[.size] as? Int, size <= 4096 else {
                return "ERROR:Scenario must be a regular JSON file of at most 4096 bytes"
            }
            let data = try Data(contentsOf: source)
            guard data.count <= 4096,
                  let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                return "ERROR:Scenario must be a JSON object of at most 4096 bytes"
            }
            let allowed: Set<String> = ["mode", "author", "document", "uploadUrl"]
            guard Set(fields.keys).isSubset(of: allowed) else {
                return "ERROR:Scenario contains unsupported fields"
            }
            var normalized: [String: String] = [:]
            for (key, rawValue) in fields {
                guard let value = rawValue as? String else {
                    return "ERROR:Scenario fields must be strings"
                }
                normalized[key] = value
            }
            if let mode = normalized["mode"], !["view", "edit", "review"].contains(mode) {
                return "ERROR:Scenario mode is invalid"
            }
            if let author = normalized["author"], author.utf8.count > 128 {
                return "ERROR:Scenario author is too long"
            }
            if let document = normalized["document"], !validDocument(document) {
                return "ERROR:Scenario document must be an HTTPS or sandbox file DOC/DOCX"
            }
            if let uploadURL = normalized["uploadUrl"], !uploadURL.isEmpty && !validUploadURL(uploadURL) {
                return "ERROR:Scenario uploadUrl must be HTTPS"
            }
            let output = try JSONSerialization.data(withJSONObject: normalized, options: [.sortedKeys])
            return String(data: output, encoding: .utf8) ?? "ERROR:Cannot encode scenario"
        } catch {
            return "ERROR:" + error.localizedDescription
        }
    }

    public static func writeResult(_ stage: String, _ mode: String, _ output: String,
                                   _ diagnostic: String, _ error: String, _ uploadStatus: String) -> String {
        let destination = URL(fileURLWithPath: NSHomeDirectory() + "/Documents/").appendingPathComponent(resultName)
        let result = ["stage": stage, "mode": mode, "output": output,
                      "diagnostic": diagnostic, "error": error,
                      "uploadStatus": String(uploadStatus.prefix(2048))]
        do {
            let data = try JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
            guard data.count <= 8192 else { return "ERROR:Acceptance result is too large" }
            try data.write(to: destination, options: .atomic)
            return destination.path
        } catch {
            return "ERROR:" + error.localizedDescription
        }
    }

    private static func validDocument(_ value: String) -> Bool {
        guard value.utf8.count <= 2048, let url = URL(string: value),
              ["doc", "docx"].contains(url.pathExtension.lowercased()) else { return false }
        if url.scheme?.lowercased() == "https" {
            return url.host != nil && url.user == nil && url.password == nil && url.fragment == nil
        }
        if url.isFileURL {
            let path = url.standardizedFileURL.path
            let home = NSHomeDirectory()
            return path.hasPrefix(home + "/Documents/") || path.hasPrefix(home + "/Library/")
        }
        return false
    }

    private static func validUploadURL(_ value: String) -> Bool {
        guard value.utf8.count <= 2048, let url = URL(string: value) else { return false }
        return url.scheme?.lowercased() == "https" && url.host != nil &&
               url.user == nil && url.password == nil && url.fragment == nil
    }

    public static func copyOutput(_ outputPath: String) -> String {
        let source: URL
        if outputPath.hasPrefix("/") {
            source = URL(fileURLWithPath: outputPath)
        } else if let url = URL(string: outputPath), url.isFileURL {
            source = url
        } else {
            return "ERROR:Expected a saved local file path"
        }
        let home = NSHomeDirectory()
        let allowed = home + "/Library/Application Support/Collabora/exports/"
        guard source.standardizedFileURL.path.hasPrefix(allowed),
              ["doc", "docx"].contains(source.pathExtension.lowercased()) else {
            return "ERROR:Output is outside Collabora Word exports"
        }
        let destination = URL(fileURLWithPath: home + "/Documents")
            .appendingPathComponent("collabora-acceptance-\(UUID().uuidString).\(source.pathExtension)")
        do {
            try FileManager.default.copyItem(at: source, to: destination)
            return destination.absoluteString
        } catch {
            return "ERROR:" + error.localizedDescription
        }
    }
}
