import Foundation
import Darwin
import SystemConfiguration

/// Rete a cui è collegata l'interfaccia fisica del Mac.
struct LANInterface: Equatable {
    let name: String
    let index: UInt32
    let address: UInt32
    let mask: UInt32
    let mac: String?
    let gateway: String?
    /// Riconosce la rete: due case diverse possono avere lo stesso indirizzo del router.
    let signature: String?

    var ip: String { LANScanner.string(address) }

    /// Indirizzi da interrogare. Nelle reti molto grandi ci si limita ai 254 vicini al Mac.
    var hosts: [String] {
        let small = ~mask <= 1023
        let m: UInt32 = small ? mask : 0xffff_ff00
        let base = address & m, last = base | ~m
        guard last > base + 1 else { return [] }
        return ((base + 1)..<last).map(LANScanner.string)
    }
}

/// Funzioni di basso livello per trovare i dispositivi della rete locale. Bloccanti: da usare fuori dal thread principale.
enum LANScanner {
    enum ScanError: Error { case notPermitted }

    static func string(_ v: UInt32) -> String { "\(v >> 24).\(v >> 16 & 255).\(v >> 8 & 255).\(v & 255)" }

    static func number(_ ip: String) -> UInt32 {
        var a = in_addr()
        return inet_pton(AF_INET, ip, &a) == 1 ? UInt32(bigEndian: a.s_addr) : 0
    }

    // MARK: - Interfaccia e router

    static func interface(named name: String) -> LANInterface? {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return nil }
        defer { freeifaddrs(list) }
        var address: UInt32?, mask: UInt32?, mac: String?
        var cursor = list
        while let ifa = cursor?.pointee {
            defer { cursor = ifa.ifa_next }
            guard String(cString: ifa.ifa_name) == name, let sa = ifa.ifa_addr else { continue }
            switch Int32(sa.pointee.sa_family) {
            case AF_INET where address == nil:
                address = UnsafeRawPointer(sa).loadUnaligned(as: sockaddr_in.self).sin_addr.s_addr.bigEndian
                mask = ifa.ifa_netmask.map { UnsafeRawPointer($0).loadUnaligned(as: sockaddr_in.self).sin_addr.s_addr.bigEndian }
            case AF_LINK:
                mac = linkAddress(UnsafeRawPointer(sa))
            default: break
            }
        }
        guard let address, let mask, mask != 0, mask != .max, address >> 16 != 0xa9fe else { return nil }
        let router = router(of: name)
        return LANInterface(name: name, index: if_nametoindex(name), address: address, mask: mask, mac: mac,
                            gateway: router?.ip, signature: router?.signature)
    }

    private static func router(of interface: String) -> (ip: String, signature: String)? {
        guard let store = SCDynamicStoreCreate(nil, "DataLeash" as CFString, nil, nil),
              let keys = SCDynamicStoreCopyKeyList(store, "State:/Network/Service/.*/IPv4" as CFString) as? [String] else { return nil }
        for key in keys {
            guard let d = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
                  d["InterfaceName"] as? String == interface, let router = d["Router"] as? String else { continue }
            return (router, d["NetworkSignature"] as? String ?? router)
        }
        return nil
    }

    /// Indirizzo fisico contenuto in un sockaddr_dl.
    private static func linkAddress(_ p: UnsafeRawPointer) -> String? {
        let nameLength = Int(p.load(fromByteOffset: 5, as: UInt8.self))
        let length = Int(p.load(fromByteOffset: 6, as: UInt8.self))
        guard length == 6 else { return nil }
        let bytes = (0..<6).map { p.load(fromByteOffset: 8 + nameLength + $0, as: UInt8.self) }
        guard bytes.contains(where: { $0 != 0 }) else { return nil }
        return bytes.map { String(format: "%02x", $0) }.joined(separator: ":")
    }

    /// Indirizzi IPv4 di questo Mac, su tutte le interfacce (per esempio Ethernet e Wi-Fi insieme).
    static func ownAddresses() -> Set<String> {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var result: Set<String> = [], cursor = list
        while let ifa = cursor?.pointee {
            defer { cursor = ifa.ifa_next }
            guard let sa = ifa.ifa_addr, sa.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            result.insert(string(UnsafeRawPointer(sa).loadUnaligned(as: sockaddr_in.self).sin_addr.s_addr.bigEndian))
        }
        return result
    }

    // MARK: - Ping

    /// Interroga gli indirizzi `rounds` volte e restituisce il tempo di risposta mediano (ms) di chi risponde.
    static func ping(_ hosts: [String], on lan: LANInterface, rounds: Int, wait: TimeInterval) throws -> [String: Double] {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_ICMP)
        guard fd >= 0 else { return [:] }
        defer { close(fd) }
        var index = lan.index
        setsockopt(fd, IPPROTO_IP, IP_BOUND_IF, &index, socklen_t(MemoryLayout<UInt32>.size))
        _ = fcntl(fd, F_SETFL, O_NONBLOCK)
        let id = UInt16.random(in: 1...UInt16.max)
        var samples: [UInt32: [Double]] = [:]
        var refused = 0, sent = 0

        for round in 0..<rounds {
            var sentAt: [UInt32: UInt64] = [:]
            for (i, host) in hosts.enumerated() {
                let ip = number(host)
                var packet = [UInt8](repeating: 0, count: 16)
                packet[0] = 8
                packet[4] = UInt8(id >> 8); packet[5] = UInt8(id & 255)
                packet[7] = UInt8(round)
                let sum = checksum(packet)
                packet[2] = UInt8(sum >> 8); packet[3] = UInt8(sum & 255)
                var to = sockaddr_in()
                to.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
                to.sin_family = sa_family_t(AF_INET)
                to.sin_addr.s_addr = ip.bigEndian
                sentAt[ip] = DispatchTime.now().uptimeNanoseconds
                let n = withUnsafePointer(to: &to) {
                    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
                }
                if n < 0 { if errno == EHOSTUNREACH || errno == EPERM { refused += 1 } } else { sent += 1 }
                // A piccoli gruppi, per non riempire la coda della scheda di rete.
                if i % 16 == 15 { receive(fd, id, round, sentAt, &samples, for: 0.008) }
            }
            if sent == 0 && refused > 0 { throw ScanError.notPermitted }
            receive(fd, id, round, sentAt, &samples, for: wait, expected: hosts.count)
        }
        var result: [String: Double] = [:]
        for (ip, values) in samples { result[string(ip)] = values.sorted()[values.count / 2] }
        return result
    }

    private static func receive(_ fd: Int32, _ id: UInt16, _ round: Int, _ sentAt: [UInt32: UInt64],
                                _ samples: inout [UInt32: [Double]], for seconds: TimeInterval, expected: Int = .max) {
        let end = DispatchTime.now().uptimeNanoseconds + UInt64(seconds * 1e9)
        var buffer = [UInt8](repeating: 0, count: 512)
        while true {
            let now = DispatchTime.now().uptimeNanoseconds
            if now >= end { return }
            var p = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            guard poll(&p, 1, Int32((end - now) / 1_000_000) + 1) > 0 else { return }
            var from = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &from) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, buffer.count, 0, $0, &length) }
            }
            let received = DispatchTime.now().uptimeNanoseconds
            guard n >= 28 else { continue }
            let h = Int(buffer[0] & 15) * 4   // intestazione IP
            guard n >= h + 8, buffer[h] == 0, buffer[h + 7] == UInt8(round),
                  UInt16(buffer[h + 4]) << 8 | UInt16(buffer[h + 5]) == id else { continue }
            let ip = UInt32(bigEndian: from.sin_addr.s_addr)
            guard let start = sentAt[ip], samples[ip, default: []].count <= round else { continue }
            samples[ip, default: []].append(Double(received - start) / 1e6)
            if samples.count >= expected && samples.values.allSatisfy({ $0.count > round }) { return }
        }
    }

    private static func checksum(_ data: [UInt8]) -> UInt16 {
        var sum: UInt32 = 0
        for i in stride(from: 0, to: data.count, by: 2) { sum += UInt32(data[i]) << 8 | UInt32(data[i + 1]) }
        while sum >> 16 != 0 { sum = sum & 0xffff + sum >> 16 }
        return ~UInt16(sum)
    }

    // MARK: - Nomi dal router (DNS inverso)

    /// Chiede al router i nomi che ha assegnato agli indirizzi. Un indirizzo può averne più di uno.
    static func routerNames(_ hosts: [String], gateway: String) -> [String: [String]] {
        guard let fd = udp(timeout: 0.3) else { return [:] }
        defer { close(fd) }
        var to = destination(gateway, 53)
        var pending: [UInt16: String] = [:]
        for (i, host) in hosts.enumerated() {
            let id = UInt16(i + 1)
            pending[id] = host
            var q: [UInt8] = [UInt8(id >> 8), UInt8(id & 255), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0]
            for label in host.split(separator: ".").reversed().map(String.init) + ["in-addr", "arpa"] {
                q.append(UInt8(label.utf8.count)); q += Array(label.utf8)
            }
            q += [0, 0, 12, 0, 1]
            send(fd, q, &to)
        }
        var result: [String: [String]] = [:]
        let end = Date().addingTimeInterval(1.5)
        while !pending.isEmpty && Date() < end {
            guard let (data, from) = receiveDatagram(fd), from == gateway, data.count > 12 else { continue }
            guard let host = pending.removeValue(forKey: UInt16(data[0]) << 8 | UInt16(data[1])) else { continue }
            let names = pointers(data)
            if !names.isEmpty { result[host] = names }
        }
        return result
    }

    static func pointers(_ d: [UInt8]) -> [String] {
        func name(_ start: Int) -> (String, Int)? {
            var labels: [String] = [], i = start, next: Int?, jumps = 0
            while i < d.count {
                let n = Int(d[i])
                if n == 0 { return (labels.joined(separator: "."), next ?? i + 1) }
                if n & 0xc0 == 0xc0 {
                    guard i + 1 < d.count, jumps < 10 else { return nil }
                    if next == nil { next = i + 2 }
                    i = (n & 0x3f) << 8 | Int(d[i + 1]); jumps += 1
                } else {
                    guard i + 1 + n <= d.count else { return nil }
                    labels.append(String(decoding: d[(i + 1)..<(i + 1 + n)], as: UTF8.self)); i += n + 1
                }
            }
            return nil
        }
        guard d.count > 12, let (_, afterName) = name(12) else { return [] }
        var i = afterName + 4, result: [String] = []
        for _ in 0..<(Int(d[6]) << 8 | Int(d[7])) {
            guard let (_, p) = name(i), p + 10 <= d.count else { break }
            let length = Int(d[p + 8]) << 8 | Int(d[p + 9])
            if d[p] == 0, d[p + 1] == 12, let (target, _) = name(p + 10) { result.append(target) }
            i = p + 10 + length
        }
        return result
    }

    // MARK: - UPnP

    /// Dispositivi che si annunciano via UPnP: indirizzo -> pagine di descrizione.
    static func upnpLocations(_ lan: LANInterface) -> [String: Set<String>] {
        guard let fd = udp(timeout: 0.3) else { return [:] }
        defer { close(fd) }
        var from = in_addr(s_addr: lan.address.bigEndian)
        setsockopt(fd, IPPROTO_IP, IP_MULTICAST_IF, &from, socklen_t(MemoryLayout<in_addr>.size))
        var to = destination("239.255.255.250", 1900)
        for target in ["upnp:rootdevice", "urn:schemas-upnp-org:device:InternetGatewayDevice:1", "upnp:rootdevice"] {
            let text = "M-SEARCH * HTTP/1.1\r\nHOST: 239.255.255.250:1900\r\nMAN: \"ssdp:discover\"\r\nMX: 2\r\nST: \(target)\r\n\r\n"
            send(fd, Array(text.utf8), &to)
        }
        var result: [String: Set<String>] = [:]
        let end = Date().addingTimeInterval(2.8)
        while Date() < end {
            guard let (data, ip) = receiveDatagram(fd) else { continue }
            for line in String(decoding: data, as: UTF8.self).components(separatedBy: "\r\n") where line.lowercased().hasPrefix("location:") {
                let url = line.dropFirst(9).trimmingCharacters(in: .whitespaces)
                // Solo pagine sul dispositivo che ha risposto.
                if URL(string: url)?.host == ip, result[ip, default: []].count < 8 { result[ip, default: []].insert(url) }
            }
        }
        return result
    }

    // MARK: - UDP

    private static func udp(timeout: TimeInterval) -> Int32? {
        let fd = socket(AF_INET, SOCK_DGRAM, 0)
        guard fd >= 0 else { return nil }
        var tv = timeval(tv_sec: 0, tv_usec: Int32(timeout * 1e6))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        return fd
    }

    private static func destination(_ ip: String, _ port: UInt16) -> sockaddr_in {
        var a = sockaddr_in()
        a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        a.sin_family = sa_family_t(AF_INET)
        a.sin_port = port.bigEndian
        a.sin_addr.s_addr = number(ip).bigEndian
        return a
    }

    private static func send(_ fd: Int32, _ data: [UInt8], _ to: inout sockaddr_in) {
        _ = withUnsafePointer(to: &to) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sendto(fd, data, data.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
    }

    private static func receiveDatagram(_ fd: Int32) -> ([UInt8], String)? {
        var buffer = [UInt8](repeating: 0, count: 4096)
        var from = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let n = withUnsafeMutablePointer(to: &from) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, buffer.count, 0, $0, &length) }
        }
        return n > 0 ? (Array(buffer[0..<n]), string(UInt32(bigEndian: from.sin_addr.s_addr))) : nil
    }
}
