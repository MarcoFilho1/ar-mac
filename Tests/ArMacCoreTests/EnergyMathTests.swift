import Testing
import Foundation
@testable import ArMacCore

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Fortaleza")!
    c.locale = Locale(identifier: "pt_BR")
    return c
}()

private func day(_ y: Int, _ m: Int, _ d: Int) -> Date {
    cal.date(from: DateComponents(year: y, month: m, day: d))!
}

@Test func summaryFromRealDecember() {
    let s = EnergyMath.summarize(
        daily: [DayUsage(day: day(2026, 12, 9), wh: 806), DayUsage(day: day(2026, 12, 10), wh: 956)],
        monthly: [MonthUsage(year: 2026, month: 12, wh: 1762)],
        today: day(2026, 12, 10), calendar: cal)
    #expect(s.todayWh == 956)
    #expect(s.yesterdayWh == 806)
    #expect(s.monthWh == 1762)
    // Hoje (dia 10) ainda não acabou: a projeção usa só o dia 9 (806 × 31).
    #expect(s.projectionWh == 24986)
    #expect(s.firstDataDay == day(2026, 12, 9))
    #expect(s.days.count == 8)
    #expect(s.days.first?.day == day(2026, 12, 3))
    #expect(s.days.last == DayUsage(day: day(2026, 12, 10), wh: 956))
    #expect(s.days[0].wh == 0)
    #expect(s.months.count == 6)
    #expect(s.months.first == MonthUsage(year: 2026, month: 7, wh: 0))
    #expect(s.months.last == MonthUsage(year: 2026, month: 12, wh: 1762))
}

@Test func firstDayOfMonth() {
    let s = EnergyMath.summarize(
        daily: [DayUsage(day: day(2026, 12, 31), wh: 900), DayUsage(day: day(2027, 1, 1), wh: 0)],
        monthly: [MonthUsage(year: 2027, month: 1, wh: 0)],
        today: day(2027, 1, 1), calendar: cal)
    #expect(s.monthWh == 0)
    #expect(s.todayWh == 0)
    #expect(s.yesterdayWh == 900)
    #expect(s.projectionWh == nil)
    #expect(s.months.count == 6)
    #expect(s.months.last == MonthUsage(year: 2027, month: 1, wh: 0))
    #expect(s.months.first == MonthUsage(year: 2026, month: 8, wh: 0))
}

@Test func missingYesterdayIsNil() {
    let s = EnergyMath.summarize(daily: [], monthly: [], today: day(2026, 12, 10), calendar: cal)
    #expect(s.yesterdayWh == nil)
    #expect(s.firstDataDay == nil)
    #expect(s.projectionWh == nil)
}

@Test func reaisUsesTariff() {
    let tariff = Decimal(string: "0.95")!
    let v = EnergyMath.reais(wh: 956, tariff: tariff)
    #expect(v == Decimal(string: "0.9082")!)
    #expect(EnergyMath.formatBRL(v!) == "R$ 0,91")
    #expect(EnergyMath.reais(wh: 956, tariff: nil) == nil)
}

@Test func formatsRoundHalfUp() {
    #expect(EnergyMath.formatBRL(Decimal(string: "0.005")!) == "R$ 0,01")
    #expect(EnergyMath.formatBRL(Decimal(string: "12.345")!) == "R$ 12,35")
}

@Test func formatsKWh() {
    #expect(EnergyMath.formatKWh(956) == "0,96 kWh")
    #expect(EnergyMath.formatKWh(1762) == "1,76 kWh")
}

@Test func projectionIgnoresUnfinishedToday() {
    // Mesma média do caso real (dias 9 e 10: 881 Wh × 31 = 27311), vista no dia 11 com o dia pela metade.
    let s = EnergyMath.summarize(
        daily: [DayUsage(day: day(2026, 12, 9), wh: 806), DayUsage(day: day(2026, 12, 10), wh: 956),
                DayUsage(day: day(2026, 12, 11), wh: 120)],
        monthly: [MonthUsage(year: 2026, month: 12, wh: 1882)],
        today: day(2026, 12, 11), calendar: cal)
    #expect(s.projectionWh == 27311)
}

@Test func projectionUsesTodayWhenItIsTheOnlyDay() {
    let s = EnergyMath.summarize(
        daily: [DayUsage(day: day(2026, 12, 10), wh: 956)],
        monthly: [MonthUsage(year: 2026, month: 12, wh: 956)],
        today: day(2026, 12, 10), calendar: cal)
    #expect(s.projectionWh == 956 * 31)
}
