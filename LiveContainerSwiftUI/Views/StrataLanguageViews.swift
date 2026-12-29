import SwiftUI

// Texts held in a variable. SwiftUI looks up only texts written directly in the code. Names use Text(verbatim:).
extension Text {
    @_disfavoredOverload init(_ text: String) { self.init(verbatim: text.ui) }
}
extension Label where Title == Text, Icon == Image {
    @_disfavoredOverload init(_ text: String, systemImage: String) {
        self.init { Text(verbatim: text.ui) } icon: { Image(systemName: systemImage) }
    }
}

// MARK: The language of Omni

/// Chosen in Settings › Language, apart from the iPhone's. Only Omni's own screens use it; a game never sees it.
enum StrataLanguageChoice: String, CaseIterable, Identifiable {
    case english = "en", simplified = "zh-Hans", traditional = "zh-Hant", iphone = "iphone"
    static let key = "StrataLanguage"
    var id: String { rawValue }
    /// Each language by its own name, so it can be found from any other.
    var name: String {
        switch self {
        case .english: return "English"
        case .simplified: return "简体中文"
        case .traditional: return "繁體中文"
        case .iphone: return "Same as iPhone".ui
        }
    }
    static var current: Self { LCUtils.appGroupUserDefault.string(forKey: key).flatMap { Self(rawValue: $0) } ?? .english }
    /// For texts and dates. The region stays the iPhone's.
    private(set) static var locale = Locale.current
    /// Before the first screen, and when another language is chosen.
    static func apply() {
        let choice = current
        let name = choice == .iphone ? nil : choice.rawValue
        locale = name.map { Locale(identifier: $0 + (Locale.current.regionCode.map { "_" + $0 } ?? "")) } ?? .current
        StrataLanguageBundle.chosen = name.flatMap { Bundle.main.path(forResource: $0, ofType: "lproj") }.flatMap { Bundle(path: $0) }
        if name != nil, !(Bundle.main is StrataLanguageBundle) { object_setClass(Bundle.main, StrataLanguageBundle.self) }
        StrataLanguage.current = StrataLanguage.load(name ?? Bundle.main.preferredLocalizations.first)
    }
}

/// Looks texts up in the chosen language instead of the iPhone's. It exists only in Omni's own process, never in a game.
private final class StrataLanguageBundle: Bundle, @unchecked Sendable {
    static var chosen: Bundle?
    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        guard let chosen = Self.chosen else { return super.localizedString(forKey: key, value: value, table: tableName) }
        return chosen.localizedString(forKey: key, value: value, table: tableName)
    }
}

@MainActor final class StrataLanguageState: ObservableObject {
    static let shared = StrataLanguageState()
    /// The launcher is built anew with each, because titles that are already on screen don't change.
    @Published private(set) var revision = 0
    func choose(_ choice: StrataLanguageChoice, close: @escaping () -> Void) {
        guard choice != .current else { return }
        LCUtils.appGroupUserDefault.set(choice.rawValue, forKey: StrataLanguageChoice.key)
        close()
        // Once Settings is gone.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { StrataLanguageChoice.apply(); self.revision += 1 }
    }
}
private struct StrataLanguageEnvironment: ViewModifier {
    @ObservedObject private var state = StrataLanguageState.shared
    func body(content: Content) -> some View { content.environment(\.locale, StrataLanguageChoice.locale) }
}
extension View {
    /// For the root of everything Omni shows.
    func strataLanguage() -> some View { modifier(StrataLanguageEnvironment()) }
}
extension Date {
    /// A date and time in Omni's language.
    func omni(date: Date.FormatStyle.DateStyle, time: Date.FormatStyle.TimeStyle) -> String {
        formatted(Date.FormatStyle(date: date, time: time, locale: StrataLanguageChoice.locale))
    }
}

struct StrataLanguagePage: View {
    let close: () -> Void
    @State private var choice = StrataLanguageChoice.current
    var body: some View {
        Form {
            Section {
                ForEach(StrataLanguageChoice.allCases) { item in
                    Button { choice = item; StrataLanguageState.shared.choose(item, close: close) } label: {
                        HStack { Text(verbatim: item.name).foregroundStyle(.primary); Spacer(); if item == choice { Image(systemName: "checkmark").foregroundStyle(.blue) } }.contentShape(Rectangle())
                    }.buttonStyle(.strataPlain).accessibilityAddTraits(item == choice ? .isSelected : []).accessibilityIdentifier("language." + item.rawValue)
                }
            } footer: { Text("Only Omni changes. Games and iOS windows, such as sharing, keep their own language.") }
        }.navigationBarTitleDisplayMode(.inline)
    }
}
