# Public dictation datasets · field notes

Snapshot of 21 December 2026 · [Source revisions and file hashes](../Research/PublicData/PublicSources.json) · [Measured counts](../Research/PublicData/findings.json) · [Reproduce the audit](#reproduce-the-audit)

These notes accompany Zeg's research into an on-device text editor. They record what a model could learn from each source, which comparisons would be misleading and how to find the affected examples. This audit covers the sources as published. We keep the original data separate from any reviewed variants.

**Zeg 0.1.5 update.** G revisits 28 credited training pairs. The [ledger](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training/blob/a785645c89aa748f71b92ff2f2b5da529b2ab748/credits/changes.json) records the inputs and edits. The [transfer comparison](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/eed2abf4015a42c4de31a5e0150148464cbdde68/metrics/transfer-g.json) covers 19,324 reference comparisons on 18,397 distinct nonempty transcripts. None of the full input strings recur in the G supervised or reinforcement examples after Unicode NFC normalization, lowercasing and trimming. This check can miss near-duplicates. It makes no claim about exposure during upstream pretraining. The same source can have more than one defensible answer. We include aggregate scores and keep the external evaluation rows out of our download.

**Zeg 0.1.3 update, 22 December.** We selected 172 examples from the training split of Abhishek Barali’s Dictation Cleanup Dataset for D and added 172 companion inputs. E replayed 28 of those pairs. The external evaluation cases stayed out of training. See the [credits and changes](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training/blob/main/NOTICE.md), [aggregate comparisons](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/public-comparisons.csv) and [Zeg’s own evaluation](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval). The source counts below still refer to the 21 December snapshot.

**Start with the task.** A recognizer should transcribe a speaker saying “scratch that”. An editor may need to remove the preceding sentence. A writer explaining the command needs both sentences to survive. Audio references, literal transcripts and intended messages answer different questions.

## What to check first

| Finding | Why it matters | Action |
| --- | --- | --- |
| The same input and answer occur on both sides of a split | A model can remember a pair | Show the official result and a separate deduplicated view. Remove matching families before training. |
| Different inputs lead to the same answer | A template or common phrase can recur naturally | Separate reused and novel targets. Inspect long matches before drawing conclusions. |
| Two answers fit the same words | Context, formatting settings or conventions may be missing | Provide the available context or accept alternatives. Flag unsupported insertions separately. |
| A number changes | A speaker can revise a quantity, an ASR engine can lose a word or a reference can silently change the facts | [Check what licenses the change](#when-can-an-editor-change-a-number). Score preservation and intended changes separately. |
| The answer is a placeholder or the reference is unavailable | The score has no valid target | Exclude it from that metric and count exclusions. Keep intentional silence as its own test. |
| Zeg refuses or modifies a valid answer | An app rule can override the best model | Replay the reference through the app and report raw drafts, actual insertion candidates, warnings and blocks separately. |

## Direct tests of the editor

### [Dictation Cleanup Dataset](https://github.com/AbhishekBarali/dictation-cleanup-dataset/tree/a587a62960bc40b24c717c2524d03062c9208ffa) · Abhishek Barali

The **123** benchmark cases all occur in the **374** held-out cases with identical IDs, inputs and expected answers. Count them once. Exactly **184** held-out rows should remain unchanged and **190** require edits. Copying everything therefore gets 49.2% exact match. Always report both groups. The single exact training pair that also appears in evaluation is silence to silence.

The preservation check matters especially on long dictations. Of 141 evaluation inputs with at least 200 whitespace-delimited words, **71** require no change. Training contains 355 such controls among 748 long examples. Report how many unedited answers fit in the output budget, how many were copied correctly, and whether the rest lost words or only changed punctuation.

The training file uses `output` and the evaluation file uses `expected`. Of 3,337 training pairs, 1,526 are byte-for-byte unchanged after JSON decoding. Removing leading and trailing whitespace gives the documented 1,535. There are 22 empty targets. Rows 1,291–1,292 and 1,295–1,296 in `train-3337.jsonl` pair identical inputs with different layout choices, including an inline list versus bullets. Preserve valid alternatives when scoring and avoid contradictory single-answer supervision. The repository lists CC BY 4.0.

### [Fluid 2 Eval](https://huggingface.co/datasets/johnbean393/fluid-2-sft-eval/tree/3b03c4029cf539a720890867c09ddb8a97b70c49) · johnbean393

There are **7,161** rows from 2,718 documents and 6,983 distinct ASR strings. Eleven strings have different targets across 25 rows. Even with the exact preceding and following text, two input triples have different target words. For example, `row_2V16PDZMG229SNZE1ADXVVYHT6` and `row_7QJXQ4VJ89WF0P965Z0CJKR3G6` have the same document ID and no adjacent text. Only one reference adds a recipient. A dictation-only editor cannot infer a missing name from that input.

Context can also make an apparently unsupported reference reasonable. In `row_04PW2TJ1QYTY344DMB6BA6VZS8` the author's name and the year 1941 come from the preceding document. Across 1,075 targets with at least one digit sequence absent from the ASR string, all the extra digit sequences occur in the surrounding context on 130 rows. This count includes formatting changes. A digit absent from ASR may have been spoken in words.

**Whitespace can carry insertion context.** Of 7,040 nonempty targets, 1,563 have whitespace at one or both ends. We count 344 with leading whitespace, 1,304 with trailing whitespace and 463 beginning or ending in a line feed. These categories overlap. For example, `row_00VST8XQF8G5HRDKG0Q2PXMMNB` has preceding context. Another 346 affected rows have neither preceding nor following text. Find the rows under `target_outer_whitespace` in the audit evidence. A standalone editor that strips both ends will miss those exact strings. Report the original score and a separate comparison stripping only the outer whitespace. Keep internal line breaks and preserve the original answers. These differences alone do not establish annotation errors.

Separate the 121 empty targets from 7,040 nonempty ones. Of the latter, 4,996 include surrounding text. Zeg sees only dictated text. Its scores omit that information and use a different generation budget from the publisher's. Keep this evaluation separate from their leaderboard. The card reports `other` as the license. Keep it out of training and redistribution pending clarification.

### [DRES](https://github.com/mariateleki/dres/tree/e58093202f8a05ded566259ea4f6eebdbf412516) · Maria Teleki

The scoring code distinguishes edited spans, interjections and parentheticals. Use removal precision and recall alongside preservation of fluent speech. Parentheses a user wants to keep can be valuable content. The MIT code expects [licensed Switchboard Treebank-3 data](https://catalog.ldc.upenn.edu/LDC99T42). We inspected the code only. No Switchboard data or DRES scores are included.

## Candidates for future supervision

### [Sotto Transcript Cleanup](https://huggingface.co/datasets/juanquivilla/sotto-transcript-cleanup/tree/183cc8fd58532f13fa192980185214de1bcd5acc) · juanquivilla

The split table in the card describes 118,069 training and 6,215 validation examples. The files give two other inventories.

| Representation | Train | Validation |
| --- | ---: | ---: |
| Parquet | 135,503 | 6,921 |
| JSONL | 131,491 | 6,921 |

All JSONL pairs are present with at least the same multiplicity in Parquet. Concatenating the formats double-counts them. The 135,503 Parquet training rows contain 110,427 distinct pairs. **1,495 of 6,921 validation rows (21.6%) are also exact training pairs.** Validation has 6,171 distinct inputs. One training string appears 98 times with inconsistent apostrophe use. No training target is exactly the original input, although 19,836 preserve its normalized words.

Use one representation. Group by input, resolve disagreements, cap repeated pairs and supply strong leave-it-alone examples. Treat the original validation score as exposed if using this training split. The card lists MIT.

### [Handy Dictation Editing](https://huggingface.co/datasets/MagicNoThief/handy-dictation-editing/tree/7ad0b0758559cf70d319a3cb1680b08f9ea204d8) · MagicNoThief

The release has 89,996 training and 2,152 evaluation conversations. We confirmed the stated zero exact input overlap. **1,151 evaluation targets** recur in training after normalization, including **1,104** with at least five words. Repeated answers alone do not prove leakage. Twelve training inputs match Fleet test inputs after normalization, two exactly. Inspect shared sources before mixing datasets.

The short mid-sentence repairs are useful. No training input reaches 300 lexical words. Include separate long-form tests and check the punctuation policy. The card lists CC BY 4.0.

**The last option usually survives.** The [audit](../Research/PublicData/audit.py) uses four small English word lists for first names, cities, months and weekdays. For each list it selects inputs that mention at least two distinct members and references that retain just one of those options, with no new member. A message can qualify for several lists.

| Split | Messages | Comparisons | Reference keeps the last option | First | Neither end |
| --- | ---: | ---: | ---: | ---: | ---: |
| Training | 16,845 | 17,154 | 16,768 (97.75%) | 385 | 1 |
| Evaluation | 489 | 494 | 468 (94.74%) | 26 | 0 |

This exploratory count measures mentions. A word like *may* can also be a verb. Keeping a date in a negated clause can be faithful. A system that always takes the last option could score well on this narrow measure while failing “Book Tuesday, not Thursday.” Report positions separately and add independent minimal pairs with the order reversed, quoted alternatives and cancellations of a correction. Keep the published test split intact.

**Question endings.** In 65 training rows the input ends in a question mark and the reference ends in a period with no question mark anywhere. No test row meets this rule. Use `question_to_period` to review the individual examples. Row 30,079 has a second issue. The speaker replaces 1999 with 1998, and the reference gives 199. Row 82,706 closes the question as a statement and misspells the requested verb. Some other speakers abandon a question altogether. A global punctuation replacement could damage those rows.

### [Dictation-to-Text](https://huggingface.co/datasets/ductai199x/dictation-to-text/tree/f21f954c0092ad88b1195ce557f3ae3f69717fae) and [Dictation Speech](https://huggingface.co/datasets/ductai199x/dictation-speech/tree/692f01ad28a5d6f26bde093b6d717e89cfae0067) · ductai199x

The text release contains 79,246 training and 9,995 test rows. One exact input crosses splits with a different target. The personal dictionary and list setting are part of the task. The text test has 6,271 rows with lists enabled and no dictionary.

We inspected **only the two test shards for messages and lists**. All 1,844 audio renditions joined to text test via `rendition_id` → `id`. The 86 different final targets all occur on list examples with the text list option off. These are policy differences. Restricting to matching targets, lists enabled and no dictionary leaves 983 clips. Split by the underlying passage across voices and renditions. Score the recognizer against `transcript` and the editor against `final_text`. Both cards list CC BY-SA 4.0. Preserve each passage's provenance and terms.

### [Fleet Clean Tags](https://huggingface.co/datasets/Lucasgitguy-co/fleet-clean-tags/tree/9640657fd31f3011106977dc1f15f9188dc53724) · Lucasgitguy-co

There are 28,176 training, 1,514 validation and 1,585 test rows. Source clips are grouped, yet 11 validation and 10 test pairs of input words and clean text occur verbatim in training. In all three splits applying the delete mask recovers the target words under the lexical comparison below.

Part A contains English disfluencies. Part B supplies fluent speech. Part C adds synthetic disfluencies to B. The French test includes **88 B and 87 C**, German 87 B and 86 C, Dutch 62 B and 62 C. Report B and C separately. These give useful negative controls and controlled deletion tests. They cannot establish accuracy on spontaneous French corrections. The card lists CC BY 4.0.

#### When a consistent label reverses the meaning

The deletion mask and the clean string can agree perfectly and still reverse what the available transcript says. In training row 12,342 the mask deletes a single word, **never**. A speaker who has never had to take a test becomes someone who has. Row 21,826 loses the condition about what happens if someone does not read the paper. In test row 141 (`dis-test-0000-00128`) the deletion removes the subject and the negative auxiliary. These observations compare the two text fields. We did not independently listen to the original recordings.

| English part A | Rows | Deletes a negative cue | No such cue left |
| --- | ---: | ---: | ---: |
| Train | 4,090 | 61 | 20 |
| Validation | 227 | 4 | 2 |
| Test | 231 | 4 | 1 |

These are inspection counts. We look for common English negatives and tokens ending in `n't` in deleted words and check whether any remain. The `no_negative_cue_left` flag can include valid corrections, such as a speaker explicitly withdrawing “airless” in validation row 534. The `negative_cue_also_kept` flag can hide real damage. In training row 1,788 the first sentence keeps its negative and the next loses its own. Review the clause, the person and the scope of the correction. Score fidelity separately from matching the deletion tags.

#### When one punctuation error appears twice

A fluent recording and its perturbed counterpart can share an error. French test rows 54 and 540 have two terminal question marks for the same source. Spanish test rows 53 and 820 share a missing closing question mark. The word labels alone cannot expose these differences. Count both **rows and distinct source IDs**.

| Split | French references with adjacent marks | French with `? ?` | Spanish with `¿` and no `?` |
| --- | ---: | ---: | ---: |
| Training | 68 / 2,917 (36 sources) | 51 (27 sources) | 46 / 2,848 (23 sources) |
| Validation | 6 / 153 (3 sources) | 4 (2 sources) | 0 / 157 |
| Test | 4 / 175 (2 sources) | 2 (1 source) | 2 / 131 (1 source) |

The adjacent-mark screen looks for one of `,;.:!?`, whitespace and another of `;:!?`. It also catches ambiguous combinations. In every French double-question case the target contains more question marks than the input words. Of the 46 Spanish training cases, **44** have a closing mark in the input. The others require separate review. For training, correct an unambiguous case using the input and keep related versions together. Keep the published evaluation labels intact and report punctuation separately from word deletion.

## Speech recognition and misheard words

### [GenSEC / HyPoradise pilot](https://huggingface.co/datasets/GenSEC-LLM/SLT-Task1-Post-ASR-Text-Correction/tree/a8c7797f829bafd7b916cdeee70b598b67c04d41) and [HyPost](https://huggingface.co/datasets/tanmaysurana/HyPost/tree/e1d2cea2175acc53f871ff24227b708a1913c534)

For GenSEC the card's prose reports 281,082 training and 16,108 test entries. We read **240,924** and **15,783**. Within `all_et05_real`, 1,320 rows on **each** side carry placeholder references. The full five hypotheses plus placeholder match across the two splits even with duplicate multiplicities (1,310 distinct groups). Exclude these from reference scoring and supervision. `input1` is null in 1,320 training and 6,879 test rows. Read `hypothesis[0]` directly.

HyPost has 155,189 training and 11,266 test examples. Use `normalized_output` for recognition and keep `output` for a separate punctuation and number-formatting comparison. GenSEC lists Apache 2.0 and HyPost lists CC BY-SA 4.0. Trace each contributing corpus separately before reuse.

| Test after excluding placeholders | Rows | First hypothesis WER | Best of five using the reference |
| --- | ---: | ---: | ---: |
| GenSEC | 14,463 | 8.128% | 5.968% |
| HyPost | 11,266 | 13.711% | 11.737% |

Even after removing GenSEC placeholders on both sides, 163 GenSEC test rows share the first hypothesis and reference with training. In 38 cases all five hypotheses and the reference agree. For HyPost, comparing against `normalized_output`, the counts are 860 and 360. Only 15 GenSEC and four HyPost matches of all five have references of at least five whitespace-delimited words. Short answers often recur. No recording identity follows from a text match alone.

The rightmost column selects the hypothesis with the fewest word edits for each utterance **after seeing the answer**. It measures room for whole-candidate selection. A deployed model cannot consult the answer. These numbers say nothing about whether an editor followed a spoken retraction. Hypotheses from another recognizer may also have different confusions from Zeg's.

### [Vesper ASR Benchmark](https://huggingface.co/datasets/rahulsharmavishwakarma/vesper-asr-benchmark/tree/a277de9046e44bd03bbf2fb7b2af7c978348487c) · rahulsharmavishwakarma

16,602 rows represent **1,516 sample IDs** across runs. There are 231 error records and 1,674 missing normalized references. Some references are intentionally omitted. Of 4,996 non-null cleanup fields, 4,483 are nonempty, 4,789 exactly equal the raw text and **all 4,996 have the same lexical content** as the raw hypothesis under our tokenizer. On all 4,679 comparable records the stored raw and cleaned score objects agree. Only 34 Parakeet TDT 0.6B v3 rows have a cleanup field, all equal to raw text.

Use the engine outputs and metadata to find relevant conditions. Count repeated clips as paired observations. These fields cannot demonstrate lexical repair or supply human editorial ground truth. The compilation lists CC BY 4.0. Respect omissions and the underlying source terms.

### [FLEURS](https://huggingface.co/datasets/google/fleurs/tree/70bb2e84b976b7e960aa89f1c648e09c59f894dd) · Google

We checked the original test tables for the four languages in the Mac speech comparison. The table counts are for recordings. A prompt can have multiple readings. Labels below are the corpus metadata, not our assessment of anyone's identity.

| Test split | Distinct prompt IDs | Rows labeled male | Rows labeled female |
| --- | ---: | ---: | ---: |
| English (US) | 350 | 235 | 412 |
| French (France) | 332 | 501 | 175 |
| German (Germany) | 347 | 862 | 0 |
| Dutch (Netherlands) | 251 | 364 | 0 |

Our fixed sample uses 160 different prompt IDs per language, with 80 rows per label where both are available. The **German and Dutch splits have only one label**. Drawing more rows from these splits cannot fill that gap. This is read speech. Include other speakers and spontaneous dictation before generalizing. The card lists CC BY 4.0.

Of the 640 selected recording keys, 83 also occur as sample ID stems in Vesper, before the `--` variant suffix. Count shared clips once when pooling evidence. The audit reconstructs this draw from the text tables without fetching recordings.

## When can an editor change a number?

We flagged rows with exactly one run of ASCII digits on each side, two to four digits wide, with equal widths and different values. The narrow rule found 12 candidates across the five editing datasets and Fluid 2. It misses insertions, deletions, multiple figures, signs, units and spelled-out numbers. The counts measure how often this pattern appears. Each row still needs a reader.

| Source and locator | What changed | What the editor can infer |
| --- | --- | --- |
| [Handy](https://huggingface.co/datasets/MagicNoThief/handy-dictation-editing/tree/7ad0b0758559cf70d319a3cb1680b08f9ea204d8) · training row 67,542 | 1775 → 1757 | The speaker corrects the verb from attacking to defending. Nothing in that correction changes the year. Preserve the dictated year for a fidelity task, even if an external fact check would disagree. |
| [Dictation-to-Text](https://huggingface.co/datasets/ductai199x/dictation-to-text/tree/f21f954c0092ad88b1195ce557f3ae3f69717fae) · training row 74,947, `c03bf909cde0-amend` | 10 → 12 | The speaker explicitly corrects the age in words. A blanket rule against changing digits would reject a good edit. |
| Dictation-to-Text · test row 7,912, `7d8e7e038e4e-natural` | 1996 → 1990 | The transcript has an unknown word. A sibling rendition contains the intended year in words. That sibling is useful to diagnose the loss and unavailable to a single-input editor. Keep the family together. |
| [Fluid 2](https://huggingface.co/datasets/johnbean393/fluid-2-sft-eval/tree/3b03c4029cf539a720890867c09ddb8a97b70c49) · `row_2RZ2SFS99Q1JXJ45GYF02YMA96` | 1880 followed by a spoken seven → 1887 | A split number can explain this edit. Judge the full span. |
| Fluid 2 · `row_3YZH0QEDFV2CZW2EV9HDBBAGS5` | 2020 → 2023 | A surrounding list explains the bullet formatting. The dictated year differs and the target year does not appear in the adjacent text. Score year recovery separately from list formatting. |

The other matches are five Dictation-to-Text training rows and two Fluid 2 rows. Use the `one_number_changed` flag to locate all twelve. Handy training row 66,867 illustrates a miss. The reference adds a second year (1978) and breaks the text around 2008. Treat that example as unsuitable for faithful editing.

**Decimal points and versions.** A second rule, `possible_missing_point`, ignores commas before three-digit groups and finds differing digit sequences that coincide after removing points between digits in the target. It flags 88 Handy training rows, two Handy evaluation rows, 42 Sotto training rows and one Sotto validation row. In Sotto Parquet training row 56,173, version 20 becomes 2.0. In Handy training row 9,520 a dollar amount drops tenfold. This pattern can come from stripped punctuation, a version label, or a genuine recognition error. The text alone often cannot decide the scale. To teach preservation, make a distinct training input that actually contains the intended decimal point. Retain the original for comparison. Never teach the editor to insert a decimal on plausibility alone.

**Missing information.** Dictation-to-Text contains 857 literal `<unk>` markers in 619 training inputs and 123 in 93 test inputs. None survive in the targets. The `unknown_in_transcript` flag locates the affected rows. A reference can describe the intended sentence accurately while the available transcript gives no way to recover it. In training, separate recoverable corrections from cases requiring audio, a dictionary or additional context. In evaluation, include a conservative response among the acceptable answers when the evidence runs out.

## What happens when the user has already said it right?

Across five editorial training splits, **only Barali supplies long examples that require no change at all**. A long example here has at least 200 whitespace-delimited input words. This check compares complete decoded strings. A single punctuation change counts as an edit. These are row counts before filtering overlaps or repeated pairs.

| Training split | Rows | Unchanged | Long | Long and unchanged | Inputs with multiple targets |
| --- | ---: | ---: | ---: | ---: | ---: |
| Barali | 3,337 | 1,526 | 748 | 355 | 2 |
| Sotto, Parquet | 135,503 | 0 | 3,013 | 0 | 2 |
| Handy | 89,996 | 1,265 | 0 | 0 | 0 |
| Dictation-to-Text | 79,246 | 1,081 | 1 | 0 | 0 |
| Fleet | 28,176 | 6,475 | 0 | 0 | 1 |

Of 3,762 long rows, 355 reward an exact copy. The sources serve different goals. For example, an unpunctuated transcript naturally needs at least a punctuation change. Training on the combined rows would still give the model little practice leaving polished paragraphs alone. Report the unchanged subset separately. Pair it with similar messages where just one detail needs to change. Check whether each reference fits the actual editor's output limit.

The final column counts distinct training inputs with more than one exact answer. These can be harmless style variants. The optional evidence file below flags all affected rows with `input_has_multiple_training_targets`.

## Screening public training candidates

We compared both sides of each public training pair with both sides of all the named validation and evaluation splits, including across releases. Columns count **training rows**. This differs from counting evaluation rows that recur in training.

| Candidate | Rows inspected | Flagged for inspection | Of these, short match only |
| --- | ---: | ---: | ---: |
| Barali | 3,337 | 40 | 37 |
| Sotto, Parquet only | 135,503 | 18,898 | 172 |
| Handy | 89,996 | 13,495 | 483 |
| Dictation-to-Text | 79,246 | 4,226 | 0 |
| Fleet | 28,176 | 107 | 5 |
| GenSEC | 240,924 | 2,724 | 989 |
| HyPost | 155,189 | 8,063 | 7,843 |
| **Total** | **732,371** | **47,553** | **9,529** |

For the broad screen we use the first recognition hypothesis and the published target (HyPost `output`), the raw Vesper hypothesis and normalized reference, the spoken transcript and intended text for Dictation Speech, and only the ASR string and target for Fluid 2. Compare the other four hypotheses and normalized targets separately as described above.

Flag a complete nonempty normalized match, an equal sequence of at least five words with integer tokens masked, any 12 consecutive shared words, a Fleet source ID or a shared Dictation passage. A row is counted once. Short-only hits share fewer than five words as a complete field and have no stronger signal. Greetings and boilerplate can match by chance. Shared templates can escape all four rules. These flags support inspection. They neither prove leakage nor clear unflagged data for training.

## Reproduce the audit

Use a separate research environment with Python 3.11 or later and `duckdb`. We used Python 3.12 and DuckDB 2.0.1. From the repository root, after checking the source terms, run the following. The optional download fetches the 57 public files in the manifest, about 1.03 GB, without credentials.

```sh
python3 -m venv .venv-audit
. .venv-audit/bin/activate
python -m pip install duckdb==2.0.1
python Research/PublicData/audit.py ~/.cache/zeg-public-data --download --check \
    --evidence ~/zeg-public-flags.csv
```

Omit `--download` for offline use. The script verifies every file's size and SHA-256, reads the pinned files as data and compares the aggregates with `findings.json`. The optional CSV gives paths, one-based row numbers within the file and flags. Multiple flags can point to the same row. The script refuses to overwrite an existing CSV. Downloaded files and row reports belong outside the source tree.

Exact comparisons use decoded text with whitespace intact. Overlap checks use NFC normalization, Unicode case folding and runs of word characters. Word error rate (WER) and lexical comparisons for Fleet and Vesper additionally preserve internal apostrophes, folding curly to straight. WER divides the sum of word edit distances by the total reference word count. This simple tokenizer neither resolves homophones nor equates spoken and written numbers.

## When releasing a Zeg dataset

1. **Keep training and evaluation independently identifiable.** Publish separate cards, versions and hashes. Include generator revision, parent scenario, language, operation, length, voice or source where applicable, prompt, editing options and allowed alternatives. Assign scenarios to splits before generating paraphrases, translations, ASR corruptions or recordings.
2. **State what the model saw.** Identify the base and adapters, supervised examples, policy prompts, reward data, reviewed panels and any examples used to choose a model. Reserve fresh families for later checks. A published suite becomes a reproducible regression set and loses its blind status.
3. **Report failures as well as scores.** Break out preservation, negation, numbers, names, quotes, list formatting, actual corrections, long retention, empty outputs and app refusals by language. Distinguish real recordings, read speech, synthetic audio and text simulations. Publish corrections as new versions with an errata log.
4. **Preserve provenance.** Keep unlicensed text, personal dictation and private recordings out. For each third-party source document the permitted use, rights, attribution, transformations and exclusions before redistributing any rows. Link to the exact source snapshot where copying it is inappropriate.
5. **Keep corrections reversible.** Identify each original row by revision, file hash, split and one-based row or stable ID. Record the original pair, the local edit, its reason and any altered input. Distinguish repaired references from newly authored variants. Keep all variants in the same split. Check the original and the revision against protected data. A correction belongs in a separate training edition. Leave official scores reproducible on untouched evaluation files, and report any adjudicated sensitivity analysis separately.
