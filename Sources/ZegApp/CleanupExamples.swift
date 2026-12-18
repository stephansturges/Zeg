import Foundation
import ZegCore

struct CleanupExample: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let original: String
    let cleaned: String
    let note: String
}

/// Fixed educational copy. Rendering these examples cannot prepare or invoke a
/// model because the values have no runtime dependency or callback.
enum CleanupExamples {
    static let all: [CleanupExample] = [
        CleanupExample(
            id: "ordinary",
            title: "Quick cleanup · English",
            original: "um I think we should probably send the report on Thursday",
            cleaned: "I think we should probably send the report on Thursday.",
            note: "Filler and punctuation are cleaned up without changing the meaning."
        ),
        CleanupExample(
            id: "list",
            title: "Smart Mode · A list",
            original: "Three things for tomorrow. First, call Zoe. Then check room 48. Finally, print the map.",
            cleaned: "Tomorrow\n1. Call Zoe.\n2. Check room 48.\n3. Print the map.",
            note: "Check each item and its deadline in the preview."
        ),
        CleanupExample(
            id: "email",
            title: "Smart Mode · An email",
            original: "Hi John, um, I can meet next week. All the best, Stephen.",
            cleaned: "Hi John,\n\nI can meet next week.\n\nAll the best,\nStephen",
            note: "Check the greeting and sign-off against Original."
        ),
        CleanupExample(
            id: "near-misses",
            title: "Later mentions stay ordinary",
            original: "In reference to the list Michael sent, my email is unchanged.",
            cleaned: "In reference to the list Michael sent, my email is unchanged.",
            note: "Quick cleanup keeps these words in the message."
        ),
    ]
}

struct CleanupTrialComparison: Equatable, Sendable {
    let sessionID: DictationSessionID
    let original: String
    let selected: String
    let directive: RecognizedDirective?

    var modeDescription: String {
        switch directive {
        case .list?:
            "List mode selected. The “list” command is removed before insertion."
        case .email?:
            "Email mode selected. The “email” command is removed before insertion."
        case nil:
            selected == original ? "Zeg kept your original words." : "Compare the original with the inserted text."
        }
    }
}
