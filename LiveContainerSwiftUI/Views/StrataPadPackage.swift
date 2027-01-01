import Foundation

/// A controller layout as one file, with its button pictures, to keep as a preset or hand to someone else.
struct StrataPadPackage: Equatable {
    static let fileType = "omnipad"
    static let mostBytes = 3_000_000, mostPicture = 600_000
    var name: String
    var author: String
    var layout: StrataPadLayout
    /// PNG data by button.
    var pictures: [StrataPadLayout.Part: Data]

    /// A name that is safe as a file name.
    static func safeName(_ text: String) -> String {
        let kept = text.map { $0.isLetter || $0.isNumber || " -_".contains($0) ? $0 : "-" }
        let name = String(kept).trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? "Controller" : String(name.prefix(40))
    }
    func data() throws -> Data {
        var plain = layout
        plain.pictures = [:]; plain.follows = false
        let values: [String: Any] = ["omnipad": 1, "name": name, "author": author, "layout": try plain.data(defaults: plain).base64EncodedString(),
                                     "pictures": Dictionary(uniqueKeysWithValues: pictures.map { ($0.key.rawValue, $0.value.base64EncodedString()) })]
        return try JSONSerialization.data(withJSONObject: values, options: [.sortedKeys])
    }
    init(name: String, author: String, layout: StrataPadLayout, pictures: [StrataPadLayout.Part: Data]) {
        self.name = name; self.author = author; self.layout = layout; self.pictures = pictures
    }
    /// Someone else's file: nothing in it is trusted. File names inside the layout are dropped, and sizes are limited.
    init?(_ data: Data) {
        guard data.count <= Self.mostBytes, let values = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], values["omnipad"] as? Int == 1,
              let packed = (values["layout"] as? String).flatMap({ Data(base64Encoded: $0) }), var layout = StrataPadLayout(packed) else { return nil }
        layout.pictures = [:]; layout.follows = false
        var pictures: [StrataPadLayout.Part: Data] = [:]
        for (key, text) in values["pictures"] as? [String: String] ?? [:] {
            guard let part = StrataPadLayout.Part(rawValue: key), let picture = Data(base64Encoded: text), picture.count <= Self.mostPicture,
                  picture.starts(with: [0x89, 0x50, 0x4e, 0x47]) else { continue }
            pictures[part] = picture
        }
        self.name = Self.safeName(values["name"] as? String ?? "")
        self.author = String((values["author"] as? String ?? "").prefix(40))
        self.layout = layout
        self.pictures = pictures
    }
}
