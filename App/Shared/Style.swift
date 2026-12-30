import StatKit
import SwiftUI

extension Side {
    /// Red for the home view's team, blue for the other, on every screen.
    var color: Color { self == .us ? .accentColor : Color("TheirColor") }
}

extension Double {
    var oneDecimal: String { formatted(.number.precision(.fractionLength(1))) }
}

extension Optional where Wrapped == Double {
    /// A dash when there were no attempts.
    var percentText: String { map { "\($0.oneDecimal)%" } ?? "–" }
}

/// A plain rounded panel.
struct Panel<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
            }
            content
        }
        .padding()
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 14))
    }
}
