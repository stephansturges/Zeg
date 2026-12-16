// Zeg's in-memory signal checks for 16 kHz mono speech.
import Accelerate

enum AudioActivity {
    /// A disconnected input can keep sending perfectly valid buffers. Skip
    /// silent, constant and stationary windows before log-mel normalization
    /// amplifies that noise. Use relative energy, so quiet speech still passes.
    static func hasDynamics(_ samples: ArraySlice<Float>) -> Bool {
        let block = 320   // 20 ms
        return samples.withUnsafeBufferPointer { pcm in
            guard let start = pcm.baseAddress, pcm.count >= block else { return !pcm.isEmpty }
            var low = Float.infinity
            var high: Float = 0
            for i in stride(from: 0, through: pcm.count - block, by: block) {
                var energy: Float = 0
                vDSP_svesq(start + i, 1, &energy, vDSP_Length(block))
                low = min(low, energy)
                high = max(high, energy)
                if high > 1e-10 && high > 2 * low { return true }
            }
            return false
        }
    }

    /// Both models can produce low-confidence phrases from keystrokes or
    /// room noise. For uncertain results look for sustained voicing and
    /// syllable-level changes in energy. Keep short replies permissive.
    static func hasVoicing(_ samples: ArraySlice<Float>) -> Bool {
        samples.withUnsafeBufferPointer { pcm in
            guard let start = pcm.baseAddress, pcm.count >= 516 else { return true }
            // Each 32 ms window is downsampled to 4 kHz and differenced to
            // reduce low-frequency rumble. Compare lags for ~63–445 Hz.
            let short = pcm.count < 24_000
            let pairs = short ? 2 : 8
            var previous = 0
            var matches = 0
            var peak: Float = 0
            var total: Float = 0
            var frames = 0
            return withUnsafeTemporaryAllocation(of: Float.self, capacity: 257) { scratch in
                let signal = scratch.baseAddress!
                let sum = signal + 128
                sum[0] = 0
                for i in stride(from: 0, through: pcm.count - 516, by: 160) {
                    var last = sumFour(start + i)
                    for j in 0..<128 {
                        let current = sumFour(start + i + 4 * (j + 1))
                        let value = current - last
                        signal[j] = value
                        sum[j + 1] = sum[j] + value * value
                        last = current
                    }
                    peak = max(peak, sum[128])
                    total += sum[128]
                    frames += 1
                    guard matches < pairs, sum[128] > 1e-10 else { previous = 0; continue }
                    var best: Float = short ? 0.65 : 0.90
                    var period = 0
                    for lag in 9...63 {
                        var product: Float = 0
                        vDSP_dotpr(signal, 1, signal + lag, 1, &product, vDSP_Length(128 - lag))
                        let energy = sum[128 - lag] + (sum[128] - sum[lag])
                        if 2 * product > best * energy {
                            period = lag
                            best = 2 * product / energy
                        }
                    }
                    if period != 0 && abs(previous - period) <= 2 {
                        matches += 1
                        if short && matches >= pairs { return true }
                    }
                    previous = period
                }
                // A motor can have a very stable pitch. Require roughly
                // 5 dB between average and peak power over longer windows.
                return matches >= pairs && peak * Float(frames) > 3 * total
            }
        }
    }

    private static func sumFour(_ p: UnsafePointer<Float>) -> Float {
        p[0] + p[1] + p[2] + p[3]
    }
}
