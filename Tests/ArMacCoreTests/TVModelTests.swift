import Foundation
import Testing
@testable import ArMacCore

// MARK: - Apoio

/// TV falsa: responde aos pedidos SSAP e grava cada pedido recebido (uri + payload).
private final class FakeTV: @unchecked Sendable {
    private let lock = NSLock()
    private var _requests: [(uri: String, payload: JSONValue)] = []
    private var _sockets: [FakeTVSocket] = []
    private var _opens = 0

    var key = "K1"
    /// Resposta ao registro: "registered" (padrão), "error" (chave recusada) ou "prompt" (espera o usuário).
    var register = "registered"
    var failOpen = false
    var volume = 10
    var muted = false
    var power = "Active"
    /// URIs que respondem com `returnValue: false`.
    var failing: Set<String> = []
    var wifiMAC: String? = "AA:BB:CC:00:00:01"
    var wiredMAC: String? = "AA:BB:CC:00:00:02"
    /// Segura a resposta de `getVolume` até o teste soltar com `releaseVolume()`.
    var holdVolume = false
    private var heldVolume: [String] = []

    var requests: [(uri: String, payload: JSONValue)] { lock.withLock { _requests } }
    var uris: [String] { requests.map(\.uri) }
    var sockets: [FakeTVSocket] { lock.withLock { _sockets } }
    var opens: Int { lock.withLock { _opens } }

    func count(_ uri: String) -> Int { uris.filter { $0 == uri }.count }

    var hasHeldVolume: Bool { lock.withLock { !heldVolume.isEmpty } }

    /// Entrega a resposta de volume segurada no socket principal mais novo.
    func releaseVolume() {
        let held: [String] = lock.withLock { defer { heldVolume = [] }; return heldVolume }
        sockets.last?.push(held)
    }

    func makeSocket() -> FakeTVSocket {
        let socket = FakeTVSocket { [unowned self] text in self.answer(text) }
        lock.withLock { _sockets.append(socket); _opens += 1 }
        return socket
    }

    private func answer(_ text: String) -> [String] {
        // Botões do controle chegam como texto simples, sem resposta.
        guard text.hasPrefix("{") else { return [] }
        let msg = tvJSON(text)
        let id = msg["id"]?.string ?? ""
        if msg["type"]?.string == "register" {
            switch register {
            case "error":
                return [tvText(.object(["type": .string("error"), "id": .string(id),
                                        "error": .string("403"), "payload": .object([:])]))]
            case "prompt":
                return [tvResponse(id, ["pairingType": .string("PROMPT"), "returnValue": .bool(true)])]
            default:
                return [registered(key)]
            }
        }
        let uri = msg["uri"]?.string ?? ""
        lock.withLock { _requests.append((uri, msg["payload"] ?? .null)) }
        if failing.contains(uri) {
            return [tvResponse(id, ["returnValue": .bool(false), "errorText": .string("não")])]
        }
        switch uri {
        case "ssap://com.webos.service.tvpower/power/getPowerState":
            return [tvResponse(id, ["state": .string(power)])]
        case "ssap://audio/getVolume":
            let reply = [tvResponse(id, ["volumeStatus": .object(["volume": .number(Double(volume)),
                                                                  "muteStatus": .bool(muted)])])]
            guard holdVolume else { return reply }
            lock.withLock { heldVolume += reply }
            return []
        case "ssap://com.webos.applicationManager/getForegroundAppInfo":
            return [tvResponse(id, ["appId": .string("app.a")])]
        case "ssap://com.webos.applicationManager/listLaunchPoints":
            return [tvResponse(id, ["launchPoints": .array([
                .object(["id": .string("app.a"), "title": .string("App A")]),
                .object(["id": .string("app.b"), "title": .string("App B")]),
            ])])]
        case "ssap://tv/getExternalInputList":
            return [tvResponse(id, ["devices": .array([
                .object(["id": .string("HDMI_1"), "label": .string("HDMI 1"), "appId": .string("hdmi1")]),
            ])])]
        case "ssap://com.webos.service.networkinput/getPointerInputSocket":
            return [tvResponse(id, ["socketPath": .string("wss://192.0.2.10:3001/resources/pointer")])]
        case "ssap://com.webos.service.connectionmanager/getinfo":
            var p: [String: JSONValue] = ["returnValue": .bool(true)]
            if let wifiMAC { p["wifiInfo"] = .object(["macAddress": .string(wifiMAC)]) }
            if let wiredMAC { p["wiredInfo"] = .object(["macAddress": .string(wiredMAC)]) }
            return [tvResponse(id, p)]
        default:
            return [tvResponse(id, ["returnValue": .bool(true)])]
        }
    }
}

private func registered(_ key: String) -> String {
    tvText(.object(["type": .string("registered"), "id": .string("register_0"),
                    "payload": .object(["client-key": .string(key)])]))
}

/// Fábrica que abre um socket novo da TV falsa a cada conexão.
private final class FakeTVFactory: TVSocketFactory, @unchecked Sendable {
    let tv: FakeTV
    init(tv: FakeTV) { self.tv = tv }
    func open(_ url: URL) async throws -> TVSocket {
        if tv.failOpen { throw URLError(.cannotConnectToHost) }
        return tv.makeSocket()
    }
    func download(_ url: URL) async throws -> Data { Data("IMG".utf8) }
}

private final class WakeRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _calls: [[String]] = []
    var calls: [[String]] { lock.withLock { _calls } }
    func record(_ macs: [String]) { lock.withLock { _calls.append(macs) } }
}

@MainActor
private struct TVHarness {
    let tv = FakeTV()
    let clock = TestClock()
    let keychain: KeychainBackend
    let settings: SettingsStore
    let wakes = WakeRecorder()
    let model: TVModel

    init(host: String? = "192.0.2.10", key: String? = "K1", macs: [String] = [], discovered: String? = nil,
         keychain: KeychainBackend = MemoryKeychain()) {
        self.keychain = keychain
        let suite = "armac-tv-test-\(UUID().uuidString)"
        settings = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        var s = settings.load()
        s.tvHost = host
        s.tvMACs = macs
        settings.save(s)
        let keyStore = TVKeyStore(backend: keychain)
        if let key { try? keyStore.save(key) }
        let factory = FakeTVFactory(tv: tv)
        let wakes = self.wakes
        model = TVModel(settings: settings, keyStore: keyStore, clock: clock,
                        makeClient: { host, key in
                            TVClient(host: host, clientKey: key, factory: factory,
                                     connectTimeout: .seconds(30), pairingTimeout: .seconds(30),
                                     requestTimeout: .seconds(30))
                        },
                        discover: { discovered },
                        wake: { macs in wakes.record(macs); return true })
    }

    /// Chave no Keychain depois de terminar as gravações em andamento (elas rodam fora da thread principal).
    func storedKey() async -> String? {
        await model.keyWritesFinished()
        return try? TVKeyStore(backend: keychain).load()
    }

    func settle() async {
        for _ in 0..<5 { try? await Task.sleep(for: .milliseconds(2)) }
    }

    func waitUntil(_ condition: () -> Bool) async {
        // Até ~10 s; sai assim que a condição vale.
        for _ in 0..<5000 where !condition() { try? await Task.sleep(for: .milliseconds(2)) }
    }

    /// Avança o relógio só depois de `sleepers` tarefas estarem dormindo nele.
    func advance(_ d: Duration, sleepers: Int = 1) async {
        await waitUntil { clock.sleeperCount >= sleepers }
        #expect(clock.sleeperCount >= sleepers, "relógio avançado antes de as tarefas dormirem")
        clock.advance(by: d)
        await settle()
    }
}

// MARK: - Testes

@MainActor @Test func noHostIsNotSetUp() async {
    let h = TVHarness(host: nil)
    #expect(h.model.status == .notSetUp)
    await h.model.refresh()
    #expect(h.model.status == .notSetUp)
    #expect(h.tv.opens == 0)
}

@MainActor @Test func refreshReadsState() async {
    let h = TVHarness()
    await h.model.refresh()
    #expect(h.model.status == .ready)
    #expect(h.model.state?.isOn == true)
    #expect(h.model.state?.volume == 10)
    #expect(h.model.state?.currentTitle == "App A")
}

@MainActor @Test func pairingStoresKeyAndMACs() async {
    let h = TVHarness(host: nil, key: nil, discovered: "192.0.2.10")
    h.tv.key = "NEW"
    h.tv.register = "prompt"
    let pairing = Task { await h.model.pair() }
    await h.waitUntil { h.model.status == .pairing }
    #expect(h.model.status == .pairing)
    await h.waitUntil { !h.tv.sockets.isEmpty }
    h.tv.sockets[0].push([registered("NEW")])
    await pairing.value
    #expect(h.model.status == .ready)
    #expect(await h.storedKey() == "NEW")
    let s = h.settings.load()
    #expect(s.tvHost == "192.0.2.10")
    #expect(s.tvMACs == ["AA:BB:CC:00:00:01", "AA:BB:CC:00:00:02"])
    #expect(h.model.canPowerOn)
    #expect(h.model.state?.volume == 10)
}

@MainActor @Test func pairingWithoutTVShowsBanner() async {
    let h = TVHarness(host: nil, key: nil, discovered: nil)
    await h.model.pair()
    #expect(h.model.status == .notSetUp)
    #expect(h.model.banner == "Nenhuma TV encontrada na rede.")
}

@MainActor @Test func connectSavesMACs() async {
    let h = TVHarness()
    h.tv.wiredMAC = nil
    await h.model.refresh()
    await h.waitUntil { !h.model.macs.isEmpty }
    #expect(h.settings.load().tvMACs == ["AA:BB:CC:00:00:01"])
}

@MainActor @Test func rejectedKeyKeepsHost() async {
    let h = TVHarness()
    h.tv.register = "error"
    await h.model.refresh()
    #expect(h.model.status == .keyRejected)
    #expect(h.settings.load().tvHost == "192.0.2.10")
    // Com a chave recusada, as consultas param de insistir até parear de novo.
    let opens = h.tv.opens
    await h.model.refresh()
    #expect(h.tv.opens == opens)
}

@MainActor @Test func pairAfterRejectedKeyAsksTVAgain() async {
    let h = TVHarness()
    h.tv.register = "error"
    await h.model.refresh()
    h.tv.register = "registered"
    h.tv.key = "K2"
    await h.model.pair()
    #expect(h.model.status == .ready)
    #expect(await h.storedKey() == "K2")
    let reg = tvJSON(h.tv.sockets.last!.sent[0])
    #expect(reg["payload"]?["client-key"] == nil)
}

@MainActor @Test func unreachableRetriesOnNextPoll() async {
    let h = TVHarness()
    h.tv.failOpen = true
    h.model.visibility(true)
    await h.waitUntil { h.model.status == .unreachable }
    #expect(h.model.status == .unreachable)
    #expect(h.model.state == nil)
    h.tv.failOpen = false
    await h.advance(.seconds(5))
    await h.waitUntil { h.model.state != nil }
    #expect(h.model.status == .ready)
    #expect(h.model.state?.volume == 10)
    h.model.visibility(false)
}

@MainActor @Test func lostConnectionReconnects() async {
    let h = TVHarness()
    await h.model.refresh()
    h.tv.sockets[0].close()
    await h.settle()
    await h.model.setMute(true).value
    #expect(h.tv.opens == 2)
    #expect(h.tv.count("ssap://audio/setMute") == 1)
    #expect(h.model.state?.muted == true)
    #expect(h.model.banner == nil)
}

@MainActor @Test func volumeOptimisticAndUndoneOnError() async {
    let h = TVHarness()
    await h.model.refresh()
    await h.model.setVolume(20).value
    #expect(h.model.state?.volume == 20)
    #expect(h.tv.requests.last?.payload["volume"]?.int == 20)

    h.tv.failing = ["ssap://audio/setVolume"]
    let task = h.model.setVolume(30)
    #expect(h.model.state?.volume == 30)
    await task.value
    #expect(h.model.state?.volume == 20)
    #expect(h.model.banner == "A TV recusou o comando.")
}

@MainActor @Test func quickVolumeStepsSendOneCommand() async {
    let h = TVHarness()
    await h.model.refresh()
    // Dois sonos no relógio: o fechamento por falta de uso (60 s) e o stepper.
    h.model.stepVolume(by: 1)
    await h.advance(.milliseconds(300), sleepers: 2)
    h.model.stepVolume(by: 1)
    #expect(h.model.state?.volume == 12)
    await h.advance(.milliseconds(500), sleepers: 2)
    #expect(h.tv.count("ssap://audio/setVolume") == 0)
    await h.advance(.milliseconds(100), sleepers: 2)
    await h.waitUntil { h.tv.count("ssap://audio/setVolume") == 1 }
    #expect(h.tv.count("ssap://audio/setVolume") == 1)
    #expect(h.tv.requests.last { $0.uri == "ssap://audio/setVolume" }?.payload["volume"]?.int == 12)
    #expect(h.model.state?.volume == 12)
}

@MainActor @Test func powerOnWithoutMACShowsHint() async {
    let h = TVHarness(macs: [])
    #expect(!h.model.canPowerOn)
    await h.model.setPower(true).value
    #expect(h.model.banner == "Pareie a TV com ela ligada para poder ligá-la pelo Mac.")
    #expect(h.wakes.calls.isEmpty)
}

@MainActor @Test func powerOnWakesThenConnects() async {
    let h = TVHarness(macs: ["AA:BB:CC:00:00:01"])
    h.tv.failOpen = true
    let task = h.model.setPower(true)
    await h.waitUntil { !h.wakes.calls.isEmpty }
    #expect(h.wakes.calls == [["AA:BB:CC:00:00:01"]])
    #expect(h.model.isWaking)
    await h.advance(.seconds(2))
    h.tv.failOpen = false
    await h.advance(.seconds(2))
    await task.value
    #expect(h.model.status == .ready)
    #expect(h.model.state?.isOn == true)
    #expect(!h.model.isWaking)
}

@MainActor @Test func powerOnGivesUpAfter20Seconds() async {
    let h = TVHarness(macs: ["AA:BB:CC:00:00:01"])
    h.tv.failOpen = true
    let task = h.model.setPower(true)
    for _ in 0..<10 { await h.advance(.seconds(2)) }
    await task.value
    #expect(h.model.banner == "A TV não respondeu. Confira se ela está na mesma rede.")
    #expect(!h.model.isWaking)
    #expect(h.tv.opens == 0)
}

@MainActor @Test func powerOffSendsTurnOff() async {
    let h = TVHarness()
    await h.model.refresh()
    await h.model.setPower(false).value
    #expect(h.tv.count("ssap://system/turnOff") == 1)
    #expect(h.model.state?.isOn == false)
}

@MainActor @Test func launchInputAndButton() async {
    let h = TVHarness()
    await h.model.refresh()
    await h.model.launch("app.b").value
    #expect(h.model.state?.appID == "app.b")
    await h.model.switchInput("HDMI_1").value
    #expect(h.model.state?.appID == "hdmi1")
    #expect(h.tv.requests.last?.payload["inputId"]?.string == "HDMI_1")
    await h.model.press(.home).value
    await h.waitUntil { h.tv.sockets.contains { $0.sent.contains("type:button\nname:HOME\n\n") } }
    #expect(h.tv.sockets.contains { $0.sent.contains("type:button\nname:HOME\n\n") })
}

@MainActor @Test func closesSocketAfterIdleMinute() async {
    let h = TVHarness()
    h.model.visibility(true)
    await h.waitUntil { h.model.status == .ready }
    h.model.visibility(false)
    let socket = h.tv.sockets[0]
    await h.advance(.seconds(59))
    #expect(!socket.isClosed)
    await h.advance(.seconds(1))
    await h.waitUntil { socket.isClosed }
    #expect(socket.isClosed)
}

@MainActor @Test func forgetClearsSetup() async {
    let h = TVHarness(macs: ["AA:BB:CC:00:00:01"])
    await h.model.refresh()
    h.model.forget()
    #expect(h.model.status == .notSetUp)
    #expect(h.model.state == nil)
    #expect(await h.storedKey() == nil)
    let s = h.settings.load()
    #expect(s.tvHost == nil)
    #expect(s.tvMACs.isEmpty)
}

@MainActor @Test func demoWorksWithoutNetwork() async {
    let suite = "armac-tv-demo-test-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = TVModel.demo(defaults: defaults)
    await model.refresh()
    #expect(model.status == .ready)
    #expect(model.state?.isOn == true)
    #expect(model.canPowerOn)
    let before = model.state?.volume ?? 0
    await model.setVolume(before + 1).value
    await model.refresh()
    #expect(model.state?.volume == before + 1)
}

@MainActor @Test func forgetStopsPairingWait() async {
    let h = TVHarness(key: nil)
    h.tv.register = "prompt"
    let pairing = Task { await h.model.pair() }
    await h.waitUntil { h.model.status == .pairing && !h.tv.sockets.isEmpty }
    h.model.forget()
    await pairing.value
    #expect(h.model.status == .notSetUp)
    #expect(h.tv.sockets[0].isClosed)
    #expect(await h.storedKey() == nil)
}

/// Leitura que começou antes de um comando não desfaz a mudança confirmada.
@MainActor @Test func staleReadKeepsConfirmedChange() async {
    let h = TVHarness()
    await h.model.refresh()
    #expect(h.model.state?.volume == 10)
    h.tv.holdVolume = true
    let reading = Task { await h.model.refresh() }
    await h.waitUntil { h.tv.hasHeldVolume }
    await h.model.setVolume(20).value
    #expect(h.model.state?.volume == 20)
    h.tv.releaseVolume()
    await reading.value
    #expect(h.model.state?.volume == 20)
}

/// Socket caído sem aviso: a consulta conecta de novo e lê, sem mostrar "fora de alcance".
@MainActor @Test func readReconnectsAfterSilentDrop() async {
    let h = TVHarness()
    await h.model.refresh()
    h.tv.sockets[0].close()
    await h.settle()
    h.tv.volume = 15
    await h.model.refresh()
    #expect(h.tv.opens == 2)
    #expect(h.model.status == .ready)
    #expect(h.model.state?.volume == 15)
}

/// Comando durante o pareamento não troca o status nem abre outra conexão.
@MainActor @Test func commandWhilePairingKeepsStatus() async {
    let h = TVHarness(key: nil)
    h.tv.register = "prompt"
    let pairing = Task { await h.model.pair() }
    await h.waitUntil { h.model.status == .pairing && !h.tv.sockets.isEmpty }
    await h.model.setMute(true).value
    #expect(h.model.status == .pairing)
    #expect(h.tv.opens == 1)
    #expect(h.model.banner == nil)
    h.tv.sockets[0].push([registered("NEW")])
    await pairing.value
    #expect(h.model.status == .ready)
}

@MainActor @Test func setHostSavesAndReconnects() async {
    let h = TVHarness(host: "192.0.2.10")
    await h.model.refresh()
    #expect(h.model.status == .ready)
    #expect(h.model.setHost(" 192.0.2.20 "))
    #expect(h.model.host == "192.0.2.20")
    #expect(h.settings.load().tvHost == "192.0.2.20")
    #expect(h.model.state == nil)
    #expect(h.model.status == .connecting)
    await h.model.refresh()
    #expect(h.model.status == .ready)
}

@MainActor @Test func setHostRejectsInvalidText() async {
    let h = TVHarness(host: "192.0.2.10")
    #expect(!h.model.setHost("não é ip"))
    #expect(h.model.host == "192.0.2.10")
    #expect(h.settings.load().tvHost == "192.0.2.10")
}

@MainActor @Test func setHostAfterRejectedKeyTriesAgain() async {
    let h = TVHarness()
    h.tv.register = "error"
    await h.model.refresh()
    #expect(h.model.status == .keyRejected)
    h.tv.register = "registered"
    #expect(h.model.setHost("192.0.2.11"))
    await h.model.refresh()
    #expect(h.model.status == .ready)
}

@MainActor @Test func searchNetworkFillsHost() async {
    let h = TVHarness(host: nil, key: nil, discovered: "192.0.2.30")
    await h.model.searchNetwork()
    #expect(h.model.host == "192.0.2.30")
    #expect(h.settings.load().tvHost == "192.0.2.30")
    #expect(!h.model.isSearching)
    // Sem chave: ainda falta parear.
    await h.model.refresh()
    #expect(h.model.status == .notSetUp)
}

@MainActor @Test func searchNetworkWithoutTVShowsBanner() async {
    let h = TVHarness(host: "192.0.2.10", discovered: nil)
    await h.model.searchNetwork()
    #expect(h.model.host == "192.0.2.10")
    #expect(h.model.banner == "Nenhuma TV encontrada na rede.")
}

@MainActor @Test func setHostDuringPairingIsIgnored() async {
    let h = TVHarness(key: nil)
    h.tv.register = "prompt"
    let pairing = Task { await h.model.pair() }
    await h.waitUntil { h.model.status == .pairing }
    #expect(!h.model.setHost("192.0.2.20"))
    #expect(h.model.host == "192.0.2.10")
    #expect(h.settings.load().tvHost == "192.0.2.10")
    #expect(h.model.status == .pairing)
    await h.waitUntil { !h.tv.sockets.isEmpty }
    h.tv.sockets[0].push([registered("NEW")])
    await pairing.value
    #expect(h.model.status == .ready)
    #expect(h.model.host == "192.0.2.10")
}

// MARK: - Keychain fora da thread principal

/// Keychain em memória que conta leituras, pode segurar a leitura (semáforo) e recusar as primeiras.
private final class ControlledKeychain: KeychainBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: String]
    private var _reads = 0
    private var _entered = 0
    var denials = 0
    let gate: DispatchSemaphore?

    init(_ items: [String: String], gated: Bool = false) {
        self.items = items
        gate = gated ? DispatchSemaphore(value: 0) : nil
    }

    var reads: Int { lock.withLock { _reads } }
    /// Leituras que já começaram (inclusive as presas no semáforo).
    var entered: Int { lock.withLock { _entered } }
    func item(_ service: String) -> String? { lock.withLock { items[service] } }

    /// O valor é o do momento em que a leitura começou, como no Keychain real: o aviso de senha
    /// segura a resposta de uma leitura que já começou.
    func read(service: String) throws -> String? {
        let snapshot: String? = lock.withLock {
            _entered += 1
            return items[service]
        }
        gate?.wait()
        gate?.signal() // depois de solto, as próximas leituras passam direto
        return try lock.withLock {
            _reads += 1
            if denials > 0 {
                denials -= 1
                throw KeychainError(status: errSecUserCanceled)
            }
            return snapshot
        }
    }

    func write(service: String, value: String) throws { lock.withLock { items[service] = value } }
}

@MainActor @Test func forgetDuringSlowLoadKeepsKeyForgotten() async {
    // Só o item antigo existe: a leitura vai migrar a chave para o item próprio.
    let keychain = ControlledKeychain(["armac-tv-client-key": "OLD"], gated: true)
    let h = TVHarness(key: nil, keychain: keychain)
    // A leitura da abertura está presa no Keychain (aviso de senha na tela).
    await h.waitUntil { keychain.entered >= 1 }
    #expect(keychain.entered == 1)
    h.model.forget()
    keychain.gate?.signal()
    await h.model.keyWritesFinished()
    #expect(keychain.item(TVKeyStore.service) == "")
    #expect(await h.storedKey() == nil)
    // Com um endereço de novo, a TV continua sem chave: nada de parear com a chave esquecida.
    h.model.setHost("192.0.2.10")
    await h.model.refresh()
    #expect(h.model.status == .notSetUp)
    #expect(h.tv.opens == 0)
}

@MainActor @Test func newKeyFromConnectIsUsedWithoutReadingAgain() async {
    let keychain = ControlledKeychain([TVKeyStore.service: "K1"])
    let h = TVHarness(key: nil, keychain: keychain)
    h.tv.key = "K2" // a TV devolve outra chave no registro
    await h.model.refresh()
    #expect(h.model.status == .ready)
    let reads = keychain.reads
    #expect(await h.storedKey() == "K2")
    // O socket cai; a nova conexão usa a chave nova, sem ler o Keychain.
    h.tv.sockets[0].close()
    await h.settle()
    await h.model.setMute(true).value
    #expect(h.tv.opens == 2)
    #expect(tvJSON(h.tv.sockets[1].sent[0])["payload"]?["client-key"]?.string == "K2")
    #expect(keychain.reads == reads + 1) // só a conferência de `storedKey()`
}

@MainActor @Test func deniedKeyReadIsRetriedOnNextOpen() async {
    let keychain = ControlledKeychain([TVKeyStore.service: "K1"])
    keychain.denials = 1
    let h = TVHarness(key: nil, keychain: keychain)
    await h.model.refresh()
    #expect(h.model.status == .notSetUp)
    #expect(h.model.banner == TVModel.keyDeniedMessage)
    #expect(h.tv.opens == 0)
    // A recusa não vira "sem chave" guardada, mas também não pede de novo a cada consulta.
    let reads = keychain.reads
    await h.model.refresh()
    #expect(keychain.reads == reads)
    // Abrir o menu (ou a janela) de novo tenta ler outra vez.
    h.model.visibility(true)
    await h.waitUntil { h.model.status == .ready }
    #expect(h.model.status == .ready)
    #expect(keychain.reads == reads + 1)
    h.model.visibility(false)
}
