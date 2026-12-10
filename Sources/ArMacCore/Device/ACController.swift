import Foundation

/// Fila de comandos do ar-condicionado: um por vez, com reenvio e divisão.
public actor ACController {
    private let api: ThinQAPI
    private let deviceID: String
    private let sleep: @Sendable (Double) async -> Void
    private var lastMode: ACMode?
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
            self.lastMode = state.mode
            return state
        }
    }

    public func apply(_ changes: [ACChange]) async throws {
        try await enqueue {
            let parts = controlPayloads(for: changes, currentMode: self.lastMode)
            guard !parts.isEmpty else { return }
            do {
                try await self.send(merge(parts))
            } catch let error as ThinQError where parts.count > 1 && !error.isTransient {
                for part in parts { try await self.send(part) }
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
                if let raw = payload["airConJobMode"]?["currentJobMode"]?.string, let mode = ACMode(rawValue: raw) {
                    lastMode = mode
                }
                return
            } catch let error as ThinQError where error.isTransient && attempt < Self.retryDelays.count {
                await sleep(Self.retryDelays[attempt])
                attempt += 1
            }
        }
    }
}
