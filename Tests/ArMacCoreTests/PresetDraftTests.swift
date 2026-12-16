import Foundation
import Testing
@testable import ArMacCore

@Test func chipsDescribeDefaults() {
    #expect(PresetDraft.chips(Preset.defaults[0]) == ["Frio", "25°", "Ventilação nível 1", "Visor apagado", "Desliga em 8 h"])
    #expect(PresetDraft.chips(Preset.defaults[1]) == ["Frio", "16°", "Ventilação nível 5", "Vento circulando"])
    #expect(PresetDraft.chips(Preset.defaults[2]) == ["Frio", "26°", "Ventilação automática"])
    #expect(PresetDraft.chips(Preset.defaults[3]) == ["Força máxima até chegar no alvo", "Alvo 23°", "Depois mantém"])
}

@Test func draftRoundTripsDefaults() {
    for preset in Preset.defaults {
        #expect(PresetDraft(preset).preset == preset)
    }
}

@Test func draftEditsBuildChangesInOrder() {
    var draft = PresetDraft(Preset.defaults[0])
    draft.name = "  Noite  "
    draft.fan = nil
    draft.target = 22.5
    draft.swing = false
    draft.stopAfterMinutes = nil
    let p = draft.preset
    #expect(p.id == Preset.defaults[0].id)
    #expect(p.name == "Noite")
    #expect(p.changes == [.power(true), .mode(.cool), .target(22.5), .swing(false), .light(false)])
    #expect(p.stopAfterMinutes == nil)
    #expect(PresetDraft.chips(p) == ["Frio", "22,5°", "Vento parado", "Visor apagado"])
}

@Test func draftWithoutPowerOnKeepsOtherChanges() {
    let original = Preset(id: UUID(), name: "Desligar", symbol: "power", changes: [.power(false)])
    var draft = PresetDraft(original)
    #expect(draft.powerOn == false)
    draft.light = true
    #expect(draft.preset.changes == [.light(true), .power(false)])
    #expect(PresetDraft.chips(draft.preset) == ["Visor aceso", "Desliga o ar"])
}

@Test func newPresetIsNamelessCoolPreset() {
    let p = PresetDraft.newPreset()
    #expect(p.name.isEmpty)
    #expect(p.changes == [.power(true), .mode(.cool), .target(24)])
    #expect(!Preset.defaults.contains { $0.id == p.id })
}
