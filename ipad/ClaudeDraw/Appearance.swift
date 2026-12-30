import SwiftUI

/// Light or dark, as the user chose in the app.
enum Appearance: String, CaseIterable {
    case automatic = "Same as iPad", light = "Light", dark = "Dark"

    static let key = "appearance"

    /// What the user sees now, also when the app follows the iPad.
    @MainActor static var isDark: Bool {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.first?.traitCollection.userInterfaceStyle == .dark
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .automatic: return .unspecified
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// A tap switches between light and dark. A long press offers all choices.
struct AppearanceButton: View {
    @AppStorage(Appearance.key) private var appearance = Appearance.automatic
    @Environment(\.colorScheme) private var current

    var body: some View {
        let isDark = current == .dark
        Menu {
            Picker("Appearance", selection: $appearance) {
                ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
        } label: {
            Label(isDark ? "Light mode" : "Dark mode", systemImage: isDark ? "sun.max" : "moon")
        } primaryAction: {
            appearance = isDark ? .light : .dark
        }
    }
}

/// Applies the choice to the whole window. SwiftUI's preferredColorScheme does not always go back to automatic.
struct AppearanceSetter: UIViewRepresentable {
    @AppStorage(Appearance.key) private var appearance = Appearance.automatic

    func makeUIView(context: Context) -> Setter { Setter() }
    func updateUIView(_ view: Setter, context: Context) { view.style = appearance.style }

    final class Setter: UIView {
        var style = UIUserInterfaceStyle.unspecified {
            didSet { window?.overrideUserInterfaceStyle = style }
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            window?.overrideUserInterfaceStyle = style
        }
    }
}
