import SwiftUI
import KinlofolioLibrary

struct DateEditor: View {
    @State private var mode = 0
    @State private var day = Date()
    @State private var year = 1985
    @State private var month = 7
    @State private var season = Season.summer
    @State private var rangeEndYear = 1987
    @State private var circa = false
    @State private var label = ""

    var onSave: (DateSpec?) -> Void

    init(initial: DateSpec?, onSave: @escaping (DateSpec?) -> Void) {
        self.onSave = onSave
        if let initial {
            let parts = initial.editingParts(in: .current)
            _year = State(initialValue: parts.year)
            _month = State(initialValue: parts.month)
            _label = State(initialValue: initial.label ?? "")
            _circa = State(initialValue: initial.certainty == .approximate)
            _season = State(initialValue: DateSpec.seasonContaining(month: parts.month) ?? .summer)
            _mode = State(initialValue: Self.mode(for: initial))
            if let date = Self.date(parts) { _day = State(initialValue: date) }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Precision", selection: $mode) {
                Text("Day").tag(0)
                Text("Month").tag(1)
                Text("Season").tag(2)
                Text("Year").tag(3)
                Text("Decade").tag(4)
                Text("Range").tag(5)
            }
            .pickerStyle(.segmented)
            switch mode {
            case 0:
                DatePicker("Day", selection: $day, displayedComponents: .date)
            case 1, 3, 4:
                Stepper("Year \(year)", value: $year, in: 1...9999)
                if mode == 1 { Stepper("Month \(month)", value: $month, in: 1...12) }
            case 2:
                Stepper("Year \(year)", value: $year, in: 1...9999)
                Picker("Season", selection: $season) {
                    ForEach(Season.allCases, id: \.self) { Text($0.englishName).tag($0) }
                }
            default:
                Stepper("From \(year)", value: $year, in: 1...9999)
                Stepper("Through \(rangeEndYear)", value: $rangeEndYear, in: year...9999)
            }
            Toggle("Circa", isOn: $circa)
            TextField("Label, kept as written", text: $label)
            Text(preview).font(.footnote).foregroundStyle(.secondary)
            HStack {
                Button("Save date") { onSave(built) }.disabled(built == nil)
                Button("Clear") { onSave(nil) }
            }
            .buttonStyle(.borderless)
        }
    }

    private var built: DateSpec? {
        let certainty: DateCertainty = circa ? .approximate : .exact
        let text = label.trimmingCharacters(in: .whitespacesAndNewlines)
        let kept = text.isEmpty ? nil : text
        switch mode {
        case 0:
            let parts = Self.parts(day)
            guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
            return DateSpec.day(year: year, month: month, day: day, certainty: certainty, label: kept, origin: .user)
        case 1:
            return DateSpec.month(year: year, month: month, certainty: certainty, label: kept, origin: .user)
        case 2:
            return DateSpec.season(year: year, season: season, certainty: certainty, label: kept, origin: .user)
        case 3:
            return DateSpec.year(year, certainty: certainty, label: kept, origin: .user)
        case 4:
            return DateSpec.decade(containing: year, certainty: certainty, label: kept, origin: .user)
        default:
            guard let start = DateSpec.year(year), let end = DateSpec.year(rangeEndYear) else { return nil }
            return DateSpec.range(from: start, through: end, label: kept, certainty: certainty, origin: .user)
        }
    }

    private var preview: String { built?.displayText ?? "Choose a valid date" }

    private static func mode(for spec: DateSpec) -> Int {
        switch spec.precision {
        case .second, .minute, .hour, .day: return 0
        case .month: return 1
        case .season: return 2
        case .year, .century, .unknown: return 3
        case .decade: return 4
        }
    }

    private static func parts(_ date: Date) -> DateComponents {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.dateComponents([.year, .month, .day], from: date)
    }

    private static func date(_ parts: CivilCalendar.Parts) -> Date? {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        return calendar.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day))
    }
}
