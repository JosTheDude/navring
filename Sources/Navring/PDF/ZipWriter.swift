import Foundation

struct ZipEntry {
    var path: String
    var data: Data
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
        guard !FileManager.default.fileExists(atPath: destination.path) else { throw ToolError("A file with that name already exists") }
        let temp = Output.temporary(ext: destination.pathExtension)
        defer { try? FileManager.default.removeItem(at: temp) }

        var zip = Data()
        var central = Data()
        central.reserveCapacity(entries.count * 128)
        var written: [(path: String, crc: UInt32, size: UInt32, offset: UInt32)] = []

        for entry in entries {
            guard let name = entry.path.data(using: .utf8), entry.data.count <= UInt32.max, zip.count <= UInt32.max else {
                throw ToolError("The Office file is too large")
            }
            let offset = UInt32(zip.count)
            let crc = crc32(entry.data)
            let size = UInt32(entry.data.count)
            appendUInt32(0x04034b50, to: &zip)
            appendUInt16(20, to: &zip)
            appendUInt16(0, to: &zip)
            appendUInt16(0, to: &zip)
            appendUInt16(0, to: &zip)
            appendUInt16(0x21, to: &zip)
            appendUInt32(crc, to: &zip)
            appendUInt32(size, to: &zip)
            appendUInt32(size, to: &zip)
            appendUInt16(UInt16(name.count), to: &zip)
            appendUInt16(0, to: &zip)
            zip.append(name)
            zip.append(entry.data)
            written.append((entry.path, crc, size, offset))
        }

        let centralOffset = UInt32(zip.count)
        for item in written {
            guard let name = item.path.data(using: .utf8) else { continue }
            appendUInt32(0x02014b50, to: &central)
            appendUInt16(20, to: &central)
            appendUInt16(20, to: &central)
            appendUInt16(0, to: &central)
            appendUInt16(0, to: &central)
            appendUInt16(0, to: &central)
            appendUInt16(0x21, to: &central)
            appendUInt32(item.crc, to: &central)
            appendUInt32(item.size, to: &central)
            appendUInt32(item.size, to: &central)
            appendUInt16(UInt16(name.count), to: &central)
            appendUInt16(0, to: &central)
            appendUInt16(0, to: &central)
            appendUInt16(0, to: &central)
            appendUInt16(0, to: &central)
            appendUInt32(0, to: &central)
            appendUInt32(item.offset, to: &central)
            central.append(name)
        }
        zip.append(central)
        appendUInt32(0x06054b50, to: &zip)
        appendUInt16(0, to: &zip)
        appendUInt16(0, to: &zip)
        appendUInt16(UInt16(written.count), to: &zip)
        appendUInt16(UInt16(written.count), to: &zip)
        appendUInt32(UInt32(central.count), to: &zip)
        appendUInt32(centralOffset, to: &zip)
        appendUInt16(0, to: &zip)

        try zip.write(to: temp)
        try FileManager.default.moveItem(at: temp, to: destination)
    }

    private static func appendUInt16(_ value: UInt16, to data: inout Data) {
        var little = value.littleEndian
        withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
    }

    private static func appendUInt32(_ value: UInt32, to data: inout Data) {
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
