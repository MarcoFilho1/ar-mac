import Foundation
import Testing
@testable import ArMacCore

private let host = "192.0.2.10"

private func makeClient(_ socket: FakeTVSocket, key: String? = "K1",
                        connectTimeout: Duration = .seconds(1),
                        requestTimeout: Duration = .seconds(1)) -> (TVClient, FakeTVSocketFactory) {
    let factory = FakeTVSocketFactory(main: socket)
    let client = TVClient(host: host, clientKey: key, factory: factory,
                          connectTimeout: connectTimeout, pairingTimeout: .seconds(1),
                          requestTimeout: requestTimeout)
    return (client, factory)
}

@Test func registerWithStoredKey() async throws {
    let socket = FakeTVSocket(reply: tvScript(key: "K1"))
    let (client, factory) = makeClient(socket, key: "K1")
    let key = try await client.connect()
    #expect(key == "K1")
    #expect(factory.opened == [URL(string: "wss://192.0.2.10:3001")!])
    let reg = tvJSON(socket.sent[0])
    #expect(reg["type"]?.string == "register")
    #expect(reg["id"]?.string == "register_0")
    #expect(reg["payload"]?["client-key"]?.string == "K1")
    #expect(reg["payload"]?["forcePairing"]?.bool == false)
    #expect(reg["payload"]?["pairingType"]?.string == "PROMPT")
    #expect(reg["payload"]?["manifest"]?["manifestVersion"]?.int == 1)
    #expect(reg["payload"]?["manifest"]?["appVersion"]?.string == "1.1")
    guard case .array(let perms)? = reg["payload"]?["manifest"]?["permissions"] else {
        Issue.record("sem permissões"); return
    }
    #expect(perms.count == 19)
    #expect(perms.contains(.string("CONTROL_POWER")))
    #expect(perms.contains(.string("CONTROL_MOUSE_AND_KEYBOARD")))
    #expect(reg["payload"]?["manifest"]?["signed"] == nil)
}

@Test func pairingWithPromptReturnsNewKey() async throws {
    let socket = FakeTVSocket { text in
        let msg = tvJSON(text)
        #expect(msg["payload"]?["client-key"] == nil)
        return [
            tvResponse("register_0", ["pairingType": .string("PROMPT"), "returnValue": .bool(true)]),
            tvResponse("other", ["x": .number(1)]),
            tvText(.object(["type": .string("registered"), "id": .string("register_0"),
                            "payload": .object(["client-key": .string("NEW")])])),
        ]
    }
    let (client, _) = makeClient(socket, key: nil)
    #expect(try await client.connect() == "NEW")
}

@Test func rejectedKeyAndRejectedPairing() async throws {
    let error: (String) -> [String] = { _ in
        [tvText(.object(["type": .string("error"), "id": .string("register_0"),
                         "error": .string("403 cancelled"), "payload": .object([:])]))]
    }
    let (withKey, _) = makeClient(FakeTVSocket(reply: error), key: "OLD")
    await #expect(throws: TVError.keyRejected) { try await withKey.connect() }
    let (noKey, _) = makeClient(FakeTVSocket(reply: error), key: nil)
    await #expect(throws: TVError.pairingRejected) { try await noKey.connect() }
}

@Test func unreachableWhenOpenFailsOrSilent() async throws {
    let (client, factory) = makeClient(FakeTVSocket(reply: tvScript()))
    factory.failOpen = true
    await #expect(throws: TVError.unreachable) { try await client.connect() }
    let silent = FakeTVSocket()
    let (quiet, _) = makeClient(silent, connectTimeout: .milliseconds(100))
    await #expect(throws: TVError.unreachable) { try await quiet.connect() }
    #expect(silent.isClosed)
}

@Test func requestMatchesByIDSkippingOthers() async throws {
    let socket = FakeTVSocket(reply: tvScript { id, uri, payload in
        #expect(uri == "ssap://audio/setVolume")
        #expect(payload["volume"]?.int == 12)
        return [
            tvText(.object(["type": .string("response"), "id": .string("sub_9"),
                            "payload": .object(["volume": .number(99)])])),
            tvResponse(id, ["returnValue": .bool(true), "volume": .number(12)]),
        ]
    })
    let (client, _) = makeClient(socket)
    _ = try await client.connect()
    let first = try await client.request("ssap://audio/setVolume", ["volume": .number(12)])
    #expect(first["volume"]?.int == 12)
    let second = try await client.request("ssap://audio/setVolume", ["volume": .number(12)])
    #expect(second["volume"]?.int == 12)
    let ids = socket.sent.dropFirst().map { tvJSON($0)["id"]?.string }
    #expect(ids == ["1", "2"])
    #expect(tvJSON(socket.sent[1])["type"]?.string == "request")
}

@Test func errorBecomesCommand() async throws {
    let socket = FakeTVSocket(reply: tvScript { id, _, _ in
        [tvText(.object(["type": .string("error"), "id": .string(id),
                         "error": .string("404 no such service or method"), "payload": .object([:])]))]
    })
    let (client, _) = makeClient(socket)
    _ = try await client.connect()
    await #expect(throws: TVError.command("404 no such service or method")) {
        try await client.request("ssap://x/y")
    }
}

@Test func requestTimesOut() async throws {
    let socket = FakeTVSocket(reply: tvScript { _, _, _ in [] })
    let (client, _) = makeClient(socket, requestTimeout: .milliseconds(100))
    _ = try await client.connect()
    await #expect(throws: TVError.timedOut) { try await client.request("ssap://x/y") }
}

@Test func requestWithoutConnectFails() async throws {
    let (client, _) = makeClient(FakeTVSocket())
    await #expect(throws: TVError.notConnected) { try await client.request("ssap://x/y") }
}

@Test func buttonOpensPointerSocketOnceAndSendsExactText() async throws {
    let socket = FakeTVSocket(reply: tvScript { id, uri, _ in
        #expect(uri == "ssap://com.webos.service.networkinput/getPointerInputSocket")
        return [tvResponse(id, ["returnValue": .bool(true),
                                "socketPath": .string("wss://192.0.2.10:3001/resources/abc/netinput.pointer.sock")])]
    })
    let (client, factory) = makeClient(socket)
    _ = try await client.connect()
    try await client.button(.up)
    try await client.button(.enter)
    #expect(factory.pointer.sent == ["type:button\nname:UP\n\n", "type:button\nname:ENTER\n\n"])
    #expect(factory.opened.count == 2)
    #expect(socket.sent.count == 2)
}

@Test func commandsSendExpectedRequests() async throws {
    var uris: [String] = []
    var payloads: [JSONValue] = []
    let lock = NSLock()
    let socket = FakeTVSocket(reply: tvScript { id, uri, payload in
        lock.withLock { uris.append(uri); payloads.append(payload) }
        return [tvResponse(id, ["returnValue": .bool(true)])]
    })
    let (client, _) = makeClient(socket)
    _ = try await client.connect()
    try await TVCommand.power(false).perform(on: client)
    try await TVCommand.volume(30).perform(on: client)
    try await TVCommand.mute(true).perform(on: client)
    try await TVCommand.launch("app.a").perform(on: client)
    try await TVCommand.input("HDMI_1").perform(on: client)
    try await TVCommand.power(true).perform(on: client)
    #expect(uris == ["ssap://system/turnOff", "ssap://audio/setVolume", "ssap://audio/setMute",
                     "ssap://system.launcher/launch", "ssap://tv/switchInput"])
    #expect(payloads[1]["volume"]?.int == 30)
    #expect(payloads[2]["mute"]?.bool == true)
    #expect(payloads[3]["id"]?.string == "app.a")
    #expect(payloads[4]["inputId"]?.string == "HDMI_1")
}
