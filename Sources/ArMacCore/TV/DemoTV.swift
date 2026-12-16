import Foundation

/// TV falsa para o modo demonstração: responde ao SSAP em memória, sem rede.
final class DemoTV: TVSocketFactory, @unchecked Sendable {
    static let host = "192.0.2.10"
    static let key = "DEMO-KEY"
    static let mac = "AA:BB:CC:00:00:01"

    private let lock = NSLock()
    private var isOn = true
    private var volume = 12
    private var muted = false
    private var appID = "demo.app.a"
    private var shotSize = (width: 640, height: 360)
    private var frame = 0

    private static let apps: [(id: String, title: String)] = [
        ("demo.app.a", "YouTube"), ("demo.app.b", "Netflix"), ("demo.app.c", "Spotify"),
    ]
    private static let inputs: [(id: String, label: String, appID: String)] = [
        ("HDMI_1", "HDMI 1", "demo.hdmi1"), ("HDMI_2", "HDMI 2", "demo.hdmi2"),
    ]

    func wake() { lock.withLock { isOn = true } }

    func open(_ url: URL) async throws -> TVSocket {
        let on = lock.withLock { isOn }
        guard on else { throw URLError(.cannotConnectToHost) }
        return DemoTVSocket { [weak self] text in self?.answer(text) ?? [] }
    }

    /// Imagem da tela gerada na hora. Demora como a TV real (~0,5 s), para o laço não girar solto.
    func download(_ url: URL) async throws -> Data {
        try await Task.sleep(for: .milliseconds(500))
        let (size, count): ((width: Int, height: Int), Int) = lock.withLock {
            self.frame += 1
            return (self.shotSize, self.frame)
        }
        guard let data = DemoScreenImage.jpeg(width: size.width, height: size.height, frame: count) else {
            throw URLError(.cannotDecodeContentData)
        }
        return data
    }

    private func answer(_ text: String) -> [String] {
        // Botões do controle chegam como texto simples, sem resposta.
        guard text.hasPrefix("{") else { return [] }
        let msg = TVClient.decode(text)
        let id = msg["id"]?.string ?? ""
        if msg["type"]?.string == "register" {
            return [TVClient.encode(["type": .string("registered"), "id": .string(id),
                                     "payload": .object(["client-key": .string(Self.key)])])]
        }
        let payload = msg["payload"] ?? .null
        let reply: [String: JSONValue] = lock.withLock {
            switch msg["uri"]?.string ?? "" {
            case "ssap://com.webos.service.tvpower/power/getPowerState":
                return ["state": .string(isOn ? "Active" : "Active Standby")]
            case "ssap://audio/getVolume":
                return ["volumeStatus": .object(["volume": .number(Double(volume)), "muteStatus": .bool(muted)])]
            case "ssap://com.webos.applicationManager/getForegroundAppInfo":
                return ["appId": .string(appID)]
            case "ssap://com.webos.applicationManager/listLaunchPoints":
                return ["launchPoints": .array(Self.apps.map { .object(["id": .string($0.id), "title": .string($0.title)]) })]
            case "ssap://tv/getExternalInputList":
                return ["devices": .array(Self.inputs.map {
                    .object(["id": .string($0.id), "label": .string($0.label), "appId": .string($0.appID)])
                })]
            case "ssap://com.webos.service.connectionmanager/getinfo":
                return ["wifiInfo": .object(["macAddress": .string(Self.mac)])]
            case "ssap://com.webos.service.networkinput/getPointerInputSocket":
                return ["socketPath": .string("wss://\(Self.host):3001/resources/demo/pointer")]
            case "ssap://audio/setVolume":
                volume = payload["volume"]?.int ?? volume
            case "ssap://audio/setMute":
                muted = payload["mute"]?.bool ?? muted
            case "ssap://system.launcher/launch":
                appID = payload["id"]?.string ?? appID
            case "ssap://tv/switchInput":
                let input = payload["inputId"]?.string
                appID = Self.inputs.first { $0.id == input }?.appID ?? appID
            case "ssap://system/turnOff":
                isOn = false
            case "ssap://tv/executeOneShot":
                shotSize = (payload["width"]?.int ?? 640, payload["height"]?.int ?? 360)
                return ["returnValue": .bool(true),
                        "imageUri": .string("https://\(Self.host):3001/resources/demo/capture.jpg")]
            default:
                break
            }
            return ["returnValue": .bool(true)]
        }
        return [TVClient.encode(["type": .string("response"), "id": .string(id), "payload": .object(reply)])]
    }
}

/// Canal em memória: cada envio gera as respostas, que `receive` entrega em ordem.
final class DemoTVSocket: TVSocket, @unchecked Sendable {
    private let lock = NSLock()
    private let reply: (String) -> [String]
    private var inbox: [String] = []
    private var waiter: CheckedContinuation<String, Error>?
    private var closed = false

    init(reply: @escaping (String) -> [String]) { self.reply = reply }

    func send(_ text: String) async throws {
        let messages = reply(text)
        let resume: (CheckedContinuation<String, Error>, String)? = try lock.withLock {
            if closed { throw URLError(.networkConnectionLost) }
            inbox.append(contentsOf: messages)
            guard let waiter, !inbox.isEmpty else { return nil }
            self.waiter = nil
            return (waiter, inbox.removeFirst())
        }
        if let (waiter, text) = resume { waiter.resume(returning: text) }
    }

    func receive() async throws -> String {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<String, Error>) in
                let result: Result<String, Error>? = lock.withLock {
                    if closed || Task.isCancelled { return .failure(URLError(.networkConnectionLost)) }
                    if !inbox.isEmpty { return .success(inbox.removeFirst()) }
                    waiter = c
                    return nil
                }
                if let result { c.resume(with: result) }
            }
        } onCancel: {
            close()
        }
    }

    func close() {
        let pending: CheckedContinuation<String, Error>? = lock.withLock {
            closed = true
            defer { waiter = nil }
            return waiter
        }
        pending?.resume(throwing: URLError(.networkConnectionLost))
    }
}
