import Accelerate

/// Only the transient recognizer uses this slice. Keep its start still as
/// new samples arrive so a word's acoustic context changes less often.
enum PreviewWindow {
    static func start(in pcm: [Float], rate: Double, limit: Int) -> Int? {
        guard !pcm.isEmpty, limit > 0 else { return nil }
        let earliest = max(0, pcm.count - limit)
        let block = Int(rate * 0.04)
        guard block > 0, limit >= 64 * block else { return earliest }

        // Allow several updates for the end of a word. Once only silence
        // or a quiet, stationary floor remains, leave the last text alone.
        // Look again on every tick, including the first syllable after a pause.
        guard !quietTail(pcm, block: block) else { return nil }

        guard earliest > 0 else { return 0 }
        // The encoder advances in 80 ms frames. Move the start in groups
        // of frames, choosing a quiet boundary once per group. No waiting
        // at the live edge and never more than the requested window.
        let step = 32 * block
        let anchor = ((earliest + step - 1) / step) * step
        var start = anchor
        var quietest = Float.infinity
        for i in stride(from: anchor, through: anchor + 16 * block, by: 2 * block) {
            let rms = vDSP.rootMeanSquare(pcm[(i - block)..<(i + block)])
            if rms < quietest { quietest = rms; start = i }
        }
        return start
    }

    // 18 × 40 ms. A quiet voice still varies from frame to frame. Stop
    // scanning as soon as the energy changes or rises above about -50 dBFS.
    private static func quietTail(_ pcm: [Float], block: Int) -> Bool {
        guard pcm.count >= 18 * block else { return false }
        var low = Float.infinity
        var high: Float = 0
        for i in stride(from: pcm.count - block, through: pcm.count - 18 * block, by: -block) {
            let rms = vDSP.rootMeanSquare(pcm[i..<(i + block)])
            low = min(low, rms)
            high = max(high, rms)
            if high > 0.003 || high > max(0.000015, 1.5 * low) { return false }
        }
        return true
    }
}
