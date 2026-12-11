import AppKit
import ArMacCore
import Observation
import SwiftUI

/// Aba escolhida no menu. Guarda a última em `UserDefaults` ("menuTab").
@MainActor @Observable
final class MenuTabState {
    @ObservationIgnored private let defaults: UserDefaults

    var tab: MenuTab {
        didSet { defaults.set(tab.rawValue, forKey: MenuTab.defaultsKey) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        tab = MenuTab(stored: defaults.string(forKey: MenuTab.defaultsKey))
    }
}

/// Topo do menu: chave segmentada "Ar do quarto | TV" (trilho cinza, aba escolhida clara com sombra).
struct MenuTabsView: View {
    let tabs: MenuTabState
    @Namespace private var pill
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 0) {
            segment(.ac, "Ar do quarto")
            segment(.tv, "TV")
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08)))
        .padding(.horizontal, 14)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .frame(minWidth: MenuHeaderView.width, maxWidth: .infinity)
    }

    private func segment(_ tab: MenuTab, _ title: String) -> some View {
        let selected = tabs.tab == tab
        return Button {
            withAnimation(.snappy(duration: 0.22)) { tabs.tab = tab }
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.primary)
                .frame(maxWidth: .infinity)
                .frame(height: 26)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(scheme == .dark ? Color.white.opacity(0.22) : Color.white)
                            .shadow(color: .black.opacity(0.15), radius: 1, y: 1)
                            .matchedGeometryEffect(id: "pill", in: pill)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }
}

/// Topo da aba TV: "TV" + chave liga/desliga; linha "Volume" com sem som, −, número e +.
struct TVHeaderView: View {
    let tv: TVModel

    private var state: TVState? { tv.state }
    private var shownOn: Bool { tv.shownOn }
    private var controlsEnabled: Bool { tv.controlsEnabled }
    private var powerEnabled: Bool { tv.powerEnabled }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("TV")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
                Toggle("TV ligada", isOn: Binding(get: { shownOn }, set: { tv.setPower($0) }))
                    .toggleStyle(PowerSwitchStyle())
                    .labelsHidden()
                    .disabled(!powerEnabled)
                    .accessibilityLabel("TV")
                    .accessibilityValue(shownOn ? "Ligada" : "Desligada")
                    .modifier(NoMACHelp(show: !tv.canPowerOn))
            }
            .padding(.bottom, 6)

            HStack {
                Text("Volume")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                TVVolumeControl(tv: tv)
            }
            .opacity(controlsEnabled ? 1 : 0.4)
            .disabled(!controlsEnabled)
        }
        .padding(.horizontal, 14)
        .padding(.top, 8)
        .padding(.bottom, 6)
        .frame(minWidth: MenuHeaderView.width, maxWidth: .infinity, alignment: .leading)
    }
}

/// Sem som, −, número (rola como a temperatura) e + (menu e janela).
struct TVVolumeControl: View {
    let tv: TVModel

    var body: some View {
        let muted = tv.state?.muted ?? false
        let level = tv.state?.volume
        return HStack(spacing: 6) {
            StepButton(symbol: muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                       label: muted ? "Ativar som" : "Sem som") { tv.setMute(!muted) }
            StepButton(symbol: "minus", label: "Diminuir volume") { tv.stepVolume(by: -1) }
                .disabled((level ?? 0) <= 0)
            Text(MenuText.tvVolume(level))
                .font(.system(size: 17, weight: .medium))
                .monospacedDigit()
                // Os números rolam para cima ou para baixo, como a temperatura do ar.
                .contentTransition(.numericText(value: Double(level ?? 0)))
                .animation(.snappy(duration: 0.25), value: level)
                .frame(minWidth: 46)
                .accessibilityLabel("Volume \(MenuText.tvVolume(level))")
            StepButton(symbol: "plus", label: "Aumentar volume") { tv.stepVolume(by: 1) }
                .disabled((level ?? 100) >= 100)
        }
    }
}

extension TVModel {
    /// Ligada, ou ligando por Wake-on-LAN.
    var shownOn: Bool { state?.isOn == true || isWaking }
    /// Volume, controle, apps e entradas: só com a TV pronta e ligada.
    var controlsEnabled: Bool { status == .ready && state?.isOn == true }

    /// Desligar: com a TV pronta. Ligar: Wake-on-LAN, só com MAC salvo.
    var powerEnabled: Bool {
        if isWaking { return false }
        if state?.isOn == true { return status == .ready }
        return canPowerOn && [.ready, .unreachable, .connecting].contains(status)
    }
}

/// Dica no ponteiro só quando falta o MAC para ligar a TV.
struct NoMACHelp: ViewModifier {
    let show: Bool

    func body(content: Content) -> some View {
        if show { content.help(TVModel.noMACMessage) } else { content }
    }
}

/// Nota abaixo do cabeçalho da TV: sem MAC salvo, o Mac não consegue ligar a TV.
struct TVNoMACHint: View {
    var body: some View {
        Text(TVModel.noMACMessage)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: MenuHeaderView.width - 28, alignment: .leading)
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
            .frame(minWidth: MenuHeaderView.width, maxWidth: .infinity, alignment: .leading)
    }
}

/// Controle da aba TV: círculo com setas e OK no meio; à direita, Voltar, Início, Play/Pausa e Config.
struct TVRemoteView: View {
    let tv: TVModel

    private var enabled: Bool { tv.status == .ready && tv.state?.isOn == true }

    var body: some View {
        HStack(alignment: .center) {
            dpad
            Spacer(minLength: 12)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    RemoteTile(label: "Voltar") { Text("Voltar") } action: { tv.press(.back) }
                    RemoteTile(label: "Início") { Text("Início") } action: { tv.press(.home) }
                }
                GridRow {
                    RemoteTile(label: "Play/Pausa") { Image(systemName: "playpause.fill") } action: {
                        tv.playPause()
                    }
                    RemoteTile(label: "Configurações") { Text("Config.") } action: { tv.press(.menu) }
                }
            }
            .frame(width: 128)
        }
        .padding(.horizontal, 16)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .frame(minWidth: MenuHeaderView.width, maxWidth: .infinity)
        .opacity(enabled ? 1 : 0.4)
        .disabled(!enabled)
        .animation(.easeInOut(duration: 0.25), value: enabled)
    }

    private var dpad: some View {
        TVDPad(tv: tv, size: 112)
    }
}

/// Círculo com as setas e o OK no meio (menu e janela).
struct TVDPad: View {
    let tv: TVModel
    let size: CGFloat

    var body: some View {
        ZStack {
            Circle().fill(Color.primary.opacity(0.07))
            VStack {
                ArrowKey(symbol: "chevron.up", label: "Cima") { tv.press(.up) }
                Spacer()
                ArrowKey(symbol: "chevron.down", label: "Baixo") { tv.press(.down) }
            }
            .padding(.vertical, 4)
            HStack {
                ArrowKey(symbol: "chevron.left", label: "Esquerda") { tv.press(.left) }
                Spacer()
                ArrowKey(symbol: "chevron.right", label: "Direita") { tv.press(.right) }
            }
            .padding(.horizontal, 4)
            OKKey { tv.press(.enter) }
        }
        .frame(width: size, height: size)
    }
}

/// Seta do círculo: área de clique 30×30, fundo só ao passar o mouse.
private struct ArrowKey: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.primary.opacity(hover ? 0.12 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// OK no meio do círculo: disco claro com sombra.
private struct OKKey: View {
    let action: () -> Void
    @State private var hover = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button(action: action) {
            Text("OK")
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 44, height: 44)
                .background(Circle()
                    .fill(scheme == .dark ? Color.white.opacity(hover ? 0.3 : 0.22) : Color.white.opacity(hover ? 0.85 : 1))
                    .shadow(color: .black.opacity(0.2), radius: 1.5, y: 1))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("OK")
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// Botão da grade 2×2 ao lado do círculo.
struct RemoteTile<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            content
                .font(.system(size: 12))
                .frame(maxWidth: .infinity)
                .frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(hover ? 0.14 : 0.07)))
                .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// Imagem da tela da TV decodificada uma vez por JPEG novo (o corpo da vista roda mais vezes).
@MainActor
final class TVScreenImageCache {
    private var data: Data?
    private var image: NSImage?

    func image(for data: Data?) -> NSImage? {
        guard let data else { return nil }
        if data != self.data {
            self.data = data
            image = NSImage(data: data)
        }
        return image
    }
}

/// Miniatura 16:9 da tela da TV na aba TV do menu. Clique abre a janela na seção TV.
struct TVScreenThumbnail: View {
    /// Margens: as mesmas dos blocos App e Entrada (14 dos lados), 2 em cima e 6 embaixo.
    static let sideInset: CGFloat = 14
    static let verticalInsets: CGFloat = 8
    static let cornerRadius: CGFloat = 12

    /// Altura da linha para a largura do menu: imagem 16:9 na largura menos as margens.
    static func rowHeight(forWidth width: CGFloat) -> CGFloat {
        ((max(width, MenuHeaderView.width) - 2 * sideInset) * 9 / 16).rounded() + verticalInsets
    }

    let tv: TVModel
    let open: () -> Void
    @State private var cache = TVScreenImageCache()
    @State private var hover = false

    var body: some View {
        Button(action: open) {
            ZStack {
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous).fill(Color.black.opacity(0.85))
                if let image = cache.image(for: tv.screen) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(16 / 9, contentMode: .fill)
                        .transition(.opacity)
                } else if !tv.screenUnavailable {
                    ProgressView().controlSize(.small).tint(.white)
                }
                if tv.screenUnavailable {
                    Text(TVModel.screenUnavailableMessage)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .aspectRatio(16 / 9, contentMode: .fit)
            .clipShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                .strokeBorder(Color.primary.opacity(hover ? 0.35 : 0.12), lineWidth: 0.5))
            .contentShape(RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tela da TV")
        .accessibilityHint("Abre a tela da TV na janela")
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .animation(.easeInOut(duration: 0.2), value: tv.screen == nil)
        .padding(.horizontal, Self.sideInset)
        .padding(.top, 2)
        .padding(.bottom, Self.verticalInsets - 2)
        .frame(minWidth: MenuHeaderView.width, maxWidth: .infinity)
    }
}

/// Vista da miniatura no menu: a altura sempre acompanha a largura (16:9). O menu só estica a largura
/// das vistas dos itens; sem isto, a altura ficaria a do primeiro cálculo.
/// O tamanho ideal é o mínimo do menu: a imagem (1280 px) não pode alargar o menu.
final class TVThumbnailHostingView: NSHostingView<TVScreenThumbnail> {
    override var fittingSize: NSSize {
        NSSize(width: MenuHeaderView.width, height: TVScreenThumbnail.rowHeight(forWidth: MenuHeaderView.width))
    }

    override func setFrameSize(_ newSize: NSSize) {
        let width = max(newSize.width, MenuHeaderView.width)
        super.setFrameSize(NSSize(width: width, height: TVScreenThumbnail.rowHeight(forWidth: width)))
    }
}
