import Foundation

/// Returns the localized string for `key` from `Localizable.strings`, formatted with `args`.
///
/// Keys live in `Resources/Localization/<lang>.lproj/Localizable.strings`; English is the
/// development language. `Tools/check-localizations.sh` verifies every key used here exists
/// in every language.
func L(_ key: String, _ args: CVarArg...) -> String {
    let format = Bundle.main.localizedString(forKey: key, value: nil, table: nil)
    return args.isEmpty ? format : String(format: format, locale: .current, arguments: args)
}
