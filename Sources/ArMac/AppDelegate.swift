import AppKit
import ArMacCore
import os

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let log = Logger(subsystem: "dev.marcofilho.armac", category: "app")
    private var model: AppModel?
    private var statusMenu: StatusMenu?
    private var hotKey: HotKey?

    func applicationDidFinishLaunching(_ notification: Notification) {
        MainActor.assumeIsolated { setUp() }
    }

    @MainActor
    private func setUp() {
        let model = ProcessInfo.processInfo.environment["ARMAC_DEMO"] == "1" ? AppModel.demo() : Self.makeModel()
        self.model = model
        let menu = StatusMenu(model: model, openWindow: { [weak self] section in
            // A janela chega na Task 11; por enquanto só registra o pedido.
            self?.log.info("abrir janela: \(section.rawValue, privacy: .public)")
        })
        statusMenu = menu
        hotKey = HotKey { [weak menu] in
            MainActor.assumeIsolated { menu?.open() }
        }
        if hotKey == nil { log.error("atalho ⌥⌘A já usado por outro app") }
        Task { await model.start() }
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
