import Foundation
precondition(StrataPhoneAppPolicy.webLink("com.spotify.client")?.absoluteString == "https://open.spotify.com/")
precondition(StrataPhoneAppPolicy.webLink("com.example.game") == nil)
precondition(StrataPhoneAppPolicy.validSchemes(["spotify", "https", "SPOTIFY", "livecontainer2", "bad scheme"]) == ["spotify"])
precondition(StrataPhoneAppPolicy.launchURL(.init(name: "A", target: "My game", shortcut: true))?.absoluteString == "shortcuts://run-shortcut?name=My%20game")
precondition(StrataPhoneAppPolicy.launchURL(.init(name: "A", target: "file:///etc", shortcut: false)) == nil)
print("iPhone app links are right.")
