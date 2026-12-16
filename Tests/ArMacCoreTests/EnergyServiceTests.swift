import Testing
import Foundation
@testable import ArMacCore

private let cal: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Fortaleza")!
    c.locale = Locale(identifier: "pt_BR")
    return c
}()

private let today = cal.date(from: DateComponents(year: 2026, month: 12, day: 10))!

private func response(_ list: [(String, Int)]) -> JSONValue {
    .object(["result": .object(["dataList": .array(list.map {
        .object(["energyUsage": .number(Double($0.1)), "usedDate": .string($0.0)])
    })]), "resultCode": .string("0000")])
}

@Test func serviceAsksRightRanges() async throws {
    let fake = FakeThinQ()
    let service = EnergyService(api: fake, deviceID: "d1", calendar: cal)
    _ = try await service.load(today: today)
    let q = fake.energyQueries
    #expect(q.contains(.init(period: .daily, start: "20261110", end: "20261210")))
    #expect(q.contains(.init(period: .monthly, start: "202601", end: "202612")))
    #expect(q.count == 2)
}

@Test func serviceParsesResponses() async throws {
    let fake = FakeThinQ()
    fake.energyResponses[.daily] = response([("20261209", 806), ("20261210", 956)])
    fake.energyResponses[.monthly] = response([("202611", 0), ("202612", 1762)])
    let s = try await EnergyService(api: fake, deviceID: "d1", calendar: cal).load(today: today)
    #expect(s.todayWh == 956)
    #expect(s.yesterdayWh == 806)
    #expect(s.monthWh == 1762)
    // Hoje (dia 10) não acabou: a projeção usa só o dia 9 (806 × 31).
    #expect(s.projectionWh == 24986)
}
