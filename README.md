[![Zeg — You talk. Zeg types. Offline dictation for Mac.](Brand/Zeg.png)](https://stephansturges.github.io/Zeg/)

<p align="center">
  <strong><a href="https://github.com/stephansturges/Zeg/releases/download/v0.1.0-preview.1/Zeg-0.1.0-preview.1-arm64.dmg">↓ Download Zeg for Mac (.dmg)</a></strong>
  &nbsp; · &nbsp; <a href="#install-zeg">Install guide</a>
  &nbsp; · &nbsp; <a href="https://stephansturges.github.io/Zeg/">Interactive demo</a>
  &nbsp; · &nbsp; <a href="https://github.com/stephansturges/Zeg/releases/tag/v0.1.0-preview.1">Release &amp; checksums</a>
</p>
<p align="center">
  <strong>Free · Apple silicon · macOS 14+ · 1.27 GB</strong><br>
  <sub>Preview 1 is ad hoc signed. Apple hasn’t notarized it. Read the install guide before opening.</sub>
</p>

## Yes, another dictation app.

There are roughly a thousand dictation apps for Mac. Three more launched while you were reading that sentence. We still think ours is the best.

**Zeg** is Dutch for “say.” Click where you want to type. Tap **Fn** (the Globe key), speak when the orange mic appears, then tap **Fn** again. Your words land at the cursor. Go ahead and turn off the Wi-Fi. Everything Zeg needs is already on your Mac.

<p align="center">
  <a href="https://stephansturges.github.io/Zeg/#how"><img src="Brand/Dictation.gif" width="520" alt="The real Zeg bubble shows microphone levels, grows to three lines, pauses for cleanup and offers Copy transcription."></a>
</p>

**Clicked away?** Hover over the bubble to save it, even mid-fade. Choose **Copy transcription** to get the whole result, including paragraph breaks. The countdown defaults to five seconds, followed by a three-second fade. Once the bubble closes, Zeg forgets the text.

## Built to be faaaaaast.

We care about the two moments when you’re waiting for the computer. When do you see your first word? When can you move on?

| Speech model | First live word | Stop to clean text |
| --- | ---: | ---: |
| Compact · 8 languages | **282 ms** | **191 ms** |
| Multilingual · 25 languages | **298 ms** | **179 ms** |

Medians from five real-time replays per model of the same 8.9-second English clip on a 16 GB M1 MacBook Air. Both models were tested separately with live words and English cleanup on. Timing starts with the models ready and excludes opening the mic, drawing the preview and pasting into another app. A fresh model load took up to 21.4 seconds in these runs. [See the method and all ten results](Documentation/PERFORMANCE.md).

Zeg converts incoming audio as you talk. On longer recordings, it can recognize completed sections early and check them against the final audio before reusing them. Core ML can use the Neural Engine for speech. Metal accelerates English cleanup. Your internet connection gets the day off.

## A little less “um.”

> **You say** &nbsp; “Uhm, I think we should, er, ah, you know, switch back to Friday.”
>
> **Zeg types** &nbsp; “I think we should switch back to Friday.”

Local rules catch repeated starts and hesitations. **S1-mini by Superwhisper** helps with phrasing and punctuation. The default writing style is `semi-formal`. A session-leading `list` turns errands into bullets. A session-leading `email` gives a message a greeting, body and sign-off. [Try the examples](https://stephansturges.github.io/Zeg/#cleanup).

**Cleanup and both spoken commands are English-only.** For French and other detected languages, or when unsure, Zeg keeps the original transcript. Disable all three with one switch in the menu. Always review important text.

[![Zeg’s menu with the model and English cleanup controls, next to its welcome screen.](Brand/Inside.png)](https://stephansturges.github.io/Zeg/#how)

- **Pick a model, then speak.** Compact (250M) detects Dutch, English, French, German, Italian, Polish, Portuguese and Spanish. Multilingual (0.6B) [covers 25 languages](https://stephansturges.github.io/Zeg/#faq). Both QVAC TranscribePsy2 models are bundled. Only the selected one loads.
- **Your keyboard, your call.** Use Fn, choose a shortcut or turn on hold-to-talk. Enable **Show live words** to see the rolling preview. It’s off by default for screen sharing.
- **Local by design.** No account, telemetry, runtime downloads or saved dictation history. The receiving app can store inserted text. Copy uses the system clipboard. [Privacy details](Documentation/PRIVACY.md)

## Install Zeg

1. **[Download the disk image](https://github.com/stephansturges/Zeg/releases/download/v0.1.0-preview.1/Zeg-0.1.0-preview.1-arm64.dmg)** for an Apple silicon Mac running macOS 14 or later. This development preview has an ad hoc app signature, an unsigned DMG and no Apple notarization. macOS can’t verify the publisher. Only continue if you trust the source.
2. **Verify the file.** Run the command below in Terminal and compare the result with `SHA256SUMS` on the [release page](https://github.com/stephansturges/Zeg/releases/tag/v0.1.0-preview.1). Stop if they differ. [More about verification](Documentation/VERIFY_RELEASE.md)

   ```sh
   shasum -a 256 ~/Downloads/Zeg-0.1.0-preview.1-arm64.dmg
   ```

3. **Open the DMG.** Quit any older Zeg first. Drag **Zeg** to **Applications**, eject the image and launch Zeg from Applications.
4. **If macOS can’t verify the developer**, read [Apple’s guidance](https://support.apple.com/en-us/102445). If you trust this exact build, go to **System Settings → Privacy & Security → Open Anyway** after the first launch attempt. Stop if macOS reports damage or malware.
5. **Allow Microphone and Accessibility** so Zeg can hear you and insert text. When updating, remove the old Zeg entry in **Privacy & Security → Accessibility** with **−** first. Then use **+** to add `/Applications/Zeg.app` and enable it.
6. **Try the shortcut in setup.** The Z menu shows the active key. If Fn is unavailable, look for Option–Space or Control–Option–Space. The first model load can take tens of seconds.

[Using Zeg](Documentation/USING.md) covers the Globe key and emoji picker, terminals, custom shortcuts, Copy and updating. Zeg has no automatic updater.

## Under the hood

[Build from source](Documentation/BUILDING.md) · [Model provenance](Documentation/MODEL_PROVENANCE.md) · [Threat model](Documentation/THREAT_MODEL.md) · [Security](SECURITY.md) · [Contributing](CONTRIBUTING.md)

Zeg is [GPL-3.0-or-later](LICENSE). It uses local subsets of FluidAudio and llama.cpp, QVAC TranscribePsy2 models derived from NVIDIA Parakeet, and S1-mini by Superwhisper. See the [source history](UPSTREAM.md), [notices](NOTICE) and [third-party licenses](THIRD_PARTY_NOTICES.md).
