import Foundation

/// Textos da aba TV do menu e da seção TV dos Ajustes.
extension MenuText {
    /// Cor da bolinha da linha de estado.
    public enum StatusDot: Equatable, Sendable {
        case ok, busy, problem, idle
    }

    /// Linha de estado da aba TV.
    public static func tvStatus(_ status: TVStatus, isWaking: Bool, isOn: Bool?) -> String {
        if isWaking { return "Ligando a TV…" }
        switch status {
        case .notSetUp: return "TV não pareada"
        case .connecting: return "Conectando à TV…"
        case .pairing: return "Aceite o aviso na TV…"
        case .ready: return isOn == false ? "TV desligada" : "TV conectada"
        case .unreachable: return "TV fora de alcance"
        case .keyRejected: return "A TV esqueceu o Mac. Pareie de novo."
        }
    }

    public static func tvDot(_ status: TVStatus, isWaking: Bool) -> StatusDot {
        if isWaking { return .busy }
        switch status {
        case .ready: return .ok
        case .connecting, .pairing: return .busy
        case .unreachable, .keyRejected: return .problem
        case .notSetUp: return .idle
        }
    }

    /// Linha no lugar dos controles quando a TV não está pronta; `nil` com os controles à mostra.
    public static func tvPrompt(_ status: TVStatus) -> String? {
        switch status {
        case .notSetUp, .keyRejected: return "Parear com a TV…"
        case .pairing: return "Aceite o aviso na TV…"
        case .unreachable: return "TV fora de alcance"
        case .ready, .connecting: return nil
        }
    }

    /// "19"; "—" sem leitura.
    public static func tvVolume(_ volume: Int?) -> String {
        volume.map(String.init) ?? "—"
    }
}
