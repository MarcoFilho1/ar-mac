import Foundation

/// Constantes da API ThinQ Connect da LG.
enum ThinQConstants {
    /// País BR → região AIC.
    static let baseURL = "https://api-aic.lgthinq.com/"
    static let country = "BR"
    static let servicePhase = "OP"
    static let timeout: TimeInterval = 15

    /// Chave pública da API ThinQ Connect.
    /// Origem: `thinqconnect/const.py` (API_KEY), pacote thinqconnect 1.0.15,
    /// Copyright 2024 LG Electronics Inc., licença Apache-2.0.
    static let apiKey = "v6GFvkweNo7DK7yD3ylIZ9w52aKBU0eJ7wLXkSR3"
}
