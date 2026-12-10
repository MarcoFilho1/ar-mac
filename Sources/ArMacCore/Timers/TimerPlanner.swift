import Foundation

/// Converte "daqui a X minutos" em horário de relógio.
public enum TimerPlanner {
    public static let quickOptions: [Int] = [30, 60, 90, 120, 180]

    public static func stopTime(afterMinutes: Int, now: Date, calendar: Calendar) -> HourMinute {
        let target = calendar.date(byAdding: .minute, value: afterMinutes, to: now) ?? now
        let parts = calendar.dateComponents([.hour, .minute], from: target)
        return HourMinute(hour: parts.hour ?? 0, minute: parts.minute ?? 0)
    }

    /// "30 min", "1 h", "1 h 30".
    public static func optionTitle(_ minutes: Int) -> String {
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return "\(m) min" }
        return m == 0 ? "\(h) h" : "\(h) h \(m)"
    }
}
