# FluidAudioLocal provenance

`FluidAudioLocal` is a source-minimized derivative of FluidAudio 0.15.5:

- Upstream: https://github.com/FluidInference/FluidAudio
- Exact revision: `19600a485baa4998812e4654b70d2bab8f2c9949`
- Upstream license: Apache License 2.0, reproduced in `LICENSE`

This local subset retains the TDT decoding and batch transcription
utilities used by Zeg. The active checkpoints are QVAC TranscribePsy2.
All adapted upstream files carry modification notices.

- `LocalAsrModels.swift` holds the locally opened graphs, vocabulary
  and model dimensions for the two TranscribePsy2 sizes.
- `LocalInferenceUtilities.swift` retains two token boundary helpers.
  `AppLogger.swift` discards messages without evaluating their contents.
- `AsrManager.swift`, `AsrManager+Pipeline.swift` and
  `AsrManager+Transcription.swift` use in-memory sample slices, prepare
  log-mel features and run the local encoder. Since 24 December 2026,
  only in-range live previews use the optional 832-frame encoder after it
  warms. The full graph handles fallback and final recognition. Each graph
  leases a dense buffer of the appropriate width. Zeg omits the upstream
  audio-file, downloader, prefetch and general-purpose array cache paths.
- `ChunkProcessor.swift` and `DualDecodeArbitration.swift` manage windows
  and their decoder states. Complete nonfinal windows may be reused
  within a recording after checking boundaries, model, language and PCM.
- `TdtDecoderState.swift`, `TdtDecoderV3.swift` and `TdtModelInference.swift`
  pair the token graphs with reusable input and output buffers.
  Contiguous encoder rows pass directly to the joint graph. Only a
  script filter that rejects a token ranks the joint scores. The matching
  token prefix of the current recording can reuse predictor states. Each
  decode still chooses tokens from its own audio and discards the stored
  suffix at the first mismatch. The v2 decoder, generic array cache,
  ANEMemoryUtils and BlasIndex are omitted.

`LogMel.swift`, `AudioActivity.swift` and `TokenModel.swift` are Zeg additions
for vDSP feature extraction, audio activity checks and Accelerate inference
with a Core ML fallback.

The upstream `AudioConverter.swift`, `AudioSourceFactory.swift`,
`AudioSampleSource.swift`, `AudioSource.swift`, and `AudioStream.swift` files
are intentionally omitted. Zeg opens bundled model assets itself and
exposes no runtime model acquisition or durable-audio path.
