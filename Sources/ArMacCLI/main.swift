import Foundation
import ArMacCore

// armac-cli: capturar <pasta> | estado | enviar '<json>'
// O token vem do item `lg-thinq-pat` do Keychain e nunca é impresso nem gravado.

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func readToken() -> String {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
    p.arguments = ["find-generic-password", "-s", "lg-thinq-pat", "-w"]
    let out = Pipe()
    p.standardOutput = out
    p.standardError = Pipe()
    do { try p.run() } catch { fail("Não consegui rodar o comando security.") }
    let data = out.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    let token = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    guard p.terminationStatus == 0, !token.isEmpty else { fail("Token lg-thinq-pat não encontrado no Keychain.") }
    return token
}

func clientID() -> String {
    let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/ar-mac")
    let file = dir.appendingPathComponent("cli-client-id")
    if let existing = try? String(contentsOf: file, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
       !existing.isEmpty { return existing }
    let id = UUID().uuidString
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try? id.write(to: file, atomically: true, encoding: .utf8)
    return id
}

func prettyData(_ value: JSONValue) throws -> Data {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    return try enc.encode(value)
}

func formatted(_ pattern: String, _ date: Date) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.timeZone = .current
    f.dateFormat = pattern
    return f.string(from: date)
}

func capture(api: ThinQAPI, id: String, devices: JSONValue, folder: String) async throws {
    let dir = URL(fileURLWithPath: folder, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let session = Sanitizer.Session()
    func write(_ name: String, _ value: JSONValue) throws {
        try prettyData(Sanitizer.clean(value, session: session)).write(to: dir.appendingPathComponent(name))
        print("gravado \(name)")
    }
    let cal = Calendar.current
    let today = Date()
    let from = cal.date(byAdding: .day, value: -30, to: today)!
    let monthStart = cal.date(byAdding: .month, value: -11, to: today)!
    try write("devices.json", devices)
    try write("profile.json", try await api.profile(id))
    try write("state.json", try await api.state(id))
    try write("energy-profile.json", try await api.energyProfile(id))
    try write("energy-daily.json", try await api.energyUsage(
        id, period: .daily, start: formatted("yyyyMMdd", from), end: formatted("yyyyMMdd", today)))
    try write("energy-monthly.json", try await api.energyUsage(
        id, period: .monthly, start: formatted("yyyyMM", monthStart), end: formatted("yyyyMM", today)))
}

func run() async throws {
    let args = Array(CommandLine.arguments.dropFirst())
    guard let command = args.first else {
        fail("Uso: armac-cli capturar <pasta> | estado | enviar '<json>'")
    }
    let api = ThinQClient(token: readToken(), clientID: clientID())
    let devices = try await api.devices()
    guard let ac = try await ACController.findAirConditioner(api: api) else {
        fail("Nenhum ar-condicionado encontrado.")
    }
    switch command {
    case "capturar":
        guard args.count >= 2 else { fail("Uso: armac-cli capturar <pasta>") }
        try await capture(api: api, id: ac.id, devices: devices, folder: args[1])
    case "estado":
        let state = try await api.state(ac.id)
        print(String(decoding: try prettyData(Sanitizer.clean(state)), as: UTF8.self))
    case "enviar":
        guard args.count >= 2, let data = args[1].data(using: .utf8),
              let payload = try? JSONDecoder().decode(ControlPayload.self, from: data) else {
            fail("Uso: armac-cli enviar '{\"recurso\":{\"propriedade\":valor}}'")
        }
        try await api.control(ac.id, payload)
        try await Task.sleep(for: .seconds(3))
        let state = try await api.state(ac.id)
        print(String(decoding: try prettyData(Sanitizer.clean(state)), as: UTF8.self))
    default:
        fail("Comando desconhecido: \(command)")
    }
}

do { try await run() } catch { fail("Erro: \(error)") }
