import Foundation
import Testing
@testable import ArMacCore

private func fixture(_ name: String) throws -> JSONValue {
    let url = Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!
    return try JSONDecoder().decode(JSONValue.self, from: Data(contentsOf: url))
}

private func transient(_ code: String = "2208") -> Result<Void, ThinQError> {
    .failure(.api(code: code, message: "x"))
}

private func makeController(_ fake: FakeThinQ, _ recorder: SleepRecorder = SleepRecorder()) -> ACController {
    ACController(api: fake, deviceID: "dev1", sleep: { recorder.record($0) })
}

@Suite struct ACControllerTests {
    @Test func appliesPresetInOneCommand() async throws {
        let fake = FakeThinQ()
        let controller = makeController(fake)
        try await controller.apply([.power(true), .mode(.cool), .target(23), .fan(.auto)])
        #expect(fake.controls.count == 1)
        let expected = merge(controlPayloads(for: [.power(true), .mode(.cool), .target(23), .fan(.auto)], currentMode: nil))
        #expect(fake.controls[0] == expected)
    }

    @Test func retriesTransientErrors() async throws {
        let fake = FakeThinQ(controlResults: [transient("2208"), transient("2209"), .success(())])
        let recorder = SleepRecorder()
        let controller = makeController(fake, recorder)
        try await controller.apply([.power(true)])
        #expect(fake.controls.count == 3)
        #expect(recorder.values == [1.5, 3.0])
    }

    @Test func givesUpAfterTwoRetries() async throws {
        let fake = FakeThinQ(controlResults: [transient(), transient(), transient()])
        let recorder = SleepRecorder()
        let controller = makeController(fake, recorder)
        await #expect(throws: ThinQError.api(code: "2208", message: "x")) {
            try await controller.apply([.power(true)])
        }
        #expect(fake.controls.count == 3)
        #expect(recorder.values == [1.5, 3.0])
    }

    @Test func transientExhaustedOnBatchDoesNotSplit() async throws {
        let fake = FakeThinQ(controlResults: [transient(), transient(), transient()])
        let controller = makeController(fake)
        await #expect(throws: ThinQError.api(code: "2208", message: "x")) {
            try await controller.apply([.power(true), .mode(.cool), .target(23)])
        }
        #expect(fake.controls.count == 3)
    }

    @Test func modeChangedByApplyIsUsedByNextApply() async throws {
        let fake = FakeThinQ()
        fake.stateValue = try fixture("state") // modo COOL
        let controller = makeController(fake)
        _ = try await controller.refresh()
        try await controller.apply([.mode(.dry)])
        try await controller.apply([.target(24)])
        #expect(fake.controls[1] == merge(controlPayloads(for: [.target(24)], currentMode: .dry)))
        #expect(fake.controls[1]["temperature"]?["targetTemperature"] == .number(24))
    }

    @Test func splitsWhenCombinedRefused() async throws {
        let fake = FakeThinQ(controlResults: [.failure(.api(code: "2201", message: "x"))])
        let controller = makeController(fake)
        let changes: [ACChange] = [.power(true), .mode(.cool), .target(23)]
        try await controller.apply(changes)
        let parts = controlPayloads(for: changes, currentMode: nil)
        #expect(fake.controls.count == 4)
        #expect(fake.controls[0] == merge(parts))
        #expect(Array(fake.controls.dropFirst()) == parts)
    }

    @Test func stopsWhenSplitPartFails() async throws {
        let fake = FakeThinQ(controlResults: [
            .failure(.api(code: "2201", message: "x")), .success(()), .failure(.api(code: "2202", message: "y")),
        ])
        let controller = makeController(fake)
        await #expect(throws: ThinQError.api(code: "2202", message: "y")) {
            try await controller.apply([.power(true), .mode(.cool), .target(23)])
        }
        #expect(fake.controls.count == 3)
    }

    @Test func singlePartDoesNotSplit() async throws {
        let fake = FakeThinQ(controlResults: [.failure(.api(code: "2201", message: "x"))])
        let controller = makeController(fake)
        await #expect(throws: ThinQError.api(code: "2201", message: "x")) {
            try await controller.apply([.power(true)])
        }
        #expect(fake.controls.count == 1)
    }

    @Test func commandsAreSerialized() async throws {
        let fake = FakeThinQ()
        fake.holdFirstControl()
        let controller = makeController(fake)
        let first = Task { try await controller.apply([.power(true)]) }
        while fake.controls.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        let second = Task { try await controller.apply([.power(false)]) }
        try await Task.sleep(for: .milliseconds(100))
        #expect(fake.controls.count == 1)
        fake.releaseControl()
        try await first.value
        try await second.value
        #expect(fake.events == ["start1", "end1", "start2", "end2"])
    }

    @Test func refreshParsesState() async throws {
        let fake = FakeThinQ()
        fake.stateValue = try fixture("state")
        let controller = makeController(fake)
        let state = try await controller.refresh()
        #expect(state == ACState(state: fake.stateValue))
    }

    @Test func applyUsesModeFromLastRefresh() async throws {
        let fake = FakeThinQ()
        fake.stateValue = try fixture("state")
        let controller = makeController(fake)
        let state = try await controller.refresh()
        try await controller.apply([.target(24)])
        #expect(fake.controls == [merge(controlPayloads(for: [.target(24)], currentMode: state.mode))])
    }

    @Test func findsAirConditioner() async throws {
        let fake = FakeThinQ()
        fake.deviceList = .array([
            .object(["deviceId": .string("tv1"), "deviceInfo": .object([
                "deviceType": .string("DEVICE_TV"), "modelName": .string("T"), "alias": .string("TV")])]),
            .object(["deviceId": .string("ac1"), "deviceInfo": .object([
                "deviceType": .string("DEVICE_AIR_CONDITIONER"), "modelName": .string("M1"), "alias": .string("Quarto")])]),
        ])
        let found = try await ACController.findAirConditioner(api: fake)
        #expect(found?.id == "ac1")
        #expect(found?.alias == "Quarto")
        #expect(found?.model == "M1")
    }

    @Test func findsNothingWithoutAirConditioner() async throws {
        let fake = FakeThinQ()
        let found = try await ACController.findAirConditioner(api: fake)
        #expect(found == nil)
    }
}
