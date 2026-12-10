#if DEBUG
import AppKit
import ArMacCore
import SwiftUI

/// Só no build de depuração: `ARMAC_DEMO=1 ARMAC_SNAPSHOT=<pasta>` grava cada seção da janela
/// em PNG (860×600, claro e escuro) e sai. Captura a janela real fora da tela: o `ImageRenderer`
/// não desenha `NavigationSplitView` nem os controles do AppKit (mostra um aviso no lugar).
@MainActor
enum WindowSnapshots {
    static func run(model: AppModel, folder: URL) {
        Task {
            await model.start()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let pages: [(String, AnyView)] = WindowSection.ordered.map { section in
                let nav = WindowNavigation()
                nav.section = section
                return (section.rawValue, AnyView(MainWindowView(model: model, navigation: nav)))
            } + [("onboarding", AnyView(TokenOnboardingView(model: model)
                .frame(width: MainWindowController.size.width, height: MainWindowController.size.height))),
                ("editor-preset", AnyView(PresetEditor(preset: model.presets[0], isNew: false,
                                                       onSave: { _ in }, onDelete: {})
                    .frame(width: MainWindowController.size.width, height: MainWindowController.size.height)))]
            let rejected = await rejectedModel()
            let swapRejected = await rejectedSwapModel()
            let bannerNav = WindowNavigation()
            bannerNav.section = .energy
            let swapNav = WindowNavigation()
            swapNav.section = .settings
            let allPages = pages + [("onboarding-recusado", AnyView(TokenOnboardingView(model: rejected)
                .frame(width: MainWindowController.size.width, height: MainWindowController.size.height))),
                ("aviso", AnyView(MainWindowView(model: model, navigation: bannerNav))),
                ("ajustes-token-recusado", AnyView(MainWindowView(model: swapRejected, navigation: swapNav)))]
            for (name, view) in allPages {
                for (suffix, appearance) in [("claro", NSAppearance.Name.aqua), ("escuro", .darkAqua)] {
                    let url = folder.appendingPathComponent("\(name)-\(suffix).png")
                    // O aviso some em 3 s: dispara de novo antes de cada captura.
                    if name == "aviso" { model.setTariff(text: "abc") }
                    await render(view, appearance: appearance, to: url)
                    print(url.path)
                }
            }
            exit(0)
        }
    }

    /// Modelo cuja LG recusa qualquer token: mostra o erro da tela do token.
    private static func rejectedModel() async -> AppModel {
        let suite = "dev.marcofilho.armac.snapshot"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ar-mac-snapshot")
        let model = AppModel(api: RejectingThinQ(), clock: ContinuousClock(), now: Date.init,
                             tokenStore: TokenStore(backend: ScratchKeychain()),
                             settingsStore: SettingsStore(defaults: UserDefaults(suiteName: suite) ?? .standard),
                             presetStore: PresetStore(fileURL: dir.appendingPathComponent("presets.json")))
        await model.saveToken("token-de-exemplo")
        return model
    }

    /// Modelo conectado (demo) em que a troca de token foi recusada: Ajustes mostra o erro.
    private static func rejectedSwapModel() async -> AppModel {
        let suite = "dev.marcofilho.armac.snapshot-swap"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ar-mac-snapshot-swap")
        let keychain = ScratchKeychain()
        try? keychain.write(service: "dev.marcofilho.armac.token", value: "token-bom")
        let model = AppModel(api: nil, clock: ContinuousClock(), now: Date.init,
                             tokenStore: TokenStore(backend: keychain),
                             settingsStore: SettingsStore(defaults: UserDefaults(suiteName: suite) ?? .standard),
                             presetStore: PresetStore(fileURL: dir.appendingPathComponent("presets.json")),
                             makeClient: { token, _ in token == "token-bom" ? DemoThinQ() as ThinQAPI : RejectingThinQ() })
        await model.start()
        await model.saveToken("token-colado-errado")
        return model
    }

    private struct RejectingThinQ: ThinQAPI {
        private var error: ThinQError { .api(code: "1103", message: "INVALID_TOKEN") }
        func devices() async throws -> JSONValue { throw error }
        func profile(_ id: String) async throws -> JSONValue { throw error }
        func state(_ id: String) async throws -> JSONValue { throw error }
        func control(_ id: String, _ payload: ControlPayload) async throws { throw error }
        func energyProfile(_ id: String) async throws -> JSONValue { throw error }
        func energyUsage(_ id: String, period: EnergyPeriod, start: String, end: String) async throws -> JSONValue {
            throw error
        }
    }

    /// Não toca no Keychain real.
    private final class ScratchKeychain: KeychainBackend, @unchecked Sendable {
        private var items: [String: String] = [:]
        func read(service: String) -> String? { items[service] }
        func write(service: String, value: String) throws { items[service] = value }
    }

    /// Abre a janela fora da área visível e captura só ela com `screencapture -l` (sem sombra).
    private static func render(_ view: AnyView, appearance: NSAppearance.Name, to url: URL) async {
        let size = MainWindowController.size
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -6000, y: -6000), size: size),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: appearance)
        window.contentViewController = NSHostingController(rootView: view)
        window.setContentSize(size)
        window.setFrameOrigin(NSPoint(x: -6000, y: -6000))
        window.orderFrontRegardless()
        try? await Task.sleep(for: .milliseconds(1200))
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l\(window.windowNumber)", url.path]
        try? capture.run()
        capture.waitUntilExit()
        window.orderOut(nil)
    }
}
#endif
