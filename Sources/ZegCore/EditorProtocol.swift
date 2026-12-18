import Foundation

/// One JSON value per line on private pipes. Only one request is outstanding.
/// Text can contain newlines and a token may split a UTF-8 scalar.
package enum EditorRequest: Codable, Sendable {
    case quick(String, CleanupFormat, CleanupStyling, UInt64)
    case smart(String)
}

package enum EditorReply: Codable, Sendable {
    case ready(String, Bool)
    case insert(String)
    case recover(CleanupFallbackReason)
    case piece(Data)
    case done(Int32)
}
