import Foundation

enum DockMenuLabel: String {
    case open = "Open"
    case options = "Options"
    case showInFinder = "Show in Finder"
    case show = "Show"
    case hide = "Hide"
    case quit = "Quit"
    case keepInDock = "Keep in Dock"
    case removeFromDock = "Remove from Dock"
    case openAtLogin = "Open at Login"

    private static let menuBundle = localizedBundle(for: .main)

    var title: String {
        Self.menuBundle.localizedString(forKey: rawValue, value: rawValue, table: "DockMenu")
    }

    var translations: Set<String> { [rawValue, title] }

    static func localizedBundle(for bundle: Bundle) -> Bundle {
        let localizations = Bundle.preferredLocalizations(from: bundle.localizations, forPreferences: Locale.preferredLanguages)
        guard let language = localizations.first,
              let url = bundle.url(forResource: language, withExtension: "lproj"),
              let localized = Bundle(url: url) else { return bundle }
        return localized
    }
}
