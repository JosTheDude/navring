import Foundation

struct ZipEntry {
    var path: String
    var data: Data
}

final class ZipArchiveWriter {
    private let destination: URL
    private let temp: URL
    private var handle: FileHandle?
    private var central = Data()
    private var offset: UInt64 = 0
    private var count = 0
    private var finished = false

    init(destination: URL) throws {
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw ToolError("A file with that name already exists") }
        self.destination = destination
        temp = Output.temporary(ext: destination.pathExtension)
        guard FileManager.default.createFile(atPath: temp.path, contents: nil) else { throw ToolError("The Office file could not be written") }
        do {
            handle = try FileHandle(forWritingTo: temp)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
    }

    deinit {
        try? handle?.close()
        if !finished { try? FileManager.default.removeItem(at: temp) }
    }

    func add(_ entry: ZipEntry) throws {
        guard let handle, let name = entry.path.data(using: .utf8) else { throw ToolError("The Office file could not be written") }
        let entryBytes = UInt64(entry.data.count) + UInt64(name.count) + 30
        guard entry.data.count <= UInt32.max, entryBytes <= UInt64(UInt32.max), offset <= UInt64(UInt32.max) - entryBytes, count < Int(UInt16.max) else {
            throw ToolError("The Office file is too large")
        }
        let crc = ZipWriter.crc32(entry.data)
        let size = UInt32(entry.data.count)
        let entryOffset = UInt32(offset)
        var local = Data()
        appendUInt32(0x04034b50, to: &local)
        appendUInt16(20, to: &local)
        appendUInt16(0, to: &local)
        appendUInt16(0, to: &local)
        appendUInt16(0, to: &local)
        appendUInt16(0x21, to: &local)
        appendUInt32(crc, to: &local)
        appendUInt32(size, to: &local)
        appendUInt32(size, to: &local)
        appendUInt16(UInt16(name.count), to: &local)
        appendUInt16(0, to: &local)
        local.append(name)
        try handle.write(contentsOf: local)
        try handle.write(contentsOf: entry.data)

        appendUInt32(0x02014b50, to: &central)
        appendUInt16(20, to: &central)
        appendUInt16(20, to: &central)
        appendUInt16(0, to: &central)
        appendUInt16(0, to: &central)
        appendUInt16(0, to: &central)
        appendUInt16(0x21, to: &central)
        appendUInt32(crc, to: &central)
        appendUInt32(size, to: &central)
        appendUInt32(size, to: &central)
        appendUInt16(UInt16(name.count), to: &central)
        appendUInt16(0, to: &central)
        appendUInt16(0, to: &central)
        appendUInt16(0, to: &central)
        appendUInt16(0, to: &central)
        appendUInt32(0, to: &central)
        appendUInt32(entryOffset, to: &central)
        central.append(name)

        offset += UInt64(local.count + entry.data.count)
        count += 1
    }

    func finish() throws {
        guard let handle else { throw ToolError("The Office file could not be written") }
        guard offset <= UInt32.max, central.count <= UInt32.max else { throw ToolError("The Office file is too large") }
        let centralOffset = UInt32(offset)
        try handle.write(contentsOf: central)
        var end = Data()
        appendUInt32(0x06054b50, to: &end)
        appendUInt16(0, to: &end)
        appendUInt16(0, to: &end)
        appendUInt16(UInt16(count), to: &end)
        appendUInt16(UInt16(count), to: &end)
        appendUInt32(UInt32(central.count), to: &end)
        appendUInt32(centralOffset, to: &end)
        appendUInt16(0, to: &end)
        try handle.write(contentsOf: end)
        try handle.close()
        self.handle = nil
        try Task.checkCancellation()
        try FileManager.default.moveItem(at: temp, to: destination)
        finished = true
    }

    private func appendUInt16(_ value: UInt16, to data: inout Data) {
        ZipWriter.appendUInt16(value, to: &data)
    }

    private func appendUInt32(_ value: UInt32, to data: inout Data) {
        ZipWriter.appendUInt32(value, to: &data)
    }
}

enum ZipWriter {
    private static let crcTable: [UInt32] = (0...255).map { value in
        var crc = UInt32(value)
        for _ in 0..<8 {
            crc = (crc & 1) != 0 ? (crc >> 1) ^ 0xEDB88320 : crc >> 1
        }
        return crc
    }

    static func write(_ entries: [ZipEntry], to destination: URL) throws {
        let writer = try ZipArchiveWriter(destination: destination)
        for entry in entries { try writer.add(entry) }
        try writer.finish()
    }

    static func appendUInt16(_ value: UInt16, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }

    static func appendUInt32(_ value: UInt32, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }

    static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFFFFFF
        for byte in data {
            crc = crcTable[Int((crc ^ UInt32(byte)) & 0xff)] ^ (crc >> 8)
        }
        return crc ^ 0xFFFFFFFF
    }
}
