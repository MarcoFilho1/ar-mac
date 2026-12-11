import Foundation
import Testing
@testable import ArMacCore

@Test func magicPacketHas102Bytes() throws {
    let packet = try #require(WakeOnLAN.packet(mac: "AA:BB:CC:00:00:01"))
    #expect(packet.count == 102)
    #expect(packet.prefix(6) == Data(repeating: 0xFF, count: 6))
    let mac = Data([0xAA, 0xBB, 0xCC, 0x00, 0x00, 0x01])
    for i in 0..<16 { #expect(packet[(6 + i * 6)..<(12 + i * 6)] == mac) }
    #expect(WakeOnLAN.packet(mac: "aa-bb-cc-00-00-01") == packet)
}

@Test func magicPacketRejectsInvalidMAC() {
    #expect(WakeOnLAN.packet(mac: "") == nil)
    #expect(WakeOnLAN.packet(mac: "AA:BB:CC:00:00") == nil)
    #expect(WakeOnLAN.packet(mac: "AA:BB:CC:00:00:ZZ") == nil)
    #expect(WakeOnLAN.packet(mac: "AA:BB:CC:00:00:01:02") == nil)
}

@Test func discoveryParsesLocation() {
    let response = "HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=1800\r\nLOCATION: http://192.0.2.10:1975/\r\nST: urn:lge-com:service:webos-second-screen:1\r\n\r\n"
    #expect(TVDiscovery.ip(fromResponse: response) == "192.0.2.10")
    #expect(TVDiscovery.ip(fromResponse: "HTTP/1.1 200 OK\r\nLocation: http://192.0.2.11:1975/\r\n\r\n") == "192.0.2.11")
    #expect(TVDiscovery.ip(fromResponse: "HTTP/1.1 200 OK\r\nST: x\r\n\r\n") == nil)
}

private final class FakeKeychain: KeychainBackend, @unchecked Sendable {
    var items: [String: String]
    var reads: [String] = []
    init(_ items: [String: String]) { self.items = items }
    func read(service: String) -> String? { reads.append(service); return items[service] }
    func write(service: String, value: String) throws { items[service] = value }
}

@Test func tvKeyMigratesOnce() throws {
    let fake = FakeKeychain(["armac-tv-client-key": "K"])
    let store = TVKeyStore(backend: fake)
    #expect(try store.load() == "K")
    #expect(fake.items["dev.marcofilho.armac.tv-key"] == "K")
    fake.reads.removeAll()
    #expect(try store.load() == "K")
    #expect(!fake.reads.contains("armac-tv-client-key"))
}

@Test func tvKeySaveAndClear() throws {
    let fake = FakeKeychain(["armac-tv-client-key": "OLD"])
    let store = TVKeyStore(backend: fake)
    try store.save(" NEW \n")
    #expect(try store.load() == "NEW")
    try store.clear()
    #expect(try store.load() == nil)
    #expect(try TVKeyStore(backend: FakeKeychain([:])).load() == nil)
}

private struct DenyingKeychain: KeychainBackend {
    func read(service: String) throws -> String? { throw KeychainError(status: errSecUserCanceled) }
    func write(service: String, value: String) throws {}
}

@Test func tvKeyDeniedReadThrows() {
    // Recusa (ou aviso cancelado) é diferente de "não tem chave".
    #expect(throws: KeychainError.self) { try TVKeyStore(backend: DenyingKeychain()).load() }
    #expect(TokenStore(backend: DenyingKeychain()).token() == nil)
}

@Test func magicPacketRejectsSignedOctets() {
    #expect(WakeOnLAN.packet(mac: "+A:BB:CC:00:00:01") == nil)
    #expect(WakeOnLAN.packet(mac: "AA:BB:CC:00:00:-1") == nil)
}
