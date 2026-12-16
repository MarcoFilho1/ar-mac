import Foundation
import Testing
@testable import ArMacCore

private func stateClient(volume: [String: JSONValue], foreground: String) async throws -> TVClient {
    let socket = FakeTVSocket(reply: tvScript { id, uri, _ in
        let payload: [String: JSONValue]
        switch uri {
        case "ssap://com.webos.service.tvpower/power/getPowerState":
            payload = ["state": .string("Active")]
        case "ssap://audio/getVolume":
            payload = volume
        case "ssap://com.webos.applicationManager/getForegroundAppInfo":
            payload = ["appId": .string(foreground)]
        case "ssap://com.webos.applicationManager/listLaunchPoints":
            payload = ["launchPoints": .array([
                .object(["id": .string("app.a"), "title": .string("App A")]),
                .object(["id": .string("app.b"), "title": .string("App B")]),
            ])]
        case "ssap://tv/getExternalInputList":
            payload = ["devices": .array([
                .object(["id": .string("HDMI_1"), "label": .string("Entrada 1"), "appId": .string("input.one")]),
            ])]
        default:
            return [tvText(.object(["type": .string("error"), "id": .string(id), "error": .string("404")]))]
        }
        return [tvResponse(id, payload.merging(["returnValue": .bool(true)]) { a, _ in a })]
    })
    let client = TVClient(host: "192.0.2.10", clientKey: "K", factory: FakeTVSocketFactory(main: socket))
    _ = try await client.connect()
    return client
}

@Test func stateReadsNestedVolume() async throws {
    let client = try await stateClient(
        volume: ["volumeStatus": .object(["volume": .number(15), "muteStatus": .bool(true)])],
        foreground: "app.b")
    let state = try await TVState.read(from: client)
    #expect(state.isOn)
    #expect(state.volume == 15)
    #expect(state.muted == true)
    #expect(state.appID == "app.b")
    #expect(state.apps == [TVApp(id: "app.a", title: "App A"), TVApp(id: "app.b", title: "App B")])
    #expect(state.inputs == [TVInput(id: "HDMI_1", label: "Entrada 1", appID: "input.one")])
    #expect(state.currentTitle == "App B")
}

@Test func stateReadsFlatVolumeAndInputTitle() async throws {
    let client = try await stateClient(volume: ["volume": .number(7), "muted": .bool(false)],
                                       foreground: "input.one")
    let state = try await TVState.read(from: client)
    #expect(state.volume == 7)
    #expect(state.muted == false)
    #expect(state.currentTitle == "Entrada 1")
}

@Test func powerStateOtherThanActiveIsOff() {
    #expect(TVState.isOn(powerState: "Active"))
    #expect(!TVState.isOn(powerState: "Active Standby"))
    #expect(!TVState.isOn(powerState: "Screen Off"))
}

@Test func currentTitleNilWhenUnknown() {
    let state = TVState(isOn: true, volume: nil, muted: nil, appID: "x", apps: [], inputs: [])
    #expect(state.currentTitle == nil)
}
