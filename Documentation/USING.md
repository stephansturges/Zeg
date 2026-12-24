# Using Zeg

**Offline dictation for Apple silicon Macs.** *Zeg* is Dutch for “say”.

After [installation and setup](../README.md#install-zeg), put your cursor in a text field and tap **Fn** (the Globe key). Speak when
the orange microphone appears, then tap again. Zeg transcribes your speech
on your Mac and inserts the text where you’re typing. Updates keep your
current shortcut. Check the Z in the menu bar to see which key is active.

![Zeg showing microphone levels, a growing three-line preview, cleanup and Copy](../Brand/Dictation.gif)

## Use the mouse

Choose **Start Dictation** in the Z menu. In the top-left of the bubble,
hover over the orange microphone to reveal **Stop dictation**. Click it
to finish, even if you started from the keyboard or hid live words.
**×** cancels the recording without inserting anything. You can also drag
the words or the waveform to the right and release. A short drag springs
back. Start away from the buttons so you don’t press one by accident.

## See live words

Turn on **Show live words** in the Z menu. Both Compact and Multilingual
listen to up to eight seconds for each preview. Starting with 0.1.6, a
shorter encoder handles these updates as soon as it’s ready. You can speak
while it loads. When you stop, Zeg uses the full recording to finish the
note. No setting or extra model download is needed for the speedup.

## Resize the preview

Open the **Z** in the menu bar and drag **Preview size**. The orange
percentage runs from **80%** to **200%**. When Zeg is idle, a sample shows
how the words and controls will look. It disappears when you finish.
The sample uses a built-in sentence and leaves the microphone off.

Click the percentage to restore **100%**, the original size. The same
slider lives in **Settings → Dictation**. Zeg remembers your choice,
fits the bubble to the available screen space and keeps **Preview
cooldown** independent.

## Continue dictation

Pause mid-thought, stop as usual, then hover over the result. Click
**Continue dictation** just left of **Copy**. Wait for the orange mic,
speak and stop again. You can do this more than once. Pressing your
shortcut on a finished result starts a separate note.

<img src="../Site/assets/continue.png" width="367" alt="The Zeg result bubble with Continue dictation between the countdown and Copy.">

- **Ordinary dictation** keeps your earlier text and processes only the new speech.
- **Smart Mode** edits the combined original words every time you finish. You can correct an earlier sentence. Right-click **Copy** and choose **Copy original** to get all the unedited words after a successful rewrite.
- **Already inserted?** Zeg sends just the new text when the earlier wording is unchanged and the same field and cursor can be verified. Leave the cursor in place.
- **Copy full note** means the earlier words may still be in the field. Check the destination. Click **Copy** and replace the old passage yourself. This also covers a rewrite that changes earlier text. Zeg never selects or deletes the earlier passage for you.
- **Check the field** means Zeg could not verify the destination. If nothing arrived, focus the intended field before clicking Continue. If the first paste was uncertain or you copied an unsent result, use **Copy** for the complete note.

The button reopens the same mode, even if you changed the default.
If you turned off **Show live words**, turn it back on to continue a
Smart note. The countdown restarts when the new result arrives.
Closing the bubble forgets the note. Stopping without new speech brings
the previous result back.

## Smart Mode

[Try the spoken edits](SMART_MODE.md) · [Compare 35 recorded examples](https://stephansturges.github.io/Zeg/#edits) · [See the measured results](https://huggingface.co/datasets/MirilAI/Zeg-Smart-Mode-Eval)

Smart Mode rewrites the final transcript in its original language on
this Mac. It uses S1-mini by Superwhisper with a 20 MB Zeg adapter.
It takes longer than ordinary dictation, especially on long recordings.
The editor uses one instruction across the 25 Multilingual languages.
Compact still has eight speech recognition languages. Accuracy varies.
Check names, numbers, negation, deadlines and corrections before sending.
Zeg inserts the finished rewrite automatically, even if a warning appears.
It can mistake “keep that last sentence” for a request to drop it. If you
want a sentence to stay, say it once and continue. Hover over the result
and right-click **Copy** to recover the original.

Smart Mode does its own cleanup and can turn a ramble into a list or
email. It always starts with the original transcript. **Quick cleanup**
only affects ordinary dictation, so you can leave both switches on.

1. Enable **Show live words**. Double-tap **Fn** in toggle mode, or hover
   over the gray sparkles beside the orange × and click **Activate Smart Mode**.
   The orange **Smart Mode on** button stays visible while you record.
   Click it to return to ordinary dictation for this recording. Set
   **Smart Mode by default** in the Z menu or **Settings → Cleanup**.
2. Tap **Fn** once or click the orange microphone to finish. If you hold
   the shortcut to talk, release it. Zeg shows **Smart cleanup…** and inserts
   the finished rewrite in the original destination. Click **×** during
   cleanup to cancel. A partial draft is never inserted.
3. Hover to keep the result. Click **Copy** for the rewrite
   or right-click it and choose **Copy original** for the unedited words.
   If a rewrite fails, **Copy** gives you the original. If you changed
   fields, check the destination before pasting to avoid a duplicate.
4. The preview countdown pauses on hover. Moving away starts a three-second
   fade. Closing the bubble clears both copies.

Try “Remove everything I just said and start again. Make a list. One,
print the route. Two, call Leon.” Turn off **Show live words** to disable
Smart Mode as well.

## If you click away

Press Fn again to finish. The words stay still while Zeg cleans up the
text. **Copy** appears below them and copies the full
result, including paragraph breaks. If you see **Check paste**,
look at the destination first to avoid a duplicate.

The ring counts down five seconds, then the bubble fades over three
seconds. Hover at any point to bring it back to full brightness and keep
it open. Moving away starts a fresh three-second fade. Set **Preview
cooldown** in the Z menu or **Settings → Dictation** to slide from 1 to 10
seconds. Both controls change the same countdown, even with live words off.

Click **×** or drag the bubble to the right to cancel while recording
or processing. Once insertion has begun, either gesture dismisses the
bubble. Dismissing a result clears the copy kept by Zeg. It leaves text
already inserted or copied alone. If insertion fails, you can retry in the menu
while the bubble is open. Once it closes, Zeg forgets the result.

### Dictating in a browser

Click the editor before you start. In Brave, Chrome, Edge and other supported
Chromium browsers, Zeg remembers the window and field for that recording.
If you change tabs, move to a different field or leave the browser, Zeg
keeps the result in the bubble instead of typing somewhere else. For
**Check the field**, click where you want the text and retry from the Z
menu. For **Check paste**, check what's already there first.

Some sites treat a keyboard line break as Send. By default Zeg joins
paragraphs of ordinary prose in these browsers. Multiline lists, emails
and raw multiline text without a known format stay available to copy.
**Copy** keeps all the
formatting. To paste formatted text automatically, enable **Settings →
Privacy → Allow clipboard compatibility fallback**. Clipboard managers
and Universal Clipboard may see temporary text.

Smart Mode uses one automatic clipboard paste to preserve line breaks in
supported browsers, even with fallback off. Check whether a site treats
line breaks as Send before starting Smart Mode.

### Dictating in a terminal

For **ordinary dictation**, Zeg joins paragraphs of prose into one line
in recognized terminals. It never sends Return to submit that line.
**Copy** keeps paragraph breaks. If ordinary text contains
other line breaks that Zeg cannot safely join, copy it from the bubble.

**Smart Mode automatically pastes multiline text when you stop.**
Zeg checks the original terminal window and field, uses the clipboard once
and removes trailing line breaks. A shell can run earlier lines immediately.
Use ordinary dictation or dictate into a text editor if you need to inspect
the lines first.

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

### Mic Mode

In **Settings → Dictation**, click **Choose in macOS** next to **Mic Mode**.
For background noise, choose **Voice Isolation**. Choose **Standard** to
compare. If needed, open the picker while recording or use the microphone
menu in the macOS menu bar. Apple controls which choices are available.
Zeg shows the selected mode and the mode actually in use while recording.
Simply opening Settings does not start the microphone.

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

### Quick cleanup

Use **Quick cleanup when Smart Mode is off** in the Z menu or **Settings → Cleanup** for
ordinary dictation. It inserts the result directly. Turn it off to
insert the speech model’s own text. Smart Mode still rewrites and
inserts the finished text when you stop.

- **English** gets local repairs for hesitations and repeated starts.
  **S1-mini by Superwhisper** helps with phrasing and punctuation.
  Change **English writing style** in Settings. The default is semi-formal.
- **French, German and Dutch** get light edits for common pauses and
  some repeated starts. For example, “Pour samedi, euh, je vais préparer
  des tartes aux fruits” becomes “Pour samedi, je vais préparer des tartes
  aux fruits.” These edits run locally without the English model.
- **Longer dictations** can get paragraph breaks at sentence boundaries
  in other recognized languages. When Zeg detects mixed languages or is
  unsure, it leaves the words alone.

Ordinary dictation keeps “list” and “email” as spoken.
Use Smart Mode for a formatted list or email.

If you say “change um to uh,” both words belong in the transcription.
Zeg checks that cleanup preserves fillers you name and words you quote.
It can remove pauses around an example without asking the model to
rewrite the example itself.

When English text is too long to generate within the two-second cleanup budget, Zeg uses
the fast local edits alone. If the model is unavailable, times out or returns
an invalid result, Zeg keeps the original wording. Review important text
before sending it.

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
fallback is a separate option and is off by default. Multiline Smart Mode text in a terminal or supported browser uses the clipboard once when you stop. Zeg never presses
Return to insert multiple lines.

Read about [privacy](PRIVACY.md), the [threat model](THREAT_MODEL.md),
[model provenance](MODEL_PROVENANCE.md) and [reporting a security issue](../SECURITY.md).
