import AppKit
import ArMacCore
import os

private extension NSMenu {
    func addItem(submenu: NSMenu, title: String) {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        addItem(item)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let log = Logger(subsystem: "dev.marcofilho.armac", category: "app")
    private var model: AppModel?
    private var tvVisibility: TVVisibility?
    private var statusMenu: StatusMenu?
    private var hotKey: HotKey?
    private var window: MainWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { setUp() }
    }

    @MainActor
    private func setUp() {
        let env = ProcessInfo.processInfo.environment
        let demo = env["ARMAC_DEMO"] == "1"
        let model = demo ? AppModel.demo() : Self.makeModel()
        self.model = model
        let tv = demo ? TVModel.demo() : TVModel(settings: SettingsStore(), keyStore: TVKeyStore(),
                                                 clock: ContinuousClock())
        #if DEBUG
        if demo, let folder = env["ARMAC_SNAPSHOT"] {
            WindowSnapshots.run(model: model, tv: tv, folder: URL(fileURLWithPath: folder))
            return
        }
        #endif
        NSApp.mainMenu = Self.makeMainMenu()
        let tvVisibility = TVVisibility(tv: tv)
        self.tvVisibility = tvVisibility
        let window = MainWindowController(model: model, tvVisibility: tvVisibility)
        self.window = window
        // No modo demonstração, a aba escolhida fica na suíte da demonstração.
        let tabs = MenuTabState(defaults: demo ? UserDefaults(suiteName: "dev.marcofilho.armac.demo") ?? .standard
                                              : .standard)
        let menu = StatusMenu(model: model, tvVisibility: tvVisibility, tabs: tabs,
                              openWindow: { [weak window] section in
            window?.show(section)
        })
        statusMenu = menu
        hotKey = HotKey { [weak menu] in
            MainActor.assumeIsolated { menu?.open() }
        }
        if hotKey == nil { log.error("atalho ⌥⌘A já usado por outro app") }
        Task {
            await model.start()
            // Primeira abertura sem token (ou token recusado): a janela pede o token.
            if model.needsToken { window.show(.settings) }
        }
    }

    /// Saindo durante o resfriamento rápido: devolve o alvo e a ventilação de antes (até 2 s).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            guard let model, model.quickCool != nil else { return .terminateNow }
            Task { @MainActor in
                await model.finishQuickCoolBeforeQuit()
                NSApp.reply(toApplicationShouldTerminate: true)
            }
            return .terminateLater
        }
    }

    /// Menu principal mínimo. O app não tem Dock nem barra de menus (LSUIElement), mas os
    /// atalhos de edição (⌘V para colar o token, ⌘C, ⌘X, ⌘A, ⌘Z) e o ⌘W só funcionam com ele.
    @MainActor
    private static func makeMainMenu() -> NSMenu {
        let main = NSMenu()

        let app = NSMenu(title: "ar-mac")
        app.addItem(withTitle: "Sair do ar-mac", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenu: app, title: "ar-mac")

        let edit = NSMenu(title: "Editar")
        edit.addItem(withTitle: "Desfazer", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Refazer", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Recortar", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Colar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Selecionar tudo", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenu: edit, title: "Editar")

        let window = NSMenu(title: "Janela")
        window.addItem(withTitle: "Fechar", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(submenu: window, title: "Janela")
        return main
    }

    @MainActor
    private static func makeModel() -> AppModel {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ar-mac")
        return AppModel(api: nil, clock: ContinuousClock(), now: Date.init,
                        tokenStore: TokenStore(),
                        settingsStore: SettingsStore(),
                        presetStore: PresetStore(fileURL: support.appendingPathComponent("presets.json")))
    }
}
