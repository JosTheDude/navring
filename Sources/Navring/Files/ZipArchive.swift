import Compression
import Foundation

struct ZipEntryRecord: Sendable {
    var name: String
    var method: UInt16
    var flags: UInt16
    var crc32: UInt32
    var compressedSize: UInt32
    var uncompressedSize: UInt32
    var externalAttributes: UInt32
    var localHeaderOffset: UInt32

    var isDirectory: Bool { name.hasSuffix("/") }
    var unixFileType: UInt32 { (externalAttributes >> 16) & 0o170000 }
    var isSymbolicLink: Bool { unixFileType == 0o120000 }
}

enum ZipArchive {
    static func zip(_ urls: [URL], to destination: URL) throws {
        guard !urls.isEmpty else { throw ToolError("Choose a file first.") }
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw ToolError("A file already has that name.") }
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("navring-zip-\(UUID().uuidString)", isDirectory: true)
        let staging = scratch.appendingPathComponent("contents", isDirectory: true)
        let temporaryArchive = scratch.appendingPathComponent("archive.zip")
        defer { try? FileManager.default.removeItem(at: scratch) }
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try stage(urls, in: staging)
        try runDitto(staging: staging, archive: temporaryArchive)
        guard FileManager.default.fileExists(atPath: temporaryArchive.path) else { throw ToolError("The archive was not created.") }
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: temporaryArchive, to: destination)
    }

    static func unzip(_ archive: URL, to folder: URL) throws -> [URL] {
        let records = try centralDirectory(of: archive)
        var seen = Set<String>()
        for record in records {
            guard seen.insert(record.name).inserted else { throw ToolError("The archive contains duplicate names.") }
        }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory) {
            guard isDirectory.boolValue,
                  (try? FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty) == true else {
                throw ToolError("The unzip folder must be empty.")
            }
        }
        try validateExtractionSpace(for: records, in: folder)
        try Output.writeFolder(to: folder) { try extract(records, from: archive, to: $0) }
        return try withoutMacMetadata(records).map { try safeTarget(for: $0.name, in: folder) }
    }

    /// macOS puts "._" companions into a "__MACOSX" folder. Ordinary files in a folder of that name are the person's own.
    static func withoutMacMetadata(_ records: [ZipEntryRecord]) -> [ZipEntryRecord] {
        func isCompanion(_ record: ZipEntryRecord) -> Bool {
            record.name.split(separator: "/").last?.hasPrefix("._") == true
        }
        var foldersInUse = Set<String>()
        for record in records where record.name.hasPrefix("__MACOSX/") && !record.isDirectory && !isCompanion(record) {
            var path = record.name[...]
            while let slash = path.lastIndex(of: "/") {
                path = path[..<slash]
                guard foldersInUse.insert(path + "/").inserted else { break }
            }
        }
        return records.filter { record in
            guard record.name.hasPrefix("__MACOSX/") else { return true }
            return record.isDirectory ? foldersInUse.contains(record.name) : !isCompanion(record)
        }
    }

    private static func extract(_ records: [ZipEntryRecord], from archive: URL, to folder: URL) throws {
        // A download's mark goes onto everything inside it, or macOS would skip its safety check on an unzipped app
        let quarantine = quarantineMark(of: archive)
        let input = try FileHandle(forReadingFrom: archive)
        defer { try? input.close() }
        var outputs: [URL] = []
        let wanted = withoutMacMetadata(records)
        for record in wanted {
            try Task.checkCancellation()
            let target = try safeTarget(for: record.name, in: folder)
            if record.isDirectory {
                try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                outputs.append(target)
            } else if record.isSymbolicLink {
                let linkData = try extractedData(record, input: input, limit: 4096)
                guard let linkTarget = String(data: linkData, encoding: .utf8), !linkTarget.isEmpty else {
                    throw ToolError("The archive contains a bad link.")
                }
                try validateLinkTarget(linkTarget, at: target, root: folder)
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: target.path) { throw ToolError("The archive contains duplicate names.") }
                try FileManager.default.createSymbolicLink(atPath: target.path, withDestinationPath: linkTarget)
                outputs.append(target)
            } else {
                guard record.unixFileType == 0 || record.unixFileType == 0o100000 else {
                    throw ToolError("The archive contains a special file, which Navring will not extract.")
                }
                try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if FileManager.default.fileExists(atPath: target.path) { throw ToolError("The archive contains duplicate names.") }
                try extractFile(record, input: input, to: target)
                outputs.append(target)
            }
        }
        if let quarantine {
            // Read from the disk, because an archive need not list the folders its files are in
            for output in try [folder] + FileManager.default.subpathsOfDirectory(atPath: folder.path).map(folder.appendingPathComponent) {
                let marked = quarantine.withUnsafeBytes { setxattr(output.path, "com.apple.quarantine", $0.baseAddress, $0.count, 0, XATTR_NOFOLLOW) }
                let isLink = (try? output.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true
                guard marked == 0 || isLink else { throw ToolError("\(output.lastPathComponent) could not be marked as downloaded.") }
            }
        }
        // Last, because a read-only file cannot be marked
        for (record, output) in Swift.zip(wanted, outputs) where !record.isDirectory && !record.isSymbolicLink {
            let permissions = Int((record.externalAttributes >> 16) & 0o777)
            if permissions != 0 { try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: output.path) }
        }
    }

    private static func quarantineMark(of url: URL) -> Data? {
        let size = getxattr(url.path, "com.apple.quarantine", nil, 0, 0, 0)
        guard size > 0 else { return nil }
        var data = Data(count: size)
        let read = data.withUnsafeMutableBytes { getxattr(url.path, "com.apple.quarantine", $0.baseAddress, size, 0, 0) }
        return read == size ? data : nil
    }

    static func centralDirectory(of archive: URL) throws -> [ZipEntryRecord] {
        let input = try FileHandle(forReadingFrom: archive)
        defer { try? input.close() }
        let length = try input.seekToEnd()
        guard length >= 22 else { throw ToolError("That is not a zip archive.") }
        let tailLength = min(length, 66_000)
        try input.seek(toOffset: length - tailLength)
        let tail = try input.read(upToCount: Int(tailLength)) ?? Data()
        guard let eocdOffset = lastOccurrence(of: [0x50, 0x4b, 0x05, 0x06], in: tail) else {
            throw ToolError("That is not a zip archive.")
        }
        let tailReader = LittleEndianReader(data: tail)
        let entriesCount = Int(try tailReader.uint16(at: eocdOffset + 10))
        let centralSize = UInt64(try tailReader.uint32(at: eocdOffset + 12))
        let centralOffset = UInt64(try tailReader.uint32(at: eocdOffset + 16))
        if entriesCount == 0xffff || centralSize == 0xffff_ffff || centralOffset == 0xffff_ffff {
            throw ToolError("Zip64 archives are not supported.")
        }
        let endOfCentralDirectory = length - tailLength + UInt64(eocdOffset)
        let centralEnd = centralOffset.addingReportingOverflow(centralSize)
        guard !centralEnd.overflow, centralEnd.partialValue == endOfCentralDirectory else { throw ToolError("The archive is damaged.") }
        try input.seek(toOffset: centralOffset)
        let centralData = try input.read(upToCount: Int(centralSize)) ?? Data()
        guard centralData.count == Int(centralSize) else { throw ToolError("The archive is damaged.") }
        let reader = LittleEndianReader(data: centralData)
        var offset = 0
        var records: [ZipEntryRecord] = []
        for _ in 0..<entriesCount {
            guard try reader.uint32(at: offset) == 0x0201_4b50 else { throw ToolError("The archive is damaged.") }
            let flags = try reader.uint16(at: offset + 8)
            let method = try reader.uint16(at: offset + 10)
            let crc = try reader.uint32(at: offset + 16)
            let compressed = try reader.uint32(at: offset + 20)
            let uncompressed = try reader.uint32(at: offset + 24)
            let nameLength = Int(try reader.uint16(at: offset + 28))
            let extraLength = Int(try reader.uint16(at: offset + 30))
            let commentLength = Int(try reader.uint16(at: offset + 32))
            let attributes = try reader.uint32(at: offset + 38)
            let localOffset = try reader.uint32(at: offset + 42)
            let nameRange = (offset + 46)..<(offset + 46 + nameLength)
            guard nameRange.upperBound <= centralData.count,
                  let name = String(data: centralData.subdata(in: nameRange), encoding: .utf8)
                    ?? String(data: centralData.subdata(in: nameRange), encoding: .windowsCP1252) else {
                throw ToolError("The archive is damaged.")
            }
            try validateZipName(name)
            guard flags & 1 == 0 else { throw ToolError("Encrypted zip archives are not supported.") }
            guard method == 0 || method == 8 else { throw ToolError("The archive uses a compression method Navring does not support.") }
            records.append(ZipEntryRecord(name: name,
                                          method: method,
                                          flags: flags,
                                          crc32: crc,
                                          compressedSize: compressed,
                                          uncompressedSize: uncompressed,
                                          externalAttributes: attributes,
                                          localHeaderOffset: localOffset))
            offset += 46 + nameLength + extraLength + commentLength
        }
        return records
    }

    // MARK: Writing through ditto

    private static func stage(_ roots: [URL], in staging: URL) throws {
        var usedNames = Set<String>()
        for root in roots {
            let name = freeArchiveName(root.lastPathComponent, used: &usedNames)
            try mirror(root, to: staging.appendingPathComponent(name))
        }
    }

    private static func mirror(_ source: URL, to destination: URL) throws {
        try Task.checkCancellation()
        let values = try source.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey])
        if values.isSymbolicLink == true {
            let target = try FileManager.default.destinationOfSymbolicLink(atPath: source.path)
            try FileManager.default.createSymbolicLink(atPath: destination.path, withDestinationPath: target)
        } else if values.isDirectory == true {
            try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
            if let attributes = try? FileManager.default.attributesOfItem(atPath: source.path),
               let permissions = attributes[.posixPermissions] as? Int {
                try? FileManager.default.setAttributes([.posixPermissions: permissions], ofItemAtPath: destination.path)
            }
            let children = try FileManager.default.contentsOfDirectory(at: source, includingPropertiesForKeys: nil, options: [])
            for child in children {
                try mirror(child, to: destination.appendingPathComponent(child.lastPathComponent))
            }
        } else if values.isRegularFile == true {
            do {
                try FileManager.default.linkItem(at: source, to: destination)
            } catch {
                try FileManager.default.copyItem(at: source, to: destination)
            }
        } else {
            throw ToolError("\(source.lastPathComponent) is a special file and cannot be zipped.")
        }
    }

    private static func freeArchiveName(_ desired: String, used: inout Set<String>) -> String {
        if used.insert(desired).inserted { return desired }
        let ext = (desired as NSString).pathExtension
        let base = ext.isEmpty ? desired : String(desired.dropLast(ext.count + 1))
        var number = 2
        while true {
            let candidate = "\(base) \(number)" + (ext.isEmpty ? "" : ".\(ext)")
            if used.insert(candidate).inserted { return candidate }
            number += 1
        }
    }

    private static func runDitto(staging: URL, archive: URL) throws {
        let errorURL = Output.temporary(ext: "log")
        defer { try? FileManager.default.removeItem(at: errorURL) }
        guard FileManager.default.createFile(atPath: errorURL.path, contents: nil) else {
            throw ToolError("The archive could not be prepared.")
        }
        let errors = try FileHandle(forWritingTo: errorURL)
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--norsrc", staging.path, archive.path]
        process.standardError = errors
        try process.run()
        while process.isRunning {
            if Task.isCancelled {
                process.terminate()
                process.waitUntilExit()
                try? errors.close()
                throw CancellationError()
            }
            Thread.sleep(forTimeInterval: 0.05)
        }
        try errors.close()
        guard process.terminationStatus == 0 else {
            let message = String(data: (try? Data(contentsOf: errorURL)) ?? Data(), encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let message, !message.isEmpty { throw ToolError(message) }
            throw ToolError("ditto could not create the archive.")
        }
    }

    // MARK: Extraction

    private static func validateExtractionSpace(for records: [ZipEntryRecord], in folder: URL) throws {
        var needed: UInt64 = 0
        for record in records where !record.isDirectory {
            let result = needed.addingReportingOverflow(UInt64(record.uncompressedSize))
            guard !result.overflow else { throw ToolError("The archive is too large to check safely.") }
            needed = result.partialValue
        }
        var probe = folder
        while !FileManager.default.fileExists(atPath: probe.path), probe.path != "/" {
            probe.deleteLastPathComponent()
        }
        guard let available = try? probe.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
              let capacity = available.volumeAvailableCapacityForImportantUsage else { return }
        guard needed <= UInt64(max(capacity, 0)) else {
            throw ToolError("There is not enough free space to unzip this archive.")
        }
    }

    private static func safeTarget(for name: String, in root: URL) throws -> URL {
        let normalized = name.replacingOccurrences(of: "\\", with: "/")
        let target = root.appendingPathComponent(normalized).standardizedFileURL
        guard target != root.standardizedFileURL, target.path.hasPrefix(root.standardizedFileURL.path + "/") else {
            throw ToolError("The archive contains a path outside its folder.")
        }
        return target
    }

    private static func validateZipName(_ name: String) throws {
        guard !name.isEmpty, !name.contains("\0") else { throw ToolError("The archive contains a bad path.") }
        if name.hasPrefix("/") || name.hasPrefix("\\") || name.range(of: #"^[A-Za-z]:"#, options: .regularExpression) != nil {
            throw ToolError("The archive contains an absolute path.")
        }
        let separators = CharacterSet(charactersIn: "/\\")
        if name.components(separatedBy: separators).contains("..") {
            throw ToolError("The archive contains a path outside its folder.")
        }
    }

    private static func validateLinkTarget(_ target: String, at link: URL, root: URL) throws {
        if target.isEmpty || target.contains("\0") || target.hasPrefix("/") || target.hasPrefix("\\")
            || target.range(of: #"^[A-Za-z]:"#, options: .regularExpression) != nil {
            throw ToolError("The archive contains a link that leaves its folder.")
        }
        let separators = CharacterSet(charactersIn: "/\\")
        guard !target.components(separatedBy: separators).contains("..") else {
            throw ToolError("The archive contains a link that leaves its folder.")
        }
        let resolved = link.deletingLastPathComponent().appendingPathComponent(target).standardizedFileURL
        let rootPath = root.standardizedFileURL.path
        guard resolved.path == rootPath || resolved.path.hasPrefix(rootPath + "/") else {
            throw ToolError("The archive contains a link that leaves its folder.")
        }
    }

    private static func extractedData(_ record: ZipEntryRecord, input: FileHandle, limit: Int) throws -> Data {
        guard record.uncompressedSize <= limit else { throw ToolError("A link in the archive is too long.") }
        let temp = Output.temporary(ext: "zipdata")
        defer { try? FileManager.default.removeItem(at: temp) }
        try extractFile(record, input: input, to: temp)
        return try Data(contentsOf: temp, options: [.mappedIfSafe])
    }

    private static func extractFile(_ record: ZipEntryRecord, input: FileHandle, to target: URL) throws {
        try input.seek(toOffset: UInt64(record.localHeaderOffset))
        let readerInput = try input.read(upToCount: 30) ?? Data()
        guard readerInput.count == 30 else { throw ToolError("The archive is damaged.") }
        let reader = LittleEndianReader(data: readerInput)
        guard try reader.uint32(at: 0) == 0x0403_4b50 else { throw ToolError("The archive is damaged.") }
        let nameLength = Int(try reader.uint16(at: 26))
        let extraLength = Int(try reader.uint16(at: 28))
        try input.seek(toOffset: UInt64(record.localHeaderOffset) + 30 + UInt64(nameLength + extraLength))
        guard FileManager.default.createFile(atPath: target.path, contents: nil) else {
            throw ToolError("Could not create \(target.lastPathComponent).")
        }
        let output = try FileHandle(forWritingTo: target)
        do {
            let stats: ZipStats
            if record.method == 0 { stats = try copyStored(input: input, output: output, count: UInt64(record.compressedSize)) }
            else { stats = try Deflate.decompress(input: input, output: output, compressedCount: UInt64(record.compressedSize), limit: UInt64(record.uncompressedSize)) }
            try output.close()
            guard stats.crc32 == record.crc32, stats.uncompressed == UInt64(record.uncompressedSize) else {
                throw ToolError("\(record.name) is damaged.")
            }
        } catch {
            try? output.close()
            try? FileManager.default.removeItem(at: target)
            throw error
        }
    }

    private static func copyStored(input: FileHandle, output: FileHandle, count: UInt64) throws -> ZipStats {
        var remaining = count
        var crc = CRC32()
        var written: UInt64 = 0
        while remaining > 0 {
            try Task.checkCancellation()
            let amount = Int(min(remaining, 64 * 1024))
            // Without a pool every block read stays in memory until the whole file is done
            let data = try autoreleasepool { try input.read(upToCount: amount) } ?? Data()
            if data.isEmpty { throw ToolError("The archive is truncated.") }
            crc.update(data)
            try output.write(contentsOf: data)
            remaining -= UInt64(data.count)
            written += UInt64(data.count)
        }
        return ZipStats(crc32: crc.finalValue, compressed: written, uncompressed: written)
    }

    // MARK: Binary helpers

    private static func lastOccurrence(of bytes: [UInt8], in data: Data) -> Int? {
        guard data.count >= bytes.count else { return nil }
        var index = data.count - bytes.count
        while index >= 0 {
            if Array(data[index..<(index + bytes.count)]) == bytes { return index }
            index -= 1
        }
        return nil
    }

}

private struct ZipStats {
    var crc32: UInt32
    var compressed: UInt64
    var uncompressed: UInt64
}

private struct CRC32 {
    private var value: UInt32 = 0xffff_ffff
    var finalValue: UInt32 { value ^ 0xffff_ffff }

    mutating func update(_ data: Data) {
        for byte in data {
            value = CRC32.table[Int((value ^ UInt32(byte)) & 0xff)] ^ (value >> 8)
        }
    }

    static func value(for data: Data) -> UInt32 {
        var crc = CRC32()
        crc.update(data)
        return crc.finalValue
    }

    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 {
            value = value & 1 == 1 ? (value >> 1) ^ 0xedb8_8320 : value >> 1
        }
        return value
    }
}

private enum Deflate {
    static func decompress(input: FileHandle, output: FileHandle, compressedCount: UInt64, limit: UInt64) throws -> ZipStats {
        let capacity = 64 * 1024
        let source = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        let destination = UnsafeMutablePointer<UInt8>.allocate(capacity: capacity)
        defer { source.deallocate(); destination.deallocate() }
        var stream = compression_stream(dst_ptr: destination, dst_size: 0, src_ptr: UnsafePointer(source), src_size: 0, state: nil)
        guard compression_stream_init(&stream, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) == COMPRESSION_STATUS_OK else {
            throw ToolError("Decompression failed to start.")
        }
        defer { compression_stream_destroy(&stream) }
        var crc = CRC32()
        var uncompressed: UInt64 = 0
        var compressed: UInt64 = 0
        var remaining = compressedCount
        while true {
            try Task.checkCancellation()
            let amount = Int(min(remaining, UInt64(capacity)))
            let data = amount == 0 ? Data() : (try autoreleasepool { try input.read(upToCount: amount) } ?? Data())
            if amount > 0 && data.isEmpty { throw ToolError("The archive is truncated.") }
            remaining -= UInt64(data.count)
            compressed += UInt64(data.count)
            data.copyBytes(to: source, count: data.count)
            stream.src_ptr = UnsafePointer(source)
            stream.src_size = data.count
            let final = remaining == 0
            while true {
                stream.dst_ptr = destination
                stream.dst_size = capacity
                let flags = final ? COMPRESSION_STREAM_FINALIZE.rawValue : 0
                let status = compression_stream_process(&stream, Int32(flags))
                let wrote = capacity - stream.dst_size
                if wrote > 0 {
                    // A file that lies about its size could otherwise fill the disk
                    guard uncompressed + UInt64(wrote) <= limit else { throw ToolError("The archive is damaged.") }
                    let bytes = Data(bytes: destination, count: wrote)
                    crc.update(bytes)
                    try output.write(contentsOf: bytes)
                    uncompressed += UInt64(wrote)
                }
                if status == COMPRESSION_STATUS_END {
                    guard compressed == compressedCount else { throw ToolError("The archive is damaged.") }
                    return ZipStats(crc32: crc.finalValue, compressed: compressed, uncompressed: uncompressed)
                }
                if status == COMPRESSION_STATUS_ERROR { throw ToolError("The archive is damaged.") }
                if stream.src_size == 0 && stream.dst_size > 0 {
                    if final { throw ToolError("The archive is truncated.") }
                    break
                }
            }
        }
    }
}

private struct LittleEndianReader {
    let data: Data

    func uint16(at offset: Int) throws -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { throw ToolError("The archive is damaged.") }
        return UInt16(data[offset]) | UInt16(data[offset + 1]) << 8
    }

    func uint32(at offset: Int) throws -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { throw ToolError("The archive is damaged.") }
        return UInt32(data[offset]) | UInt32(data[offset + 1]) << 8 | UInt32(data[offset + 2]) << 16 | UInt32(data[offset + 3]) << 24
    }
}
