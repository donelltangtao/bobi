import Foundation
import Speech

// MARK: - The language you speak, and the model it takes
//
// Settings → Dictation starts with one choice, "I speak": it picks the model for dictation and
// for the Notetaker (Paraformer for Mandarin, Parakeet for English and 24 other European
// languages, the Mac's recognizer for the rest), and offers its download. The engines and where
// models come from stay under Advanced.

enum SpeechLanguage {
    static let key = "bobi.speech.language"

    /// Mandarin Chinese: Paraformer.
    static let chinese = "zh"

    /// The model for a language code ("zh", "fr", "ja"…). Pure; checked by SpeechLanguageTests.
    static func model(for code: String) -> FlowEngine {
        if code == chinese { return .paraformer }
        return FlowEngine.parakeetLanguages.contains(code) ? .parakeet : .apple
    }

    /// The language code of an identifier: "zh-Hant-TW" → "zh", "en-US" → "en".
    static func code(of identifier: String) -> String {
        Locale(identifier: identifier).language.languageCode?.identifier ?? String(identifier.prefix(2))
    }

    /// The Mac's first language.
    static var systemCode: String {
        let first = (CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication,
                                            kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String])?.first
            ?? Locale.preferredLanguages.first ?? "en"
        return code(of: first)
    }

    /// The language chosen, or the Mac's until one is.
    static var current: String {
        UserDefaults.standard.string(forKey: key) ?? systemCode
    }

    /// What the picker offers: Mandarin, then Parakeet's languages and the Mac recognizer's,
    /// by name.
    static var choices: [String] {
        var codes = FlowEngine.parakeetLanguages
        for locale in SFSpeechRecognizer.supportedLocales() {
            codes.insert(code(of: locale.identifier))
        }
        codes.remove(chinese)
        let sorted = codes.sorted { name($0).localizedCaseInsensitiveCompare(name($1)) == .orderedAscending }
        return [chinese] + sorted
    }

    static func name(_ code: String) -> String {
        if code == chinese { return String(localized: "speech.language.mandarin") }
        let name = Locale.current.localizedString(forLanguageCode: code) ?? code
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// About how much a model's download weighs, in MB (with the Notetaker's diarizer).
    static func downloadMB(_ engine: FlowEngine) -> Int {
        switch engine {
        case .paraformer: return 230
        case .parakeet: return 620
        case .apple: return 0
        }
    }
}
