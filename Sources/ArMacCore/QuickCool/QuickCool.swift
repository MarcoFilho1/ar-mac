import Foundation

/// Resfriamento rápido: setpoint 16 e ventilação no nível 5 até o quarto chegar ao alvo.
public struct QuickCool: Codable, Equatable, Sendable {
    public static let setpoint = 16.0
    public static let boostFan = FanSetting.level(5)
    public static let maxDuration: TimeInterval = 3 * 3600

    public let target: Double
    public let restoreFan: FanSetting?
    public let startedAt: Date

    public init(target: Double, restoreFan: FanSetting?, startedAt: Date) {
        self.target = target
        self.restoreFan = restoreFan
        self.startedAt = startedAt
    }

    public enum Step: Equatable, Sendable { case keepGoing, finish, abandon }

    public static func start(state: ACState, target: Double, now: Date) -> (QuickCool?, [ACChange]) {
        if let room = state.room, room <= target {
            // Desligado, o aparelho recusa temperatura: liga e põe em frio antes.
            let changes: [ACChange] = state.power ? [.target(target)] : [.power(true), .mode(.cool), .target(target)]
            return (nil, changes)
        }
        let qc = QuickCool(target: target, restoreFan: state.fan, startedAt: now)
        return (qc, [.power(true), .mode(.cool), .target(setpoint), .fan(boostFan)])
    }

    public func check(state: ACState, now: Date) -> Step {
        if !state.power || state.mode != .cool || state.target != Self.setpoint { return .abandon }
        if let room = state.room, room <= target { return .finish }
        if now.timeIntervalSince(startedAt) >= Self.maxDuration { return .finish }
        return .keepGoing
    }

    public func finishChanges() -> [ACChange] {
        var changes: [ACChange] = [.target(target)]
        if let restoreFan { changes.append(.fan(restoreFan)) }
        return changes
    }

    /// Segundos até a próxima checagem.
    public func nextCheck(state: ACState) -> Double {
        guard let room = state.room else { return 60 }
        return room - target <= 1 ? 20 : 60
    }
}
