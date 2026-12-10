import AppKit
import ArMacCore
import os

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let log = Logger(subsystem: "dev.marcofilho.armac", category: "app")
    private var model: AppModel?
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
        #if DEBUG
        if demo, let folder = env["ARMAC_SNAPSHOT"] {
            WindowSnapshots.run(model: model, folder: URL(fileURLWithPath: folder))
            return
        }
        #endif
        let window = MainWindowController(model: model)
        self.window = window
        let menu = StatusMenu(model: model, openWindow: { [weak window] section in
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
            if model.connection == .invalidToken { window.show(.settings) }
        }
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
