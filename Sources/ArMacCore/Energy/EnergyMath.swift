import Foundation

public struct DayUsage: Equatable, Sendable {
    public let day: Date
    public let wh: Int
    public init(day: Date, wh: Int) { self.day = day; self.wh = wh }
}

public struct MonthUsage: Equatable, Sendable {
    public let year: Int
    public let month: Int
    public let wh: Int
    public init(year: Int, month: Int, wh: Int) { self.year = year; self.month = month; self.wh = wh }
}

public struct EnergySummary: Equatable, Sendable {
    public let todayWh: Int
    public let yesterdayWh: Int?
    public let monthWh: Int
    public let projectionWh: Int?
    public let firstDataDay: Date?
    /// Últimos 8 dias, terminando hoje; dia sem dado vale 0.
    public let days: [DayUsage]
    /// Últimos 6 meses, terminando no atual; mês sem dado vale 0.
    public let months: [MonthUsage]
}

public enum EnergyMath {
    public static func summarize(daily: [DayUsage], monthly: [MonthUsage], today: Date, calendar: Calendar) -> EnergySummary {
        let todayStart = calendar.startOfDay(for: today)
        var byDay: [Date: Int] = [:]
        for d in daily { byDay[calendar.startOfDay(for: d.day)] = d.wh }

        func offset(_ n: Int) -> Date { calendar.date(byAdding: .day, value: n, to: todayStart)! }
        let days = (-7...0).map { DayUsage(day: offset($0), wh: byDay[offset($0)] ?? 0) }

        let comps = calendar.dateComponents([.year, .month], from: todayStart)
        let year = comps.year!, month = comps.month!
        var byMonth: [Int: Int] = [:]
        for m in monthly { byMonth[m.year * 12 + m.month - 1] = m.wh }
        let currentIndex = year * 12 + month - 1
        let months = (-5...0).map { delta -> MonthUsage in
            let i = currentIndex + delta
            return MonthUsage(year: i / 12, month: i % 12 + 1, wh: byMonth[i] ?? 0)
        }

        let monthEntries = byDay.filter {
            let c = calendar.dateComponents([.year, .month], from: $0.key)
            return c.year == year && c.month == month && $0.value > 0 && $0.key <= todayStart
        }
        // Hoje ainda não acabou: só entra na média se for o único dia com consumo.
        let finished = monthEntries.filter { $0.key < todayStart }
        let monthDays = (finished.isEmpty ? monthEntries : finished).map(\.value)
        var projection: Int?
        if !monthDays.isEmpty, let range = calendar.range(of: .day, in: .month, for: todayStart) {
            let avg = Double(monthDays.reduce(0, +)) / Double(monthDays.count)
            projection = Int((avg * Double(range.count)).rounded())
        }

        return EnergySummary(
            todayWh: byDay[todayStart] ?? 0,
            yesterdayWh: byDay[offset(-1)],
            monthWh: byMonth[currentIndex] ?? 0,
            projectionWh: projection,
            firstDataDay: byDay.filter { $0.value > 0 }.keys.min(),
            days: days,
            months: months)
    }

    /// Custo em reais; `nil` sem tarifa.
    public static func reais(wh: Int, tariff: Decimal?) -> Decimal? {
        guard let tariff else { return nil }
        return Decimal(wh) / 1000 * tariff
    }

    public static func formatBRL(_ v: Decimal) -> String { "R$ " + format(v) }

    public static func formatKWh(_ wh: Int) -> String { format(Decimal(wh) / 1000) + " kWh" }

    private static func format(_ v: Decimal) -> String {
        let f = NumberFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 2
        f.roundingMode = .halfUp
        return f.string(from: NSDecimalNumber(decimal: v)) ?? "0,00"
    }
}
