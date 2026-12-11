import Foundation

/// Acha a TV webOS na rede local por SSDP.
public enum TVDiscovery {
    public static let searchTarget = "urn:lge-com:service:webos-second-screen:1"

    static let request = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: \(searchTarget)\r\n\r\n"

    /// Devolve o IP da primeira TV que responde, ou `nil` ao fim do prazo.
    public static func find(timeout: TimeInterval = 3) async -> String? {
        // O `poll` bloqueia: roda numa fila do sistema, fora do pool cooperativo.
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: search(timeout: timeout))
            }
        }
    }

    /// Lê o IP do cabeçalho `LOCATION: http://<ip>:1975/` de uma resposta SSDP.
    static func ip(fromResponse text: String) -> String? {
        for line in text.components(separatedBy: "\r\n") {
            guard let colon = line.firstIndex(of: ":"),
                  line[..<colon].trimmingCharacters(in: .whitespaces).lowercased() == "location" else { continue }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if let host = URL(string: value)?.host, !host.isEmpty { return host }
        }
        return nil
    }

    private static func search(timeout: TimeInterval) -> String? {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return nil }
        defer { Darwin.close(fd) }
        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = in_port_t(1900).bigEndian
        inet_pton(AF_INET, "239.255.255.250", &addr.sin_addr)
        let message = Array(request.utf8)
        let sent = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                sendto(fd, message, message.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard sent == message.count else { return nil }

        let end = Date().addingTimeInterval(timeout)
        var buffer = [UInt8](repeating: 0, count: 2048)
        while true {
            let remaining = end.timeIntervalSinceNow
            guard remaining > 0 else { return nil }
            var pfd = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&pfd, 1, Int32(remaining * 1000))
            if ready < 0, errno == EINTR { continue }
            guard ready > 0 else { return nil }
            let n = recv(fd, &buffer, buffer.count, 0)
            guard n > 0 else { continue }
            if let ip = ip(fromResponse: String(decoding: buffer[0..<n], as: UTF8.self)) { return ip }
        }
    }
}
