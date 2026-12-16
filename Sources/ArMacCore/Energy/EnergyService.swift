import Foundation

/// Busca o uso de energia (DAILY e MONTHLY) e monta o resumo.
public struct EnergyService: Sendable {
    private let api: ThinQAPI
    private let deviceID: String
    private let calendar: Calendar

    public init(api: ThinQAPI, deviceID: String, calendar: Calendar = .current) {
        self.api = api
        self.deviceID = deviceID
        self.calendar = calendar
    }

    public func load(today: Date) async throws -> EnergySummary {
        let todayStart = calendar.startOfDay(for: today)
        let dayStart = calendar.date(byAdding: .day, value: -30, to: todayStart)!
        let monthStart = calendar.date(byAdding: .month, value: -11, to: todayStart)!

        let dailyJSON = try await api.energyUsage(deviceID, period: .daily, start: dayKey(dayStart), end: dayKey(todayStart))
        let monthlyJSON = try await api.energyUsage(deviceID, period: .monthly, start: monthKey(monthStart), end: monthKey(todayStart))

        let daily: [DayUsage] = entries(dailyJSON).compactMap { date, wh in
            guard date.count == 8, let y = Int(date.prefix(4)), let m = Int(date.dropFirst(4).prefix(2)),
                  let d = Int(date.suffix(2)),
                  let day = calendar.date(from: DateComponents(year: y, month: m, day: d)) else { return nil }
            return DayUsage(day: day, wh: wh)
        }
        let monthly: [MonthUsage] = entries(monthlyJSON).compactMap { date, wh in
            guard date.count == 6, let y = Int(date.prefix(4)), let m = Int(date.suffix(2)) else { return nil }
            return MonthUsage(year: y, month: m, wh: wh)
        }
        return EnergyMath.summarize(daily: daily, monthly: monthly, today: todayStart, calendar: calendar)
    }

    private func entries(_ json: JSONValue) -> [(String, Int)] {
        guard case .array(let list)? = json["result"]?["dataList"] else { return [] }
        return list.compactMap { item in
            guard let date = item["usedDate"]?.string, let wh = item["energyUsage"]?.int else { return nil }
            return (date, wh)
        }
    }

    private func dayKey(_ d: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d%02d%02d", c.year!, c.month!, c.day!)
    }

    private func monthKey(_ d: Date) -> String {
        let c = calendar.dateComponents([.year, .month], from: d)
        return String(format: "%04d%02d", c.year!, c.month!)
    }
}
