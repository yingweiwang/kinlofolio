import Foundation

/// A Kinlofolio subset of Library of Congress EDTF.
/// Intervals are inclusive at each end's precision. `DateSpec.endMicros` stays exclusive.
/// Seasons use codes 21 spring, 22 summer, 23 autumn, 24 winter.
/// `~` marks approximate and `?` marks uncertain. If both appear, approximate wins.
/// Full EDTF level 2 is not claimed.
public enum EDTF {
    public struct ParseError: Error, Equatable, CustomStringConvertible {
        public var text: String
        public var description: String { "Invalid EDTF \"\(text)\"" }
    }

    public static func format(_ spec: DateSpec) -> String {
        let prefix = spec.certainty == .approximate ? "~" : ""
        let suffix = spec.certainty == .uncertain ? "?" : ""
        if spec.isSingleBucket, let single = formatSingle(micros: spec.startMicros, precision: spec.precision) {
            return prefix + single + suffix
        }
        let last = max(spec.startMicros, spec.endMicros - 1)
        let left = formatSingle(micros: spec.startMicros, precision: spec.precision) ?? "unknown"
        let right = formatSingle(micros: last, precision: spec.precision) ?? "unknown"
        if left == right { return prefix + left + suffix }
        return prefix + left + "/" + right + suffix
    }

    public static func parse(_ text: String, origin: DateOrigin = .user) throws -> DateSpec {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw ParseError(text: text) }
        let approximate = trimmed.contains("~")
        let uncertain = trimmed.contains("?")
        let certainty: DateCertainty = approximate ? .approximate : (uncertain ? .uncertain : .exact)
        let stripped = trimmed.filter { $0 != "~" && $0 != "?" }
        if let slash = stripped.firstIndex(of: "/") {
            let leftText = String(stripped[..<slash])
            let rightText = String(stripped[stripped.index(after: slash)...])
            guard let left = parseSingle(leftText, origin: origin, certainty: .exact),
                  let right = parseSingle(rightText, origin: origin, certainty: .exact),
                  right.endMicros > left.startMicros else {
                throw ParseError(text: text)
            }
            return DateSpec(startMicros: left.startMicros, endMicros: right.endMicros,
                             precision: DateSpec.coarser(left.precision, right.precision),
                             certainty: certainty, origin: origin)
        }
        guard var single = parseSingle(stripped, origin: origin, certainty: certainty) else {
            throw ParseError(text: text)
        }
        single.certainty = certainty
        return single
    }

    static func formatSingle(micros: Int64, precision: DatePrecision) -> String? {
        let parts = CivilCalendar.parts(micros: micros)
        switch precision {
        case .second:
            return String(format: "%04d-%02d-%02dT%02d:%02d:%02d", parts.year, parts.month, parts.day, parts.hour, parts.minute, parts.second)
        case .minute:
            return String(format: "%04d-%02d-%02dT%02d:%02d", parts.year, parts.month, parts.day, parts.hour, parts.minute)
        case .hour:
            return String(format: "%04d-%02d-%02dT%02d", parts.year, parts.month, parts.day, parts.hour)
        case .day:
            return String(format: "%04d-%02d-%02d", parts.year, parts.month, parts.day)
        case .month:
            return String(format: "%04d-%02d", parts.year, parts.month)
        case .year:
            return String(format: "%04d", parts.year)
        case .season:
            guard let season = DateSpec.seasonContaining(month: parts.month) else { return nil }
            let year = season == .winter && parts.month < 12 ? parts.year - 1 : parts.year
            return String(format: "%04d-%02d", year, season.rawValue)
        case .decade:
            return String(format: "%03dX", (parts.year / 10))
        case .century:
            return String(format: "%02dXX", parts.year / 100)
        case .unknown:
            return nil
        }
    }

    static func parseSingle(_ text: String, origin: DateOrigin, certainty: DateCertainty) -> DateSpec? {
        if text.count == 4, text.hasSuffix("XX"), let century = Int(text.prefix(2)) {
            return DateSpec.centuryBlock(containing: century * 100, certainty: certainty, origin: origin)
        }
        if text.count == 4, text.hasSuffix("X"), let prefix = Int(text.prefix(3)) {
            return DateSpec.decade(containing: prefix * 10, certainty: certainty, origin: origin)
        }
        let pieces = text.split(separator: "T", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
        guard let datePart = pieces.first, !datePart.isEmpty else { return nil }
        let dateBits = datePart.split(separator: "-").map(String.init)
        guard let year = Int(dateBits[0]), (1...9999).contains(year) else { return nil }
        if dateBits.count == 2, dateBits[1].count == 2, let code = Int(dateBits[1]), let season = Season(rawValue: code), pieces.count == 1 {
            return DateSpec.season(year: year, season: season, certainty: certainty, origin: origin)
        }
        if dateBits.count == 1, pieces.count == 1 {
            return DateSpec.year(year, certainty: certainty, origin: origin)
        }
        guard dateBits.count >= 2, let month = Int(dateBits[1]), (1...12).contains(month) else { return nil }
        if dateBits.count == 2, pieces.count == 1 {
            return DateSpec.month(year: year, month: month, certainty: certainty, origin: origin)
        }
        guard dateBits.count == 3, let day = Int(dateBits[2]) else { return nil }
        if pieces.count == 1 {
            return DateSpec.day(year: year, month: month, day: day, certainty: certainty, origin: origin)
        }
        let timeBits = pieces[1].split(separator: ":").map(String.init)
        guard let hour = Int(timeBits[0]), (0...23).contains(hour) else { return nil }
        if timeBits.count == 1 {
            guard let start = CivilCalendar.microseconds(year: year, month: month, day: day, hour: hour) else { return nil }
            return DateSpec(startMicros: start, endMicros: start + CivilCalendar.microsPerHour, precision: .hour,
                             certainty: certainty, origin: origin)
        }
        guard timeBits.count >= 2, let minute = Int(timeBits[1]), (0...59).contains(minute) else { return nil }
        if timeBits.count == 2 {
            guard let start = CivilCalendar.microseconds(year: year, month: month, day: day, hour: hour, minute: minute) else { return nil }
            return DateSpec(startMicros: start, endMicros: start + CivilCalendar.microsPerMinute, precision: .minute,
                             certainty: certainty, origin: origin)
        }
        guard let second = Int(timeBits[2]), (0...59).contains(second) else { return nil }
        return DateSpec.second(year: year, month: month, day: day, hour: hour, minute: minute, second: second,
                                certainty: certainty, origin: origin)
    }
}
