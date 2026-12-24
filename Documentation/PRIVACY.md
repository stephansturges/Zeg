# Privacy

Zeg turns microphone audio into text and does all editing on the same Mac.
There is no online mode.

## Runtime data flow

```text
microphone
   │
   ▼
memory-only Float32 audio (maximum 10 minutes)
   │
   ▼
selected TranscribePsy2 model through Accelerate and Core ML
   │
   ▼
memory-only transcript
   │
   ├── ordinary dictation → original or Quick cleanup → direct insertion
   │                        (English S1-mini or local text rules)
   │
   └── Smart Mode → S1-mini with adapter → check rewrite → insert or offer Copy
```

Zeg does not send audio, transcripts, settings, diagnostics, or usage
events to a Zeg service. It has no account, analytics SDK, advertising,
crash uploader, cloud transcription endpoint, model downloader, automatic
updater, appcast, or remote configuration.

Build and release machines do use the network to obtain source dependencies and
the pinned models, interact with GitHub, and request Apple notarization. Those
operations are not present in the installed runtime application.

## What is processed or stored

| Data | Processing and lifetime |
| --- | --- |
| Microphone audio | Zeg keeps up to ten minutes of audio in process memory until transcription finishes, fails or is cancelled. It never creates a recording file. On longer recordings, the local speech model can process completed sections as you speak, even with live words off. Before reuse, Zeg checks each section against the full recording. The temporary tokens and audio fingerprints belong to that session only. |
| Transcript | For ordinary cleanup, S1-mini receives text only after final English transcription. Smart Mode sends the final text in its original language to the same local helper. The bubble keeps the original and selected text together in memory so you can continue. A fresh recording replaces the current note. While the bubble stays open, the menu can offer retries for up to three failed insertions, including their originals, for at most two minutes each. Copying a failed result resolves its retry. Closing the bubble clears outstanding retries. No transcript history is saved. |
| Preferences | Shortcut and recording mode, selected microphone identifier, selected speech model, launch-at-login choice, live-preview choice and size, countdown duration, clipboard-fallback choice, cleanup choice/style, Smart Mode and double-tap preferences, saved list/email prefix choices from older builds, and onboarding/disclosure completion. These preferences are stored in macOS UserDefaults for bundle ID `com.stephansturges.zeg`. Transcript content is never stored in preferences. |
| Logs | Apple Unified Logging receives fixed operation identifiers and error type names. Log calls cannot accept audio, transcript text, clipboard contents, arbitrary paths, or free-form user text. |
| Models | Zeg loads only the selected speech model for ASR. Both speech models, the cleanup model, an optional Smart adapter and the sealed Metal library come from the signed application bundle. S1-mini can stay resident while enabled. Zeg releases it when both editors are off, after 15 minutes without an active or recoverable session, under memory pressure, or during shutdown. After memory pressure, Zeg waits five minutes before preparing it again. The only prompt tokens reused across requests are fixed instructions and styling controls. Zeg has no runtime model download or on-disk prompt cache. |

## Optional transcript cleanup

Quick cleanup applies only to ordinary dictation. Zeg uses Apple’s
Natural Language framework to check the final text locally. It does
not save the detected language. Only English goes through the ordinary
S1-mini by Superwhisper editor. French, German and Dutch can get local
hesitation and restart repairs. Long passages in other recognized
languages can get paragraph breaks. Zeg skips uncertain edits.

Quick cleanup is checked by default after the setup disclosure. You can
disable it at any time. The English writing style defaults to semi-formal.
Ordinary dictation keeps “list” and “email” as spoken. Choose Smart
Mode for structured formatting, even with Quick cleanup off.

With cleanup enabled and ready, English prose also gets local checks for
hesitations, repeated starts and sentence boundaries. Very long passages may
receive only these edits. No preview audio or text is used for cleanup.
Cleanup adds local model work, memory use, and a short delay after final ASR.
The top overlay reports that work. A new hotkey press can start capture without
waiting for an older cleanup request; results remain session-isolated. Failure,
timeout, cancellation, invalid output, missing assets, or memory pressure falls
back locally and never causes a network request.

The application into which Zeg inserts text receives the transcript and
may store, sync, or transmit it under that application's own policy. macOS and
software with sufficient local privileges can inspect process memory or audio;
Zeg cannot protect data on a compromised operating system.

## Permissions

Zeg requests only:

- **Microphone:** required to capture the dictation you initiate.
- **Accessibility:** required to set selected text or post Unicode keyboard
  events into the focused application.

For Fn alone, Zeg listens for modifier changes and checks whether the
system-wide key-down count changed while you held Fn. This lets it ignore
Fn combinations without reading the keys you typed. Other keyboard shortcuts
use the macOS Carbon hotkey API, which receives the registered shortcut’s
press and release events. While you are recording a new shortcut, the
recorder handles key presses inside Zeg.

With Fn assigned and Accessibility enabled, Zeg temporarily changes the
standalone Globe key’s emoji action to **Do Nothing**. A local recovery
flag records whether that setting originally used the macOS default.
Zeg restores the emoji action on quit or reassignment, or on its next
launch after an interruption. If you change to a different action in
System Settings, Zeg leaves your new choice alone.

If you explicitly bind a middle
or extra mouse/accessory button, Zeg additionally monitors only macOS
`otherMouseDown` and `otherMouseUp` events and discards every button number
except the one you selected. The bubble tracks entry, exit and button clicks
within its own bounds. It uses the current pointer location to choose a
display and check for hover. There is no global pointer movement or
primary/secondary click monitor.

Launch at login is optional and off by default. It uses macOS
`SMAppService.mainApp`; it does not install a privileged helper.

## Live transcript overlay

The top-right bubble shows status and controls without taking keyboard
focus or writing notifications. Adjusting **Preview size** while idle shows
a fixed sample without accessing the microphone, clipboard or past notes.
Clicking **×** or dragging the bubble to the right cancels a recording or processing
before insertion. Dismissing the result clears Zeg’s copy and any pending
retries. It cannot undo an insertion or erase text you already copied.

While recording, an orange trace shows about four seconds of input levels.
It reads the microphone buffer already used for speech recognition. There
is no second recorder or saved level history.

Live text is optional and off by default. When enabled, Zeg requests
a preview roughly four times per second from at most the last eight seconds of audio.
For the selected speech model, a smaller Core ML graph prepares in the
background using silence. The full graph handles live words until the
smaller one is available. Both use the same microphone buffer.
The panel grows down to three lines, then scrolls upward. The actual interval depends
on model speed. Preview uses extra energy, and nearby people, screenshots
and screen sharing may reveal the displayed words. Turning it off hides
dictated words and leaves the controls available. Only a separate full
transcription can supply insertion and Copy.

## Continuing a note

**Continue dictation** opens the microphone again in the same mode. Only
the new audio is captured. Ordinary dictation keeps the earlier result and
adds the new segment. Smart Mode sends all the original words from the
current note to the local editor again. Starting a new note with the
shortcut does not include earlier speech.

If the first edit succeeded, Zeg can append new text when the earlier
result is unchanged and the same app, window, field and insertion point
are available. Zeg keeps temporary Accessibility references, a cursor
position and a character count where available. It never requests the
document text to compare it. These checks cannot detect every edit of
the same length. If the rewrite changes the earlier text or Zeg cannot
verify the append, **Copy** gives you the whole note to place yourself.
If the first insertion was refused before dispatch, continuing can send
the combined note once to the field focused when you click Continue.

## Smart Mode

Smart Mode uses one local pass with S1-mini by Superwhisper and a Zeg
adapter trained on synthetic dictations. It replaces Quick cleanup
for that recording. The same instruction is used for every language.
Quick and Smart share one local helper with network access disabled.
It receives text through a private pipe. The helper keeps the base model,
Smart adapter and fixed instructions ready between requests. Each request
starts from the supplied transcript without any previous chat history. Zeg releases the helper after 15 idle
minutes, on memory pressure or when you quit. No recording, transcript
or model output is uploaded.

Stopping Smart Mode requests insertion of the completed rewrite in the
original destination. A warning can accompany an inserted rewrite. The normal countdown
starts after the insertion attempt. Hover to keep the result. Right-click
**Copy** to copy the original. If the editor cannot finish
or validate a rewrite, the original is available to copy without insertion.

In terminals and supported Chromium browsers, Smart Mode uses one
temporary clipboard paste for multiline text, even when automatic fallback
is off. This preserves internal line breaks and strips trailing ones.
**A shell can execute pasted lines.** Some sites may send on a line break.
Ordinary dictation and retries keep their existing clipboard preferences.

## Clipboard compatibility

In recognized terminal apps the automatic insertion payload for ordinary
prose has paragraph breaks converted to spaces. Multiline lists, emails
and unclassified text stay in recovery for manual review. A change of
foreground app can stop automatic insertion. Directing keyboard events
to an app alone cannot confirm receipt by the destination.

In supported Chromium browsers, Zeg keeps temporary Accessibility references
to the window and editor where dictation started. It checks their identity
before delivery and uses the field's character count and selection range to
look for an edit. It does not read the field's contents, page URL or
window title. The references last through the result countdown and any explicit continuation.
Zeg does not activate a window, disable notifications, or automatically
repeat an uncertain write. Some editors do not expose enough information
to verify an edit. Check the field before pasting a second copy.

**Copy** is an explicit action. It puts the complete selected result on the
system clipboard even if automatic fallback is disabled. The copied text
remains there until replaced and can be seen by clipboard managers and
Universal Clipboard. The result remains visible for five seconds by default
(adjustable from one to ten), then fades for three seconds. Hovering during
either phase restores the bubble and keeps it open, even after a menu retry
expires. Moving away starts a new three-second fade.

Clipboard fallback is off by default. When enabled, Zeg can use it when
other insertion methods fail or are unsuitable, including formatted text
in supported Chromium browsers. With fallback off, ordinary prose there
is delivered as a single line and structured multiline text is held for
manual review. For a clipboard paste, Zeg snapshots every
pasteboard item, writes the transcript, posts Command-V, and restores the prior
clipboard after a short delay if nothing else has changed it.

Clipboard managers, Universal Clipboard, the destination app, or another local
process can observe the temporary transcript before restoration. To avoid
clipboard exposure, leave fallback off and avoid **Paste** and **Copy**. If another process changes the
clipboard during insertion, Zeg preserves the newer value rather than
overwriting it with the snapshot.

## Removing local state

Quit Zeg to release in-memory audio, text, and loaded model state. To
remove preferences:

```sh
defaults delete com.stephansturges.zeg
```

Disable “Launch Zeg at login” before deleting the app. In Zeg Settings →
Privacy, choose **Open Settings** beside Microphone or Accessibility to
review that permission in System Settings → Privacy & Security. An **Allowed**
checkmark means macOS already reports access for that permission.

After an update, macOS may retain the previous build’s Accessibility
entry. In Accessibility, remove the old Zeg entry with − first, then add the current
`/Applications/Zeg.app` with + and enable it. Return to check access.
Quit and reopen Zeg if macOS still reports that access is missing.
Quit the old Zeg process before replacing the app so the new build can
actually launch. Zeg opens System Settings directly and checks Accessibility
without requesting a second prompt. macOS does not expose an API that lets an app add or approve
itself in Accessibility, and Zeg never edits the TCC database directly.

## Verification and changes

The source-level offline contract and signed release checks are described in
[THREAT_MODEL.md](THREAT_MODEL.md) and [VERIFY_RELEASE.md](VERIFY_RELEASE.md).
Changes that add any runtime networking, content logging, history, or remote
update behavior require an explicit privacy review and a prominent update to
this document before release.

Report a suspected privacy or security defect privately as described in
[SECURITY.md](../SECURITY.md).
