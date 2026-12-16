import Foundation

/// Aba do menu da barra: o ar ou a TV. A última escolhida fica em `UserDefaults`.
public enum MenuTab: String, Sendable {
    case ac = "ar"
    case tv

    public static let defaultsKey = "menuTab"

    /// Valor guardado; ausente ou desconhecido abre na aba do ar.
    public init(stored: String?) {
        self = stored.flatMap(MenuTab.init(rawValue:)) ?? .ac
    }
}
