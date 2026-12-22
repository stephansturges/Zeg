# Smart Mode

[Build Zeg](../../Documentation/BUILDING.md) · [Try it](../../Documentation/USING.md#smart-mode) · [Adapter and prompt](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/181db5031bb80eebe6e645f1712965757a50adb3)

Smart Mode rewrites and inserts your dictation when you stop. Say “I'll be there at six. Scratch the last sentence. I might arrive early.” A good draft removes the promise about six o’clock and keeps “might”. Right-click **Copy** for the original. An editor can remove a real detail along with the false start.

## Where the model came from

Superwhisper fine-tuned [Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B) to create [S1-mini](https://huggingface.co/superwhisper/s1-mini). We froze the parameters reconstructed from [S1-mini Q4_K_M](../../Models/s1-mini-gguf.json) and trained a separate LoRA for Smart Mode. Quick cleanup never applies that adapter. [Examples and training results](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA).

## How it works

1. The speech recognizer supplies its final transcript. Smart Mode skips ordinary Quick cleanup.
2. [SmartMessage.swift](../../Sources/ZegCore/SmartMessage.swift) uses the same ChatML instruction used for fine-tuning, in every language. Only the fixed prefix and suffix are tokenized with control markers enabled. The transcript is literal text.
3. [SharedEditorClient.swift](../../Sources/ZegApp/SharedEditorClient.swift) sends one request over a private pipe to a [local helper](../../Sources/ZegSmart/main.swift) with network access disabled. Quick and Smart use one loaded Q4_K_M base from **S1-mini by Superwhisper**. Each has its own decoder context. Only the [Smart decoder](AdapterWorker.cpp) applies the [Zeg LoRA](../../Models/SmartMode.json) at scale 1.0. The helper keeps the fixed instructions ready between requests and discards the previous dictation from the active context.
4. The worker proposes spans from the input, checks the proposals against greedy predictions and streams only accepted tokens. The app validates the finished text in [SmartIntegrity.swift](../../Sources/ZegApp/SmartIntegrity.swift). Completed drafts insert automatically, including those with warnings. Hard failures leave the original available to copy. The checks can miss changes in meaning.

## What changed in 0.1.4

**Same editor, better decisions about which edits to return.** In [case 6792](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test?row=6792), Anika’s 26 becomes 43 after the speaker mentions Marco’s 18. The editor had already done the right thing. The app blocked the draft because it saw a missing 26.

[SmartQuantityCorrection.swift](../../Sources/ZegApp/SmartQuantityCorrection.swift) checks whether the speaker clearly replaced one amount. The app checks names, amounts, units and surrounding wording before excusing the retired number from the missing-number check. A returned correction still carries **Check numbers**. A conflicting draft leaves the original available through **Copy**. This changes neither the prompt nor the model weights.

[Interactive graph](https://stephansturges.github.io/Zeg/?panel=position#climb) · [Changed cases](replay-0.1.4.csv) · [Counts by panel and language](replay-0.1.4.json)

| Quantity corrections | Cases | 0.1.3 matches returned | 0.1.4 matches returned |
| --- | ---: | ---: | ---: |
| English | 96 | 48 | 94 |
| French | 96 | 44 | 90 |
| German | 96 | 48 | 96 |
| Dutch | 96 | 46 | 89 |
| **Total** | **384** | **186 (48.4%)** | **369 (96.1%)** |

The editor produced 369 matching drafts in both columns. The old check withheld 183 of them. The new one returned all 369 and withheld the other 15, including two incorrect drafts that previously got through.

**How we counted.** We froze the [0.1.3 predictions and scorer](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/tree/0fc3fb12b9efc301b6168337d28048c7710e9db7). Of 12,035 synthetic cases, 11,986 had a complete draft. We sent each saved draft and its source through the old and new [Swift checks](../../Sources/ZegApp/SmartIntegrity.swift). The old check reproduced the recorded output, warning and refusal on every complete row. The [scorer](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/0fc3fb12b9efc301b6168337d28048c7710e9db7/score.py) compares words, numbers, layout and selected punctuation. Withheld drafts score as misses. The graph keeps the original panel denominators, including incomplete predictions as misses.

- Returned matches rose from 7,659 to 7,887 across the complete rows. All 228 recoveries were verbatim reference answers. They comprise 183 quantity corrections, 44 mixed edits and one contrast case. No previously matching draft was lost.
- Five more drafts were withheld. Row 5905 moved an old amount into the correction. Rows 6393 and 6599 kept the instruction to swap after making the swap. Row 7142 dropped a packing request. Row 7151 exchanged two bird counts. Fourteen other refusals changed reason.
- To check the changes, join the CSV’s `id` to the `0.1.3` rows in `results/outputs.jsonl` and to `cases/test.jsonl`. `case_row` is the zero-based case row in that snapshot. For `returned` use the reference text and the number warning. For `held` and `reason` the returned text is empty. All other returned texts are unchanged.

These examples informed development and share templates. The replay isolates the check on saved text. It cannot establish accuracy on new speech, multiple simultaneous corrections or the other 21 languages. Three-way choices remain a weak spot. Zeg still silently kept a discarded choice on 115 of 816 cases.

**Continue dictation** joins original transcripts in memory. At the next stop Smart Mode makes one fresh request with that combined source, even if an earlier rewrite dropped a sentence. A revision to text already inserted is available as a complete note through **Copy**. [How to continue safely](../../Documentation/USING.md#continue-dictation).

## What changed in 0.1.3

We trained Smart Mode to distinguish similar requests with different answers. “Scratch that last part” and “actually, keep it” can share nearly all their words. A useful editor has to follow both instructions.

The final supervised round used 115,200 pairs across 25 languages. Of the 230,400 messages, 153,600 were new, 22,824 were at least 200 words long and 2,755 reached 500 words. The data combined synthetic dictations with a [reviewed public subset](../../Documentation/MODEL_PROVENANCE.md). We used no Zeg user recordings or transcripts. The released adapter is editor E after 2,400 updates in this round. The prompt, local inference code, speech models and Quick cleanup stayed the same.

| Synthetic comparison | 0.1.2 | 0.1.3 |
| --- | ---: | ---: |
| Mixed challenge | 1,905/4,896 | 3,555/4,896 |
| Both instructions right in the same challenge pair | 556/2,448 | 1,490/2,448 |
| New difficult messages | 38/324 | 68/324 |
| Everyday examples | 378/400 | 390/400 |

We ran one request at a time per worker on NVIDIA GPUs and scored the result after the portable Zeg checks. A match required the reference words and structure, with some allowances for case and punctuation. Withheld drafts counted as misses. The first two rows score the same inputs. We used that challenge during development, templates repeat and the checks can reject valid paraphrases. These figures measure specific editing tasks. Results on new speech and on a Mac can differ.

**Where to be careful.** In 816 three-option examples, 0.1.3 silently returned a withdrawn option and omitted the requested one 115 times, up from 31 with 0.1.2. In 94 of those 115 failures, the last option was the intended choice. A check for missing numbers can also withhold a valid correction. Review choices, amounts and negations. Hover over the result, right-click **Copy** and choose **Copy original** to recover the transcript.

## What changed in 0.1.2

We continued training the 0.1.1 adapter on 184,320 additional synthetic dictations across 25 languages. We used one instruction throughout. The speech models, Quick cleanup and inference code stayed the same.

| Synthetic development task | 0.1.1 | 0.1.2 |
| --- | ---: | ---: |
| Numbered lists | 1/30 | 22/30 |
| Parenthetical asides | 1/29 | 20/29 |
| Reinstate a cancelled idea | 1/29 | 21/29 |
| Drop only the last point | 27/29 | 24/29 |
| Correct a sound-alike | 0/30 | 0/30 |
| All tasks, including earlier formats | 288/524 | 383/524 |

We scored the text Zeg would insert after its safeguards. Each version saw the same synthetic transcripts. We used these examples to guide development. The results can overstate performance on new speech. On an earlier multilingual check with different criteria, the score fell from 1,003 to 981 out of 1,184.

In seven of eight additional paired scripts, asking to keep a sentence produced the same draft as asking to drop it. Inspect commitments, names and conditions before using the text. If a sentence should stay, say it once and continue. Hover over the result and right-click **Copy** to recover the original.

## Evaluation data

[Inspect 35 examples](https://stephansturges.github.io/Zeg/#edits) · [User guide](../../Documentation/SMART_MODE.md) · [Adapter](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA) · [Training](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training) · [Evaluation](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval)

The three supervised stages used 9,830,400 rows, including replays. The training release includes 57,408 additional prompts from two reinforcement experiments. 0.1.3 continues D with supervised targets. We kept policy weights on separate experimental branches.

The [12,035 cases](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test) and [43,577 recorded outputs](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/predictions/test) include draft text, completed edits, warnings and withholds. The [scorer](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/score.py) uses the Python standard library. See [all 18 panels](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/Tables.md) and the breakdowns by [language](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/languages.csv), [task](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/task.csv) and [length](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/length.csv).

No normalized evaluation input exactly matched a supervised input in C, D or E. [Twenty targets did match](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/training-overlap.csv). We also report [scores excluding those cases](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/unseen-target.csv). The public suite includes templates used during development. Use fresh scenarios for a blind comparison.

Our [Public dataset notes and reproducible audit](../../Documentation/DATASET_NOTES.md) cover held-out overlap, conflicting references and which tasks each source measures.

## Performance work

**Pull requests welcome.** Our tuning and local timing work used a 16 GB M1 MacBook Air. Faster paths for other Apple silicon Macs would be especially useful.

- Smart Mode has room for Metal kernels that reduce the extra reads and intermediate results from applying the low-rank adapter. Start in [the worker](AdapterWorker.cpp) and [the vendored Metal backend](../../Vendor/LlamaLocal/ggml/src/ggml-metal). Keep the original result available as a reference.
- For speech recognition or Quick cleanup, test on the chip you have. Document where a fast path wins, and keep a fallback for devices where it loses.

Include the chip, memory, OS, SDK, model revisions and a repeatable comparison on the same inputs. Separate first load from a warm run. Show elapsed time and peak memory, energy per utterance when possible, and any change to the text. A fast answer that drops a name or number is a regression. Use synthetic examples in public reports. See [Contributing](../../CONTRIBUTING.md) for the local checks and privacy constraints.
