import Foundation

/// Liga a TV pela rede (pacote mágico UDP, porta 9, broadcast).
public enum WakeOnLAN {
    /// 6 × 0xFF seguidos de 16 cópias do MAC. `nil` se o MAC for inválido.
    public static func packet(mac: String) -> Data? {
        let parts = mac.split(separator: ":", omittingEmptySubsequences: false).count == 6
            ? mac.split(separator: ":", omittingEmptySubsequences: false)
            : mac.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 6 else { return nil }
        var bytes: [UInt8] = []
        for part in parts {
            guard part.count == 2, part.allSatisfy(\.isHexDigit), let b = UInt8(part, radix: 16) else { return nil }
            bytes.append(b)
        }
        var data = Data(repeating: 0xFF, count: 6)
        for _ in 0..<16 { data.append(contentsOf: bytes) }
        return data
    }

    /// Envia o pacote para cada MAC, em 3 rodadas com 0,1 s entre elas, para o broadcast
    /// geral e para o broadcast de cada interface IPv4 ativa. Devolve `true` se ao menos um envio saiu.
    @discardableResult
    public static func send(macs: [String]) async -> Bool {
        let packets = macs.compactMap(packet(mac:))
        guard !packets.isEmpty else { return false }
        let targets = broadcastTargets()
        var sentAny = false
        for round in 0..<3 {
            if round > 0 { try? await Task.sleep(for: .milliseconds(100)) }
            for p in packets {
                for target in targets where broadcast(p, to: target) { sentAny = true }
            }
        }
        return sentAny
    }

    /// 255.255.255.255 e o broadcast de cada interface IPv4 ativa, sem loopback (ordem de rede).
    static func broadcastTargets() -> [in_addr_t] {
        var targets: [in_addr_t] = [INADDR_BROADCAST]
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return targets }
        defer { freeifaddrs(list) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            defer { cursor = entry.pointee.ifa_next }
            let flags = Int32(entry.pointee.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, flags & IFF_BROADCAST != 0,
                  let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == sa_family_t(AF_INET),
                  let dst = entry.pointee.ifa_dstaddr, dst.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let value = dst.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr.s_addr }
            if value != 0, !targets.contains(value) { targets.append(value) }
        }
        return targets
    }

    private static func broadcast(_ payload: Data, to target: in_addr_t) -> Bool {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return false }
        defer { Darwin.close(fd) }
        var yes: Int32 = 1
        guard setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size)) == 0 else {
            return false
        }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(9).bigEndian
        addr.sin_addr.s_addr = target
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
