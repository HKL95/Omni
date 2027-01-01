import Foundation

enum StrataRefreshExpiry {
    static func decode(_ data: Data) -> (made: Date?, until: Date)? {
        guard data.count < 4_000_000,
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let dictionary = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil) as? [String: Any],
              let until = dictionary["ExpirationDate"] as? Date else { return nil }
        return (dictionary["CreationDate"] as? Date, until)
    }
    /// The file inside the app only changes when Omni is installed again.
    private static let installed: (made: Date?, until: Date)? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url) else { return nil }
        return decode(data)
    }()
    static func installedExpiry() -> Date? {
        let guess = StrataRefreshPolicy.expiry(made: installed?.made, until: installed?.until, lastSuccess: LCUtils.appGroupUserDefault.object(forKey: "StrataRefreshLastSuccess") as? Date)
        // Omni's own refresh knows the date of the signature it installed.
        return StrataRenewedExpiry.current() ?? guess
    }
}
