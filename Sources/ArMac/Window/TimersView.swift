import ArMacCore
import SwiftUI

/// Timers (spec §6.2.2, sem timer de sono — R11): horário único e "desligar daqui a".
struct TimersView: View {
    let model: AppModel
    @State private var startTime = Self.date(hour: 6, minute: 30)
    @State private var stopTime = Self.date(hour: 23, minute: 0)
    @State private var picked: Int?

    private var state: ACState? { model.state }

    var body: some View {
        SectionScroll {
            SectionHeader(title: "Timers", subtitle: "O próprio ar guarda estes horários. Funcionam com o Mac desligado.")
            HStack(alignment: .top, spacing: 12) {
                onceCard
                quickCard
            }
            .fixedSize(horizontal: false, vertical: true)
            .disabled(state == nil)
            note.padding(.top, 12)
        }
        .onAppear(perform: syncFromState)
        .onChange(of: state?.startAt) { syncFromState() }
        .onChange(of: state?.stopAt) { syncFromState() }
        // Mudou o horário com a chave ligada: envia 1 s depois do último ajuste.
        .task(id: startTime) { await sendIfChanged(start: true) }
        .task(id: stopTime) { await sendIfChanged(start: false) }
    }

    // MARK: - Horário único

    private var onceCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 0) {
                Text("Horário único").font(.system(size: 13, weight: .semibold)).padding(.bottom, 4)
                CardRow(label: "Ligar às") {
                    timeControl($startTime, isOn: Binding(
                        get: { state?.startAt != nil },
                        set: { model.setStart($0 ? Self.hourMinute(startTime) : nil) }))
                }
                CardRow(label: "Desligar às", divider: false) {
                    timeControl($stopTime, isOn: Binding(
                        get: { state?.stopAt != nil },
                        set: { model.setStop($0 ? Self.hourMinute(stopTime) : nil) }))
                }
                Text("Vale uma vez. Depois de acontecer, desliga sozinho.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .padding(.top, 6)
            }
        }
    }

    private func timeControl(_ time: Binding<Date>, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 10) {
            DatePicker("Horário", selection: time, displayedComponents: .hourAndMinute)
                .datePickerStyle(.field)
                .labelsHidden()
                .environment(\.locale, Locale(identifier: "pt_BR"))
                .fixedSize()
            Toggle("Ativo", isOn: isOn)
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }

    // MARK: - Desligar daqui a

    private var quickCard: some View {
        Card {
            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: 0) {
                    Text("Desligar daqui a…").font(.system(size: 13, weight: .semibold))
                    HStack(spacing: 6) {
                        ForEach(TimerPlanner.quickOptions, id: \.self) { minutes in
                            quickButton(minutes, now: context.date)
                        }
                    }
                    .padding(.vertical, 12)
                    pickedText(now: context.date)
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    CardRow(label: "Timer marcado", divider: false) {
                        HStack(spacing: 10) {
                            Text(MenuText.timerText(state) ?? "Nenhum").foregroundStyle(.secondary)
                            Button("Cancelar", action: cancel)
                                .disabled(MenuText.timerText(state) == nil)
                        }
                    }
                    .padding(.top, 8)
                }
            }
        }
    }

    @ViewBuilder private func quickButton(_ minutes: Int, now: Date) -> some View {
        let button = Button {
            picked = minutes
            model.stopIn(minutes: minutes)
        } label: {
            Text(TimerPlanner.optionTitle(minutes)).fixedSize()
        }
        .help("Desligar às " + TimerPlanner.stopTime(afterMinutes: minutes, now: now, calendar: .current).label)
        if picked == minutes {
            button.buttonStyle(.bordered).tint(.accentColor)
        } else {
            button.buttonStyle(.bordered)
        }
    }

    /// "1 h 30 → o app marca desligar às 14:28 no ar."
    private func pickedText(now: Date) -> Text {
        let minutes = picked ?? 90
        let at = TimerPlanner.stopTime(afterMinutes: minutes, now: now, calendar: .current).label
        let bold = Text("desligar às \(at)").bold().foregroundColor(.primary)
        return Text("\(TimerPlanner.optionTitle(minutes)) → o app marca \(bold) no ar.")
    }

    // MARK: - Aviso

    private var note: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
            Text("Programação que repete (ex.: todo dia às 22h) fica no app LG ThinQ do celular. A LG não deixa outros apps criarem esse tipo.")
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.system(size: 12))
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.yellow.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .strokeBorder(Color.yellow.opacity(0.35), lineWidth: 0.5))
    }

    // MARK: - Ações

    private func cancel() {
        picked = nil
        if state?.stopAt != nil { model.setStop(nil) }
        if state?.startAt != nil { model.setStart(nil) }
    }

    private func syncFromState() {
        if let s = state?.startAt { startTime = Self.date(hour: s.hour, minute: s.minute) }
        if let s = state?.stopAt { stopTime = Self.date(hour: s.hour, minute: s.minute) }
    }

    private func sendIfChanged(start: Bool) async {
        do { try await Task.sleep(for: .seconds(1)) } catch { return }
        let wanted = Self.hourMinute(start ? startTime : stopTime)
        if start, let current = state?.startAt, current != wanted { model.setStart(wanted) }
        if !start, let current = state?.stopAt, current != wanted { model.setStop(wanted) }
    }

    private static func date(hour: Int, minute: Int) -> Date {
        Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: Date()) ?? Date()
    }

    private static func hourMinute(_ date: Date) -> HourMinute {
        let c = Calendar.current.dateComponents([.hour, .minute], from: date)
        return HourMinute(hour: c.hour ?? 0, minute: c.minute ?? 0)
    }
}
