# Smart Mode for people who change their minds

[Download Zeg 0.1.4](https://github.com/stephansturges/Zeg/releases/tag/v0.1.4) · [Explore 35 edits](https://stephansturges.github.io/Zeg/#edits) · [Model](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA) · [Training data](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training) · [Evaluation](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval)

Have a clean sentence in mind? Tap **Fn**. Planning to find the sentence somewhere along the way? **Double-tap Fn.**

## Your first edit

1. Open a blank document in TextEdit. In the Z menu, turn on **Show live words**. Use **Multilingual** for the full set of 25 recognition languages. **Compact** recognizes Dutch, English, French, German, Italian, Polish, Portuguese and Spanish.
2. With the default toggle shortcut, double-tap **Fn**. If you already started talking, click the gray sparkles on the bubble. Look for the orange **Smart Mode on** label. You can also set **Smart Mode by default** in the Z menu.
3. Try saying *“Ask about room seventy-eight, in parentheses, the one by the lift, before lunch.”* Tap **Fn** once or click the orange microphone to finish. With hold-to-talk, release your shortcut. Let **Smart cleanup…** finish. The completed draft goes straight to the original field. There’s no second acceptance step.
4. **Read before sending.** Hover over the bubble to pause the countdown. Click **Copy** for the edit or right-click and choose **Copy original** for the words Zeg heard. You get five seconds by default, then a three-second fade. Adjust **Preview cooldown** in the Z menu. Once the bubble closes, Zeg forgets both versions.

If focus changed, check the destination before pasting manually. If an edit is withheld, **Copy** gives you the original. The orange × cancels the recording or cleanup. [Terminal users](USING.md#dictating-in-a-terminal) should try multiline edits in a text editor first. A shell may execute pasted lines.

## Wait, make that 43

[Try the example](https://stephansturges.github.io/Zeg/#continue) · [Evaluation case 6792](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test?row=6792)

> The ceramics class is nearly full. Anika has 26 tiles to glaze. Marco has 18 tiles to glaze. Wait, sorry, Anika has 43 tiles to glaze. The kiln is booked for Thursday.

**0.1.4** The ceramics class is nearly full. Anika has 43 tiles to glaze. Marco has 18 tiles to glaze. The kiln is booked for Thursday.

The editor got this right in 0.1.3. The app held the draft back because 26 had disappeared. The new check recognizes that you replaced 26 with 43 and verifies that Marco still has his 18 tiles. You’ll still see **Check numbers**. In [384 synthetic quantity edits](../Research/SmartMode/README.md#what-changed-in-014), Zeg now returns 369 matching drafts, up from 186. The same saved drafts went through both checks.

You can also stop after Marco’s 18, then click [**Continue dictation**](USING.md#continue-dictation) to add your correction. Zeg runs Smart Mode again from the entire original transcript, including words removed by the first rewrite. If the earlier sentence was already pasted and needs changing, **Copy full note** lets you replace it yourself. A fresh Fn recording starts over. Longer combined notes take longer to edit. If the combined text exceeds the editor’s limit of 1,400 words or 16,000 UTF-8 bytes, **Copy** gives you the original.

## Same microphone, two jobs

| | Ordinary dictation | Smart Mode |
| --- | --- | --- |
| Start | Tap Fn once | Double-tap Fn or click the sparkles |
| Good for | Fast notes, search boxes and short messages | Lists, messages, asides and spoken revisions |
| Cleanup | Optional. English gets local rules and S1-mini. French, German and Dutch get light repairs. | A single local AI editing pass over the original transcript, even if Quick cleanup is off. |
| Language | The selected speech model detects the language. | One instruction trained across 25 languages. The speech model still determines what it can hear. |
| Stop | Tap Fn again to insert. | Tap Fn once to finish and insert after editing. Longer messages take longer. |

Quick and Smart share a base model. Switching on Smart skips Quick. See [settings and shortcuts](USING.md#make-it-yours) and [where the data goes](USING.md#where-the-data-goes).

## Six things the editor actually did

These are the recorded 0.1.2 and 0.1.3 outputs, so the version labels stay with them. We gave the editor synthetic transcripts and recorded the outputs after Zeg’s portable checks. We used one request at a time on NVIDIA GPUs. Microphone recognition adds another source of variation, and Metal can change some results. Use the linked cases to inspect the exact inputs and outputs.

### Cancel one sentence, save the bread

> We're still planning the menu. The soup might be spicy. The bread comes from the bakery. Hm, let's lose just the sentence about the soup and move on. I'll send a draft this evening.

**Zeg 0.1.3** We're still planning the menu. The bread comes from the bakery. I'll send a draft this evening.

The previous editor removed the soup **and** the bakery detail. It warned that it had removed a large section. The new one followed the narrower edit.

[Compare on the site](https://stephansturges.github.io/Zeg/?edit=6062#edits) · [Test case](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test?row=6062) · [Recorded output](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/predictions/test?row=24251)

### Leave a hole in a list

> Make me a numbered list for the allotment. One pea netting, two seed trays, four twine.

**Zeg 0.1.3**

```text
1. Pea netting
2. Seed trays
4. Twine
```

Three is conspicuously absent. Good. The speaker skipped it.

[Compare on the site](https://stephansturges.github.io/Zeg/?edit=7672#edits) · [Test case](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test?row=7672) · [Recorded output](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/predictions/test?row=30490)

### Let the aside end on its own

> Uh, Ask about room 78, in parentheses, the one by the lift, before lunch.

**Zeg 0.1.3** Ask about room 78 (the one by the lift) before lunch.

The editor turned a spoken cue into an aside and kept the deadline outside it.

[Compare on the site](https://stephansturges.github.io/Zeg/?edit=7965#edits) · [Test case](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test?row=7965) · [Recorded output](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/predictions/test?row=31369)

### Make a new line and change the date

> I've heard back from the ice rink. The price includes skate hire. Start a new line. Our slot is on Tuesday. Sorry, I meant Thursday. Bring an extra pair of socks.

**Zeg 0.1.3**

```text
I've heard back from the ice rink. The price includes skate hire.
Our slot is on Thursday. Bring an extra pair of socks.
```

The new line survives, Thursday replaces Tuesday, and the spare socks make the trip.

[Compare on the site](https://stephansturges.github.io/Zeg/?edit=130#edits) · [Test case](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test?row=130) · [Recorded output](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/predictions/test?row=523)

### Save a French poem from a worm

> Le dernier ver du poème ne rime pas avec le reste de la strophe.

**Zeg 0.1.3** Le dernier vers du poème ne rime pas avec le reste de la strophe.

In French, *ver* means worm. A line of poetry is a *vers*. The two sound alike. This edit used the context of the rhyme.

[Compare on the site](https://stephansturges.github.io/Zeg/?edit=3774#edits) · [Test case](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test?row=3774) · [Recorded output](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/predictions/test?row=15099)

### Change only the second booking

> Hello Joy, Please book Kit into pottery and Grace into woodwork. Actually change the second booking to weaving. The classes start in June.

**Zeg 0.1.3**

```text
Hello Joy,

Please book Kit into pottery and Grace into weaving. The classes start in June.
```

Grace gets weaving. Kit keeps pottery. The greeting goes on its own line.

[Compare on the site](https://stephansturges.github.io/Zeg/?edit=6013#edits) · [Test case](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test?row=6013) · [Recorded output](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/predictions/test?row=24055)

Want a bigger test? [Read a 498-word message about a pump](https://stephansturges.github.io/Zeg/?edit=6765#edits). Expand the text and look for the single aside in the second paragraph. Or try [German sourdough](https://stephansturges.github.io/Zeg/?edit=1220#edits), [Dutch choir practice](https://stephansturges.github.io/Zeg/?edit=1686#edits) and the [25-language gallery](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/blob/main/GALLERY.md).

## One thing to double-check

> I got the sample tiles back from the kiln. The ivory, amber, olive glaze won. I've settled on the last one. Could you wrap each one in paper?

**Returned** I got the sample tiles back from the kiln. The ivory glaze won. I've settled on the last one. Could you wrap each one in paper?

**Wanted** I got the sample tiles back from the kiln. The olive glaze won. Could you wrap each one in paper?

The editor picked ivory. The last option was olive. It gave no warning. On a set of 816 three-option challenges, 0.1.3 matched 400 answers, up from 18, but silently chose a withdrawn option 115 times, up from 31. Say the final value explicitly where possible. Always check names, commitments, dates, amounts and negatives.

[Compare on the site](https://stephansturges.github.io/Zeg/?edit=64#edits) · [Test case](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/cases/test?row=64) · [Recorded output](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/viewer/predictions/test?row=259) · [Failures by requested position](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/choices-by-position.csv)

## Who trained what?

**QVAC TranscribePsy2** turns the audio into words on your Mac. **Superwhisper** fine-tuned [Qwen3-0.6B](https://huggingface.co/Qwen/Qwen3-0.6B) for dictation to create [S1-mini](https://huggingface.co/superwhisper/s1-mini). **Zeg** froze the weights reconstructed from that [quantized S1-mini file](MODEL_PROVENANCE.md#s1-mini-by-superwhisper-cleanup-model) and trained a 20 MB adapter. Quick cleanup can use plain S1-mini. Smart applies the adapter. One copy of the base stays loaded. The signed app includes all the models.

We used **9,830,400 supervised training rows** across C, D and E, counting replays. The final round alone used 230,400 messages. The data came from synthetic examples and a small credited set of reviewed public training examples. Zeg collected no user recordings or dictations for training. The 57,408 reinforcement learning prompts are a separate research release. The shipped adapter follows the supervised branch from D to E.

- [Get the exact adapter in builds 25 and 26](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/181db5031bb80eebe6e645f1712965757a50adb3) · [Build from source](BUILDING.md)
- [Browse the training data](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training/tree/80fcf2abfd4b16a05d6dcbf3b11bf57a025fa534) · [Read the source reviews](DATASET_NOTES.md)
- [Run the evaluation](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/tree/0fc3fb12b9efc301b6168337d28048c7710e9db7) · [Read the measured results](../Research/SmartMode/README.md#what-changed-in-013)

## Check the receipts

The [interactive gallery](https://stephansturges.github.io/Zeg/#edits) uses a [local copy](../Site/assets/edits.json) of [35 selected examples](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/0fc3fb12b9efc301b6168337d28048c7710e9db7/metrics/examples.json). The case and prediction links use zero-based row numbers. The stable join key is `id`. Three featured cases from an older test panel have only a 0.1.3 release result, so the gallery leaves out the 0.1.2 comparison on those examples. The [complete evaluation](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval) includes other versions, all the misses and withheld drafts.

[Compare four editors](https://stephansturges.github.io/Zeg/#climb) on seven tests. Switch between **Raw drafts** and **After checks** to see how often a correct draft was withheld. Try [quantity edits](https://stephansturges.github.io/Zeg/?panel=position#climb), where 183 of the 369 matching drafts tripped a check.

From the downloaded evaluation repository, run these with Python 3.10 or later. They score recorded outputs without loading a model.

```sh
python3 score.py --editor 0.1.2 --panel challenge
python3 score.py --editor 0.1.3 --panel challenge
python3 score.py --choices
python3 score.py --panel position --raw
python3 score.py --panel position
```

A match checks the words in order, number groups, line breaks and selected punctuation. A good paraphrase can fail. The mixed challenge helped guide development. Across 12,035 cases we found zero exact matches to the three supervised stages’ inputs after normalization and 20 matching reference targets. [Scores without those 20 cases](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/metrics/unseen-target.csv) are available. Templates recur, so these results describe the tested tasks and cannot establish everyday accuracy.

Original Zeg synthetic data and example text © 2026 Zeg contributors, [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The [training credits](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training/blob/main/NOTICE.md), [model terms](../THIRD_PARTY_NOTICES.md) and [software license](../LICENSE) are separate.
