import Foundation
import Observation

/// Estado da tela: lê o aparelho de tempos em tempos, manda comandos e mostra erros.
@MainActor @Observable
public final class AppModel {
    /// Tentativa de salvar um token novo (sobrevive à troca de tela da janela).
    public enum TokenAttempt: Equatable, Sendable {
        case idle, checking, rejected, keychainFailed

        public var message: String? {
            switch self {
            case .idle, .checking: return nil
            case .rejected: return "A LG recusou este token."
            case .keychainFailed: return "Não deu para salvar o token no Keychain."
            }
        }
    }

    public enum Connection: Equatable {
        case connecting
        case ok(lastRead: Date)
        case offline(lastRead: Date?)
        case invalidToken
        /// Nenhum token guardado (primeira abertura).
        case noToken
        case noDevice

        /// Falta um token aceito (recusado ou nunca guardado).
        public var needsToken: Bool { self == .invalidToken || self == .noToken }
    }

    // Intervalos (spec): consulta 30 s com o menu fechado, 5 s aberto; energia a cada 15 min.
    public static let closedPollInterval: Duration = .seconds(30)
    public static let openPollInterval: Duration = .seconds(5)
    public static let energyInterval: Duration = .seconds(15 * 60)
    public static let stepperDelay: Duration = .milliseconds(600)
    public static let bannerDuration: Duration = .seconds(3)
    /// Ao abrir a seção Energia, busca de novo no máximo uma vez por minuto.
    public static let energyRefreshThrottle: TimeInterval = 60
    /// Ao sair durante o resfriamento rápido, espera no máximo isto pelas mudanças de fim.
    public static let quitTimeout: Duration = .seconds(2)

    public private(set) var state: ACState?
    public private(set) var energy: EnergySummary?
    public private(set) var presets: [Preset]
    public private(set) var settings: AppSettings
    public private(set) var connection: Connection = .connecting {
        didSet { if connection.needsToken { needsToken = true } }
    }
    /// Falta um token aceito: a janela mostra a tela do token até uma tentativa dar certo.
    public private(set) var needsToken = false
    public private(set) var tokenAttempt: TokenAttempt = .idle
    public private(set) var banner: String?
    public private(set) var deviceAlias = ""
    public private(set) var deviceModel = ""
    public private(set) var quickCool: QuickCool?

    @ObservationIgnored private let injectedAPI: ThinQAPI?
    @ObservationIgnored private let clock: any Clock<Duration>
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private let tokenStore: TokenStore
    /// Sobe a cada `start`: um `start` antigo que volta de um `await` depois de um novo para ali.
    @ObservationIgnored private var startGeneration = 0
    @ObservationIgnored private let settingsStore: SettingsStore
    @ObservationIgnored private let presetStore: PresetStore
    @ObservationIgnored private let makeClient: @Sendable (_ token: String, _ clientID: String) -> ThinQAPI

    @ObservationIgnored private var api: ThinQAPI?
    @ObservationIgnored private var controller: ACController?
    @ObservationIgnored private var energyService: EnergyService?
    @ObservationIgnored private var lastRead: Date?
    @ObservationIgnored private var menuOpen = false
    @ObservationIgnored private var windowOpen = false
    @ObservationIgnored private var commandsInFlight = 0
    /// Última busca de energia e o dia local a que ela se refere.
    @ObservationIgnored private var lastEnergyLoad: Date?
    @ObservationIgnored private var energyDay: Date?

    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var energyTask: Task<Void, Never>?
    @ObservationIgnored private var bannerTask: Task<Void, Never>?
    @ObservationIgnored private var stepperTask: Task<Void, Never>?
    @ObservationIgnored private var quickCoolTask: Task<Void, Never>?
    /// Alvo pedido pelo stepper e ainda não enviado.
    @ObservationIgnored private var pendingTarget: Double?
    /// Estado antes do primeiro toque do stepper (para comparar e para desfazer).
    @ObservationIgnored private var stepperBaseline: ACState?

    public init(api: ThinQAPI?,
                clock: any Clock<Duration>,
                now: @escaping () -> Date,
                tokenStore: TokenStore,
                settingsStore: SettingsStore,
                presetStore: PresetStore,
                calendar: Calendar = .current,
                makeClient: @escaping @Sendable (_ token: String, _ clientID: String) -> ThinQAPI = {
                    ThinQClient(token: $0, clientID: $1)
                }) {
        injectedAPI = api
        self.makeClient = makeClient
        self.clock = clock
        self.now = now
        self.calendar = calendar
        self.tokenStore = tokenStore
        self.settingsStore = settingsStore
        self.presetStore = presetStore
        settings = settingsStore.load()
        presets = presetStore.load()
    }

    /// Modo demonstração: aparelho falso em memória.
    public static func demo() -> AppModel {
        let suite = "dev.marcofilho.armac.demo"
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ar-mac-demo")
        return AppModel(api: DemoThinQ(), clock: ContinuousClock(), now: Date.init,
                        tokenStore: TokenStore(backend: MemoryKeychain()),
                        settingsStore: SettingsStore(defaults: UserDefaults(suiteName: suite) ?? .standard),
                        presetStore: PresetStore(fileURL: dir.appendingPathComponent("presets.json")))
    }

    // MARK: - Ciclo de vida

    public func start() async {
        // A leitura do token roda fora da thread principal e pode demorar (aviso de senha):
        // se outro `start` começar nesse meio-tempo (token colado), o mais antigo não mexe em nada.
        startGeneration += 1
        let gen = startGeneration
        stopLoops()
        connection = .connecting
        controller = nil
        energyService = nil
        if api == nil {
            if let injectedAPI {
                api = injectedAPI
            } else {
                let token = await readToken()
                guard gen == startGeneration else { return }
                guard let token else {
                    connection = .noToken
                    return
                }
                // Um `start` mais novo já pode ter criado a API durante a leitura.
                if api == nil { api = makeClient(token, settings.clientID) }
            }
        }
        await readNow()
        guard gen == startGeneration else { return }
        // Sem rede na abertura as consultas seguem: `readNow` procura o aparelho de novo.
        guard connection != .invalidToken, connection != .noDevice else { return }
        startPolling()
        startEnergyLoop()
    }

    /// Testa o token na LG; só se ela não recusar, grava e conecta.
    /// Um token colado errado nunca apaga o bom. Sem rede, grava (não dá para saber).
    /// O resultado também fica em `tokenAttempt`.
    @discardableResult
    public func saveToken(_ token: String) async -> TokenAttempt {
        tokenAttempt = .checking
        let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = injectedAPI ?? makeClient(trimmed, settings.clientID)
        do {
            _ = try await candidate.devices()
        } catch let error as ThinQError where error.isInvalidToken {
            tokenAttempt = .rejected
            return tokenAttempt
        } catch {
            // Sem rede ou erro do servidor: grava e deixa as consultas tentarem.
        }
        do {
            try await writeToken(token)
        } catch {
            tokenAttempt = .keychainFailed
            showBanner(TokenAttempt.keychainFailed.message ?? "")
            return tokenAttempt
        }
        api = nil
        await start()
        if connection.needsToken {
            tokenAttempt = .rejected
        } else {
            tokenAttempt = .idle
            needsToken = false
        }
        return tokenAttempt
    }

    /// O Keychain pode mostrar um aviso de senha e travar quem chama até a pessoa responder.
    /// Lê e grava o token numa tarefa fora da thread principal, para o menu não congelar.
    private func readToken() async -> String? {
        let box = TokenStoreBox(store: tokenStore)
        return await Task.detached { box.store.token() }.value
    }

    private func writeToken(_ token: String) async throws {
        let box = TokenStoreBox(store: tokenStore)
        try await Task.detached { try box.store.save(token) }.value
    }

    /// Menu ou janela abertos: consulta a cada 5 s; os dois fechados: a cada 30 s.
    public func menuVisibility(_ open: Bool) {
        let before = pollInterval
        menuOpen = open
        restartPollingIfNeeded(was: before)
    }

    public func windowVisibility(_ open: Bool) {
        let before = pollInterval
        windowOpen = open
        restartPollingIfNeeded(was: before)
    }

    private func restartPollingIfNeeded(was before: Duration) {
        if pollInterval != before, pollTask != nil { startPolling() }
    }

    // MARK: - Comandos

    @discardableResult public func setPower(_ on: Bool) -> Task<Void, Never> { manual([.power(on)]) }
    @discardableResult public func setMode(_ mode: ACMode) -> Task<Void, Never> { manual([.mode(mode)]) }
    @discardableResult public func setFan(_ fan: FanSetting) -> Task<Void, Never> { manual([.fan(fan)]) }
    @discardableResult public func setSwing(_ on: Bool) -> Task<Void, Never> { manual([.swing(on)]) }
    @discardableResult public func setLight(_ on: Bool) -> Task<Void, Never> { manual([.light(on)]) }

    @discardableResult public func stopIn(minutes: Int) -> Task<Void, Never> {
        manual([.stopAt(TimerPlanner.stopTime(afterMinutes: minutes, now: now(), calendar: calendar))])
    }

    @discardableResult public func setStart(_ time: HourMinute?) -> Task<Void, Never> {
        manual([time.map(ACChange.startAt) ?? .cancelStart])
    }

    @discardableResult public func setStop(_ time: HourMinute?) -> Task<Void, Never> {
        manual([time.map(ACChange.stopAt) ?? .cancelStop])
    }

    /// Muda o alvo em ±0,5 na tela na hora; envia um só comando 0,6 s depois do último toque.
    public func stepTarget(by delta: Double) {
        cancelQuickCool()
        guard let current = pendingTarget ?? state?.target else { return }
        if pendingTarget == nil { stepperBaseline = state }
        let next = min(30, max(16, current + delta))
        pendingTarget = next
        state?.target = next
        stepperTask?.cancel()
        stepperTask = Task { [weak self, clock] in
            do { try await clock.sleep(for: Self.stepperDelay) } catch { return }
            guard let self, let target = self.pendingTarget else { return }
            let baseline = self.stepperBaseline
            self.pendingTarget = nil
            self.stepperBaseline = nil
            await self.perform([.target(target)], baseline: baseline)
        }
    }

    @discardableResult public func apply(_ preset: Preset) -> Task<Void, Never> {
        cancelQuickCool()
        return Task { [weak self] in
            guard let self else { return }
            guard let target = preset.quickCoolTarget else {
                await self.perform(preset.changesToApply(now: self.now(), calendar: self.calendar))
                return
            }
            guard let current = self.state else { return }
            let (qc, changes) = QuickCool.start(state: current, target: target, now: self.now())
            let ok = await self.perform(changes)
            if ok, let qc { self.startQuickCool(qc) }
        }
    }

    /// Campo vazio apaga a tarifa (a energia mostra só kWh).
    public func setTariff(text: String) {
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            settings = settingsStore.update { $0.tariff = nil }
            return
        }
        guard let value = AppSettings.parseTariff(text) else {
            showBanner("Tarifa inválida.")
            return
        }
        settings = settingsStore.update { $0.tariff = value }
    }

    /// Só guarda a escolha; o registro no sistema (`SMAppService`) fica com a janela.
    public func setLaunchAtLogin(_ on: Bool) {
        settings = settingsStore.update { $0.launchAtLogin = on }
    }

    // MARK: - Presets

    /// Cria (id novo, no fim da lista) ou substitui no lugar (mesmo id) e grava.
    public func savePreset(_ preset: Preset) {
        if let i = presets.firstIndex(where: { $0.id == preset.id }) {
            presets[i] = preset
        } else {
            presets.append(preset)
        }
        persistPresets()
    }

    public func deletePreset(id: UUID) {
        presets.removeAll { $0.id == id }
        persistPresets()
    }

    private func persistPresets() {
        do { try presetStore.save(presets) } catch { showBanner("Não deu para salvar os presets.") }
    }

    /// Custo em reais com a tarifa dos ajustes, por exemplo "R$ 0,95"; `nil` sem tarifa.
    public func costText(wh: Int) -> String? {
        EnergyMath.reais(wh: wh, tariff: settings.tariff).map(EnergyMath.formatBRL)
    }

    // MARK: - Leitura

    private func readNow() async {
        guard let api else { return }
        if controller == nil {
            let found: (id: String, alias: String, model: String)?
            do {
                found = try await ACController.findAirConditioner(api: api)
            } catch {
                handleReadError(error)
                return
            }
            guard let found else {
                connection = .noDevice
                stopLoops()
                return
            }
            deviceAlias = found.alias
            deviceModel = found.model
            controller = ACController(api: api, deviceID: found.id, sleep: { [clock] seconds in
                try? await clock.sleep(for: .milliseconds(Int(seconds * 1000)))
            })
            energyService = EnergyService(api: api, deviceID: found.id, calendar: calendar)
            await refreshState()
            await loadEnergy()
            return
        }
        await refreshState()
        // Passou da meia-noite: "Hoje" precisa ser o dia novo, sem esperar os 15 min.
        if let energyDay, calendar.startOfDay(for: now()) != energyDay { await loadEnergy() }
    }

    /// Ao abrir a seção Energia: busca de novo, no máximo uma vez por minuto.
    public func refreshEnergy() async {
        if let lastEnergyLoad, now().timeIntervalSince(lastEnergyLoad) < Self.energyRefreshThrottle { return }
        await loadEnergy()
    }

    private func refreshState() async {
        guard let controller else { return }
        do {
            var fresh = try await controller.refresh()
            let read = now()
            lastRead = read
            if connection != .invalidToken { connection = .ok(lastRead: read) }
            // Com comando a caminho, a leitura pode estar velha: mantém o que a tela mostra.
            guard commandsInFlight == 0 else { return }
            if let pendingTarget { fresh.target = pendingTarget }
            state = fresh
        } catch {
            handleReadError(error)
        }
    }

    private func loadEnergy() async {
        guard let energyService else { return }
        let today = now()
        lastEnergyLoad = today
        do {
            energy = try await energyService.load(today: today)
            energyDay = calendar.startOfDay(for: today)
        } catch let error as ThinQError where error.isInvalidToken {
            markInvalidToken()
        } catch {
            // Energia é secundária: mantém o último resumo.
        }
    }

    private func handleReadError(_ error: Error) {
        if let e = error as? ThinQError, e.isInvalidToken {
            markInvalidToken()
        } else {
            connection = .offline(lastRead: lastRead)
        }
    }

    private func markInvalidToken() {
        connection = .invalidToken
        stopLoops()
        cancelQuickCool()
    }

    // MARK: - Envio

    private func manual(_ changes: [ACChange]) -> Task<Void, Never> {
        cancelQuickCool()
        return Task { [weak self] in
            await self?.perform(changes)
        }
    }

    /// Tira o que já está igual, mostra na tela na hora, envia; desfaz se falhar.
    @discardableResult
    private func perform(_ changes: [ACChange], baseline: ACState? = nil) async -> Bool {
        guard let controller else { return false }
        let previous = baseline ?? state
        let needed = previous.map { current in changes.filter { !Self.matches($0, current) } } ?? changes
        guard !needed.isEmpty else { return true }
        if var optimistic = state {
            for change in needed { Self.apply(change, to: &optimistic) }
            state = optimistic
        }
        commandsInFlight += 1
        do {
            try await controller.apply(needed)
            commandsInFlight -= 1
            await refreshState()
            return true
        } catch {
            commandsInFlight -= 1
            // Num preset, as partes antes da falha já mudaram o ar: desfaz e lê o estado real.
            state = previous
            handleCommandError(error)
            if connection != .invalidToken { await refreshState() }
            return false
        }
    }

    private func handleCommandError(_ error: Error) {
        guard let e = error as? ThinQError else {
            showBanner("O ar recusou o comando.")
            return
        }
        if e.isInvalidToken {
            markInvalidToken()
            return
        }
        switch e {
        case .offline:
            connection = .offline(lastRead: lastRead)
            showBanner("Sem conexão. Confira o estado do ar.")
        case .api(code: "2304", _):
            showBanner("Ligue o ar primeiro.")
        case .api(code: "1222", _):
            showBanner("O ar está sem internet.")
        default:
            showBanner("O ar recusou o comando.")
        }
    }

    /// Mudança que não mudaria nada no estado atual (evita bipe e o erro 2302).
    private static func matches(_ change: ACChange, _ s: ACState) -> Bool {
        switch change {
        case .power(let on): return s.power == on
        case .mode(let m): return s.mode == m
        case .target(let t): return s.target == t
        case .fan(let f): return s.fan == f
        case .swing(let on): return s.swing == on
        case .light(let on): return s.light == on
        case .cancelStart: return s.startAt == nil
        case .cancelStop: return s.stopAt == nil
        case .startAt, .stopAt: return false
        }
    }

    private static func apply(_ change: ACChange, to s: inout ACState) {
        switch change {
        case .power(let on): s.power = on
        case .mode(let m): s.mode = m
        case .target(let t): s.target = t
        case .fan(let f): s.fan = f
        case .swing(let on): s.swing = on
        case .light(let on): s.light = on
        case .startAt(let h): s.startAt = h
        case .stopAt(let h): s.stopAt = h
        case .cancelStart: s.startAt = nil
        case .cancelStop: s.stopAt = nil
        }
    }

    // MARK: - Resfriamento rápido

    private func startQuickCool(_ qc: QuickCool) {
        quickCool = qc
        quickCoolTask?.cancel()
        quickCoolTask = Task { [weak self, clock] in
            while true {
                guard let self, self.quickCool == qc, let s = self.state else { return }
                let wait = qc.nextCheck(state: s)
                do { try await clock.sleep(for: .seconds(wait)) } catch { return }
                guard self.quickCool == qc else { return }
                await self.refreshState()
                guard self.quickCool == qc, let fresh = self.state else { return }
                switch qc.check(state: fresh, now: self.now()) {
                case .keepGoing:
                    continue
                case .finish:
                    self.quickCool = nil
                    await self.perform(qc.finishChanges())
                    return
                case .abandon:
                    self.quickCool = nil
                    return
                }
            }
        }
    }

    /// Ao sair: se o resfriamento rápido está ativo, manda as mudanças de fim
    /// (alvo e ventilação de antes) e espera no máximo `quitTimeout`.
    public func finishQuickCoolBeforeQuit() async {
        guard let qc = quickCool else { return }
        cancelQuickCool()
        // O que terminar primeiro (envio ou prazo) libera a saída; o outro é abandonado.
        let gate = OnceGate()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            Task { @MainActor in
                await self.perform(qc.finishChanges())
                if gate.open() { done.resume() }
            }
            Task { @MainActor [clock] in
                try? await clock.sleep(for: Self.quitTimeout)
                if gate.open() { done.resume() }
            }
        }
    }

    /// Ação manual durante o resfriamento rápido: para sem mandar as mudanças de fim.
    private func cancelQuickCool() {
        quickCool = nil
        quickCoolTask?.cancel()
        quickCoolTask = nil
    }

    // MARK: - Laços

    private var pollInterval: Duration { menuOpen || windowOpen ? Self.openPollInterval : Self.closedPollInterval }

    private func startPolling() {
        pollTask?.cancel()
        pollTask = Task { [weak self, clock] in
            while !Task.isCancelled {
                guard let interval = self?.pollInterval else { return }
                do { try await clock.sleep(for: interval) } catch { return }
                await self?.readNow()
            }
        }
    }

    private func startEnergyLoop() {
        energyTask?.cancel()
        energyTask = Task { [weak self, clock] in
            while !Task.isCancelled {
                do { try await clock.sleep(for: Self.energyInterval) } catch { return }
                await self?.loadEnergy()
            }
        }
    }

    private func stopLoops() {
        pollTask?.cancel()
        pollTask = nil
        energyTask?.cancel()
        energyTask = nil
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

/// Abre uma vez só: o primeiro `open()` devolve `true`.
private final class OnceGate: @unchecked Sendable {
    private let lock = NSLock()
    private var opened = false
    func open() -> Bool { lock.withLock { defer { opened = true }; return !opened } }
}

/// Leva o `TokenStore` para a tarefa fora da thread principal. O Keychain do sistema pode ser
/// usado de qualquer thread, e os Keychains em memória têm trava própria.
private struct TokenStoreBox: @unchecked Sendable { let store: TokenStore }

/// Keychain em memória: o modo demonstração nunca grava no Keychain real.
final class MemoryKeychain: KeychainBackend, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: String] = [:]
    func read(service: String) -> String? { lock.withLock { items[service] } }
    func write(service: String, value: String) throws { lock.withLock { items[service] = value } }
}
