import Foundation

enum SmartFailure: String, Error {
    case unsupported = "Couldn’t verify this draft. Your original is safe."
    case tooLong = "Too long for this model. Your original is intact."
    case incomplete = "The rewrite didn’t finish. No partial text was used."
    case unavailable = "Local editor unavailable. Your original is safe."
    case missingFigure = "A number was missing. Copy the original instead."
    case quantityConflict = "Couldn’t verify who or what the numbers belong to. Copy the original instead."
    case newFigure = "The rewrite added a number. Copy the original instead."
    case example = "The model copied an example. Draft discarded."
    case literal = "The rewrite changed literal wording. Copy the original instead."
    case recipient = "The addressee changed. Draft discarded."
    case signature = "The sign-off changed. Draft discarded."
    case retraction = "This check may undo a correction. Kept the first draft."
    case figures = "The check changed a number. Kept the first draft."
}
