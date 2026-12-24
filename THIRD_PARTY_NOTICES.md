# Third-party notices

This file covers material shipped in the Zeg binary distribution. It does
not replace the governing license texts under [`LICENSES/`](LICENSES).

## FluidAudio 0.15.5

- Project: FluidAudio
- Source: <https://github.com/FluidInference/FluidAudio>
- Exact revision: `19600a485baa4998812e4654b70d2bab8f2c9949`
- License: Apache License 2.0
- License text: [`LICENSES/FluidAudio-Apache-2.0.txt`](LICENSES/FluidAudio-Apache-2.0.txt)

Zeg builds an ASR-only subset adapted from this FluidAudio revision to
load and run the bundled Core ML speech model. The subset is committed under
`Vendor/FluidAudioLocal`, so every release source archive includes it. HTTP,
model download/cache, CLI, speech-synthesis, and unrelated model code are
omitted. `Vendor/FluidAudioLocal/UPSTREAM.md` records source-file provenance and
modification notices; Zeg integration and packaging are additional
changes.

FluidAudio includes the following notices in its pinned source tree. The
minimal `FluidAudioLocal` target does not compile or link these clustering
components, but Zeg preserves their exact upstream notices as a
conservative provenance record.

### fastcluster

Copyright:

- Through package version 1.1.23: © 2011 Daniel Müllner
- Changes from version 1.1.24 onward: © Google Inc.

License: BSD 2-Clause-style redistribution terms and disclaimer. The exact
upstream notice is reproduced at
[`LICENSES/fastcluster-LICENSE.md`](LICENSES/fastcluster-LICENSE.md).

### VBx / MachTaskSelf wrapper provenance

Copyright 2021–2024 BUT Speech@FIT (original VBx project).

License: Apache License 2.0. The exact upstream notice and license are
reproduced at [`LICENSES/vbx-LICENSE.md`](LICENSES/vbx-LICENSE.md).

## QVAC TranscribePsy2 speech models

Tether Data, S.A. de C.V. publishes the following checkpoints under the
[Apache License 2.0](LICENSES/FluidAudio-Apache-2.0.txt).

- [TranscribePsy2-0.6B](https://huggingface.co/qvac/TranscribePsy2-0.6B/tree/262713ce81f8284619a16847a53c98554b07ee4c)
  adapts [NVIDIA Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3).
- [TranscribePsy2-250M-EU-sub](https://huggingface.co/qvac/TranscribePsy2-250M-EU-sub/tree/c3f5ba66eac916473f9ca74b22cacfc292382200)
  builds on [TranscribePsy-250M-EU-sub](https://huggingface.co/qvac/TranscribePsy-250M-EU-sub)
  and uses the 0.6B model as its teacher.

Both derive from NVIDIA Corporation's Parakeet model under
[Creative Commons Attribution 4.0 International](LICENSES/CC-BY-4.0.txt).
Zeg contributors converted the verbatim recognition networks to Core ML,
folded fixed operations, quantized encoder weights, built fixed preview
and full-length encoders with shared storage, exported a vocabulary
and implemented a native signal transform. See the [provenance
record](Documentation/MODEL_PROVENANCE.md) for hashes and the publisher's
training data credits. No endorsement is implied.

## S1-mini by Superwhisper

- Model: S1-mini by Superwhisper
- Model-card source: <https://huggingface.co/superwhisper/s1-mini>
- Exact model-card revision: `65f84bcda1d13df582c4a8443c1c5aa53c0c66db`
- Distributed GGUF source: <https://huggingface.co/superwhisper/s1-mini-GGUF>
- Exact GGUF revision: `8eab4779866f477ae6e7f237ca45fc2c65153f50`
- License expression used in the SBOM: `Apache-2.0 AND LicenseRef-S1-mini-Naming-Clause`
- Complete license text: [`LICENSES/S1-mini-LICENSE.txt`](LICENSES/S1-mini-LICENSE.txt)

Zeg redistributes the pinned Q4_K_M GGUF unchanged. The complete license
is 11,878 bytes with SHA-256
`d956d2d305a0639211c9cbde71501accb0e1474cc9ddf79a47820a522aff6f98`.
It contains Apache License 2.0 and an additional term requiring continued use
of the exact original identification “S1-mini” by “Superwhisper”. Accordingly,
Zeg presents the model as S1-mini by Superwhisper in the product,
documentation, notices, provenance, and SBOM. The complete additional term is
reproduced in the shipped license and as SPDX extracted licensing information;
it is not represented as plain Apache-2.0.

## Zeg Smart Mode adapter for S1-mini by Superwhisper

Zeg contributors trained a separate rank-16 LoRA on synthetic dictations and reviewed public examples.
It runs with the unmodified base GGUF. The [public adapter](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/afa543fead6e529274755835ca2717cf19090e45)
and [model lock](Models/SmartMode.json) identify the exact derivative.
Retain the complete [S1-mini license and naming term](LICENSES/S1-mini-LICENSE.txt)
and the Qwen attribution below.

## Additional training material for Zeg Smart Mode

[Dictation Cleanup Dataset](https://github.com/AbhishekBarali/dictation-cleanup-dataset/blob/a587a62960bc40b24c717c2524d03062c9208ffa/train-3337.jsonl), © 2026 Abhishek Barali, [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/).

Experiment D in the training lineage used 172 original training examples and 172 variations. Zeg added spoken restarts, hesitations or edits to the inputs of the variations. The intended text stayed the same. Upstream evaluation cases were excluded from training. No endorsement is implied. This attribution also applies to examples selected for replay from that material.

The 0.1.3 final fit revisited 28 originals and their 28 variations.
The 0.1.5 supervised run also includes 28 originals and 28 variations,
two with additional hesitation or punctuation changes. The
[change log](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training/blob/a785645c89aa748f71b92ff2f2b5da529b2ab748/credits/changes.json)
records each modification and its source.

## Qwen3-0.6B base model

- Base model: `Qwen/Qwen3-0.6B`
- Exact reviewed revision: `c1899de289a04d12100db370d81485cdf75e47ca`
- Source: <https://huggingface.co/Qwen/Qwen3-0.6B>
- Relationship: S1-mini is a fine-tune of Qwen3-0.6B
- License: Apache License 2.0
- License text: [`LICENSES/Qwen3-0.6B-Apache-2.0.txt`](LICENSES/Qwen3-0.6B-Apache-2.0.txt)
- Copyright notice in the pinned license: Copyright 2024 Alibaba Cloud

The Qwen base-model weights are not packaged separately. This notice and
license preserve the provenance of the base model represented in the S1-mini
weights.

## llama.cpp runtime

- Project: llama.cpp
- Source: <https://github.com/ggml-org/llama.cpp>
- Exact revision: `9ee9fc04c136ef2ae729bfc60d18961b23c13ddf`
- Upstream tag: `b10524`
- License: MIT
- License text: [`LICENSES/llama.cpp-MIT.txt`](LICENSES/llama.cpp-MIT.txt)

Zeg compiles a manifest-locked local subset of llama.cpp/ggml and one
sealed Metal library. Runtime networking, model downloading, servers, dynamic
backend discovery, and runtime shader compilation are excluded. The included
source and local modifications are recorded in `Vendor/LlamaLocal/UPSTREAM.md`,
`Vendor/LlamaLocal/FILES.json`, and `Vendor/LlamaLocal/METALLIB.json`.

## Apple platform components

Zeg uses system frameworks supplied by macOS, including SwiftUI, AppKit,
AVFoundation, CoreAudio, Core ML, ApplicationServices, Carbon, ServiceManagement,
Foundation, and OSLog. They are not copied into this source repository as
third-party packages and remain subject to Apple's applicable platform terms.
