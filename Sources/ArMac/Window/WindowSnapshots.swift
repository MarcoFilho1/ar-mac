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
            for (name, view) in pages {
                for (suffix, appearance) in [("claro", NSAppearance.Name.aqua), ("escuro", .darkAqua)] {
                    let url = folder.appendingPathComponent("\(name)-\(suffix).png")
                    await render(view, appearance: appearance, to: url)
                    print(url.path)
                }
            }
            exit(0)
        }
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
