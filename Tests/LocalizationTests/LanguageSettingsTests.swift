import Foundation
import Observation
import Testing
@testable import Localization

@Suite struct LanguageSettingsTests {
    private final class Box<Value>: @unchecked Sendable { var value: Value; init(_ value: Value) { self.value = value } }

    @Test(arguments: [(["ja-JP", "en-US"], AppLanguage.japanese), (["ja"], .japanese), (["en-US", "ja-JP"], .english),
                      (["fr-FR", "ja-JP"], .english), (["zh-Hans-JP"], .english), ([], .japanese)])
    func onlyAJapaneseSystemIsJapanese(_ preferred: [String], _ expected: AppLanguage) {
        #expect(AppLanguage.system(preferred: preferred) == expected)
        #expect(LanguageChoice.automatic.language(preferred: preferred) == expected)
        #expect(LanguageChoice.japanese.language(preferred: preferred) == .japanese)
        #expect(LanguageChoice.english.language(preferred: preferred) == .english)
    }

    @Test func theChoiceIsKeptAndRestored() {
        let saved = Box<[String]>([])
        let settings = LanguageSettings(stored: nil, preferred: ["ja-JP"]) { saved.value.append($0.rawValue) }
        #expect(settings.choice == .automatic && settings.language == .japanese)
        settings.choose(.english)
        #expect(settings.choice == .english && settings.language == .english && saved.value == ["en"])
        let next = LanguageSettings(stored: saved.value.last, preferred: ["ja-JP"]) { _ in }
        #expect(next.choice == .english && next.language == .english)
        next.choose(.automatic)
        #expect(next.language == .japanese)
        #expect(LanguageSettings(stored: "??", preferred: ["de"]) { _ in }.choice == .automatic)
    }

    @Test func adoptingDoesNotSave() {
        let saved = Box(0)
        let settings = LanguageSettings(stored: nil, preferred: ["ja"]) { _ in saved.value += 1 }
        settings.adopt(.english)
        #expect(settings.language == .english && saved.value == 0)
    }

    @Test func aChangeIsObserved() {
        let settings = LanguageSettings(stored: nil, preferred: ["ja"]) { _ in }
        let changes = Box(0)
        withObservationTracking { _ = settings.language } onChange: { changes.value += 1 }
        settings.choose(.english)
        #expect(changes.value == 1)
    }

    @Test func songsAreCountedInBothLanguages() {
        LanguageSettings.$taskLanguage.withValue(.english) {
            #expect([0, 1, 2].map(songCount) == ["0 songs", "1 song", "2 songs"])
        }
        LanguageSettings.$taskLanguage.withValue(.japanese) { #expect(songCount(1) == "1曲") }
    }
}
