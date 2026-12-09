import Foundation

/// SHA-256 (FIPS 180-4) for local duplicate detection.
/// This is a content hash, not an encryption primitive and not a cipher.
public struct SHA256Hasher: Sendable {
    private var state: [UInt32] = [
        0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
        0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
    ]
    private var buffer = [UInt8](repeating: 0, count: 64)
    private var bufferCount = 0
    private var bitCount: UInt64 = 0
    private var finished = false

    public init() {}

    public mutating func update(_ data: Data) {
        precondition(!finished)
        data.withUnsafeBytes { raw in
            guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var offset = 0
            let count = raw.count
            while offset < count {
                let space = 64 - bufferCount
                let take = min(space, count - offset)
                for i in 0..<take {
                    buffer[bufferCount + i] = base[offset + i]
                }
                bufferCount += take
                offset += take
                if bufferCount == 64 {
                    compress(buffer)
                    bitCount &+= 512
                    bufferCount = 0
                }
            }
        }
    }

    public mutating func finalize() -> Data {
        precondition(!finished)
        finished = true
        let totalBits = bitCount &+ UInt64(bufferCount) * 8
        buffer[bufferCount] = 0x80
        bufferCount += 1
        if bufferCount > 56 {
            while bufferCount < 64 {
                buffer[bufferCount] = 0
                bufferCount += 1
            }
            compress(buffer)
            bufferCount = 0
        }
        while bufferCount < 56 {
            buffer[bufferCount] = 0
            bufferCount += 1
        }
        for shift in stride(from: 56, through: 0, by: -8) {
            buffer[bufferCount] = UInt8((totalBits >> UInt64(shift)) & 0xff)
            bufferCount += 1
        }
        compress(buffer)
        var out = Data(count: 32)
        for i in 0..<8 {
            let word = state[i]
            out[i * 4] = UInt8((word >> 24) & 0xff)
            out[i * 4 + 1] = UInt8((word >> 16) & 0xff)
            out[i * 4 + 2] = UInt8((word >> 8) & 0xff)
            out[i * 4 + 3] = UInt8(word & 0xff)
        }
        return out
    }

    public static func digest(_ data: Data) -> Data {
        var hasher = SHA256Hasher()
        hasher.update(data)
        return hasher.finalize()
    }

    private mutating func compress(_ block: [UInt8]) {
        var w = [UInt32](repeating: 0, count: 64)
        for i in 0..<16 {
            let j = i * 4
            w[i] = (UInt32(block[j]) << 24) | (UInt32(block[j + 1]) << 16) | (UInt32(block[j + 2]) << 8) | UInt32(block[j + 3])
        }
        for i in 16..<64 {
            let s0 = rotate(w[i - 15], 7) ^ rotate(w[i - 15], 18) ^ (w[i - 15] >> 3)
            let s1 = rotate(w[i - 2], 17) ^ rotate(w[i - 2], 19) ^ (w[i - 2] >> 10)
            w[i] = w[i - 16] &+ s0 &+ w[i - 7] &+ s1
        }
        var a = state[0], b = state[1], c = state[2], d = state[3]
        var e = state[4], f = state[5], g = state[6], h = state[7]
        for i in 0..<64 {
            let s1 = rotate(e, 6) ^ rotate(e, 11) ^ rotate(e, 25)
            let ch = (e & f) ^ ((~e) & g)
            let temp1 = h &+ s1 &+ ch &+ Self.k[i] &+ w[i]
            let s0 = rotate(a, 2) ^ rotate(a, 13) ^ rotate(a, 22)
            let maj = (a & b) ^ (a & c) ^ (b & c)
            let temp2 = s0 &+ maj
            h = g
            g = f
            f = e
            e = d &+ temp1
            d = c
            c = b
            b = a
            a = temp1 &+ temp2
        }
        state[0] &+= a
        state[1] &+= b
        state[2] &+= c
        state[3] &+= d
        state[4] &+= e
        state[5] &+= f
        state[6] &+= g
        state[7] &+= h
    }

    private func rotate(_ value: UInt32, _ bits: UInt32) -> UInt32 {
        (value >> bits) | (value << (32 - bits))
    }

    private static let k: [UInt32] = [
        0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
        0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
        0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
        0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
        0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
        0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
        0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
        0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
    ]
}

enum SHA1 {
    static func digest(_ data: Data) -> [UInt8] {
        var h0: UInt32 = 0x67452301
        var h1: UInt32 = 0xEFCDAB89
        var h2: UInt32 = 0x98BADCFE
        var h3: UInt32 = 0x10325476
        var h4: UInt32 = 0xC3D2E1F0
        var message = [UInt8](data)
        let bitLength = UInt64(message.count) * 8
        message.append(0x80)
        while (message.count % 64) != 56 {
            message.append(0)
        }
        for shift in stride(from: 56, through: 0, by: -8) {
            message.append(UInt8((bitLength >> UInt64(shift)) & 0xff))
        }
        for chunk in stride(from: 0, to: message.count, by: 64) {
            var w = [UInt32](repeating: 0, count: 80)
            for i in 0..<16 {
                let j = chunk + i * 4
                w[i] = (UInt32(message[j]) << 24) | (UInt32(message[j + 1]) << 16) | (UInt32(message[j + 2]) << 8) | UInt32(message[j + 3])
            }
            for i in 16..<80 {
                w[i] = rotate(w[i - 3] ^ w[i - 8] ^ w[i - 14] ^ w[i - 16], 1)
            }
            var a = h0, b = h1, c = h2, d = h3, e = h4
            for i in 0..<80 {
                let f: UInt32
                let k: UInt32
                switch i {
                case 0..<20:
                    f = (b & c) | ((~b) & d)
                    k = 0x5A827999
                case 20..<40:
                    f = b ^ c ^ d
                    k = 0x6ED9EBA1
                case 40..<60:
                    f = (b & c) | (b & d) | (c & d)
                    k = 0x8F1BBCDC
                default:
                    f = b ^ c ^ d
                    k = 0xCA62C1D6
                }
                let temp = rotate(a, 5) &+ f &+ e &+ k &+ w[i]
                e = d
                d = c
                c = rotate(b, 30)
                b = a
                a = temp
            }
            h0 &+= a
            h1 &+= b
            h2 &+= c
            h3 &+= d
            h4 &+= e
        }
        return wordsToBytes([h0, h1, h2, h3, h4])
    }

    private static func rotate(_ value: UInt32, _ bits: UInt32) -> UInt32 {
        (value << bits) | (value >> (32 - bits))
    }

    private static func wordsToBytes(_ words: [UInt32]) -> [UInt8] {
        var out: [UInt8] = []
        out.reserveCapacity(20)
        for word in words {
            out.append(UInt8((word >> 24) & 0xff))
            out.append(UInt8((word >> 16) & 0xff))
            out.append(UInt8((word >> 8) & 0xff))
            out.append(UInt8(word & 0xff))
        }
        return out
    }
}

public enum Hex {
    public static func encode(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    public static func decode(_ text: String) -> Data? {
        let cleaned = text.lowercased()
        guard cleaned.count % 2 == 0, !cleaned.isEmpty || text.isEmpty else { return nil }
        if cleaned.isEmpty { return Data() }
        var out = Data(capacity: cleaned.count / 2)
        var index = cleaned.startIndex
        while index < cleaned.endIndex {
            let next = cleaned.index(index, offsetBy: 2)
            guard let byte = UInt8(cleaned[index..<next], radix: 16) else { return nil }
            out.append(byte)
            index = next
        }
        return out
    }
}

public enum ContentHash {
    public static func sha256(_ data: Data) -> Data {
        SHA256Hasher.digest(data)
    }

    public static func sha256Hex(_ data: Data) -> String {
        Hex.encode(sha256(data))
    }
}

/// RFC 4122 name-based UUID, version 5 (SHA-1). Used for deterministic tag ids.
public enum UUIDv5 {
    public static func make(namespace: UUID, name: String) -> UUID {
        let fields = namespace.uuid
        var data = Data([
            fields.0, fields.1, fields.2, fields.3,
            fields.4, fields.5, fields.6, fields.7,
            fields.8, fields.9, fields.10, fields.11,
            fields.12, fields.13, fields.14, fields.15
        ])
        data.append(contentsOf: name.utf8)
        var digest = SHA1.digest(data)
        digest[6] = (digest[6] & 0x0f) | 0x50
        digest[8] = (digest[8] & 0x3f) | 0x80
        return UUID(uuid: (
            digest[0], digest[1], digest[2], digest[3],
            digest[4], digest[5], digest[6], digest[7],
            digest[8], digest[9], digest[10], digest[11],
            digest[12], digest[13], digest[14], digest[15]
        ))
    }
}

public extension UUID {
    /// Lowercase RFC string used in the catalog and in operation JSON.
    var storageString: String { uuidString.lowercased() }
}
