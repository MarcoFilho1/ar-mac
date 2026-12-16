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
    /// Socket aberto por um `connect` em andamento (para `close` interromper a espera).
    private var connecting: ConnectingSocket?
    private var pointer: TVSocket?
    private var pointerOpening: Task<TVSocket, Error>?
    private var reader: Task<Void, Never>?
    private var pending: [String: Pending] = [:]
    private var nextID = 1
    /// Sobe a cada `connect` e `close`; um trabalho que volta de um `await` com outro valor é velho.
    private var generation = 0

    private struct Pending {
        let continuation: CheckedContinuation<[String: JSONValue], Error>
        let timer: Task<Void, Never>
    }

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

    deinit {
        reader?.cancel()
        pointerOpening?.cancel()
        connecting?.close()
        socket?.close()
        pointer?.close()
    }

    // MARK: Registro

    /// Abre a conexão e registra o app. Devolve a chave (nova ou a mesma).
    public func connect() async throws -> String {
        close()
        let gen = generation
        guard let url = URL(string: "wss://\(host):\(Self.port)") else { throw TVError.unreachable }
        // Abrir, enviar o registro e receber a primeira mensagem cabem num só prazo:
        // com a TV desligada, o envio também pode ficar parado.
        let box = ConnectingSocket()
        connecting = box
        defer { if connecting === box { connecting = nil } }
        let factory = self.factory
        let register = registerMessage()
        let first: String
        do {
            first = try await deadline(connectTimeout, TVError.unreachable) {
                let opened = try await factory.open(url)
                try box.hold(opened)
                try await opened.send(register)
                return try await opened.receive()
            }
        } catch {
            box.close()
            try checkGeneration(gen, nil)
            throw TVError.unreachable
        }
        guard let socket = box.socket else { throw TVError.unreachable }
        try checkGeneration(gen, socket)
        do {
            let key = try await finishRegistration(socket, first: first, generation: gen)
            try checkGeneration(gen, socket)
            clientKey = key
            startReader(socket)
            return key
        } catch {
            socket.close()
            try checkGeneration(gen, nil)
            throw error
        }
    }

    /// Se outro `connect`/`close` aconteceu durante a espera, fecha o socket local e lança `.notConnected`.
    private func checkGeneration(_ gen: Int, _ local: TVSocket?) throws {
        guard gen != generation else { return }
        local?.close()
        throw TVError.notConnected
    }

    private func finishRegistration(_ socket: TVSocket, first: String, generation gen: Int) async throws -> String {
        let end = ContinuousClock.now + pairingTimeout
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
            let remaining = end - ContinuousClock.now
            guard remaining > .zero else { throw TVError.timedOut }
            do {
                text = try await deadline(remaining, TVError.timedOut) { try await socket.receive() }
            } catch {
                try checkGeneration(gen, socket)
                throw error is TVError ? error : TVError.unreachable
            }
            try checkGeneration(gen, socket)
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
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let timer = Task {
                    guard (try? await Task.sleep(for: timeout)) != nil else { return }
                    self.resolve(id, .failure(TVError.timedOut))
                }
                pending[id] = Pending(continuation: continuation, timer: timer)
                Task {
                    do { try await socket.send(text) } catch { self.resolve(id, .failure(TVError.unreachable)) }
                }
            }
        } onCancel: {
            Task { await self.resolve(id, .failure(CancellationError())) }
        }
    }

    private func resolve(_ id: String, _ result: Result<[String: JSONValue], Error>) {
        guard let entry = pending.removeValue(forKey: id) else { return }
        entry.timer.cancel()
        entry.continuation.resume(with: result)
    }

    private func startReader(_ socket: TVSocket) {
        reader?.cancel()
        if let old = self.socket, old !== socket { old.close() }
        self.socket = socket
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
        for entry in all.values {
            entry.timer.cancel()
            entry.continuation.resume(throwing: error)
        }
    }

    // MARK: Controle

    /// Aperta um botão do controle remoto (abre o socket do controle na primeira vez).
    public func button(_ name: TVButton) async throws {
        let text = "type:button\nname:\(name.rawValue)\n\n"
        let first = try await pointerSocket()
        do {
            try await first.send(text)
            return
        } catch {
            // O socket do controle pode ter caído: abre de novo uma vez.
            if pointer === first { pointer = nil }
            first.close()
        }
        do {
            try await pointerSocket().send(text)
        } catch let error as TVError {
            throw error
        } catch {
            throw TVError.unreachable
        }
    }

    private func pointerSocket() async throws -> TVSocket {
        if let pointer { return pointer }
        let gen = generation
        let opening: Task<TVSocket, Error>
        if let inFlight = pointerOpening {
            opening = inFlight
        } else {
            opening = Task { try await self.openPointer() }
            pointerOpening = opening
        }
        let opened: TVSocket
        do {
            opened = try await opening.value
        } catch {
            if pointerOpening == opening { pointerOpening = nil }
            if gen != generation { throw TVError.notConnected }
            throw error is TVError ? error : TVError.unreachable
        }
        try checkGeneration(gen, opened)
        if pointerOpening == opening { pointerOpening = nil }
        if let pointer { return pointer }
        pointer = opened
        return opened
    }

    private func openPointer() async throws -> TVSocket {
        let answer = try await request("ssap://com.webos.service.networkinput/getPointerInputSocket")
        guard let path = answer["socketPath"]?.string, let url = URL(string: path) else {
            throw TVError.command("sem socketPath")
        }
        return try await factory.open(url)
    }

    // MARK: Tela

    /// Pede uma imagem da tela (`executeOneShot`) e baixa o `imageUri`.
    /// Só baixa de URL do próprio host da TV; o download tem o mesmo prazo dos pedidos (5 s).
    public func capture(width: Int, height: Int) async throws -> Data {
        let answer = try await request("ssap://tv/executeOneShot", [
            "path": .string("/tmp/capture.jpg"), "method": .string("DISPLAY"), "format": .string("JPG"),
            "width": .number(Double(width)), "height": .number(Double(height)),
        ])
        guard let text = answer["imageUri"]?.string, let url = URL(string: text) else {
            throw TVError.command("sem imageUri")
        }
        guard Self.isOwnImage(url, host: host) else { throw TVError.command("imageUri de outro host") }
        let factory = self.factory
        let data: Data
        do {
            data = try await deadline(requestTimeout, TVError.timedOut) { try await factory.download(url) }
        } catch let error as TVError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw TVError.command("download da imagem falhou")
        }
        guard data.count <= Self.maxImageBytes else { throw TVError.command("imagem grande demais") }
        return data
    }

    /// Uma imagem da tela tem 50–100 KB; acima disto, recusa.
    public static let maxImageBytes = 2_000_000

    /// A imagem precisa vir do próprio host da TV, por HTTPS, na porta do SSAP (3001).
    static func isOwnImage(_ url: URL, host: String) -> Bool {
        guard url.scheme?.lowercased() == "https", url.port == port,
              let imageHost = url.host else { return false }
        return imageHost.caseInsensitiveCompare(host) == .orderedSame
    }

    /// Fecha as conexões e falha os pedidos pendentes.
    public func close() {
        generation += 1
        reader?.cancel()
        reader = nil
        connecting?.close()
        connecting = nil
        socket?.close()
        socket = nil
        pointerOpening?.cancel()
        pointerOpening = nil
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

/// Corre `operation` com prazo; ao vencer, lança `timeoutError` e cancela a operação.
func deadline<T: Sendable>(_ limit: Duration, _ timeoutError: Error,
                           _ operation: @escaping @Sendable () async throws -> T) async throws -> T {
    try await withThrowingTaskGroup(of: T.self) { group in
        group.addTask { try await operation() }
        group.addTask {
            try await Task.sleep(for: limit)
            throw timeoutError
        }
        defer { group.cancelAll() }
        guard let result = try await group.next() else { throw timeoutError }
        return result
    }
}

/// Guarda o socket aberto dentro do prazo de conexão, para fechar se o prazo vencer
/// ou se `close()` chegar antes do fim. Depois de fechado, recusa um socket novo.
final class ConnectingSocket: @unchecked Sendable {
    private let lock = NSLock()
    private var held: TVSocket?
    private var closed = false

    var socket: TVSocket? { lock.withLock { held } }

    func hold(_ socket: TVSocket) throws {
        let refuse: Bool = lock.withLock {
            if closed { return true }
            held = socket
            return false
        }
        if refuse {
            socket.close()
            throw TVError.notConnected
        }
    }

    func close() {
        let s: TVSocket? = lock.withLock {
            closed = true
            return held
        }
        s?.close()
    }
}
