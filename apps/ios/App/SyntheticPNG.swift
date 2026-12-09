import Foundation

/// Tiny RGB PNGs for the sample library. No private photos are stored in the app or the repo.
enum SyntheticPNG {
    static func image(width: Int, height: Int, _ pixel: (Int, Int) -> (UInt8, UInt8, UInt8)) -> Data {
        var raw = Data()
        raw.reserveCapacity((width * 3 + 1) * height)
        for y in 0..<height {
            raw.append(0)
            for x in 0..<width {
                let (red, green, blue) = pixel(x, y)
                raw.append(red)
                raw.append(green)
                raw.append(blue)
            }
        }
        var png = Data([137, 80, 78, 71, 13, 10, 26, 10])
        var ihdr = Data()
        ihdr.append(be32(UInt32(width)))
        ihdr.append(be32(UInt32(height)))
        ihdr.append(contentsOf: [8, 2, 0, 0, 0])
        png.append(chunk("IHDR", ihdr))
        png.append(chunk("IDAT", zlibStore(raw)))
        png.append(chunk("IEND", Data()))
        return png
    }

    static func swatch(width: Int = 96, height: Int = 72, red: UInt8, green: UInt8, blue: UInt8, mark: String) -> Data {
        image(width: width, height: height) { x, y in
            let stripe = (x / 8 + y / 8) % 2 == 0
            let band = y < 10 || x < 6
            if band { return (255, 255, 255) }
            if stripe {
                return (UInt8(min(255, Int(red) + 28)), UInt8(min(255, Int(green) + 28)), UInt8(min(255, Int(blue) + 28)))
            }
            _ = mark
            return (red, green, blue)
        }
    }

    private static func chunk(_ type: String, _ data: Data) -> Data {
        var out = Data()
        out.append(be32(UInt32(data.count)))
        let typeData = Data(type.utf8)
        out.append(typeData)
        out.append(data)
        out.append(be32(crc32(typeData + data)))
        return out
    }

    private static func zlibStore(_ data: Data) -> Data {
        var out = Data([0x78, 0x01])
        let bytes = [UInt8](data)
        var offset = 0
        while offset < bytes.count || bytes.isEmpty && offset == 0 {
            let take = min(65535, bytes.count - offset)
            let final = offset + take >= bytes.count
            out.append(final ? 1 : 0)
            out.append(UInt8(take & 0xff))
            out.append(UInt8((take >> 8) & 0xff))
            let negated = take ^ 0xffff
            out.append(UInt8(negated & 0xff))
            out.append(UInt8((negated >> 8) & 0xff))
            if take > 0 { out.append(contentsOf: bytes[offset..<(offset + take)]) }
            offset += take
            if bytes.isEmpty || offset >= bytes.count { break }
        }
        out.append(be32(adler32(data)))
        return out
    }

    private static func adler32(_ data: Data) -> UInt32 {
        var a: UInt32 = 1
        var b: UInt32 = 0
        for byte in data {
            a = (a + UInt32(byte)) % 65521
            b = (b + a) % 65521
        }
        return (b << 16) | a
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xffff_ffff
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                let mask = (crc & 1) == 1 ? UInt32(0xedb8_8320) : 0
                crc = (crc >> 1) ^ mask
            }
        }
        return crc ^ 0xffff_ffff
    }

    private static func be32(_ value: UInt32) -> Data {
        var big = value.bigEndian
        return Data(bytes: &big, count: 4)
    }
}
