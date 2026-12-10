import Foundation
import Testing
@testable import ArMacCore

private func fortaleza() -> Calendar {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Fortaleza")!
    return c
}

private func date(hour: Int, minute: Int, second: Int = 0) -> Date {
    DateComponents(calendar: fortaleza(), year: 2026, month: 12, day: 10,
                   hour: hour, minute: minute, second: second).date!
}

private func state(power: Bool = true, target: Double? = 23,
                   start: HourMinute? = nil, stop: HourMinute? = nil) -> ACState {
    var s = ACState(state: .object([:]))
    s.power = power
    s.target = target
    s.startAt = start
    s.stopAt = stop
    return s
}

@Test func temperatureWholeAndHalf() {
    #expect(MenuText.temperature(23) == "23°")
    #expect(MenuText.temperature(23.5) == "23,5°")
}

@Test func statusItemTitleOnlyWhenOnAndAllowed() {
    #expect(MenuText.statusItemTitle(state: state(target: 25.5), showTemp: true) == "25,5°")
    #expect(MenuText.statusItemTitle(state: state(power: false), showTemp: true) == nil)
    #expect(MenuText.statusItemTitle(state: state(), showTemp: false) == nil)
    #expect(MenuText.statusItemTitle(state: state(target: nil), showTemp: true) == nil)
    #expect(MenuText.statusItemTitle(state: nil, showTemp: true) == nil)
}

@Test func modeTitlesForTheMenu() {
    #expect(ACMode.allCases.map(MenuText.modeTitle) == ["Frio", "Desumidificar", "Ventilar"])
}

@Test func timerTextVariants() {
    #expect(MenuText.timerText(state()) == nil)
    #expect(MenuText.timerText(nil) == nil)
    #expect(MenuText.timerText(state(stop: HourMinute(hour: 23, minute: 40))) == "desliga às 23:40")
    #expect(MenuText.timerText(state(start: HourMinute(hour: 6, minute: 30))) == "liga às 06:30")
    #expect(MenuText.timerText(state(start: HourMinute(hour: 6, minute: 30), stop: HourMinute(hour: 23, minute: 0)))
            == "liga às 06:30 · desliga às 23:00")
}

@Test func connectionTexts() {
    let cal = fortaleza()
    let now = date(hour: 14, minute: 20)
    #expect(MenuText.connection(.connecting, now: now, calendar: cal) == "Conectando…")
    #expect(MenuText.connection(.ok(lastRead: date(hour: 14, minute: 19, second: 30)), now: now, calendar: cal)
            == "Conectado · atualizado agora")
    #expect(MenuText.connection(.ok(lastRead: date(hour: 14, minute: 17)), now: now, calendar: cal)
            == "Conectado · atualizado há 3 min")
    #expect(MenuText.connection(.offline(lastRead: date(hour: 13, minute: 5)), now: now, calendar: cal)
            == "Sem conexão · última leitura às 13:05")
    #expect(MenuText.connection(.offline(lastRead: nil), now: now, calendar: cal) == "Sem conexão")
    #expect(MenuText.connection(.invalidToken, now: now, calendar: cal) == "Token inválido")
    #expect(MenuText.connection(.noToken, now: now, calendar: cal) == "Sem token")
    #expect(MenuText.connection(.noDevice, now: now, calendar: cal) == "Nenhum ar-condicionado na conta")
}

@Test func energyTextWithAndWithoutTariff() {
    #expect(MenuText.energy(wh: 956, tariff: Decimal(string: "0.95")) == "0,96 kWh · R$ 0,91")
    #expect(MenuText.energy(wh: 956, tariff: nil) == "0,96 kWh")
}

@Test func presetSummaries() {
    let p = Preset.defaults
    #expect(MenuText.presetSummary(p[0]) == "25°, nível 1, 8 h")
    #expect(MenuText.presetSummary(p[1]) == "16°, nível 5")
    #expect(MenuText.presetSummary(p[2]) == "26°, automática")
    #expect(MenuText.presetSummary(p[3]) == "até 23°")
}

@Test func monthNames() {
    #expect(MenuText.monthName(12) == "Dezembro")
    #expect(MenuText.monthName(3) == "Março")
    #expect(MenuText.monthShort(12) == "dez")
}
