import Foundation

func check(_ value: Bool, _ name: String) { if !value { print("failed: " + name); exit(1) } }
func hex(_ bytes: [UInt8]) -> String { bytes.map { String(format: "%02x", $0) }.joined() }
check(hex(StrataBlake2s.hash([UInt8]("abc".utf8))) == "508c5e8c327c14e2e1a72ba34eeb452f37458b209ed63a294d999b4c86675982", "RFC 7693 abc")
check(hex(StrataBlake2s.hash([])) == "69217a3079908094e11121d042354a7c1f55b6482ca1a51e1b250dfd1ed0eef9", "nothing")
let key = [UInt8](0..<32)
check(hex(StrataBlake2s.hash([], key: key)) == "48a8997da407876b3d79c0d92325ad3b89cbb754d86ab71aee047ad345fd2c49", "with a key")
check(hex(StrataBlake2s.hash([UInt8](0..<64), key: key)) == "8975b0577fd35566d750b362b0897a26c399136df07bababbde6203ff2954ed4", "a whole block")
let file = StrataWireGuardPeer.file(device: "10.7.0.1")
check(file.contains("AllowedIPs = 10.7.0.1/32\n") && file.contains("Endpoint = 127.0.0.1:51820\n"), "file")
check(StrataWireGuardPeer() != nil, "keys")
var peer = StrataWireGuardPeer()!
check(peer.answer([UInt8](repeating: 1, count: 148)) == nil && peer.answer([]) == nil && peer.answer([4, 0, 0, 0] + [UInt8](repeating: 9, count: 60)) == nil, "nonsense")
if CommandLine.arguments.contains("serve") { check(StrataLoopback.shared.start(), "socket"); print("ready"); fflush(stdout); RunLoop.main.run() }
check(StrataLoopback.shared.start(port: 51899), "listens"); check(StrataLoopback.shared.start(port: 51899), "starts over"); StrataLoopback.shared.stop()
print("PASS wireguard")
