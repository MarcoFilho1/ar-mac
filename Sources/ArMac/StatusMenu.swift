import AppKit
import ArMacCore
import Observation
import SwiftUI

/// Seção da janela completa (Task 11).
enum WindowSection: String {
    case energy, timers, presets, tv, settings
}

/// Ícone na barra de menus e o menu (spec §6.1, opção 2).
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let tv: TVModel
    private let tvVisibility: TVVisibility
    private let tabs: MenuTabState
    private let openWindow: (WindowSection) -> Void
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()

    private var isOpen = false

    // Itens fixos: criados uma vez e atualizados no lugar (o menu pode estar aberto).
    // Trocar de aba só esconde uns e mostra outros (o menu se ajusta mesmo aberto).
    private let tabsItem = NSMenuItem()
    private let headerItem = NSMenuItem()
    /// Blocos Modo e Ventilação: linhas com visual próprio e submenu ao lado, como as outras linhas.
    /// (Um NSMenu.popUp aberto de dentro do menu da barra não aparece.)
    private let modeItem = NSMenuItem()
    private let modeMenu = NSMenu()
    private var modeItems: [(mode: ACMode, item: NSMenuItem)] = []
    private let fanItem = NSMenuItem()
    private let fanMenu = NSMenu()
    private var fanItems: [(fan: FanSetting, item: NSMenuItem)] = []
    private let headerSeparator = NSMenuItem.separator()
    private let bannerItem = NSMenuItem()
    private let swingItem = NSMenuItem()
    private let swingOn = NSMenuItem()
    private let swingOff = NSMenuItem()
    private let timerItem = NSMenuItem()
    private var quickTimerItems: [(minutes: Int, item: NSMenuItem)] = []
    private let stopAtItem = NSMenuItem()
    private let startAtItem = NSMenuItem()
    private let cancelTimerItem = NSMenuItem()
    private let presetsItem = NSMenuItem()
    private let presetsMenu = NSMenu()
    private var shownPresets: [Preset]?
    private let energyItem = NSMenuItem()
    private let energyToday = NSMenuItem()
    private let energyYesterday = NSMenuItem()
    private let energyMonth = NSMenuItem()
    private let energyBarsItem = NSMenuItem()
    private let energyBarsSeparator = NSMenuItem.separator()
    private let lightItem = NSMenuItem()
    private let windowSeparator = NSMenuItem.separator()
    private let openWindowItem = NSMenuItem()
    private let settingsItem = NSMenuItem()
    private let statusSeparator = NSMenuItem.separator()
    private let statusLineItem = NSMenuItem()
    private let tokenItem = NSMenuItem()
    private let tokenSeparator = NSMenuItem.separator()
    private let quitItem = NSMenuItem()

    // Aba TV
    private let tvHeaderItem = NSMenuItem()
    private let tvHintItem = NSMenuItem()
    /// Miniatura da tela da TV (some sem TV pronta e ligada).
    private let tvScreenItem = NSMenuItem()
    /// "Ver a tela da TV…" (⌘T): abre a janela na seção TV.
    private let tvScreenLineItem = NSMenuItem()
    private let tvPromptItem = NSMenuItem()
    private let tvAppItem = NSMenuItem()
    private let tvAppMenu = NSMenu()
    private var shownApps: [TVApp]?
    private let tvInputItem = NSMenuItem()
    private let tvInputMenu = NSMenu()
    private var shownInputs: [TVInput]?
    private let tvRemoteItem = NSMenuItem()

    /// Coluna do texto à direita nas linhas do menu principal e dos submenus.
    private static let mainTab: CGFloat = 238
    private static let subTab: CGFloat = 210

    init(model: AppModel, tvVisibility: TVVisibility, tabs: MenuTabState,
         openWindow: @escaping (WindowSection) -> Void) {
        self.model = model
        tv = tvVisibility.tv
        self.tvVisibility = tvVisibility
        self.tabs = tabs
        self.openWindow = openWindow
        super.init()
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "ar-mac")
            image?.isTemplate = true
            button.image = image
            button.imagePosition = .imageOnly
            button.appearsDisabled = true
        }
        buildMenu()
        statusItem.menu = menu
        observe()
    }

    /// Atalho global: abre o menu como um clique no ícone.
    func open() {
        statusItem.button?.performClick(nil)
    }

    // MARK: - NSMenuDelegate

    func menuWillOpen(_ menu: NSMenu) {
        isOpen = true
        model.menuVisibility(true)
        render() // horários do timer calculados a partir de agora
    }

    func menuDidClose(_ menu: NSMenu) {
        isOpen = false
        model.menuVisibility(false)
        tvVisibility.menu = false
    }

    // MARK: - Observação

    /// Redesenha a cada mudança do modelo. Roda nos modos `.common` do run loop para
    /// atualizar também com o menu aberto (modo de rastreamento de eventos).
    private func observe() {
        withObservationTracking {
            render()
        } onChange: { [weak self] in
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { self?.observe() }
            }
        }
    }

    // MARK: - Montagem

    private func buildMenu() {
        menu.delegate = self
        menu.autoenablesItems = false

        tabsItem.view = fullWidth(NSHostingView(rootView: MenuTabsView(tabs: tabs)))
        buildTVItems()

        let header = NSHostingView(rootView: MenuHeaderView(model: model))
        headerItem.view = fullWidth(header)

        modeItems = ACMode.allCases.map { mode in
            let item = configured(NSMenuItem(), MenuText.modeTitle(mode), #selector(pickMode(_:)))
            item.representedObject = mode.rawValue
            item.image = symbol(mode.symbol)
            return (mode, item)
        }
        let fans: [FanSetting] = (1...5).map(FanSetting.level) + [.auto]
        fanItems = fans.enumerated().map { index, fan in
            (fan, configured(NSMenuItem(), fan.title, #selector(pickFan(_:)), tag: index))
        }
        modeMenu.autoenablesItems = false
        modeItems.forEach { modeMenu.addItem($0.item) }
        fanMenu.autoenablesItems = false
        fanItems.forEach { fanMenu.addItem($0.item) }
        modeItem.view = NSHostingView(rootView: MenuBlockRow(symbol: "snowflake", title: "—", caption: "Modo",
                                                             highlighted: false, enabled: false))
        fanItem.view = NSHostingView(rootView: MenuBlockRow(symbol: "fan", title: "—", caption: "Ventilação",
                                                            highlighted: false, enabled: false))
        for item in [modeItem, fanItem] { item.view = item.view.map(fullWidth) }

        bannerItem.isEnabled = false
        bannerItem.image = symbol("exclamationmark.triangle.fill", color: .systemOrange)

        // Movimento do vento
        swingItem.image = symbol("arrow.up.and.down")
        swingItem.submenu = submenu([
            configured(swingOn, "Ligado (sobe e desce)", #selector(pickSwing(_:)), tag: 1),
            configured(swingOff, "Desligado", #selector(pickSwing(_:)), tag: 0),
        ])

        // Timer
        timerItem.image = symbol("timer")
        quickTimerItems = TimerPlanner.quickOptions.map { minutes in
            (minutes, configured(NSMenuItem(), "", #selector(pickQuickTimer(_:)), tag: minutes))
        }
        let timerNote = noteItem("O próprio ar guarda o horário. Funciona com o Mac desligado.")
        timerItem.submenu = submenu([.sectionHeader(title: "Desligar daqui a")] + quickTimerItems.map(\.item) + [
            .separator(),
            .sectionHeader(title: "Por horário"),
            configured(stopAtItem, "", #selector(openTimers)),
            configured(startAtItem, "", #selector(openTimers)),
            .separator(),
            configured(cancelTimerItem, "", #selector(cancelTimer)),
            .separator(),
            timerNote,
        ])

        // Presets
        presetsItem.image = symbol("sparkles")
        presetsItem.title = "Presets"
        presetsMenu.autoenablesItems = false
        presetsItem.submenu = presetsMenu

        // Energia
        energyItem.image = symbol("bolt")
        for item in [energyToday, energyYesterday, energyMonth] { item.isEnabled = false }
        energyItem.submenu = submenu([
            energyToday, energyYesterday, energyMonth,
            energyBarsSeparator, energyBarsItem,
            .separator(),
            configured(NSMenuItem(), "Ver detalhes na janela…", #selector(openEnergy)),
        ])

        configured(lightItem, "Luz do visor", #selector(toggleLight))
        lightItem.image = symbol("lightbulb")

        configured(openWindowItem, "Abrir janela…", #selector(openMain))
        openWindowItem.keyEquivalent = "o"
        configured(settingsItem, "Ajustes…", #selector(openSettings))
        settingsItem.keyEquivalent = ","
        statusLineItem.isEnabled = false
        configured(tokenItem, "Token inválido — abrir Ajustes…", #selector(openSettings))
        tokenItem.image = symbol("key", color: .systemRed)
        configured(quitItem, "Sair", #selector(quit))
        quitItem.keyEquivalent = "q"

        for item in [tabsItem, headerItem, modeItem, fanItem, headerSeparator,
                     tvHeaderItem, tvHintItem, tvScreenItem, tvPromptItem, tvAppItem, tvInputItem, tvRemoteItem,
                     bannerItem, swingItem, timerItem, presetsItem,
                     energyItem, lightItem, windowSeparator, tvScreenLineItem, openWindowItem, settingsItem,
                     tokenItem, tokenSeparator, quitItem, statusSeparator, statusLineItem] {
            menu.addItem(item)
        }
    }

    @discardableResult
    private func configured(_ item: NSMenuItem, _ title: String, _ action: Selector, tag: Int = 0) -> NSMenuItem {
        item.title = title
        item.action = action
        item.target = self
        item.tag = tag
        item.keyEquivalent = ""
        return item
    }

    private func submenu(_ items: [NSMenuItem]) -> NSMenu {
        let m = NSMenu()
        m.autoenablesItems = false
        items.forEach(m.addItem)
        return m
    }

    private func symbol(_ name: String, color: NSColor? = nil, pointSize: CGFloat? = nil) -> NSImage? {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)
        var config: NSImage.SymbolConfiguration?
        if let pointSize { config = .init(pointSize: pointSize, weight: .regular) }
        if let color {
            let palette = NSImage.SymbolConfiguration(paletteColors: [color])
            config = config?.applying(palette) ?? palette
        }
        guard let config else { return image }
        return image?.withSymbolConfiguration(config)
    }

    /// Texto à esquerda e, à direita na coluna `tab`, um texto secundário.
    private func row(_ left: String, _ right: String?, tab: CGFloat) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: 0)
        let s = NSMutableAttributedString(string: left, attributes: [.font: font])
        if let right, !right.isEmpty {
            let p = NSMutableParagraphStyle()
            p.tabStops = [NSTextTab(textAlignment: .right, location: tab)]
            s.append(NSAttributedString(string: "\t" + right, attributes: [
                .font: font, .foregroundColor: NSColor.secondaryLabelColor]))
            s.addAttribute(.paragraphStyle, value: p, range: NSRange(location: 0, length: s.length))
        }
        return s
    }

    /// Nota de rodapé de submenu em duas linhas, desabilitada.
    private func noteItem(_ text: String) -> NSMenuItem {
        let label = NSTextField(wrappingLabelWithString: text)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        label.preferredMaxLayoutWidth = 222
        let size = label.fittingSize
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 250, height: size.height + 8))
        label.frame = NSRect(x: 14, y: 4, width: 222, height: size.height)
        container.addSubview(label)
        let item = NSMenuItem()
        item.view = container
        item.isEnabled = false
        return item
    }

    // MARK: - Atualização

    private func render() {
        let state = model.state
        let connection = model.connection
        let invalid = connection.needsToken

        // O floco da barra mostra só o ar, nas duas abas.
        if let button = statusItem.button {
            let lit = !invalid && MenuText.statusIconLit(state: state)
            button.appearsDisabled = !lit
            button.setAccessibilityValue(lit ? "Ligado" : "Desligado")
        }

        let tab = tabs.tab
        if isOpen { tvVisibility.menu = tab == .tv }
        let acItems = [headerItem, modeItem, fanItem, headerSeparator, swingItem, timerItem, presetsItem, energyItem,
                       lightItem]
        guard tab == .ac else {
            for item in acItems + [tokenItem, tokenSeparator] { item.isHidden = true }
            renderTV()
            return
        }
        for item in tvItems { item.isHidden = true }

        let normalItems = acItems + [windowSeparator, openWindowItem, settingsItem, statusSeparator, statusLineItem]
        for item in normalItems { item.isHidden = invalid }
        tokenItem.isHidden = !invalid
        tokenItem.title = connection == .noToken ? "Sem token — abrir Ajustes…" : "Token inválido — abrir Ajustes…"
        tokenSeparator.isHidden = !invalid
        let banner = model.banner
        bannerItem.isHidden = invalid || banner == nil
        bannerItem.title = banner ?? ""
        guard !invalid else { return }

        let on = state?.power ?? false
        let controls = on && state != nil
        renderBlocks(state: state, controls: controls)

        // Movimento do vento
        swingItem.attributedTitle = row("Movimento do vento", state?.swing.map { $0 ? "Ligado" : "Desligado" }, tab: Self.mainTab)
        swingItem.isEnabled = controls
        swingOn.state = state?.swing == true ? .on : .off
        swingOff.state = state?.swing == false ? .on : .off

        // Timer
        let timerText = MenuText.timerText(state)
        timerItem.attributedTitle = row("Timer", timerText, tab: Self.mainTab)
        let now = Date()
        for (minutes, item) in quickTimerItems {
            let at = TimerPlanner.stopTime(afterMinutes: minutes, now: now, calendar: .current)
            item.attributedTitle = row(TimerPlanner.optionTitle(minutes), "às " + at.label, tab: Self.subTab)
        }
        stopAtItem.attributedTitle = row("Desligar às…", state?.stopAt?.label, tab: Self.subTab)
        startAtItem.attributedTitle = row("Ligar às…", state?.startAt?.label, tab: Self.subTab)
        cancelTimerItem.attributedTitle = row("Cancelar timer", timerText, tab: Self.subTab)
        cancelTimerItem.isEnabled = timerText != nil

        // Presets
        renderPresets()

        // Energia
        renderEnergy()

        lightItem.state = state?.light == true ? .on : .off
        lightItem.isEnabled = controls

        // Linha de estado
        let conn = MenuText.connection(connection, now: now, calendar: .current)
        statusLineItem.attributedTitle = row(conn, timerText, tab: Self.mainTab)
        statusLineItem.image = symbol("circle.fill", color: dotColor(connection), pointSize: 7)
    }

    // MARK: - Aba TV

    private var tvItems: [NSMenuItem] {
        [tvHeaderItem, tvHintItem, tvScreenItem, tvPromptItem, tvAppItem, tvInputItem, tvRemoteItem, tvScreenLineItem]
    }

    private func buildTVItems() {
        tvHeaderItem.view = fullWidth(NSHostingView(rootView: TVHeaderView(tv: tv)))
        tvHintItem.view = fullWidth(NSHostingView(rootView: TVNoMACHint()))
        tvHintItem.isEnabled = false
        tvScreenItem.view = fullWidth(TVThumbnailHostingView(rootView: TVScreenThumbnail(tv: tv) { [weak self] in
            self?.openTVScreenFromView()
        }))
        configured(tvScreenLineItem, "Ver a tela da TV…", #selector(openTVScreen))
        tvScreenLineItem.keyEquivalent = "t"
        tvScreenLineItem.image = symbol("tv")
        configured(tvPromptItem, "", #selector(openSettings))
        tvAppMenu.autoenablesItems = false
        tvInputMenu.autoenablesItems = false
        tvAppItem.view = fullWidth(NSHostingView(rootView: MenuBlockRow(symbol: "play.fill", title: "—", caption: "App",
                                                                        highlighted: false, enabled: false)))
        tvInputItem.view = fullWidth(NSHostingView(rootView: MenuBlockRow(symbol: "tv", title: "—", caption: "Entrada",
                                                                          highlighted: false, enabled: false)))
        tvRemoteItem.view = fullWidth(NSHostingView(rootView: TVRemoteView(tv: tv)))
    }

    private func renderTV() {
        let status = tv.status
        let state = tv.state
        let prompt = MenuText.tvPrompt(status)
        // Sem pareamento ou esperando o aviso na TV: só a linha que diz o que fazer.
        let paired = ![.notSetUp, .keyRejected, .pairing].contains(status)
        // Fora de alcance: fica a chave de ligar (Wake-on-LAN); os controles somem.
        let reachable = status == .ready || status == .connecting
        let controls = status == .ready && state?.isOn == true

        tvHeaderItem.isHidden = !paired
        tvScreenItem.isHidden = !controls
        tvScreenLineItem.isHidden = !paired
        tvHintItem.isHidden = !paired || tv.canPowerOn || state?.isOn == true || tv.isWaking
        tvPromptItem.isHidden = prompt == nil
        tvPromptItem.title = prompt ?? ""
        tvPromptItem.isEnabled = status == .notSetUp || status == .keyRejected
        tvPromptItem.image = symbol(status == .unreachable ? "wifi.slash" : status == .pairing ? "hourglass" : "tv")
        for item in [tvAppItem, tvInputItem, tvRemoteItem] { item.isHidden = !reachable }

        let currentInput = state.flatMap { s in s.inputs.first { !$0.appID.isEmpty && $0.appID == s.appID } }
        (tvAppItem.view as? NSHostingView<MenuBlockRow>)?.rootView = MenuBlockRow(
            symbol: "play.fill", title: state?.currentTitle ?? "—", caption: "App",
            highlighted: controls, enabled: controls)
        (tvInputItem.view as? NSHostingView<MenuBlockRow>)?.rootView = MenuBlockRow(
            symbol: "tv", title: currentInput?.label ?? "—", caption: "Entrada",
            highlighted: false, enabled: controls)
        renderTVSubmenus(state: state)
        tvAppItem.submenu = controls && !(state?.apps.isEmpty ?? true) ? tvAppMenu : nil
        tvInputItem.submenu = controls && !(state?.inputs.isEmpty ?? true) ? tvInputMenu : nil

        let banner = tv.banner
        bannerItem.isHidden = banner == nil
        bannerItem.title = banner ?? ""

        for item in [windowSeparator, openWindowItem, settingsItem, statusSeparator, statusLineItem] {
            item.isHidden = false
        }
        statusLineItem.attributedTitle = row(MenuText.tvStatus(status, isWaking: tv.isWaking, isOn: state?.isOn),
                                             nil, tab: Self.mainTab)
        statusLineItem.image = symbol("circle.fill", color: dotColor(MenuText.tvDot(status, isWaking: tv.isWaking)),
                                      pointSize: 7)
    }

    /// Refaz os submenus só quando a lista muda; a marca do atual muda a cada leitura.
    private func renderTVSubmenus(state: TVState?) {
        let apps = state?.apps ?? []
        if apps != shownApps {
            shownApps = apps
            tvAppMenu.removeAllItems()
            for app in apps {
                let item = configured(NSMenuItem(), app.title, #selector(pickApp(_:)))
                item.representedObject = app.id
                tvAppMenu.addItem(item)
            }
        }
        let inputs = state?.inputs ?? []
        if inputs != shownInputs {
            shownInputs = inputs
            tvInputMenu.removeAllItems()
            for input in inputs {
                let item = configured(NSMenuItem(), input.label, #selector(pickInput(_:)))
                item.representedObject = input.id
                tvInputMenu.addItem(item)
            }
        }
        for item in tvAppMenu.items {
            item.state = (item.representedObject as? String) == state?.appID ? .on : .off
        }
        for (item, input) in zip(tvInputMenu.items, inputs) {
            item.state = !input.appID.isEmpty && input.appID == state?.appID ? .on : .off
        }
    }

    private func dotColor(_ dot: MenuText.StatusDot) -> NSColor {
        switch dot {
        case .ok: return .systemGreen
        case .busy: return .systemYellow
        case .problem: return .systemRed
        case .idle: return .systemGray
        }
    }

    private func dotColor(_ c: AppModel.Connection) -> NSColor {
        switch c {
        case .ok: return .systemGreen
        case .connecting: return .systemYellow
        case .offline, .noDevice, .invalidToken, .noToken: return .systemRed
        }
    }

    private func renderPresets() {
        let presets = model.presets
        guard presets != shownPresets else { return }
        shownPresets = presets
        presetsMenu.removeAllItems()
        for (index, preset) in presets.enumerated() {
            let item = configured(NSMenuItem(), "", #selector(pickPreset(_:)), tag: index)
            item.attributedTitle = row(preset.name, MenuText.presetSummary(preset), tab: Self.subTab)
            item.image = symbol(preset.symbol)
            presetsMenu.addItem(item)
        }
        if presets.contains(where: { $0.quickCoolTarget != nil }) {
            presetsMenu.addItem(.separator())
            presetsMenu.addItem(noteItem("Resfriamento rápido: força máxima até o quarto chegar na temperatura, depois mantém."))
        }
    }

    private func renderEnergy() {
        let tariff = model.settings.tariff
        guard let energy = model.energy else {
            energyItem.attributedTitle = row("Hoje", "—", tab: Self.mainTab)
            energyToday.attributedTitle = row("Sem dados de energia ainda", nil, tab: Self.subTab)
            energyYesterday.isHidden = true
            energyMonth.isHidden = true
            energyBarsItem.isHidden = true
            energyBarsSeparator.isHidden = true
            return
        }
        let today = MenuText.energy(wh: energy.todayWh, tariff: tariff)
        energyItem.attributedTitle = row("Hoje", today, tab: Self.mainTab)
        energyToday.attributedTitle = row("Hoje", today, tab: Self.subTab)
        energyYesterday.isHidden = false
        energyYesterday.attributedTitle = row("Ontem", energy.yesterdayWh.map { MenuText.energy(wh: $0, tariff: tariff) } ?? "—",
                                              tab: Self.subTab)
        energyMonth.isHidden = false
        let monthName = energy.months.last.map { MenuText.monthName($0.month) } ?? "Mês"
        energyMonth.attributedTitle = row(monthName, MenuText.energy(wh: energy.monthWh, tariff: tariff), tab: Self.subTab)
        energyBarsItem.isHidden = energy.months.isEmpty
        energyBarsSeparator.isHidden = energy.months.isEmpty
        if let host = energyBarsItem.view as? NSHostingView<MenuEnergyBars> {
            host.rootView = MenuEnergyBars(months: energy.months)
            host.frame.size = host.fittingSize
        } else {
            let host = NSHostingView(rootView: MenuEnergyBars(months: energy.months))
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            energyBarsItem.view = host
        }
    }

    // MARK: - Blocos Modo e Ventilação

    /// Vista própria que acompanha a largura do menu, para alinhar com as setas e os textos à direita das linhas.
    private func fullWidth(_ view: NSView) -> NSView {
        let size = view.fittingSize // antes de tirar o tamanho intrínseco
        (view as? NSHostingSizing)?.disableIntrinsicSizing()
        view.frame = NSRect(origin: .zero, size: size)
        view.autoresizingMask = [.width]
        return view
    }

    /// O ventilador do bloco gira mais rápido nos níveis mais altos: 2,4 s por volta no Nível 1, 1 s no 5.
    private static func fanSpinPeriod(_ fan: FanSetting?) -> Double? {
        switch fan {
        case .level(let n): return 2.4 - 0.35 * Double(max(1, min(5, n)) - 1)
        case .auto: return 1.6
        case nil: return nil
        }
    }

    private func renderBlocks(state: ACState?, controls: Bool) {
        let on = state?.power ?? false
        (modeItem.view as? NSHostingView<MenuBlockRow>)?.rootView = MenuBlockRow(
            symbol: state?.mode?.symbol ?? "snowflake",
            title: state?.mode.map(MenuText.modeTitle) ?? "—",
            caption: "Modo", highlighted: on, enabled: controls)
        (fanItem.view as? NSHostingView<MenuBlockRow>)?.rootView = MenuBlockRow(
            symbol: "fan", title: state?.fan?.title ?? "—",
            caption: "Ventilação", highlighted: false, enabled: controls,
            spinPeriod: Self.fanSpinPeriod(state?.fan))
        // Sem submenu com o ar desligado: o bloco fica apagado e não abre nada.
        modeItem.submenu = controls ? modeMenu : nil
        fanItem.submenu = controls ? fanMenu : nil
        for (mode, item) in modeItems { item.state = state?.mode == mode ? .on : .off }
        for (fan, item) in fanItems { item.state = state?.fan == fan ? .on : .off }
    }

    // MARK: - Ações

    @objc private func pickMode(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let mode = ACMode(rawValue: raw) else { return }
        model.setMode(mode)
    }

    @objc private func pickFan(_ sender: NSMenuItem) {
        model.setFan(sender.tag < 5 ? .level(sender.tag + 1) : .auto)
    }

    @objc private func pickSwing(_ sender: NSMenuItem) { model.setSwing(sender.tag == 1) }

    @objc private func pickQuickTimer(_ sender: NSMenuItem) { model.stopIn(minutes: sender.tag) }

    @objc private func cancelTimer() {
        if model.state?.stopAt != nil { model.setStop(nil) }
        if model.state?.startAt != nil { model.setStart(nil) }
    }

    @objc private func pickPreset(_ sender: NSMenuItem) {
        guard model.presets.indices.contains(sender.tag) else { return }
        model.apply(model.presets[sender.tag])
    }

    @objc private func pickApp(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        tv.launch(id)
    }

    @objc private func pickInput(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        tv.switchInput(id)
    }

    @objc private func toggleLight() { model.setLight(!(model.state?.light ?? false)) }

    @objc private func openTimers() { openWindow(.timers) }
    @objc private func openEnergy() { openWindow(.energy) }
    @objc private func openMain() { openWindow(.energy) }
    @objc private func openSettings() { openWindow(.settings) }
    @objc private func openTVScreen() { openWindow(.tv) }

    /// Clique na miniatura (vista dentro do menu): fecha o menu e depois abre a janela.
    private func openTVScreenFromView() {
        menu.cancelTracking()
        DispatchQueue.main.async { [weak self] in self?.openWindow(.tv) }
    }
    @objc private func quit() { NSApp.terminate(nil) }
}

/// Tira o tamanho intrínseco das NSHostingView do menu: o menu decide a largura, e a vista acompanha.
@MainActor
private protocol NSHostingSizing { func disableIntrinsicSizing() }
extension NSHostingView: NSHostingSizing {
    func disableIntrinsicSizing() { sizingOptions = [] }
}
