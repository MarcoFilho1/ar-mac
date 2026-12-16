import Foundation

/// Fila de comandos do ar-condicionado: um por vez, um recurso por comando, com reenvio das falhas passageiras.
public actor ACController {
    private let api: ThinQAPI
    private let deviceID: String
    private let sleep: @Sendable (Double) async -> Void
    /// Fim da última operação enfileirada; a próxima espera por ele.
    private var tail: Task<Void, Never>?

    private static let retryDelays: [Double] = [1.5, 3.0]

    public init(api: ThinQAPI,
                deviceID: String,
                sleep: @escaping @Sendable (Double) async -> Void = { try? await Task.sleep(for: .seconds($0)) }) {
        self.api = api
        self.deviceID = deviceID
        self.sleep = sleep
    }

    public func refresh() async throws -> ACState {
        try await enqueue {
            let state = ACState(state: try await self.api.state(self.deviceID))
            return state
        }
    }

    /// O aparelho ignora payloads com vários recursos: envia um recurso por comando, em ordem.
    public func apply(_ changes: [ACChange]) async throws {
        try await enqueue {
            var order: [String] = []
            var byResource: [String: [ControlPayload]] = [:]
            for part in controlPayloads(for: changes) {
                guard let resource = part.keys.first else { continue }
                if byResource[resource] == nil { order.append(resource) }
                byResource[resource, default: []].append(part)
            }
            for resource in order {
                let payload = merge(byResource[resource] ?? [])
                do {
                    try await self.send(payload)
                } catch let error as ThinQError where error.isAlreadyInState && resource == "operation" {
                    continue // ligar o ar já ligado (ou desligar o desligado) conta como sucesso
                }
            }
        }
    }

    public static func findAirConditioner(api: ThinQAPI) async throws -> (id: String, alias: String, model: String)? {
        guard case .array(let devices) = try await api.devices() else { return nil }
        for device in devices {
            let info = device["deviceInfo"]
            guard info?["deviceType"]?.string == "DEVICE_AIR_CONDITIONER",
                  let id = device["deviceId"]?.string else { continue }
            return (id, info?["alias"]?.string ?? "", info?["modelName"]?.string ?? "")
        }
        return nil
    }

    /// Roda `operation` só depois de a anterior terminar, mesmo com `await` no meio.
    private func enqueue<T>(_ operation: @escaping () async throws -> T) async throws -> T {
        let previous = tail
        let task = Task<T, Error> {
            await previous?.value
            return try await operation()
        }
        tail = Task { _ = await task.result }
        return try await task.value
    }

    /// Envia um payload; reenvia só em erro transitório, esperando 1,5 s e 3 s.
    private func send(_ payload: ControlPayload) async throws {
        var attempt = 0
        while true {
            do {
                try await api.control(deviceID, payload)
                return
            } catch let error as ThinQError where error.isTransient && attempt < Self.retryDelays.count {
                await sleep(Self.retryDelays[attempt])
                attempt += 1
            }
        }
    }
}
