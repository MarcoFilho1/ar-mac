import ArMacCore
import SwiftUI

/// Topo do menu: nome + chave, quarto + alvo com − e +. Os blocos Modo e Ventilação são linhas próprias (`MenuBlockRow`).
struct MenuHeaderView: View {
    static let width: CGFloat = 300

    let model: AppModel

    private var state: ACState? { model.state }
    private var isOn: Bool { state?.power ?? false }
    private var controlsEnabled: Bool { isOn && state != nil }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(model.deviceAlias.isEmpty ? "Ar-condicionado" : model.deviceAlias)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Spacer()
                Toggle("Ligado", isOn: Binding(get: { isOn }, set: { model.setPower($0) }))
                    .toggleStyle(PowerSwitchStyle())
                    .labelsHidden()
                    .disabled(state == nil)
            }
            .padding(.bottom, 6)

            HStack {
                Text(state?.room.map { "Quarto em " + MenuText.temperature($0) } ?? "Quarto —")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                stepper
            }
            .opacity(controlsEnabled ? 1 : 0.4)
            .disabled(!controlsEnabled)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(minWidth: Self.width, maxWidth: .infinity, alignment: .leading)
    }

    private var stepper: some View {
        HStack(spacing: 6) {
            StepButton(symbol: "minus", label: "Diminuir") { model.stepTarget(by: -0.5) }
                .disabled((state?.target ?? 16) <= 16)
            Text(state?.target.map(MenuText.temperature) ?? "—")
                .font(.system(size: 17, weight: .medium))
                .monospacedDigit()
                // Os números rolam para cima ou para baixo ao mudar a temperatura.
                .contentTransition(.numericText(value: state?.target ?? 0))
                .animation(.snappy(duration: 0.25), value: state?.target)
                .frame(minWidth: 46)
            StepButton(symbol: "plus", label: "Aumentar") { model.stepTarget(by: 0.5) }
                .disabled((state?.target ?? 30) >= 30)
        }
    }
}

private struct StepButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.primary.opacity(hover ? 0.16 : 0.09)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .onHover { hover = $0 }
    }
}

/// Bloco Modo ou Ventilação: uma linha própria do menu, com submenu que abre ao lado ao passar o mouse.
struct MenuBlockRow: View {
    let symbol: String
    let title: String
    let caption: String
    let highlighted: Bool
    let enabled: Bool
    /// Segundos por volta do ícone girando (o ventilador com o ar ligado); nil = parado.
    var spinPeriod: Double? = nil
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 9) {
            icon
                .foregroundStyle(highlighted ? Color.white : Color.primary)
                .frame(width: 28, height: 28)
                .background(Circle().fill(highlighted ? Color.accentColor : Color.primary.opacity(0.12)))
                .animation(.easeInOut(duration: 0.25), value: highlighted)
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                    .contentTransition(.interpolate)
                    .animation(.snappy(duration: 0.25), value: title)
                Text(caption)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10)
        .frame(height: 48)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
            .fill(Color.primary.opacity(hover && enabled ? 0.13 : 0.07)))
        .animation(.easeOut(duration: 0.12), value: hover)
        .opacity(enabled ? 1 : 0.4)
        .animation(.easeInOut(duration: 0.25), value: enabled)
        .padding(.horizontal, 14)
        .padding(.vertical, 3)
        .frame(minWidth: MenuHeaderView.width, maxWidth: .infinity)
        .onHover { hover = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(caption): \(title)")
    }

    /// Ícone do bloco: troca com efeito do SF Symbols e, se tiver `spinPeriod`, gira sem parar.
    @ViewBuilder private var icon: some View {
        let image = Image(systemName: symbol)
            .font(.system(size: 12, weight: .medium))
            .contentTransition(.symbolEffect(.replace))
        if let period = spinPeriod, enabled, !reduceMotion {
            TimelineView(.animation) { context in
                let turns = context.date.timeIntervalSinceReferenceDate / period
                image.rotationEffect(.degrees(turns.truncatingRemainder(dividingBy: 1) * 360))
            }
        } else {
            image
        }
    }
}

/// Chave liga/desliga que fica azul mesmo com o menu fora de foco (o `.switch` do sistema fica cinza).
private struct PowerSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            Capsule()
                .fill(configuration.isOn ? Color(nsColor: .controlAccentColor) : Color.primary.opacity(0.2))
                .frame(width: 36, height: 21)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5)
                        .padding(2)
                }
                .animation(.spring(response: 0.28, dampingFraction: 0.68), value: configuration.isOn)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(configuration.isOn ? "Ligado" : "Desligado")
        .accessibilityAddTraits(.isToggle)
    }
}
