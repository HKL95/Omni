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
