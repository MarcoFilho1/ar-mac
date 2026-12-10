import ArMacCore
import SwiftUI

/// Bloco que mostra as suas opções logo abaixo, dentro do próprio menu.
enum HeaderBlock {
    case mode, fan
}

/// Topo do menu: nome + chave, quarto + alvo com − e +, blocos Modo e Ventilação.
struct MenuHeaderView: View {
    static let width: CGFloat = 300
    static let space = "menuHeader"

    let model: AppModel
    /// Bloco com as opções abertas abaixo do topo (a seta do bloco vira ⌄).
    var expanded: HeaderBlock?
    /// Clique num bloco: retângulo do bloco no espaço `space` (origem no topo à esquerda).
    let onBlock: (HeaderBlock, CGRect) -> Void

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

            Group {
                HStack {
                    Text(state?.room.map { "Quarto em " + MenuText.temperature($0) } ?? "Quarto —")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    stepper
                }
                .padding(.bottom, 10)

                HStack(spacing: 8) {
                    BlockTile(symbol: state?.mode?.symbol ?? "snowflake",
                              title: state?.mode.map(MenuText.modeTitle) ?? "—",
                              caption: "Modo",
                              open: expanded == .mode,
                              highlighted: isOn) { onBlock(.mode, $0) }
                    BlockTile(symbol: "fan",
                              title: state?.fan?.title ?? "—",
                              caption: "Ventilação",
                              open: expanded == .fan,
                              highlighted: false) { onBlock(.fan, $0) }
                }
            }
            .opacity(controlsEnabled ? 1 : 0.4)
            .disabled(!controlsEnabled)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 10)
        .frame(width: Self.width, alignment: .leading)
        .coordinateSpace(name: Self.space)
    }

    private var stepper: some View {
        HStack(spacing: 6) {
            StepButton(symbol: "minus", label: "Diminuir") { model.stepTarget(by: -0.5) }
                .disabled((state?.target ?? 16) <= 16)
            Text(state?.target.map(MenuText.temperature) ?? "—")
                .font(.system(size: 17, weight: .medium))
                .monospacedDigit()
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

private struct BlockTile: View {
    let symbol: String
    let title: String
    let caption: String
    let open: Bool
    let highlighted: Bool
    let action: (CGRect) -> Void
    @State private var hover = false

    var body: some View {
        GeometryReader { geo in
            let frame = geo.frame(in: .named(MenuHeaderView.space))
            Button { action(frame) } label: {
                HStack(spacing: 9) {
                    Image(systemName: symbol)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(highlighted ? Color.white : Color.primary)
                        .frame(width: 28, height: 28)
                        .background(Circle().fill(highlighted ? Color.accentColor : Color.primary.opacity(0.12)))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Text(caption + (open ? " ⌄" : " ›"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10)
                .frame(width: geo.size.width, height: geo.size.height)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.13 : 0.07)))
                .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(caption): \(title)")
            .onHover { hover = $0 }
        }
        .frame(height: 50)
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
                .animation(.easeOut(duration: 0.15), value: configuration.isOn)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(configuration.isOn ? "Ligado" : "Desligado")
        .accessibilityAddTraits(.isToggle)
    }
}
