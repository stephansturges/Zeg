# How fast is Zeg?

On an M1 MacBook Air, the first live word arrived in about three tenths of a second. With the models ready, a short English recording took about two tenths of a second to finish after the stop gesture, including cleanup. These are replay measurements for **0.1.0 (build 14)**. They describe one clip on one machine.

## The clocks

- **First live word** starts when replay capture opens. It ends when the dictation controller sends the first nonempty preview to the overlay. In all 16 runs the first word was “Let’s.” The figure excludes the shortcut, start cue, opening a physical mic, screen drawing and fade-in.
- **Stop to clean text** starts at the simulated stop gesture. It includes finishing the audio buffer, final recognition, checking the language, selecting the English cleanup result and returning to idle with an in-memory destination. A real app’s Accessibility or clipboard delivery time is outside this measurement.
- **Model preparation** is a separate interval before dictation, from starting preparation until speech recognition and cleanup are both ready. It includes cold and cached loads. We saw 20.7–21.5 seconds on the slower loads and 0.36–0.50 seconds on the faster ones. Your first launch or model change can take longer. Zeg shows a loading ring when you switch.

## Build 14 · all 16 runs

On 17 December 2026 we replayed the same 8.898-second synthetic English recording at speaking speed on a 16 GB M1 MacBook Air running macOS 27.2.1. Networking was blocked. The local harness simulated Fn with live words and English cleanup enabled and used the bundled speech models and Metal cleanup library. Each session prepared the models once, then ran four dictations. Compact took 20,716 and 362 ms to prepare. Multilingual took 21,489 and 502 ms.

| Model | Session | Run | First live word (ms) | Stop to clean text (ms) |
| --- | ---: | ---: | ---: | ---: |
| Compact | 1 | 1 | 262.4 | 205.1 |
| Compact | 1 | 2 | 285.1 | 153.2 |
| Compact | 1 | 3 | 290.9 | 172.1 |
| Compact | 1 | 4 | 268.3 | 155.8 |
| Compact | 2 | 1 | 273.7 | 134.6 |
| Compact | 2 | 2 | 276.9 | 182.3 |
| Compact | 2 | 3 | 278.8 | 151.0 |
| Compact | 2 | 4 | 291.7 | 160.6 |
| **Compact** | Both | **Median** | **277.85** | **158.20** |
| Multilingual | 1 | 1 | 293.2 | 274.4 |
| Multilingual | 1 | 2 | 325.6 | 168.0 |
| Multilingual | 1 | 3 | 311.7 | 183.4 |
| Multilingual | 1 | 4 | 323.9 | 168.3 |
| Multilingual | 2 | 1 | 300.9 | 201.4 |
| Multilingual | 2 | 2 | 320.5 | 171.1 |
| Multilingual | 2 | 3 | 318.9 | 193.8 |
| Multilingual | 2 | 4 | 327.4 | 161.1 |
| **Multilingual** | Both | **Median** | **319.70** | **177.25** |

All 16 runs returned the same cleaned picnic invitation quoted below. The download page rounds medians to the nearest millisecond. Results on fresh processes varied, especially on Multilingual. [See the paired build comparisons](#how-much-faster-is-a-full-dictation).

## Preview 1 · build 9 for comparison

Times are milliseconds.

| Model | Run | First live word | Stop to clean text | Model preparation |
| --- | ---: | ---: | ---: | ---: |
| Compact | 1 | 281.9 | 197.9 | 19,023.2 |
| Compact | 2 | 259.4 | 171.5 | 17,884.5 |
| Compact | 3 | 261.4 | 190.9 | 319.7 |
| Compact | 4 | 282.0 | 191.7 | 326.4 |
| Compact | 5 | 282.4 | 183.2 | 311.0 |
| **Compact** | **Median** | **281.9** | **190.9** | **326.4** |
| Multilingual | 1 | 299.9 | 246.8 | 21,424.5 |
| Multilingual | 2 | 288.1 | 179.2 | 310.1 |
| Multilingual | 3 | 294.2 | 173.9 | 311.7 |
| Multilingual | 4 | 299.5 | 202.6 | 322.2 |
| Multilingual | 5 | 297.5 | 171.4 | 342.6 |
| **Multilingual** | **Median** | **297.5** | **179.2** | **322.2** |

The small difference between models is well within the variation in these runs. Pick the language coverage you need.

### What ran in Preview 1

On 16 December 2026 we used a MacBook Air with an Apple M1, 16 GB of memory and macOS 27.2.1. A local replay harness alternated five runs of each speech model with networking blocked. Each run used the release recognition and cleanup code, bundled model files and sealed Metal library. The harness waited for both models, then simulated Fn and fed an 8.898-second synthetic English recording at speaking speed. Live words and the default English cleanup style were on.

The harness substituted recorded samples for the microphone, local shortcut events for global input, a timed cue and a private destination for another application. It compared all 142,362 samples at 16 kHz with the reference conversion. Each run selected the cleaned result. All ten delivered and copied the same full text.

> Let's meet by the old apple tree on Saturday morning. I'll bring the coffee and a picnic blanket. Could you pick up some fresh croissants from the bakery on your way?

The first word depends on when speech starts. Vocabulary, pauses, utterance length, language, microphone routing, hardware and other work on the Mac can all change the result. One clean clip tells you little about recognition accuracy in a crowded café. The [site demo](https://stephansturges.github.io/Zeg/) illustrates the UI and is separate from the timer.

## English cleanup on the base M1 in build 11

We compared the local source build with [build 10](https://github.com/stephansturges/Zeg/commit/e792c132de7de097dd9f8f5f05959eb18725e3e1)
on 17 December 2026. **Warm cleanup took 16.6% less time.** These figures
cover S1-mini alone. Preview 1 predates this work.

| Median of 12 alternating pairs | Build 10 | Build 11 |
|---|---:|---:|
| Time per warm cleanup | 94.8 ms | 79.1 ms |
| Metal dispatches per 28 cleanups | 48,504 | 32,574 |
| Process CPU instructions per batch | 1.65 billion | 1.42 billion |
| System GPU energy per batch | 19.47 J | 17.18 J |
| Average GPU power during a batch | 7.47 W | 7.84 W |
| Peak process footprint | 146.0 MiB | 146.8 MiB |
| Model preparation, including warmup | 491 ms | 516 ms |

Each timed batch ran the same 14 English examples twice in shuffled order
after a warmup. Build 11 finished first in all 12 pairs. GPU power rose
while the work ran, and energy per batch fell. The GPU counter includes
other activity on the Mac. It cannot predict battery life. Preparation
varied between runs and showed no reliable speedup.

We tried alternate Metal kernels, following the [Gimlet Labs approach](https://gimletlabs.ai/blog/ai-generated-metal-kernels).
The largest changes let adjacent tokens share work, combine normalization
with other operations and reuse the same weights across up to eight
proposed tokens. On 15 separate examples held back from tuning, the
mean cleanup time went from 94.9 to 79.3 ms. In a separate comparison,
all 353 vocabulary score rows matched build 10 bit for bit. The same
model still decides what to keep.

### How much of that reaches dictation?

With both speech models tested in turn, **recorded audio to selected
text fell from 230.8 to 214.1 ms**. We timed the controller from
submission of a complete recording to selection of the final text. This
includes recognition and any cleanup. It excludes microphone capture,
live previews, initial model loading and insertion into another app.

Each build processed the same six recordings on each model, in shuffled
order. We alternated builds, excluded one warmup pair and took the
median of eight batch averages. Build 11 was faster in all eight pairs.
Every recognition and selected result matched, including the decision
to use or skip cleanup. The French example skipped English cleanup and
showed no speedup (126.4 to 130.5 ms). This small benchmark measures
latency on one Mac. Assessing recognition accuracy takes a broader sample.

We also replayed the 8.90-second clip above at speaking speed with live
previews on, three times per model. The first run of each model took
25–30 seconds to prepare and 490–577 ms from stop to clean text. The
four cached runs took 0.48–0.73 seconds to prepare and 152–183 ms from
stop to clean text. The first preview arrived in 265–319 ms across all
six runs. This clock ends before delivery to an external app.

## When macOS reclaims memory

A loaded model can still need data from disk. In one build 11 replay
after speech model preparation, English cleanup read 456 MiB and took
381 ms. Repeating the same text took 70 ms with zero disk reads. The
model and context had each loaded only once.

Build 12 samples a page in each layer when Metal generation starts.
If pages are missing, it asks macOS to read ahead in batches of up
to 32 MiB, capped at half the memory currently unused. Zeg checks for
cancellation between batches. An expired cleanup request keeps the
warmed Metal session available for the next dictation.

We tested this separately on the same M1 by evicting pages from an
isolated copy of the bundled model. We replayed the same English clip
through Compact and measured cleanup after recognition. In all 52 runs,
including partial evictions, the selected text matched the warmup.

| Median time for English cleanup | Build 11 | Build 12 |
|---|---:|---:|
| Weights still in memory, 14 runs per build | 69.9 ms | 70.1 ms |
| All weights evicted, 6 runs per build | 368.5 ms | 232.3 ms |

With all weights evicted, both builds read 456 MiB. Process CPU time
rose from 41 to 51 ms. The median number of page-ins fell from 509
to 60. The warm runs read nothing from disk.

We also evicted the weights three seconds into the 8.90-second replay
at speaking speed. With 1.4–1.6 GiB free before stopping, the median
time from stop to clean text fell from **439 to 315 ms**. Build 12
won all four pairs, two per speech model. With little memory available,
Zeg limits or skips read-ahead. We saw stops as slow as 639 ms on
build 11 and 644 ms on build 12 in a separate run under load.

## What changed in build 14

On the base M1, English cleanup took **47.9 ms per example**, down from
71.9 ms in build 13. Zeg proposes likely continuations, including punctuation
and numbers. S1-mini still checks each token. When a proposal is wrong,
Zeg discards the rest of that guess and continues from the model’s choice.
On M1, the Metal kernel can also pick winners within small groups of scores
before the CPU makes the final comparison.

| Median of six alternating runs | Build 13 | Build 14 |
|---|---:|---:|
| Time per warm cleanup | 71.9 ms | 47.9 ms |
| Metal dispatches per 28 cleanups | 32,574 | 13,338 |
| GPU energy per batch | 17.58 J | 12.63 J |
| Average GPU power during a batch | 8.76 W | 9.42 W |
| Peak process footprint | 146.1 MiB | 126.1 MiB |

Each batch repeated the same 14 English examples twice in shuffled order.
The GPU drew more power for less time. The energy counter includes other
work on this Mac. With the new Metal projection already enabled, improving
the guesses reduced mean cleanup on 15 separate examples from 78.0 to
63.6 ms. Both CPU and Metal passed the 16 release examples with the same
outputs as their respective build 13 runs.

### How much faster is a full dictation?

For six recordings through each speech model, the time from submitting
complete audio to selecting text went from **171 to 158 ms** per recording.
That’s the median of four paired batches with matching text. The measurement
includes speech recognition and any cleanup. It excludes live preview,
model loading and pasting into another app.

We also replayed the same 8.90-second clip at speaking speed with live
previews. With two sessions of four dictations per build and model, median
stop-to-result times went from 172 to 158 ms for Compact and 185 to 177 ms
for Multilingual. This clip already needs very few corrections. Across the
six repeat dictations per model, Compact went from 155 to 158 ms and
Multilingual from 177 to 170 ms. A separate set of four fresh processes
was slower on Multilingual, going from 183 to 202 ms. First use and memory
pressure still matter.

The first preview arrived in 278 ms for Compact and 320 ms for Multilingual
in the two-session test (medians). These times measure text reaching the
preview. The word animation runs independently of recognition and insertion.

## Why this can be quick

Zeg converts incoming audio as you speak. For longer sessions it can process completed speech windows early and verify them against the final recording before reuse. The small preview is provisional. The full audio determines the final text. The speech encoder is configured for CPU and Neural Engine execution through Core ML. English cleanup combines local edits and S1-mini by Superwhisper with Metal acceleration and a CPU fallback.

For the code, see the [audio buffer](../Sources/ZegCore/AudioCaptureService.swift), [speech engine](../Sources/ZegCore/TranscribePsyEngine.swift) and [dictation controller](../Sources/ZegCore/DictationController.swift). The repository’s [latency profiles](../Research/latency/README.md) and [lifecycle measurements](../Research/lifecycle-latency/README.md) exercise different scenarios with their own clocks.
