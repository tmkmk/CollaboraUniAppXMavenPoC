import Foundation
import ZIPFoundation

/// Owns local copies only. The editor bridge remains responsible for save acknowledgement.
public final class DocumentWorkspace {
    public enum WorkspaceError: Error {
        case unsupportedAddress
        case unsupportedDocument
        case unreadableDocument
        case emptyDocument
    }

    public let sessionID = UUID()
    public private(set) var workingURL: URL?
    private let locator: ResourceLocator
    private let manager = FileManager.default

    public init(locator: ResourceLocator) {
        self.locator = locator
    }

    /// Call on a worker queue. HTTPS and uni temporary URI conversion belong to the adapter.
    public func importLocalDocument(_ input: URL) throws -> URL {
        guard input.isFileURL else { throw WorkspaceError.unsupportedAddress }
        let ext = input.pathExtension.lowercased()
        guard ext == "doc" || ext == "docx" else { throw WorkspaceError.unsupportedDocument }
        try locator.prepareDirectories()
        let directory = try locator.session(sessionID)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("document." + ext)
        // Never replace an existing work copy containing potentially unsaved changes.
        if manager.fileExists(atPath: destination.path) {
            throw CocoaError(.fileWriteFileExists)
        }
        let scoped = input.startAccessingSecurityScopedResource()
        defer { if scoped { input.stopAccessingSecurityScopedResource() } }
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: input, options: [], error: &coordinationError) { readable in
            do {
                let values = try readable.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard values.isRegularFile == true else { throw WorkspaceError.unreadableDocument }
                guard (values.fileSize ?? 0) > 0 else { throw WorkspaceError.emptyDocument }
                try manager.copyItem(at: readable, to: destination)
                try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
            } catch { copyError = error }
        }
        if let error = coordinationError { throw error }
        if let error = copyError { throw error }
        workingURL = destination
        return destination
    }

    /// Identify an extensionless remote file from its container structure, not its server filename.
    public static func detectWordExtension(_ file: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: file)
        let header = try handle.read(upToCount: 512) ?? Data()
        try handle.close()
        if header.starts(with: Data([0xd0, 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1])) {
            // Compound File Binary header: little-endian, version 3/4 sector size.
            guard header.count >= 512, header[28] == 0xfe, header[29] == 0xff,
                  (header[30] == 9 || header[30] == 12), header[31] == 0 else { throw WorkspaceError.unsupportedDocument }
            let sectorSize = UInt64(1) << UInt64(header[30])
            func little32(_ data: Data, _ offset: Int) -> UInt32 {
                UInt32(data[offset]) | (UInt32(data[offset + 1]) << 8) |
                    (UInt32(data[offset + 2]) << 16) | (UInt32(data[offset + 3]) << 24)
            }
            let fileSize = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard fileSize >= Int(sectorSize), fileSize <= 100 * 1024 * 1024 else { throw WorkspaceError.unsupportedDocument }
            let sectorCount = UInt64(fileSize) / sectorSize - 1
            let directoryHandle = try FileHandle(forReadingFrom: file)
            defer { try? directoryHandle.close() }
            func readSector(_ number: UInt32) throws -> Data {
                guard UInt64(number) < sectorCount else { throw WorkspaceError.unsupportedDocument }
                try directoryHandle.seek(toOffset: (UInt64(number) + 1) * sectorSize)
                let bytes = try directoryHandle.read(upToCount: Int(sectorSize)) ?? Data()
                guard bytes.count == Int(sectorSize) else { throw WorkspaceError.unsupportedDocument }
                return bytes
            }
            let fatCount = Int(little32(header, 44))
            guard fatCount > 0, fatCount <= min(Int(sectorCount), 4096) else { throw WorkspaceError.unsupportedDocument }
            var fatSectors: [UInt32] = []
            for offset in stride(from: 76, to: 512, by: 4) {
                let sector = little32(header, offset)
                if sector != 0xffffffff { fatSectors.append(sector) }
            }
            let difatCount = Int(little32(header, 72))
            guard difatCount <= min(Int(sectorCount), 4096) else { throw WorkspaceError.unsupportedDocument }
            var difat = little32(header, 68)
            var seenDIFAT = Set<UInt32>()
            for _ in 0..<difatCount {
                guard seenDIFAT.insert(difat).inserted else { throw WorkspaceError.unsupportedDocument }
                let bytes = try readSector(difat)
                for offset in stride(from: 0, to: bytes.count - 4, by: 4) {
                    let sector = little32(bytes, offset)
                    if sector != 0xffffffff {
                        fatSectors.append(sector)
                        guard fatSectors.count <= fatCount else { throw WorkspaceError.unsupportedDocument }
                    }
                }
                difat = little32(bytes, bytes.count - 4)
            }
            guard fatSectors.count == fatCount, Set(fatSectors).count == fatCount,
                  fatSectors.allSatisfy({ UInt64($0) < sectorCount }) else { throw WorkspaceError.unsupportedDocument }
            let entriesPerFAT = Int(sectorSize) / 4
            var directory = little32(header, 48)
            var seenDirectories = Set<UInt32>()
            var foundWordStream = false
            while directory != 0xfffffffe {
                guard seenDirectories.count < 20000, seenDirectories.insert(directory).inserted else { throw WorkspaceError.unsupportedDocument }
                let bytes = try readSector(directory)
                for offset in stride(from: 0, to: bytes.count, by: 128) {
                    let length = Int(bytes[offset + 64]) | (Int(bytes[offset + 65]) << 8)
                    guard bytes[offset + 66] == 2, length >= 2, length <= 64, length % 2 == 0 else { continue }
                    if String(data: bytes.subdata(in: offset..<(offset + length - 2)), encoding: .utf16LittleEndian) == "WordDocument" { foundWordStream = true; break }
                }
                if foundWordStream { break }
                let fatIndex = Int(directory) / entriesPerFAT
                guard fatIndex < fatSectors.count else { throw WorkspaceError.unsupportedDocument }
                let fat = try readSector(fatSectors[fatIndex])
                directory = little32(fat, (Int(directory) % entriesPerFAT) * 4)
            }
            guard foundWordStream else { throw WorkspaceError.unsupportedDocument }
            return "doc"
        }
        guard header.starts(with: Data([0x50, 0x4b, 0x03, 0x04])) else { throw WorkspaceError.unsupportedDocument }
        let archive = try Archive(url: file, accessMode: .read)
        var names = Set<String>()
        var count = 0
        for entry in archive {
            count += 1
            guard count <= 20000 else { throw WorkspaceError.unsupportedDocument }
            if entry.path == "[Content_Types].xml" || entry.path == "word/document.xml" {
                guard entry.type == .file, entry.uncompressedSize > 0, names.insert(entry.path).inserted else { throw WorkspaceError.unsupportedDocument }
            }
        }
        guard names.contains("[Content_Types].xml"), names.contains("word/document.xml") else { throw WorkspaceError.unsupportedDocument }
        return "docx"
    }

    /// Invoke only after the engine has finished saving the final revision and released writers.
    /// A failed export preserves the work copy and must not resolve the business Promise.
    public func exportAcknowledgedSave() throws -> URL {
        guard let working = workingURL else { throw WorkspaceError.unreadableDocument }
        let values = try working.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, (values.fileSize ?? 0) > 0 else {
            throw WorkspaceError.emptyDocument
        }
        let directory = try locator.exportDirectory(sessionID)
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let output = directory.appendingPathComponent(UUID().uuidString + "." + working.pathExtension)
        // Unique final name prevents overwriting any previously returned upload path.
        let partial = directory.appendingPathComponent(UUID().uuidString + ".part")
        do {
            try manager.copyItem(at: working, to: partial)
            try manager.moveItem(at: partial, to: output)
        } catch {
            try? manager.removeItem(at: partial)
            throw error
        }
        return output
    }
}
