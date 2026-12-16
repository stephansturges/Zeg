# Measuring dictation latency

These opt-in benchmarks replay synthetic audio through Zeg’s speech models.
They do not open a microphone or insert text into another app. The hotkey,
start cue, microphone, and destination are simulated. The measurements stop
at the insertion request, so they exclude the target app’s response time.

## Run locally

Use an Apple silicon Mac with the pinned models from the
[build instructions](../../Documentation/BUILDING.md). The fixture command
runs the macOS speech synthesizer once, using the local Samantha and Thomas
voices. Keep the rendered audio private. Git ignores it under
`.build/latency-audio`. The app never reads that directory.

```sh
scripts/latency-eval.sh fixtures
scripts/latency-eval.sh verify
export ZEG_LATENCY_MULTILINGUAL_MODEL_ROOT="$PWD/.build/models/TranscribePsy2-0.6B"
export ZEG_LATENCY_COMPACT_MODEL_ROOT="$PWD/.build/models/TranscribePsy2-250M-EU-sub"
scripts/latency-eval.sh run .build/warm.json P0 3
```

Measured runs require a clean working tree. Each run verifies the pinned
recipe, evaluator sources and model manifests. The first rendering records
local audio sizes, durations and hashes. The evaluator checks the same bytes
on every run and includes their digest in comparisons. A different macOS
voice revision can yield different audio. Use the same generated set when
comparing revisions and establish fresh baselines if you change it.

## Profiles

| Profile | Measures |
| --- | --- |
| P0 | Warm multilingual dictation, English, live preview off |
| P1 | Live preview enabled during a two-second hold |
| P2 | Compact dictation, English |
| P3 | Clipboard compatibility, simulated destination |
| P4 | Short, long, chunked and French recordings, cancellation and pointer activation |
| P5 | Startup and the first dictation after switching models |

The evaluator sends explicit press and release events. It measures the hold
gesture, independently of the app’s default press-to-toggle shortcut.
The score weights the 95th percentiles for cue dispatch and capture start
at 10% each, stop entry at 20%, and final text dispatch at 60%. The first
utterance of each ten-utterance P0 run warms the process. Inspect individual
times as well as the score. Compare transcript digests and run P1–P5 before
accepting a change. Check physical microphone routing, permissions and
insertion into real apps separately.

For longer runs see the [lifecycle evaluator](../lifecycle-latency/README.md).
