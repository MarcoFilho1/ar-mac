import Foundation

public struct TVApp: Equatable, Sendable {
    public var id: String
    public var title: String
    public init(id: String, title: String) { self.id = id; self.title = title }
}

public struct TVInput: Equatable, Sendable {
    public var id: String
    public var label: String
    public var appID: String
    public init(id: String, label: String, appID: String) { self.id = id; self.label = label; self.appID = appID }
}

/// Estado lido da TV.
public struct TVState: Equatable, Sendable {
    public var isOn: Bool
    public var volume: Int?
    public var muted: Bool?
    public var appID: String?
    public var apps: [TVApp]
    public var inputs: [TVInput]

    public init(isOn: Bool, volume: Int?, muted: Bool?, appID: String?, apps: [TVApp], inputs: [TVInput]) {
        self.isOn = isOn
        self.volume = volume
        self.muted = muted
        self.appID = appID
        self.apps = apps
        self.inputs = inputs
    }

    /// Título do app atual, ou o rótulo da entrada cujo `appID` bate.
    public var currentTitle: String? {
        guard let appID else { return nil }
        return apps.first { $0.id == appID }?.title ?? inputs.first { $0.appID == appID }?.label
    }

    /// Só "Active" é ligada; "Active Standby", "Screen Off" etc. contam como desligada.
    static func isOn(powerState: String?) -> Bool { powerState == "Active" }

    /// Lê energia, volume, app atual, apps e entradas. Pedidos que a TV recusa ficam vazios.
    public static func read(from client: TVClient) async throws -> TVState {
        let power = try await optional { try await client.request("ssap://com.webos.service.tvpower/power/getPowerState") }
        let audio = try await optional { try await client.request("ssap://audio/getVolume") }
        let foreground = try await optional { try await client.request("ssap://com.webos.applicationManager/getForegroundAppInfo") }
        let launch = try await optional { try await client.request("ssap://com.webos.applicationManager/listLaunchPoints") }
        let external = try await optional { try await client.request("ssap://tv/getExternalInputList") }

        // Sem resposta de energia, a conexão aberta já indica TV ligada.
        let on = power.map { Self.isOn(powerState: $0["state"]?.string) } ?? true
        let volumeBlock: JSONValue? = audio.map { a in a["volumeStatus"] ?? .object(a) }
        let volume = volumeBlock?["volume"]?.int
        let muted = volumeBlock?["muteStatus"]?.bool ?? volumeBlock?["muted"]?.bool

        let apps: [TVApp] = items(launch?["launchPoints"]).compactMap { item in
            guard let id = item["id"]?.string else { return nil }
            return TVApp(id: id, title: item["title"]?.string ?? id)
        }
        let inputs: [TVInput] = items(external?["devices"]).compactMap { item in
            guard let id = item["id"]?.string else { return nil }
            return TVInput(id: id, label: item["label"]?.string ?? id, appID: item["appId"]?.string ?? "")
        }
        return TVState(isOn: on, volume: volume, muted: muted,
                       appID: foreground?["appId"]?.string, apps: apps, inputs: inputs)
    }

    /// Erro de comando vira `nil`; os outros erros (conexão, tempo) sobem.
    private static func optional(_ op: () async throws -> [String: JSONValue]) async throws -> [String: JSONValue]? {
        do { return try await op() } catch TVError.command { return nil }
    }

    private static func items(_ value: JSONValue?) -> [JSONValue] {
        if case .array(let a)? = value { return a } else { return [] }
    }
}
