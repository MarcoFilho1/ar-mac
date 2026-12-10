import Foundation
import Testing
@testable import ArMacCore

private func makeState(power: Bool = true, mode: String = "COOL", target: Double = 16, room: Double? = 30, fan: JSONValue = .object(["windStrength": .string("AUTO")])) -> ACState {
    var temp: [String: JSONValue] = ["targetTemperature": .number(target)]
    if let room { temp["currentTemperature"] = .number(room) }
    return ACState(state: .object([
        "operation": .object(["airConOperationMode": .string(power ? "POWER_ON" : "POWER_OFF")]),
        "airConJobMode": .object(["currentJobMode": .string(mode)]),
        "temperature": .object(temp),
        "airFlow": fan,
    ]))
}

private let t0 = Date(timeIntervalSince1970: 1_000_000)

@Test func quickCoolStarts() {
    let (qc, changes) = QuickCool.start(state: makeState(target: 26, room: 30), target: 23, now: t0)
    #expect(changes == [.power(true), .mode(.cool), .target(16), .fan(.level(5))])
    #expect(qc?.restoreFan == .auto)
    #expect(qc?.target == 23)
    #expect(qc?.startedAt == t0)
}

@Test func quickCoolAlreadyThere() {
    let (qc, changes) = QuickCool.start(state: makeState(target: 26, room: 22.5), target: 23, now: t0)
    #expect(qc == nil)
    #expect(changes == [.target(23)])
}

@Test func quickCoolAlreadyThereWhileOff() {
    let (qc, changes) = QuickCool.start(state: makeState(power: false, target: 26, room: 22.5), target: 23, now: t0)
    #expect(qc == nil)
    #expect(changes == [.power(true), .mode(.cool), .target(23)])
}

@Test func quickCoolFinishes() {
    let qc = QuickCool(target: 23, restoreFan: .auto, startedAt: t0)
    #expect(qc.check(state: makeState(room: 25), now: t0.addingTimeInterval(600)) == .keepGoing)
    #expect(qc.check(state: makeState(room: 23), now: t0.addingTimeInterval(600)) == .finish)
    #expect(qc.finishChanges() == [.target(23), .fan(.auto)])
    #expect(QuickCool(target: 23, restoreFan: nil, startedAt: t0).finishChanges() == [.target(23)])
}

@Test func quickCoolAbandons() {
    let qc = QuickCool(target: 23, restoreFan: .auto, startedAt: t0)
    let later = t0.addingTimeInterval(600)
    #expect(qc.check(state: makeState(target: 20), now: later) == .abandon)
    #expect(qc.check(state: makeState(power: false), now: later) == .abandon)
    #expect(qc.check(state: makeState(mode: "FAN"), now: later) == .abandon)
}

@Test func quickCoolTimesOut() {
    let qc = QuickCool(target: 23, restoreFan: nil, startedAt: t0)
    #expect(qc.check(state: makeState(room: 28), now: t0.addingTimeInterval(3 * 3600)) == .finish)
    #expect(qc.check(state: makeState(room: 28), now: t0.addingTimeInterval(3 * 3600 - 1)) == .keepGoing)
}

@Test func quickCoolNextCheck() {
    let qc = QuickCool(target: 23, restoreFan: nil, startedAt: t0)
    #expect(qc.nextCheck(state: makeState(room: 28)) == 60)
    #expect(qc.nextCheck(state: makeState(room: 24)) == 20)
    #expect(qc.nextCheck(state: makeState(room: nil)) == 60)
    #expect(qc.check(state: makeState(room: nil), now: t0) == .keepGoing)
}
