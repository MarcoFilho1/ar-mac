import Foundation

/// Hora e minuto locais (relógio de parede).
public struct HourMinute: Codable, Hashable, Sendable {
    public let hour: Int
    public let minute: Int

    public init(hour: Int, minute: Int) {
        self.hour = hour
        self.minute = minute
    }

    /// Texto "HH:MM", por exemplo "01:30".
    public var label: String { String(format: "%02d:%02d", hour, minute) }
}
