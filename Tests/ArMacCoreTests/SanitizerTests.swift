import Foundation
import Testing
@testable import ArMacCore

@Test func sanitizerReplacesIdentifiers() {
    let input: JSONValue = .object([
        "deviceId": .string("abc-real-123"),
        "deviceInfo": .object([
            "alias": .string("Sala de teste"),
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

@Test func sanitizerCatchesLowercaseIdsAndNumbers() {
    let input: JSONValue = .object([
        "userid": .string("u-real"),
        "userNo": .string("12345"),
        "ID": .number(42),
        "deviceIds": .array([.string("abc-real"), .string("def-real")]),
        "memberIds": .array([.string("m-1")]),
        "modelName": .string("RAC_TEST"),
    ])
    let d = Sanitizer.clean(input, session: Sanitizer.Session())
    #expect(d["userid"]?.string?.hasPrefix("ID-") == true)
    #expect(d["userNo"]?.string?.hasPrefix("ID-") == true)
    #expect(d["ID"]?.string?.hasPrefix("ID-") == true)
    #expect(d["deviceIds"] == .array([.string("DEVICE-1"), .string("DEVICE-2")]))
    guard case .array(let members)? = d["memberIds"] else { Issue.record("memberIds sumiu"); return }
    #expect(members.first?.string?.hasPrefix("ID-") == true)
    #expect(d["modelName"]?.string == "RAC_TEST")
    for key in ["userid", "userNo", "ID"] {
        #expect(d[key]?.string != input[key]?.string)
    }
}
