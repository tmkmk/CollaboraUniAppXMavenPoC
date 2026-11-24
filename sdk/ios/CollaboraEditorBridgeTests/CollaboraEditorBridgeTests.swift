import XCTest
import Foundation
import CollaboraRuntimeManager
@testable import CollaboraEditorSDK

final class CollaboraEditorBridgeTests: XCTestCase {
    func testDocumentAddressValidation() {
        XCTAssertNil(CollaboraEditorBridge.documentURL("ftp://example.com/doc.docx"))
        XCTAssertNil(CollaboraEditorBridge.documentURL("https://user:secret@example.com/doc.docx"))
        XCTAssertNil(CollaboraEditorBridge.documentURL("content://document/1"))
        XCTAssertNotNil(CollaboraEditorBridge.documentURL("https://example.com/doc.docx"))
        XCTAssertTrue(CollaboraEditorBridge.documentURL("/tmp/document.docx")!.isFileURL)
    }
    func testDocumentHeaderAndSizeValidation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let docx = root.appendingPathComponent("document.docx")
        try Data([0x50, 0x4b, 0x03, 0x04, 1]).write(to: docx)
        XCTAssertNoThrow(try CollaboraEditorBridge.shared.validateDocument(docx, ext: "docx"))
        XCTAssertThrowsError(try CollaboraEditorBridge.shared.validateDocument(docx, ext: "doc"))
        try Data().write(to: docx)
        XCTAssertThrowsError(try CollaboraEditorBridge.shared.validateDocument(docx, ext: "docx"))
        let handle = try FileHandle(forWritingTo: docx)
        try handle.truncate(atOffset: 100 * 1024 * 1024 + 1)
        try handle.close()
        XCTAssertThrowsError(try CollaboraEditorBridge.shared.validateDocument(docx, ext: "docx"))
    }
    func testConfirmedSaveAfterUndoExportsStableFile() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let original = root.appendingPathComponent("input.docx")
        try Data([0x50, 0x4b, 0x03, 0x04, 42]).write(to: original)
        let locator = ResourceLocator(bundledRoot: root, writableRoot: root.appendingPathComponent("private"))
        let workspace = DocumentWorkspace(locator: locator)
        let working = try workspace.importLocalDocument(original)
        let bridge = CollaboraEditorBridge.shared
        bridge.active = workspace
        var events: [[String: Any]] = []
        let receive: (String) -> Void = { json in
            events.append((try! JSONSerialization.jsonObject(with: Data(json.utf8))) as! [String: Any])
        }
        bridge.handle(["type": "saveCompleted", "success": true, "workingPath": working.absoluteString], workspace: workspace, event: receive)
        let first = try XCTUnwrap(events.last?["outputPath"] as? String)
        bridge.handle(["type": "modifiedStatus", "modified": true], workspace: workspace, event: receive)
        bridge.handle(["type": "returned", "success": true, "modified": true, "dirty": false, "workingPath": working.absoluteString], workspace: workspace, event: receive)
        XCTAssertEqual(events.last?["type"] as? String, "returned")
        let second = try XCTUnwrap(events.last?["outputPath"] as? String)
        XCTAssertNotEqual(first, second)
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(URL(string: second))), try Data(contentsOf: working))
        bridge.active = workspace
        bridge.handle(["type": "saveCompleted", "success": false, "errorMsg": "save failed"], workspace: workspace, event: receive)
        bridge.handle(["type": "returned", "success": true, "modified": true, "dirty": false, "workingPath": working.absoluteString], workspace: workspace, event: receive)
        XCTAssertEqual(events.last?["type"] as? String, "error")
        XCTAssertEqual(events.last?["sessionClosed"] as? Bool, true)
        bridge.active = workspace
        bridge.handle(["type": "saveCompleted", "success": false, "result": "unmodified"], workspace: workspace, event: receive)
        bridge.handle(["type": "returned", "success": true, "modified": true, "dirty": false, "workingPath": working.absoluteString], workspace: workspace, event: receive)
        XCTAssertEqual(events.last?["type"] as? String, "returned")
        XCTAssertNotNil(events.last?["outputPath"] as? String)
    }

}
