import ArMacCore
import SwiftUI

/// Folha de edição de um preset (spec §6.2.3; "Desligar depois de" no lugar do timer de sono — R11).
struct PresetEditor: View {
    let isNew: Bool
    let onSave: (Preset) -> Void
    let onDelete: () -> Void
    @State private var draft: PresetDraft
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    init(preset: Preset, isNew: Bool, onSave: @escaping (Preset) -> Void, onDelete: @escaping () -> Void) {
        self.isNew = isNew
        self.onSave = onSave
        self.onDelete = onDelete
        _draft = State(initialValue: PresetDraft(preset))
    }

    private var canSave: Bool { !draft.name.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            Text(isNew ? "Novo preset" : "Editar preset")
                .font(.system(size: 15, weight: .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 20)
                .padding(.top, 18)
            Form {
                Section {
                    TextField("Nome", text: $draft.name, prompt: Text("Ex.: Leitura"))
                    Picker("Símbolo", selection: $draft.symbol) {
                        ForEach(symbolChoices, id: \.self) { name in
                            Label(name, systemImage: name).labelStyle(.iconOnly).tag(name)
                        }
                    }
                }
                if draft.quickCoolTarget != nil {
                    quickCoolSection
                } else {
                    changesSection
                }
            }
            .formStyle(.grouped)

            Divider()
            HStack {
                if !isNew {
                    Button("Apagar preset", role: .destructive) { confirmDelete = true }
                        .foregroundStyle(.red)
                        .confirmationDialog("Apagar o preset \"\(draft.name)\"?", isPresented: $confirmDelete) {
                            Button("Apagar", role: .destructive) {
                                onDelete()
                                dismiss()
                            }
                            Button("Cancelar", role: .cancel) {}
                        } message: {
                            Text("Ele sai da janela e do menu da barra.")
                        }
                }
                Spacer()
                Button("Cancelar") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Salvar") {
                    onSave(draft.preset)
                    dismiss()
                }
                // Botão padrão nativo (⏎): azul com a janela em foco. `.borderedProminent` não aparece
                // em janela inativa no modo claro (macOS 26).
                .keyboardShortcut(.defaultAction)
                .disabled(!canSave)
            }
            .padding(16)
        }
        .frame(width: 440, height: draft.quickCoolTarget != nil ? 380 : 600)
    }

    /// Os símbolos oferecidos, com o atual na lista mesmo se for de fora.
    private var symbolChoices: [String] {
        PresetDraft.symbols.contains(draft.symbol) ? PresetDraft.symbols : [draft.symbol] + PresetDraft.symbols
    }

    private var changesSection: some View {
        Section {
            Toggle("Ligar o ar", isOn: $draft.powerOn)
            Picker("Modo", selection: $draft.mode) {
                Text("Não muda").tag(ACMode?.none)
                ForEach(ACMode.allCases, id: \.self) { Text(MenuText.modeTitle($0)).tag(Optional($0)) }
            }
            Picker("Temperatura", selection: $draft.target) {
                Text("Não muda").tag(Double?.none)
                ForEach(temperatures, id: \.self) { Text(MenuText.temperature($0)).tag(Optional($0)) }
            }
            Picker("Ventilação", selection: $draft.fan) {
                Text("Não muda").tag(FanSetting?.none)
                ForEach(fanChoices, id: \.self) { Text($0.title).tag(Optional($0)) }
            }
            Picker("Vento", selection: $draft.swing) {
                Text("Não muda").tag(Bool?.none)
                Text("Circulando").tag(Bool?.some(true))
                Text("Parado").tag(Bool?.some(false))
            }
            Picker("Visor", selection: $draft.light) {
                Text("Não muda").tag(Bool?.none)
                Text("Aceso").tag(Bool?.some(true))
                Text("Apagado").tag(Bool?.some(false))
            }
            Picker("Desligar depois de", selection: $draft.stopAfterMinutes) {
                Text("Não desliga").tag(Int?.none)
                ForEach(PresetDraft.stopOptions, id: \.self) { Text(TimerPlanner.optionTitle($0)).tag(Optional($0)) }
            }
        } header: {
            Text("Ao aplicar")
        } footer: {
            Text("\"Não muda\" deixa o ajuste como estiver no ar.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private var quickCoolSection: some View {
        Section {
            LabeledContent("Alvo") {
                HStack(spacing: 8) {
                    Text(MenuText.temperature(draft.quickCoolTarget ?? 23)).monospacedDigit()
                    Stepper("Alvo", value: Binding(get: { draft.quickCoolTarget ?? 23 },
                                                   set: { draft.quickCoolTarget = $0 }),
                            in: 16...30, step: 0.5)
                        .labelsHidden()
                }
            }
        } header: {
            Text("Resfriamento rápido")
        } footer: {
            Text("Força máxima até o quarto chegar no alvo, depois mantém. Precisa do app aberto.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    /// 16° a 30°, passo 0,5.
    private var temperatures: [Double] { stride(from: 16.0, through: 30.0, by: 0.5).map { $0 } }

    private var fanChoices: [FanSetting] { (1...5).map(FanSetting.level) + [.auto] }
}
