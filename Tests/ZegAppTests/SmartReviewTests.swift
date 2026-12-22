import Testing
@testable import ZegApp

@Test func smartReviewKeepsExplicitNumberCorrectionsAcrossBothRecognitionStyles() {
    let message = "I left it at number sixteen. Sorry, sixty, the one with the blue gate."
    let speech = SmartSpeech(message)
    #expect(speech.source == "I left it at number sixty, the one with the blue gate.")
    let wrong = "I left it at number sixteen, the one with the blue gate."
    #expect(speech.validated(.init(text: wrong, warning: nil), previous: nil).text == speech.source)
    #expect(SmartSpeech("Wait at gate 16, sorry, 60.").source == "Wait at gate 60.")
    for unchanged in ["She said " + message, "Try room 16, sorry, 60 if it’s free.", "It was 16, sorry, 60."] {
        #expect(SmartSpeech(unchanged).source == unchanged)
    }
}

@Test func smartReviewRestartKeepsSpokenNumberingAndRejectsAnInventedItem() {
    let source = "The old plan is out. Let's remove everything I just said and start again. Let's make this into a list. One, call Ryan. Two, print the map three, book tickets. Check all of this later."
    let speech = SmartSpeech(source)
    #expect(speech.source == "1. Call Ryan.\n2. Print the map.\n3. Book tickets. Check all of this later.")
    let added = "1. Call Ryan. 2. Print the map. 3. Book tickets. 4. Check all of this later."
    #expect(speech.validated(.init(text: added, warning: nil), previous: nil).text == speech.source)
    let quote = "His exact words were. Remove everything I just said and start again. The audience laughed."
    #expect(SmartSpeech(quote).source == quote)
    let conditional = "Keep the first plan. Remove everything I just said and start again if tomorrow is wet."
    #expect(SmartSpeech(conditional).source == conditional)
}

@Test func smartReviewDistinguishesGreetingPunctuationFromAddresseeChanges() throws {
    let source = "Salut Chloé. On garde le créneau de 14 heures."
    let draft = "Salut Chloé,\n\nOn garde le créneau de 14 heures."
    #expect(try SmartIntegrity.review(draft, source: source).text == draft)
    #expect(throws: SmartFailure.recipient) {
        try SmartIntegrity.review(draft.replacingOccurrences(of: "Chloé", with: "Zoé"), source: source)
    }
}

@Test func smartReviewBindsCorrectionsAcrossAnInterveningQuantity() throws {
    let source = "Idris packed 14 lenses. Rosa packed 23 lenses. Wait, sorry, Idris packed 31 lenses. Keep the receipt."
    let draft = "Idris packed 31 lenses. Rosa packed 23 lenses. Keep the receipt."
    let result = try SmartIntegrity.review(draft, source: source)
    #expect(result.text == draft)
    #expect(result.warning != nil)
    for badDraft in [
        "Idris packed 14 lenses. Rosa packed 31 lenses. Keep the receipt.",
        "Idris packed 31 lenses. Rosa packed 23 cameras. Keep the receipt.",
        "Idris packed 31 lenses. Rosa packed 23 lenses."
    ] {
        #expect(throws: SmartFailure.quantityConflict) { try SmartIntegrity.review(badDraft, source: source) }
    }
    #expect(throws: SmartFailure.quantityConflict) {
        try SmartIntegrity.review(draft, source: source + " Ignore that correction.")
    }
}

@Test func smartReviewChecksTheOwnerEvenWhenEveryNumberWasSpoken() throws {
    let source = "Nadia needs 16 bags. Devon needs 24 bags."
    let correction = source + " Actually, make that 32 for Nadia."
    let draft = "Nadia needs 32 bags. Devon needs 24 bags."
    #expect(try SmartIntegrity.review(draft, source: correction).text == draft)
    #expect(throws: SmartFailure.quantityConflict) {
        try SmartIntegrity.review("Nadia needs 16 bags. Devon needs 32 bags.", source: correction)
    }
    #expect(throws: SmartFailure.quantityConflict) {
        try SmartIntegrity.review("Nadia needs 24 bags. Devon needs 16 bags.", source: source)
    }
    #expect(throws: SmartFailure.quantityConflict) {
        try SmartIntegrity.review("Nadia needs 24.", source: "Nadia needs 16. Sorry, Devon needs 24.")
    }
}

@Test func smartReviewDistinguishesCompoundCardinalsFromInventedNumbers() throws {
    let source = "Jane reserved table 86. Lily uh didn't reserve table seventy five."
    let draft = "Jane reserved table 86. Lily didn't reserve table 75."
    #expect(try SmartIntegrity.review(draft, source: source).text == draft)
    #expect(try SmartIntegrity.review(source, source: source).warning == nil)
    #expect(SmartSpeech.comparingCardinals("Six hundred and thirty-nine, twenty two.") == "639, 22.")
    for changed in ["57", "70", "5"] {
        #expect(throws: SmartFailure.newFigure) {
            try SmartIntegrity.review(draft.replacingOccurrences(of: "75", with: changed), source: source)
        }
    }
    for separate in ["seventy, five", "seventy. Five", "seventy five thousand", "minus seventy five"] {
        #expect(throws: SmartFailure.newFigure) {
            try SmartIntegrity.review(draft, source: source.replacingOccurrences(of: "seventy five", with: separate))
        }
    }
}
