# Changelog

## 0.1.6 · 24 December 2026

[Download build 28 for Apple silicon](https://github.com/stephansturges/Zeg/releases/tag/v0.1.6).

- **Faster live words.** Both speech models now use an encoder sized for the last eight seconds. On an M1 MacBook Air the median time per full preview fell from 43.6 to 32.1 ms with Compact and from 74.3 to 53.5 ms with Multilingual. [See the replay and timing method](Documentation/PERFORMANCE.md#live-words).
- Both shapes share the trained weights on disk. The extra files add about 10 MB across both speech models. Turn on **Show live words** in the Z menu to use the faster path.
- The full encoder handles previews during warm-up and if the shorter one is unavailable. It still handles final recognition. Your shortcut, settings, Quick cleanup and the Smart Mode editor from 0.1.5 stay the same.

## 0.1.5 · 23 December 2026

[Download build 27 for Apple silicon](https://github.com/stephansturges/Zeg/releases/tag/v0.1.5).

- Make the preview larger or smaller with **Preview size** in the Z menu. The sample follows the slider from 80% to 200%. The default stays at 100%.
- Drag the bubble’s background to the right to dismiss it. While recording, that discards the recording just like **×**. A short drag springs back.
- Smart Mode has a [new local editor](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/afa543fead6e529274755835ca2717cf19090e45) trained to follow spoken choices and corrections. On 1,584 unseen messages, Smart Mode matched the intended edit 637 times, up from 472 in 0.1.4. On 720 shuffled choices it went from 292 to 403. The harder cases deserve a look. On the 264 requests to pick one alternative in the unseen messages, wrong choices without a warning rose from 15 to 22. Neither editor fully matched any of the 89 complex messages over 400 words in that set. [Compare every edit](Research/SmartMode/README.md#what-changed-in-015).
- Both speech models, Quick cleanup and Fn are unchanged. Check important edits, especially names, quantities and alternatives. Right-click **Copy** for the original while the result is visible.

## 0.1.4 · 22 December 2026

[Download build 26 for Apple silicon](https://github.com/stephansturges/Zeg/releases/tag/v0.1.4).

- Forgot a sentence? Click **Continue dictation** beside **Copy** while the result is visible. Ordinary dictation adds the new words. Smart Mode reconsiders the entire original note, including anything it cut the first time.
- Zeg appends only the new text when it can verify the earlier insertion point and the previous wording still matches. If you revise something already inserted or move the cursor, use **Copy** for the whole note. Zeg leaves the earlier text in place.
- Smart Mode can now accept a clear correction to an earlier quantity, even when you mention somebody else’s number in between. It still shows **Check numbers**. If Zeg detects a swapped amount or a lost detail in the edit, it leaves the original available through **Copy**. In a [replay of 384 quantity corrections](Research/SmartMode/README.md#what-changed-in-014), returned matches rose from 186 to 369 with the same model.

## 0.1.3 · 22 December 2026

[Download build 25 for Apple silicon](https://github.com/stephansturges/Zeg/releases/tag/v0.1.3).

- Smart Mode has a [new local editor](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/181db5031bb80eebe6e645f1712965757a50adb3). Its final training round used 230,400 messages in 25 languages, including long dictations and pairs of instructions that change which part to keep.
- It matched more reference edits in our [synthetic comparison](Research/SmartMode/README.md#what-changed-in-013). It also kept the wrong choice more often when given three options. Check alternatives and quantities before sending. Right-click **Copy transcription** to recover the original.
- Both speech models, Quick cleanup, the Fn controls and offline operation are unchanged.

## 0.1.2 · 19 December 2026

[Download build 24 for Apple silicon](https://github.com/stephansturges/Zeg/releases/tag/v0.1.2).

- Smart Mode handles more numbered lists, parenthetical asides and spoken changes of plan in our [development comparison](Research/SmartMode/README.md#what-changed-in-012).
- We continued training the [editor](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/8305cf43ebb55efaa87eeae54f0a26ed2a51266b) on 184,320 more synthetic dictations in 25 languages. Both speech models, Quick cleanup and the Fn controls are unchanged.
- Smart Mode can still drop a sentence you want to keep. Check important details before sending. Hover over the result, then right-click **Copy transcription** and choose **Copy original**.

## 0.1.1 · 18 December 2026

[Download build 23 for Apple silicon](https://github.com/stephansturges/Zeg/releases/tag/v0.1.1).

- Enable **Show live words** and double-tap Fn to start Smart Mode. You can also use the sparkles mid-recording or set Smart as your default.
- Stop once to insert a finished rewrite. Hover to keep it around and right-click **Copy transcription** to recover the original. Check names, numbers, list entries and restarts.
- Smart Mode uses a [20 MB adapter](https://huggingface.co/MirilAI/Zeg-Smart-Mode-S1-mini-LoRA/tree/ff07f90afa6a51bd2536a5a839a8bafc6e59a0c0) trained on synthetic dictation across 25 languages. It shares one local copy of S1-mini by Superwhisper with Quick cleanup.
- Quick cleanup now trims common hesitations in French, German and Dutch as well as English. Use Smart Mode to format lists and emails.
- Click the orange mic to stop, adjust the copy countdown from 1 to 10 seconds, and open the macOS Mic Mode picker from Settings.
- Smart Mode pastes multiline text automatically in terminals and supported browsers. **A shell may execute pasted lines.**

## 0.1.0 · 17 December 2026

[Download build 14 for Apple silicon](https://github.com/stephansturges/Zeg/releases/tag/v0.1.0).

- Developer ID signatures and Apple notarization for Zeg and the DMG.
- Live words now flow across three lines. A corrected word glows orange
  briefly so you can see what changed. The preview freezes when you stop.
- Setup and updates always show Microphone access and how to fix it.
- Both speech models skip a redundant vocabulary ranking in automatic mode.
  English cleanup checks more proposed words at once on Metal. See the
  [measurements and limitations](Documentation/PERFORMANCE.md).
- Chrome, Brave and other supported Chromium browsers now receive one
  edit in the original window and field. If focus moves or the site blocks
  input, Zeg offers recovery in the bubble. No need to hold Fn.
  [Browser insertion and paragraph settings](Documentation/USING.md#dictating-in-a-browser)
- English cleanup on the base M1 shares more work across tokens and
  combines several Metal operations. The speech and cleanup models are unchanged.
- If macOS reclaims memory, Zeg can read cleanup weights back in
  batches. If cleanup times out, Zeg keeps Metal ready for the next
  dictation.
- The Z menu now controls how long the preview stays open. Settings
  keeps scrolling inside the window, including between controls.

## 0.1.0 Preview 1 · 16 December 2026

The [first downloadable preview](https://github.com/stephansturges/Zeg/releases/tag/v0.1.0-preview.1) is build 9 for Apple silicon.
It bundles both speech models and English cleanup. The app is ad hoc
signed and the disk image is unsigned. Apple hasn’t notarized this preview.
See the [install guide](README.md#install-zeg) and [timings](Documentation/PERFORMANCE.md).

- Both speech models now use QVAC TranscribePsy2. Compact (250M) supports
  eight languages, including Dutch. Multilingual (0.6B) supports 25.
  Choose the model from the Z menu or Settings. Expand the language count
  to compare the languages they recognize automatically. Updates keep the
  model and shortcut and clear the old language override. An orange
  loading ring shows which model is switching, even on a fast cached load.
- Use **Cleanup (English only)** in the Z menu or Settings to switch
  cleanup and the **list** and **email** commands off together. Zeg
  checks the final text locally and skips these edits when it detects
  another language or is unsure. Clear English lists of three or more
  parallel items can now get bullets when the cleanup model returns a
  single sentence.
- Check the microphone’s current sample rate and retry a changing input
  connection. A headset switching between 16 and 48 kHz could previously
  cause Zeg to quit as dictation started.
- The last line pulses during cleanup, then offers **Copy transcription**.
  The countdown defaults to five seconds. Hover to stop the three-second
  fade, even after it starts. Closing the bubble clears the result.
- Return to the requesting setup or Settings window after a permission
  prompt. A window you close stays closed.
- Rotate two microphone buffers and convert incoming audio once, keeping
  the full recording in memory at the speech model's sample rate on common
  devices. Count audio captured during loading toward the first preview.
- Prepare finished sections of long recordings while you speak and check
  their audio again at stop. Run the new speech encoders on Core ML and
  the token graphs on Accelerate when available. Run cleanup with a
  smaller Metal library and specialized matrix kernels on the base M1.
- Watch four seconds of microphone activity above a smaller preview that
  grows down to three lines. The text holds steady during cleanup and Copy.
- Tap Fn to start and again to insert. Zeg temporarily pauses the Fn emoji
  action when assigned. Updates preserve saved shortcuts and hold-to-talk.
  Switch microphones from the waveform Z menu.
- Insert ordinary prose as one line in recognized terminals. Copy keeps
  paragraphs, and structured multiline results still require confirmation.
- Repair repeated English starts in long passages. Speed up ordinary prose
  on Metal by letting S1-mini verify likely continuations in batches.
- Replace the old Accessibility entry from a dedicated update screen.
  Opening System Settings no longer triggers another Accessibility prompt.
- Use native Liquid Glass controls and window backgrounds on macOS 26 and
  later. Keep the title bar interactive. Fit all seven licenses in Settings,
  with direct access to the full notices in Finder.

## Initial source publication · 16 December 2026

Initial Zeg source snapshot for macOS 14 and later on Apple silicon.

- Press a shortcut to start and again to insert. Hold-to-talk remains optional.
- Watch a right-aligned live preview, cancel from the bubble and copy the
  full result after dictation. Hover pauses dismissal.
- Start recording while the speech model prepares and recover from an
  unavailable microphone or a stalled input stream.
- Use either bundled speech model offline. Optional English cleanup combines
  local hesitation repair, S1-mini by Superwhisper and paragraph breaks.
- Reuse the fixed cleanup instructions in memory and reduce the inference
  buffers while keeping the same models.
