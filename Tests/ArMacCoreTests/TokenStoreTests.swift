import Foundation
import Testing
@testable import ArMacCore

private final class FakeKeychain: KeychainBackend, @unchecked Sendable {
    var items: [String: String]
    var reads: [String] = []
    init(_ items: [String: String]) { self.items = items }
    func read(service: String) -> String? { reads.append(service); return items[service] }
    func write(service: String, value: String) throws { items[service] = value }
}

@Test func tokenMigratesOnce() {
    let fake = FakeKeychain(["lg-thinq-pat": "T"])
    let store = TokenStore(backend: fake)
    #expect(store.token() == "T")
    #expect(fake.items["dev.marcofilho.armac.token"] == "T")
    fake.reads.removeAll()
    #expect(store.token() == "T")
    #expect(!fake.reads.contains("lg-thinq-pat"))
}

@Test func tokenTrimsWhitespace() {
    let fake = FakeKeychain(["lg-thinq-pat": "  abc \n"])
    let store = TokenStore(backend: fake)
    #expect(store.token() == "abc")
    #expect(fake.items["dev.marcofilho.armac.token"] == "abc")
    let own = FakeKeychain(["dev.marcofilho.armac.token": "xyz\n"])
    #expect(TokenStore(backend: own).token() == "xyz")
}

@Test func tokenAbsent() {
    #expect(TokenStore(backend: FakeKeychain([:])).token() == nil)
}

@Test func saveWritesOwnItem() throws {
    let fake = FakeKeychain([:])
    try TokenStore(backend: fake).save(" new \n")
    #expect(fake.items["dev.marcofilho.armac.token"] == "new")
}
