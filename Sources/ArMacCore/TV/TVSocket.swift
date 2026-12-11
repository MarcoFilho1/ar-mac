import Foundation

/// Canal de texto com a TV (WebSocket). Os testes usam um falso.
public protocol TVSocket: AnyObject {
    func send(_ text: String) async throws
    func receive() async throws -> String
    func close()
}

/// Abre canais de texto com a TV e baixa as imagens da tela dela.
public protocol TVSocketFactory {
    func open(_ url: URL) async throws -> TVSocket
    /// Baixa um arquivo da TV (a imagem da tela), com a mesma confiança no certificado.
    /// Só em memória: nada vai para o disco.
    func download(_ url: URL) async throws -> Data
}

/// Canal real: `URLSessionWebSocketTask`.
final class URLSessionTVSocket: TVSocket, @unchecked Sendable {
    private let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) {
        self.task = task
        task.resume()
    }

    /// Cancelar o envio fecha o canal (o prazo de conexão depende disso).
    func send(_ text: String) async throws {
        let task = self.task
        try await withTaskCancellationHandler {
            try await task.send(.string(text))
        } onCancel: {
            task.cancel(with: .goingAway, reason: nil)
        }
    }

    /// Cancelar a espera fecha o canal (o prazo de `deadline` e o `close` do cliente dependem disso).
    func receive() async throws -> String {
        let task = self.task
        let message = try await withTaskCancellationHandler {
            try await task.receive()
        } onCancel: {
            task.cancel(with: .goingAway, reason: nil)
        }
        switch message {
        case .string(let text): return text
        case .data(let data): return String(decoding: data, as: UTF8.self)
        @unknown default: return ""
        }
    }

    func close() { task.cancel(with: .goingAway, reason: nil) }
}

/// Fábrica real. Confia no certificado autoassinado só do host da TV configurado.
public final class URLSessionTVSocketFactory: TVSocketFactory, @unchecked Sendable {
    private let session: URLSession

    public init(host: String) {
        let config = URLSessionConfiguration.ephemeral
        config.urlCache = nil
        // Prazo alto: um WebSocket parado (ou a espera de 60 s do pareamento) não pode cair.
        // O prazo de conexão (3 s) fica no `TVClient`.
        config.timeoutIntervalForRequest = 600
        session = URLSession(configuration: config, delegate: TVTrustDelegate(host: host), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    public func open(_ url: URL) async throws -> TVSocket {
        URLSessionTVSocket(task: session.webSocketTask(with: url))
    }

    /// Mesma sessão (e mesmo delegate de confiança) do WebSocket. A sessão é efêmera e
    /// `data(from:)` entrega os bytes em memória, sem cache em disco.
    /// Para de ler (e falha) se o corpo passar de `TVClient.maxImageBytes`.
    public func download(_ url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        let (bytes, response) = try await session.bytes(for: request)
        let limit = TVClient.maxImageBytes
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.expectedContentLength <= Int64(limit) else {
            bytes.task.cancel()
            throw URLError(.badServerResponse)
        }
        var data = Data()
        data.reserveCapacity(max(0, Int(response.expectedContentLength)))
        for try await byte in bytes {
            data.append(byte)
            if data.count > limit {
                bytes.task.cancel()
                throw URLError(.dataLengthExceedsMaximum)
            }
        }
        guard !data.isEmpty else { throw URLError(.zeroByteResource) }
        return data
    }
}

/// Aceita o `serverTrust` apenas quando o host do desafio é o host da TV.
final class TVTrustDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    let host: String

    init(host: String) { self.host = host }

    /// Compara o host sem diferenciar maiúsculas.
    func matches(_ challengeHost: String) -> Bool {
        challengeHost.caseInsensitiveCompare(host) == .orderedSame
    }

    func disposition(for challenge: URLAuthenticationChallenge) -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              matches(space.host), let trust = space.serverTrust else {
            return (.performDefaultHandling, nil)
        }
        return (.useCredential, URLCredential(trust: trust))
    }

    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let (d, c) = disposition(for: challenge)
        completionHandler(d, c)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        let (d, c) = disposition(for: challenge)
        completionHandler(d, c)
    }
}
