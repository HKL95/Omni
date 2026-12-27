import Foundation

/// Reads part of a file as if it were a file of its own.
final class StrataFileSlice {
    private let handle: FileHandle
    let base: UInt64, size: UInt64
    init?(_ url: URL, base: UInt64 = 0, size: UInt64? = nil) {
        guard let handle = try? FileHandle(forReadingFrom: url), let end = try? handle.seekToEnd(), base <= end else { return nil }
        self.handle = handle; self.base = base
        self.size = min(size ?? (end - base), end - base)
    }
    deinit { try? handle.close() }
    func read(_ offset: UInt64, _ count: Int) -> [UInt8]? {
        guard count >= 0, offset <= size, UInt64(count) <= size - offset, (try? handle.seek(toOffset: base + offset)) != nil else { return nil }
        guard count > 0 else { return [] }
        guard let data = try? handle.read(upToCount: count), data.count == count else { return nil }
        return [UInt8](data)
    }
}

struct StrataBytes {
    let raw: [UInt8]
    var big = false
    func u8(_ at: Int) -> Int? { raw.indices.contains(at) ? Int(raw[at]) : nil }
    func u16(_ at: Int) -> Int? {
        guard at >= 0, at + 2 <= raw.count else { return nil }
        return big ? Int(raw[at]) << 8 | Int(raw[at + 1]) : Int(raw[at + 1]) << 8 | Int(raw[at])
    }
    func s16(_ at: Int) -> Int? { u16(at).map { Int(Int16(truncatingIfNeeded: $0)) } }
    func u32(_ at: Int) -> Int? {
        guard let a = u16(at), let b = u16(at + 2) else { return nil }
        return big ? a << 16 | b : b << 16 | a
    }
    func u64(_ at: Int) -> UInt64? {
        guard let a = u32(at), let b = u32(at + 4) else { return nil }
        return big ? UInt64(a) << 32 | UInt64(b) : UInt64(b) << 32 | UInt64(a)
    }
}

/// The table of contents of a romfs.img, the packed game data of Switch games.
/// Layout: https://github.com/SciresM/hactool (ivfc.h).
enum StrataRomFS {
    struct Entry: Equatable { var path: String; var offset: UInt64; var size: UInt64 }
    static func entries(_ url: URL, limit: Int = 200_000) -> [Entry]? {
        guard let file = StrataFileSlice(url), let head = file.read(0, 0x50).map({ StrataBytes(raw: $0) }), head.u64(0) == 0x50,
              let foldersAt = head.u64(0x18), let foldersSize = head.u64(0x20), let filesAt = head.u64(0x38), let filesSize = head.u64(0x40), let data = head.u64(0x48),
              foldersSize <= 64 << 20, filesSize <= 64 << 20,
              let folders = file.read(foldersAt, Int(foldersSize)).map({ StrataBytes(raw: $0) }), let files = file.read(filesAt, Int(filesSize)).map({ StrataBytes(raw: $0) }) else { return nil }
        let none = 0xFFFF_FFFF
        func name(_ table: StrataBytes, _ at: Int, _ size: Int) -> String? {
            guard size >= 0, size <= 1024, at + size <= table.raw.count else { return nil }
            return String(decoding: table.raw[at..<(at + size)], as: UTF8.self)
        }
        var result: [Entry] = [], steps = 0
        var waiting: [(at: Int, path: String)] = [(0, "")]
        while let folder = waiting.popLast() {
            guard let child = folders.u32(folder.at + 8), var next = folders.u32(folder.at + 12) else { return nil }
            while next != none {
                steps += 1
                guard steps < limit, let sibling = files.u32(next + 4), let offset = files.u64(next + 8), let size = files.u64(next + 16),
                      let length = files.u32(next + 28), let title = name(files, next + 32, length) else { return nil }
                if data <= file.size, offset <= file.size - data, size <= file.size - data - offset { result.append(Entry(path: folder.path + title, offset: data + offset, size: size)) }
                next = sibling
            }
            next = child
            while next != none {
                steps += 1
                guard steps < limit, let sibling = folders.u32(next + 4), let length = folders.u32(next + 20), let title = name(folders, next + 24, length) else { return nil }
                waiting.append((next, folder.path + title + "/"))
                next = sibling
            }
        }
        return result
    }
}

/// Turns Nintendo's streamed music (BFSTM, BWAV) into something iOS plays.
/// Layouts and the ADPCM arithmetic follow https://github.com/vgmstream/vgmstream (bfstm.c, bwav.c, ngc_dsp_decoder.c).
struct StrataStreamedMusic {
    static let types: Set<String> = ["bfstm", "bwav"]
    private enum Coding { case pcm, adpcm }
    private struct Channel { var coefficients: [Int]; var offset: (Int) -> (at: UInt64, size: Int)? }
    let rate: Int, samples: Int
    private let coding: Coding, big: Bool, channels: [Channel]
    private let file: StrataFileSlice
    var seconds: Double { Double(samples) / Double(rate) }

    init?(_ file: StrataFileSlice) {
        self.file = file
        guard let head = file.read(0, Int(min(file.size, 0x40))), head.count == 0x40 else { return nil }
        let magic = String(decoding: head[0..<4], as: UTF8.self)
        if magic == "FSTM" {
            big = head[4] == 0xFE
            let top = StrataBytes(raw: head, big: big)
            var info: Int?, data: Int?
            for index in 0..<min(top.u16(0x10) ?? 0, 3) {
                let at = 0x14 + index * 0xC
                if top.u16(at) == 0x4000 { info = top.u32(at + 4) } else if top.u16(at) == 0x4002 { data = top.u32(at + 4) }
            }
            guard let info, let data, let block = file.read(UInt64(info), Int(min(file.size - min(file.size, UInt64(info)), 0x2000))) else { return nil }
            let bytes = StrataBytes(raw: block, big: big)
            guard let codec = bytes.u8(0x20), let count = bytes.u8(0x22), let rate = bytes.u32(0x24), let samples = bytes.u32(0x2C), let blocks = bytes.u32(0x30),
                  let size = bytes.u32(0x34), let last = bytes.u32(0x3C), let padded = bytes.u32(0x44), let list = bytes.u32(0x1C),
                  (1...2).contains(codec), (1...16).contains(count), blocks > 0, size > 0, size <= 1 << 20, last <= size else { return nil }
            self.rate = rate; self.samples = samples; coding = codec == 2 ? .adpcm : .pcm
            var channels: [Channel] = []
            for index in 0..<min(count, 2) {
                var coefficients: [Int] = []
                if codec == 2 {
                    let table = 0x08 + list
                    guard let one = bytes.u32(table + 8 + index * 8), let two = bytes.u32(table + one + 4) else { return nil }
                    coefficients = (0..<16).compactMap { bytes.s16(table + one + two + $0 * 2) }
                    guard coefficients.count == 16 else { return nil }
                }
                let start = UInt64(data) + 0x20
                channels.append(Channel(coefficients: coefficients) { part in
                    guard part < blocks else { return nil }
                    let row = start + UInt64(part) * UInt64(size) * UInt64(count)
                    return part == blocks - 1 ? (row + UInt64(index) * UInt64(padded), last) : (row + UInt64(index) * UInt64(size), size)
                })
            }
            self.channels = channels
        } else if magic == "BWAV" {
            big = false
            let top = StrataBytes(raw: head)
            guard let count = top.u16(0x0E), (1...16).contains(count), let table = file.read(0x10, 0x4C * min(count, 2)).map({ StrataBytes(raw: $0) }),
                  let codec = table.u16(0), codec <= 1, let rate = table.u32(4), let samples = table.u32(0x0C) else { return nil }
            self.rate = rate; self.samples = samples; coding = codec == 1 ? .adpcm : .pcm
            let total = codec == 1 ? (samples + 13) / 14 * 8 : samples * 2, size = 0x2000
            var channels: [Channel] = []
            for index in 0..<min(count, 2) {
                let base = index * 0x4C
                let coefficients = (0..<16).compactMap { table.s16(base + 0x10 + $0 * 2) }
                guard let start = table.u32(base + 0x34), coefficients.count == 16 else { return nil }
                channels.append(Channel(coefficients: coefficients) { part in
                    let done = part * size
                    return done < total ? (UInt64(start + done), min(size, total - done)) : nil
                })
            }
            self.channels = channels
        } else { return nil }
        guard (8_000...192_000).contains(rate), samples > 0 else { return nil }
    }

    /// Writes a WAV file of at most `limit` seconds.
    func write(_ url: URL, limit: Double) throws {
        let wanted = min(samples, Int(limit * Double(rate))), width = channels.count
        guard wanted > 0 else { throw CocoaError(.fileReadCorruptFile) }
        try Self.header(rate: rate, channels: width, bytes: wanted * width * 2).write(to: url)
        let out = try FileHandle(forWritingTo: url); defer { try? out.close() }
        try out.seekToEnd()
        var history = Array(repeating: (one: 0, two: 0), count: width), done = 0, part = 0
        while done < wanted {
            var sides: [[Int16]] = []
            for index in 0..<width {
                guard let place = channels[index].offset(part), let raw = file.read(place.at, place.size) else { throw CocoaError(.fileReadCorruptFile) }
                sides.append(coding == .adpcm ? Self.decode(raw, channels[index].coefficients, &history[index]) : pcm(raw))
            }
            let count = min(sides.map { $0.count }.min() ?? 0, wanted - done)
            guard count > 0 else { throw CocoaError(.fileReadCorruptFile) }
            var mixed = [Int16](); mixed.reserveCapacity(count * width)
            for sample in 0..<count { for side in sides { mixed.append(side[sample].littleEndian) } }
            try out.write(contentsOf: mixed.withUnsafeBytes { Data($0) })
            done += count; part += 1
        }
    }
    private func pcm(_ raw: [UInt8]) -> [Int16] {
        let bytes = StrataBytes(raw: raw, big: big)
        return (0..<raw.count / 2).map { Int16(bytes.s16($0 * 2) ?? 0) }
    }
    /// Eight bytes hold fourteen samples: a scale and a predictor, then one nibble each.
    static func decode(_ raw: [UInt8], _ coefficients: [Int], _ history: inout (one: Int, two: Int)) -> [Int16] {
        var out = [Int16](); out.reserveCapacity(raw.count / 8 * 14)
        var frame = 0
        while frame + 1 < raw.count {
            let scale = 1 << Int(raw[frame] & 0xF), index = min(Int(raw[frame] >> 4), 7) * 2
            let first = coefficients[index], second = coefficients[index + 1]
            for position in 0..<14 {
                let at = frame + 1 + position / 2
                guard at < raw.count else { break }
                var nibble = Int(position & 1 == 0 ? raw[at] >> 4 : raw[at] & 0xF)
                if nibble > 7 { nibble -= 16 }
                let value = (((nibble * scale) << 11) + 1024 + first * history.one + second * history.two) >> 11
                let sample = min(32767, max(-32768, value))
                history = (sample, history.one)
                out.append(Int16(sample))
            }
            frame += 8
        }
        return out
    }
    private static func header(rate: Int, channels: Int, bytes: Int) -> Data {
        var data = Data()
        func text(_ value: String) { data.append(contentsOf: value.utf8) }
        func number(_ value: Int, _ size: Int) { for shift in 0..<size { data.append(UInt8(truncatingIfNeeded: value >> (shift * 8))) } }
        text("RIFF"); number(36 + bytes, 4); text("WAVEfmt "); number(16, 4); number(1, 2); number(channels, 2)
        number(rate, 4); number(rate * channels * 2, 4); number(channels * 2, 2); number(16, 2); text("data"); number(bytes, 4)
        return data
    }
}
