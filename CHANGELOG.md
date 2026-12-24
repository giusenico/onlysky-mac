# Changelog

All notable changes, newest first. Versions follow [Semantic Versioning](https://semver.org/).

## 0.2.1

A review of the whole code for security holes. No known case of anybody using one.

- **Text on the screen.** Asks first: an address that could carry out something you did not say, a message sent from a chat in the browser, an address you did not name, a file handed to a page, "select all" followed by Delete, more terminals and code editors, risky buttons in other languages, with look-alike letters or with no name of their own beside a serious sentence.
- **Approvals.** The panel shows the text that will be sent when the description does not say it, and why the safety check would have stopped that click. One approval covers one plain click, the send or the file it speaks of, never a drag or another button, and nothing if the page or the warning in the window has changed since.
- **No more questions than before** about ordinary work: hundreds of everyday clicks, searches and keys are tested to ask nothing.
- **Voices.** "Remember that …" in a voice that is not surely yours waits for a click, one question at a time; "stop" or "never mind" closes it. "Listen Only to Me" stays on when the voice cannot be recognised, instead of letting everybody in. "Stop" is heard inside a longer stretch of speech too.
- **Background tasks** run without OnlySky's own permissions for the screen, the microphone and the control of the Mac. The task is no longer visible to other users of the Mac, and leaves no transcript.
- **Typing** stops if another app comes to the front. An app in Applications wins over one with the same name in Downloads.
- **Hostile or broken answers** from the network can no longer crash the app or fill the memory. The voice models are downloaded at a fixed version.
- **The journal** leaves out Anthropic keys and text that was never typed.
- **The build.** GitHub's steps are fixed to exact versions, and the part that runs the code can no longer write to the repository.

## 0.2.0

- **English.** The interface and everything OnlySky writes are in English and Italian: Settings › General › Language, or the language of the Mac.
- **English voice.** You choose what you speak: English, Italian, or both.
- **A download.** The app is built and packaged by GitHub from this source, with a signed statement of where it comes from.
- **Safety.** Labels whose words are apart now ask too: "Book 2 tickets", "Cancel Prime membership", "Move 3 items to Trash". So do pre-orders, bids, free trials and going live, in both languages.
- The tests no longer hang on a slow Mac.
- The built app no longer carries the word lists of a voice it does not use (GPL-3.0 and CC BY-SA), and carries the licences of what it contains.

## 0.1.0 — source only

First public version of the source.

- Voice and typed requests from the menu bar, in Italian and English; Italian interface.
- Guide mode, which points and explains, and Act mode, which moves the pointer, clicks and types.
- Instant commands and clicks by label with no model; an executor, a planner that looks at the screen, and background tasks through Claude Code.
- Push-to-talk and continuous listening, with a filter on the Mac for what is not meant for OnlySky. Optional voice recognition of the owner.
- Safety gate with confirmation by physical click, two confirmation profiles, excluded and sensitive apps, Esc twice to stop.
- Live board that draws while you talk, marks and checklists drawn over the screen, saved preferences.
- Monthly spending cap, local journal, `onlysky` command line.
