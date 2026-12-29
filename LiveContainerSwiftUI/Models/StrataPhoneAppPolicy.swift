import Foundation

struct StrataPhoneAppEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var target: String
    var shortcut: Bool
    var bundleIdentifier: String? = nil
}

enum StrataPhoneAppPolicy {
    static func validBundleIdentifier(_ value: String) -> Bool {
        !value.isEmpty && value.count <= 255 && value.contains(".") && value.unicodeScalars.allSatisfy { CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._-").contains($0) }
    }
    /// Keeps plausible custom URL schemes only; never web, file or Strata's own schemes.
    static func validSchemes(_ values: [String]) -> [String] {
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789+-.")
        let blocked: Set<String> = ["http", "https", "file", "data", "javascript", "livecontainer", "itms-services", "sidestore", "mailto", "tel", "sms"]
        var seen = Set<String>()
        return values.filter { value in
            let lower = value.lowercased()
            return !value.isEmpty && value.count <= 64 && value.unicodeScalars.first.map(CharacterSet.letters.contains) == true
                && value.unicodeScalars.allSatisfy(allowed.contains) && !blocked.contains(lower) && !lower.hasPrefix("livecontainer") && seen.insert(lower).inserted
        }.prefix(12).map { $0 }
    }
    /// Web addresses that these apps have registered with Apple to open in the app. iOS follows them without
    /// asking "Open in…?", which it always asks for an app's own link such as spotify://.
    private static let webLinks: [String: String] = [
        "com.google.ios.youtube": "https://www.youtube.com/",
        "com.google.ios.youtubemusic": "https://music.youtube.com/",
        "com.spotify.client": "https://open.spotify.com/",
        "com.burbn.instagram": "https://www.instagram.com/",
        "com.netflix.Netflix": "https://www.netflix.com/browse/",
        "com.hammerandchisel.discord": "https://discord.com/app",
        "com.zhiliaoapp.musically": "https://www.tiktok.com/",
        "com.ss.iphone.ugc.Ame": "https://www.tiktok.com/",
        "com.atebits.Tweetie2": "https://x.com/home",
        "com.reddit.Reddit": "https://www.reddit.com/",
        "com.facebook.Facebook": "https://www.facebook.com/",
        "tv.twitch": "https://www.twitch.tv/home",
        "ph.telegra.Telegraph": "https://t.me/",
        "com.valvesoftware.Steam": "https://store.steampowered.com/"
    ]
    static func webLink(_ bundleIdentifier: String) -> URL? { webLinks[bundleIdentifier].flatMap(URL.init(string:)) }
    static func launchURL(_ entry: StrataPhoneAppEntry) -> URL? {
        guard entry.bundleIdentifier == nil else { return nil }
        let target = entry.target.trimmingCharacters(in: .whitespacesAndNewlines)
        if entry.shortcut {
            guard !target.isEmpty else { return nil }
            var url = URLComponents(); url.scheme = "shortcuts"; url.host = "run-shortcut"
            url.queryItems = [URLQueryItem(name: "name", value: target)]
            return url.url
        }
        guard let url = URL(string: target), let scheme = url.scheme?.lowercased(),
              !["file", "data", "javascript", "livecontainer", "itms-services"].contains(scheme) else { return nil }
        return url
    }
}
