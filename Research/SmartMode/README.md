# Smart Mode

[Build Zeg](../../Documentation/BUILDING.md) · [Try it](../../Documentation/USING.md#smart-mode) · [Adapter and prompt](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/afa543fead6e529274755835ca2717cf19090e45)

Smart Mode rewrites and inserts your dictation when you stop. Say “I'll be there at six. Scratch the last sentence. I might arrive early.” A good draft removes the promise about six o’clock and keeps “might”. Right-click **Copy** for the original. An editor can remove a real detail along with the false start.

## Where the model came from

Superwhisper fine-tuned [Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B) to create [S1-mini](https://huggingface.co/superwhisper/s1-mini). We froze the parameters reconstructed from [S1-mini Q4_K_M](../../Models/s1-mini-gguf.json) and trained a separate LoRA for Smart Mode. Quick cleanup never applies that adapter. [Examples and training results](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA).

## How it works

1. The speech recognizer supplies its final transcript. Smart Mode skips ordinary Quick cleanup.
2. [SmartMessage.swift](../../Sources/ZegCore/SmartMessage.swift) uses the same ChatML instruction used for fine-tuning, in every language. Only the fixed prefix and suffix are tokenized with control markers enabled. The transcript is literal text.
3. [SharedEditorClient.swift](../../Sources/ZegApp/SharedEditorClient.swift) sends one request over a private pipe to a [local helper](../../Sources/ZegSmart/main.swift) with network access disabled. Quick and Smart use one loaded Q4_K_M base from **S1-mini by Superwhisper**. Each has its own decoder context. Only the [Smart decoder](AdapterWorker.cpp) applies the [Zeg LoRA](../../Models/SmartMode.json) at scale 1.0. The helper keeps the fixed instructions ready between requests and discards the previous dictation from the active context.
4. The worker proposes spans from the input, checks the proposals against greedy predictions and streams only accepted tokens. The app validates the finished text in [SmartIntegrity.swift](../../Sources/ZegApp/SmartIntegrity.swift). Completed drafts insert automatically, including those with warnings. Hard failures leave the original available to copy. The checks can miss changes in meaning.

## What changed in 0.1.5

[Play the shuffle test](https://stephansturges.github.io/Zeg/#rotation) · [LoRA](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/afa543fead6e529274755835ca2717cf19090e45) · [Corpus](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training/tree/a785645c89aa748f71b92ff2f2b5da529b2ab748) · [Paired outputs](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/tree/7a38d2543ff04aa82a25240c1415338857600b60) · [Run record](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/metrics/selection-g.json)

On 1,584 unseen messages, Smart Mode matched the intended edit 637 times, up from 472 in 0.1.4. On 720 shuffled choices it went from 292 to 403. The harder cases deserve a look. On the 264 requests to pick one alternative in the unseen messages, wrong choices without a warning rose from 15 to 22. Neither editor fully matched any of the 89 complex messages over 400 words in that set.

### What we trained

We kept the 0.1.4 inference path, 4-bit S1-mini base, one editing instruction and output checks. The change is in the 20 MB adapter. We started from editor E, the adapter in 0.1.3 and 0.1.4, and used two RTX A6000s for training and evaluation. No user dictation entered the corpus.

**Supervised G.** We rotated alternatives, changed the spoken instruction and added keep-all controls. Among 184,320 messages in 25 languages were 19,200 choice examples, 58,032 inputs of at least 200 words and 26,450 of at least 400. Each of 1,920 updates used 48 pairs and covered every language. We weighted longer replies by a capped square root of their length. For paired choice answers we gave the first three tokens starting at their first difference triple weight within the answer. We tested the changes together. This comparison cannot tell us which change mattered most.

**Selective group relative policy optimization (GRPO).** We drew 110,592 completions across 13,824 prompts from G1440 and its successors, eight per request. There were 3,489 groups with sufficiently clear successes and failures for the same request. Of these, 3,257 groups (23,574 completions) actually contributed policy gradients over 142 updates. We used unambiguous all-pass groups to discourage drift. We replayed reference answers and limited drift from E at tokens where E predicted the intended next token. See the [consumption counts](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/metrics/selection-g.json) and [training references](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training/tree/a785645c89aa748f71b92ff2f2b5da529b2ab748/reinforcement/g_grpo).

### Which checkpoint?

G numbers count supervised updates. R numbers count 96-prompt windows seen by the policy. E is the existing editor. Matches are whole returned messages. A silent error here means the editor returned a rejected option without the requested one and gave no warning. Lower is better for that column. The speech set contains synthetic transcripts from both recognizers, including 20 blank recognitions counted as misses.

| Candidate | Both messages in a pair / 384 | Choose / 720 | Wrong with no warning ↓ | Keep all / 240 | Long edits / 96 | Long unchanged / 96 | Reset / 204 | ASR / 792 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| E | 28 | 41 | 40 | 67 | 5 | 43 | 135 | 159 |
| G480 | 51 | 76 | 45 | 98 | 19 | 60 | 132 | 148 |
| G960 | 53 | 91 | 41 | 106 | 26 | 61 | 129 | 145 |
| G1440 | 57 | 93 | 38 | 106 | 25 | 62 | 135 | 150 |
| G1920 | 54 | 93 | 37 | 109 | 26 | 63 | 130 | 149 |
| R93 | 59 | 101 | 33 | 115 | 29 | 68 | 139 | 139 |
| **R144** | **63** | **101** | **35** | **114** | **30** | **72** | **138** | **142** |

The app uses **R144** from 1,440 supervised updates (138,240 messages) followed by 142 selective GRPO updates (13,824 prompts). After the supervised round, the reinforcement stage added 20 matches on 768 development messages and 10 on 96 long notes that should stay intact. It had eight fewer matches on 792 transcripts from synthesized speech. This stage included supervised replay, so the comparison measures the combined effect.

**Why a correct draft can disappear.** “Choose the middle of three prices” needs two numbers removed. A safeguard that looks for missing numbers can interpret that as data loss. For R144, the 360 numeric choice instructions produced 163 matching drafts and 0 returned matches. The missing-figure check withheld 163 of those correct drafts. Among the 360 word choices we got 101 matching drafts and 101 returned matches. The narrower [two-value correction rule](#what-changed-in-014) still applies. On the 1,584 unseen messages, the [missing-number check](../../Sources/ZegApp/SmartIntegrity.swift) withheld 74 of the new model’s 711 matching drafts. It also withheld wrong edits. These counts do not justify allowing arbitrary number deletions.

### What happened on different material?

We locked the candidate before opening the reserved second set of stories (V2) and measuring the shuffle test. The first four comparisons in this table helped us select the editor. V1 had been used for earlier research. The historical replay includes some cases already seen in selection. Panels overlap, so the results stay separate.

| Comparison | Rows | Draft matches | Matches returned | Gained | Lost |
|---|---:|---:|---:|---:|---:|
| [Development](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/cases/g/development.jsonl) | 768 | 226 → 391 | 214 → 357 | +163 | −20 |
| [Select an option or keep all](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/cases/g/choices.jsonl) | 960 | 212 → 378 | 108 → 215 | +125 | −18 |
| [Recognized speech](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/cases/g/speech.jsonl) | 792 | 159 → 142 | 159 → 142 | +9 | −26 |
| [Long editing and preservation](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/cases/g/retention.jsonl) | 192 | 49 → 104 | 48 → 102 | +63 | −9 |
| [Earlier stories](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/cases/g/v1.jsonl) | 3,168 | 1,104 → 1,476 | 1,027 → 1,348 | +392 | −71 |
| [Reserved stories](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/cases/g/v2.jsonl) | 1,584 | 511 → 711 | 472 → 637 | +201 | −36 |
| [Shuffled choices](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/cases/g/rotations.jsonl) | 720 | 449 → 581 | 292 → 403 | +123 | −12 |
| [Historical replay](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/results/outputs-0.1.5.jsonl) | 12,035 | 8,270 → 8,448 | 7,887 → 8,029 | +571 | −429 |

Each arrow compares 0.1.4 with 0.1.5. We replayed the exported adapters with one greedy request at a time on CUDA and the Swift output checks. The Metal worker on a Mac may produce different words. A match requires the reference words and line structure under [the scorer](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/score.py). Case and much punctuation are ignored. Warnings can accompany correct text. Blank or withheld drafts count as misses.

We compared full inputs against prior training inputs, and full target messages against targets, after normalization for Unicode, capitalization and surrounding whitespace. None of the 8,184 new cases repeated a nonempty string across the corresponding [earlier training fields](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/metrics/older-reuse-g.json). [Check G and its reinforcement prompts separately](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/metrics/reuse-g.json). This cannot rule out template overlap.

On the reserved stories the change was +10.4 percentage points. A 95% bootstrap interval resampling the 704 story groups runs from +8.6 to +12.2 points. These are synthetic messages, so the interval describes this test.

**Keeping a note intact and rewriting it are different tasks.** All 89 stories over 400 words combined multiple edits or referred back to earlier parts of a dictation. Both editors read them in full. All references fit. R144 ran out of generation space 23 times, down from 46. Its checks withheld another 54 drafts, including 53 for missing numbers. Of the 12 edited results that got through, 11 showed warnings. None of those edits matched the whole reference. [Breakdown of the 89 messages](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/metrics/long-g.json).

**Three-way choices.** On the 132 word choices in the reserved stories, 16 → 25 matched. Unflagged wrong options rose from 15 → 22. On 132 numeric choices, 18 → 45 raw drafts matched and neither editor returned a full match. Check which alternative survived before sending.

**Same object, different position.** Across 144 targets in 48 scenes, the number of times all three positions worked went from 20 to 55. On 576 single-object requests, wrong alternatives without warnings changed from 43 → 11. The [interactive scene](https://stephansturges.github.io/Zeg/#rotation) includes its successes and failures. We chose the scene before scoring it. The counter needs a complete wrong option. In [one French example](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/rotations/test?row=222), the previous editor combined “le gâteau au citron” and “la brioche au sucre” into “le gâteau au sucre.” The whole-message score caught that error. The wrong-choice counter missed it.

**Existing quantity checks.** We kept the correction rule from 0.1.4. Of 384 earlier quantity edits, draft matches changed from 369 → 382 and returned matches from 369 → 382. That lets us separate the effect of this retraining from the earlier change in output checks.

**Outside Zeg.** For 19,324 reference comparisons on 18,397 distinct public transcripts, E had 3,430 exact matches, 5,922 word-and-layout matches and 2,292 untouched inputs where a reference differed. The selected editor had 3,677 exact matches, 6,122 word-and-layout matches and 3,085 untouched inputs where a reference differed. These datasets have different instructions, missing context and some unreliable targets. [Source-by-source results](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/eed2abf4015a42c4de31a5e0150148464cbdde68/metrics/transfer-g.json) · [Known problems](../../Documentation/DATASET_NOTES.md).

To recompute the case-level results, download the [evaluation](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/tree/7a38d2543ff04aa82a25240c1415338857600b60) and run `python3 summarize.py` in its root. Compare the JSON with [the published counts](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/7a38d2543ff04aa82a25240c1415338857600b60/metrics/g.json). The paired cases include the actual drafts, returned text, warnings and references. Training and evaluation on Zeg’s synthetic examples are subject to [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The [notices](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training/blob/a785645c89aa748f71b92ff2f2b5da529b2ab748/NOTICE.md) identify third-party material.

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

[New in 0.1.5](#what-changed-in-015) · 8,184 additional paired cases, 12,035 historical replays and results for the supervised and GRPO stages. Across all releases the training corpus now includes 10,014,720 supervised rows counting replays and 71,232 reinforcement prompts.

### Earlier releases through 0.1.4

[Inspect 35 examples](https://stephansturges.github.io/Zeg/#edits) · [User guide](../../Documentation/SMART_MODE.md) · [Adapter](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA) · [Training](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training) · [Evaluation](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval)

The first three supervised stages used 9,830,400 rows, including replays. The earlier training release included 57,408 additional prompts from two reinforcement experiments. 0.1.3 continues D with supervised targets. We kept policy weights on separate experimental branches.

The [12,035 cases](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test) and [43,577 recorded outputs](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/predictions/test) include draft text, completed edits, warnings and withholds. The [scorer](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/score.py) uses the Python standard library. See [all 18 panels](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/Tables.md) and the breakdowns by [language](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/languages.csv), [task](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/task.csv) and [length](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/length.csv).

No normalized evaluation input exactly matched a supervised input in C, D or E. [Twenty targets did match](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/training-overlap.csv). We also report [scores excluding those cases](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/unseen-target.csv). The public suite includes templates used during development. Use fresh scenarios for a blind comparison.

Our [Public dataset notes and reproducible audit](../../Documentation/DATASET_NOTES.md) cover held-out overlap, conflicting references and which tasks each source measures.

## Performance work

**Pull requests welcome.** Our tuning and local timing work used a 16 GB M1 MacBook Air. Faster paths for other Apple silicon Macs would be especially useful.

- Smart Mode has room for Metal kernels that reduce the extra reads and intermediate results from applying the low-rank adapter. Start in [the worker](AdapterWorker.cpp) and [the vendored Metal backend](../../Vendor/LlamaLocal/ggml/src/ggml-metal). Keep the original result available as a reference.
- For speech recognition or Quick cleanup, test on the chip you have. Document where a fast path wins, and keep a fallback for devices where it loses.

Include the chip, memory, OS, SDK, model revisions and a repeatable comparison on the same inputs. Separate first load from a warm run. Show elapsed time and peak memory, energy per utterance when possible, and any change to the text. A fast answer that drops a name or number is a regression. Use synthetic examples in public reports. See [Contributing](../../CONTRIBUTING.md) for the local checks and privacy constraints.
