import Foundation

/// Canal de texto com a TV (WebSocket). Os testes usam um falso.
public protocol TVSocket: AnyObject {
    func send(_ text: String) async throws
    func receive() async throws -> String
    func close()
}

/// Abre canais de texto com a TV.
public protocol TVSocketFactory {
    func open(_ url: URL) async throws -> TVSocket
}

/// Canal real: `URLSessionWebSocketTask`.
final class URLSessionTVSocket: TVSocket, @unchecked Sendable {
    private let task: URLSessionWebSocketTask

    init(task: URLSessionWebSocketTask) {
        self.task = task
        task.resume()
    }

    func send(_ text: String) async throws {
        try await task.send(.string(text))
    }

    func receive() async throws -> String {
        switch try await task.receive() {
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
        config.timeoutIntervalForRequest = 3
        session = URLSession(configuration: config, delegate: TVTrustDelegate(host: host), delegateQueue: nil)
    }

    deinit { session.invalidateAndCancel() }

    public func open(_ url: URL) async throws -> TVSocket {
        URLSessionTVSocket(task: session.webSocketTask(with: url))
    }
}

/// Aceita o `serverTrust` apenas quando o host do desafio é o host da TV.
final class TVTrustDelegate: NSObject, URLSessionDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    let host: String

    init(host: String) { self.host = host }

    func disposition(for challenge: URLAuthenticationChallenge) -> (URLSession.AuthChallengeDisposition, URLCredential?) {
        let space = challenge.protectionSpace
        guard space.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              space.host == host, let trust = space.serverTrust else {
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
