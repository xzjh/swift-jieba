import Foundation

struct MappedStringTable: Sendable {
    static let currentVersion: UInt16 = 1

    private static let headerSize = 16
    private static let indexEntrySize = 12

    let data: Data
    let entryCount: Int
    let magic: String

    private let stringTableOffset: Int

    init(url: URL, expectedMagic: String) throws {
        let mapped = try Data(contentsOf: url, options: .mappedIfSafe)
        try self.init(data: mapped, expectedMagic: expectedMagic)
    }

    init(data: Data, expectedMagic: String) throws {
        guard data.count >= Self.headerSize else {
            throw OpenError.tooSmall(byteCount: data.count)
        }
        let magic = String(data: data.subdata(in: 0..<4), encoding: .ascii) ?? ""
        guard magic == expectedMagic else {
            throw OpenError.magicMismatch(expected: expectedMagic, got: magic)
        }
        let version = data.sjReadUInt16BE(at: 4)
        guard version == Self.currentVersion else {
            throw OpenError.versionMismatch(expected: Self.currentVersion, got: version)
        }
        let entryCount = Int(data.sjReadUInt32BE(at: 6))
        let stringTableOffset = Int(data.sjReadUInt32BE(at: 10))
        let expectedIndexEnd = Self.headerSize + entryCount * Self.indexEntrySize
        guard expectedIndexEnd == stringTableOffset else {
            throw OpenError.malformedIndex(expectedEnd: expectedIndexEnd, stringTableOffset: stringTableOffset)
        }
        guard data.count >= stringTableOffset else {
            throw OpenError.stringTableTruncated(stringTableOffset: stringTableOffset, byteCount: data.count)
        }
        self.data = data
        self.entryCount = entryCount
        self.magic = magic
        self.stringTableOffset = stringTableOffset
    }

    func lookup(_ key: String) -> String? {
        let keyBytes = Array(key.utf8)
        var lo = 0
        var hi = entryCount - 1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            switch compareEntryKey(at: mid, against: keyBytes) {
            case .orderedSame:
                return entryValue(at: mid)
            case .orderedAscending:
                lo = mid + 1
            case .orderedDescending:
                hi = mid - 1
            }
        }
        return nil
    }

    private func compareEntryKey(at index: Int, against target: [UInt8]) -> ComparisonResult {
        let base = Self.headerSize + index * Self.indexEntrySize
        let keyOffset = Int(data.sjReadUInt32BE(at: base))
        let keyLen = Int(data.sjReadUInt16BE(at: base + 4))
        let prefix = Swift.min(keyLen, target.count)
        for i in 0..<prefix {
            let a = data[keyOffset + i]
            let b = target[i]
            if a < b { return .orderedAscending }
            if a > b { return .orderedDescending }
        }
        if keyLen < target.count { return .orderedAscending }
        if keyLen > target.count { return .orderedDescending }
        return .orderedSame
    }

    private func entryValue(at index: Int) -> String? {
        let base = Self.headerSize + index * Self.indexEntrySize
        let valueOffset = Int(data.sjReadUInt32BE(at: base + 6))
        let valueLen = Int(data.sjReadUInt16BE(at: base + 10))
        return String(data: data.subdata(in: valueOffset..<valueOffset + valueLen), encoding: .utf8)
    }

    enum OpenError: Error, Equatable {
        case tooSmall(byteCount: Int)
        case magicMismatch(expected: String, got: String)
        case versionMismatch(expected: UInt16, got: UInt16)
        case malformedIndex(expectedEnd: Int, stringTableOffset: Int)
        case stringTableTruncated(stringTableOffset: Int, byteCount: Int)
    }

    static func write(entries: [(key: String, value: String)], magic: String) throws -> Data {
        guard magic.utf8.count == 4 else {
            throw WriteError.magicMustBe4Bytes(got: magic)
        }
        let sorted = entries.sorted {
            Array($0.key.utf8).lexicographicallyPrecedes(Array($1.key.utf8))
        }
        if sorted.count >= 2 {
            for i in 1..<sorted.count where sorted[i].key == sorted[i - 1].key {
                throw WriteError.duplicateKey(sorted[i].key)
            }
        }

        let stringTableOffset = UInt32(headerSize + sorted.count * indexEntrySize)
        var header = Data()
        header.append(magic.data(using: .ascii)!)
        header.append(contentsOf: currentVersion.bigEndianBytes)
        header.append(contentsOf: UInt32(sorted.count).bigEndianBytes)
        header.append(contentsOf: stringTableOffset.bigEndianBytes)
        header.append(contentsOf: [0, 0])

        var index = Data()
        var strings = Data()
        for entry in sorted {
            let keyBytes = Array(entry.key.utf8)
            let valueBytes = Array(entry.value.utf8)
            guard keyBytes.count <= Int(UInt16.max) else {
                throw WriteError.keyTooLong(byteCount: keyBytes.count)
            }
            guard valueBytes.count <= Int(UInt16.max) else {
                throw WriteError.valueTooLong(byteCount: valueBytes.count)
            }
            let keyOffset = UInt32(Int(stringTableOffset) + strings.count)
            strings.append(contentsOf: keyBytes)
            let valueOffset = UInt32(Int(stringTableOffset) + strings.count)
            strings.append(contentsOf: valueBytes)
            index.append(contentsOf: keyOffset.bigEndianBytes)
            index.append(contentsOf: UInt16(keyBytes.count).bigEndianBytes)
            index.append(contentsOf: valueOffset.bigEndianBytes)
            index.append(contentsOf: UInt16(valueBytes.count).bigEndianBytes)
        }
        return header + index + strings
    }

    enum WriteError: Error, Equatable {
        case magicMustBe4Bytes(got: String)
        case duplicateKey(String)
        case keyTooLong(byteCount: Int)
        case valueTooLong(byteCount: Int)
    }
}

private extension Data {
    func sjReadUInt16BE(at offset: Int) -> UInt16 {
        (UInt16(self[offset]) << 8) | UInt16(self[offset + 1])
    }

    func sjReadUInt32BE(at offset: Int) -> UInt32 {
        (UInt32(self[offset]) << 24)
            | (UInt32(self[offset + 1]) << 16)
            | (UInt32(self[offset + 2]) << 8)
            | UInt32(self[offset + 3])
    }
}

private extension UInt16 {
    var bigEndianBytes: [UInt8] {
        [UInt8((self >> 8) & 0xFF), UInt8(self & 0xFF)]
    }
}

private extension UInt32 {
    var bigEndianBytes: [UInt8] {
        [
            UInt8((self >> 24) & 0xFF),
            UInt8((self >> 16) & 0xFF),
            UInt8((self >> 8) & 0xFF),
            UInt8(self & 0xFF),
        ]
    }
}
