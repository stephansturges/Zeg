# Model lock

| Bundle | Pinned input | Bytes in the app |
| --- | --- | ---: |
| [TranscribePsy2-250M-EU-sub](TranscribePsy2-250M-EU-sub.json) | `c3f5ba66eac916473f9ca74b22cacfc292382200` | 267,192,817 |
| [TranscribePsy2-0.6B](TranscribePsy2-0.6B.json) | `262713ce81f8284619a16847a53c98554b07ee4c` | 632,139,682 |
| [S1-mini by Superwhisper](s1-mini-gguf.json) | `8eab4779866f477ae6e7f237ca45fc2c65153f50` | 484,219,808 |
| [Zeg Smart Mode adapter](SmartMode.json) | [`afa543fead6e529274755835ca2717cf19090e45`](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/afa543fead6e529274755835ca2717cf19090e45) | 20,212,032 |

The two speech manifests pin the original archive and every exported
file. The build reads the verified config and tensor weights, converts
the encoder, decoder and joint network, and writes `vocabulary.json`.
Both model sizes include the same 151,282-byte vocabulary. Packaging
checks the exact bytes and hard-links that file inside the app. Each
model's weights remain separate.
The compiler's optional analytics directory contains a random identifier
and is excluded. No model downloads, Python or conversion tools run in
the app.

The export was reproduced on Apple silicon with macOS 27.2.1 (26B131)
and the macOS 26.5 SDK. The converter pins Python dependencies in
[scripts/export-transcribepsy2.py](../scripts/export-transcribepsy2.py).
Core ML compiler changes may produce different bytes. If verification
fails, use the matching toolchain or an existing verified export.
Do not update a manifest to bypass a mismatch.

Keep these build inputs under `.build/models` and out of Git. The following
commands fetch and verify all four payloads.

```sh
./scripts/fetch-models.sh
./scripts/verify-model.py .build/models/TranscribePsy2-0.6B
./scripts/verify-model.py \
  --manifest Models/TranscribePsy2-250M-EU-sub.json \
  .build/models/TranscribePsy2-250M-EU-sub
./scripts/verify-model.py --manifest Models/s1-mini-gguf.json .build/models/s1-mini-gguf
./scripts/verify-model.py --manifest Models/SmartMode.json .build/models/SmartMode
```

See [MODEL_PROVENANCE.md](../Documentation/MODEL_PROVENANCE.md) for attribution
and licensing information.
