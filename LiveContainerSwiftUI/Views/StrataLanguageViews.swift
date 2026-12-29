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
    case english = "en", simplified = "zh-Hans", traditional = "zh-Hant", japanese = "ja", korean = "ko", malay = "ms", arabic = "ar"
    case german = "de", spanish = "es", french = "fr", iphone = "iphone"
    static let key = "StrataLanguage"
    var id: String { rawValue }
    /// Each language by its own name, so it can be found from any other.
    var name: String {
        switch self {
        case .english: return "English"
        case .simplified: return "简体中文"
        case .traditional: return "繁體中文"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .malay: return "Bahasa Melayu"
        case .arabic: return "العربية"
        case .german: return "Deutsch"
        case .spanish: return "Español"
        case .french: return "Français"
        case .iphone: return "Same as iPhone".ui
        }
    }
    static var current: Self { LCUtils.appGroupUserDefault.string(forKey: key).flatMap { Self(rawValue: $0) } ?? .english }
    /// For texts and dates. The region stays the iPhone's.
    private(set) static var locale = Locale.current
    /// Arabic is read from right to left. Settings and the pages of a game turn around; the interfaces stay as they are, because
    /// a controller, a swipe and an arranged page have the same left and right in every language.
    static var direction: LayoutDirection {
        let name = current == .iphone ? Bundle.main.preferredLocalizations.first ?? "en" : current.rawValue
        return name.hasPrefix("ar") || name.hasPrefix("he") ? .rightToLeft : .leftToRight
    }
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
    static let english = Bundle.main.path(forResource: "en", ofType: "lproj").flatMap { Bundle(path: $0) }
    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        guard let chosen = Self.chosen else { return super.localizedString(forKey: key, value: value, table: tableName) }
        let text = chosen.localizedString(forKey: key, value: nil, table: tableName)
        // LiveContainer's own texts have a code as their key, so a missing one is taken from English.
        guard text == key, key.hasPrefix("lc.") else { return text }
        return Self.english?.localizedString(forKey: key, value: value, table: tableName) ?? text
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
    func body(content: Content) -> some View { content.environment(\.locale, StrataLanguageChoice.locale).strataUnturned() }
}
extension View {
    /// For a page of text and rows: turned around in Arabic.
    func strataReading() -> some View { environment(\.layoutDirection, StrataLanguageChoice.direction) }
    /// For parts that are arranged or drawn by position, inside such a page.
    func strataUnturned() -> some View { environment(\.layoutDirection, .leftToRight) }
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
