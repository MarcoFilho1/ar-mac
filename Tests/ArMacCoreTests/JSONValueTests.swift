import Foundation
import Testing
@testable import ArMacCore

@Test func decodesNestedLGState() throws {
    let v = try JSONDecoder().decode(JSONValue.self, from: #"{"temperature":{"targetTemperature":26,"unit":"C"},"windDirection":{"rotateUpDown":false}}"#.data(using: .utf8)!)
    #expect(v["temperature"]?["targetTemperature"]?.double == 26)
    #expect(v["windDirection"]?["rotateUpDown"]?.bool == false)
}

@Test func mergeCombinesResources() {
    let m = merge([["operation": ["airConOperationMode": .string("POWER_ON")]],
                   ["temperature": ["coolTargetTemperature": .number(23)]],
                   ["temperature": ["unit": .string("C")]]])
    #expect(m == ["operation": ["airConOperationMode": .string("POWER_ON")],
                  "temperature": ["coolTargetTemperature": .number(23), "unit": .string("C")]])
}

@Test func encodesWholeNumbersWithoutDecimals() throws {
    let data = try JSONEncoder().encode(JSONValue.number(23))
    #expect(String(data: data, encoding: .utf8) == "23")
    let half = try JSONEncoder().encode(JSONValue.number(23.5))
    #expect(String(data: half, encoding: .utf8) == "23.5")
}

@Test func mergeLastKeyWins() {
    let m = merge([["t": ["a": .number(1)]], ["t": ["a": .number(2)]]])
    #expect(m == ["t": ["a": .number(2)]])
}

@Test func intIsNilForNonIntegers() {
    #expect(JSONValue.number(23).int == 23)
    #expect(JSONValue.number(23.7).int == nil)
    #expect(JSONValue.number(.nan).int == nil)
}
