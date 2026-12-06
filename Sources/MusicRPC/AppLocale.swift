import Foundation

enum AppLocale {
    static var countryCode: String {
        Locale.current.region?.identifier.uppercased() ?? "US"
    }
}