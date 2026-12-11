import Foundation
import Observation

public enum TVStatus: Equatable, Sendable {
    /// Sem TV pareada (sem host ou sem chave).
    case notSetUp
    case connecting
    /// O aviso de pareamento está na TV, esperando o usuário.
    case pairing
    case ready
    /// TV desligada ou fora da rede.
    case unreachable
    /// A TV recusou a chave guardada: falta parear de novo.
    case keyRejected
}

/// Estado da aba TV: conecta na TV, consulta com o menu ou a janela abertos e manda comandos.
/// Independente do ar: tem as próprias consultas e o próprio aviso.
@MainActor @Observable
public final class TVModel {
    public static let openPollInterval: Duration = .seconds(5)
    /// Fechado o menu e a janela, o socket fica aberto por isto e depois fecha.
    public static let idleCloseDelay: Duration = .seconds(60)
    public static let stepperDelay: Duration = .milliseconds(600)
    public static let bannerDuration: Duration = .seconds(3)
    /// Depois do Wake-on-LAN: tenta conectar a cada 2 s por até 20 s.
    public static let wakeRetryInterval: Duration = .seconds(2)
    public static let wakeTimeout: Duration = .seconds(20)

    public static let noMACMessage = "Pareie a TV com ela ligada para poder ligá-la pelo Mac."

    public private(set) var state: TVState? { didSet { screenFeed.update() } }
    public private(set) var status: TVStatus { didSet { screenFeed.update() } }
    public private(set) var banner: String?
    /// Wake-on-LAN enviado; esperando a TV responder.
    public private(set) var isWaking = false
    /// Procurando a TV na rede (botão dos Ajustes).
    public private(set) var isSearching = false
    public private(set) var host: String?
    public private(set) var macs: [String]

    /// Ligar pelo Mac só funciona com um MAC salvo.
    public var canPowerOn: Bool { !macs.isEmpty }

    public static let screenUnavailableMessage = "Tela indisponível"
    /// Última imagem da tela da TV (JPEG, só em memória).
    public var screen: Data? { screenFeed.image }
    public var screenUpdatedAt: Date? { screenFeed.updatedAt }
    /// Três capturas seguidas falharam (app que bloqueia a captura): mostrar "Tela indisponível".
    public var screenUnavailable: Bool { screenFeed.unavailable }
    /// O laço de captura está rodando.
    public var isCapturingScreen: Bool { screenFeed.isRunning }

    @ObservationIgnored private let screenFeed: TVScreenFeed
    /// A TV não diz se está tocando: Play/Pausa alterna, começando por pausar.
    @ObservationIgnored private var nextIsPause = true

    @ObservationIgnored private let settingsStore: SettingsStore
    @ObservationIgnored private let keyStore: TVKeyStore
    /// Chave lida uma vez, fora da thread principal. O Keychain pode mostrar um aviso
    /// e travar quem lê ou grava até a pessoa responder; na thread principal isso congelava o menu.
    /// `.some(nil)`: sabemos que não há chave. `nil`: ainda não lida (ou a leitura foi recusada).
    @ObservationIgnored private var cachedKey: String??
    @ObservationIgnored private var keyLoad: Task<KeyRead, Never>?
    /// Última gravação na fila: cada gravação espera a anterior (ordem garantida).
    @ObservationIgnored private var keyWrite: Task<Void, Never>?
    /// O Keychain recusou a leitura (ou a pessoa cancelou o aviso). Não pede de novo a cada
    /// consulta; tenta outra vez ao abrir o menu ou a janela, ou ao parear.
    @ObservationIgnored private var keyDenied = false

    public static let keyDeniedMessage = "O Keychain não liberou a chave da TV. Abra o menu de novo para tentar."
    static let keySaveFailedMessage = "Não deu para salvar a chave da TV no Keychain."
    @ObservationIgnored private let clock: any Clock<Duration>
    /// Começa a medir o tempo no relógio injetado; a função devolvida diz quanto passou.
    @ObservationIgnored private let startStopwatch: () -> () -> Duration
    @ObservationIgnored private let makeClient: (_ host: String, _ key: String?) -> TVClient
    @ObservationIgnored private let discover: () async -> String?
    @ObservationIgnored private let wake: ([String]) async -> Bool

    @ObservationIgnored private var client: TVClient?
    @ObservationIgnored private var connectTask: Task<TVClient?, Never>?
    /// Sobe a cada pareamento, `forget` e fechamento por falta de uso: conexão velha é descartada.
    @ObservationIgnored private var epoch = 0
    @ObservationIgnored private var isPairing = false
    /// Cliente do pareamento em andamento (para `forget` interromper a espera do aviso na TV).
    @ObservationIgnored private var pairingClient: TVClient?
    @ObservationIgnored private var visible = false
    @ObservationIgnored private var commandsInFlight = 0
    /// Sobe a cada mudança pedida pelo usuário: leitura que começou antes é velha e não sobrescreve a tela.
    @ObservationIgnored private var stateRevision = 0

    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var idleTask: Task<Void, Never>?
    @ObservationIgnored private var bannerTask: Task<Void, Never>?
    @ObservationIgnored private var stepperTask: Task<Void, Never>?
    /// Volume pedido pelo stepper e ainda não enviado.
    @ObservationIgnored private var pendingVolume: Int?
    /// Estado antes do primeiro toque do stepper (para desfazer).
    @ObservationIgnored private var stepperBaseline: TVState?

    public init<C: Clock<Duration>>(settings: SettingsStore,
                keyStore: TVKeyStore,
                clock: C,
                makeClient: @escaping (_ host: String, _ key: String?) -> TVClient = { host, key in
                    TVClient(host: host, clientKey: key, factory: URLSessionTVSocketFactory(host: host))
                },
                discover: @escaping () async -> String? = { await TVDiscovery.find() },
                wake: @escaping ([String]) async -> Bool = { await WakeOnLAN.send(macs: $0) }) {
        settingsStore = settings
        self.keyStore = keyStore
        self.clock = clock
        startStopwatch = { Self.stopwatch(clock) }
        self.makeClient = makeClient
        self.discover = discover
        self.wake = wake
        let s = settings.load()
        host = s.tvHost
        macs = s.tvMACs
        // A chave é lida já na abertura, fora da thread principal: se o Keychain pedir
        // permissão, o aviso aparece com o menu fechado e o app continua respondendo.
        status = s.tvHost == nil ? .notSetUp : .connecting
        screenFeed = TVScreenFeed(clock: clock)
        screenFeed.canRun = { [weak self] in self?.status == .ready && self?.state?.isOn == true }
        screenFeed.capture = { [weak self] width, height in
            guard let c = self?.client else { throw TVError.notConnected }
            return try await c.capture(width: width, height: height)
        }
        if s.tvHost != nil { Task { [weak self] in _ = await self?.loadKey() } }
    }

    /// Modo demonstração: TV falsa em memória, sem rede.
    /// `defaults` existe para os testes não gravarem na suíte do modo demonstração.
    public static func demo(defaults: UserDefaults? = nil) -> TVModel {
        let store = SettingsStore(defaults: defaults
            ?? UserDefaults(suiteName: "dev.marcofilho.armac.demo-tv") ?? .standard)
        store.update {
            $0.tvHost = DemoTV.host
            $0.tvMACs = [DemoTV.mac]
        }
        let keyStore = TVKeyStore(backend: MemoryKeychain())
        try? keyStore.save(DemoTV.key)
        let tv = DemoTV()
        return TVModel(settings: store, keyStore: keyStore, clock: ContinuousClock(),
                       makeClient: { host, key in TVClient(host: host, clientKey: key, factory: tv) },
                       discover: { DemoTV.host },
                       wake: { _ in tv.wake(); return true })
    }

    // MARK: - Visibilidade

    /// Menu ou janela abertos: consulta agora e a cada 5 s. Fechados: para e fecha o socket 60 s depois.
    public func visibility(_ open: Bool) {
        guard open != visible else { return }
        visible = open
        if open {
            keyDenied = false
            idleTask?.cancel()
            idleTask = nil
            startPolling()
        } else {
            pollTask?.cancel()
            pollTask = nil
            scheduleIdleClose()
        }
    }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self, clock] in
            await self?.refresh()
            while !Task.isCancelled {
                do { try await clock.sleep(for: Self.openPollInterval) } catch { return }
                guard let self else { return }
                await self.refresh()
            }
        }
    }

    private func scheduleIdleClose() {
        guard !visible else { return }
        idleTask?.cancel()
        idleTask = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.idleCloseDelay) } catch { return }
            guard let self, !self.visible else { return }
            self.epoch += 1
            self.connectTask = nil
            self.dropClient()
        }
    }

    // MARK: - Tela

    /// Liga ou desliga a captura da tela para um lugar (menu ou janela).
    /// O laço só roda com algum lugar olhando e a TV pronta e ligada.
    public func watchScreen(_ place: TVScreenPlace, _ on: Bool) {
        screenFeed.watch(place, on)
    }

    // MARK: - Leitura

    /// Lê o estado da TV, conectando (ou reconectando) se preciso.
    public func refresh() async {
        guard !isPairing, let c = await connectedClient() else { return }
        await read(c)
    }

    /// Lê o estado. Se o socket já tinha caído (`.notConnected`), conecta de novo e lê mais uma vez.
    private func read(_ first: TVClient) async {
        var c = first
        var retried = false
        while true {
            let revision = stateRevision
            do {
                var fresh = try await TVState.read(from: c)
                guard client === c else { return }
                status = .ready
                // Com comando a caminho ou pedido durante a leitura, ela pode estar velha: mantém a tela.
                guard commandsInFlight == 0, revision == stateRevision else { return }
                if let pendingVolume { fresh.volume = pendingVolume }
                state = fresh
                return
            } catch TVError.notConnected where !retried && client === c {
                retried = true
                dropClient()
                guard let next = await connectedClient() else { return }
                c = next
            } catch {
                // Consulta cancelada (menu fechou no meio): a conexão continua boa.
                guard client === c, !(error is CancellationError), !Task.isCancelled else { return }
                handleConnectionError(error)
                return
            }
        }
    }

    // MARK: - Conexão

    /// Devolve o cliente conectado; sem um, conecta com o host e a chave guardados.
    /// Conexões ao mesmo tempo (consulta e comando) esperam a mesma tentativa.
    private func connectedClient() async -> TVClient? {
        if let client { return client }
        if let connectTask { return await connectTask.value }
        // Durante o pareamento a conexão é dele; o status também.
        guard !isPairing, status != .keyRejected else { return nil }
        guard host != nil else {
            status = .notSetUp
            return nil
        }
        let key: String
        switch await loadKey() {
        case .found(let found?):
            key = found
        case .found(nil):
            status = .notSetUp
            return nil
        case .denied:
            // Enquanto a recusa vale, o aviso fica na tela a cada consulta.
            status = .notSetUp
            showBanner(Self.keyDeniedMessage)
            return nil
        }
        // Durante a leitura, o endereço pode ter mudado e outra conexão (ou um pareamento) pode ter começado.
        guard let host = self.host, !isPairing, client == nil else { return client }
        if let connectTask { return await connectTask.value }
        if status != .ready { status = .connecting }
        let gen = epoch
        let task = Task { [weak self] () -> TVClient? in
            await self?.open(host: host, key: key, epoch: gen)
        }
        connectTask = task
        let c = await task.value
        if connectTask == task { connectTask = nil }
        return c
    }

    /// Lê a chave uma vez, numa tarefa fora da thread principal (depois das gravações na fila);
    /// chamadas ao mesmo tempo esperam a mesma leitura. Leitura recusada não fica guardada.
    private func loadKey() async -> KeyRead {
        if let cachedKey { return .found(cachedKey) }
        if keyDenied { return .denied }
        if keyLoad == nil {
            let box = KeyStoreBox(store: keyStore)
            let pendingWrite = keyWrite
            keyLoad = Task.detached {
                await pendingWrite?.value
                do { return .found(try box.store.load()) } catch { return .denied }
            }
        }
        guard let task = keyLoad else { return .found(nil) }
        let result = await task.value
        if keyLoad == task {
            keyLoad = nil
            switch result {
            case .found(let key): if cachedKey == nil { cachedKey = .some(key) }
            case .denied: keyDenied = true
            }
        }
        // `forget` ou uma chave nova durante a leitura valem mais que o que foi lido.
        if let cachedKey { return .found(cachedKey) }
        return result
    }

    /// Guarda (ou apaga, com `nil`) a chave: a memória muda na hora; o Keychain, numa tarefa
    /// fora da thread principal, em fila. `after`: espera também esta leitura (a migração do
    /// item antigo não pode regravar uma chave esquecida).
    private func storeKey(_ key: String?, after load: Task<KeyRead, Never>?) {
        cachedKey = .some(key)
        keyDenied = false
        let box = KeyStoreBox(store: keyStore)
        let previous = keyWrite
        keyWrite = Task.detached { [weak self] in
            await previous?.value
            _ = await load?.value
            do {
                if let key { try box.store.save(key) } else { try box.store.clear() }
            } catch {
                guard key != nil else { return }
                await self?.showBanner(Self.keySaveFailedMessage)
            }
        }
    }

    /// Espera as gravações na fila (testes).
    func keyWritesFinished() async {
        while let task = keyWrite {
            await task.value
            if keyWrite == task { return }
        }
    }

    private func open(host: String, key: String, epoch gen: Int) async -> TVClient? {
        let c = makeClient(host, key)
        do {
            let newKey = try await c.connect()
            guard gen == epoch else {
                await c.close()
                return nil
            }
            if newKey != key { storeKey(newKey, after: keyLoad) }
            if client !== c { dropClient() }
            client = c
            status = .ready
            if !visible { scheduleIdleClose() }
            // MACs fora do caminho do comando: quem pediu a conexão não espera por eles.
            Task { [weak self] in await self?.saveMACs(from: c) }
            return c
        } catch {
            await c.close()
            if gen == epoch { handleConnectionError(error) }
            return nil
        }
    }

    /// Lê os MACs da TV (Wi-Fi e cabo) e grava nos ajustes se mudaram.
    private func saveMACs(from c: TVClient) async {
        guard let info = try? await c.request("ssap://com.webos.service.connectionmanager/getinfo") else { return }
        var found: [String] = []
        for block in ["wifiInfo", "wiredInfo"] {
            guard let mac = info[block]?["macAddress"]?.string?.uppercased(),
                  WakeOnLAN.packet(mac: mac) != nil, !found.contains(mac) else { continue }
            found.append(mac)
        }
        guard !found.isEmpty, found != macs else { return }
        macs = found
        settingsStore.update { $0.tvMACs = found }
    }

    private func handleConnectionError(_ error: Error) {
        switch error as? TVError {
        case .keyRejected?, .pairingRejected?:
            dropClient()
            status = .keyRejected
            state = nil
        case .command?:
            break
        default:
            // Inalcançável, sem resposta ou conexão caída: a próxima consulta conecta de novo.
            dropClient()
            status = .unreachable
            state = nil
        }
    }

    private func dropClient() {
        guard let c = client else { return }
        client = nil
        Task { await c.close() }
    }

    // MARK: - Pareamento

    /// Acha a TV (se ainda não tem host), conecta, guarda a chave e os MACs.
    /// Usa a chave guardada se houver; se a TV recusar, pede o aviso na TV.
    public func pair() async {
        guard !isPairing else { return }
        isPairing = true
        defer { isPairing = false }
        epoch += 1
        dropClient()
        connectTask = nil

        let gen = epoch
        var target = host
        if target == nil {
            status = .connecting
            target = await discover()
            // `forget` durante a busca: este pareamento acabou.
            guard gen == epoch else { return }
        }
        guard let target else {
            status = .notSetUp
            showBanner("Nenhuma TV encontrada na rede.")
            return
        }
        if target != host {
            host = target
            settingsStore.update { $0.tvHost = target }
        }

        keyDenied = false
        var key: String?
        if status != .keyRejected, case .found(let found) = await loadKey() { key = found }
        guard gen == epoch else { return }
        while true {
            status = key == nil ? .pairing : .connecting
            let c = makeClient(target, key)
            pairingClient = c
            defer { if pairingClient === c { pairingClient = nil } }
            do {
                let newKey = try await c.connect()
                guard gen == epoch else {
                    await c.close()
                    return
                }
                storeKey(newKey, after: keyLoad)
                if client !== c { dropClient() }
                client = c
                status = .ready
                await saveMACs(from: c)
                await read(c)
                if !visible { scheduleIdleClose() }
                return
            } catch TVError.keyRejected where key != nil {
                await c.close()
                key = nil // A TV esqueceu o Mac: pede o aviso na TV.
            } catch {
                await c.close()
                guard gen == epoch else { return }
                pairingFailed(error)
                return
            }
        }
    }

    private func pairingFailed(_ error: Error) {
        switch error as? TVError {
        case .pairingRejected?, .keyRejected?:
            status = .notSetUp
            showBanner("A TV recusou o pareamento.")
        case .timedOut?:
            status = .notSetUp
            showBanner("O aviso na TV expirou. Tente de novo.")
        default:
            status = .unreachable
            showBanner("A TV está fora de alcance. Ligue a TV e tente de novo.")
        }
    }

    // MARK: - Endereço

    /// Endereço digitado nos Ajustes: IP ou nome, só letras ASCII, dígitos, "." e "-". `nil` se inválido.
    public nonisolated static func parseHost(_ text: String) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let valid = t.unicodeScalars.allSatisfy { s in
            s.isASCII && (("a"..."z").contains(s) || ("A"..."Z").contains(s) || ("0"..."9").contains(s)
                          || s == "." || s == "-")
        }
        guard !t.isEmpty, valid else { return nil }
        return t
    }

    /// Troca o endereço da TV (a chave e os MACs ficam). Devolve `false` se o texto não é um endereço
    /// ou se um pareamento ou uma busca estão em andamento (eles decidem o endereço).
    @discardableResult
    public func setHost(_ text: String) -> Bool {
        guard !isPairing, !isSearching, let new = Self.parseHost(text) else { return false }
        guard new != host else { return true }
        useHost(new)
        return true
    }

    /// Procura a TV na rede (SSDP) e usa o endereço achado.
    public func searchNetwork() async {
        guard !isPairing, !isSearching else { return }
        isSearching = true
        defer { isSearching = false }
        guard let found = await discover() else {
            showBanner("Nenhuma TV encontrada na rede.")
            return
        }
        if found != host { useHost(found) }
    }

    /// Descarta a conexão do endereço antigo e conecta no novo (se o menu ou a janela estão abertos).
    private func useHost(_ new: String) {
        epoch += 1
        dropClient()
        connectTask = nil
        if let pairing = pairingClient {
            pairingClient = nil
            Task { await pairing.close() }
        }
        stepperTask?.cancel()
        pendingVolume = nil
        stepperBaseline = nil
        host = new
        settingsStore.update { $0.tvHost = new }
        state = nil
        status = .connecting
        if visible { startPolling() }
    }

    /// Esquece a TV: fecha a conexão, apaga a chave, o host e os MACs.
    public func forget() {
        epoch += 1
        dropClient()
        connectTask = nil
        if let pairing = pairingClient {
            pairingClient = nil
            Task { await pairing.close() }
        }
        stepperTask?.cancel()
        pendingVolume = nil
        stepperBaseline = nil
        // Uma leitura em andamento pode migrar a chave antiga: apagar só depois dela.
        let pendingLoad = keyLoad
        keyLoad = nil
        storeKey(nil, after: pendingLoad)
        settingsStore.update {
            $0.tvHost = nil
            $0.tvMACs = []
        }
        host = nil
        macs = []
        state = nil
        status = .notSetUp
    }

    // MARK: - Comandos

    /// Ligar: Wake-on-LAN com os MACs salvos e depois tenta conectar. Desligar: `system/turnOff`.
    @discardableResult
    public func setPower(_ on: Bool) -> Task<Void, Never> {
        guard on else { return send(.power(false)) { $0.isOn = false } }
        return Task { [weak self] in await self?.powerOn() }
    }

    @discardableResult
    public func setVolume(_ volume: Int) -> Task<Void, Never> {
        stepperTask?.cancel()
        pendingVolume = nil
        let baseline = stepperBaseline
        stepperBaseline = nil
        let v = Self.clampVolume(volume)
        return send(.volume(v), baseline: baseline) { $0.volume = v }
    }

    /// Muda o volume na tela na hora; envia um só comando (com a soma) 0,6 s depois do último toque.
    public func stepVolume(by delta: Int) {
        guard let current = pendingVolume ?? state?.volume else { return }
        if pendingVolume == nil { stepperBaseline = state }
        stateRevision += 1
        let next = Self.clampVolume(current + delta)
        pendingVolume = next
        state?.volume = next
        stepperTask?.cancel()
        stepperTask = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.stepperDelay) } catch { return }
            guard let self, let target = self.pendingVolume else { return }
            let baseline = self.stepperBaseline
            self.pendingVolume = nil
            self.stepperBaseline = nil
            await self.send(.volume(target), baseline: baseline) { $0.volume = target }.value
        }
    }

    @discardableResult
    public func setMute(_ muted: Bool) -> Task<Void, Never> {
        send(.mute(muted)) { $0.muted = muted }
    }

    @discardableResult
    public func launch(_ appID: String) -> Task<Void, Never> {
        send(.launch(appID)) { $0.appID = appID }
    }

    @discardableResult
    public func switchInput(_ inputID: String) -> Task<Void, Never> {
        let appID = state?.inputs.first { $0.id == inputID }?.appID
        return send(.input(inputID)) { s in
            if let appID, !appID.isEmpty { s.appID = appID }
        }
    }

    @discardableResult
    public func press(_ button: TVButton) -> Task<Void, Never> {
        send(.button(button)) { _ in }
    }

    /// Play/Pausa: alterna entre PAUSE e PLAY (o menu e a janela usam o mesmo estado).
    @discardableResult
    public func playPause() -> Task<Void, Never> {
        let button: TVButton = nextIsPause ? .pause : .play
        nextIsPause.toggle()
        return press(button)
    }

    private static func clampVolume(_ v: Int) -> Int { min(100, max(0, v)) }

    /// Mostra a mudança na tela na hora e envia em seguida; desfaz se falhar.
    private func send(_ command: TVCommand, baseline: TVState? = nil,
                      optimistic: (inout TVState) -> Void) -> Task<Void, Never> {
        let previous = baseline ?? state
        if var s = state {
            optimistic(&s)
            state = s
        }
        stateRevision += 1
        commandsInFlight += 1
        return Task { [weak self] in
            guard let self else { return }
            await self.deliver(command, previous: previous)
            self.commandsInFlight -= 1
            if !self.visible { self.scheduleIdleClose() }
        }
    }

    /// Envia o comando. Se o socket já tinha caído (`.notConnected`), conecta de novo e tenta uma vez mais.
    private func deliver(_ command: TVCommand, previous: TVState?) async {
        var retried = false
        while true {
            guard let c = await connectedClient() else {
                // Sem conexão: a falha já pode ter limpado o estado; senão, desfaz.
                if state != nil { state = previous }
                switch status {
                case .unreachable: showBanner("A TV está fora de alcance.")
                case .keyRejected, .notSetUp: showBanner("Pareie a TV de novo.")
                default: break // Pareamento em andamento: o aviso está na TV.
                }
                return
            }
            do {
                try await command.perform(on: c)
                if command == .power(false), client === c { dropClient() }
                return
            } catch TVError.notConnected where !retried {
                // O socket caiu sem a gente saber: conexão nova e uma nova tentativa.
                retried = true
                if client === c { dropClient() }
            } catch {
                if command == .power(false), Self.isConnectionLoss(error) {
                    // Ao desligar, a TV pode cortar a conexão antes de responder.
                    if client === c { dropClient() }
                    return
                }
                state = previous
                commandFailed(error, client: c)
                return
            }
        }
    }

    private static func isConnectionLoss(_ error: Error) -> Bool {
        guard let e = error as? TVError else { return false }
        return e == .unreachable || e == .timedOut
    }

    private func commandFailed(_ error: Error, client c: TVClient) {
        if case .command? = error as? TVError {
            showBanner("A TV recusou o comando.")
            return
        }
        if client === c { handleConnectionError(error) }
        showBanner(status == .keyRejected ? "Pareie a TV de novo." : "A TV está fora de alcance.")
    }

    private func powerOn() async {
        guard !macs.isEmpty else {
            showBanner(Self.noMACMessage)
            return
        }
        guard !isWaking else { return }
        isWaking = true
        defer { isWaking = false }
        guard await wake(macs) else {
            showBanner("Não deu para enviar o sinal de ligar.")
            return
        }
        let elapsed = startStopwatch()
        while true {
            if status == .keyRejected || status == .notSetUp { return }
            if let c = await connectedClient() {
                await read(c)
                if state?.isOn == true { return }
            }
            guard elapsed() + Self.wakeRetryInterval <= Self.wakeTimeout else { break }
            do { try await clock.sleep(for: Self.wakeRetryInterval) } catch { return }
        }
        showBanner("A TV não respondeu. Confira se ela está na mesma rede.")
    }

    /// Mede o tempo no relógio injetado (o de teste só anda quando o teste manda).
    private static func stopwatch<C: Clock<Duration>>(_ clock: C) -> () -> Duration {
        let start = clock.now
        return { start.duration(to: clock.now) }
    }

    private func showBanner(_ text: String) {
        banner = text
        bannerTask?.cancel()
        bannerTask = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.bannerDuration) } catch { return }
            self?.banner = nil
        }
    }
}

/// Resultado da leitura da chave: achada (ou `nil`, sem chave) ou recusada pelo Keychain.
enum KeyRead: Sendable {
    case found(String?)
    case denied
}

/// Leva o `TVKeyStore` para a tarefa de leitura. O Keychain do sistema pode ser usado de
/// qualquer thread, e a chave falsa dos testes tem trava própria.
private struct KeyStoreBox: @unchecked Sendable { let store: TVKeyStore }
