import Foundation

/// Proleptic Gregorian dates as integer microseconds.
/// Day counts use Howard Hinnant's public-domain civil calendar algorithm.
/// Year 0 and negative years are rejected. There is no lunar calendar.
public enum CivilCalendar {
    public static let microsPerSecond: Int64 = 1_000_000
    public static let microsPerMinute: Int64 = 60 * microsPerSecond
    public static let microsPerHour: Int64 = 60 * microsPerMinute
    public static let microsPerDay: Int64 = 24 * microsPerHour

    public struct Parts: Equatable, Sendable {
        public var year: Int
        public var month: Int
        public var day: Int
        public var hour: Int
        public var minute: Int
        public var second: Int

        public init(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0, second: Int = 0) {
            self.year = year
            self.month = month
            self.day = day
            self.hour = hour
            self.minute = minute
            self.second = second
        }
    }

    public static func isLeapYear(_ year: Int) -> Bool {
        (year % 4 == 0 && year % 100 != 0) || (year % 400 == 0)
    }

    public static func daysInMonth(year: Int, month: Int) -> Int {
        switch month {
        case 1, 3, 5, 7, 8, 10, 12: return 31
        case 4, 6, 9, 11: return 30
        case 2: return isLeapYear(year) ? 29 : 28
        default: return 0
        }
    }

    public static func isValid(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0, second: Int = 0) -> Bool {
        guard (1...9999).contains(year), (1...12).contains(month) else { return false }
        guard (1...daysInMonth(year: year, month: month)).contains(day) else { return false }
        guard (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second) else { return false }
        return true
    }

    /// Days since 1970-01-01. Preconditions: a valid civil Y-M-D.
    public static func daysSinceUnixEpoch(year: Int, month: Int, day: Int) -> Int {
        var y = year
        let m = month
        y -= m <= 2 ? 1 : 0
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146097 + doe - 719468
    }

    public static func civil(daysSinceUnixEpoch z0: Int) -> (year: Int, month: Int, day: Int) {
        let z = z0 + 719468
        let era = (z >= 0 ? z : z - 146096) / 146097
        let doe = z - era * 146097
        let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        let y = yoe + era * 400
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp + (mp < 10 ? 3 : -9)
        return (y + (m <= 2 ? 1 : 0), m, d)
    }

    public static func microseconds(year: Int, month: Int, day: Int, hour: Int = 0, minute: Int = 0, second: Int = 0) -> Int64? {
        guard isValid(year: year, month: month, day: day, hour: hour, minute: minute, second: second) else { return nil }
        let days = daysSinceUnixEpoch(year: year, month: month, day: day)
        return Int64(days) * microsPerDay
            + Int64(hour) * microsPerHour
            + Int64(minute) * microsPerMinute
            + Int64(second) * microsPerSecond
    }

    public static func parts(micros: Int64) -> Parts {
        let days = floorDiv(micros, microsPerDay)
        let tod = micros - days * microsPerDay
        let hour = Int(tod / microsPerHour)
        let afterHour = tod % microsPerHour
        let minute = Int(afterHour / microsPerMinute)
        let second = Int((afterHour % microsPerMinute) / microsPerSecond)
        let civil = civil(daysSinceUnixEpoch: Int(days))
        return Parts(year: civil.year, month: civil.month, day: civil.day, hour: hour, minute: minute, second: second)
    }

    /// Unix day number containing this instant. Uses floor division so pre-1970 dates stay correct.
    public static func unixDay(micros: Int64) -> Int64 {
        floorDiv(micros, microsPerDay)
    }

    public static func floorDiv(_ value: Int64, _ divisor: Int64) -> Int64 {
        let quotient = value / divisor
        let remainder = value % divisor
        if remainder != 0 && value < 0 { return quotient - 1 }
        return quotient
    }
}
