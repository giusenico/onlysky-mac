# Changelog

All notable changes, newest first. Versions follow [Semantic Versioning](https://semver.org/).

## 0.3.0

- **Alerts, timers and reminders.** "Tell me when the download is finished", "when I clap my hands, turn the page", "timer for ten minutes", "tomorrow at nine open Spotify". Sounds are told apart on the Mac. A timer rings until you are there; "snooze it for five minutes". The alerts that are set are in the menu, each removable with a click. An alert that acts goes through the same safety check as anything you ask.
- **Dictation.** "Start dictation" … "end dictation": what you say is typed as you say it, with punctuation, "new line" and "delete the last sentence". Never into a terminal or a password field, and a new line never sends.
- **Selected text.** "Translate this into English", "make it shorter", "all capitals", "read it to me". The new text takes the place of the old one, and "undo" brings yours back. Where something of yours could be lost (a link, a picture, a number or a code that came back different), it is shown instead.
- **Numbers.** "Show the numbers", then "twelve": every control can be clicked by voice, also those with no name.
- **"What can I say?"** lists a few sentences that fit the app in front.
- **More done by the Mac itself, at once:** windows and desktops, brightness, volume and music, screenshots, tabs by number, well-known sites, keys by name, a page that scrolls by itself, "again".
- **Everyday questions and the app in front:** "what time is it?", "how much battery is left?", "go back to the previous app", "find budget in this page".
- **Calls.** "Mute the microphone", "turn off the camera" press the button that is on screen, and only if its name says what state it is in: never the shortcut that toggles, which could open your microphone. The button that shows your screen to the others always waits for your click.
- **Background tasks:** three at a time, and in folders you name ("in the background, tidy up the downloads, but leave the Bank folder alone"). One click for each request, the Mac carries out the plan itself, and "undo" puts everything back.
- **Hands.** Drawing with the pointer, press and hold, held keys, drags from one app to another.
- **Several displays.** OnlySky works on the display where the window is.
- **Faster.** Unmistakable first steps start before you finish the sentence, the end of a sentence is seen sooner, and a sentence that is plainly not over is waited for.
- **It keeps listening** while it works, and answers short questions beside a task. A task outlives a minute without a connection.
- **Approvals.** 110 seconds instead of 30, a soft sound, a real Cancel button, and no more than one question for one thing.
- **A panel under the icon,** in place of the plain menu: what OnlySky is doing and one button for it, a field to type in, Guide and Act side by side, tasks and alerts with their time, the last reply, what you spent.
- **At rest it sleeps:** with the microphone on and nobody talking, about 17 wake-ups in ten minutes instead of 2,400.
- **The bar** can be twice as big, says when a task is paused, and reads on when an answer is too long for it.
- **Fixed, all in 0.2.1 too:** the microphone could stay open, or continuous listening go deaf, when the talk key was let go just as the recording began; listening could stop for good when the speech model was restarted; a click could land on another row of a list if something new arrived above it. The send panel could promise a second question that never came, or show only the beginning of a text, and did not show the text at all if the description merely contained the same words; "undo" could move to the Trash a file you had written in since a task made it.
- **"Stop" means the same everywhere:** first what is in front of you, then what is behind it, and it says so if something goes on.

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
