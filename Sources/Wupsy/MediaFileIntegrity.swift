import Foundation

/// Structural completeness of image files, without decoding a picture. ImageIO
/// status values are not used: it also returns pictures for cut files.
///
/// A file counts as truncated only if its own structure promises more bytes than
/// it holds. Data after the end of the structure is accepted. Files of other
/// formats are not judged.
enum MediaFileIntegrity {
    static func isTruncated(_ url: URL) throws -> Bool {
        var file = try ByteReader(url)
        defer { file.close() }
        return try judge(&file)
    }

    /// The same judgement for bytes that were already read, so that the caller
    /// does not open the file a second time.
    static func isTruncated(_ data: Data) throws -> Bool {
        var file = ByteReader(data)
        return try judge(&file)
    }

    private static func judge(_ file: inout ByteReader) throws -> Bool {
        guard let magic = try file.peek(12) else { return false }
        if magic.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]) { return try png(&file) }
        if magic.starts(with: [0xFF, 0xD8, 0xFF]) { return try jpeg(&file) }
        if magic.starts(with: Array("GIF8".utf8)) { return try gif(&file) }
        if magic.starts(with: [0x49, 0x49, 42, 0]) { return try tiff(&file, little: true) }
        if magic.starts(with: [0x4D, 0x4D, 0, 42]) { return try tiff(&file, little: false) }
        if Array(magic[4..<8]) == Array("ftyp".utf8) { return try boxes(&file) }
        return false
    }

    // Every chunk has to be complete, up to and including IEND.
    private static func png(_ file: inout ByteReader) throws -> Bool {
        guard try file.skip(8) else { return true }
        while true {
            guard let head = try file.read(8) else { return true }
            let length = head[0..<4].reduce(0) { $0 << 8 | Int($1) }
            guard try file.skip(length + 4) else { return true }
            if Array(head[4..<8]) == Array("IEND".utf8) { return false }
        }
    }

    // Segments have lengths; entropy data runs to the next real marker. EOI ends
    // the picture.
    private static func jpeg(_ file: inout ByteReader) throws -> Bool {
        guard try file.skip(2) else { return true }
        var pending: UInt8?
        while true {
            let code: UInt8
            if let marker = pending {
                code = marker
                pending = nil
            } else {
                guard try file.skip(past: 0xFF), var next = try file.byte() else { return true }
                while next == 0xFF {
                    guard let following = try file.byte() else { return true }
                    next = following
                }
                code = next
            }
            if code == 0xD9 { return false }
            if code == 0x00 || code == 0x01 || (0xD0...0xD8).contains(code) { continue }
            guard let size = try file.read(2) else { return true }
            let length = Int(size[0]) << 8 | Int(size[1])
            guard try file.skip(max(0, length - 2)) else { return true }
            guard code == 0xDA else { continue }
            while pending == nil {
                guard try file.skip(past: 0xFF), var next = try file.byte() else { return true }
                while next == 0xFF {
                    guard let following = try file.byte() else { return true }
                    next = following
                }
                if next != 0x00 && !(0xD0...0xD7).contains(next) { pending = next }
            }
        }
    }

    // A cut inside a block is certain. A file that ends exactly between blocks
    // after at least one picture is accepted: some writers omit the trailer.
    private static func gif(_ file: inout ByteReader) throws -> Bool {
        guard let head = try file.read(13) else { return true }
        func table(_ flags: UInt8) -> Int { flags & 0x80 == 0 ? 0 : 3 << (Int(flags & 7) + 1) }
        guard try file.skip(table(head[10])) else { return true }
        func subBlocks() throws -> Bool {
            while let length = try file.byte() {
                if length == 0 { return true }
                guard try file.skip(Int(length)) else { return false }
            }
            return false
        }
        var pictures = 0
        while let block = try file.byte() {
            switch block {
            case 0x3B: return false
            case 0x21:
                guard try file.byte() != nil, try subBlocks() else { return true }
            case 0x2C:
                guard let descriptor = try file.read(9), try file.skip(table(descriptor[8])),
                    try file.byte() != nil, try subBlocks()
                else { return true }
                pictures += 1
            default: return false
            }
        }
        return pictures == 0
    }

    // Every image directory, its values and its strips or tiles must lie inside
    // the file. Further pages are followed, since a cut often only reaches them.
    private static func tiff(_ file: inout ByteReader, little: Bool) throws -> Bool {
        func number(_ bytes: ArraySlice<UInt8>) -> Int {
            little
                ? bytes.reversed().reduce(0) { $0 << 8 | Int($1) }
                : bytes.reduce(0) { $0 << 8 | Int($1) }
        }
        guard let head = try file.read(8) else { return true }
        var next = number(head[4..<8])
        var visited: Set<Int> = []
        while next != 0, visited.count < 1000, visited.insert(next).inserted {
            guard try file.move(to: next), let count = try file.read(2) else { return true }
            let entries = number(count[0..<2])
            guard let directory = try file.read(entries * 12 + 4) else { return true }
            next = number(directory[(entries * 12)...])
            if try cutValues(&file, directory: directory, entries: entries, number: number) {
                return true
            }
        }
        return false
    }

    private static func cutValues(
        _ file: inout ByteReader, directory: [UInt8], entries: Int,
        number: (ArraySlice<UInt8>) -> Int
    ) throws -> Bool {
        let sizes = [1: 1, 2: 1, 3: 2, 4: 4, 5: 8, 6: 1, 7: 1, 8: 2, 9: 4, 10: 8, 11: 4, 12: 8]
        var arrays: [Int: [Int]] = [:]
        for index in 0..<entries {
            let entry = Array(directory[index * 12..<index * 12 + 12])
            let tag = number(entry[0..<2])
            guard let size = sizes[number(entry[2..<4])] else { continue }
            let values = number(entry[4..<8])
            let length = values * size  // At most 2^32 times 8.
            var data = Array(entry[8..<12])
            if length > 4 {
                let offset = number(entry[8..<12])
                guard offset <= file.length, length <= file.length - offset else { return true }
                data = []
            }
            guard [273, 279, 324, 325].contains(tag), [2, 4].contains(size), values <= 1 << 20
            else { continue }
            if data.isEmpty {
                guard try file.move(to: number(entry[8..<12])), let bytes = try file.read(length)
                else { return true }
                data = bytes
            }
            guard length <= data.count else { continue }
            arrays[tag] = stride(from: 0, to: length, by: size).map { number(data[$0..<$0 + size]) }
        }
        for (offsets, lengths) in [(273, 279), (324, 325)] {
            for (offset, length) in zip(arrays[offsets] ?? [], arrays[lengths] ?? [])
            where offset > file.length || length > file.length - offset {
                return true
            }
        }
        return false
    }

    // HEIC: the essential top-level boxes must be complete. Unknown data behind
    // them, as some cameras append it, is ignored.
    private static func boxes(_ file: inout ByteReader) throws -> Bool {
        var described = false
        while file.length - file.position >= 8 {
            let start = file.position
            guard let head = try file.read(8) else { break }
            var size = head[0..<4].reduce(0) { $0 << 8 | Int($1) }
            let type = String(decoding: head[4..<8], as: UTF8.self)
            let essential = ["ftyp", "meta", "mdat", "moov"].contains(type)
            var minimum = 8
            if size == 1 {
                guard let large = try file.read(8) else { return essential }
                minimum = 16
                // A size above Int64 cannot be present in any file.
                guard large[0] < 0x80 else { return essential }
                size = large.reduce(0) { $0 << 8 | Int($1) }
            }
            if type == "meta" || type == "moov" { described = true }
            if size == 0 { break }
            guard size >= minimum else { break }
            if size > file.length - start {
                if essential { return true }
                break
            }
            guard try file.move(to: start + size) else { break }
        }
        return !described
    }
}

/// Buffered forward reading with jumps. Every request beyond the end of the file
/// is reported instead of being shortened.
private struct ByteReader {
    private let file: FileHandle?
    private let memory: Data?
    let length: Int
    private(set) var position = 0
    private var buffer: [UInt8] = []
    private var bufferStart = 0

    init(_ url: URL) throws {
        let handle = try FileHandle(forReadingFrom: url)
        file = handle
        memory = nil
        length = Int(clamping: try handle.seekToEnd())
    }
    init(_ data: Data) {
        file = nil
        memory = data
        length = data.count
    }
    func close() { try? file?.close() }

    private mutating func fill() throws -> Bool {
        if position >= bufferStart && position < bufferStart + buffer.count { return true }
        guard position < length else { return false }
        if let memory {
            let start = memory.startIndex + position
            buffer = [UInt8](memory[start..<min(start + (1 << 16), memory.endIndex)])
        } else if let file {
            try file.seek(toOffset: UInt64(position))
            buffer = [UInt8](try file.read(upToCount: 1 << 16) ?? Data())
        }
        bufferStart = position
        return !buffer.isEmpty
    }
    mutating func byte() throws -> UInt8? {
        guard try fill() else { return nil }
        defer { position += 1 }
        return buffer[position - bufferStart]
    }
    mutating func peek(_ count: Int) throws -> [UInt8]? {
        let start = position
        defer { position = start }
        return try read(count)
    }
    mutating func read(_ count: Int) throws -> [UInt8]? {
        guard count >= 0, count <= length - position else { return nil }
        var result: [UInt8] = []
        result.reserveCapacity(count)
        while result.count < count {
            guard try fill() else { return nil }
            let offset = position - bufferStart
            let take = min(count - result.count, buffer.count - offset)
            result += buffer[offset..<offset + take]
            position += take
        }
        return result
    }
    mutating func skip(_ count: Int) throws -> Bool {
        guard count >= 0, count <= length - position else { return false }
        position += count
        return true
    }
    mutating func move(to offset: Int) throws -> Bool {
        guard offset >= 0, offset <= length else { return false }
        position = offset
        return true
    }
    /// Continues behind the next occurrence of the value.
    mutating func skip(past value: UInt8) throws -> Bool {
        while try fill() {
            let offset = position - bufferStart
            let found = buffer.withUnsafeBytes { bytes -> Int? in
                guard let base = bytes.baseAddress,
                    let hit = memchr(base + offset, Int32(value), bytes.count - offset)
                else { return nil }
                return base.distance(to: UnsafeRawPointer(hit))
            }
            if let found {
                position = bufferStart + found + 1
                return true
            }
            position = bufferStart + buffer.count
        }
        return false
    }
}
