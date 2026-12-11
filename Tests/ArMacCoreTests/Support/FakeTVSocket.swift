import Foundation
@testable import ArMacCore

/// TVSocket falso: grava o que o cliente envia e responde segundo um roteiro.
final class FakeTVSocket: TVSocket, @unchecked Sendable {
    private let lock = NSLock()
    private var inbox: [String] = []
    private var _sent: [String] = []
    private var closed = false
    /// Recebe cada texto enviado e devolve as mensagens que a TV manda em seguida.
    var reply: (String) -> [String]

    init(reply: @escaping (String) -> [String] = { _ in [] }) { self.reply = reply }

    var sent: [String] { lock.withLock { _sent } }
    var isClosed: Bool { lock.withLock { closed } }

    /// Coloca mensagens na fila sem esperar envio.
    func push(_ messages: [String]) { lock.withLock { inbox.append(contentsOf: messages) } }

    /// Faz `send` nunca terminar (até fechar ou cancelar), como TCP sem resposta.
    var hangSend = false

    func send(_ text: String) async throws {
        while hangSend {
            if isClosed { throw URLError(.networkConnectionLost) }
            try await Task.sleep(for: .milliseconds(1))
        }
        let replies: [String] = try lock.withLock {
            if closed { throw URLError(.networkConnectionLost) }
            _sent.append(text)
            return reply(text)
        }
        push(replies)
    }

    func receive() async throws -> String {
        while true {
            let next: String? = try lock.withLock {
                if closed { throw URLError(.networkConnectionLost) }
                return inbox.isEmpty ? nil : inbox.removeFirst()
            }
            if let next { return next }
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    func close() { lock.withLock { closed = true } }
}

/// Fábrica falsa: devolve o socket principal ou o do controle conforme a URL.
final class FakeTVSocketFactory: TVSocketFactory, @unchecked Sendable {
    private let lock = NSLock()
    let main: FakeTVSocket
    var pointer: FakeTVSocket
    var failOpen = false
    private var _opened: [URL] = []
    var opened: [URL] { lock.withLock { _opened } }

    init(main: FakeTVSocket, pointer: FakeTVSocket = FakeTVSocket()) {
        self.main = main
        self.pointer = pointer
    }

    func open(_ url: URL) async throws -> TVSocket {
        if failOpen { throw URLError(.cannotConnectToHost) }
        lock.withLock { _opened.append(url) }
        return url.path.hasPrefix("/resources") ? pointer : main
    }

    private var _downloaded: [URL] = []
    var downloaded: [URL] { lock.withLock { _downloaded } }
    /// Resposta de cada download (imagem da tela). Padrão: bytes "IMG".
    var image: (URL) throws -> Data = { _ in Data("IMG".utf8) }

    func download(_ url: URL) async throws -> Data {
        let handler: (URL) throws -> Data = lock.withLock {
            _downloaded.append(url)
            return image
        }
        return try handler(url)
    }
}

/// Lê um texto JSON enviado pelo cliente.
func tvJSON(_ text: String) -> JSONValue {
    (try? JSONDecoder().decode(JSONValue.self, from: Data(text.utf8))) ?? .null
}

/// Monta um texto JSON a partir de um valor.
func tvText(_ value: JSONValue) -> String {
    String(decoding: try! JSONEncoder().encode(value), as: UTF8.self)
}

/// Roteiro padrão: registro aceito com a chave dada; pedidos respondidos por `answer`.
func tvScript(key: String = "K1",
              answer: @escaping (_ id: String, _ uri: String, _ payload: JSONValue) -> [String] = { id, _, _ in
                  [tvText(.object(["type": .string("response"), "id": .string(id),
                                   "payload": .object(["returnValue": .bool(true)])]))]
              }) -> (String) -> [String] {
    { text in
        let msg = tvJSON(text)
        let id = msg["id"]?.string ?? ""
        if msg["type"]?.string == "register" {
            return [tvText(.object(["type": .string("registered"), "id": .string(id),
                                    "payload": .object(["client-key": .string(key)])]))]
        }
        return answer(id, msg["uri"]?.string ?? "", msg["payload"] ?? .null)
    }
}

func tvResponse(_ id: String, _ payload: [String: JSONValue]) -> String {
    tvText(.object(["type": .string("response"), "id": .string(id), "payload": .object(payload)]))
}
