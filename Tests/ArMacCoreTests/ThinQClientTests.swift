import Foundation
import Testing
@testable import ArMacCore

/// Stub de rede: cada teste registra o seu tratador sob um id único,
/// enviado no cabeçalho `x-test-id` da sessão. Seguro para testes em paralelo.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    struct Reply { var status: Int; var body: String; var error: URLError? }
    typealias Handler = @Sendable (URLRequest, Data?) -> Reply

    nonisolated(unsafe) private static var handlers: [String: Handler] = [:]
    private static let lock = NSLock()

    static func session(_ handler: @escaping Handler) -> URLSession {
        let id = UUID().uuidString
        lock.lock(); handlers[id] = handler; lock.unlock()
        let cfg = URLSessionConfiguration.ephemeral
        cfg.protocolClasses = [StubURLProtocol.self]
        cfg.httpAdditionalHeaders = ["x-test-id": id]
        return URLSession(configuration: cfg)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let id = request.value(forHTTPHeaderField: "x-test-id") ?? ""
        Self.lock.lock(); let handler = Self.handlers[id]; Self.lock.unlock()
        var body = request.httpBody
        if body == nil, let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buf = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let n = stream.read(&buf, maxLength: buf.count)
                if n <= 0 { break }
                data.append(buf, count: n)
            }
            stream.close()
            body = data
        }
        guard let handler else { client?.urlProtocol(self, didFailWithError: URLError(.unknown)); return }
        let reply = handler(request, body)
        if let error = reply.error { client?.urlProtocol(self, didFailWithError: error); return }
        let resp = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(reply.body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private func ok(_ body: String = #"{"response":{}}"#) -> StubURLProtocol.Reply {
    .init(status: 200, body: body, error: nil)
}

@Suite struct ThinQClientTests {
    private func client(_ session: URLSession) -> ThinQClient {
        ThinQClient(token: "tok-teste", clientID: "client-teste", session: session)
    }

    @Test func sendsRequiredHeaders() async throws {
        let seen = Seen<URLRequest>()
        let c = client(StubURLProtocol.session { req, _ in seen.add(req); return ok(#"{"response":[]}"#) })
        _ = try await c.devices()
        _ = try await c.devices()
        let reqs = seen.all
        #expect(reqs.count == 2)
        let r = reqs[0]
        #expect(r.url?.absoluteString == "https://api-aic.lgthinq.com/devices")
        #expect(r.httpMethod == "GET")
        #expect(r.value(forHTTPHeaderField: "Authorization") == "Bearer tok-teste")
        #expect(r.value(forHTTPHeaderField: "x-country") == "BR")
        #expect(r.value(forHTTPHeaderField: "x-client-id") == "client-teste")
        #expect(r.value(forHTTPHeaderField: "x-api-key") == ThinQConstants.apiKey)
        #expect(r.value(forHTTPHeaderField: "x-service-phase") == "OP")
        #expect(r.value(forHTTPHeaderField: "x-conditional-control") == nil)
        let ids = reqs.map { $0.value(forHTTPHeaderField: "x-message-id") ?? "" }
        #expect(ids[0].count == 22)
        #expect(!ids[0].contains("=") && !ids[0].contains("+") && !ids[0].contains("/"))
        #expect(ids[0] != ids[1])
        #expect(r.timeoutInterval == 15)
    }

    @Test func controlPostsJSONWithConditionalHeader() async throws {
        let seen = Seen<URLRequest>()
        let bodies = Seen<Data>()
        let c = client(StubURLProtocol.session { req, body in
            seen.add(req); if let body { bodies.add(body) }; return ok()
        })
        let payload: ControlPayload = ["operation": ["airConOperationMode": .string("POWER_ON")],
                                       "temperature": ["targetTemperature": .number(23)]]
        try await c.control("ID", payload)
        let r = try #require(seen.all.first)
        #expect(r.url?.absoluteString == "https://api-aic.lgthinq.com/devices/ID/control")
        #expect(r.httpMethod == "POST")
        #expect(r.value(forHTTPHeaderField: "x-conditional-control") == "true")
        #expect(r.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let sent = try JSONDecoder().decode(ControlPayload.self, from: try #require(bodies.all.first))
        #expect(sent == payload)
    }

    @Test func energyUsageBuildsQuery() async throws {
        let seen = Seen<URLRequest>()
        let c = client(StubURLProtocol.session { req, _ in seen.add(req); return ok(#"{"response":{}}"#) })
        _ = try await c.energyUsage("ID", period: .daily, start: "20261201", end: "20261210")
        _ = try await c.energyProfile("ID")
        _ = try await c.profile("ID")
        _ = try await c.state("ID")
        let urls = seen.all.compactMap { $0.url?.absoluteString }
        #expect(urls == [
            "https://api-aic.lgthinq.com/devices/energy/ID/usage?property=energyUsage&period=DAILY&startDate=20261201&endDate=20261210",
            "https://api-aic.lgthinq.com/devices/energy/ID/profile",
            "https://api-aic.lgthinq.com/devices/ID/profile",
            "https://api-aic.lgthinq.com/devices/ID/state",
        ])
    }

    @Test func unwrapsResponseEnvelope() async throws {
        let c = client(StubURLProtocol.session { _, _ in
            ok(#"{"response":{"deviceId":"A","temp":23}}"#)
        })
        let v = try await c.state("A")
        #expect(v["deviceId"]?.string == "A")
        #expect(v["temp"]?.int == 23)
    }

    @Test func mapsErrorEnvelope() async throws {
        let c = client(StubURLProtocol.session { _, _ in
            .init(status: 401, body: #"{"error":{"code":"1218","message":"Invalid token"}}"#, error: nil)
        })
        do {
            _ = try await c.devices()
            Issue.record("devia falhar")
        } catch let e as ThinQError {
            #expect(e == .api(code: "1218", message: "Invalid token"))
            #expect(e.isInvalidToken)
            #expect(!e.isTransient)
        }
    }

    @Test func mapsHttpAndTransientAndInvalidResponse() async throws {
        let c1 = client(StubURLProtocol.session { _, _ in .init(status: 500, body: "oops", error: nil) })
        await #expect(throws: ThinQError.http(status: 500)) { _ = try await c1.devices() }
        let c2 = client(StubURLProtocol.session { _, _ in ok("não é json") })
        await #expect(throws: ThinQError.invalidResponse) { _ = try await c2.devices() }
        #expect(ThinQError.api(code: "2208", message: "").isTransient)
        #expect(ThinQError.api(code: "2209", message: "").isTransient)
        #expect(!ThinQError.api(code: "1222", message: "").isTransient)
        #expect(ThinQError.api(code: "1103", message: "").isInvalidToken)
        #expect(ThinQError.api(code: "1302", message: "").isInvalidToken)
        #expect(!ThinQError.offline.isInvalidToken)
    }

    @Test func mapsNoConnection() async throws {
        let c = client(StubURLProtocol.session { _, _ in
            .init(status: 0, body: "", error: URLError(.notConnectedToInternet))
        })
        await #expect(throws: ThinQError.offline) { _ = try await c.devices() }
    }
}

/// Coletor seguro entre threads para os tratadores do stub.
final class Seen<T>: @unchecked Sendable {
    private var items: [T] = []
    private let lock = NSLock()
    func add(_ x: T) { lock.lock(); items.append(x); lock.unlock() }
    var all: [T] { lock.lock(); defer { lock.unlock() }; return items }
}
