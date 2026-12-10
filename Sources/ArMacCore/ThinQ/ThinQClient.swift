import Foundation

public enum EnergyPeriod: String, Sendable { case daily = "DAILY", monthly = "MONTHLY" }

public protocol ThinQAPI: Sendable {
    func devices() async throws -> JSONValue
    func profile(_ id: String) async throws -> JSONValue
    func state(_ id: String) async throws -> JSONValue
    func control(_ id: String, _ payload: ControlPayload) async throws
    func energyProfile(_ id: String) async throws -> JSONValue
    /// Datas no formato `yyyyMMdd` (DAILY) ou `yyyyMM` (MONTHLY).
    func energyUsage(_ id: String, period: EnergyPeriod, start: String, end: String) async throws -> JSONValue
}

public enum ThinQError: Error, Equatable {
    case api(code: String, message: String)
    case http(status: Int)
    case invalidResponse
    case offline

    /// 1103 INVALID_TOKEN, 1218 INVALID_TOKEN_AGAIN, 1302 NOT_FOUND_TOKEN.
    public var isInvalidToken: Bool {
        guard case .api(let code, _) = self else { return false }
        return ["1103", "1218", "1302"].contains(code)
    }

    /// 2302: comando de ligar/desligar com o ar já nesse estado.
    public var isAlreadyInState: Bool {
        guard case .api(let code, _) = self else { return false }
        return code == "2302"
    }

    /// 2208 FAIL_DEVICE_CONTROL, 2209: vale reenviar depois de uma pausa.
    public var isTransient: Bool {
        guard case .api(let code, _) = self else { return false }
        return ["2208", "2209"].contains(code)
    }
}

public struct ThinQClient: ThinQAPI {
    private let token: String
    private let clientID: String
    private let session: URLSession

    public init(token: String, clientID: String, session: URLSession = .shared) {
        self.token = token
        self.clientID = clientID
        self.session = session
    }

    public func devices() async throws -> JSONValue { try await get("devices") }
    public func profile(_ id: String) async throws -> JSONValue { try await get("devices/\(id)/profile") }
    public func state(_ id: String) async throws -> JSONValue { try await get("devices/\(id)/state") }
    public func energyProfile(_ id: String) async throws -> JSONValue { try await get("devices/energy/\(id)/profile") }

    public func energyUsage(_ id: String, period: EnergyPeriod, start: String, end: String) async throws -> JSONValue {
        try await get("devices/energy/\(id)/usage?property=energyUsage&period=\(period.rawValue)&startDate=\(start)&endDate=\(end)")
    }

    public func control(_ id: String, _ payload: ControlPayload) async throws {
        let body = try JSONEncoder().encode(payload)
        _ = try await send(path: "devices/\(id)/control", method: "POST", body: body, conditional: true)
    }

    private func get(_ path: String) async throws -> JSONValue {
        try await send(path: path, method: "GET", body: nil, conditional: false)
    }

    private func send(path: String, method: String, body: Data?, conditional: Bool) async throws -> JSONValue {
        guard let url = URL(string: ThinQConstants.baseURL + path) else { throw ThinQError.invalidResponse }
        var req = URLRequest(url: url, timeoutInterval: ThinQConstants.timeout)
        req.httpMethod = method
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(ThinQConstants.country, forHTTPHeaderField: "x-country")
        req.setValue(Self.messageID(), forHTTPHeaderField: "x-message-id")
        req.setValue(clientID, forHTTPHeaderField: "x-client-id")
        req.setValue(ThinQConstants.apiKey, forHTTPHeaderField: "x-api-key")
        req.setValue(ThinQConstants.servicePhase, forHTTPHeaderField: "x-service-phase")
        if conditional { req.setValue("true", forHTTPHeaderField: "x-conditional-control") }
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }

        let data: Data, response: URLResponse
        do {
            (data, response) = try await session.data(for: req)
        } catch let e as URLError where Self.offlineCodes.contains(e.code) {
            throw ThinQError.offline
        } catch {
            throw ThinQError.invalidResponse
        }
        guard let http = response as? HTTPURLResponse else { throw ThinQError.invalidResponse }

        let json = try? JSONDecoder().decode(JSONValue.self, from: data)
        if let err = json?["error"], err != .null {
            throw ThinQError.api(code: err["code"]?.string ?? "unknown error code",
                                 message: err["message"]?.string ?? "unknown error message")
        }
        guard (200..<300).contains(http.statusCode) else { throw ThinQError.http(status: http.statusCode) }
        guard let json else { throw ThinQError.invalidResponse }
        // Controle pode voltar sem corpo útil; leituras precisam do envelope.
        guard let inner = json["response"] else {
            if method == "POST" { return .null }
            throw ThinQError.invalidResponse
        }
        return inner
    }

    private static let offlineCodes: Set<URLError.Code> = [
        .notConnectedToInternet, .networkConnectionLost, .cannotFindHost,
        .cannotConnectToHost, .dnsLookupFailed, .timedOut,
    ]

    /// 16 bytes aleatórios em base64url, sem o "==" final (22 caracteres).
    static func messageID() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
