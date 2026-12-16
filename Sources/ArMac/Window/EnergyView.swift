import ArMacCore
import Charts
import SwiftUI

/// Energia (spec §6.2.1): três cartões e o gráfico de comparação.
struct EnergyView: View {
    let model: AppModel
    let navigation: WindowNavigation
    @State private var period: Period = .days

    enum Period: String, CaseIterable {
        case days = "Dias", months = "Meses"
    }

    private var hasTariff: Bool { model.settings.tariff != nil }

    var body: some View {
        SectionScroll {
            SectionHeader(title: "Energia", subtitle: "Consumo medido pelo próprio ar, vindo da LG.") {
                if !hasTariff {
                    Button("Preencher tarifa") { navigation.section = .settings }
                }
            }
            if let energy = model.energy {
                cards(energy)
                    .padding(.bottom, 14)
                chartCard(energy)
            } else {
                ContentUnavailableView("Sem dados de energia ainda", systemImage: "bolt.slash",
                                       description: Text("O consumo aparece depois da primeira leitura da LG."))
                    .padding(.top, 60)
            }
        }
        // Spec §8: atualiza ao abrir a seção (no máximo uma vez por minuto).
        .task { await model.refreshEnergy() }
    }

    // MARK: - Cartões

    private func cards(_ e: EnergySummary) -> some View {
        HStack(alignment: .top, spacing: 12) {
            valueCard(caption: "Hoje (até agora)", wh: e.todayWh, detail: nil)
            valueCard(caption: e.months.last.map { MenuText.monthName($0.month) } ?? "Mês atual",
                      wh: e.monthWh, detail: sinceText(e))
            if let projection = e.projectionWh {
                valueCard(caption: "Projeção do mês", wh: projection, detail: averageText(projection), showKWh: false)
            } else {
                Card {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Projeção do mês").font(.system(size: 12)).foregroundStyle(.secondary)
                        Text("—").font(.system(size: 26, weight: .semibold))
                        Text("sem dias com consumo neste mês").font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    /// R$ grande e kWh embaixo; sem tarifa, o kWh fica grande.
    private func valueCard(caption: String, wh: Int, detail: String?, showKWh: Bool = true) -> some View {
        let cost = model.costText(wh: wh)
        var lines: [String] = []
        if cost != nil, showKWh { lines.append(EnergyMath.formatKWh(wh)) }
        if let detail { lines.append(detail) }
        return Card {
            VStack(alignment: .leading, spacing: 4) {
                Text(caption).font(.system(size: 12)).foregroundStyle(.secondary)
                Text(cost ?? EnergyMath.formatKWh(wh))
                    .font(.system(size: 26, weight: .semibold))
                    .tracking(-0.5)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(lines.isEmpty ? " " : lines.joined(separator: " · "))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// "desde 09/12" quando o primeiro dia com dados cai no mês atual, depois do dia 1.
    private func sinceText(_ e: EnergySummary) -> String? {
        guard let first = e.firstDataDay, let current = e.months.last else { return nil }
        let c = Calendar.current.dateComponents([.year, .month, .day], from: first)
        guard c.year == current.year, c.month == current.month, c.day != 1 else { return nil }
        return "desde " + Self.dayMonth(first)
    }

    /// "na média de 0,88 kWh/dia".
    private func averageText(_ projectionWh: Int) -> String {
        let days = Calendar.current.range(of: .day, in: .month, for: Date())?.count ?? 30
        let avg = Int((Double(projectionWh) / Double(days)).rounded())
        return "na média de \(EnergyMath.formatKWh(avg))/dia"
    }

    // MARK: - Gráfico

    private struct Bar: Identifiable {
        let id: Int
        let label: String
        let wh: Int
    }

    private func bars(_ e: EnergySummary) -> [Bar] {
        switch period {
        case .days:
            return e.days.enumerated().map { i, d in
                Bar(id: i, label: String(format: "%02d", Calendar.current.component(.day, from: d.day)), wh: d.wh)
            }
        case .months:
            return e.months.enumerated().map { i, m in Bar(id: i, label: MenuText.monthShort(m.month), wh: m.wh) }
        }
    }

    private func chartCard(_ e: EnergySummary) -> some View {
        let data = bars(e)
        let maxWh = max(data.map(\.wh).max() ?? 0, 1)
        return Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Comparação").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Picker("Período", selection: $period) {
                        ForEach(Period.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .fixedSize()
                }
                Chart(data) { bar in
                    if bar.wh > 0 {
                        BarMark(x: .value("Período", bar.label), y: .value("kWh", Double(bar.wh) / 1000), width: .ratio(0.55))
                            .foregroundStyle(Color.accentColor)
                            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 5, topTrailingRadius: 5))
                            .annotation(position: .top, spacing: 4) {
                                Text(model.costText(wh: bar.wh) ?? EnergyMath.formatKWh(bar.wh))
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                                    .fixedSize()
                            }
                    } else {
                        // Sem dados: traço baixo, sem valor.
                        BarMark(x: .value("Período", bar.label), y: .value("kWh", Double(maxWh) / 1000 * 0.02),
                                width: .ratio(0.55))
                            .foregroundStyle(.quaternary)
                    }
                }
                .chartYAxis(.hidden)
                .chartYScale(domain: 0...(Double(maxWh) / 1000 * 1.18))
                .chartXAxis {
                    AxisMarks { _ in
                        AxisValueLabel().font(.system(size: 11))
                    }
                }
                .frame(height: 190)
                .animation(.default, value: period)
                if let note = chartNote(e) {
                    Text(note).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
        }
    }

    /// Explica os traços (dias ou meses sem dados).
    private func chartNote(_ e: EnergySummary) -> String? {
        switch period {
        case .days:
            guard e.days.contains(where: { $0.wh == 0 }) else { return nil }
            if let first = e.firstDataDay, let firstShown = e.days.first?.day, first > firstShown {
                return "Dias anteriores a \(Self.dayMonth(first)) sem dados: o ar foi conectado nesse dia."
            }
            return "Dias com traço não têm consumo registrado pela LG."
        case .months:
            guard e.months.contains(where: { $0.wh == 0 }) else { return nil }
            return "Meses com traço não têm dados. A comparação enche mês a mês."
        }
    }

    private static func dayMonth(_ date: Date) -> String {
        let c = Calendar.current.dateComponents([.day, .month], from: date)
        return String(format: "%02d/%02d", c.day ?? 0, c.month ?? 0)
    }
}
