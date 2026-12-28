import Foundation

/// How the VPN that leads back to this iPhone is recognised and asked to connect.
enum StrataTunnel {
    /// LocalDevVPN connects, then opens `omni://`, which only brings Omni back.
    static let link = URL(string: "localdevvpn://enable?scheme=omni")!
    /// The person's own Shortcut, which can connect any VPN. It comes back whether it worked or not.
    static let shortcut = URL(string: "shortcuts://x-callback-url/run-shortcut?name=Omni%20VPN&x-success=omni%3A%2F%2Fvpn&x-cancel=omni%3A%2F%2Fvpn&x-error=omni%3A%2F%2Fvpn")!
    /// The address in the tunnel file Omni and SideStore make for WireGuard.
    static let wireGuard = "10.7.0.10"
    /// The device address set up for JIT, without what may follow it.
    static func device(_ saved: String?) -> String {
        let text = (saved ?? "").trimmingCharacters(in: .whitespaces).components(separatedBy: "/")[0]
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts.allSatisfy { UInt8($0) != nil } ? text : "10.7.0.1"
    }
    /// Its tunnel has an address beside the device address set up for JIT, 10.7.0.1 unless changed.
    static func matches(name: String, address: String, device: String) -> Bool {
        guard name.lowercased().hasPrefix("utun") else { return false }
        if address.hasPrefix("10.7.") { return true }
        let parts = device.trimmingCharacters(in: .whitespaces).components(separatedBy: "/")[0].split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4, parts.allSatisfy({ UInt8($0) != nil }) else { return false }
        return address.hasPrefix(parts.prefix(3).joined(separator: ".") + ".")
    }
}
