import Testing
@testable import ArMacCore

@Test func targetUsesCoolPropertyInCoolMode() {
    #expect(controlPayloads(for: [.target(23)], currentMode: .cool)
        == [["temperature": ["coolTargetTemperature": .number(23), "unit": .string("C")]]])
    #expect(controlPayloads(for: [.target(23)], currentMode: .dry)
        == [["temperature": ["targetTemperature": .number(23), "unit": .string("C")]]])
    #expect(controlPayloads(for: [.target(23), .mode(.dry)], currentMode: .cool).last
        == ["temperature": ["targetTemperature": .number(23), "unit": .string("C")]])
}

@Test func targetRejectsOutOfRange() {
    for t in [15.5, 30.5, 23.3] {
        #expect(ACChange.target(t).isValid == false)
        #expect(controlPayloads(for: [.target(t)], currentMode: .cool).isEmpty)
    }
    #expect(ACChange.target(16).isValid)
    #expect(ACChange.target(30).isValid)
    #expect(ACChange.target(23.5).isValid)
}

@Test func fanPayloads() {
    #expect(FanSetting.level(3).payload == ["airFlow": ["windStep": .number(3)]])
    #expect(FanSetting.auto.payload == ["airFlow": ["windStrength": .string("AUTO")]])
    #expect(FanSetting.natural.payload == ["airFlow": ["windStrengthDetail": .string("NATURE")]])
    #expect(ACChange.fan(.level(6)).isValid == false)
}

@Test func timerPayloads() {
    func one(_ c: ACChange) -> ControlPayload { controlPayloads(for: [c], currentMode: nil)[0] }
    #expect(one(.stopAt(HourMinute(hour: 1, minute: 30)))
        == ["timer": ["absoluteHourToStop": .number(1), "absoluteMinuteToStop": .number(30)]])
    #expect(one(.cancelStop) == ["timer": ["absoluteStopTimer": .string("UNSET")]])
    #expect(one(.sleep(minutes: 480))
        == ["sleepTimer": ["relativeHourToStop": .number(8), "relativeMinuteToStop": .number(0)]])
    #expect(one(.cancelSleep) == ["sleepTimer": ["relativeStopTimer": .string("UNSET")]])
    #expect(ACChange.sleep(minutes: 0).isValid == false)
    #expect(ACChange.stopAt(HourMinute(hour: 24, minute: 0)).isValid == false)
}

@Test func payloadsFollowFixedOrder() {
    let parts = controlPayloads(for: [.light(true), .target(24), .power(true), .mode(.cool)], currentMode: nil)
    #expect(parts.map { $0.keys.first! } == ["operation", "airConJobMode", "temperature", "display"])
    #expect(merge(parts)["temperature"]?["coolTargetTemperature"] == .number(24))
}
