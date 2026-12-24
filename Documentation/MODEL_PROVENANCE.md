# Model provenance and attribution

For the separate research into evaluation and future training data, see the [Public dataset notes and reproducible audit](DATASET_NOTES.md).

## QVAC TranscribePsy2 speech recognition

Zeg builds its own Core ML graphs from two NeMo checkpoints published by
Tether Data, S.A. de C.V. Their model cards include training data,
acknowledgements, model lineage and licensing information.

| Setting | Checkpoint and pinned revision | Unique bytes per bundle |
| --- | --- | ---: |
| Compact | [TranscribePsy2-250M-EU-sub](https://huggingface.co/qvac/TranscribePsy2-250M-EU-sub/blob/c3f5ba66eac916473f9ca74b22cacfc292382200/README.md) | 271,399,628 |
| Multilingual | [TranscribePsy2-0.6B](https://huggingface.co/qvac/TranscribePsy2-0.6B/blob/262713ce81f8284619a16847a53c98554b07ee4c/README.md) | 638,239,185 |

Both checkpoints are distributed under [Apache 2.0](../LICENSES/FluidAudio-Apache-2.0.txt).
The 0.6B model fine-tunes [NVIDIA Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3).
The 250M version builds on [QVAC TranscribePsy-250M-EU-sub](https://huggingface.co/qvac/TranscribePsy-250M-EU-sub)
and uses the larger model as a teacher. Credit for the shared Parakeet base
goes to NVIDIA Corporation under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/).
The app includes [the license text](../LICENSES/CC-BY-4.0.txt).
Neither publisher endorses Zeg.

Zeg contributors converted the verbatim branch of each checkpoint.
The larger checkpoint's optional clean mode is omitted. The separate S1-mini editor serves ordinary English cleanup and multilingual Smart Mode. The exporter folds batch normalization
into depthwise convolution, precomputes relative position projections,
uses per-channel signed 8-bit encoder weights and keeps the token graphs
at half precision. The predictor projects each new token once. The joint
network can reuse the projection across blank frames. The encoder writes
each frame contiguously for the joint network. Automatic recognition
uses the winning token, its probability and duration. If a specified
language rejects that token, Accelerate ranks the top 64 alternatives
from the same half-precision scores. The runtime calculates log-mel
features with vDSP.
Core ML runs two fixed shapes for the selected checkpoint. Live previews
use 832 mel frames once that graph is ready. Final recognition, longer
windows and fallback use 1,501. Both graphs share a weight file on disk.
The sizes above count that file once per bundle and include the shared
151,282-byte vocabulary in each row. On macOS 26 and later Accelerate
runs the decoder and joint network when available, with Core ML as the
fallback. These operations can change results relative to other decoders.

The [Compact](../Models/TranscribePsy2-250M-EU-sub.json) and
[Multilingual](../Models/TranscribePsy2-0.6B.json) manifests lock each
source revision, checkpoint size and SHA-256, and the 13 resulting
runtime files per model. The build [instructions](BUILDING.md) and
[exporter](../scripts/export-transcribepsy2.py) describe how to reproduce
the conversion. Only the selected speech model is opened.

## S1-mini by Superwhisper cleanup model

| Field | Value |
| --- | --- |
| Product identification | S1-mini by Superwhisper |
| Model-card repository | `superwhisper/s1-mini` |
| Immutable model-card revision | `65f84bcda1d13df582c4a8443c1c5aa53c0c66db` |
| Model-card README SHA-256 | `b22a4ce83218b21af2e71c7e0d28b686239a0028299cdbc87e4238b2568cfd97` |
| Distributed repository | `superwhisper/s1-mini-GGUF` |
| Immutable GGUF revision | `8eab4779866f477ae6e7f237ca45fc2c65153f50` |
| Distributed file | `s1-mini-q4_k_m.gguf` |
| Exact bytes | 484,219,808 |
| Payload SHA-256 | `3b41ebe2502cbd03e811d5d16b022f5ab551eda58d62597d152f89535003c634` |
| Relationship | Fine-tuned from `Qwen/Qwen3-0.6B` |
| Qwen revision reviewed for attribution | `c1899de289a04d12100db370d81485cdf75e47ca` |
| License expression | `Apache-2.0 AND LicenseRef-S1-mini-Naming-Clause` |
| Complete license | [`LICENSES/S1-mini-LICENSE.txt`](../LICENSES/S1-mini-LICENSE.txt) |

The complete S1-mini license is 11,878 bytes with SHA-256
`d956d2d305a0639211c9cbde71501accb0e1474cc9ddf79a47820a522aff6f98`.
At the revisions above, the model-card and GGUF repositories publish
byte-identical license files. The additional term requires the original model
name and creator to remain identified with exact capitalization. The release
SBOM therefore uses the composite expression above and includes the full term
as extracted licensing information.

`Models/s1-mini-gguf.json` is the authoritative payload allowlist. Packaging
accepts exactly one regular GGUF file under `Resources/Models/s1-mini-gguf`,
rejects symlinks and siblings, and stores a byte-identical manifest under
`Resources/Models/Manifests`. Quick cleanup sends only final English text to S1-mini.
Smart Mode passes the final transcript in its original language to the adapted
editor instead. Neither path passes microphone samples or live-preview snapshots.

The model is run through the committed, statically linked llama.cpp subset at
revision `9ee9fc04c136ef2ae729bfc60d18961b23c13ddf` (tag `b10524`). The packaged
Metal library is 3,059,768 bytes with SHA-256
`661e78629662e0fecc380572d862110c219146d487a2f13dea96ca1331063fcc`.
`Vendor/LlamaLocal/FILES.json` and `Vendor/LlamaLocal/METALLIB.json` record
the runtime sources, compiler inputs and expected library digest.

On the base M1, the sealed library includes Zeg kernels for S1-mini's
quantized matrices. The kernels read the original Q4_K and Q6_K blocks
directly. The M1 path shares normalization work across adjacent tokens,
combines compatible operations and reuses activations for several
projections. For compatible greedy batches the vocabulary projection
keeps only the winning score and token in each group of 8, 16 or 32.
Accelerate selects the final winner, preserving the original tie order.
Other chips use the standard Metal paths for the same graph.
During ordinary prose cleanup on Metal, the transcript supplies candidate
tokens in batches. The draft can suggest punctuation, a capital, a repeated
word removal, or digits for a spoken time or amount. These guesses never
change the prompt. S1-mini checks each token against its greedy prediction.
When a run of tokens matches, the next batch can resume at the same place
in the transcript. On the base M1, up to 15 more tokens can share one
matrix pass after a match. Shorter groups use the vector kernels.
After a mismatch, the uncopied proposals are discarded and the model
continues from its own prediction. Only fixed instructions and style
controls are eligible for reuse between requests.

S1-mini is a generative normalizer, not a fact checker. Zeg validates its
output structurally and falls back to the command-stripped raw transcript if
cleanup is unavailable, times out, is cancelled, or yields unsafe output. It
may still make semantically plausible mistakes, so users should review text
before relying on it in consequential contexts.

Ordinary dictation leaves “list” and “email” as spoken. Smart Mode can format
lists and emails. Ordinary English prose first gets
a conservative local pass for hesitations and false starts. The normalizer
groups complete sentences into chunks of up to 42 input tokens. An isolated
sentence may take up to 80 input tokens. The entire prose request is limited
to 100 input tokens and has one shared two-second deadline. Counts use
the bundled tokenizer after the local edits.

If ordinary prose cannot fit those limits, the planner selects local
edits only, including paragraph breaks at supported topic changes. This
decision precedes generation. A failed, incomplete or invalid generation
still returns the full original wording, with any recognized command
removed. The app never inserts a mixture of completed and unfinished
chunks. The cleanup weights are unchanged.

## Zeg Smart Mode LoRA for S1-mini by Superwhisper

[Visual model guide](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA) · [Release adapter](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/afa543fead6e529274755835ca2717cf19090e45) · [Training corpus](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training/tree/a785645c89aa748f71b92ff2f2b5da529b2ab748) · [Evaluation](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/tree/7a38d2543ff04aa82a25240c1415338857600b60) · [Manifest](../Models/SmartMode.json) · [Inference](../Research/SmartMode/README.md)

The app uses **R144** from 1,440 supervised updates (138,240 messages) followed by 142 selective GRPO updates (13,824 prompts). We started with the adapter in 0.1.2 and continued through C, D, E and G. E shipped in 0.1.3 and 0.1.4. The checks for quantity corrections introduced in 0.1.4 still run after generation.

G used 184,320 supervised messages over 1,920 updates in 25 languages. The reinforcement experiment used 13,824 prompts. We retained the original prompt, rank 16, alpha 32 and 196 adapted projections. Base weights stayed frozen and were reconstructed from the S1-mini Q4_K_M file. [Training and selection record](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/blob/afa543fead6e529274755835ca2717cf19090e45/training-g.json).

Zeg used synthetic data and a reviewed subset of Abhishek Barali’s Dictation Cleanup Dataset with credited modifications. See the [notices](../THIRD_PARTY_NOTICES.md). No user audio or dictation went into training. G’s supervised dataset manifest SHA-256 was `1a8f5c6b7e708b45bdf887a713ddec9c16f3e73960da5a87aee6ace69886ae98`. The reinforcement stream manifest SHA-256 was `4d90ce0f22010d8d76ca0488e05955dee0ea80ddb3b3499e369ce49b93dad033`.

The selected adapter
is `SmartEditor.gguf` at revision `afa543fead6e529274755835ca2717cf19090e45`.
It is 20,212,032 bytes with SHA-256
`b690ca484bd3152a5d824d37d1d82800a69a9d7201d7cc575ecb4948a02addb8`. The build verifies it independently
and packages it alongside the unchanged S1-mini by Superwhisper file.

The [complete upstream license](../LICENSES/S1-mini-LICENSE.txt) includes
the naming term. The adapter uses the same license expression as S1-mini.
The [Qwen attribution](../LICENSES/Qwen3-0.6B-Apache-2.0.txt) also ships
in the bundle. This is a text editor. It can change facts, remove literal
examples or misread corrections. Compare its draft with Original before
using it.
