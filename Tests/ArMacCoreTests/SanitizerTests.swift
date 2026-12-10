import Foundation
import Testing
@testable import ArMacCore

@Test func sanitizerReplacesIdentifiers() {
    let input: JSONValue = .object([
        "deviceId": .string("abc-real-123"),
        "deviceInfo": .object([
            "alias": .string("Ar do quarto"),
            "serialNo": .string("808KWXYZ"),
            "modelName": .string("ACP_SAMPLE_MODEL"),
            "groupId": .string("grp-777"),
            "reportable": .bool(true),
        ]),
        "extraId": .string("zzz"),
        "temperature": .object(["currentTemperature": .number(27), "targetTemperature": .number(24)]),
        "energy": .object(["usedWh": .number(1234)]),
    ])
    let out = Sanitizer.clean(input, session: Sanitizer.Session())
    let d = out
    #expect(d["deviceId"]?.string == "DEVICE-1")
    #expect(d["deviceInfo"]?["alias"]?.string == "Ar-condicionado")
    #expect(d["deviceInfo"]?["serialNo"]?.string == "SERIAL-1")
    #expect(d["deviceInfo"]?["modelName"]?.string == "ACP_SAMPLE_MODEL")
    #expect(d["deviceInfo"]?["groupId"]?.string == "GROUP-1")
    #expect(d["deviceInfo"]?["reportable"]?.bool == true)
    #expect(d["extraId"]?.string == "ID-1")
    #expect(d["temperature"]?["currentTemperature"]?.double == 27)
    #expect(d["energy"]?["usedWh"]?.double == 1234)
}

@Test func sanitizerKeepsMappingStable() {
    let session = Sanitizer.Session()
    let a = Sanitizer.clean(.object(["deviceId": .string("X")]), session: session)
    let b = Sanitizer.clean(.object(["deviceId": .string("Y")]), session: session)
    let c = Sanitizer.clean(.object(["deviceId": .string("X")]), session: session)
    #expect(a["deviceId"]?.string == "DEVICE-1")
    #expect(b["deviceId"]?.string == "DEVICE-2")
    #expect(c["deviceId"]?.string == "DEVICE-1")
}
