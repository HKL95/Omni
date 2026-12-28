import Foundation

func check(_ value: Bool, _ name: String) { if !value { print("failed: " + name); exit(1) } }
check(StrataTunnel.matches(name: "utun4", address: "10.7.0.0", device: "10.7.0.1"), "LocalDevVPN")
check(StrataTunnel.matches(name: "utun4", address: "192.168.77.2", device: "192.168.77.1/32"), "an address of its own")
check(!StrataTunnel.matches(name: "utun4", address: "10.8.0.2", device: "10.7.0.1"), "another VPN")
check(!StrataTunnel.matches(name: "en0", address: "10.7.0.5", device: "10.7.0.1"), "Wi-Fi with the same numbers")
check(!StrataTunnel.matches(name: "utun4", address: "1.2.3.4", device: "") && !StrataTunnel.matches(name: "utun4", address: "1.2.3.4", device: "1.2.x.4"), "no usable address")
check(StrataTunnel.link.absoluteString == "localdevvpn://enable?scheme=omni", "link")
check(StrataTunnel.device(nil) == "10.7.0.1" && StrataTunnel.device("192.168.77.1/32") == "192.168.77.1" && StrataTunnel.device("10.7.0") == "10.7.0.1", "device address")
let words = URLComponents(url: StrataTunnel.shortcut, resolvingAgainstBaseURL: false)?.queryItems ?? []
check(words.map(\.name) == ["name", "x-success", "x-cancel", "x-error"] && words[0].value == "Omni VPN" && words[1].value == "omni://vpn", "shortcut")
print("PASS tunnel")
