import Foundation

/// Matches rules against the current time and day of week.
///
/// Parameters: `day` = any | weekday | weekend | monday … sunday, `start` / `end` = "HH:mm".
/// The range includes `start` and excludes `end`. `start > end` wraps past midnight; the part after
/// midnight counts as the day the range started on. `start == end` covers the whole day.
@MainActor
public final class TimeOfDaySource: EvidenceSource {
    public let id: SourceID = .timeOfDay
    public let name = "Time of Day"
    public let ruleTypes: [RuleType] = [.timeOfDay]
    public let status: SourceStatus = .ok

    private let calendar: Calendar
    private let now: @Sendable () -> Date

    public init(calendar: Calendar = .current, now: @escaping @Sendable () -> Date = { Date() }) {
        self.calendar = calendar
        self.now = now
    }

    /// Accepted values of the `day` parameter.
    public static let dayValues = ["any", "weekday", "weekend"] + weekdayNames

    /// Index + 1 = `Calendar` weekday number (1 = Sunday).
    static let weekdayNames = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]

    public func matches(_ rule: Rule) -> Bool? {
        // TODO(task 5): evaluate every object (ANY); today only the first object is used.
        guard let day = rule.objects.first?["day"]?.lowercased(), Self.dayValues.contains(day),
              let start = Self.minutes(rule.objects.first?["start"]),
              let end = Self.minutes(rule.objects.first?["end"])
        else { return nil }

        let date = now()
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = parts.weekday, let hour = parts.hour, let minute = parts.minute else { return nil }
        let current = hour * 60 + minute

        if start == end {
            return Self.day(day, includes: weekday)
        }
        if start < end {
            return start <= current && current < end && Self.day(day, includes: weekday)
        }
        // Overnight: evening part belongs to today, early-morning part to yesterday.
        if current >= start {
            return Self.day(day, includes: weekday)
        }
        if current < end {
            let yesterday = (weekday + 5) % 7 + 1
            return Self.day(day, includes: yesterday)
        }
        return false
    }

    public func suggestions() -> [RuleSuggestion] {
        [
            RuleSuggestion(type: .timeOfDay, parameter: ["day": "weekday", "start": "09:00", "end": "18:00"],
                           description: "Weekdays, 09:00–18:00"),
            RuleSuggestion(type: .timeOfDay, parameter: ["day": "any", "start": "22:00", "end": "07:00"],
                           description: "Every night, 22:00–07:00"),
            RuleSuggestion(type: .timeOfDay, parameter: ["day": "weekend", "start": "00:00", "end": "00:00"],
                           description: "Weekend, all day"),
        ]
    }

    /// "HH:mm" → minutes since midnight, or nil if malformed.
    static func minutes(_ text: String?) -> Int? {
        guard let parts = text?.split(separator: ":", omittingEmptySubsequences: false), parts.count == 2,
              parts.allSatisfy({ !$0.isEmpty && $0.count <= 2 && $0.allSatisfy(\.isASCII) }),
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute)
        else { return nil }
        return hour * 60 + minute
    }

    /// Whether the `day` parameter covers `weekday` (1 = Sunday … 7 = Saturday).
    static func day(_ day: String, includes weekday: Int) -> Bool {
        switch day {
        case "any": return true
        case "weekend": return weekday == 1 || weekday == 7
        case "weekday": return (2...6).contains(weekday)
        default: return weekdayNames.firstIndex(of: day).map { $0 + 1 == weekday } ?? false
        }
    }
}
