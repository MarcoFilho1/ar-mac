import Foundation
import Testing
@testable import ArMacCore

private func fortaleza() -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Fortaleza")!
    return c
}

private func date(hour: Int, minute: Int) -> Date {
    let c = DateComponents(calendar: fortaleza(), year: 2026, month: 12, day: 10, hour: hour, minute: minute)
    return c.date!
}

@Test func stopTimeCrossesMidnight() {
    let t = TimerPlanner.stopTime(afterMinutes: 180, now: date(hour: 22, minute: 30), calendar: fortaleza())
    #expect(t == HourMinute(hour: 1, minute: 30))
}

@Test func stopTimeSameDay() {
    let t = TimerPlanner.stopTime(afterMinutes: 90, now: date(hour: 14, minute: 0), calendar: fortaleza())
    #expect(t == HourMinute(hour: 15, minute: 30))
}

@Test func optionTitles() {
    #expect(TimerPlanner.optionTitle(30) == "30 min")
    #expect(TimerPlanner.optionTitle(60) == "1 h")
    #expect(TimerPlanner.optionTitle(90) == "1 h 30")
    #expect(TimerPlanner.optionTitle(180) == "3 h")
}

@Test func quickOptionsList() {
    #expect(TimerPlanner.quickOptions == [30, 60, 90, 120, 180])
}
