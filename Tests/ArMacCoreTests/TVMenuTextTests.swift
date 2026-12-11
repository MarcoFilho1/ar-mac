import Foundation
import Testing
@testable import ArMacCore

@Test func tvStatusLineByStatus() {
    #expect(MenuText.tvStatus(.notSetUp, isWaking: false, isOn: nil) == "TV não pareada")
    #expect(MenuText.tvStatus(.connecting, isWaking: false, isOn: nil) == "Conectando à TV…")
    #expect(MenuText.tvStatus(.pairing, isWaking: false, isOn: nil) == "Aceite o aviso na TV…")
    #expect(MenuText.tvStatus(.ready, isWaking: false, isOn: true) == "TV conectada")
    #expect(MenuText.tvStatus(.ready, isWaking: false, isOn: false) == "TV desligada")
    #expect(MenuText.tvStatus(.unreachable, isWaking: false, isOn: nil) == "TV fora de alcance")
    #expect(MenuText.tvStatus(.keyRejected, isWaking: false, isOn: nil) == "A TV esqueceu o Mac. Pareie de novo.")
    #expect(MenuText.tvStatus(.unreachable, isWaking: true, isOn: nil) == "Ligando a TV…")
}

@Test func tvStatusDot() {
    #expect(MenuText.tvDot(.ready, isWaking: false) == .ok)
    #expect(MenuText.tvDot(.connecting, isWaking: false) == .busy)
    #expect(MenuText.tvDot(.pairing, isWaking: false) == .busy)
    #expect(MenuText.tvDot(.unreachable, isWaking: true) == .busy)
    #expect(MenuText.tvDot(.unreachable, isWaking: false) == .problem)
    #expect(MenuText.tvDot(.keyRejected, isWaking: false) == .problem)
    #expect(MenuText.tvDot(.notSetUp, isWaking: false) == .idle)
}

@Test func tvPromptRow() {
    #expect(MenuText.tvPrompt(.notSetUp) == "Parear com a TV…")
    #expect(MenuText.tvPrompt(.keyRejected) == "Parear com a TV…")
    #expect(MenuText.tvPrompt(.pairing) == "Aceite o aviso na TV…")
    #expect(MenuText.tvPrompt(.unreachable) == "TV fora de alcance")
    #expect(MenuText.tvPrompt(.ready) == nil)
    #expect(MenuText.tvPrompt(.connecting) == nil)
}

@Test func tvVolumeText() {
    #expect(MenuText.tvVolume(19) == "19")
    #expect(MenuText.tvVolume(nil) == "—")
}

@Test func menuTabFromStoredValue() {
    #expect(MenuTab(stored: nil) == .ac)
    #expect(MenuTab(stored: "tv") == .tv)
    #expect(MenuTab(stored: "ar") == .ac)
    #expect(MenuTab(stored: "outra") == .ac)
    #expect(MenuTab.tv.rawValue == "tv")
    #expect(MenuTab.defaultsKey == "menuTab")
}

@Test func tvHostParsing() {
    #expect(TVModel.parseHost(" 192.0.2.10 ") == "192.0.2.10")
    #expect(TVModel.parseHost("tv-sala.local") == "tv-sala.local")
    #expect(TVModel.parseHost("") == nil)
    #expect(TVModel.parseHost("   ") == nil)
    #expect(TVModel.parseHost("192.0.2 .10") == nil)
    #expect(TVModel.parseHost("http://192.0.2.10") == nil)
    #expect(TVModel.parseHost("nãoéip") == nil)
    #expect(TVModel.parseHost("192.0.2.10:3001") == nil)
}
