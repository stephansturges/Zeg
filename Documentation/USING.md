# Using Zeg

**Offline dictation for Apple silicon Macs.** *Zeg* is Dutch for “say”.

After [installation and setup](../README.md#install-zeg), put your cursor in a text field and tap **Fn** (the Globe key). Speak when
the orange microphone appears, then tap again. Zeg transcribes your speech
on your Mac and inserts the text where you’re typing. Updates keep your
current shortcut. Check the Z in the menu bar to see which key is active.

![Zeg showing microphone levels, a growing three-line preview, cleanup and Copy](../Brand/Dictation.gif)

## If you click away

Press Fn again to finish. The words stay still while Zeg cleans up the
text. **Copy transcription** appears below them and copies the full
result, including paragraph breaks. If you see **Check before pasting**,
look at the destination first to avoid a duplicate.

The ring counts down five seconds, then the bubble fades over three
seconds. Hover at any point to bring it back to full brightness and keep
it open. Moving away starts a fresh three-second fade. Set **Preview
cooldown** in the Z menu or **Settings → Dictation** to choose 1–60
seconds. Both controls change the same countdown, even with live words off.

Use **×** to cancel while recording or processing. Once insertion has begun,
× dismisses the bubble. If insertion fails, you can retry in the menu
while the bubble is open. Once it closes, Zeg forgets the result.

### Dictating in a browser

Click the editor before you start. In Brave, Chrome, Edge and other supported
Chromium browsers, Zeg remembers the window and field for that recording.
If you change tabs, move to a different field or leave the browser, Zeg
keeps the result in the bubble instead of typing somewhere else. For
**Check the field**, click where you want the text and retry from the Z
menu. For **Check before pasting**, check what's already there first.

Some sites treat a keyboard line break as Send. By default Zeg joins
paragraphs of ordinary prose in these browsers. Multiline lists, emails
and raw multiline text without a known format stay available to copy.
**Copy transcription** keeps all the
formatting. To paste formatted text automatically, enable **Settings →
Privacy → Allow clipboard compatibility fallback**. Clipboard managers
and Universal Clipboard may see temporary text.

### Dictating in a terminal

In recognized terminals, Zeg joins paragraphs of ordinary prose into one
line. It never sends Return to submit the line. **Copy transcription** keeps the paragraph
breaks. Multiline lists and emails wait for you to review them in the menu.
Check the destination before pasting multiple lines into a shell.

## Make it yours

Open the Z in the menu bar to see your shortcut, speech model and
microphone. Click the keys to change the shortcut or the microphone name
to choose an input. **System Default** follows macOS when you switch
devices. The orange waveform shows about four seconds of microphone
activity, even with live words off. A flat trace means little or no input.

- Turn on **Show live words** in the menu or on the last setup screen to
  let the bubble grow down to three lines. New words fade in at the bottom
  right. Older words shrink as they move up and fade away at the top left.
  When Zeg revises an earlier word, the new wording briefly turns orange
  and fades back to white. The newest word stays white as it takes shape.
  Reduce Motion turns off the animation. Zeg can wait one update before
  showing a disputed phrase and holds the preview during quiet pauses
  and final transcription. The full recording determines the result.
  Live text is off by default for privacy. Status, Cancel and Copy still work.
- Pick **Compact** or **Multilingual** under **Speech model** in the menu
  or in **Settings → Dictation**. Both recognize the language as you speak.
  Click the language count in the menu to see the eight languages they
  share and the 17 additional languages in Multilingual.
- In **Settings → Dictation**, choose **Fn** or **⌥Space**, or record
  your own shortcut.
- Check **Hold the keyboard shortcut while speaking** if you prefer to release
  the keys to submit. A middle or extra mouse button can also be held to talk.
- **Compact (250M)** supports Dutch, English, French, German, Italian,
  Polish, Portuguese and Spanish. **Multilingual (0.6B)** covers 25
  languages. Both use QVAC TranscribePsy2. An upgrade keeps the model
  you chose and clears the old language override. Only the selected speech
  model is loaded. When you switch models, an orange ring appears in the
  top-right corner until the model loads. A checkmark confirms the switch.
  You can close the notice or copy your last result while the model loads.
  The first load can take tens of seconds while macOS optimizes the model.
  You can speak as soon as the orange microphone appears.
- If the selected microphone cannot open, Zeg tries the macOS default.
  Recordings are limited to ten minutes.

### The Globe key

On a new Mac setup, Zeg selects Fn if the key opens Emoji & Symbols or
has no standalone action. While Fn is assigned and Zeg is running, Zeg
temporarily sets the emoji action to **Do Nothing**. Changing shortcuts or
quitting restores it. Control–Command–Space still opens the emoji picker.
After a crash, reopen Zeg to recover the previous setting.

If Fn switches input sources, starts Apple Dictation, or macOS lacks the
required controls, setup uses Option–Space and tries Control–Option–Space
if needed. Some external keyboards handle Fn entirely in hardware. Choose
another shortcut if your Mac never receives that key.

### English cleanup

Cleanup and the spoken **list** and **email** commands work only in
English. With either speech model, Zeg checks the final transcript on
your Mac. When it detects French, another non-English language or an
uncertain result, Zeg keeps the original transcription. Short phrases
and mixed languages can be harder to identify.

Use **Cleanup (English only)** in the Z menu or **Settings → Cleanup**
to turn all three off or on. Turning cleanup off keeps even an opening
“list” or “email” in the text. Your individual command preferences stay
saved for when you switch cleanup back on.

After the setup disclosure, English cleanup is on by default in the
`semi-formal` style. Change the style or manage each command in
**Settings → Cleanup**. Local rules remove obvious hesitations, repeated
starts and abandoned phrases. **S1-mini by Superwhisper** handles punctuation
and phrasing. For example, “Uhm, I think we should, er, ah,
you know, switch back to Friday” becomes “I think we should switch back to
Friday.”

If you say “change um to uh,” both words belong in the transcription.
Zeg checks that cleanup preserves fillers you name and words you quote.
It can remove pauses around an example without asking the model to
rewrite the example itself.

Long passages get paragraph breaks at sentence and topic changes. When the
text is too long to generate within the two-second cleanup budget, Zeg uses
the fast local edits alone. If the model is unavailable, times out or returns
an invalid result, Zeg keeps the original wording. Review important text
before sending it.

A session-leading `list` asks for a list. A session-leading `email` asks for
a greeting, body and sign-off. Both commands have their own switches.
Recognized commands are removed even if formatting fails. Later mentions
stay in the text.

## Updating an installed copy

Quit the old process and replace the app in Applications. If the update
needs Accessibility access, choose **Open Accessibility** in Zeg.
In **System Settings → Privacy & Security → Accessibility**, select the
old Zeg entry and press **− first**. Turning it off leaves the stale entry
in place. Then press **+**, choose the current **Zeg.app** in Applications,
and switch it on. Return to Zeg to confirm access. The update screen
also shows **Microphone**. Choose **Allow Microphone** if prompted, or
**Open Microphone Settings** if access was denied. If necessary, quit
and reopen Zeg.

## Where the data goes

Zeg has no account, cloud transcription, telemetry, runtime downloads or
automatic updater. Audio and transcripts stay in memory while needed.
There’s no saved dictation history. The destination app can store or share
inserted text. Manual Copy uses the system clipboard. Automatic clipboard
fallback is a separate option and is off by default. Zeg never simulates
Return to insert multiple lines.

Read about [privacy](PRIVACY.md), the [threat model](THREAT_MODEL.md),
[model provenance](MODEL_PROVENANCE.md) and [reporting a security issue](../SECURITY.md).
