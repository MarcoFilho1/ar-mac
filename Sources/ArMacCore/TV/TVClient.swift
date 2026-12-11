import Foundation

public enum TVError: Error, Equatable {
    /// O usuário recusou (ou ignorou) o aviso de pareamento na TV.
    case pairingRejected
    /// A TV não respondeu ao conectar (desligada ou fora da rede).
    case unreachable
    /// A TV recusou a chave guardada.
    case keyRejected
    /// A TV respondeu com erro ao pedido.
    case command(String)
    /// A TV não respondeu a tempo.
    case timedOut
    /// Pedido sem conexão aberta.
    case notConnected
}

public enum TVButton: String, CaseIterable, Sendable {
    case up = "UP", down = "DOWN", left = "LEFT", right = "RIGHT", enter = "ENTER"
    case back = "BACK", home = "HOME", play = "PLAY", pause = "PAUSE", menu = "MENU"
}

/// Cliente SSAP (webOS) por WebSocket.
public actor TVClient {
    public static let port = 3001
    static let registerID = "register_0"
    static let permissions = [
        "LAUNCH", "LAUNCH_WEBAPP", "APP_TO_APP", "CLOSE", "CONTROL_AUDIO", "CONTROL_DISPLAY",
        "CONTROL_INPUT_JOYSTICK", "CONTROL_INPUT_MEDIA_PLAYBACK", "CONTROL_INPUT_TV", "CONTROL_POWER",
        "CONTROL_TV_SCREEN", "READ_APP_STATUS", "READ_INPUT_DEVICE_LIST", "READ_NETWORK_STATE",
        "READ_RUNNING_APPS", "READ_POWER_STATE", "READ_INSTALLED_APPS", "READ_SETTINGS",
        "CONTROL_MOUSE_AND_KEYBOARD",
    ]

    public let host: String
    private var clientKey: String?
    private let factory: TVSocketFactory
    private let connectTimeout: Duration
    private let pairingTimeout: Duration
    private let requestTimeout: Duration

    private var socket: TVSocket?
    private var pointer: TVSocket?
    private var reader: Task<Void, Never>?
    private var pending: [String: CheckedContinuation<[String: JSONValue], Error>] = [:]
    private var nextID = 1

    public init(host: String, clientKey: String?, factory: TVSocketFactory,
                connectTimeout: Duration = .seconds(3),
                pairingTimeout: Duration = .seconds(60),
                requestTimeout: Duration = .seconds(5)) {
        self.host = host
        self.clientKey = clientKey
        self.factory = factory
        self.connectTimeout = connectTimeout
        self.pairingTimeout = pairingTimeout
        self.requestTimeout = requestTimeout
    }

    // MARK: Registro

    /// Abre a conexão e registra o app. Devolve a chave (nova ou a mesma).
    public func connect() async throws -> String {
        close()
        guard let url = URL(string: "wss://\(host):\(Self.port)") else { throw TVError.unreachable }
        let socket: TVSocket
        let first: String
        do {
            socket = try await factory.open(url)
        } catch {
            throw TVError.unreachable
        }
        do {
            try await socket.send(registerMessage())
            first = try await deadline(connectTimeout, TVError.unreachable) { try await socket.receive() }
        } catch {
            socket.close()
            throw TVError.unreachable
        }
        do {
            let key = try await finishRegistration(socket, first: first)
            clientKey = key
            self.socket = socket
            startReader(socket)
            return key
        } catch {
            socket.close()
            throw error
        }
    }

    private func finishRegistration(_ socket: TVSocket, first: String) async throws -> String {
        var text = first
        while true {
            let msg = Self.decode(text)
            if msg["id"]?.string == Self.registerID {
                switch msg["type"]?.string {
                case "registered":
                    guard let key = msg["payload"]?["client-key"]?.string, !key.isEmpty else {
                        throw TVError.pairingRejected
                    }
                    return key
                case "error":
                    throw clientKey == nil ? TVError.pairingRejected : TVError.keyRejected
                default:
                    break // "response" com pairingType PROMPT: o aviso está na TV.
                }
            }
            text = try await deadline(pairingTimeout, TVError.timedOut) { try await socket.receive() }
        }
    }

    private func registerMessage() -> String {
        var payload: [String: JSONValue] = [
            "forcePairing": .bool(false),
            "pairingType": .string("PROMPT"),
            "manifest": .object([
                "manifestVersion": .number(1),
                "appVersion": .string("1.1"),
                "permissions": .array(Self.permissions.map { .string($0) }),
            ]),
        ]
        if let clientKey { payload["client-key"] = .string(clientKey) }
        return Self.encode(["type": .string("register"), "id": .string(Self.registerID), "payload": .object(payload)])
    }

    // MARK: Pedidos

    /// Envia um pedido SSAP e devolve o `payload` da resposta com o mesmo id.
    public func request(_ uri: String, _ payload: [String: JSONValue] = [:]) async throws -> [String: JSONValue] {
        guard let socket else { throw TVError.notConnected }
        let id = String(nextID)
        nextID += 1
        let text = Self.encode(["type": .string("request"), "id": .string(id),
                                "uri": .string(uri), "payload": .object(payload)])
        let timeout = requestTimeout
        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            Task {
                do { try await socket.send(text) } catch { self.resolve(id, .failure(TVError.unreachable)) }
            }
            Task {
                try? await Task.sleep(for: timeout)
                self.resolve(id, .failure(TVError.timedOut))
            }
        }
    }

    private func resolve(_ id: String, _ result: Result<[String: JSONValue], Error>) {
        pending.removeValue(forKey: id)?.resume(with: result)
    }

    private func startReader(_ socket: TVSocket) {
        reader = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    let text = try await socket.receive()
                    await self?.dispatch(text)
                } catch {
                    await self?.lost(socket)
                    return
                }
            }
        }
    }

    private func dispatch(_ text: String) {
        let msg = Self.decode(text)
        guard let id = msg["id"]?.string, pending[id] != nil else { return }
        let payload: [String: JSONValue]
        if case .object(let o)? = msg["payload"] { payload = o } else { payload = [:] }
        switch msg["type"]?.string {
        case "response":
            if payload["returnValue"]?.bool == false {
                resolve(id, .failure(TVError.command(payload["errorText"]?.string ?? "falha sem detalhe")))
            } else {
                resolve(id, .success(payload))
            }
        case "error":
            resolve(id, .failure(TVError.command(msg["error"]?.string ?? "falha sem detalhe")))
        default:
            break
        }
    }

    private func lost(_ dead: TVSocket) {
        guard socket === dead else { return }
        socket = nil
        failPending(TVError.unreachable)
    }

    private func failPending(_ error: Error) {
        let all = pending
        pending.removeAll()
        for continuation in all.values { continuation.resume(throwing: error) }
    }

    // MARK: Controle

    /// Aperta um botão do controle remoto (abre o socket do controle na primeira vez).
    public func button(_ name: TVButton) async throws {
        let text = "type:button\nname:\(name.rawValue)\n\n"
        do {
            try await pointerSocket().send(text)
        } catch let error as TVError {
            throw error
        } catch {
            // O socket do controle pode ter caído: abre de novo uma vez.
            pointer?.close()
            pointer = nil
            try await pointerSocket().send(text)
        }
    }

    private func pointerSocket() async throws -> TVSocket {
        if let pointer { return pointer }
        let answer = try await request("ssap://com.webos.service.networkinput/getPointerInputSocket")
        guard let path = answer["socketPath"]?.string, let url = URL(string: path) else {
            throw TVError.command("sem socketPath")
        }
        let opened = try await factory.open(url)
        pointer = opened
        return opened
    }

    /// Fecha as conexões e falha os pedidos pendentes.
    public func close() {
        reader?.cancel()
        reader = nil
        socket?.close()
        socket = nil
        pointer?.close()
        pointer = nil
        failPending(TVError.notConnected)
    }

    // MARK: JSON

    static func encode(_ object: [String: JSONValue]) -> String {
        let data = (try? JSONEncoder().encode(JSONValue.object(object))) ?? Data("{}".utf8)
        return String(decoding: data, as: UTF8.self)
    }

    static func decode(_ text: String) -> JSONValue {
        (try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))) ?? .null
    }
}

/// Comando para a TV. `power(true)` não passa pelo cliente: ligar é Wake-on-LAN.
public enum TVCommand: Equatable, Sendable {
    case power(Bool), volume(Int), mute(Bool), launch(String), input(String), button(TVButton)

    public func perform(on client: TVClient) async throws {
        switch self {
        case .power(let on):
            if !on { _ = try await client.request("ssap://system/turnOff") }
        case .volume(let v):
            _ = try await client.request("ssap://audio/setVolume", ["volume": .number(Double(min(max(v, 0), 100)))])
        case .mute(let m):
            _ = try await client.request("ssap://audio/setMute", ["mute": .bool(m)])
        case .launch(let id):
            _ = try await client.request("ssap://system.launcher/launch", ["id": .string(id)])
        case .input(let id):
            _ = try await client.request("ssap://tv/switchInput", ["inputId": .string(id)])
        case .button(let b):
            try await client.button(b)
        }
    }
}

/// Corre `operation` com prazo; ao vencer, lança `timeoutError` sem esperar a operação.
func deadline<T>(_ limit: Duration, _ timeoutError: Error,
                 _ operation: @escaping () async throws -> T) async throws -> T {
    let gate = OnceGate<T>()
    return try await withCheckedThrowingContinuation { continuation in
        gate.continuation = continuation
        Task {
            do { gate.finish(.success(try await operation())) } catch { gate.finish(.failure(error)) }
        }
        Task {
            try? await Task.sleep(for: limit)
            gate.finish(.failure(timeoutError))
        }
    }
}

private final class OnceGate<T>: @unchecked Sendable {
    private let lock = NSLock()
    var continuation: CheckedContinuation<T, Error>?

    func finish(_ result: Result<T, Error>) {
        let c: CheckedContinuation<T, Error>? = lock.withLock {
            defer { continuation = nil }
            return continuation
        }
        c?.resume(with: result)
    }
}
