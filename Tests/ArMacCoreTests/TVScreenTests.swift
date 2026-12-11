import Foundation
import Testing
@testable import ArMacCore

private let shotURI = "ssap://tv/executeOneShot"

private func shotReply(_ id: String, host: String = "192.0.2.10") -> String {
    tvResponse(id, ["returnValue": .bool(true),
                    "imageUri": .string("https://\(host):3001/resources/abc123/capture.jpg")])
}

// MARK: - Cliente

@Test func captureRequestsShotAndDownloads() async throws {
    let socket = FakeTVSocket(reply: tvScript { id, uri, _ in
        uri == shotURI ? [shotReply(id)] : [tvResponse(id, ["returnValue": .bool(true)])]
    })
    let factory = FakeTVSocketFactory(main: socket)
    factory.image = { _ in Data("JPEG".utf8) }
    let client = TVClient(host: "192.0.2.10", clientKey: "K1", factory: factory,
                          connectTimeout: .seconds(1), requestTimeout: .seconds(1))
    _ = try await client.connect()
    let data = try await client.capture(width: 640, height: 360)
    #expect(data == Data("JPEG".utf8))
    let shot = socket.sent.map(tvJSON).first { $0["uri"]?.string == shotURI }
    #expect(shot?["payload"]?["path"]?.string == "/tmp/capture.jpg")
    #expect(shot?["payload"]?["method"]?.string == "DISPLAY")
    #expect(shot?["payload"]?["format"]?.string == "JPG")
    #expect(shot?["payload"]?["width"]?.int == 640)
    #expect(shot?["payload"]?["height"]?.int == 360)
    #expect(factory.downloaded == [URL(string: "https://192.0.2.10:3001/resources/abc123/capture.jpg")!])
}

@Test func captureRejectsImageFromOtherHost() async throws {
    let socket = FakeTVSocket(reply: tvScript { id, uri, _ in
        uri == shotURI ? [shotReply(id, host: "198.51.100.7")] : []
    })
    let factory = FakeTVSocketFactory(main: socket)
    let client = TVClient(host: "192.0.2.10", clientKey: "K1", factory: factory,
                          connectTimeout: .seconds(1), requestTimeout: .seconds(1))
    _ = try await client.connect()
    await #expect(throws: TVError.self) { try await client.capture(width: 640, height: 360) }
    #expect(factory.downloaded.isEmpty)
}

@Test func imageMustBeHTTPSOnTVHostAndPort() {
    let host = "192.0.2.10"
    #expect(TVClient.isOwnImage(URL(string: "https://192.0.2.10:3001/resources/a/capture.jpg")!, host: host))
    #expect(TVClient.isOwnImage(URL(string: "https://LGTV.local:3001/resources/a/capture.jpg")!, host: "lgtv.local"))
    #expect(!TVClient.isOwnImage(URL(string: "http://192.0.2.10:3001/resources/a/capture.jpg")!, host: host))
    #expect(!TVClient.isOwnImage(URL(string: "https://192.0.2.10:8080/resources/a/capture.jpg")!, host: host))
    #expect(!TVClient.isOwnImage(URL(string: "https://192.0.2.10/resources/a/capture.jpg")!, host: host))
    #expect(!TVClient.isOwnImage(URL(string: "https://198.51.100.7:3001/resources/a/capture.jpg")!, host: host))
}

@Test func captureRejectsHugeImage() async throws {
    let socket = FakeTVSocket(reply: tvScript { id, uri, _ in
        uri == shotURI ? [shotReply(id)] : []
    })
    let factory = FakeTVSocketFactory(main: socket)
    factory.image = { _ in Data(count: TVClient.maxImageBytes + 1) }
    let client = TVClient(host: "192.0.2.10", clientKey: "K1", factory: factory,
                          connectTimeout: .seconds(1), requestTimeout: .seconds(1))
    _ = try await client.connect()
    await #expect(throws: TVError.self) { try await client.capture(width: 640, height: 360) }
}

@Test func captureWithoutImageUriFails() async throws {
    let socket = FakeTVSocket(reply: tvScript { id, uri, _ in
        uri == shotURI ? [tvResponse(id, ["returnValue": .bool(true)])] : []
    })
    let factory = FakeTVSocketFactory(main: socket)
    let client = TVClient(host: "192.0.2.10", clientKey: "K1", factory: factory,
                          connectTimeout: .seconds(1), requestTimeout: .seconds(1))
    _ = try await client.connect()
    await #expect(throws: TVError.self) { try await client.capture(width: 640, height: 360) }
    #expect(factory.downloaded.isEmpty)
}

// MARK: - Laço de captura no modelo

/// TV que responde às capturas, conta os pedidos e pode segurar ou recusar cada um.
private final class ScreenTV: @unchecked Sendable {
    private let lock = NSLock()
    private var _sizes: [(Int, Int)] = []
    private var _inFlight = 0
    private var _maxInFlight = 0
    private var held: [String] = []
    private var downloads = 0
    var failShots = false
    var holdShots = false
    var power = "Active"
    let socket: FakeTVSocket
    let factory: FakeTVSocketFactory

    init() {
        socket = FakeTVSocket()
        factory = FakeTVSocketFactory(main: socket)
        // `weak`: um laço ou cliente pode mandar algo depois do fim do teste.
        socket.reply = tvScript { [weak self] id, uri, payload in self?.answer(id, uri, payload) ?? [] }
        factory.image = { [weak self] _ in
            guard let self else { throw URLError(.cancelled) }
            return self.lock.withLock {
                self._inFlight -= 1
                self.downloads += 1
                return Data("IMG\(self.downloads)".utf8)
            }
        }
    }

    var shots: Int { lock.withLock { _sizes.count } }
    var lastSize: (Int, Int)? { lock.withLock { _sizes.last } }
    var maxInFlight: Int { lock.withLock { _maxInFlight } }

    func release() {
        let replies: [String] = lock.withLock { defer { held = [] }; return held }
        socket.push(replies)
    }

    private func answer(_ id: String, _ uri: String, _ payload: JSONValue) -> [String] {
        switch uri {
        case shotURI:
            return lock.withLock {
                _sizes.append((payload["width"]?.int ?? 0, payload["height"]?.int ?? 0))
                _inFlight += 1
                _maxInFlight = max(_maxInFlight, _inFlight)
                if failShots {
                    _inFlight -= 1
                    return [tvResponse(id, ["returnValue": .bool(false), "errorText": .string("bloqueado")])]
                }
                if holdShots {
                    held.append(shotReply(id))
                    return []
                }
                return [shotReply(id)]
            }
        case "ssap://com.webos.service.tvpower/power/getPowerState":
            return [tvResponse(id, ["state": .string(power)])]
        case "ssap://com.webos.service.networkinput/getPointerInputSocket":
            return [tvResponse(id, ["socketPath": .string("wss://192.0.2.10:3001/resources/pointer")])]
        default:
            return [tvResponse(id, ["returnValue": .bool(true)])]
        }
    }
}

@MainActor
private struct ScreenHarness {
    let tv = ScreenTV()
    let clock = TestClock()
    let model: TVModel

    init() {
        let settings = SettingsStore(defaults: UserDefaults(suiteName: "armac-tv-screen-\(UUID().uuidString)")!)
        settings.update { $0.tvHost = "192.0.2.10" }
        let keyStore = TVKeyStore(backend: MemoryKeychain())
        try? keyStore.save("K1")
        let factory = tv.factory
        model = TVModel(settings: settings, keyStore: keyStore, clock: clock,
                        makeClient: { host, key in
                            TVClient(host: host, clientKey: key, factory: factory,
                                     connectTimeout: .seconds(30), requestTimeout: .seconds(30))
                        },
                        discover: { nil }, wake: { _ in true })
    }

    func settle() async {
        for _ in 0..<5 { try? await Task.sleep(for: .milliseconds(2)) }
    }

    func waitUntil(_ condition: () -> Bool) async {
        for _ in 0..<5000 where !condition() { try? await Task.sleep(for: .milliseconds(2)) }
    }

    /// Avança o relógio depois de `sleepers` tarefas dormirem nele (o fechamento por falta de uso é uma).
    func advance(_ d: Duration, sleepers: Int = 2) async {
        await waitUntil { clock.sleeperCount >= sleepers }
        #expect(clock.sleeperCount >= sleepers, "relógio avançado antes de as tarefas dormirem")
        clock.advance(by: d)
        await settle()
    }
}

@MainActor @Test func menuCapturesOncePerSecondAtSmallSize() async {
    let h = ScreenHarness()
    await h.model.refresh()
    h.model.watchScreen(.menu, true)
    await h.waitUntil { h.model.screen != nil }
    #expect(h.model.screen == Data("IMG1".utf8))
    #expect(h.model.screenUpdatedAt != nil)
    #expect(h.tv.lastSize?.0 == 640 && h.tv.lastSize?.1 == 360)
    await h.settle()
    #expect(h.tv.shots == 1)
    await h.advance(.seconds(1))
    await h.waitUntil { h.model.screen == Data("IMG2".utf8) }
    #expect(h.tv.shots == 2)
    h.model.watchScreen(.menu, false)
    await h.waitUntil { !h.model.isCapturingScreen }
    #expect(!h.model.isCapturingScreen)
}

@MainActor @Test func windowCapturesBackToBackAtFullSize() async {
    let h = ScreenHarness()
    await h.model.refresh()
    h.model.watchScreen(.window, true)
    // Na janela, a espera mínima é de 0,3 s entre capturas.
    await h.waitUntil { h.tv.shots == 1 }
    await h.advance(.milliseconds(300))
    await h.advance(.milliseconds(300))
    await h.waitUntil { h.tv.shots >= 3 }
    #expect(h.tv.shots >= 3)
    #expect(h.tv.lastSize?.0 == 1280 && h.tv.lastSize?.1 == 720)
    h.model.watchScreen(.window, false)
    await h.waitUntil { !h.model.isCapturingScreen }
    #expect(h.tv.maxInFlight == 1)
}

@MainActor @Test func loopStopsWithoutWatchers() async {
    let h = ScreenHarness()
    await h.model.refresh()
    h.model.watchScreen(.menu, true)
    h.model.watchScreen(.window, true)
    await h.waitUntil { h.model.screen != nil }
    h.model.watchScreen(.window, false)
    #expect(h.model.isCapturingScreen) // o menu ainda olha
    h.model.watchScreen(.menu, false)
    await h.waitUntil { !h.model.isCapturingScreen }
    #expect(!h.model.isCapturingScreen)
    let shots = h.tv.shots
    h.clock.advance(by: .seconds(10))
    await h.settle()
    #expect(h.tv.shots == shots)
    // A última imagem fica para a próxima abertura.
    #expect(h.model.screen != nil)
}

@MainActor @Test func loopNeedsReadyTV() async {
    let h = ScreenHarness()
    h.model.watchScreen(.menu, true)
    await h.settle()
    #expect(h.tv.shots == 0)
    #expect(!h.model.isCapturingScreen)
    // A consulta conecta; com a TV pronta e ligada, o laço começa.
    await h.model.refresh()
    await h.waitUntil { h.tv.shots == 1 }
    #expect(h.tv.shots == 1)
    h.model.watchScreen(.menu, false)
}

@MainActor @Test func neverTwoCapturesAtOnce() async {
    let h = ScreenHarness()
    await h.model.refresh()
    h.tv.holdShots = true
    h.model.watchScreen(.menu, true)
    await h.waitUntil { h.tv.shots == 1 }
    // Fecha e abre de novo, e troca de lugar, com a captura ainda na TV.
    h.model.watchScreen(.menu, false)
    h.model.watchScreen(.window, true)
    h.model.watchScreen(.menu, true)
    await h.settle()
    #expect(h.tv.shots == 1)
    h.tv.holdShots = false
    h.tv.release()
    // Depois da captura segura, uma por vez com a espera mínima da janela.
    await h.advance(.milliseconds(300))
    await h.advance(.milliseconds(300))
    await h.waitUntil { h.tv.shots >= 3 }
    #expect(h.tv.shots >= 3)
    h.model.watchScreen(.menu, false)
    h.model.watchScreen(.window, false)
    await h.waitUntil { !h.model.isCapturingScreen }
    #expect(h.tv.maxInFlight == 1)
}

@MainActor @Test func threeFailuresShowUnavailable() async {
    let h = ScreenHarness()
    await h.model.refresh()
    h.model.watchScreen(.window, true)
    await h.waitUntil { h.model.screen != nil }
    h.tv.failShots = true
    // Primeira falha, depois da espera mínima da janela; o laço espera 1 s antes de tentar de novo.
    await h.advance(.milliseconds(300))
    let image = h.model.screen
    #expect(image != nil)
    #expect(!h.model.screenUnavailable)
    // Segunda falha (depois de 1 s): mantém a imagem e ainda não avisa.
    await h.advance(.seconds(1))
    #expect(!h.model.screenUnavailable)
    #expect(h.model.screen == image)
    // A espera dobra: 2 s até a terceira falha seguida, que avisa; a imagem continua.
    let shots = h.tv.shots
    await h.advance(.seconds(1))
    #expect(h.tv.shots == shots)
    await h.advance(.seconds(1))
    #expect(h.model.screenUnavailable)
    #expect(h.model.screen == image)
    #expect(TVModel.screenUnavailableMessage == "Tela indisponível")
    // Voltou: some o aviso (depois de 4 s de espera).
    h.tv.failShots = false
    await h.advance(.seconds(4))
    await h.waitUntil { !h.model.screenUnavailable }
    #expect(!h.model.screenUnavailable)
    h.model.watchScreen(.window, false)
}

@MainActor @Test func tvOffClearsScreenAndStopsLoop() async {
    let h = ScreenHarness()
    await h.model.refresh()
    h.model.watchScreen(.menu, true)
    await h.waitUntil { h.model.screen != nil }
    await h.model.setPower(false).value
    #expect(h.model.screen == nil)
    await h.waitUntil { !h.model.isCapturingScreen }
    #expect(!h.model.isCapturingScreen)
    h.model.watchScreen(.menu, false)
}

@MainActor @Test func demoProducesScreen() async {
    let suite = "armac-tv-demo-screen-\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defer { defaults.removePersistentDomain(forName: suite) }
    let model = TVModel.demo(defaults: defaults)
    await model.refresh()
    model.watchScreen(.menu, true)
    for _ in 0..<2500 where model.screen == nil { try? await Task.sleep(for: .milliseconds(2)) }
    // JPEG de verdade: começa com FF D8.
    #expect(model.screen?.prefix(2) == Data([0xFF, 0xD8]))
    model.watchScreen(.menu, false)
}

@MainActor @Test func playPauseAlternates() async {
    let h = ScreenHarness()
    await h.model.refresh()
    await h.model.playPause().value
    await h.model.playPause().value
    await h.waitUntil { h.tv.factory.pointer.sent.count == 2 }
    #expect(h.tv.factory.pointer.sent == ["type:button\nname:PAUSE\n\n", "type:button\nname:PLAY\n\n"])
}

// MARK: - Teclado

@Test func keyboardMapsToRemote() {
    #expect(TVKeyMap.action(for: "\u{F700}") == .button(.up))
    #expect(TVKeyMap.action(for: "\u{F701}") == .button(.down))
    #expect(TVKeyMap.action(for: "\u{F702}") == .button(.left))
    #expect(TVKeyMap.action(for: "\u{F703}") == .button(.right))
    #expect(TVKeyMap.action(for: "\r") == .button(.enter))
    #expect(TVKeyMap.action(for: "\u{03}") == .button(.enter))
    #expect(TVKeyMap.action(for: "\u{1B}") == .button(.back))
    #expect(TVKeyMap.action(for: "\u{7F}") == .button(.back))
    #expect(TVKeyMap.action(for: "\u{F728}") == .button(.back))
    #expect(TVKeyMap.action(for: "h") == .button(.home))
    #expect(TVKeyMap.action(for: "H") == .button(.home))
    #expect(TVKeyMap.action(for: " ") == .playPause)
    #expect(TVKeyMap.action(for: "+") == .volume(1))
    #expect(TVKeyMap.action(for: "=") == .volume(1))
    #expect(TVKeyMap.action(for: "-") == .volume(-1))
    #expect(TVKeyMap.action(for: "x") == nil)
    #expect(TVKeyMap.action(for: "a") == nil)
}

@Test func screenBackoffGrowsUpToFiveSeconds() {
    #expect(TVScreenFeed.backoff(failures: 1) == .seconds(1))
    #expect(TVScreenFeed.backoff(failures: 2) == .seconds(2))
    #expect(TVScreenFeed.backoff(failures: 3) == .seconds(4))
    #expect(TVScreenFeed.backoff(failures: 4) == .seconds(5))
    #expect(TVScreenFeed.backoff(failures: 30) == .seconds(5))
}

@MainActor @Test func connectionErrorsDoNotCountAsBlockedScreen() async {
    let h = ScreenHarness()
    await h.model.refresh()
    h.model.watchScreen(.window, true)
    await h.waitUntil { h.model.screen != nil }
    // O socket cai: as capturas falham sem ser erro da TV.
    h.tv.socket.close()
    for _ in 0..<4 { await h.advance(.seconds(1)) }
    #expect(!h.model.screenUnavailable)
    h.model.watchScreen(.window, false)
}

@MainActor @Test func windowWaitsAtLeast300ms() async {
    let h = ScreenHarness()
    await h.model.refresh()
    h.model.watchScreen(.window, true)
    await h.waitUntil { h.tv.shots == 1 }
    await h.settle()
    #expect(h.tv.shots == 1)
    await h.advance(.milliseconds(300))
    await h.waitUntil { h.tv.shots == 2 }
    #expect(h.tv.shots == 2)
    h.model.watchScreen(.window, false)
}
