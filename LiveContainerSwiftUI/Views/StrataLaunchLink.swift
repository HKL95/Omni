import Foundation

/// omni://launch?bundleId=com.example.game opens a game. Add &jit=true to start it with JIT.
struct StrataLaunchLink: Equatable {
    var bundle: String
    var jit = false
    init(bundle: String, jit: Bool = false) { self.bundle = bundle; self.jit = jit }
    init?(_ url: URL) {
        guard url.scheme?.lowercased() == "omni", url.host?.lowercased() == "launch",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else { return nil }
        func value(_ name: String) -> String? { items.first { $0.name.lowercased() == name }?.value }
        guard let bundle = value("bundleid")?.trimmingCharacters(in: .whitespaces), !bundle.isEmpty else { return nil }
        self.bundle = bundle; jit = value("jit")?.lowercased() == "true"
    }
    var text: String {
        var parts = URLComponents(); parts.scheme = "omni"; parts.host = "launch"
        parts.queryItems = [URLQueryItem(name: "bundleId", value: bundle)] + (jit ? [URLQueryItem(name: "jit", value: "true")] : [])
        return parts.string ?? ""
    }
}
