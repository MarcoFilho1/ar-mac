import Foundation

/// Liga a TV pela rede (pacote mágico UDP, porta 9, broadcast).
public enum WakeOnLAN {
    /// 6 × 0xFF seguidos de 16 cópias do MAC. `nil` se o MAC for inválido.
    public static func packet(mac: String) -> Data? {
        let parts = mac.split(whereSeparator: { $0 == ":" || $0 == "-" })
        guard parts.count == 6 else { return nil }
        var bytes: [UInt8] = []
        for part in parts {
            guard part.count == 2, let b = UInt8(part, radix: 16) else { return nil }
            bytes.append(b)
        }
        var data = Data(repeating: 0xFF, count: 6)
        for _ in 0..<16 { data.append(contentsOf: bytes) }
        return data
    }

    /// Envia o pacote para cada MAC, em 3 rodadas com 0,1 s entre elas.
    /// Devolve `true` se ao menos um envio saiu.
    @discardableResult
    public static func send(macs: [String]) async -> Bool {
        let packets = macs.compactMap(packet(mac:))
        guard !packets.isEmpty else { return false }
        var sentAny = false
        for round in 0..<3 {
            if round > 0 { try? await Task.sleep(for: .milliseconds(100)) }
            for p in packets where broadcast(p) { sentAny = true }
        }
        return sentAny
    }

    private static func broadcast(_ payload: Data) -> Bool {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(9).bigEndian
        addr.sin_addr.s_addr = INADDR_BROADCAST
        let sent = payload.withUnsafeBytes { buf in
            withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(fd, buf.baseAddress, buf.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
        return sent == payload.count
    }
}
