import Foundation
import Darwin

/// Riconosce le destinazioni nella stessa rete del Mac (stessa sottorete IPv4 o stesso prefisso IPv6),
/// per esempio un NAS raggiunto con il suo indirizzo IPv6 pubblico: non è traffico internet.
final class LocalNetwork {
    static let shared = LocalNetwork()

    private struct Net4 { let address: UInt32; let mask: UInt32 }
    private struct Net6 { let address: [UInt8]; let prefix: Int }

    private var nets4: [Net4] = []
    private var nets6: [Net6] = []
    private var refreshedAt = Date.distantPast
    private let lock = NSLock()

    func isOnLink(_ host: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if Date().timeIntervalSince(refreshedAt) > 30 { refresh() }

        let plain = host.split(separator: "%").first.map(String.init) ?? host
        var a4 = in_addr()
        if inet_pton(AF_INET, plain, &a4) == 1 {
            return matches4(UInt32(bigEndian: a4.s_addr))
        }
        var a6 = in6_addr()
        if inet_pton(AF_INET6, plain, &a6) == 1 {
            let bytes = withUnsafeBytes(of: &a6) { Array($0) }
            // Indirizzo IPv4 mappato (::ffff:a.b.c.d)
            if bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xff && bytes[11] == 0xff {
                let v = UInt32(bytes[12]) << 24 | UInt32(bytes[13]) << 16 | UInt32(bytes[14]) << 8 | UInt32(bytes[15])
                return matches4(v)
            }
            return nets6.contains { net in Self.samePrefix(bytes, net.address, net.prefix) }
        }
        return false
    }

    private func matches4(_ v: UInt32) -> Bool {
        nets4.contains { ($0.address & $0.mask) == (v & $0.mask) }
    }

    private func refresh() {
        refreshedAt = Date()
        var n4: [Net4] = []
        var n6: [Net6] = []
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0, let first = list else { return }
        defer { freeifaddrs(list) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ifa = cursor?.pointee {
            defer { cursor = ifa.ifa_next }
            let flags = Int32(ifa.ifa_flags)
            // Solo interfacce fisiche attive: niente loopback né tunnel VPN (punto-punto).
            guard flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0, flags & IFF_POINTOPOINT == 0,
                  let addr = ifa.ifa_addr, let mask = ifa.ifa_netmask else { continue }
            let name = String(cString: ifa.ifa_name)
            if name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") { continue }

            switch Int32(addr.pointee.sa_family) {
            case AF_INET:
                let a = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
                let m = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { UInt32(bigEndian: $0.pointee.sin_addr.s_addr) }
                if m != 0 && m != .max { n4.append(Net4(address: a, mask: m)) }
            case AF_INET6:
                var a6 = addr.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
                var m6 = mask.withMemoryRebound(to: sockaddr_in6.self, capacity: 1) { $0.pointee.sin6_addr }
                let bytes = withUnsafeBytes(of: &a6) { Array($0) }
                let maskBytes = withUnsafeBytes(of: &m6) { Array($0) }
                let prefix = maskBytes.reduce(0) { $0 + $1.nonzeroBitCount }
                // Link-local e ULA sono già escluse dalle regole del filtro.
                if bytes[0] == 0xfe && bytes[1] & 0xc0 == 0x80 { continue }
                if prefix > 0 && prefix < 128 { n6.append(Net6(address: bytes, prefix: prefix)) }
            default:
                break
            }
        }
        nets4 = n4
        nets6 = n6
    }

    private static func samePrefix(_ a: [UInt8], _ b: [UInt8], _ prefix: Int) -> Bool {
        var bits = prefix
        var i = 0
        while bits > 0 && i < 16 {
            let take = min(bits, 8)
            let mask: UInt8 = take == 8 ? 0xff : UInt8(0xff << (8 - take))
            if a[i] & mask != b[i] & mask { return false }
            bits -= take
            i += 1
        }
        return true
    }
}
