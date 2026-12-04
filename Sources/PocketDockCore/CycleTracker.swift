import Foundation

public enum FlowIntensity: String, Codable, CaseIterable, Sendable {
    case light
    case medium
    case heavy

    public var title: String {
        switch self {
        case .light: return "Light"
        case .medium: return "Medium"
        case .heavy: return "Heavy"
        }
    }
}

public struct CycleLog: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    /// Canonical Day 1 of bleeding in `yyyy-MM-dd`
    public var startDate: String
    public var periodLengthDays: Int
    public var flow: FlowIntensity
    public var symptoms: [String]
    public var notes: String

    public init(
        id: String = UUID().uuidString,
        startDate: String,
        periodLengthDays: Int = 5,
        flow: FlowIntensity = .medium,
        symptoms: [String] = [],
        notes: String = ""
    ) {
        self.id = id
        self.startDate = startDate
        self.periodLengthDays = max(1, min(14, periodLengthDays))
        self.flow = flow
        self.symptoms = symptoms
        self.notes = notes
    }
}

public struct CycleConfig: Codable, Equatable, Sendable {
    public var defaultCycleLength: Int
    public var defaultPeriodLength: Int
    /// Luteal phase is physiologically ~12-16 days (avg 14) prior to next period.
    public var lutealPhaseLength: Int
    public var notificationsEnabled: Bool
    public var notifyDaysBefore: Int

    public init(
        defaultCycleLength: Int = 28,
        defaultPeriodLength: Int = 5,
        lutealPhaseLength: Int = 14,
        notificationsEnabled: Bool = true,
        notifyDaysBefore: Int = 2
    ) {
        self.defaultCycleLength = defaultCycleLength
        self.defaultPeriodLength = defaultPeriodLength
        self.lutealPhaseLength = lutealPhaseLength
        self.notificationsEnabled = notificationsEnabled
        self.notifyDaysBefore = notifyDaysBefore
    }
}

public enum CyclePhase: String, Sendable {
    case menstrual = "Menstrual"
    case follicular = "Follicular"
    case fertile = "Fertile Window"
    case luteal = "Luteal"
    case takingTime = "Variable / Late"
}

public struct CycleSummary: Sendable {
    public let cycleDay: Int
    public let averageCycleLength: Int
    public let averagePeriodLength: Int
    public let phase: CyclePhase
    public let nextPeriodDate: Date
    public let ovulationDate: Date
    public let fertileStart: Date
    public let fertileEnd: Date
    public let daysUntilNextPeriod: Int
    public let isIrregular: Bool
    public let statusNote: String
}

/// Clinically grounded menstrual cycle predictor:
/// - Computes rolling average cycle length from up to the last 6 physiological cycles (18-60d).
/// - Estimates ovulation backward from next expected period (`NextPeriod - lutealPhaseLength`).
/// - Flags high cycle variability (> 5 day spread) rather than presenting rigid predictions.
public enum CycleAnalyzer {
    public static let availableSymptoms = ["Cramps", "Fatigue", "Headache", "Bloating", "Mood"]

    public static func analyze(
        logs: [CycleLog],
        config: CycleConfig,
        relativeTo now: Date = Date(),
        calendar: Calendar = .current
    ) -> CycleSummary? {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"

        let parsed: [(log: CycleLog, date: Date)] = logs
            .compactMap { log in df.date(from: log.startDate).map { (log, calendar.startOfDay(for: $0)) } }
            .sorted { $0.date < $1.date }

        guard let latest = parsed.last else { return nil }

        // Compute rolling cycle lengths (ignoring outliers <18 or >60 days)
        var intervals: [Int] = []
        if parsed.count >= 2 {
            for i in 1..<parsed.count {
                let days = calendar.dateComponents([.day], from: parsed[i - 1].date, to: parsed[i].date).day ?? 0
                if (18...60).contains(days) {
                    intervals.append(days)
                }
            }
        }
        let recentIntervals = Array(intervals.suffix(6))
        let avgCycle: Int = recentIntervals.isEmpty
            ? config.defaultCycleLength
            : Int((Double(recentIntervals.reduce(0, +)) / Double(recentIntervals.count)).rounded())

        let isIrregular: Bool = {
            guard recentIntervals.count >= 2,
                  let minV = recentIntervals.min(),
                  let maxV = recentIntervals.max() else { return false }
            return (maxV - minV) > 5
        }()

        let avgPeriod = latest.log.periodLengthDays > 0 ? latest.log.periodLengthDays : config.defaultPeriodLength
        let today = calendar.startOfDay(for: now)
        let cycleDay = max(1, (calendar.dateComponents([.day], from: latest.date, to: today).day ?? 0) + 1)

        let nextPeriod = calendar.date(byAdding: .day, value: avgCycle, to: latest.date) ?? latest.date
        let luteal = max(10, min(18, config.lutealPhaseLength))
        let ovulation = calendar.date(byAdding: .day, value: -luteal, to: nextPeriod) ?? nextPeriod
        let fertileStart = calendar.date(byAdding: .day, value: -5, to: ovulation) ?? ovulation
        let fertileEnd = calendar.date(byAdding: .day, value: 1, to: ovulation) ?? ovulation
        let daysUntil = calendar.dateComponents([.day], from: today, to: nextPeriod).day ?? 0

        let phase: CyclePhase
        let note: String
        if cycleDay <= avgPeriod {
            phase = .menstrual
            note = "Period day \(cycleDay) of ~\(avgPeriod)"
        } else if today >= fertileStart && today <= fertileEnd {
            phase = .fertile
            note = isIrregular
                ? "Estimated fertile window (cycles vary)"
                : (calendar.isDate(today, inSameDayAs: ovulation) ? "Estimated ovulation day" : "Estimated fertile window")
        } else if today < fertileStart {
            phase = .follicular
            note = "Follicular phase · \(max(0, daysUntil))d to next period"
        } else if cycleDay <= avgCycle {
            phase = .luteal
            note = daysUntil == 0 ? "Period expected around today" : "\(max(0, daysUntil))d until estimated period"
        } else {
            phase = .takingTime
            note = "Cycle day \(cycleDay) · Cycles naturally vary with stress, sleep, or travel"
        }

        return CycleSummary(
            cycleDay: cycleDay,
            averageCycleLength: avgCycle,
            averagePeriodLength: avgPeriod,
            phase: phase,
            nextPeriodDate: nextPeriod,
            ovulationDate: ovulation,
            fertileStart: fertileStart,
            fertileEnd: fertileEnd,
            daysUntilNextPeriod: daysUntil,
            isIrregular: isIrregular,
            statusNote: note
        )
    }

    public static func dateString(from date: Date) -> String {
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.dateFormat = "yyyy-MM-dd"
        return df.string(from: date)
    }

    public static func shortDate(_ date: Date) -> String {
        let df = DateFormatter()
        df.dateFormat = "MMM d"
        return df.string(from: date)
    }
}
