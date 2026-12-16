import AppKit
import ArMacCore
import SwiftUI

/// Seção TV da janela: a tela da TV grande no centro e o controle ao lado (ou embaixo, se estreito).
/// Com a seção em foco, o teclado vira controle remoto (`TVKeyMap`).
struct TVView: View {
    let tv: TVModel
    let navigation: WindowNavigation
    @FocusState private var focused: Bool
    @State private var cache = TVScreenImageCache()

    /// Largura mínima do conteúdo para pôr o controle ao lado da imagem.
    private static let sideBySideWidth: CGFloat = 860
    private static let controlsWidth: CGFloat = 272

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(title: "TV", subtitle: subtitle) { powerToggle }
                    if geo.size.width - 56 >= Self.sideBySideWidth {
                        HStack(alignment: .top, spacing: 20) {
                            screenColumn
                            controls(sideBySide: true).frame(width: Self.controlsWidth)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 16) {
                            screenColumn
                            controls(sideBySide: false)
                        }
                    }
                }
                .padding(.horizontal, 28)
                .padding(.top, 4)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onKeyPress(phases: [.down, .repeat]) { press in handle(press) }
        .onAppear { focused = true }
    }

    private var subtitle: String {
        if tv.controlsEnabled, let title = tv.state?.currentTitle { return "Passando agora: \(title)" }
        return MenuText.tvStatus(tv.status, isWaking: tv.isWaking, isOn: tv.state?.isOn)
    }

    private var powerToggle: some View {
        Toggle("TV ligada", isOn: Binding(get: { tv.shownOn }, set: { tv.setPower($0) }))
            .toggleStyle(PowerSwitchStyle())
            .labelsHidden()
            .disabled(!tv.powerEnabled)
            .accessibilityLabel("TV")
            .accessibilityValue(tv.shownOn ? "Ligada" : "Desligada")
            .modifier(NoMACHelp(show: !tv.canPowerOn))
    }

    // MARK: - Tela

    private var screenColumn: some View {
        VStack(alignment: .trailing, spacing: 6) {
            screen
            Group {
                if tv.controlsEnabled, let at = tv.screenUpdatedAt {
                    Text("Atualizada às \(at.formatted(.dateTime.hour().minute().second()))")
                } else {
                    Text(" ")
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(.tertiary)
            .monospacedDigit()
        }
        .frame(maxWidth: .infinity)
    }

    private var screen: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.88))
            if tv.controlsEnabled {
                if let image = cache.image(for: tv.screen) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(16 / 9, contentMode: .fit)
                        .transition(.opacity)
                } else if !tv.screenUnavailable {
                    ProgressView().controlSize(.small).tint(.white)
                }
                if tv.screenUnavailable {
                    ScreenNote(symbol: "eye.slash", title: TVModel.screenUnavailableMessage,
                               detail: "Alguns apps bloqueiam a captura da tela. O controle continua funcionando.")
                }
            } else {
                statePanel
            }
        }
        .aspectRatio(16 / 9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(.separator, lineWidth: 0.5))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tela da TV")
        .animation(.easeInOut(duration: 0.2), value: tv.screen == nil)
    }

    /// Sem imagem: diz em que estado a TV está e o que fazer.
    @ViewBuilder private var statePanel: some View {
        if tv.isWaking {
            ScreenNote(symbol: "power", title: "Ligando a TV…", detail: "Isso leva alguns segundos.", busy: true)
        } else {
            switch tv.status {
            case .notSetUp, .keyRejected:
                ScreenNote(symbol: "tv", title: "A TV não está pareada.",
                           detail: "Pareie a TV nos Ajustes para ver a tela e controlar daqui.") {
                    Button("Abrir Ajustes…") { navigation.section = .settings }
                }
            case .pairing:
                ScreenNote(symbol: "hourglass", title: "Aceite o aviso na TV.",
                           detail: "Use o controle da TV para aceitar o ar-mac.", busy: true)
            case .connecting:
                ScreenNote(symbol: "tv", title: "Conectando à TV…", detail: nil, busy: true)
            case .unreachable:
                ScreenNote(symbol: "wifi.slash", title: "TV fora de alcance.",
                           detail: tv.canPowerOn ? "A TV está desligada ou fora da rede de casa."
                                                 : TVModel.noMACMessage) { powerButton }
            case .ready:
                ScreenNote(symbol: "power", title: "A TV está desligada.",
                           detail: tv.canPowerOn ? nil : TVModel.noMACMessage) { powerButton }
            }
        }
    }

    private var powerButton: some View {
        Button("Ligar a TV") { tv.setPower(true) }
            .disabled(!tv.canPowerOn)
    }

    // MARK: - Controle

    /// Ao lado da imagem: tudo numa coluna. Embaixo (janela estreita): linhas à esquerda, controle à direita.
    @ViewBuilder private func controls(sideBySide: Bool) -> some View {
        Card {
            if sideBySide {
                VStack(alignment: .leading, spacing: 0) {
                    rows
                    remote.padding(.top, 14)
                    keyboardHint.padding(.top, 12)
                }
            } else {
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 0) {
                        rows
                        keyboardHint.padding(.top, 12)
                    }
                    remote.frame(width: 240)
                }
            }
        }
        .opacity(tv.controlsEnabled ? 1 : 0.4)
        .disabled(!tv.controlsEnabled)
        .animation(.easeInOut(duration: 0.25), value: tv.controlsEnabled)
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 0) {
            CardRow(label: "Volume") { TVVolumeControl(tv: tv) }
            CardRow(label: "App") { appMenu }
            CardRow(label: "Entrada", divider: false) { inputMenu }
        }
    }

    private var keyboardHint: some View {
        Text("Teclado: setas, Enter (OK), Esc (Voltar), H (Início), espaço (Play/Pausa), + e − (volume).")
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var remote: some View {
        VStack(spacing: 12) {
            TVDPad(tv: tv, size: 132)
            Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                GridRow {
                    RemoteTile(label: "Voltar") { Text("Voltar") } action: { tv.press(.back) }
                    RemoteTile(label: "Início") { Text("Início") } action: { tv.press(.home) }
                }
                GridRow {
                    RemoteTile(label: "Play/Pausa") { Image(systemName: "playpause.fill") } action: { tv.playPause() }
                    RemoteTile(label: "Configurações") { Text("Config.") } action: { tv.press(.menu) }
                }
            }
            .frame(maxWidth: 240)
        }
        .frame(maxWidth: .infinity)
    }

    private var appMenu: some View {
        let state = tv.state
        return Menu(state?.currentTitle ?? "—") {
            ForEach(state?.apps ?? [], id: \.id) { app in
                Button {
                    tv.launch(app.id)
                    focused = true
                } label: {
                    if app.id == state?.appID { Label(app.title, systemImage: "checkmark") } else { Text(app.title) }
                }
            }
        }
        .fixedSize()
        .disabled(state?.apps.isEmpty ?? true)
        .accessibilityLabel("App")
    }

    private var inputMenu: some View {
        let state = tv.state
        let current = state.flatMap { s in s.inputs.first { !$0.appID.isEmpty && $0.appID == s.appID } }
        return Menu(current?.label ?? "—") {
            ForEach(state?.inputs ?? [], id: \.id) { input in
                Button {
                    tv.switchInput(input.id)
                    focused = true
                } label: {
                    if input.id == current?.id { Label(input.label, systemImage: "checkmark") } else { Text(input.label) }
                }
            }
        }
        .fixedSize()
        .disabled(state?.inputs.isEmpty ?? true)
        .accessibilityLabel("Entrada")
    }

    // MARK: - Teclado

    private func handle(_ press: KeyPress) -> KeyPress.Result {
        // Atalhos com ⌘, ⌃ ou ⌥ (⌘W, ⌘Q…) seguem para o app.
        guard press.modifiers.isDisjoint(with: [.command, .control, .option]), tv.controlsEnabled,
              let action = TVKeyMap.action(for: press.key.character) else { return .ignored }
        // Tecla segurada: repete só as setas e o volume (OK, Voltar, Início e Play/Pausa uma vez por toque).
        if press.phase == .repeat {
            switch action {
            case .button(.up), .button(.down), .button(.left), .button(.right), .volume: break
            default: return .handled
            }
        }
        switch action {
        case .button(let button): tv.press(button)
        case .playPause: tv.playPause()
        case .volume(let delta): tv.stepVolume(by: delta)
        }
        return .handled
    }
}

/// Texto no meio da área da tela: ícone, título, detalhe e uma ação opcional.
private struct ScreenNote<Action: View>: View {
    let symbol: String
    let title: String
    let detail: String?
    var busy = false
    @ViewBuilder var action: Action

    var body: some View {
        VStack(spacing: 8) {
            if busy {
                ProgressView().controlSize(.small).tint(.white)
            } else {
                Image(systemName: symbol).font(.system(size: 26, weight: .light))
            }
            Text(title).font(.system(size: 15, weight: .semibold))
            if let detail {
                Text(detail)
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
            }
            action.padding(.top, 4)
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.35)))
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .contain)
    }
}

extension ScreenNote where Action == EmptyView {
    init(symbol: String, title: String, detail: String?, busy: Bool = false) {
        self.init(symbol: symbol, title: title, detail: detail, busy: busy) { EmptyView() }
    }
}
