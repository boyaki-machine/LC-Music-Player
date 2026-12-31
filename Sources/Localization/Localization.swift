import Foundation
import Observation

/// The languages of the app's own text.
public enum AppLanguage: String, CaseIterable, Sendable {
    case japanese = "ja", english = "en"

    /// Japanese when it is the first language of the system, English for every other.
    public static func system(preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
        guard let first = preferred.first else { return .japanese }
        return Locale.Language(identifier: first).languageCode == .japanese ? .japanese : .english
    }
}

/// What the listener chose in the settings.
public enum LanguageChoice: String, CaseIterable, Sendable {
    case automatic, japanese = "ja", english = "en"

    public func language(preferred: [String] = Locale.preferredLanguages) -> AppLanguage {
        switch self {
        case .automatic: .system(preferred: preferred)
        case .japanese: .japanese
        case .english: .english
        }
    }
}

/// The language in use. Any thread may read it, as errors describe themselves where they occur.
/// A SwiftUI body that calls `localized` observes it, so a change redraws the text at once.
public final class LanguageSettings: Observable, @unchecked Sendable {
    public static let preferenceKey = "appLanguage"
    public static let shared = LanguageSettings(
        stored: initialChoice,
        save: { UserDefaults.standard.set($0.rawValue, forKey: preferenceKey) })

    /// The language of one task and its children, for tests that must not change the shared one.
    @TaskLocal static var taskLanguage: AppLanguage?

    private let registrar = ObservationRegistrar()
    private let lock = NSLock()
    private var storedChoice: LanguageChoice
    private var storedLanguage: AppLanguage
    private let preferred: [String]
    private let save: @Sendable (LanguageChoice) -> Void

    /// An unknown stored value means automatic.
    public init(stored: String?, preferred: [String] = Locale.preferredLanguages, save: @escaping @Sendable (LanguageChoice) -> Void) {
        let choice = stored.flatMap(LanguageChoice.init(rawValue:)) ?? .automatic
        storedChoice = choice; storedLanguage = choice.language(preferred: preferred)
        self.preferred = preferred; self.save = save
    }

    private static var initialChoice: String? {
        #if DEBUG
        // The tests compare Japanese text, whatever the language of the machine.
        if let language = ProcessInfo.processInfo.environment["LCMP_TEST_LANGUAGE"] { return language }
        #endif
        return UserDefaults.standard.string(forKey: preferenceKey)
    }

    public var choice: LanguageChoice {
        registrar.access(self, keyPath: \.choice)
        return lock.withLock { storedChoice }
    }
    public var language: AppLanguage {
        registrar.access(self, keyPath: \.language)
        return lock.withLock { storedLanguage }
    }

    /// Changes the language and keeps the choice for the next launch.
    public func choose(_ choice: LanguageChoice) {
        adopt(choice)
        save(choice)
    }
    /// Changes the language of this process only: the widgets follow the app's choice.
    public func adopt(_ choice: LanguageChoice) {
        guard lock.withLock({ storedChoice }) != choice else { return }
        registrar.withMutation(of: self, keyPath: \.choice) {
            registrar.withMutation(of: self, keyPath: \.language) {
                lock.withLock { storedChoice = choice; storedLanguage = choice.language(preferred: preferred) }
            }
        }
    }
}

/// The text in the language in use. Both languages stand side by side, so none can be left out.
public func localized(_ japanese: @autoclosure () -> String, _ english: @autoclosure () -> String) -> String {
    switch LanguageSettings.taskLanguage ?? LanguageSettings.shared.language {
    case .japanese: japanese()
    case .english: english()
    }
}

/// "3曲", "1 song", "3 songs".
public func songCount(_ count: Int) -> String {
    localized("\(count)曲", count == 1 ? "1 song" : "\(count) songs")
}
