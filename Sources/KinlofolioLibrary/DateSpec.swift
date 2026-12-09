import Foundation

public enum DatePrecision: String, Codable, CaseIterable, Sendable {
    case second, minute, hour, day, month, season, year, decade, century, unknown

    /// A day or finer, as opposed to a month, season, year, decade or century.
    public var isDayOrFiner: Bool {
        switch self {
        case .second, .minute, .hour, .day: return true
        case .month, .season, .year, .decade, .century, .unknown: return false
        }
    }
}

public enum DateCertainty: String, Codable, Sendable {
    case exact, approximate, uncertain
}

public enum DateOrigin: String, Codable, Sendable {
    case user, exif, xmp, filename, fileTimes, importTime, inferred
}

/// Northern-hemisphere meteorological seasons. EDTF codes 21...24.
public enum Season: Int, Codable, CaseIterable, Hashable, Sendable {
    case spring = 21
    case summer = 22
    case autumn = 23
    case winter = 24

    public var englishName: String {
        switch self {
        case .spring: return "Spring"
        case .summer: return "Summer"
        case .autumn: return "Autumn"
        case .winter: return "Winter"
        }
    }
}

/// An inclusive start and exclusive end, plus how the interval should be shown.
/// Instants are floating wall-clock microseconds encoded as if they were UTC.
/// Camera offsets are recorded and never applied, so a photo does not jump a day.
public struct DateSpec: Equatable, Hashable, Sendable, Codable {
    public var startMicros: Int64
    public var endMicros: Int64
    public var precision: DatePrecision
    public var certainty: DateCertainty
    public var label: String?
    public var tzOffsetMinutes: Int?
    public var origin: DateOrigin

    public init(startMicros: Int64, endMicros: Int64, precision: DatePrecision, certainty: DateCertainty,
                label: String? = nil, tzOffsetMinutes: Int? = nil, origin: DateOrigin) {
        self.startMicros = startMicros
        self.endMicros = endMicros
        self.precision = precision
        self.certainty = certainty
        self.label = label
        self.tzOffsetMinutes = tzOffsetMinutes
        self.origin = origin
    }

    public var midpointMicros: Int64 {
        startMicros + (endMicros - startMicros) / 2
    }

    public var needsBetterDate: Bool {
        switch origin {
        case .filename, .fileTimes, .importTime, .inferred:
            return true
        case .user, .exif, .xmp:
            return certainty != .exact || !precision.isDayOrFiner
        }
    }

    public func overlaps(_ other: DateSpec) -> Bool {
        startMicros < other.endMicros && endMicros > other.startMicros
    }

    public func contains(_ other: DateSpec) -> Bool {
        startMicros <= other.startMicros && endMicros >= other.endMicros
    }

    public func isWithin(_ other: DateSpec) -> Bool {
        other.contains(self)
    }

    public var isSingleBucket: Bool {
        guard let natural = Self.naturalEnd(startMicros: startMicros, precision: precision) else { return false }
        return natural == endMicros
    }

    /// English summary using the stored wall-clock components. A verbatim `label` wins.
    /// User, EXIF and filename dates are floating and are not shifted into a time zone.
    public var displayText: String {
        formatted(start: CivilCalendar.parts(micros: startMicros),
                  end: isSingleBucket ? nil : CivilCalendar.parts(micros: max(startMicros, endMicros - 1)))
    }

    /// Components an editor should show. Import and file instants use `timeZone`.
    /// Floating dates use the stored wall-clock components, the same ones as `displayText`.
    public func editingParts(in timeZone: TimeZone = .current) -> CivilCalendar.Parts {
        switch origin {
        case .importTime, .fileTimes:
            return Self.zonedParts(unixMicros: startMicros, timeZone: timeZone)
        default:
            return CivilCalendar.parts(micros: startMicros)
        }
    }

    /// Import and file-system instants are real UTC moments and are shown in `timeZone`.
    /// Floating dates (user, EXIF, filename, seasons, decades) keep `displayText`.
    public func displayText(in timeZone: TimeZone) -> String {
        switch origin {
        case .importTime, .fileTimes:
            let start = Self.zonedParts(unixMicros: startMicros, timeZone: timeZone)
            let end = isSingleBucket ? nil : Self.zonedParts(unixMicros: max(startMicros, endMicros - 1), timeZone: timeZone)
            return formatted(start: start, end: end)
        default:
            return displayText
        }
    }

    private func formatted(start: CivilCalendar.Parts, end: CivilCalendar.Parts?) -> String {
        if let label, !label.isEmpty { return label }
        let left = Self.describe(start, precision: precision)
        let base: String
        if let end {
            let right = Self.describe(end, precision: precision)
            base = left == right ? left : "\(left) – \(right)"
        } else {
            base = left
        }
        switch certainty {
        case .exact: return base
        case .approximate: return "circa \(base)"
        case .uncertain: return "\(base)?"
        }
    }

    public var edtf: String { EDTF.format(self) }

    public static func second(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int,
                               certainty: DateCertainty = .exact, label: String? = nil,
                               tzOffsetMinutes: Int? = nil, origin: DateOrigin = .user) -> DateSpec? {
        guard let start = CivilCalendar.microseconds(year: year, month: month, day: day, hour: hour, minute: minute, second: second) else {
            return nil
        }
        return DateSpec(startMicros: start, endMicros: start + CivilCalendar.microsPerSecond, precision: .second,
                         certainty: certainty, label: label, tzOffsetMinutes: tzOffsetMinutes, origin: origin)
    }

    public static func day(year: Int, month: Int, day: Int, certainty: DateCertainty = .exact,
                            label: String? = nil, tzOffsetMinutes: Int? = nil, origin: DateOrigin = .user) -> DateSpec? {
        guard let start = CivilCalendar.microseconds(year: year, month: month, day: day) else { return nil }
        return DateSpec(startMicros: start, endMicros: start + CivilCalendar.microsPerDay, precision: .day,
                         certainty: certainty, label: label, tzOffsetMinutes: tzOffsetMinutes, origin: origin)
    }

    public static func month(year: Int, month: Int, certainty: DateCertainty = .exact,
                              label: String? = nil, origin: DateOrigin = .user) -> DateSpec? {
        guard let start = CivilCalendar.microseconds(year: year, month: month, day: 1) else { return nil }
        let nextYear = month == 12 ? year + 1 : year
        let nextMonth = month == 12 ? 1 : month + 1
        guard let end = CivilCalendar.microseconds(year: nextYear, month: nextMonth, day: 1) else { return nil }
        return DateSpec(startMicros: start, endMicros: end, precision: .month, certainty: certainty, label: label, origin: origin)
    }

    public static func year(_ year: Int, certainty: DateCertainty = .exact, label: String? = nil, origin: DateOrigin = .user) -> DateSpec? {
        guard let start = CivilCalendar.microseconds(year: year, month: 1, day: 1),
              let end = CivilCalendar.microseconds(year: year + 1, month: 1, day: 1) else { return nil }
        return DateSpec(startMicros: start, endMicros: end, precision: .year, certainty: certainty, label: label, origin: origin)
    }

    /// Meteorological season in the northern hemisphere: summer is 1 Jun–1 Sep.
    public static func season(year: Int, season: Season, certainty: DateCertainty = .exact,
                               label: String? = nil, origin: DateOrigin = .user) -> DateSpec? {
        let (month, endYear, endMonth): (Int, Int, Int)
        switch season {
        case .spring: (month, endYear, endMonth) = (3, year, 6)
        case .summer: (month, endYear, endMonth) = (6, year, 9)
        case .autumn: (month, endYear, endMonth) = (9, year, 12)
        case .winter: (month, endYear, endMonth) = (12, year + 1, 3)
        }
        guard let start = CivilCalendar.microseconds(year: year, month: month, day: 1),
              let end = CivilCalendar.microseconds(year: endYear, month: endMonth, day: 1) else { return nil }
        return DateSpec(startMicros: start, endMicros: end, precision: .season, certainty: certainty, label: label, origin: origin)
    }

    /// The ten-year block that contains `year`, such as 1970–1979 for 1975. `197X` in EDTF.
    public static func decade(containing year: Int, certainty: DateCertainty = .exact,
                               label: String? = nil, origin: DateOrigin = .user) -> DateSpec? {
        guard (1...9999).contains(year) else { return nil }
        let startYear = (year / 10) * 10
        guard let start = CivilCalendar.microseconds(year: startYear, month: 1, day: 1),
              let end = CivilCalendar.microseconds(year: startYear + 10, month: 1, day: 1) else { return nil }
        return DateSpec(startMicros: start, endMicros: end, precision: .decade, certainty: certainty, label: label, origin: origin)
    }

    /// The hundred-year EDTF block, such as 1900–1999 (`19XX`), not an ordinal century.
    public static func centuryBlock(containing year: Int, certainty: DateCertainty = .exact,
                                     label: String? = nil, origin: DateOrigin = .user) -> DateSpec? {
        guard (1...9999).contains(year) else { return nil }
        let startYear = (year / 100) * 100
        guard startYear >= 1, let start = CivilCalendar.microseconds(year: startYear, month: 1, day: 1),
              let end = CivilCalendar.microseconds(year: startYear + 100, month: 1, day: 1) else { return nil }
        return DateSpec(startMicros: start, endMicros: end, precision: .century, certainty: certainty, label: label, origin: origin)
    }

    /// A user range. `endInclusive` contributes its exclusive end, so July–September is three months.
    public static func range(from start: DateSpec, through endInclusive: DateSpec, label: String?,
                              certainty: DateCertainty = .exact, origin: DateOrigin = .user) -> DateSpec? {
        guard endInclusive.endMicros > start.startMicros else { return nil }
        return DateSpec(startMicros: start.startMicros, endMicros: endInclusive.endMicros,
                         precision: coarser(start.precision, endInclusive.precision),
                         certainty: certainty, label: label, origin: origin)
    }

    public static func coarser(_ a: DatePrecision, _ b: DatePrecision) -> DatePrecision {
        let rank: [DatePrecision: Int] = [
            .second: 0, .minute: 1, .hour: 2, .day: 3, .month: 4, .season: 5,
            .year: 6, .decade: 7, .century: 8, .unknown: 9
        ]
        return (rank[a] ?? 0) >= (rank[b] ?? 0) ? a : b
    }

    static func naturalEnd(startMicros: Int64, precision: DatePrecision) -> Int64? {
        let parts = CivilCalendar.parts(micros: startMicros)
        switch precision {
        case .second:
            return startMicros + CivilCalendar.microsPerSecond
        case .minute:
            return startMicros + CivilCalendar.microsPerMinute
        case .hour:
            return startMicros + CivilCalendar.microsPerHour
        case .day:
            return startMicros + CivilCalendar.microsPerDay
        case .month:
            return month(year: parts.year, month: parts.month)?.endMicros
        case .season:
            guard let season = seasonContaining(month: parts.month) else { return nil }
            let year = season == .winter && parts.month < 12 ? parts.year - 1 : parts.year
            return self.season(year: year, season: season)?.endMicros
        case .year:
            return year(parts.year)?.endMicros
        case .decade:
            return decade(containing: parts.year)?.endMicros
        case .century:
            return centuryBlock(containing: parts.year)?.endMicros
        case .unknown:
            return nil
        }
    }

    public static func seasonContaining(month: Int) -> Season? {
        switch month {
        case 3, 4, 5: return .spring
        case 6, 7, 8: return .summer
        case 9, 10, 11: return .autumn
        case 12, 1, 2: return .winter
        default: return nil
        }
    }

    static func zonedParts(unixMicros: Int64, timeZone: TimeZone) -> CivilCalendar.Parts {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let date = Date(timeIntervalSince1970: Double(unixMicros) / Double(CivilCalendar.microsPerSecond))
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return CivilCalendar.Parts(year: components.year ?? 1970, month: components.month ?? 1, day: components.day ?? 1,
                                    hour: components.hour ?? 0, minute: components.minute ?? 0, second: components.second ?? 0)
    }

    static func describe(_ parts: CivilCalendar.Parts, precision: DatePrecision) -> String {
        switch precision {
        case .second:
            return "\(parts.day) \(shortMonth(parts.month)) \(parts.year), \(two(parts.hour)):\(two(parts.minute)):\(two(parts.second))"
        case .minute:
            return "\(parts.day) \(shortMonth(parts.month)) \(parts.year), \(two(parts.hour)):\(two(parts.minute))"
        case .hour:
            return "\(parts.day) \(shortMonth(parts.month)) \(parts.year), \(two(parts.hour)):00"
        case .day:
            return "\(parts.day) \(shortMonth(parts.month)) \(parts.year)"
        case .month:
            return "\(fullMonth(parts.month)) \(parts.year)"
        case .season:
            let season = seasonContaining(month: parts.month) ?? .summer
            let year = season == .winter && parts.month < 12 ? parts.year - 1 : parts.year
            return "\(season.englishName) \(year)"
        case .year:
            return "\(parts.year)"
        case .decade:
            return "\((parts.year / 10) * 10)s"
        case .century:
            return "\((parts.year / 100) * 100)s"
        case .unknown:
            return "Unknown date"
        }
    }

    private static func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }

    private static func shortMonth(_ month: Int) -> String {
        ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][month - 1]
    }

    private static func fullMonth(_ month: Int) -> String {
        ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"][month - 1]
    }
}

public enum EffectiveDate {
    /// user, then EXIF, then XMP, then filename, then file time, then import time.
    public static func choose(user: DateSpec?, exif: DateSpec?, xmp: DateSpec?, filename: DateSpec?,
                               fileTime: DateSpec?, importTime: DateSpec?) -> DateSpec? {
        user ?? exif ?? xmp ?? filename ?? fileTime ?? importTime
    }
}
