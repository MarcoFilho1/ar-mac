import ArMacCore

/// Junta a aba TV do menu aberta e a janela aberta numa só visibilidade do `TVModel`
/// (consulta a cada 5 s com um dos dois aberto; fecha o socket 60 s depois de fechar os dois).
@MainActor
final class TVVisibility {
    let tv: TVModel

    var menu = false { didSet { update() } }
    var window = false { didSet { update() } }

    init(tv: TVModel) { self.tv = tv }

    private func update() { tv.visibility(menu || window) }
}
