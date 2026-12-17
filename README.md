[![Zeg — You talk. Zeg types. Offline dictation for Mac.](Brand/Zeg.png)](https://stephansturges.github.io/Zeg/)

<p align="center">
  <strong><a href="https://github.com/stephansturges/Zeg/releases/download/v0.1.0/Zeg-0.1.0-arm64.dmg">↓ Download Zeg for Mac (.dmg)</a></strong>
  &nbsp; · &nbsp; <a href="#install-zeg">Install guide</a>
  &nbsp; · &nbsp; <a href="https://stephansturges.github.io/Zeg/">Interactive demo</a>
  &nbsp; · &nbsp; <a href="https://github.com/stephansturges/Zeg/releases/tag/v0.1.0">Release &amp; checksums</a>
</p>
<p align="center">
  <strong>Free · Apple silicon · macOS 14+ · 1.27 GB</strong><br>
  <sub>v0.1.0 · Build 14 · Signed with Developer ID and notarized by Apple.</sub>
</p>

## Yes, another dictation app.

There are roughly a thousand dictation apps for Mac. Three more launched while you were reading that sentence. We still think ours is the best.

**Zeg** is Dutch for “say.” Click where you want to type. Tap **Fn** (the Globe key), speak when the orange mic appears, then tap **Fn** again. Your words land at the cursor. Go ahead and turn off the Wi-Fi. Everything Zeg needs is already on your Mac.

<p align="center">
  <a href="https://stephansturges.github.io/Zeg/#how"><img src="Brand/Dictation.gif" width="520" alt="The real Zeg bubble shows microphone levels, grows to three lines, pauses for cleanup and offers Copy transcription."></a>
</p>

**Clicked away?** Hover over the bubble to save it, even mid-fade. Choose **Copy transcription** to get the whole result, including paragraph breaks. The countdown defaults to five seconds, followed by a three-second fade. Once the bubble closes, Zeg forgets the text.

## Built to be faaaaaast.

**Zeg 0.1.0 · Build 14.** In an English replay on our M1, the first word was ready for preview in about 0.3 seconds. The median wait for clean text after stopping was under 0.2 seconds with either model.

| Speech model | Audio starts → first preview | Stop → clean text |
| --- | ---: | ---: |
| Compact · 8 languages | **278 ms** | **158 ms** |
| Multilingual · 25 languages | **320 ms** | **177 ms** |

Those are medians from eight real-time replays per model of the same 8.9-second English clip on a 16 GB M1 MacBook Air. Live words and English cleanup were on. The timers exclude model loading, opening the mic, drawing the preview and pasting into another app. A fresh model load took up to 21.5 seconds. [See all 16 runs](Documentation/PERFORMANCE.md#build-14--all-16-runs).

**What got faster?** On that clip, the median wait after stopping fell from 172 to 158 ms for Compact and from 185 to 177 ms for Multilingual compared with build 13. In a separate benchmark, [English cleanup alone took a third less time, from 71.9 to 47.9 ms per example](Documentation/PERFORMANCE.md#what-changed-in-build-14). Same model, fewer trips to the GPU.

Zeg converts incoming audio as you talk. On longer recordings, it can recognize completed sections early and check them against the final audio before reusing them. Core ML can use the Neural Engine for speech. Metal accelerates English cleanup. Your internet connection gets the day off.

## A little less “um.”

> **You say** &nbsp; “Uhm, I think we should, er, ah, you know, switch back to Friday.”
>
> **Zeg types** &nbsp; “I think we should switch back to Friday.”

Local rules catch repeated starts and hesitations. **S1-mini by Superwhisper** helps with phrasing and punctuation. The default writing style is `semi-formal`. A session-leading `list` turns errands into bullets. A session-leading `email` gives a message a greeting, body and sign-off. [Try the examples](https://stephansturges.github.io/Zeg/#cleanup).

**Cleanup and both spoken commands are English-only.** For French and other detected languages, or when unsure, Zeg keeps the original transcript. Disable all three with one switch in the menu. Always review important text.

[![Zeg’s menu with the model and English cleanup controls, next to its welcome screen.](Brand/Inside.png)](https://stephansturges.github.io/Zeg/#how)

- **Pick a model, then speak.** Compact (250M) detects Dutch, English, French, German, Italian, Polish, Portuguese and Spanish. Multilingual (0.6B) [covers 25 languages](https://stephansturges.github.io/Zeg/#faq). Both QVAC TranscribePsy2 models are bundled. Only the selected one loads.
- **Your keyboard, your call.** Use Fn, choose a shortcut or turn on hold-to-talk. Enable **Show live words** to see the rolling preview. Earlier words briefly glow orange when Zeg revises them. It’s off by default for screen sharing.
- **Local by design.** No account, telemetry, runtime downloads or saved dictation history. The receiving app can store inserted text. Copy uses the system clipboard. [Privacy details](Documentation/PRIVACY.md)

## Install Zeg

1. **[Download the disk image](https://github.com/stephansturges/Zeg/releases/download/v0.1.0/Zeg-0.1.0-arm64.dmg)** for an Apple silicon Mac running macOS 14 or later. Zeg and its disk image are signed by Stephan Sturges and notarized by Apple.
2. **Verify the file.** Run the command below in Terminal and compare the result with `SHA256SUMS` on the [release page](https://github.com/stephansturges/Zeg/releases/tag/v0.1.0). Stop if the checksums differ or macOS reports a problem with the signature. [More about verification](Documentation/VERIFY_RELEASE.md)

   ```sh
   shasum -a 256 ~/Downloads/Zeg-0.1.0-arm64.dmg
   ```

3. **Open the DMG.** Quit any older Zeg first. Drag **Zeg** to **Applications**, eject the image and launch Zeg from Applications.
4. **Allow Microphone and Accessibility** so Zeg can hear you and insert text. When updating, remove the old Zeg entry in **Privacy & Security → Accessibility** with **−** first. Then use **+** to add `/Applications/Zeg.app` and enable it.
5. **Try the shortcut in setup.** The Z menu shows the active key. If Fn is unavailable, look for Option–Space or Control–Option–Space. The first model load can take tens of seconds.

[Using Zeg](Documentation/USING.md) covers the Globe key and emoji picker, terminals, custom shortcuts, Copy and updating. Zeg has no automatic updater.

## Under the hood

[Build from source](Documentation/BUILDING.md) · [Model provenance](Documentation/MODEL_PROVENANCE.md) · [Threat model](Documentation/THREAT_MODEL.md) · [Security](SECURITY.md) · [Contributing](CONTRIBUTING.md)

Zeg is [GPL-3.0-or-later](LICENSE). It uses local subsets of FluidAudio and llama.cpp, QVAC TranscribePsy2 models derived from NVIDIA Parakeet, and S1-mini by Superwhisper. See the [source history](UPSTREAM.md), [notices](NOTICE) and [third-party licenses](THIRD_PARTY_NOTICES.md).
