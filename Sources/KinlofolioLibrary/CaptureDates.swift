import Foundation

public enum CaptureDateParser {
    /// EXIF `DateTimeOriginal`, `yyyy:MM:dd HH:mm:ss`, optional fractional seconds.
    /// The offset is stored and not applied. Missing fields return nil.
    public static func exif(_ text: String, offset: String? = nil, origin: DateOrigin = .exif) -> DateSpec? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let halves = trimmed.split(separator: " ", maxSplits: 1).map(String.init)
        guard halves.count == 2 else { return nil }
        let date = halves[0].split(separator: ":").map(String.init)
        guard date.count == 3, let year = Int(date[0]), let month = Int(date[1]), let day = Int(date[2]) else { return nil }
        let clock = halves[1].split(separator: ".").first.map(String.init) ?? halves[1]
        let time = clock.split(separator: ":").map(String.init)
        guard time.count >= 3, let hour = Int(time[0]), let minute = Int(time[1]), let second = Int(time[2]) else { return nil }
        return DateSpec.second(year: year, month: month, day: day, hour: hour, minute: minute, second: second,
                                tzOffsetMinutes: offsetMinutes(offset), origin: origin)
    }

    /// `+08:00`, `-05:30`, or `Z`.
    public static func offsetMinutes(_ text: String?) -> Int? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed == "Z" { return 0 }
        guard trimmed.count >= 5, trimmed.first == "+" || trimmed.first == "-" else { return nil }
        let sign = trimmed.first == "-" ? -1 : 1
        let body = trimmed.dropFirst()
        let parts = body.split(separator: ":")
        guard let hours = Int(parts[0]) else { return nil }
        let minutes = parts.count > 1 ? Int(parts[1]) ?? 0 : 0
        return sign * (hours * 60 + minutes)
    }

    /// Filename patterns such as `IMG_20190714_153045`, `Scan_1985` and `1985-07-14`.
    /// The result is uncertain and never outranks EXIF.
    public static func filename(_ name: String) -> DateSpec? {
        let stem: String
        if let dot = name.lastIndex(of: "."), dot != name.startIndex {
            stem = String(name[..<dot])
        } else {
            stem = name
        }
        let chars = Array(stem)
        var index = 0
        var dayFallback: DateSpec?
        while index < chars.count {
            if chars[index].isNumber {
                var end = index
                while end < chars.count, chars[end].isNumber { end += 1 }
                let run = String(chars[index..<end])
                if run.count == 14, let parsed = compact(run) { return parsed }
                if run.count == 8 {
                    var timeStart = end
                    while timeStart < chars.count, !chars[timeStart].isNumber { timeStart += 1 }
                    if timeStart < chars.count, timeStart - end <= 2 {
                        var timeEnd = timeStart
                        while timeEnd < chars.count, chars[timeEnd].isNumber { timeEnd += 1 }
                        let time = String(chars[timeStart..<timeEnd])
                        if time.count == 6, let parsed = compact(run + time) { return parsed }
                    }
                    if dayFallback == nil { dayFallback = compact(run) }
                }
                index = end
            } else {
                index += 1
            }
        }
        if let dayFallback { return dayFallback }
        if let iso = isoDay(stem) { return iso }
        if let year = bareYear(stem) { return year }
        return nil
    }

    private static func compact(_ run: String) -> DateSpec? {
        let chars = Array(run)
        func number(_ range: Range<Int>) -> Int? {
            Int(String(chars[range]))
        }
        guard let year = number(0..<4), let month = number(4..<6), let day = number(6..<8) else { return nil }
        if run.count == 14, let hour = number(8..<10), let minute = number(10..<12), let second = number(12..<14) {
            return DateSpec.second(year: year, month: month, day: day, hour: hour, minute: minute, second: second,
                                    certainty: .uncertain, origin: .filename)
        }
        return DateSpec.day(year: year, month: month, day: day, certainty: .uncertain, origin: .filename)
    }

    private static func isoDay(_ stem: String) -> DateSpec? {
        let pattern = stem.split(whereSeparator: { !$0.isNumber && $0 != "-" }).map(String.init)
        for token in pattern {
            let bits = token.split(separator: "-").map(String.init)
            guard bits.count == 3, bits[0].count == 4, bits[1].count == 2, bits[2].count == 2,
                  let year = Int(bits[0]), let month = Int(bits[1]), let day = Int(bits[2]) else { continue }
            if let date = DateSpec.day(year: year, month: month, day: day, certainty: .uncertain, origin: .filename) {
                return date
            }
        }
        return nil
    }

    private static func bareYear(_ stem: String) -> DateSpec? {
        var current = ""
        var years: [Int] = []
        func flush() {
            if current.count == 4, let year = Int(current), (1800...2100).contains(year) {
                years.append(year)
            }
            current = ""
        }
        for character in stem {
            if character.isNumber {
                current.append(character)
            } else {
                flush()
            }
        }
        flush()
        guard years.count == 1, let year = years.first else { return nil }
        return DateSpec.year(year, certainty: .uncertain, origin: .filename)
    }
}
