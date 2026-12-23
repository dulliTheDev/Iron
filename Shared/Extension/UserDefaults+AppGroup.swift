import Foundation

extension UserDefaults {
    static let sharedPreferences: UserDefaults? = FileManager.appGroupIdentifier.flatMap {
        UserDefaults(suiteName: $0)
    }
    static let appGroup: UserDefaults = sharedPreferences ?? .standard
}
