import ArMacCore
import SwiftUI

/// Primeira abertura (ou token recusado): pede o token pessoal da LG.
struct TokenOnboardingView: View {
    let model: AppModel
    @State private var token = ""
    /// O estado da tentativa fica no modelo: a janela pode recriar esta view no meio da conexão.
    private var connecting: Bool { model.tokenAttempt == .checking }
    private var errorText: String? { model.tokenAttempt.message }

    private var canConnect: Bool { !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !connecting }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            DeviceIcon(size: 64).padding(.bottom, 18)
            Text("Conecte o seu ar LG").font(.system(size: 22, weight: .bold))
            Text("O app fala com a LG usando um token pessoal. Ele fica guardado no Keychain do Mac.")
                .font(.system(size: 13)).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
                .padding(.top, 6)

            Card {
                VStack(alignment: .leading, spacing: 10) {
                    step(1, Text("Abra [connect-pat.lgthinq.com](https://connect-pat.lgthinq.com) e entre com a conta LG."))
                    step(2, Text("Crie um token com acesso aos aparelhos."))
                    step(3, Text("Cole o token aqui e clique em Conectar."))
                    SecureField("Token pessoal", text: $token, prompt: Text("Token pessoal da LG"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                        .onSubmit(connect)
                        .padding(.top, 4)
                    HStack(spacing: 10) {
                        Spacer()
                        if connecting { ProgressView().controlSize(.small) }
                        Button("Conectar", action: connect)
                            .controlSize(.large)
                            .keyboardShortcut(.defaultAction)
                            .disabled(!canConnect)
                    }
                    .padding(.top, 2)
                    if let errorText {
                        Label(errorText, systemImage: "xmark.octagon.fill")
                            .font(.system(size: 12))
                            .foregroundStyle(.red)
                    }
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: 440)
            .padding(.top, 22)
            Spacer(minLength: 0)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func step(_ n: Int, _ text: Text) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text("\(n)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Color.accentColor, in: Circle())
            text.font(.system(size: 13))
        }
    }

    private func connect() {
        guard canConnect else { return }
        let value = token
        Task {
            if await model.saveToken(value) == .idle { token = "" }
        }
    }
}
