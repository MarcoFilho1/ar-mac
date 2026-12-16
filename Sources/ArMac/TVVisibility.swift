import ArMacCore

/// Junta a aba TV do menu aberta e a janela aberta numa só visibilidade do `TVModel`
/// (consulta a cada 5 s com um dos dois aberto; fecha o socket 60 s depois de fechar os dois).
/// Também liga a captura da tela: com a aba TV do menu aberta ou a seção TV da janela visível.
@MainActor
final class TVVisibility {
    let tv: TVModel

    /// Menu aberto na aba TV (consulta e miniatura da tela).
    var menu = false {
        didSet {
            update()
            tv.watchScreen(.menu, menu)
        }
    }
    var window = false { didSet { update() } }
    /// Seção TV visível na janela (captura rápida da tela).
    var windowScreen = false { didSet { tv.watchScreen(.window, windowScreen) } }

    init(tv: TVModel) { self.tv = tv }

    private func update() { tv.visibility(menu || window) }
}
