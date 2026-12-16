// Derived from FluidAudio 0.15.5 at revision
// 19600a485baa4998812e4654b70d2bab8f2c9949, licensed under Apache-2.0.
// Modified for Zeg: 2026-08-10. Extracted only the local ASR token
// boundary helpers and ANE prefetch hint; omitted unrelated diarization and
// vocabulary-rescoring implementations.

// Modified for Zeg on 2026-12-16 to remove the unused prefetch extension.
import Foundation

public func isWordBoundary(_ token: String) -> Bool {
    token.hasPrefix(ASRConstants.sentencePieceWordBoundary) || token.hasPrefix(" ")
}

public func stripWordBoundaryPrefix(_ token: String) -> String {
    if isWordBoundary(token) {
        return String(token.dropFirst())
    }
    return token
}
