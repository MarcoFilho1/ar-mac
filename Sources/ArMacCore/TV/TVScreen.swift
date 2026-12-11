import CoreGraphics
import Foundation
import ImageIO
import Observation

/// Lugar que mostra a tela da TV.
public enum TVScreenPlace: Hashable, Sendable {
    /// Miniatura na aba TV do menu: 1 imagem por segundo, 640×360.
    case menu
    /// Seção TV da janela: o mais rápido que a TV responder, 1280×720.
    case window
}

/// Laço de captura da tela da TV. Um pedido por vez: o laço é uma tarefa só e nunca é
/// cancelado no meio de uma captura (parar só interrompe a espera entre duas capturas).
@MainActor @Observable
final class TVScreenFeed {
    static let menuSize = (width: 640, height: 360)
    static let windowSize = (width: 1280, height: 720)
    static let menuInterval: Duration = .seconds(1)
    /// Na janela, o mais rápido que a TV responder, mas com um respiro mínimo entre capturas.
    static let windowInterval: Duration = .milliseconds(300)
    /// Falha de conexão (socket caído, sem resposta): espera isto e tenta de novo, sem contar como tela bloqueada.
    static let retryInterval: Duration = .seconds(1)
    nonisolated static let maxBackoff: Duration = .seconds(5)
    /// Falhas seguidas até mostrar "Tela indisponível".
    static let failureLimit = 3

    private(set) var image: Data?
    private(set) var updatedAt: Date?
    private(set) var failures = 0
    var unavailable: Bool { failures >= Self.failureLimit }
    /// O laço está rodando (inclui a captura que termina depois de parar).
    private(set) var isRunning = false

    @ObservationIgnored private(set) var places: Set<TVScreenPlace> = []
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private let startStopwatch: () -> () -> Duration
    /// Captura uma imagem no tamanho pedido (dono: `TVModel`).
    @ObservationIgnored var capture: @MainActor (_ width: Int, _ height: Int) async throws -> Data = { _, _ in
        throw TVError.notConnected
    }
    /// TV pronta e ligada.
    @ObservationIgnored var canRun: @MainActor () -> Bool = { false }
    @ObservationIgnored private var pause: Task<Void, Error>?

    init<C: Clock<Duration>>(clock: C) {
        self.clock = clock
        startStopwatch = {
            let start = clock.now
            return { start.duration(to: clock.now) }
        }
    }

    private var shouldRun: Bool { !places.isEmpty && canRun() }

    /// Espera depois da n-ésima recusa seguida da TV (app que bloqueia a captura): 1, 2, 4 e no máximo 5 s.
    nonisolated static func backoff(failures: Int) -> Duration {
        let seconds = 1 << min(max(failures - 1, 0), 3)
        return min(.seconds(seconds), maxBackoff)
    }

    func watch(_ place: TVScreenPlace, _ on: Bool) {
        let changed = on ? places.insert(place).inserted : places.remove(place) != nil
        guard changed else { return }
        // Lugar novo ou a menos: a espera em curso pode estar errada (a janela não espera).
        pause?.cancel()
        update()
    }

    /// Chamado a cada mudança de lugar ou de estado da TV.
    func update() {
        if !canRun() {
            // TV desligada ou fora de alcance: a imagem antiga engana.
            image = nil
            updatedAt = nil
            failures = 0
        }
        guard shouldRun else {
            pause?.cancel()
            return
        }
        guard !isRunning else { return }
        isRunning = true
        failures = 0
        Task { [weak self] in await self?.run() }
    }

    private func run() async {
        defer { isRunning = false }
        while shouldRun {
            let window = places.contains(.window)
            let size = window ? Self.windowSize : Self.menuSize
            let elapsed = startStopwatch()
            var wait: Duration?
            do {
                let data = try await capture(size.width, size.height)
                if canRun() {
                    image = data
                    updatedAt = Date()
                    failures = 0
                }
                let interval = places.contains(.window) ? Self.windowInterval : Self.menuInterval
                wait = interval - elapsed()
            } catch TVError.command {
                // A TV recusou a captura: conta para "Tela indisponível" e espera cada vez mais.
                failures += 1
                wait = Self.backoff(failures: failures)
            } catch {
                // Conexão caída ou sem resposta: a consulta de 5 s reconecta; não é tela bloqueada.
                wait = Self.retryInterval
            }
            guard shouldRun else { return }
            if let wait, wait > .zero {
                let clock = self.clock
                let sleep = Task { try await clock.sleep(for: wait) }
                pause = sleep
                _ = try? await sleep.value
                if pause == sleep { pause = nil }
            }
        }
    }
}

// MARK: - Teclado

/// O que uma tecla faz na seção TV da janela.
public enum TVKeyAction: Equatable, Sendable {
    case button(TVButton)
    /// Alterna entre pausar e tocar (a TV não diz se está tocando).
    case playPause
    case volume(Int)
}

/// Teclas da seção TV: setas → setas, Enter → OK, Esc e Delete → Voltar, H → Início,
/// espaço → Play/Pausa, +/− → volume.
public enum TVKeyMap {
    public static func action(for key: Character) -> TVKeyAction? {
        switch key {
        case "\u{F700}": return .button(.up)
        case "\u{F701}": return .button(.down)
        case "\u{F702}": return .button(.left)
        case "\u{F703}": return .button(.right)
        case "\r", "\n", "\u{03}": return .button(.enter)
        case "\u{1B}", "\u{7F}", "\u{08}", "\u{F728}": return .button(.back)
        case "h", "H": return .button(.home)
        case " ": return .playPause
        case "+", "=": return .volume(1)
        case "-", "_", "\u{2212}": return .volume(-1)
        default: return nil
        }
    }
}

// MARK: - Imagem do modo demonstração

enum DemoScreenImage {
    /// JPEG gerado na hora: céu em degradê, sol e morros, com uma faixa que anda a cada quadro.
    /// Sem dados pessoais e sem arquivos.
    static func jpeg(width: Int, height: Int, frame: Int) -> Data? {
        let w = max(16, width), h = max(9, height)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let fw = CGFloat(w), fh = CGFloat(h)
        let colors = [CGColor(red: 0.98, green: 0.62, blue: 0.38, alpha: 1),
                      CGColor(red: 0.36, green: 0.42, blue: 0.78, alpha: 1)] as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
            ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: fh), options: [])
        }
        ctx.setFillColor(CGColor(red: 1, green: 0.86, blue: 0.55, alpha: 1))
        let sun = fh * 0.16
        ctx.fillEllipse(in: CGRect(x: fw * 0.68 - sun, y: fh * 0.42 - sun, width: sun * 2, height: sun * 2))
        for (index, shade) in [(0, 0.22), (1, 0.14)] {
            ctx.setFillColor(CGColor(red: shade, green: shade + 0.1, blue: shade + 0.16, alpha: 1))
            ctx.move(to: CGPoint(x: 0, y: 0))
            let base = fh * (index == 0 ? 0.3 : 0.18)
            for step in 0...24 {
                let x = fw * CGFloat(step) / 24
                let y = base + fh * 0.07 * sin(CGFloat(step) * 0.6 + CGFloat(index) * 2)
                ctx.addLine(to: CGPoint(x: x, y: y))
            }
            ctx.addLine(to: CGPoint(x: fw, y: 0))
            ctx.closePath()
            ctx.fillPath()
        }
        // Faixa de progresso, para ver o quadro mudar.
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.85))
        let progress = CGFloat(frame % 60) / 59
        ctx.fill(CGRect(x: fw * 0.08, y: fh * 0.07, width: fw * 0.84 * progress, height: max(2, fh * 0.012)))

        guard let image = ctx.makeImage() else { return nil }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.8] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return out as Data
    }
}
