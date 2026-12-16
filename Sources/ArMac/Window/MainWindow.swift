import AppKit
import ArMacCore
import Observation
import SwiftUI

/// Seção aberta na janela (compartilhada entre o AppKit e o SwiftUI).
@MainActor @Observable
final class WindowNavigation {
    var section: WindowSection = .energy { didSet { onChange?() } }
    /// Avisa o controlador da janela (a captura da tela só roda com a seção TV visível).
    @ObservationIgnored var onChange: (() -> Void)?
}

extension WindowSection {
    static let ordered: [WindowSection] = [.energy, .timers, .presets, .tv, .settings]

    var title: String {
        switch self {
        case .energy: return "Energia"
        case .timers: return "Timers"
        case .presets: return "Presets"
        case .tv: return "TV"
        case .settings: return "Ajustes"
        }
    }

    var symbol: String {
        switch self {
        case .energy: return "bolt.fill"
        case .timers: return "timer"
        case .presets: return "sparkles"
        case .tv: return "tv"
        case .settings: return "gearshape"
        }
    }
}

/// Janela completa (spec §6.2): uma instância só, 860×600, abre na seção pedida.
@MainActor
final class MainWindowController: NSObject, NSWindowDelegate {
    static let size = NSSize(width: 860, height: 600)

    private let model: AppModel
    private let tvVisibility: TVVisibility
    private let navigation = WindowNavigation()
    private var window: NSWindow?

    private var isOpen = false

    init(model: AppModel, tvVisibility: TVVisibility) {
        self.model = model
        self.tvVisibility = tvVisibility
        super.init()
        navigation.onChange = { [weak self] in self?.updateScreenWatch() }
    }

    /// Janela aberta: consulta a cada 5 s, como com o menu aberto (o ar e a TV).
    func windowWillClose(_ notification: Notification) {
        isOpen = false
        model.windowVisibility(false)
        tvVisibility.window = false
        updateScreenWatch()
    }

    func windowDidMiniaturize(_ notification: Notification) { updateScreenWatch() }
    func windowDidDeminiaturize(_ notification: Notification) { updateScreenWatch() }
    func windowDidChangeOcclusionState(_ notification: Notification) { updateScreenWatch() }

    /// A tela da TV só é capturada com a seção TV na frente: janela aberta, não minimizada e visível.
    private func updateScreenWatch() {
        guard let window else { return }
        tvVisibility.windowScreen = isOpen && navigation.section == .tv && !window.isMiniaturized
            && window.occlusionState.contains(.visible)
    }

    func show(_ section: WindowSection) {
        let window = self.window ?? makeWindow()
        self.window = window
        isOpen = true
        navigation.section = section
        model.windowVisibility(true)
        tvVisibility.window = true
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        updateScreenWatch()
    }

    private func makeWindow() -> NSWindow {
        let host = NSHostingController(rootView: MainWindowView(model: model, tv: tvVisibility.tv,
                                                                navigation: navigation))
        host.sizingOptions = []
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.contentViewController = host
        window.title = "ar-mac"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = Self.size
        window.setContentSize(Self.size)
        window.setFrameAutosaveName("JanelaPrincipal")
        if window.frame.origin == .zero { window.center() }
        return window
    }
}

/// Conteúdo da janela: barra lateral + seção; sem token, a tela de primeira abertura.
struct MainWindowView: View {
    let model: AppModel
    let tv: TVModel
    @Bindable var navigation: WindowNavigation

    var body: some View {
        Group {
            if model.needsToken {
                TokenOnboardingView(model: model)
            } else {
                NavigationSplitView {
                    Sidebar(model: model, navigation: navigation)
                        .toolbar(removing: .sidebarToggle)
                        .navigationSplitViewColumnWidth(min: 210, ideal: 210, max: 240)
                } detail: {
                    detail
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .safeAreaInset(edge: .top, spacing: 0) {
                            if let banner { BannerStrip(text: banner) }
                        }
                        .animation(.easeOut(duration: 0.2), value: banner)
                }
            }
        }
        .frame(minWidth: MainWindowController.size.width, minHeight: MainWindowController.size.height)
    }

    /// Na seção TV, o aviso é o da TV; nas outras, o do ar.
    private var banner: String? { navigation.section == .tv ? tv.banner : model.banner }

    @ViewBuilder private var detail: some View {
        switch navigation.section {
        case .energy: EnergyView(model: model, navigation: navigation)
        case .timers: TimersView(model: model)
        case .presets: PresetsView(model: model)
        case .tv: TVView(tv: tv, navigation: navigation)
        case .settings: SettingsView(model: model, tv: tv)
        }
    }
}

/// Faixa no alto da seção com o aviso do momento (erro de comando, tarifa inválida…).
/// Some junto com o aviso, depois de 3 s.
private struct BannerStrip: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(text)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(2)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.orange.opacity(0.35), lineWidth: 0.5))
        .padding(.horizontal, 28)
        .padding(.top, 6)
        .padding(.bottom, 8)
        .transition(.move(edge: .top).combined(with: .opacity))
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Barra lateral

private struct Sidebar: View {
    let model: AppModel
    @Bindable var navigation: WindowNavigation

    var body: some View {
        List(selection: Binding(get: { navigation.section }, set: { if let s = $0 { navigation.section = s } })) {
            DeviceCard(model: model)
                .padding(.bottom, 6)
                .selectionDisabled()
            ForEach(WindowSection.ordered, id: \.self) { section in
                Label(section.title, systemImage: section.symbol)
                    .tag(section)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            ConnectionFooter(connection: model.connection)
        }
    }
}

private struct DeviceCard: View {
    let model: AppModel

    var body: some View {
        HStack(spacing: 10) {
            DeviceIcon(size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text(model.deviceAlias.isEmpty ? "Ar-condicionado" : model.deviceAlias)
                    .font(.system(size: 13, weight: .semibold))
                    .lineLimit(1)
                Text(status)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(8)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// "Ligado · Frio 26° · quarto 30°".
    private var status: String {
        guard let s = model.state else { return "Sem leitura" }
        let room = s.room.map { "quarto " + MenuText.temperature($0) }
        guard s.power else { return (["Desligado"] + [room].compactMap { $0 }).joined(separator: " · ") }
        let mode = [s.mode.map(MenuText.modeTitle), s.target.map(MenuText.temperature)]
            .compactMap { $0 }.joined(separator: " ")
        return (["Ligado", mode.isEmpty ? nil : mode, room].compactMap { $0 }).joined(separator: " · ")
    }
}

/// Ícone do aparelho: floco branco num quadrado azul.
struct DeviceIcon: View {
    let size: CGFloat

    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.26, style: .continuous)
            .fill(LinearGradient(colors: [Color(nsColor: .systemTeal), Color(nsColor: .systemBlue)],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: size, height: size)
            .overlay {
                Image(systemName: "snowflake")
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.white)
            }
    }
}

private struct ConnectionFooter: View {
    let connection: AppModel.Connection

    var body: some View {
        TimelineView(.everyMinute) { context in
            HStack(spacing: 6) {
                Circle().fill(dotColor).frame(width: 7, height: 7)
                Text(MenuText.connection(connection, now: context.date, calendar: .current))
                    .lineLimit(2)
                Spacer(minLength: 0)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
        }
    }

    private var dotColor: Color {
        switch connection {
        case .ok: return .green
        case .connecting: return .yellow
        case .offline, .noDevice, .invalidToken, .noToken: return .red
        }
    }
}

// MARK: - Peças comuns das seções

/// Título grande da seção e uma linha de apoio.
struct SectionHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 22, weight: .bold))
                Text(subtitle).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            Spacer()
            trailing
        }
        .padding(.bottom, 16)
    }
}

extension SectionHeader where Trailing == EmptyView {
    init(title: String, subtitle: String) {
        self.init(title: title, subtitle: subtitle) { EmptyView() }
    }
}

/// Cartão com fundo e borda do sistema (claro e escuro).
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(.fill.quinary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.separator, lineWidth: 0.5))
    }
}

/// Linha "rótulo … controle" com divisória embaixo, como nos cartões do protótipo.
struct CardRow<Trailing: View>: View {
    let label: String
    var divider = true
    @ViewBuilder var trailing: Trailing

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(label)
                Spacer()
                trailing
            }
            .padding(.vertical, 9)
            if divider { Divider() }
        }
    }
}

/// Área rolável com o espaçamento das seções.
struct SectionScroll<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) { content }
                .padding(.horizontal, 28)
                .padding(.top, 4)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
