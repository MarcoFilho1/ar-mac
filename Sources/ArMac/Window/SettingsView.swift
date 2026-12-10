import ArMacCore
import ServiceManagement
import SwiftUI

/// Ajustes (spec §6.2.4): conta LG, conta de luz e app.
struct SettingsView: View {
    let model: AppModel
    @State private var tariffText = ""
    /// O usuário já mexeu no campo: só então valida e grava.
    @State private var tariffEdited = false
    @State private var changingToken = false
    @State private var newToken = ""
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?

    private var tariffValid: Bool { AppSettings.parseTariff(tariffText) != nil }
    /// Campo vazio é permitido: apaga a tarifa.
    private var tariffEmpty: Bool { tariffText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var showTariffError: Bool { tariffEdited && !tariffValid && !tariffEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SectionHeader(title: "Ajustes", subtitle: "Conta LG, conta de luz e o jeito do app.")
                .padding(.horizontal, 28)
                .padding(.top, 4)
            Form {
                accountSection
                tariffSection
                appSection
            }
            .formStyle(.grouped)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 8)
            .padding(.top, -20)
        }
        .onAppear { tariffText = Self.tariffString(model.settings.tariff) }
    }

    // MARK: - Conta LG

    private var accountSection: some View {
        Section("Conta LG") {
            LabeledContent("Token pessoal") {
                HStack(spacing: 8) {
                    Label("Guardado no Keychain", systemImage: "lock.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.accentColor)
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.15), in: Capsule())
                    if !changingToken {
                        Button("Trocar…") { changingToken = true }
                    }
                }
            }
            if let tokenStatus {
                Text(tokenStatus.text)
                    .font(.system(size: 11))
                    .foregroundStyle(tokenStatus.isError ? Color.red : Color.secondary)
            }
            if changingToken {
                LabeledContent("Novo token") {
                    HStack(spacing: 8) {
                        SecureField("Novo token", text: $newToken, prompt: Text("Cole o token da LG"))
                            .labelsHidden()
                            .frame(width: 220)
                        Button("Cancelar") {
                            newToken = ""
                            changingToken = false
                        }
                        Button("Salvar") {
                            let token = newToken
                            newToken = ""
                            changingToken = false
                            Task { await model.saveToken(token) }
                        }
                        .keyboardShortcut(.defaultAction)
                        .disabled(newToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
            LabeledContent("Aparelho") {
                Text(deviceText).foregroundStyle(.secondary)
            }
        }
    }

    /// Resultado da última troca de token: "Conferindo…" ou o erro (o token antigo continua).
    private var tokenStatus: (text: String, isError: Bool)? {
        switch model.tokenAttempt {
        case .idle: return nil
        case .checking: return ("Conferindo o token com a LG…", false)
        case .rejected: return ((model.tokenAttempt.message ?? "") + " O token anterior continua guardado.", true)
        case .keychainFailed: return (model.tokenAttempt.message ?? "", true)
        }
    }

    /// "Sala de teste (RAC_0B0001_WW)".
    private var deviceText: String {
        let alias = model.deviceAlias.isEmpty ? "—" : model.deviceAlias
        return model.deviceModel.isEmpty ? alias : "\(alias) (\(model.deviceModel))"
    }

    // MARK: - Conta de luz

    private var tariffSection: some View {
        Section {
            LabeledContent("Tarifa por kWh (com impostos)") {
                HStack(spacing: 6) {
                    Text("R$").foregroundStyle(.secondary)
                    TextField("Tarifa", text: Binding(get: { tariffText }, set: { text in
                        // Só a digitação grava; preencher o campo ao abrir não.
                        tariffText = text
                        tariffEdited = true
                        if tariffValid || tariffEmpty { model.setTariff(text: text) }
                    }), prompt: Text("0,95"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .multilineTextAlignment(.trailing)
                        .frame(width: 80)
                }
            }
        } header: {
            Text("Conta de luz")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if showTariffError {
                    Text("Tarifa inválida. Use um número maior que zero, como 0,95.")
                        .foregroundStyle(.red)
                }
                Text("Pegue na sua conta: valor total ÷ kWh consumidos.")
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 11))
        }
    }

    // MARK: - App

    private var appSection: some View {
        Section {
            Toggle("Abrir com o Mac", isOn: $launchAtLogin)
                .onChange(of: launchAtLogin) { setLaunchAtLogin(launchAtLogin) }
            Toggle("Mostrar temperatura ao lado do ícone", isOn: Binding(
                get: { model.settings.showTempInMenuBar },
                set: { model.setShowTempInMenuBar($0) }))
            LabeledContent("Atalho para abrir o menu") {
                Text("⌥⌘A").foregroundStyle(.secondary)
            }
        } header: {
            Text("App")
        } footer: {
            if let launchError {
                Text(launchError).font(.system(size: 11)).foregroundStyle(.red)
            }
        }
    }

    private func setLaunchAtLogin(_ on: Bool) {
        let service = SMAppService.mainApp
        guard on != (service.status == .enabled) else { return }
        do {
            if on { try service.register() } else { try service.unregister() }
            launchError = nil
            model.setLaunchAtLogin(on)
        } catch {
            launchError = "O macOS não deixou mudar. Veja Ajustes do Sistema › Geral › Itens de início."
            launchAtLogin = service.status == .enabled
        }
    }

    /// "0,95" para o campo.
    private static func tariffString(_ tariff: Decimal?) -> String {
        guard let tariff else { return "" }
        let f = NumberFormatter()
        f.locale = Locale(identifier: "pt_BR")
        f.numberStyle = .decimal
        f.minimumFractionDigits = 2
        f.maximumFractionDigits = 4
        return f.string(from: NSDecimalNumber(decimal: tariff)) ?? ""
    }
}
