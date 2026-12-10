import Foundation
import Testing
@testable import ArMacCore

func loadFixture(_ name: String) throws -> JSONValue {
    let url = try #require(Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures"))
    return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
}

@Test func parsesRealState() throws {
    let s = ACState(state: try loadFixture("state"))
    #expect(s.power == false)
    #expect(s.mode == .cool)
    #expect(s.target == 26)
    #expect(s.room == 28.5)
    #expect(s.swing == false)
    #expect(s.light == true)
    #expect(s.stopAt == nil)
    #expect(s.startAt == nil)
    #expect(s.hasError == false)
    #expect(s.fan == .level(5))
}

@Test func profileLoads() throws {
    #expect(try loadFixture("profile")["property"] != nil)
}

@Test func fanReading() {
    #expect(FanSetting.from(airFlow: .object(["windStep": .number(3)])) == .level(3))
    #expect(FanSetting.from(airFlow: .object(["windStrength": .string("AUTO")])) == .auto)
    #expect(FanSetting.from(airFlow: .object(["windStrength": .string("AUTO"), "windStrengthDetail": .string("NATURE")])) == .auto)
    #expect(FanSetting.from(airFlow: .object(["windStep": .number(4), "windStrength": .string("HIGH")])) == .level(4))
    #expect(FanSetting.from(airFlow: nil) == nil)
    #expect(FanSetting.level(3).title == "Nível 3")
}

@Test func timersReadOnlyWhenSet() {
    let s = ACState(state: .object(["timer": .object([
        "absoluteStopTimer": .string("SET"), "absoluteHourToStop": .number(23), "absoluteMinuteToStop": .number(40),
        "absoluteStartTimer": .string("UNSET"), "absoluteHourToStart": .number(6), "absoluteMinuteToStart": .number(0),
    ])]))
    #expect(s.stopAt == HourMinute(hour: 23, minute: 40))
    #expect(s.startAt == nil)
}

@Test func hourMinuteLabel() {
    #expect(HourMinute(hour: 1, minute: 5).label == "01:05")
}
