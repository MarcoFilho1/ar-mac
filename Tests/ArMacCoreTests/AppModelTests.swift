import Foundation
import Testing
@testable import ArMacCore

// MARK: - Apoio

/// Relógio de teste: o tempo só anda com `advance(by:)`.
final class TestClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        var offset: Duration
        func advanced(by d: Duration) -> Instant { Instant(offset: offset + d) }
        func duration(to other: Instant) -> Duration { other.offset - offset }
        static func < (a: Instant, b: Instant) -> Bool { a.offset < b.offset }
    }

    private struct Sleeper {
        let id: UUID
        let deadline: Instant
        let continuation: CheckedContinuation<Void, Error>
    }

    private let lock = NSLock()
    private var _now = Instant(offset: .zero)
    private var sleepers: [Sleeper] = []

    var now: Instant { lock.withLock { _now } }
    /// Quantas tarefas estão dormindo neste relógio agora.
    var sleeperCount: Int { lock.withLock { sleepers.count } }
    var minimumResolution: Duration { .zero }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
                let resumeNow: Bool = lock.withLock {
                    if Task.isCancelled || deadline <= _now { return true }
                    sleepers.append(Sleeper(id: id, deadline: deadline, continuation: c))
                    return false
                }
                if resumeNow {
                    if Task.isCancelled { c.resume(throwing: CancellationError()) } else { c.resume() }
                }
            }
        } onCancel: {
            let s: Sleeper? = lock.withLock {
                guard let i = sleepers.firstIndex(where: { $0.id == id }) else { return nil }
                return sleepers.remove(at: i)
            }
            s?.continuation.resume(throwing: CancellationError())
        }
    }

    func advance(by d: Duration) {
        let due: [Sleeper] = lock.withLock {
            _now = _now.advanced(by: d)
            let ready = sleepers.filter { $0.deadline <= _now }
            sleepers.removeAll { $0.deadline <= _now }
            return ready
        }
        for s in due { s.continuation.resume() }
    }
}

final class DateBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _value: Date
    init(_ value: Date) { _value = value }
    var value: Date {
        get { lock.withLock { _value } }
        set { lock.withLock { _value = newValue } }
    }
}

private let fortaleza: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Fortaleza")!
    return c
}()

private func date(_ hour: Int, _ minute: Int) -> Date {
    fortaleza.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: hour, minute: minute))!
}

private func acState(power: Bool = true, mode: String = "COOL", target: Double = 26, room: Double = 28.5,
                     windStep: Int = 5, light: Bool = true) -> JSONValue {
    .object([
        "operation": .object(["airConOperationMode": .string(power ? "POWER_ON" : "POWER_OFF")]),
        "airConJobMode": .object(["currentJobMode": .string(mode)]),
        "temperature": .object(["targetTemperature": .number(target), "currentTemperature": .number(room)]),
        "airFlow": .object(["windStep": .number(Double(windStep))]),
        "windDirection": .object(["rotateUpDown": .bool(false)]),
        "display": .object(["light": .string(light ? "ON" : "OFF")]),
        "timer": .object(["absoluteStartTimer": .string("UNSET"), "absoluteStopTimer": .string("UNSET")]),
    ])
}

@MainActor
private struct Harness {
    let fake: FakeThinQ
    let clock = TestClock()
    let now: DateBox
    let model: AppModel

    init(fake: FakeThinQ = FakeThinQ(), state: JSONValue = acState(), at time: Date = date(14, 0)) {
        fake.deviceList = .array([.object([
            "deviceId": .string("DEVICE-1"),
            "deviceInfo": .object(["deviceType": .string("DEVICE_AIR_CONDITIONER"),
                                   "alias": .string("Ar-condicionado")]),
        ])])
        fake.stateValue = state
        self.fake = fake
        let box = DateBox(time)
        now = box
        let suite = "armac-test-\(UUID().uuidString)"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        model = AppModel(api: fake, clock: clock, now: { box.value },
                         tokenStore: TokenStore(backend: MemoryKeychain()),
                         settingsStore: SettingsStore(defaults: UserDefaults(suiteName: suite)!),
                         presetStore: PresetStore(fileURL: dir.appendingPathComponent("presets.json")),
                         calendar: fortaleza)
    }

    /// Deixa as tarefas do modelo andarem (poucos ms reais).
    func settle() async {
        for _ in 0..<5 { try? await Task.sleep(for: .milliseconds(2)) }
    }

    /// Avança o relógio só depois de `sleepers` tarefas estarem dormindo nele
    /// (padrão 2: consulta do estado + energia). Assim nenhum prazo é calculado depois do avanço.
    func advance(_ d: Duration, sleepers: Int = 2) async {
        await waitUntil { clock.sleeperCount >= sleepers }
        #expect(clock.sleeperCount >= sleepers, "relógio avançado antes de as tarefas dormirem")
        clock.advance(by: d)
        await settle()
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<500 where !condition() { try? await Task.sleep(for: .milliseconds(2)) }
    }
}

// MARK: - Testes

@MainActor @Test func stepperCoalesces() async {
    let h = Harness()
    await h.model.start()
    for i in 0..<5 {
        if i > 0 { await h.advance(.milliseconds(250), sleepers: 3) }
        h.model.stepTarget(by: -0.5)
    }
    #expect(h.model.state?.target == 23.5)
    await h.advance(.milliseconds(500), sleepers: 3)
    #expect(h.fake.controls.isEmpty)
    await h.advance(.milliseconds(100), sleepers: 3)
    await h.waitUntil { !h.fake.controls.isEmpty }
    #expect(h.fake.controls == [["temperature": ["targetTemperature": .number(23.5)]]])
}

@MainActor @Test func invalidTokenStopsPolling() async {
    let fake = FakeThinQ()
    fake.stateError = .api(code: "1218", message: "INVALID_TOKEN_AGAIN")
    let h = Harness(fake: fake)
    await h.model.start()
    #expect(h.model.connection == .invalidToken)
    let calls = fake.stateCalls
    for _ in 0..<60 { await h.advance(.seconds(5), sleepers: 0) }
    #expect(fake.stateCalls == calls)
}

@MainActor @Test func offlineKeepsLastRead() async {
    let fake = FakeThinQ(controlResults: [.failure(.offline)])
    let h = Harness(fake: fake)
    await h.model.start()
    #expect(h.model.connection == .ok(lastRead: date(14, 0)))

    fake.stateError = .offline
    h.now.value = date(14, 1)
    await h.advance(.seconds(30))
    await h.waitUntil { h.model.connection != .ok(lastRead: date(14, 0)) }
    #expect(h.model.connection == .offline(lastRead: date(14, 0)))

    await h.model.setPower(false).value
    #expect(h.model.banner == "Sem conexão. Confira o estado do ar.")
    #expect(h.model.state?.power == true)
}

@MainActor @Test func pollingIntervals() async {
    let h = Harness()
    await h.model.start()
    #expect(h.fake.stateCalls == 1)
    await h.advance(.seconds(29))
    #expect(h.fake.stateCalls == 1)
    await h.advance(.seconds(1))
    await h.waitUntil { h.fake.stateCalls == 2 }
    #expect(h.fake.stateCalls == 2)

    h.model.menuVisibility(true)
    await h.advance(.seconds(5))
    await h.waitUntil { h.fake.stateCalls == 3 }
    #expect(h.fake.stateCalls == 3)
    await h.advance(.seconds(5))
    await h.waitUntil { h.fake.stateCalls == 4 }
    #expect(h.fake.stateCalls == 4)
}

@MainActor @Test func stopInSendsAbsoluteTime() async {
    let h = Harness(at: date(22, 30))
    await h.model.start()
    await h.model.stopIn(minutes: 180).value
    #expect(h.fake.controls == [["timer": ["absoluteHourToStop": .number(1), "absoluteMinuteToStop": .number(30)]]])
}

@MainActor @Test func presetSendsOnePerResource() async {
    let h = Harness(at: date(22, 30))
    await h.model.start()
    await h.model.apply(Preset.defaults[0]).value
    #expect(h.fake.controls == [
        ["temperature": ["targetTemperature": .number(25)]],
        ["airFlow": ["windStep": .number(1)]],
        ["display": ["light": .string("OFF")]],
        ["timer": ["absoluteHourToStop": .number(6), "absoluteMinuteToStop": .number(30)]],
    ])
}

@MainActor @Test func presetWhileOffPowersFirst() async {
    let h = Harness(state: acState(power: false), at: date(22, 30))
    await h.model.start()
    await h.model.apply(Preset.defaults[0]).value
    #expect(h.fake.controls.first == ["operation": ["airConOperationMode": .string("POWER_ON")]])
}

@MainActor @Test func alreadyMatchingChangesAreSkipped() async {
    let h = Harness()
    await h.model.start()
    await h.model.setPower(true).value
    await h.model.setMode(.cool).value
    await h.model.setFan(.level(5)).value
    await h.model.setLight(true).value
    #expect(h.fake.controls.isEmpty)
}

@MainActor @Test func quickCoolLoop() async {
    let h = Harness(state: acState(room: 30, windStep: 3))
    await h.model.start()
    await h.model.apply(Preset.defaults[3]).value
    #expect(h.fake.controls == [
        ["temperature": ["targetTemperature": .number(16)]],
        ["airFlow": ["windStep": .number(5)]],
    ])
    #expect(h.model.quickCool?.target == 23)

    h.fake.stateValue = acState(target: 16, room: 23, windStep: 5)
    for _ in 0..<12 { await h.advance(.seconds(5), sleepers: 3) }
    await h.waitUntil { h.fake.controls.count == 4 }
    #expect(Array(h.fake.controls.dropFirst(2)) == [
        ["temperature": ["targetTemperature": .number(23)]],
        ["airFlow": ["windStep": .number(3)]],
    ])
    #expect(h.model.quickCool == nil)
}

@MainActor @Test func manualActionCancelsQuickCool() async {
    let h = Harness(state: acState(room: 30, windStep: 3))
    await h.model.start()
    await h.model.apply(Preset.defaults[3]).value
    #expect(h.model.quickCool != nil)
    await h.model.setSwing(true).value
    #expect(h.model.quickCool == nil)
    #expect(h.fake.controls.count == 3)
}

@MainActor @Test func errorBanners() async {
    let cases: [(ThinQError, String)] = [
        (.api(code: "2304", message: "Command not supported in POWER OFF"), "Ligue o ar primeiro."),
        (.api(code: "1222", message: "NOT_CONNECTED_DEVICE"), "O ar está sem internet."),
        (.api(code: "2201", message: "x"), "O ar recusou o comando."),
    ]
    for (error, text) in cases {
        let h = Harness(fake: FakeThinQ(controlResults: [.failure(error)]))
        await h.model.start()
        await h.model.setLight(false).value
        #expect(h.model.banner == text)
        #expect(h.model.state?.light == true)
    }
}

@MainActor @Test func bannerDisappearsAfter3s() async {
    let h = Harness()
    await h.model.start()
    h.model.setTariff(text: "abc")
    #expect(h.model.banner == "Tarifa inválida.")
    await h.advance(.seconds(3), sleepers: 3)
    await h.waitUntil { h.model.banner == nil }
    #expect(h.model.banner == nil)
}

@MainActor @Test func tariffUpdatesSettings() async {
    let h = Harness()
    h.model.setTariff(text: "R$ 1,10")
    #expect(h.model.settings.tariff == Decimal(string: "1.10"))
    #expect(h.model.costText(wh: 1000) == "R$ 1,10")
    h.model.setTariff(text: "abc")
    #expect(h.model.settings.tariff == Decimal(string: "1.10"))
    // Campo vazio apaga a tarifa: a energia mostra só kWh e o convite para preencher.
    h.model.setTariff(text: "  ")
    #expect(h.model.settings.tariff == nil)
    #expect(h.model.costText(wh: 1000) == nil)
}

@MainActor @Test func commandOnInvalidTokenStopsPolling() async {
    let fake = FakeThinQ(controlResults: [.failure(.api(code: "1103", message: "INVALID_TOKEN"))])
    let h = Harness(fake: fake)
    await h.model.start()
    await h.model.setLight(false).value
    #expect(h.model.connection == .invalidToken)
    let calls = fake.stateCalls
    for _ in 0..<12 { await h.advance(.seconds(5), sleepers: 0) }
    #expect(fake.stateCalls == calls)
}

@MainActor @Test func offlineAtLaunchKeepsTrying() async {
    let fake = FakeThinQ()
    fake.devicesError = .offline
    let h = Harness(fake: fake)
    await h.model.start()
    #expect(h.model.connection == .offline(lastRead: nil))
    #expect(fake.stateCalls == 0)

    fake.devicesError = nil
    await h.advance(.seconds(30))
    await h.waitUntil { h.model.state != nil }
    #expect(fake.stateCalls == 1)
    #expect(h.model.connection == .ok(lastRead: date(14, 0)))
    #expect(h.model.deviceAlias == "Ar-condicionado")
    #expect(h.model.energy != nil)
}

@MainActor @Test func invalidTokenStopsQuickCool() async {
    let h = Harness(state: acState(room: 30, windStep: 3))
    await h.model.start()
    await h.model.apply(Preset.defaults[3]).value
    #expect(h.model.quickCool != nil)

    h.fake.stateError = .api(code: "1218", message: "INVALID_TOKEN_AGAIN")
    await h.advance(.seconds(30), sleepers: 3)
    await h.waitUntil { h.model.connection == .invalidToken }
    #expect(h.model.connection == .invalidToken)
    #expect(h.model.quickCool == nil)
    let calls = h.fake.stateCalls
    for _ in 0..<60 { await h.advance(.seconds(60), sleepers: 0) }
    #expect(h.fake.stateCalls == calls)
}

@MainActor @Test func noTokenAtFirstLaunch() async {
    let suite = "armac-test-\(UUID().uuidString)"
    let model = AppModel(api: nil, clock: TestClock(), now: { date(14, 0) },
                         tokenStore: TokenStore(backend: MemoryKeychain()),
                         settingsStore: SettingsStore(defaults: UserDefaults(suiteName: suite)!),
                         presetStore: PresetStore(fileURL: FileManager.default.temporaryDirectory
                            .appendingPathComponent(suite).appendingPathComponent("p.json")),
                         calendar: fortaleza)
    await model.start()
    #expect(model.connection == .noToken)
    #expect(model.needsToken)
}

@MainActor @Test func noDevice() async {
    let h = Harness()
    h.fake.deviceList = .array([])
    await h.model.start()
    #expect(h.model.connection == .noDevice)
}

@Test func demoControlChangesState() async throws {
    let demo = DemoThinQ()
    let found = try await ACController.findAirConditioner(api: demo)
    #expect(found?.alias == "Ar-condicionado")
    let id = try #require(found?.id)
    try await demo.control(id, ["operation": ["airConOperationMode": .string("POWER_ON")]])
    try await demo.control(id, ["airFlow": ["windStrength": .string("AUTO")]])
    try await demo.control(id, ["timer": ["absoluteHourToStop": .number(1), "absoluteMinuteToStop": .number(30)]])
    let state = ACState(state: try await demo.state(id))
    #expect(state.power == true)
    #expect(state.fan == .auto)
    #expect(state.stopAt == HourMinute(hour: 1, minute: 30))
}

@MainActor @Test func presetsSaveUpdateDeleteAndPersist() throws {
    let suite = "armac-test-\(UUID().uuidString)"
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(suite).appendingPathComponent("p.json")
    let model = AppModel(api: nil, clock: TestClock(), now: { date(14, 0) },
                         tokenStore: TokenStore(backend: MemoryKeychain()),
                         settingsStore: SettingsStore(defaults: UserDefaults(suiteName: suite)!),
                         presetStore: PresetStore(fileURL: url),
                         calendar: fortaleza)
    let count = Preset.defaults.count
    var novo = Preset(id: UUID(), name: "Leitura", symbol: "book", changes: [.target(24.5), .fan(.auto)])
    model.savePreset(novo)
    #expect(model.presets.count == count + 1)
    #expect(model.presets.last == novo)

    novo.name = "Leitura à noite"
    model.savePreset(novo)
    #expect(model.presets.count == count + 1)
    #expect(model.presets.last?.name == "Leitura à noite")

    model.deletePreset(id: Preset.defaults[0].id)
    #expect(model.presets.count == count)
    #expect(model.presets.first?.id == Preset.defaults[1].id)

    let reloaded = PresetStore(fileURL: url).load()
    #expect(reloaded == model.presets)
}

@MainActor @Test func appSettingsTogglesPersist() {
    let suite = "armac-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    let model = AppModel(api: nil, clock: TestClock(), now: { date(14, 0) },
                         tokenStore: TokenStore(backend: MemoryKeychain()),
                         settingsStore: SettingsStore(defaults: defaults),
                         presetStore: PresetStore(fileURL: FileManager.default.temporaryDirectory
                            .appendingPathComponent(suite).appendingPathComponent("p.json")),
                         calendar: fortaleza)
    model.setLaunchAtLogin(true)
    #expect(model.settings.launchAtLogin == true)
    let saved = SettingsStore(defaults: defaults).load()
    #expect(saved.launchAtLogin == true)
}

/// A TV grava host e MACs no mesmo lugar depois de o ar abrir: mudar a tarifa não apaga isso.
@MainActor @Test func acSettingsKeepTVFields() {
    let suite = "armac-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    let store = SettingsStore(defaults: defaults)
    let model = AppModel(api: nil, clock: TestClock(), now: { date(14, 0) },
                         tokenStore: TokenStore(backend: MemoryKeychain()),
                         settingsStore: store,
                         presetStore: PresetStore(fileURL: FileManager.default.temporaryDirectory
                            .appendingPathComponent(suite).appendingPathComponent("p.json")),
                         calendar: fortaleza)
    store.update { $0.tvHost = "192.0.2.10"; $0.tvMACs = ["AA:BB:CC:00:00:01"] }
    model.setTariff(text: "1,10")
    model.setLaunchAtLogin(true)
    model.setTariff(text: "")
    let saved = store.load()
    #expect(saved.tvHost == "192.0.2.10")
    #expect(saved.tvMACs == ["AA:BB:CC:00:00:01"])
    #expect(saved.launchAtLogin)
    #expect(saved.tariff == nil)
}

@MainActor @Test func deviceModelComesFromDeviceList() async {
    let h = Harness()
    h.fake.deviceList = .array([.object([
        "deviceId": .string("DEVICE-1"),
        "deviceInfo": .object(["deviceType": .string("DEVICE_AIR_CONDITIONER"),
                               "alias": .string("Sala de teste"), "modelName": .string("RAC_TEST")]),
    ])])
    await h.model.start()
    #expect(h.model.deviceAlias == "Sala de teste")
    #expect(h.model.deviceModel == "RAC_TEST")
}

@MainActor @Test func windowKeepsFastPollingAfterMenuCloses() async {
    let h = Harness()
    await h.model.start()
    #expect(h.fake.stateCalls == 1)
    h.model.windowVisibility(true)
    h.model.menuVisibility(true)
    h.model.menuVisibility(false)
    await h.advance(.seconds(5))
    await h.waitUntil { h.fake.stateCalls == 2 }
    #expect(h.fake.stateCalls == 2)

    h.model.windowVisibility(false)
    await h.advance(.seconds(5))
    #expect(h.fake.stateCalls == 2)
    await h.advance(.seconds(25))
    await h.waitUntil { h.fake.stateCalls == 3 }
    #expect(h.fake.stateCalls == 3)
}

/// Keychain que recusa gravar.
private struct FailingKeychain: KeychainBackend {
    func read(service: String) -> String? { nil }
    func write(service: String, value: String) throws { throw KeychainError(status: -25293) }
}

@MainActor @Test func rejectedTokenKeepsOnboardingWithError() async {
    let h = Harness()
    h.fake.devicesError = .api(code: "1103", message: "INVALID_TOKEN")
    await h.model.start()
    let result = await h.model.saveToken("token-ruim")
    #expect(result == .rejected)
    #expect(h.model.tokenAttempt == .rejected)
    #expect(h.model.needsToken)
    #expect(h.model.connection == .invalidToken)
    #expect(h.model.tokenAttempt.message == "A LG recusou este token.")
}

@MainActor @Test func keychainFailureIsReported() async {
    let suite = "armac-test-\(UUID().uuidString)"
    let model = AppModel(api: nil, clock: TestClock(), now: { date(14, 0) },
                         tokenStore: TokenStore(backend: FailingKeychain()),
                         settingsStore: SettingsStore(defaults: UserDefaults(suiteName: suite)!),
                         presetStore: PresetStore(fileURL: FileManager.default.temporaryDirectory
                            .appendingPathComponent(suite).appendingPathComponent("p.json")),
                         calendar: fortaleza,
                         makeClient: { _, _ in FakeThinQ() })
    await model.start()
    #expect(model.needsToken)
    let result = await model.saveToken("qualquer")
    #expect(result == .keychainFailed)
    #expect(model.tokenAttempt.message == "Não deu para salvar o token no Keychain.")
    #expect(model.needsToken)
}

@MainActor @Test func acceptedTokenLeavesOnboarding() async {
    let h = Harness()
    h.fake.devicesError = .api(code: "1103", message: "INVALID_TOKEN")
    await h.model.start()
    #expect(h.model.needsToken)
    h.fake.devicesError = nil
    let result = await h.model.saveToken("token-bom")
    #expect(result == .idle)
    #expect(h.model.tokenAttempt == .idle)
    #expect(h.model.tokenAttempt.message == nil)
    #expect(!h.model.needsToken)
    #expect(h.model.connection == .ok(lastRead: date(14, 0)))
}

// MARK: - Revisão final

/// Modelo sem API injetada: cada token vira um FakeThinQ; "token-ruim" é recusado pela LG.
@MainActor
private func tokenModel(store: TokenStore, offline: Bool = false) -> AppModel {
    let suite = "armac-test-\(UUID().uuidString)"
    return AppModel(api: nil, clock: TestClock(), now: { date(14, 0) },
                    tokenStore: store,
                    settingsStore: SettingsStore(defaults: UserDefaults(suiteName: suite)!),
                    presetStore: PresetStore(fileURL: FileManager.default.temporaryDirectory
                        .appendingPathComponent(suite).appendingPathComponent("p.json")),
                    calendar: fortaleza,
                    makeClient: { token, _ in
                        let fake = FakeThinQ()
                        fake.deviceList = .array([.object([
                            "deviceId": .string("DEVICE-1"),
                            "deviceInfo": .object(["deviceType": .string("DEVICE_AIR_CONDITIONER")]),
                        ])])
                        fake.stateValue = acState()
                        if token == "token-ruim" { fake.devicesError = .api(code: "1103", message: "INVALID_TOKEN") }
                        if offline { fake.devicesError = .offline }
                        return fake
                    })
}

@MainActor @Test func badTokenKeepsTheOldOne() async throws {
    let store = TokenStore(backend: MemoryKeychain())
    try store.save("token-velho")
    let model = tokenModel(store: store)
    await model.start()
    #expect(model.connection == .ok(lastRead: date(14, 0)))
    let result = await model.saveToken("token-ruim")
    #expect(result == .rejected)
    #expect(model.tokenAttempt.message == "A LG recusou este token.")
    #expect(store.token() == "token-velho")
    #expect(model.connection == .ok(lastRead: date(14, 0)))
    #expect(!model.needsToken)
}

@MainActor @Test func goodTokenReplacesTheOldOne() async throws {
    let store = TokenStore(backend: MemoryKeychain())
    try store.save("token-velho")
    let model = tokenModel(store: store)
    await model.start()
    let result = await model.saveToken(" token-novo \n")
    #expect(result == .idle)
    #expect(store.token() == "token-novo")
    #expect(model.connection == .ok(lastRead: date(14, 0)))
}

@MainActor @Test func tokenIsSavedWhenOffline() async {
    let store = TokenStore(backend: MemoryKeychain())
    let model = tokenModel(store: store, offline: true)
    await model.start()
    #expect(model.connection == .noToken)
    let result = await model.saveToken("token-novo")
    #expect(result == .idle)
    #expect(store.token() == "token-novo")
    #expect(model.connection == .offline(lastRead: nil))
}

@MainActor @Test func presetFailureMidwayShowsTheRealState() async {
    let fake = FakeThinQ(controlResults: [.success(()), .failure(.api(code: "2201", message: "x"))])
    let h = Harness(fake: fake, at: date(22, 30))
    await h.model.start()
    // A primeira parte (alvo 25) chegou ao ar; a segunda (ventilação) falhou.
    fake.stateValue = acState(target: 25)
    await h.model.apply(Preset.defaults[0]).value
    #expect(fake.controls.count == 2)
    #expect(h.model.banner == "O ar recusou o comando.")
    #expect(h.model.state?.target == 25)
    #expect(h.model.state?.fan == .level(5))
}

@MainActor @Test func cancelTimerWithoutTimerSendsNothing() async {
    let h = Harness()
    await h.model.start()
    await h.model.setStart(nil).value
    await h.model.setStop(nil).value
    #expect(h.fake.controls.isEmpty)
}

@MainActor @Test func cancelTimerWithTimerIsSent() async {
    var state = acState()
    if case .object(var o) = state {
        o["timer"] = .object(["absoluteStartTimer": .string("UNSET"), "absoluteStopTimer": .string("SET"),
                              "absoluteHourToStop": .number(23), "absoluteMinuteToStop": .number(0)])
        state = .object(o)
    }
    let h = Harness(state: state)
    await h.model.start()
    #expect(h.model.state?.stopAt == HourMinute(hour: 23, minute: 0))
    await h.model.setStop(nil).value
    #expect(h.fake.controls == [["timer": ["absoluteStopTimer": .string("UNSET")]]])
}

@MainActor @Test func refreshEnergyAtMostOncePerMinute() async {
    let h = Harness()
    await h.model.start()
    #expect(h.fake.energyQueries.count == 2)
    await h.model.refreshEnergy()
    #expect(h.fake.energyQueries.count == 2)
    h.now.value = date(14, 1).addingTimeInterval(1)
    await h.model.refreshEnergy()
    #expect(h.fake.energyQueries.count == 4)
}

@MainActor @Test func energyReloadsWhenTheDayChanges() async {
    let h = Harness(at: date(23, 59))
    await h.model.start()
    #expect(h.fake.energyQueries.count == 2)
    h.now.value = date(23, 59).addingTimeInterval(90)
    await h.advance(.seconds(30))
    await h.waitUntil { h.fake.energyQueries.count == 4 }
    #expect(h.fake.energyQueries.count == 4)
    #expect(h.fake.energyQueries.last?.end == "202612")
    #expect(h.fake.energyQueries[2].end == "20261211")
}

@MainActor @Test func energyDoesNotReloadOnSameDayPoll() async {
    let h = Harness()
    await h.model.start()
    await h.advance(.seconds(30))
    await h.waitUntil { h.fake.stateCalls == 2 }
    #expect(h.fake.energyQueries.count == 2)
}

@MainActor @Test func quittingDuringQuickCoolRestoresSettings() async {
    let h = Harness(state: acState(room: 30, windStep: 3))
    await h.model.start()
    await h.model.apply(Preset.defaults[3]).value
    #expect(h.model.quickCool != nil)
    // O ar já está a 16° no nível 5 quando o Mac sai.
    h.fake.stateValue = acState(target: 16, room: 28, windStep: 5)
    await h.advance(.seconds(30), sleepers: 3)
    await h.waitUntil { h.model.state?.fan == .level(5) }
    await h.model.finishQuickCoolBeforeQuit()
    #expect(h.model.quickCool == nil)
    #expect(Array(h.fake.controls.dropFirst(2)) == [
        ["temperature": ["targetTemperature": .number(23)]],
        ["airFlow": ["windStep": .number(3)]],
    ])
}

@MainActor @Test func quittingWithoutQuickCoolSendsNothing() async {
    let h = Harness()
    await h.model.start()
    await h.model.finishQuickCoolBeforeQuit()
    #expect(h.fake.controls.isEmpty)
}

/// Keychain em memória que anota se alguma leitura ou gravação rodou na thread principal.
private final class ThreadCheckingKeychain: KeychainBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: String] = [:]
    private var _mainThreadCalls = 0
    private var _calls = 0
    var mainThreadCalls: Int { lock.withLock { _mainThreadCalls } }
    var calls: Int { lock.withLock { _calls } }

    private func note() {
        let main = Thread.isMainThread
        lock.withLock {
            _calls += 1
            if main { _mainThreadCalls += 1 }
        }
    }

    func read(service: String) -> String? {
        note()
        return lock.withLock { items[service] }
    }

    func write(service: String, value: String) throws {
        note()
        lock.withLock { items[service] = value }
    }
}

@MainActor @Test func tokenKeychainNeverOnMainThread() async {
    // O aviso de senha do Keychain trava quem chama: na thread principal, congelava o menu.
    let keychain = ThreadCheckingKeychain()
    let model = tokenModel(store: TokenStore(backend: keychain))
    await model.start()
    let result = await model.saveToken("token-novo")
    #expect(result == .idle)
    #expect(keychain.calls > 0)
    #expect(keychain.mainThreadCalls == 0)
}

/// Keychain cuja primeira leitura fica presa (aviso de senha na tela) e devolve o valor do momento
/// em que começou. As outras leituras passam direto.
private final class SlowFirstReadKeychain: KeychainBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: String] = [:]
    private var _entered = 0
    let gate = DispatchSemaphore(value: 0)
    var entered: Int { lock.withLock { _entered } }

    func read(service: String) -> String? {
        let (first, snapshot): (Bool, String?) = lock.withLock {
            _entered += 1
            return (_entered == 1, items[service])
        }
        if first { gate.wait() }
        return snapshot
    }

    func write(service: String, value: String) throws { lock.withLock { items[service] = value } }
}

@MainActor @Test func olderStartDoesNotOverwriteNewerOne() async {
    // A abertura lê o token e o Keychain segura a leitura. Enquanto isso, a pessoa cola um token novo.
    let keychain = SlowFirstReadKeychain()
    let model = tokenModel(store: TokenStore(backend: keychain))
    let first = Task { await model.start() }
    for _ in 0..<5000 where keychain.entered < 1 { try? await Task.sleep(for: .milliseconds(1)) }
    let result = await model.saveToken("token-novo")
    #expect(result == .idle)
    #expect(model.connection == .ok(lastRead: date(14, 0)))
    // A leitura antiga volta sem token: ela não pode desfazer a conexão nova.
    keychain.gate.signal()
    await first.value
    #expect(model.connection == .ok(lastRead: date(14, 0)))
    #expect(!model.needsToken)
}
