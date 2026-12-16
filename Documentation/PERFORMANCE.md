# How fast is Zeg?

On an M1 MacBook Air, the first live word arrived in about three tenths of a second. With the models ready, a short English recording took about two tenths of a second to finish after the stop gesture, including cleanup. These are replay measurements for **0.1.0, preview 1 (build 9)**. They describe one clip on one machine.

## The clocks

- **First live word** starts when replay capture opens. It ends when the dictation controller sends the first nonempty preview to the overlay. In all ten runs the first word was “Let’s.” The figure excludes the shortcut, start cue, opening a physical mic, screen drawing and fade-in.
- **Stop to clean text** starts at the simulated stop gesture. It includes finishing the audio buffer, final recognition, checking the language, selecting the English cleanup result and returning to idle with an in-memory destination. A real app’s Accessibility or clipboard delivery time is outside this measurement.
- **Model preparation** is a separate interval before dictation, from starting preparation until speech recognition and cleanup are both ready. It includes cold and cached loads. We saw 17.9–21.4 seconds on the slower loads and 0.31–0.34 seconds on the faster ones. Your first launch or model change can take longer. Zeg shows a loading ring when you switch.

## All ten runs

Times are milliseconds. The page shows the two dictation medians rounded to the nearest millisecond.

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

## What ran

On 16 December 2026 we used a MacBook Air with an Apple M1, 16 GB of memory and macOS 27.2.1. A local replay harness alternated five runs of each speech model with networking blocked. Each run used the release recognition and cleanup code, bundled model files and sealed Metal library. The harness waited for both models, then simulated Fn and fed an 8.898-second synthetic English recording at speaking speed. Live words and the default English cleanup style were on.

The harness substituted recorded samples for the microphone, local shortcut events for global input, a timed cue and a private destination for another application. It compared all 142,362 samples at 16 kHz with the reference conversion. Each run selected the cleaned result. All ten delivered and copied the same full text.

> Let's meet by the old apple tree on Saturday morning. I'll bring the coffee and a picnic blanket. Could you pick up some fresh croissants from the bakery on your way?

The first word depends on when speech starts. Vocabulary, pauses, utterance length, language, microphone routing, hardware and other work on the Mac can all change the result. One clean clip tells you little about recognition accuracy in a crowded café. The [site demo](https://stephansturges.github.io/Zeg/) illustrates the UI and is separate from the timer.

## Why this can be quick

Zeg converts incoming audio as you speak. For longer sessions it can process completed speech windows early and verify them against the final recording before reuse. The small preview is provisional. The full audio determines the final text. The speech encoder is configured for CPU and Neural Engine execution through Core ML. English cleanup combines local edits and S1-mini by Superwhisper with Metal acceleration and a CPU fallback.

For the code, see the [audio buffer](../Sources/ZegCore/AudioCaptureService.swift), [speech engine](../Sources/ZegCore/TranscribePsyEngine.swift) and [dictation controller](../Sources/ZegCore/DictationController.swift). The repository’s [latency profiles](../Research/latency/README.md) and [lifecycle measurements](../Research/lifecycle-latency/README.md) exercise different scenarios with their own clocks.
