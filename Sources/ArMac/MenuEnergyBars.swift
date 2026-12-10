import ArMacCore
import SwiftUI

/// Mini gráfico dos últimos meses no submenu Energia.
struct MenuEnergyBars: View {
    let months: [MonthUsage]

    var body: some View {
        let top = max(months.map(\.wh).max() ?? 0, 1)
        VStack(alignment: .leading, spacing: 4) {
            Text("Meses")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(months, id: \.month) { m in
                    VStack(spacing: 3) {
                        UnevenRoundedRectangle(topLeadingRadius: 3, topTrailingRadius: 3, style: .continuous)
                            .fill(m.wh > 0 ? Color.accentColor : Color.primary.opacity(0.12))
                            .frame(height: max(2, CGFloat(m.wh) / CGFloat(top) * 44))
                        Text(MenuText.monthShort(m.month))
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 62, alignment: .bottom)
            if months.contains(where: { $0.wh == 0 }) {
                Text("Mês sem barra: sem dados do ar.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .frame(width: 250, alignment: .leading)
    }
}
