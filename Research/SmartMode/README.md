# Smart Mode

[Build Zeg](../../Documentation/BUILDING.md) · [Try it](../../Documentation/USING.md#smart-mode) · [Adapter and prompt](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/ff07f90afa6a51bd2536a5a839a8bafc6e59a0c0)

Smart Mode rewrites and inserts your dictation when you stop. Say “I'll be there at six. Scratch the last sentence. I might arrive early.” A good draft removes the promise about six o’clock and keeps “might”. Right-click **Copy transcription** for the original. An editor can remove a real detail along with the false start.

## How it works

1. The speech recognizer supplies its final transcript. Smart Mode skips ordinary Quick cleanup.
2. [SmartMessage.swift](../../Sources/ZegCore/SmartMessage.swift) uses the same ChatML instruction used for fine-tuning, in every language. Only the fixed prefix and suffix are tokenized with control markers enabled. The transcript is literal text.
3. [SharedEditorClient.swift](../../Sources/ZegApp/SharedEditorClient.swift) sends one request over a private pipe to a [local helper](../../Sources/ZegSmart/main.swift) with network access disabled. Quick and Smart use one loaded Q4_K_M base from **S1-mini by Superwhisper**. Each has its own decoder context. Only the [Smart decoder](AdapterWorker.cpp) applies the [Zeg LoRA](../../Models/SmartMode.json) at scale 1.0. The helper keeps the fixed instructions ready between requests and discards the previous dictation from the active context.
4. The worker proposes spans from the input, checks the proposals against greedy predictions and streams only accepted tokens. The app validates the finished text in [SmartIntegrity.swift](../../Sources/ZegApp/SmartIntegrity.swift). Completed drafts insert automatically, including those with warnings. Hard failures leave the original available to copy. The checks can miss changes in meaning.

The adapter was trained on synthetic text. Its model card reports separate validation and blind results, including the later checkpoint that beat the selected one on the blind panel. The tests cover 25 languages with uneven quality. They do not predict how often a given speaker will get the result they want.

## Performance work

**Pull requests welcome.** Our tuning and local timing work used a 16 GB M1 MacBook Air. Faster paths for other Apple silicon Macs would be especially useful.

- Smart Mode has room for Metal kernels that reduce the extra reads and intermediate results from applying the low-rank adapter. Start in [the worker](AdapterWorker.cpp) and [the vendored Metal backend](../../Vendor/LlamaLocal/ggml/src/ggml-metal). Keep the original result available as a reference.
- For speech recognition or Quick cleanup, test on the chip you have. Document where a fast path wins, and keep a fallback for devices where it loses.

Include the chip, memory, OS, SDK, model revisions and a repeatable comparison on the same inputs. Separate first load from a warm run. Show elapsed time and peak memory, energy per utterance when possible, and any change to the text. A fast answer that drops a name or number is a regression. Use synthetic examples in public reports. See [Contributing](../../CONTRIBUTING.md) for the local checks and privacy constraints.
