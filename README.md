[![Zeg — You talk. Zeg types. Offline dictation for Mac.](Brand/Zeg.png)](https://stephansturges.github.io/Zeg/)

<p align="center">
  <strong><a href="https://github.com/stephansturges/Zeg/releases/download/v0.1.6/Zeg-0.1.6-arm64.dmg">↓ Download Zeg for Mac (.dmg)</a></strong>
  &nbsp; · &nbsp; <a href="#install-zeg">Install guide</a>
  &nbsp; · &nbsp; <a href="https://stephansturges.github.io/Zeg/">Interactive demo</a>
  &nbsp; · &nbsp; <a href="https://github.com/stephansturges/Zeg/releases/tag/v0.1.6">Release &amp; checksums</a>
</p>
<p align="center">
  <strong>Free · Apple silicon · macOS 14+ · 1.30 GB</strong><br>
  <sub>v0.1.6 · Build 28 · Signed with Developer ID and notarized by Apple.</sub>
</p>

<p align="center">
  <a href="Documentation/SMART_MODE.md">Smart Mode guide</a>
  &nbsp; · &nbsp; <a href="https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA">Model</a>
  &nbsp; · &nbsp; <a href="https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training">Training data</a>
  &nbsp; · &nbsp; <a href="https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval">Evaluation &amp; scores</a>
</p>

## Yes, another dictation app.

There are roughly a thousand dictation apps for Mac. Three more launched while you were reading that sentence. We still think ours is the best.

**Zeg** is Dutch for “say.” Click where you want to type. Tap **Fn** (the Globe key), speak when the orange mic appears, then tap **Fn** again. Your words land at the cursor. Go ahead and turn off the Wi-Fi. Everything Zeg needs is already on your Mac.

<p align="center">
  <a href="https://stephansturges.github.io/Zeg/#how"><img src="Brand/Dictation.gif" width="520" alt="Earlier Zeg bubble showing the waveform and live words. Current result controls are shown below."></a>
</p>

**[New in 0.1.6](https://stephansturges.github.io/Zeg/#speed)** · Follow your words as you speak. On our M1, recognizing the last eight seconds took **26% less time with Compact** and **28% less with Multilingual**. Turn on **Show live words** in the Z menu. The shorter speech encoder starts working automatically when it’s ready.

## A little more legible

Open the **Z** menu and drag **Preview size**. The words, waveform and buttons scale together from **80% to 200%**. The preview starts at the familiar 100%. Click the percentage to reset it. [Try the slider in your browser](https://stephansturges.github.io/Zeg/#preview).

<p align="center">
  <a href="https://stephansturges.github.io/Zeg/#preview"><img src="Site/assets/size.png" width="510" alt="The enlarged Zeg preview showing three lines and the Continue dictation and Copy buttons."></a>
</p>

**Drag the bubble right** to dismiss it. Start on the text or waveform, away from the buttons. During recording this cancels the take. Closing a result clears the copy kept by Zeg. Text already pasted stays where you put it.

## Oh, and one more thing.

Forgot the punchline? Click **[Continue dictation](https://stephansturges.github.io/Zeg/#continue)** on the finished bubble. Keep talking, then stop as usual. Ordinary dictation adds the new words. Smart Mode rewrites the entire note from the original transcripts. You can even change the first sentence.

<p align="center">
  <a href="Documentation/USING.md#continue-dictation"><img src="Site/assets/continue.png" width="367" alt="The Continue dictation and Copy controls introduced in 0.1.4."></a>
</p>

Zeg appends just the new words when your previous text is unchanged and it can verify the cursor. If it says **Copy full note**, check the field and replace the earlier text yourself. [How continuing works](Documentation/USING.md#continue-dictation).

**Clicked away?** Hover over the bubble to save it, even mid-fade. Choose **Copy** to get the whole result, including paragraph breaks. The countdown defaults to five seconds, followed by a three-second fade. Once the bubble closes, Zeg forgets the text.

**Prefer the mouse?** Choose **Start Dictation** in the Z menu. The orange microphone in the top-left of the bubble becomes **Stop dictation** when you hover. Click to finish. The small **×** discards your recording.

**Want a rewrite?** Enable **Show live words** in the Z menu. Double-tap Fn to start [Smart Mode](Documentation/USING.md#smart-mode) or click the gray sparkles during a recording. The orange **Smart Mode on** label confirms the choice. Tap Fn to finish. Zeg rewrites locally and inserts the result automatically. You can also make **Smart Mode** your default. [Compare the two modes on real outputs](https://stephansturges.github.io/Zeg/#cleanup).

## Built to be faaaaaast.

**M1 replay · Build 28.** We replayed an English picnic invitation 24 times. We’re still waiting for the croissants.

| Speech model | First live word with Quick | Stop → Quick cleanup | Stop → Smart Mode |
| --- | ---: | ---: | ---: |
| Compact · 8 languages | **272 ms** | **176 ms** | **242 ms** |
| Multilingual · 25 languages | **309 ms** | **210 ms** | **296 ms** |

Medians from eight Quick and four Smart runs per speech model on a 16 GB M1 MacBook Air. We used the same 8.9-second clip with models ready. The stop clock includes final speech recognition and editing. Both timers exclude loading, microphone setup, drawing and pasting. [See the method, startup times and all 24 runs](Documentation/PERFORMANCE.md#build-28).

**What changed?** Live words used to send eight seconds of audio through a 15-second encoder. Now Zeg skips most of that padding. Median recognition time for a full preview fell from **43.6 to 32.1 ms** with Compact and **74.3 to 53.5 ms** with Multilingual. We saw identical preview text in [140 paired comparisons](Documentation/PERFORMANCE.md#live-words) across four languages, including shorter clips and empty results. When you tap Fn to finish, Zeg still uses the full encoder and the same editor as 0.1.5.

Zeg converts incoming audio as you talk. On longer recordings, it can recognize completed sections early and check them against the final audio before reusing them. Core ML can use the Neural Engine for speech. Metal accelerates the local editor. Your internet connection gets the day off.

## A little less “um.” A lot more structure.

> **You say** &nbsp; “Uhm, I think we should, er, ah, you know, switch back to Friday.”
>
> **Zeg types** &nbsp; “I think we should switch back to Friday.”

**Quick cleanup** runs only for ordinary dictation, then inserts the result directly. In English, local rules catch repeated starts and hesitations. **S1-mini by Superwhisper** helps with phrasing and punctuation. The default English style is `semi-formal`.

Quick cleanup can also remove common pauses and some repeated starts in French, German and Dutch. Other recognized languages can get paragraph breaks in long passages. In ordinary dictation, a session-leading `list` or session-leading `email` no longer switches formatting modes. Use Smart Mode for either format.

**Smart Mode** reads the original transcript once, even when Quick cleanup is off. Both modes share one copy of [S1-mini by Superwhisper](https://huggingface.co/superwhisper/s1-mini), which Superwhisper fine-tuned from Qwen3-0.6B. Smart Mode adds our Zeg adapter to that frozen S1-mini model. For 0.1.5 we trained the [20 MB Smart adapter](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA) on pairs of nearly identical requests in **25 languages**. One word can change which sentence belongs in the final note. We used zero Zeg user dictations. Try changing your mind halfway through.

> **You say** &nbsp; “I thought we could bring a picnic. Forget that. Let's make a list. One, pack the tent. Two, charge the torch. Three, find the map.”
>
> **Smart Mode types**
>
> 1. pack the tent
> 2. charge the torch
> 3. find the map

Zeg flags this edit with **Check wording**. The editor removed a whole chunk of the message, exactly as requested. Right-click **Copy** to check the original if you’re unsure.

[![Two teas. One tiny model. Compare 35 recorded edits on the Zeg website.](Brand/SmartMode.png)](https://stephansturges.github.io/Zeg/#edits)

## Wait, sorry, 43 tiles.

> The ceramics class is nearly full. Anika has 26 tiles to glaze. Marco has 18 tiles to glaze. Wait, sorry, Anika has 43 tiles to glaze. The kiln is booked for Thursday.

**Zeg 0.1.4 and 0.1.5** The ceramics class is nearly full. Anika has **43** tiles to glaze. Marco has **18** tiles to glaze. The kiln is booked for Thursday.

In 0.1.3 the editor had the right answer too. Zeg spotted the missing 26 and panicked. For 0.1.4 we kept that editor and taught the app to check what replaced the 26 and who gets the tiles. The new editor in 0.1.5 still goes through that check. Across [384 synthetic quantity edits](Research/SmartMode/README.md#what-changed-in-014), matches went from **186 in 0.1.3** to **369 in 0.1.4** and **[382 in 0.1.5](Research/SmartMode/README.md#what-changed-in-015)**. [Explore the graph](https://stephansturges.github.io/Zeg/?panel=position#climb).

## Mira changed her order. Leon didn't.

> I've got mint tea for Mira and jasmine tea for Leon. Sorry, the tea for Mira should be ginger. We have enough milk.

**Zeg 0.1.2** gave Leon the ginger tea. Sorry, Leon.

**Zeg 0.1.3 through 0.1.5** I've got ginger tea for Mira and jasmine tea for Leon. We have enough milk.

[Compare all 35 edits](https://stephansturges.github.io/Zeg/#edits) or jump straight to [the missing number three](https://stephansturges.github.io/Zeg/?edit=7672#edits), [a French poem](https://stephansturges.github.io/Zeg/?edit=3774#edits), [498 words about a pump](https://stephansturges.github.io/Zeg/?edit=6765#edits) or [a choice 0.1.3 got gloriously wrong](https://stephansturges.github.io/Zeg/?edit=64&editor=0.1.3#edits). These are saved outputs from our text evaluation. The [Smart Mode guide](Documentation/SMART_MODE.md) has the original cases, the scores and some advice on keeping your bread when you cancel the soup.

## What if the rocket goes first?

[![Move the telescope, moon and rocket in the shop window.](Brand/Shuffle.png)](https://stephansturges.github.io/Zeg/#rotation)

We move the objects, vary the instruction, and sometimes ask for all three. [Play with the order](https://stephansturges.github.io/Zeg/#rotation) to compare both releases, including any mistakes. The 15 answers on that page come from a single story we picked before the comparison.

We opened up the [training corpus](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Training) and [evaluation suite](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval). The corpus contains **10,014,720 supervised rows** across four rounds including replays, plus **71,232 reinforcement prompts**. We’ve added **8,184 paired comparisons** alongside our original 12,035 cases. Download the [scorer](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval/blob/main/summarize.py) to check the results yourself.

On 1,584 unseen messages, Smart Mode matched the intended edit 637 times, up from 472 in 0.1.4. On 720 shuffled choices it went from 292 to 403. The harder cases deserve a look. On the 264 requests to pick one alternative in the unseen messages, wrong choices without a warning rose from 15 to 22. Neither editor fully matched any of the 89 complex messages over 400 words in that set. [Results and training notes](Research/SmartMode/README.md#what-changed-in-015).

Check choices, names and numbers before sending. Right-click **Copy** for the original. Multiline Smart text uses one automatic clipboard paste in terminals and supported browsers. **A shell can run pasted lines.**

<p align="center">
  <a href="https://stephansturges.github.io/Zeg/#how"><img width="300" src="Site/assets/menu.png" alt="Zeg menu with Quick cleanup, Smart Mode and the preview slider."></a>
  &nbsp;
  <a href="https://stephansturges.github.io/Zeg/#how"><img width="468" src="Site/assets/welcome.png" alt="Zeg’s first-run guide to local dictation."></a>
</p>

- **Pick a model, then speak.** Compact (250M) detects Dutch, English, French, German, Italian, Polish, Portuguese and Spanish. Multilingual (0.6B) [covers 25 languages](https://stephansturges.github.io/Zeg/#faq). Both QVAC TranscribePsy2 models are bundled. Only the selected one loads.
- **Your keyboard, your call.** Use Fn, choose a shortcut or turn on hold-to-talk. Enable **Show live words** to see the rolling preview. Earlier words briefly glow orange when Zeg revises them. It’s off by default for screen sharing.
- **Local by design.** No account, telemetry, runtime downloads or saved dictation history. The receiving app can store inserted text. Copy uses the system clipboard. [Privacy details](Documentation/PRIVACY.md)

## Install Zeg

1. **[Download the disk image](https://github.com/stephansturges/Zeg/releases/download/v0.1.6/Zeg-0.1.6-arm64.dmg)** for an Apple silicon Mac running macOS 14 or later. Zeg and its disk image are signed by Stephan Sturges and notarized by Apple.
2. **Verify the file.** Run the command below in Terminal and compare the result with `SHA256SUMS` on the [release page](https://github.com/stephansturges/Zeg/releases/tag/v0.1.6). Stop if the checksums differ or macOS reports a problem with the signature. [More about verification](Documentation/VERIFY_RELEASE.md)

   ```sh
   shasum -a 256 ~/Downloads/Zeg-0.1.6-arm64.dmg
   ```

3. **Open the DMG.** Quit any older Zeg first. Drag **Zeg** to **Applications**, eject the image and launch Zeg from Applications.
4. **Allow Microphone and Accessibility** so Zeg can hear you and insert text. When updating, remove the old Zeg entry in **Privacy & Security → Accessibility** with **−** first. Then use **+** to add `/Applications/Zeg.app` and enable it.
5. **Try the shortcut in setup.** The Z menu shows the active key. If Fn is unavailable, look for Option–Space or Control–Option–Space. The first model load can take tens of seconds.

[Using Zeg](Documentation/USING.md) covers the Globe key and emoji picker, terminals, custom shortcuts, Copy and updating. Zeg has no automatic updater.

## Under the hood

**Building it yourself?** The [build scripts](Documentation/BUILDING.md) fetch and verify the speech models, S1-mini by Superwhisper and the [Smart Mode fine-tune on Hugging Face](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/afa543fead6e529274755835ca2717cf19090e45). No Hugging Face login or paid Apple account is needed for a local build. The model files stay on your Mac at runtime.

**Got a different Mac?** We tuned and measured Zeg on a 16 GB M1 MacBook Air. Pull requests are welcome for [Smart Mode Metal kernels](Research/SmartMode/README.md#performance-work) and acceleration across other Apple silicon chips. Bring a before-and-after run on your hardware. We care about what happens to the words as much as the stopwatch.

[Build from source](Documentation/BUILDING.md) · [Model provenance](Documentation/MODEL_PROVENANCE.md) · [Threat model](Documentation/THREAT_MODEL.md) · [Security](SECURITY.md) · [Contributing](CONTRIBUTING.md)

Zeg is [GPL-3.0-or-later](LICENSE). It uses local subsets of FluidAudio and llama.cpp, QVAC TranscribePsy2 models derived from NVIDIA Parakeet, and S1-mini by Superwhisper. See the [source history](UPSTREAM.md), [notices](NOTICE) and [third-party licenses](THIRD_PARTY_NOTICES.md).
