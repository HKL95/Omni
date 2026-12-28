import Foundation

/// How LocalDevVPN is recognised and asked to connect.
enum StrataTunnel {
    /// It connects, then opens `omni://`, which only brings Omni back.
    static let link = URL(string: "localdevvpn://enable?scheme=omni")!
    /// Its tunnel has an address beside the device address set up for JIT, 10.7.0.1 unless changed.
    static func matches(name: String, address: String, device: String) -> Bool {
        guard name.lowercased().hasPrefix("utun") else { return false }
        if address.hasPrefix("10.7.") { return true }
        let parts = device.trimmingCharacters(in: .whitespaces).components(separatedBy: "/")[0].split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) else { return false }
        return address.hasPrefix(parts.prefix(3).joined(separator: ".") + ".")
    }
}
