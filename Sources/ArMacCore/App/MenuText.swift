import Foundation

/// Textos curtos do menu da barra (pt-BR).
public enum MenuText {
    /// "23°" ou "23,5°".
    public static func temperature(_ t: Double) -> String {
        if t == t.rounded() { return "\(Int(t))°" }
        return String(format: "%.1f", t).replacingOccurrences(of: ".", with: ",") + "°"
    }

    /// Texto ao lado do ícone: só com o ar ligado e o ajuste ativo.
    public static func statusItemTitle(state: ACState?, showTemp: Bool) -> String? {
        guard showTemp, let state, state.power, let target = state.target else { return nil }
        return temperature(target)
    }

    public static func modeTitle(_ mode: ACMode) -> String {
        switch mode {
        case .cool: return "Frio"
        case .dry: return "Desumidificar"
        case .fan: return "Ventilar"
        }
    }

    /// "liga às 06:30 · desliga às 23:00"; `nil` sem timer.
    public static func timerText(_ state: ACState?) -> String? {
        let parts = [state?.startAt.map { "liga às \($0.label)" },
                     state?.stopAt.map { "desliga às \($0.label)" }].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    public static func connection(_ c: AppModel.Connection, now: Date, calendar: Calendar) -> String {
        switch c {
        case .connecting:
            return "Conectando…"
        case .ok(let lastRead):
            let minutes = Int(now.timeIntervalSince(lastRead) / 60)
            return minutes < 1 ? "Conectado · atualizado agora" : "Conectado · atualizado há \(minutes) min"
        case .offline(let lastRead?):
            let p = calendar.dateComponents([.hour, .minute], from: lastRead)
            return "Sem conexão · última leitura às " + HourMinute(hour: p.hour ?? 0, minute: p.minute ?? 0).label
        case .offline(nil):
            return "Sem conexão"
        case .invalidToken:
            return "Token inválido"
        case .noToken:
            return "Sem token"
        case .noDevice:
            return "Nenhum ar-condicionado na conta"
        }
    }

    /// "0,96 kWh · R$ 0,91"; só kWh sem tarifa.
    public static func energy(wh: Int, tariff: Decimal?) -> String {
        let kwh = EnergyMath.formatKWh(wh)
        guard let reais = EnergyMath.reais(wh: wh, tariff: tariff) else { return kwh }
        return kwh + " · " + EnergyMath.formatBRL(reais)
    }

    /// "25°, nível 1, 8 h"; resfriamento rápido: "até 23°".
    public static func presetSummary(_ preset: Preset) -> String {
        if let target = preset.quickCoolTarget { return "até " + temperature(target) }
        var parts: [String] = []
        for change in preset.changes {
            switch change {
            case .target(let t): parts.append(temperature(t))
            case .fan(let f): parts.append(f.title.lowercased())
            default: break
            }
        }
        if let minutes = preset.stopAfterMinutes { parts.append(TimerPlanner.optionTitle(minutes)) }
        return parts.joined(separator: ", ")
    }

    private static let months = ["Janeiro", "Fevereiro", "Março", "Abril", "Maio", "Junho", "Julho",
                                 "Agosto", "Setembro", "Outubro", "Novembro", "Dezembro"]

    public static func monthName(_ month: Int) -> String { months[(month - 1) % 12] }

    /// "dez".
    public static func monthShort(_ month: Int) -> String {
        String(monthName(month).prefix(3)).lowercased()
    }
}
