// Zeg's 16 kHz log-mel frontend for the two TranscribePsy2 checkpoints.
import Accelerate
@preconcurrency import CoreML
import Foundation

/// Reuse the FFT plan on a single ASR worker. No audio is stored in this type.
final class LogMel {
    static let channels = 128
    static let previewCapacity = 832
    static let previewSamples = 8 * ASRConstants.sampleRate
    static let capacity = ASRConstants.maxModelSamples / 160 + 1
    private let fft: FFTSetup
    private let window: [Float]
    private let filters: [[(Int, Float)]]

    init() throws {
        guard let setup = vDSP_create_fftsetup(9, FFTRadix(kFFTRadix2)) else {
            throw ASRError.processingFailed("Unable to prepare the audio transform")
        }
        fft = setup
        // The real vDSP FFT scales outputs by two. Account for it once here.
        window = (0..<400).map { Float(0.25 - 0.25 * cos(2 * Double.pi * Double($0) / 399)) }
        let step = log(6.4) / 27
        let bandLimit = 15 + log(8.0) / step
        let edges = (0...129).map { index -> Double in
            let m = Double(index) * bandLimit / 129
            return m < 15 ? m * (200 / 3.0) : 1000 * exp((m - 15) * step)
        }
        filters = (0..<Self.channels).map { i in
            let a = edges[i]
            let b = edges[i + 1]
            let c = edges[i + 2]
            var taps: [(Int, Float)] = []
            for bin in 1..<256 {
                let hz = Double(bin) * 31.25
                let t = min((hz - a) / (b - a), (c - hz) / (c - b))
                if t > 0 { taps.append((bin, Float(2 * t / (c - a)))) }
            }
            return taps
        }
    }

    deinit { vDSP_destroy_fftsetup(fft) }

    func extract(_ samples: ArraySlice<Float>, length: Int, into output: MLMultiArray) throws -> Int {
        let capacity = output.shape.last?.intValue ?? 0
        guard capacity == Self.capacity || (capacity == Self.previewCapacity && length <= Self.previewSamples),
            !samples.isEmpty, length > 200, samples.count <= length, length <= ASRConstants.maxModelSamples,
            output.count == Self.channels * capacity, output.dataType == .float32,
            output.strides.count == 3, output.strides[1].intValue == capacity, output.strides[2] == 1
        else {
            throw ASRError.invalidAudioData
        }
        let frames = max(2, length / 160)
        let mel = output.dataPointer.assumingMemoryBound(to: Float.self)
        try withUnsafeTemporaryAllocation(of: Float.self, capacity: length + 400 + 512 + 256) { work in
            let pad = work.baseAddress!
            let signal = pad + 200
            let real = signal + length + 200
            let imag = real + 256
            let power = imag + 256
            // Pre-emphasis followed by centered frames. Only the nonzero
            // 400 samples of the FFT's 512-sample window need products.
            samples.withUnsafeBufferPointer { pcm in
                let source = pcm.baseAddress!
                signal[0] = source[0]
                var emphasis: Float = -0.97
                if pcm.count > 1 {
                    vDSP_vsma(source, 1, &emphasis, source + 1, 1, signal + 1, 1, vDSP_Length(pcm.count - 1))
                }
            }
            (signal + samples.count).initialize(repeating: 0, count: length - samples.count)
            for i in 1...200 {
                signal[-i] = signal[i]
                signal[length + i - 1] = signal[length - i - 1]
            }
            var split = DSPSplitComplex(realp: real, imagp: imag)
            try window.withUnsafeBufferPointer { taps in
                let w = taps.baseAddress!
                for frame in 0..<frames {
                    if frame & 127 == 0 { try Task.checkCancellation() }
                    let data = pad + frame * 160
                    vDSP_vclr(real, 1, 28)
                    vDSP_vclr(real + 228, 1, 56)
                    vDSP_vclr(imag + 228, 1, 28)
                    vDSP_vmul(data, 2, w, 2, real + 28, 1, 200)
                    vDSP_vmul(data + 1, 2, w + 1, 2, imag + 28, 1, 200)
                    vDSP_fft_zrip(fft, &split, 1, 9, FFTDirection(FFT_FORWARD))
                    vDSP_zvmags(&split, 1, power, 1, 256)
                    for ch in filters.indices {
                        var energy: Float = 0x1p-24
                        for (bin, tap) in filters[ch] { energy += power[bin] * tap }
                        mel[ch * capacity + frame] = energy
                    }
                }
            }
        }
        // Normalize only the valid prefix of each channel. Core ML reads
        // zeros in the tail so a previous utterance cannot influence it.
        var count = Int32(frames)
        let n = vDSP_Length(frames)
        for channel in 0..<Self.channels {
            let row = mel + channel * capacity
            vvlogf(row, row, &count)
            var mean: Float = 0
            var squares: Float = 0
            vDSP_meanv(row, 1, &mean, n)
            mean = -mean
            vDSP_vsadd(row, 1, &mean, row, 1, n)
            vDSP_svesq(row, 1, &squares, n)
            var scale = 1 / (sqrtf(squares / Float(frames - 1)) + 1e-5)
            vDSP_vsmul(row, 1, &scale, row, 1, n)
            vDSP_vclr(row + frames, 1, vDSP_Length(capacity - frames))
        }
        return frames
    }
}
