# Privacy

Zeg turns microphone audio into text on the same Mac and can
optionally clean the final English transcript with S1-mini by Superwhisper.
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
   ├── cleanup disabled or unavailable ───────────────────────────────┐
   │                                                                 │
   ▼                                                                 │
S1-mini by Superwhisper through sealed local llama.cpp/Metal          │
   │                                                                 │
   └──────────────── memory-only selected text ◀─────────────────────┘
   │
   ▼
focused application through Accessibility or Unicode events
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
| Transcript | S1-mini receives text only after final English transcription. The bubble keeps the full selected result in memory until it closes or a new recording takes its place. While the bubble stays open, the menu can offer retries for up to three failed insertions for at most two minutes each. Copying a failed result resolves its retry. Closing the bubble clears outstanding retries. No transcript history is saved. |
| Preferences | Shortcut and recording mode, selected microphone identifier, selected speech model, launch-at-login choice, live-preview choice, countdown duration, clipboard-fallback choice, cleanup choice/style, list/email prefix choices, and onboarding/disclosure completion. These preferences are stored in macOS UserDefaults for bundle ID `com.stephansturges.zeg`. Transcript content is never stored in preferences. |
| Logs | Apple Unified Logging receives fixed operation identifiers and error type names. Log calls cannot accept audio, transcript text, clipboard contents, arbitrary paths, or free-form user text. |
| Models | Zeg loads only the selected speech model for ASR. Three immutable model payloads and one sealed Metal library come from the signed application bundle. S1-mini can stay resident while enabled. Zeg releases it on disable, after 15 minutes without an active or recoverable session, under memory pressure, or during shutdown. After memory pressure, Zeg waits five minutes before preparing it again. The only prompt tokens reused across requests are fixed instructions and styling controls. Zeg has no runtime model download or on-disk prompt cache. |

## Optional transcript cleanup

Both speech models recognize their supported languages automatically.
When cleanup is enabled, Zeg uses Apple's Natural Language framework
on this Mac to check the final text before running the English editor or
interpreting spoken commands. Other languages and uncertain results skip
these edits. Zeg does not save the detected language.

Cleanup is checked by default only after its setup disclosure is shown. It is
English-only, uses semi-formal style by default, and can be disabled at any
time. Independent default-on settings recognize `list` or `email` only as the
first complete word of a new dictation session. A recognized command is
removed before cleanup and from automatic fallback text. Mentioning either
word later in a dictation does not select a format.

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
focus or writing notifications. **×** cancels a recording or processing
before insertion. Dismissing the result clears Zeg’s copy and any pending
retries. It cannot undo an insertion or erase text you already copied.

While recording, an orange trace shows about four seconds of input levels.
It reads the microphone buffer already used for speech recognition. There
is no second recorder or saved level history.

Live text is optional and off by default. When enabled, Zeg requests
a preview roughly four times per second from at most the last eight seconds of audio.
The panel grows down to three lines, then scrolls upward. The actual interval depends
on model speed. Preview uses extra energy, and nearby people, screenshots
and screen sharing may reveal the displayed words. Turning it off hides
dictated words and leaves the controls available. Only a separate full
transcription can supply insertion and Copy.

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
window title. The references are released after delivery or cancellation.
Zeg does not activate a window, disable notifications, or automatically
repeat an uncertain write. Some editors do not expose enough information
to verify an edit. Check the field before pasting a second copy.

**Copy transcription** is an explicit action. It puts the complete selected result on the
system clipboard even if automatic fallback is disabled. The copied text
remains there until replaced and can be seen by clipboard managers and
Universal Clipboard. The result remains visible for five seconds by default
(adjustable from one to 60), then fades for three seconds. Hovering during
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
process can observe the temporary transcript before restoration. Leave this
setting disabled if that is unacceptable. If another process changes the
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
