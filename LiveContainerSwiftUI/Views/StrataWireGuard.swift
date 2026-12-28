import Foundation
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif

/// BLAKE2s (RFC 7693), which Apple's CryptoKit doesn't have.
enum StrataBlake2s {
    private static let start: [UInt32] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
    private static let order: [[Int]] = [
        [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15], [14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3],
        [11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4], [7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8],
        [9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13], [2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9],
        [12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11], [13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10],
        [6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5], [10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0]]

    static func hash(_ data: [UInt8], key: [UInt8] = [], size: Int = 32) -> [UInt8] {
        var state = start
        state[0] ^= 0x01010000 ^ UInt32(key.count) << 8 ^ UInt32(size)
        var input = key.isEmpty ? [] : key + [UInt8](repeating: 0, count: 64 - key.count)
        input += data
        let blocks = max(1, (input.count + 63) / 64)
        for index in 0..<blocks {
            let end = min(input.count, index * 64 + 64)
            var block = Array(input[min(index * 64, end)..<end])
            block += [UInt8](repeating: 0, count: 64 - block.count)
            compress(&state, block, UInt64(end), last: index == blocks - 1)
        }
        return Array(state.flatMap { word in (0..<4).map { UInt8(truncatingIfNeeded: word >> (8 * UInt32($0))) } }.prefix(size))
    }
    private static func compress(_ state: inout [UInt32], _ block: [UInt8], _ count: UInt64, last: Bool) {
        var words = [UInt32](repeating: 0, count: 16)
        for index in 0..<64 { words[index / 4] |= UInt32(block[index]) << UInt32(8 * (index % 4)) }
        var v = state + start
        v[12] ^= UInt32(truncatingIfNeeded: count); v[13] ^= UInt32(truncatingIfNeeded: count >> 32)
        if last { v[14] = ~v[14] }
        func turn(_ value: UInt32, _ by: UInt32) -> UInt32 { value >> by | value << (32 - by) }
        func mix(_ a: Int, _ b: Int, _ c: Int, _ d: Int, _ x: UInt32, _ y: UInt32) {
            v[a] = v[a] &+ v[b] &+ x; v[d] = turn(v[d] ^ v[a], 16)
            v[c] = v[c] &+ v[d]; v[b] = turn(v[b] ^ v[c], 12)
            v[a] = v[a] &+ v[b] &+ y; v[d] = turn(v[d] ^ v[a], 8)
            v[c] = v[c] &+ v[d]; v[b] = turn(v[b] ^ v[c], 7)
        }
        for s in order {
            mix(0, 4, 8, 12, words[s[0]], words[s[1]]); mix(1, 5, 9, 13, words[s[2]], words[s[3]])
            mix(2, 6, 10, 14, words[s[4]], words[s[5]]); mix(3, 7, 11, 15, words[s[6]], words[s[7]])
            mix(0, 5, 10, 15, words[s[8]], words[s[9]]); mix(1, 6, 11, 12, words[s[10]], words[s[11]])
            mix(2, 7, 8, 13, words[s[12]], words[s[13]]); mix(3, 4, 9, 14, words[s[14]], words[s[15]])
        }
        for index in 0..<8 { state[index] ^= v[index] ^ v[index + 8] }
    }
    static func code(_ key: [UInt8], _ data: [UInt8]) -> [UInt8] {
        let full = (key.count > 64 ? hash(key) : key) + [UInt8](repeating: 0, count: 64 - min(64, key.count > 64 ? 32 : key.count))
        return hash(full.map { $0 ^ 0x5c } + hash(full.map { $0 ^ 0x36 } + data))
    }
    /// WireGuard's key derivation: one, two or three keys.
    static func keys(_ key: [UInt8], _ input: [UInt8], _ count: Int) -> [[UInt8]] {
        let base = code(key, input)
        var all: [[UInt8]] = []
        for number in 1...count { all.append(code(base, (all.last ?? []) + [UInt8(number)])) }
        return all
    }
}

/// The other end of a WireGuard tunnel that stays inside this iPhone. Every packet sent to the device address comes
/// back with sender and receiver swapped, so apps can reach this iPhone's own services. Nothing leaves the iPhone.
/// It only answers; the WireGuard app always starts. Written from the WireGuard paper, wireguard.com/protocol.
struct StrataWireGuardPeer {
    /// The pair SideStore publishes for its own local tunnel, so a tunnel made for SideStore works here too.
    /// They are not secrets: they only guard packets that never leave the iPhone.
    static let ownKey = "UI+sCDEketXDq6vOAidLe0mYiHogMh1TA2zg3CqlxEA="
    static let ownPublic = "kHDoekeYhBvfW9a9UQ+UCmpbG423eejTjcjW+DT+JF0="
    static let otherKey = "AIIeeUDvk3NeAFJ9BWCQvPJize/9WZibMnGJ/0rt5k4="
    static let otherPublic = "ow01dGyrgRSrjln9bGb6fx0FwY5XKSVMTaoKQ2GDSkM="
    static let port: UInt16 = 51820
    /// For the WireGuard app. Only the device address goes through it; everything else stays as it is.
    static func file(device: String) -> String {
        """
        [Interface]
        PrivateKey = \(otherKey)
        Address = 10.7.0.10/24

        [Peer]
        PublicKey = \(ownPublic)
        AllowedIPs = \(device)/32
        Endpoint = 127.0.0.1:\(port)

        """
    }

    private struct Session: Codable { let id: UInt32, other: [UInt8], receive: [UInt8], send: [UInt8]; var count: UInt64 = 0 }
    private let key: Curve25519.KeyAgreement.PrivateKey
    private let mine: [UInt8]
    private let peer: Curve25519.KeyAgreement.PublicKey
    /// The newest first; packets of the one before may still arrive.
    private var sessions: [Session] = []
    private var next = UInt32.random(in: 1...UInt32.max / 2)
    /// Kept for the next start: after Omni closes, WireGuard uses its session for up to three minutes and would
    /// otherwise need 15 seconds to notice that nobody knows it any more.
    var saved: Data? {
        get { try? JSONEncoder().encode(sessions) }
        set {
            guard let newValue, var old = try? JSONDecoder().decode([Session].self, from: newValue) else { return }
            // Numbers already used are never used again.
            for index in old.indices { old[index].count += 1 << 32 }
            sessions = old
        }
    }

    init?(key: String = ownKey, peer: String = otherPublic) {
        guard let secret = Data(base64Encoded: key), let other = Data(base64Encoded: peer),
              let own = try? Curve25519.KeyAgreement.PrivateKey(rawRepresentation: secret),
              let their = try? Curve25519.KeyAgreement.PublicKey(rawRepresentation: other) else { return nil }
        self.key = own; self.peer = their; mine = [UInt8](own.publicKey.rawRepresentation)
    }

    /// What to send back, if anything.
    mutating func answer(_ message: [UInt8]) -> [UInt8]? {
        guard message.count >= 32, message[1] == 0, message[2] == 0, message[3] == 0 else { return nil }
        switch message[0] {
        case 1: return try? greet(message)
        case 4: return turn(message)
        default: return nil
        }
    }

    private static let empty = [UInt8](repeating: 0, count: 32)
    private static func nonce(_ count: UInt64) throws -> ChaChaPoly.Nonce {
        try ChaChaPoly.Nonce(data: [0, 0, 0, 0] + bytes(count, 8))
    }
    /// The smallest byte first.
    private static func bytes(_ value: UInt64, _ size: Int) -> [UInt8] {
        var value = value, all: [UInt8] = []
        for _ in 0..<size { all.append(UInt8(truncatingIfNeeded: value)); value >>= 8 }
        return all
    }
    private static func number(_ bytes: ArraySlice<UInt8>) -> UInt64 { bytes.reversed().reduce(0) { $0 << 8 | UInt64($1) } }
    private static func open(_ sealed: ArraySlice<UInt8>, _ key: SymmetricKey, _ count: UInt64, _ extra: [UInt8]) throws -> [UInt8] {
        let box = try ChaChaPoly.SealedBox(nonce: nonce(count), ciphertext: sealed.dropLast(16), tag: sealed.suffix(16))
        return [UInt8](try ChaChaPoly.open(box, using: key, authenticating: extra))
    }
    private static func seal(_ plain: [UInt8], _ key: SymmetricKey, _ count: UInt64, _ extra: [UInt8]) throws -> [UInt8] {
        let box = try ChaChaPoly.seal(plain, using: key, nonce: nonce(count), authenticating: extra)
        return [UInt8](box.ciphertext) + [UInt8](box.tag)
    }
    private static func shared(_ key: Curve25519.KeyAgreement.PrivateKey, _ other: Curve25519.KeyAgreement.PublicKey) throws -> [UInt8] {
        try key.sharedSecretFromKeyAgreement(with: other).withUnsafeBytes { [UInt8]($0) }
    }

    private mutating func greet(_ message: [UInt8]) throws -> [UInt8]? {
        guard message.count == 148 else { return nil }
        let check = StrataBlake2s.hash([UInt8]("mac1----".utf8) + mine)
        guard StrataBlake2s.hash(Array(message[..<116]), key: check, size: 16) == Array(message[116..<132]) else { return nil }
        var chain = StrataBlake2s.hash([UInt8]("Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s".utf8))
        var hash = StrataBlake2s.hash(StrataBlake2s.hash(chain + [UInt8]("WireGuard v1 zx2c4 Jason@zx2c4.com".utf8)) + mine)
        func mix(_ data: [UInt8]) { hash = StrataBlake2s.hash(hash + data) }
        func step(_ input: [UInt8]) -> SymmetricKey {
            let keys = StrataBlake2s.keys(chain, input, 2)
            chain = keys[0]; return SymmetricKey(data: keys[1])
        }
        let ephemeral = Array(message[8..<40]), their = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: ephemeral)
        chain = StrataBlake2s.keys(chain, ephemeral, 1)[0]; mix(ephemeral)
        let name = try Self.open(message[40..<88], step(try Self.shared(key, their)), 0, hash)
        guard name == [UInt8](peer.rawRepresentation) else { return nil }
        mix(Array(message[40..<88]))
        _ = try Self.open(message[88..<116], step(try Self.shared(key, peer)), 0, hash)
        mix(Array(message[88..<116]))

        let fresh = Curve25519.KeyAgreement.PrivateKey(), public1 = [UInt8](fresh.publicKey.rawRepresentation)
        chain = StrataBlake2s.keys(chain, public1, 1)[0]; mix(public1)
        chain = StrataBlake2s.keys(chain, try Self.shared(fresh, their), 1)[0]
        chain = StrataBlake2s.keys(chain, try Self.shared(fresh, peer), 1)[0]
        let last = StrataBlake2s.keys(chain, Self.empty, 3)
        chain = last[0]; mix(last[1])
        let nothing = try Self.seal([], SymmetricKey(data: last[2]), 0, hash)
        next &+= 1
        var reply: [UInt8] = [2, 0, 0, 0]
        reply += Self.bytes(UInt64(next), 4); reply += message[4..<8]; reply += public1; reply += nothing
        reply += StrataBlake2s.hash(reply, key: StrataBlake2s.hash([UInt8]("mac1----".utf8) + [UInt8](peer.rawRepresentation)), size: 16)
        reply += [UInt8](repeating: 0, count: 16)
        let keys = StrataBlake2s.keys(chain, [], 2)
        sessions.insert(Session(id: next, other: Array(message[4..<8]), receive: keys[0], send: keys[1]), at: 0)
        sessions = Array(sessions.prefix(3))
        return reply
    }

    private mutating func turn(_ message: [UInt8]) -> [UInt8]? {
        let id = UInt32(truncatingIfNeeded: Self.number(message[4..<8])), count = Self.number(message[8..<16])
        guard let index = sessions.firstIndex(where: { $0.id == id }),
              var packet = try? Self.open(message[16...], SymmetricKey(data: sessions[index].receive), count, []) else { return nil }
        // Empty means the app only shows it is there. Everything but IPv4 is dropped.
        guard packet.count >= 20, packet[0] >> 4 == 4 else { return nil }
        for place in 12..<16 { packet.swapAt(place, place + 4) }
        let used = sessions[index].count
        sessions[index].count += 1
        guard let sealed = try? Self.seal(packet, SymmetricKey(data: sessions[index].send), used, []) else { return nil }
        var reply: [UInt8] = [4, 0, 0, 0]
        reply += sessions[index].other; reply += Self.bytes(used, 8); reply += sealed
        return reply
    }
}

/// Listens for the WireGuard app on this iPhone only.
final class StrataLoopback {
    static let shared = StrataLoopback()
    private let queue = DispatchQueue(label: "Omni.Loopback", qos: .userInitiated)
    private let closed = DispatchGroup()
    private var source: DispatchSourceRead?
    var running: Bool { queue.sync { source != nil } }
    private var peer: StrataWireGuardPeer?
    /// Starts over: iOS may have closed the socket while Omni was away. False if another app answers there already.
    @discardableResult func start(port: UInt16 = StrataWireGuardPeer.port) -> Bool {
        stop()
        // The old socket has to be gone before the port is free.
        _ = closed.wait(timeout: .now() + 1)
        return queue.sync {
            if peer == nil {
                peer = StrataWireGuardPeer()
                peer?.saved = try? Data(contentsOf: file)
                keep()
            }
            guard let socket = Self.socket(port: port) else { return false }
            let reader = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
            reader.setEventHandler { [weak self] in self?.read(socket) }
            closed.enter()
            reader.setCancelHandler { [closed] in close(socket); closed.leave() }
            reader.resume(); source = reader
            return true
        }
    }
    private var file: URL { FileManager.default.temporaryDirectory.appendingPathComponent("Omni.loopback") }
    private func keep() { try? peer?.saved?.write(to: file, options: .atomic) }
    func stop() { queue.sync { source?.cancel(); source = nil } }
    private func read(_ socket: Int32) {
        var buffer = [UInt8](repeating: 0, count: 65_536)
        // Everything that waits, at most a little at a time.
        for _ in 0..<64 {
            var from = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) { place in
                place.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(socket, &buffer, buffer.count, 0, $0, &length) }
            }
            if count < 0 {
                // iOS took the socket away. The next start opens a new one.
                if errno != EAGAIN && errno != EWOULDBLOCK && errno != EINTR { source?.cancel(); source = nil }
                return
            }
            guard let reply = peer?.answer(Array(buffer[..<count])) else { continue }
            if reply[0] == 2 { keep() }
            _ = withUnsafePointer(to: &from) { place in
                place.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(socket, reply, reply.count, 0, $0, length) }
            }
        }
    }
    /// A UDP socket that doesn't wait. Port 0 lets iOS choose.
    static func socket(address: String = "127.0.0.1", port: UInt16) -> Int32? {
        #if canImport(Darwin)
        let kind = SOCK_DGRAM
        #else
        let kind = Int32(SOCK_DGRAM.rawValue)
        #endif
        #if canImport(Darwin)
        let socket = Darwin.socket(AF_INET, kind, 0)
        #else
        let socket = Glibc.socket(AF_INET, kind, 0)
        #endif
        guard socket >= 0 else { return nil }
        _ = fcntl(socket, F_SETFL, fcntl(socket, F_GETFL) | O_NONBLOCK)
        var size = Int32(1 << 20)
        setsockopt(socket, SOL_SOCKET, SO_RCVBUF, &size, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(socket, SOL_SOCKET, SO_SNDBUF, &size, socklen_t(MemoryLayout<Int32>.size))
        var place = place(address, port)
        let bound = withUnsafePointer(to: &place) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(socket, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) } }
        guard bound == 0 else { close(socket); return nil }
        return socket
    }
    static func place(_ address: String, _ port: UInt16) -> sockaddr_in {
        var place = sockaddr_in()
        #if canImport(Darwin)
        place.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        place.sin_family = sa_family_t(AF_INET); place.sin_port = port.bigEndian
        place.sin_addr.s_addr = inet_addr(address)
        return place
    }
    /// Whether a packet sent to the device address really comes back, whichever VPN app is on.
    static func answers(_ device: String, within seconds: Double = 1) async -> Bool {
        guard let socket = socket(address: "0.0.0.0", port: 0) else { return false }
        defer { close(socket) }
        var own = sockaddr_in(), length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let named = withUnsafeMutablePointer(to: &own) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(socket, $0, &length) } }
        guard named == 0 else { return false }
        // Sender and receiver use the same port, so the swapped packet arrives here again.
        var target = place(device, UInt16(bigEndian: own.sin_port))
        let word = [UInt8](UUID().uuidString.utf8)
        let sent = withUnsafePointer(to: &target) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(socket, word, word.count, 0, $0, length) } }
        guard sent == word.count else { return false }
        let end = Date().addingTimeInterval(seconds)
        var buffer = [UInt8](repeating: 0, count: 128)
        while Date() < end, !Task.isCancelled {
            let count = recv(socket, &buffer, buffer.count, 0)
            if count == word.count, Array(buffer[..<count]) == word { return true }
            try? await Task.sleep(nanoseconds: 30_000_000)
        }
        return false
    }
}
