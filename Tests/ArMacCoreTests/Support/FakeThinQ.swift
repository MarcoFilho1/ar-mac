import Foundation
@testable import ArMacCore

/// ThinQAPI falso: grava os controles em ordem e devolve resultados programados.
final class FakeThinQ: ThinQAPI, @unchecked Sendable {
    private let lock = NSLock()
    private var _controls: [ControlPayload] = []
    private var _events: [String] = []
    private var _controlResults: [Result<Void, ThinQError>]
    private var _holdFirstControl = false

    struct EnergyQuery: Equatable { let period: EnergyPeriod; let start: String; let end: String }
    private var _energyQueries: [EnergyQuery] = []
    /// Resposta programada de `energyUsage` por período.
    var energyResponses: [EnergyPeriod: JSONValue] = [:]
    var energyQueries: [EnergyQuery] { lock.withLock { _energyQueries } }

    var deviceList: JSONValue = .array([])
    var stateValue: JSONValue = .object([:])
    private var _stateCalls = 0
    private var _stateError: ThinQError?
    /// Quantas vezes `state` foi chamado.
    var stateCalls: Int { lock.withLock { _stateCalls } }
    /// Se definido, `state` lança este erro.
    var stateError: ThinQError? {
        get { lock.withLock { _stateError } }
        set { lock.withLock { _stateError = newValue } }
    }

    /// `controlResults`: um resultado por chamada de `control`; acabando a lista, sucesso.
    init(controlResults: [Result<Void, ThinQError>] = []) {
        _controlResults = controlResults
    }

    var controls: [ControlPayload] { lock.withLock { _controls } }
    var events: [String] { lock.withLock { _events } }

    /// Faz a primeira chamada de `control` esperar até `releaseControl()`.
    func holdFirstControl() { lock.withLock { _holdFirstControl = true } }
    func releaseControl() { lock.withLock { _holdFirstControl = false } }

    private var _devicesError: ThinQError?
    /// Se definido, `devices` lança este erro.
    var devicesError: ThinQError? {
        get { lock.withLock { _devicesError } }
        set { lock.withLock { _devicesError = newValue } }
    }

    func devices() async throws -> JSONValue {
        if let error = devicesError { throw error }
        return deviceList
    }
    func profile(_ id: String) async throws -> JSONValue { .null }
    func state(_ id: String) async throws -> JSONValue {
        let error: ThinQError? = lock.withLock { _stateCalls += 1; return _stateError }
        if let error { throw error }
        return stateValue
    }
    func energyProfile(_ id: String) async throws -> JSONValue { .null }
    func energyUsage(_ id: String, period: EnergyPeriod, start: String, end: String) async throws -> JSONValue {
        lock.withLock {
            _energyQueries.append(EnergyQuery(period: period, start: start, end: end))
            return energyResponses[period] ?? .null
        }
    }

    func control(_ id: String, _ payload: ControlPayload) async throws {
        let (index, hold): (Int, Bool) = lock.withLock {
            _controls.append(payload)
            _events.append("start\(_controls.count)")
            return (_controls.count - 1, _holdFirstControl && _controls.count == 1)
        }
        if hold {
            while lock.withLock({ _holdFirstControl }) { try? await Task.sleep(for: .milliseconds(5)) }
        }
        lock.withLock { _events.append("end\(index + 1)") }
        let result: Result<Void, ThinQError>? = lock.withLock {
            index < _controlResults.count ? _controlResults[index] : nil
        }
        try result?.get()
    }
}

/// Grava as esperas pedidas ao `sleep` injetado.
final class SleepRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _values: [Double] = []
    var values: [Double] { lock.withLock { _values } }
    func record(_ v: Double) { lock.withLock { _values.append(v) } }
}
