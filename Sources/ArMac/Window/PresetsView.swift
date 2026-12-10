import ArMacCore
import SwiftUI

/// Presets (spec §6.2.3): lista com símbolo, nome e etiquetas; editar abre uma folha.
struct PresetsView: View {
    let model: AppModel
    @State private var editing: Preset?
    @State private var isNew = false
    @State private var deleting: Preset?

    var body: some View {
        SectionScroll {
            SectionHeader(title: "Presets", subtitle: "Aparecem no menu da barra. Clique para editar.") {
                Button {
                    isNew = true
                    editing = PresetDraft.newPreset()
                } label: {
                    Label("Novo preset", systemImage: "plus")
                }
                .buttonStyle(.bordered)
            }
            VStack(spacing: 8) {
                ForEach(model.presets) { preset in
                    row(preset)
                }
            }
        }
        .confirmationDialog("Apagar o preset \"\(deleting?.name ?? "")\"?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            presenting: deleting) { preset in
            Button("Apagar", role: .destructive) { model.deletePreset(id: preset.id) }
            Button("Cancelar", role: .cancel) {}
        } message: { _ in
            Text("Ele sai da janela e do menu da barra.")
        }
        .sheet(item: $editing) { preset in
            PresetEditor(preset: preset, isNew: isNew,
                         onSave: { model.savePreset($0) },
                         onDelete: { model.deletePreset(id: preset.id) })
        }
    }

    private func row(_ preset: Preset) -> some View {
        Card {
            HStack(spacing: 12) {
                Image(systemName: preset.symbol)
                    .font(.system(size: 18))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 30)
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 6) {
                        Text(preset.name).font(.system(size: 13, weight: .semibold))
                        if preset.quickCoolTarget != nil {
                            Text("precisa do app aberto")
                                .font(.system(size: 11))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.15), in: Capsule())
                        }
                    }
                    HStack(spacing: 5) {
                        ForEach(PresetDraft.chips(preset), id: \.self) { chip in
                            Text(chip)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 7).padding(.vertical, 2)
                                .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 5, style: .continuous))
                        }
                    }
                }
                Spacer(minLength: 8)
                Button("Editar") { edit(preset) }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { edit(preset) }
        .contextMenu {
            Button("Editar…") { edit(preset) }
            Button("Apagar…", role: .destructive) { deleting = preset }
        }
    }

    private func edit(_ preset: Preset) {
        isNew = false
        editing = preset
    }
}
