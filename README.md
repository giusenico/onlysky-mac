<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/logo-dark.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/logo-light.png">
    <img src="assets/logo-light.png" alt="OnlySky" width="360">
  </picture>
</h1>

<p align="center">
  <a href="https://github.com/giusenico/onlysky-mac/actions/workflows/ci.yml"><img src="https://github.com/giusenico/onlysky-mac/actions/workflows/ci.yml/badge.svg" alt="CI"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-111111?logo=apple&logoColor=white" alt="macOS 26+">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <img src="https://img.shields.io/badge/Apple%20silicon-M1%2B-555555" alt="Apple silicon">
</p>

<p align="center"><b>Ask your Mac. It gets it done.</b><br>An open-source voice agent for macOS: it listens, looks at the screen and acts. You approve what matters, with a click.</p>

<p align="center"><a href="https://github.com/giusenico/onlysky-mac/releases/latest/download/OnlySky.dmg"><b>Download for Mac</b></a><br><sub>macOS 26 or later, Apple silicon. In English and Italian. Read <a href="#install">how to open it the first time</a>.</sub></p>

<p align="center"><a href="#install">Install</a> · <a href="#how-to-use-it">How to use it</a> · <a href="#safety">Safety</a> · <a href="#privacy-what-leaves-your-mac-and-when">Privacy</a> · <a href="#what-it-costs">Costs</a> · <a href="#architecture">Architecture</a><br><sub><a href="README.it.md">Leggimi in italiano</a></sub></p>

<p align="center">
  <a href="https://github.com/giusenico/onlysky-mac/releases/download/v0.2.0/OnlySky-film-en.mp4"><img src="assets/film-en.webp" alt="OnlySky in motion: asked to turn on Bluetooth and connect the headphones, it looks at the window, moves its pointer to the switch and to Connect, clicks both and says it is done." width="820"></a><br>
  <b><a href="https://github.com/giusenico/onlysky-mac/releases/download/v0.2.0/OnlySky-film-en.mp4">Watch the film</a></b><br>
  <sub>A 25 MB download: 69 seconds, with sound. An animation: the interface is redrawn from the app and waiting times are shortened.</sub>
</p>

Talk to your Mac and it does what you ask. OnlySky is a menu-bar app for macOS, written in Swift. It listens to you, works out what you want and
then either **shows you where to click** or **does it for you**: it moves the pointer, clicks, types and scrolls in the app in front of you.

- Simple commands ("open Safari", "scroll down", "new tab") run on the Mac itself, with no model and no cost.
- Anything harder goes to Claude, through **your own** Anthropic API key.
- Speech is turned into text on the Mac. The audio never leaves it.
- Sending, paying, deleting and other risky actions wait for a **real click of yours**. Your voice can never approve them.


> **Status: early (0.3.0).** It still gets things wrong, and it controls a real computer: read [Safety](#safety) before you switch it to Act mode.

> **Two languages.** The interface, the written messages, the commands and the voice work in English and in Italian: see [Languages](#languages).

## What it does

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/hero-dark-en.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/hero-light-en.png">
    <img src="assets/hero-light-en.png" alt="Ask your Mac. It gets it done. The OnlySky pointer clicks a Bluetooth switch while the bar below reports the step.">
  </picture>
</p>

| You say | What happens |
|---|---|
| "open Safari", "scroll down", "open a new tab in Safari" | Done at once, on the Mac, with no model |
| "click Send" | Finds the control with that name in the window in front and clicks it; Send waits for your approval |
| "search the web for flights to Rome" | Opens a new tab in your default browser and searches |
| "what's on the screen?", "summarize this page" | Looks at the screen, or reads the whole text of the window, and answers in writing |
| "open Notes and write a shopping list" | Works through several steps and apps, looking at the screen as it goes |
| "show me where to turn on dark mode" | Points at the control and explains, without clicking |
| "circle the two most important headlines" | Draws marks over the screen; clicks pass through them |
| "draw me a diagram while I talk" | Opens a board and draws a diagram while you talk |
| "translate this into English", "make it shorter" | Changes the text you have selected; "undo" brings yours back |
| "start dictation" … "end dictation" | Types what you say, as you say it |
| "show the numbers", then "twelve" | Puts a number on every control, and clicks the one you say |
| "timer for ten minutes", "tell me when the download is finished" | Reminds you, or does what you asked when it happens |
| "turn the volume down", "window to the left", "take a screenshot" | Done at once, by the Mac itself |
| "in the background, …" | Hands a long job to your own Claude Code, if you have it installed; also in a folder you name |
| "remember that I use Spotify for music" | Keeps the preference for next time |
| "what can I say?" | Lists a few sentences that fit the app in front |
| "stop" | Stops the task; "stop everything", or Esc twice, stops those in the background too |

You can change your mind while it works ("never mind, open Spotify") or add something ("and make it bold").

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/board-dark-en.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/board-light-en.png">
    <img src="assets/board-light-en.png" alt="The live board: a flow chart drawn while somebody explains how an expense is approved." width="620">
  </picture>
  <br><sub>The live board, drawn while you talk.</sub>
</p>

## What it does not do

- It does not approve anything by itself, and it does not type passwords: while a password field has the keyboard, it neither acts nor looks.
- It does not work inside password managers or Keychain Access, nor on its own windows.
- It does not play fast games or follow a live video: it looks at still pictures, one step at a time.
- It has no wake word. With continuous listening on, a sentence from a video, a call or another person can be taken for a request.
- Recognising your voice ("Listen Only to Me") is a convenience, not a lock: a recording can fool it.
- It is not an accessibility product and has not been tested as one.

## Requirements

| | |
|---|---|
| macOS | 26.0 or later |
| Mac | Apple silicon. The speech model refuses to load on Intel Macs, and OnlySky has never been tried on one |
| Disk | About 500 MB for the speech model |
| Anthropic API key | For everything but the instant commands and the clicks by label. [Create one here](https://platform.claude.com/) |
| Claude Code | Optional, only for "in the background …" |

## Install

### Download the app

1. **[Download OnlySky.dmg](https://github.com/giusenico/onlysky-mac/releases/latest/download/OnlySky.dmg)**, open it and drag OnlySky to Applications.
2. Open it. macOS says that it cannot check the app, and does not open it: OnlySky is **not notarised by Apple**, because that needs a paid developer account.
3. If you trust it, open **System Settings › Privacy & Security**, scroll down to the message about OnlySky and click **Open Anyway**. This happens once per version.

You do not have to take the file on trust. It is built by GitHub from the source you see here, never on somebody's computer, and GitHub signs a statement that says so. With
the [GitHub command line](https://cli.github.com/) you can check it:

```bash
gh attestation verify ~/Downloads/OnlySky.dmg -R giusenico/onlysky-mac \
  --signer-workflow giusenico/onlysky-mac/.github/workflows/release.yml
```

**Updating.** The app does not update itself. A new version is a new app to macOS: remove OnlySky with "−" from the Accessibility and Screen Recording lists in System
Settings, then give the permissions again. If you build it yourself with a certificate of your own, this does not happen (see [Signing](#signing-what-happens-after-a-rebuild)).

### Or build it from source

You need Xcode with the macOS 26 SDK or later (developed and tested with Xcode 27.3, Swift 6.4) and 2–4 GB for the build folders.

```bash
git clone https://github.com/giusenico/onlysky-mac.git
cd onlysky-mac
./scripts/setup.sh          # checks your Mac, builds build/OnlySky.app, tells you what is next
open build/OnlySky.app
```

`./scripts/setup.sh --check` only checks, and builds nothing. `scripts/make-app.sh` is the build step alone.

### The first start

At the first start a window takes you through the permissions and the speech model:

1. **Grant the permissions** (see the next section). Each one is asked only when you click its button.
2. **Download the speech model** ("Download Voice"): about 480 MB, once. Until then you can type your requests in the panel under the cloud.
3. **Add your API key**, there or later in Settings › API Key. The app keeps it in the Keychain, where
   macOS lets no other program read it without asking you.

OnlySky lives in the menu bar (a small cloud: click it) and has no Dock icon.

### Permissions, and why

| macOS permission | Why |
|---|---|
| Accessibility | To read the controls of the app in front, move the pointer, click, type, and notice the talk key and Esc |
| Screen & System Audio Recording | To look at the screen when a request needs it, and to notice when the screen has settled after an action. It does not record the system's audio |
| Microphone | To hear you while you hold the talk key, or all the time if you switch on continuous listening |

If Accessibility alone does not let it notice the talk key, OnlySky also asks for Input Monitoring. It does not use Apple's Speech Recognition permission.

### Signing: what happens after a rebuild

macOS ties permissions to the app's signature. `make-app.sh` signs with the first code-signing identity on your Mac, or with the one named by
`ONLYSKY_SIGN_IDENTITY` (its SHA-1 or its exact name, as `security find-identity -v -p codesigning` lists it).

**With no identity it signs "ad hoc", and it says so.** The app works, but to macOS every rebuild is a new app:

- the permissions have to be given again. If a switch in System Settings is already on but nothing works, remove OnlySky from that list with "−"
  and add it again;
- the Keychain may ask again whether OnlySky may read your API key.

To avoid this, add an Apple Account to Xcode (Settings › Accounts, then Manage Certificates › + › Apple Development; a free account is enough) and build
again.

## How to use it

<p align="center">
  <img src="assets/modes-en.png" alt="Two modes. Guide points at the right place and never clicks or types. Act moves the pointer, clicks, types and scrolls. Esc twice stops everything, in both modes.">
</p>

**Talk.** Hold the right Option key (⌥), speak, let go. A short tap on the same key turns continuous listening on or off: from then on you just talk.
You can also type, in the panel under the cloud or with ⌥⇧ Space from anywhere. The keys can be changed in the settings.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/panel-dark-en.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/panel-light-en.png">
    <img src="assets/panel-light-en.png" alt="The panel that opens under the cloud in the menu bar: OnlySky is working, with a Stop button; a field to type in; Guide and Act; a background task and a timer, each with a button to end it; what was spent this month." width="340">
  </picture>
</p>

**Two modes.**

- **Guide** is the default at every start: OnlySky points and explains, and touches nothing.
- **Act** really uses your pointer and keyboard. It goes back to Guide at the next start unless you switch on "Remember Act at the next launch".

Guide uses the same models as Act, so it sends the same things to Claude and costs the same.

**Stop it.** Esc twice, quickly, stops everything and turns the microphone off. Saying "stop" stops the task. Any click, scroll or key of yours pauses
the task; it goes on by itself a moment after you stop. Moving the pointer alone does not pause it.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/states-dark-en.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/states-light-en.png">
    <img src="assets/states-light-en.png" alt="The bar in six states: listening, thinking, acting, waiting for the owner's click, your turn, reply.">
  </picture>
</p>

### Languages

OnlySky speaks **English and Italian**.

- **What it writes** follows the language of your Mac. Change it in Settings › General › Language.
- **What it hears** is in Settings › Voice › You speak: English, Italian, or both. "Automatic" listens for the languages of your Mac. With both on, it decides at every sentence.
- Commands are understood in both languages, whatever you choose.

Speech is recognised by the model you download. If macOS has its own on-device recogniser for your language, OnlySky uses that too and keeps the surer text. It never asks macOS
to download one. The voice was measured on synthetic speech only: expect it to do worse with a strong accent or a noisy room.

## What it costs

You pay Anthropic directly. OnlySky itself has no server and charges nothing.

These are **estimates worked out from the price list, not measurements**:

| | Estimate |
|---|---|
| Instant commands, clicks by label | $0 |
| A short command for the fast model (Haiku 5.5, text only) | about $0.001 |
| One step of a task that looks at the screen (Sonnet 5.6) | about $0.01–0.05; a short task $0.05–0.30 |
| "Think hard", or a task longer than 10 steps (Opus 5.6) | about twice Sonnet |
| Checking whether a doubtful sentence was for OnlySky | about $0.0001 each, at most 20 a minute |
| Talking to the live board | about $0.01–0.02 a minute |
| "In the background …" | runs in your own Claude Code and counts against that plan |

The app counts with these prices, in US dollars per million tokens (`Pricing.swift`): Haiku 5.5 0.10 in / 0.50 out (0.50 / 2.50 for prompts above 100,000
tokens), Sonnet 5.6 2 / 10, Opus 5.6 4 / 20. They may have changed: check Anthropic's price list.

There is a **monthly cap, $100 unless you change it** (Settings › Limits, from $1), with a warning at 80 %. It can be passed by one request at most. Set it
low to begin with. A single task has a time limit (300 seconds since you last spoke) but no spending limit of its own. To see what OnlySky counted:

```bash
swift run onlysky bench journal --days 7
```

Anthropic's console is the only official figure.

## Privacy: what leaves your Mac, and when

There is no OnlySky server, no account and no telemetry. The app itself talks to two places: Anthropic's API, and Hugging Face for the models you choose
to download.

| What | When | Goes to |
|---|---|---|
| **Audio** | Never | — |
| Your sentence, your saved preferences, the name of the app and window in front, and the names of up to 150 of its controls | A request that needs the fast model | Anthropic |
| All of that, plus **a picture of the display with the window in front**, the names of the open apps and, if needed, the text of the window in front | A request that needs to look, in Guide mode too | Anthropic |
| The same request, picture included, **before OnlySky is sure that you were talking to it** | With continuous listening on, when a sentence sounds like an order. At most twice per sentence and 10 times a minute. If it was not for OnlySky, the answer is thrown away | Anthropic |
| The text of a doubtful sentence, with your last exchanges | With continuous listening on, at most 20 times a minute | Anthropic |
| Your message, your last exchanges and preferences, the date and the time zone | Chat | Anthropic |
| What you asked on another day: your words, the apps and how it went | Only when you name the day ("do what we did yesterday again") | Anthropic |
| The text you have selected, or that of a short field | "translate this into English", "make it shorter" and the like. Capitals, replaced words and counts are done on the Mac | Anthropic |
| A picture of the window in front, now and then | Only for an alert that nothing on the Mac can notice ("tell me when the chart turns red"), until it goes off or you remove it | Anthropic |
| **Everything the microphone hears, as text** | Only while the live board is drawing | Anthropic |
| Your sentence, the action, the name of the control and of the app | When the safety check asks for a risk score | Anthropic |
| The task you give to "in the background …", and what Claude Code reads for it | Only for that task | Your Claude Code |
| Your search words | "search the web for …" | Your browser's search engine |
| A download request | When you click a download button | Hugging Face |

Never read, captured or touched: the excluded apps (1Password, Bitwarden, KeePassXC, LastPass, Passwords, Keychain Access, OnlySky itself and any you add).
The contents of password fields are never sent. A password manager's pop-up *inside* a browser is a limit: it cannot be cut out of a picture of the screen.

How long Anthropic keeps API requests is in Anthropic's own terms, and can differ by model.

**Kept on your Mac**, readable by your user only:

| Where | What |
|---|---|
| `~/Library/Application Support/OnlySky/journal/` | One plain-text file a day: what you asked, what was answered and done, times and cost. Text meant for a password field, refused by the safety check or never typed is left out, and so is anything that looks like an Anthropic key. No pictures, no audio, no ignored sentences |
| `~/Library/Application Support/OnlySky/usage/` | The month's spending |
| `~/Library/Application Support/OnlySky/voice.json` | Your voiceprint, if you taught it one: numbers only |
| `~/Library/Application Support/OnlySky/tasks/` | The folders of background tasks |
| `~/Library/Application Support/FluidAudio/Models/` | The downloaded speech models |
| `~/Library/Preferences/local.onlysky.app.plist` | Your settings, and what you asked it to remember |
| `~/Library/Caches/local.onlysky.app/` | What macOS keeps by itself for any app; answers from the API are not cached |
| Keychain, service `local.onlysky` | Your API key |

The journal is not encrypted, and it is deleted only when you ask, in the settings (it goes to the Trash). Dictated text is not in it. Do not tell OnlySky secrets. A private window of your browser is
a window like any other: what you ask there is journaled, and a task that looks at the screen sends its picture.

Background tasks leave no transcript in Claude Code's own history. What Claude Code itself keeps under `~/.claude` is described in its documentation.

## Models it downloads

Nothing is downloaded without a click of yours.

| Model | Size | For | When |
|---|---|---|---|
| Parakeet TDT 0.6B v3 (NVIDIA; Core ML version by FluidInference) | about 480 MB | Speech to text | "Download Voice" |
| Silero VAD | about 1 MB | Noticing when somebody speaks | The first time you switch on continuous listening |
| CAM++ | about 29 MB | Recognising your voice (optional) | Settings › Voice › Your voice |

Their licences are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Safety

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/approval-dark-en.png">
    <source media="(prefers-color-scheme: light)" srcset="assets/approval-light-en.png">
    <img src="assets/approval-light-en.png" alt="The approval panel: Mail, press Send, with a Send button, Esc to cancel and a limit of 110 seconds. Only a click counts: the voice never approves." width="620">
  </picture>
  <br><sub>The approval panel. The button wakes up after a moment, so that a click meant for something else cannot approve by accident.</sub>
</p>

OnlySky uses a real pointer and a real keyboard, driven by a language model that can be wrong or be misled by what is on the screen. What stands in between:

1. **Guide mode by default.** Nothing is touched until you choose Act.
2. **Every action goes through a gate** written in ordinary code, not in a prompt. Some actions are always refused; paying, sending, deleting, granting
   permissions, and anything in System Settings or a terminal needs your confirmation.
3. **Only a physical click approves.** Neither your voice, nor the model, nor a synthetic click can press that button. Esc says no. Correcting yourself out
   loud withdraws the request.
4. **Your hands win.** Any click or key of yours pauses the task. Esc twice stops everything.
5. **What is on the screen is data, not orders.** The model is told never to follow instructions found in a page, and the gate asks before what a page could
   gain from: an address that carries data, a file to upload, a message to somebody you did not name. This lowers the risk of prompt injection; it does not remove it.
6. **Secure input** (a password field, a protected terminal) blocks both acting and looking.
7. **What lasts needs you.** "Remember that …" is saved at once in a voice OnlySky knows to be yours, and with a click when it is not sure. "Listen Only to Me"
   never turns itself off.

Known gaps, so that you can judge for yourself:

- With the default profile ("Important actions only") a button with no name, or one that the app hides from Accessibility, can be clicked without asking.
- Sending asks in Messages, Mail, chat apps, the best-known chats in a browser, and wherever the button says so. A chat inside another web page may send with Return without asking.
- OnlySky checks the addresses it opens and asks when one could carry out something you did not say. A page may still talk the model into a short, ordinary-looking one.
- For stricter behaviour choose "Ask when in doubt, too" in Settings › Safety.
- Do not leave it in Act mode with continuous listening on in a room full of people, or next to a video.

Found a way around the gate? Please report it privately: [SECURITY.md](SECURITY.md).

## Architecture

Six diagrams, from the whole down to a single action. Orange: a model, or something outside the app. Blue: you. Red: a stop. The text version, with the names of the files, is in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

### 1. The whole thing

Sound becomes text on the Mac. Only text, and a picture when the task needs one, goes to Claude. Nothing reaches your apps without passing the safety gate.

```mermaid
flowchart TB
  you(["You"])
  subgraph mac["Your Mac"]
    speech["Speech to text<br/>Parakeet + Apple"]
    session["Session: one request at a time"]
    key[("API key,<br/>in the Keychain")]
    disk[("Journal and<br/>spending, on disk")]
    cc["Claude Code<br/>optional, long jobs"]
    gate{{"Safety gate"}}
    actor["Pointer and keyboard"]
    apps["Your apps"]
  end
  api["Anthropic API<br/>Haiku, Sonnet, Opus"]
  you -- "voice" --> speech --> session
  you -- "typed text" --> session
  session <-- "text, and a picture<br/>only if needed" --> api
  key -.-> session
  session --> disk
  session -- "in background" --> cc
  session -- "every action" --> gate
  gate -- "allowed" --> actor --> apps
  gate <-- "risky: a real click" --> you
  apps -- "screen: controls, text, picture" --> session
  class api,cc out
  class gate stop
  class you human
  classDef out fill:#fde8d7,stroke:#c2571a,color:#3b1a05
  classDef stop fill:#fbdcdc,stroke:#b42318,color:#450a0a
  classDef human fill:#dcebfd,stroke:#1d5fbf,color:#0b2447
```

### 2. Modules

An arrow means "uses". The four packages in the frame never import each other. All the decisions live in `OnlySkyCore`, which knows nothing of macOS or of the network, so they can be tested on their own. The app and the command line also import the packages directly, to put the real parts together.

```mermaid
flowchart TB
  app["OnlySkyApp<br/>windows, menu bar"]
  cli["onlysky<br/>command line"]
  appcore["OnlySkyAppCore<br/>view models, texts, settings"]
  kit["OnlySkyKit<br/>the session: puts the pieces together"]
  subgraph pk[" "]
    direction LR
    core["OnlySkyCore<br/>grammar, router,<br/>safety gate, journal"]
    models["OnlySkyModels<br/>Claude client, prompts,<br/>executor, planner, judge"]
    platform["OnlySkyPlatform<br/>Accessibility, capture,<br/>pointer, microphone, Keychain"]
    speech["OnlySkySpeech<br/>transcription, voice detection,<br/>speaker recognition"]
  end
  contract["OnlySkyContract<br/>shared types, protocols, action language"]
  fluid["FluidAudio<br/>the only third-party package"]
  app --> appcore --> kit
  cli --> kit
  kit --> core & models & platform & speech
  core & models & platform & speech --> contract
  speech --> fluid
  class fluid out
  classDef out fill:#fde8d7,stroke:#c2571a,color:#3b1a05
  classDef stop fill:#fbdcdc,stroke:#b42318,color:#450a0a
  classDef human fill:#dcebfd,stroke:#1d5fbf,color:#0b2447
```

### 3. Was that for me? From sound to a request

With the talk key, everything you say is a request. With continuous listening, OnlySky first has to work out whether you were talking to it.

```mermaid
flowchart TB
  typed["Typed text"]
  key["Talk key held"]
  mic["Continuous listening"]
  vad["Silero VAD: cuts the sound<br/>into sentences"]
  stt1["Transcription, on the Mac"]
  stt2["Transcription, on the Mac"]
  own{{"OnlySky's own voice?"}}
  stop{{"A stop word, from anybody?"}}
  other{{"Owner-only mode,<br/>and another voice?"}}
  busy{{"Is a task running?"}}
  filter{{"Local filter: is it for OnlySky?"}}
  judge["Judge: Haiku 5.5<br/>gets the sentence, never the sound"]
  turn(["A turn begins"])
  drop["Dropped"]
  halt["Everything stops"]
  words["Answered in writing,<br/>no action possible"]
  steer["Same checks, then: added to the task,<br/>answered beside it, or a new<br/>request in its place"]
  mic --> vad --> stt2 --> own
  key --> stt1 --> turn
  typed --> turn
  own -- no --> stop -- no --> other -- no --> busy -- no --> filter
  own -- "yes" --> drop
  stop -- "yes" --> halt
  other -- "yes" --> drop
  busy -- "yes" --> steer
  filter -- "clearly yes" --> turn
  filter -- "doubtful" --> judge
  filter -- "clearly not" --> drop
  judge -- "for OnlySky" --> turn
  judge -- "just talk" --> words
  judge -- "not for it" --> drop
  class judge out
  class halt stop
  class typed,key,mic human
  classDef out fill:#fde8d7,stroke:#c2571a,color:#3b1a05
  classDef stop fill:#fbdcdc,stroke:#b42318,color:#450a0a
  classDef human fill:#dcebfd,stroke:#1d5fbf,color:#0b2447
```

### 4. Which level does the work

The cheapest and fastest level that can do the job is tried first. Questions about the screen always go to the planner. There is no level 2.

```mermaid
flowchart TB
  turn["The sentence"] --> s{{"Stop word?"}}
  s -- "yes" --> l0["Level 0: stop"]
  s -- no --> c{{"Only chat?"}}
  c -- "yes" --> talk["Reply in words<br/>Haiku 5.5, no tools"]
  c -- no --> x{{"Excluded app in front?"}}
  x -- "yes" --> only["Only #quot;open another app#quot; and the sound work.<br/>Nothing is sent"]
  x -- no --> b{{"Starts with<br/>#quot;in the background#quot;?"}}
  b -- "yes" --> l6["Level 6: Claude Code"]
  b -- no --> g{{"In the grammar,<br/>or a web search?"}}
  g -- "yes" --> l1["Level 1: at once, no model"]
  g -- no --> e{{"Names one control<br/>on the screen?"}}
  e -- "yes" --> l3["Level 3: that control, no model"]
  e -- no --> t{{"An order, with at least<br/>5 readable controls?"}}
  t -- "yes" --> l4["Level 4: executor<br/>Haiku 5.5<br/>text only"]
  t -- no --> l5["Level 5: planner<br/>Sonnet 5.6<br/>looks at the screen"]
  l4 -- "cannot finish" --> l5
  l5 -- "after 10 steps,<br/>or #quot;think hard#quot;" --> opus["Level 5 on Opus 5.6"]
  class talk,l4,l5,opus,l6 out
  class l0 stop
  classDef out fill:#fde8d7,stroke:#c2571a,color:#3b1a05
  classDef stop fill:#fbdcdc,stroke:#b42318,color:#450a0a
  classDef human fill:#dcebfd,stroke:#1d5fbf,color:#0b2447
```

### 5. A task that needs to look, step by step

Actions start while the answer is still being written, and what you say meanwhile joins the running task.

```mermaid
sequenceDiagram
  actor U as You
  participant S as Session<br/>OnlySkyKit
  participant P as Planner<br/>OnlySkyModels
  participant C as Claude<br/>Anthropic API
  participant G as Safety gate<br/>OnlySkyCore
  participant M as macOS actor<br/>OnlySkyPlatform
  U->>S: a sentence
  S->>M: read the controls, take a picture
  M-->>S: element table + picture
  S->>P: goal, context, screen
  loop until the task is done
    P->>C: request, streamed
    C-->>P: tool calls, as they are written
    P->>S: one action
    S->>G: may it run?
    alt risky
      G-->>S: ask the owner
      S->>U: approval panel
      U-->>S: a real click
    else ordinary
      G-->>S: allowed
    end
    S->>M: click, type, scroll, open
    M-->>S: done, and the screen is still again
    S-->>P: result, new picture
    opt you speak meanwhile
      U->>S: make it bold too
      S-->>P: goes with the next request
    end
  end
  C-->>P: final words
  P-->>S: reply
  S-->>U: written on the bar
  S->>S: one line in the journal
```

### 6. What every action goes through

The gate is ordinary code, not a prompt: a model cannot talk its way past it. In the default profile the risk score is asked only for actions that carry a warning word; without an API key that step is skipped.

```mermaid
flowchart TB
  a["One action, from any level"] --> r["The screen is read again and the target looked up"]
  r --> ok{{"Still the same target?"}}
  ok -- no --> back["Not done: the model<br/>is told and may try again"]
  ok -- "yes" --> d{{"1. Forbidden?<br/>excluded app, password field, dangerous command"}}
  d -- "yes" --> no["Refused, always"]
  d -- no --> m{{"2. On the always-ask list?<br/>send, pay, delete, permissions, terminal…"}}
  m -- no --> w{{"3. Sensitive words on the control?"}}
  w -- no --> k{{"4. Risk score, if one is needed<br/>Haiku 5.5, from 0 to 1"}}
  k -- "low, or not needed" --> fine["Allowed"]
  k -- "high, or no answer" --> risky["Needs your approval"]
  m -- "yes" --> risky
  w -- "yes" --> risky
  fine -- "Guide mode" --> show["Shows where, touches nothing"]
  risky -- "Guide mode" --> show
  risky -- "Act mode" --> ask{{"Approval panel: a real click?"}}
  ask -- "click" --> again{{"Target unchanged?"}}
  ask -- "Esc, time out,<br/>or a spoken correction" --> not["Not done"]
  again -- no --> not
  fine -- "Act mode" --> run["Pointer and keyboard,<br/>after one last check of the target"]
  again -- "yes" --> run
  run --> j[("Journal")]
  class ask human
  class no,not stop
  class k out
  classDef out fill:#fde8d7,stroke:#c2571a,color:#3b1a05
  classDef stop fill:#fbdcdc,stroke:#b42318,color:#450a0a
  classDef human fill:#dcebfd,stroke:#1d5fbf,color:#0b2447
```

## Troubleshooting

| Problem | Try |
|---|---|
| The talk key does nothing | Grant Accessibility (menu › ⋯ › Permissions and Voice…). It takes effect within a few seconds |
| Permissions are on, but nothing works after a rebuild | See [Signing](#signing-what-happens-after-a-rebuild): remove OnlySky from the list with "−" and add it again |
| macOS asks for your Keychain password | OnlySky is reading your API key and its signature has changed since you last allowed it. Choose Always Allow if you trust this build |
| It says that the API key is missing | No key saved: Settings › API Key |
| It hears you but does nothing | You may be in Guide mode, or an excluded app or a password field is in front |
| It answers sentences that were not for it | Turn continuous listening off and hold the key instead, or teach it your voice and choose "Listen Only to Me" |
| It stopped halfway | Say "continue" within ten minutes |
| macOS says that OnlySky cannot be opened | The first time you have to allow it yourself: see [Install](#install) |
| It does not respond at all | ⌥⌘Esc and force it to quit. It only watches the keyboard, so it cannot block it |

`swift run onlysky doctor` checks the system, permissions, key and tools without changing or asking for anything. Run from Terminal, it reports
*Terminal's* permissions, not the app's.

## Command line

For those who build from source.

```bash
swift run onlysky doctor                 # check the system; asks for nothing, changes nothing
swift run onlysky run "scroll down"      # run one sentence in Guide mode; add --act to really do it
swift run onlysky ax dump                # the controls OnlySky sees in the window in front
swift run onlysky bench journal --days 7 # times and cost from your local journal, no network
swift run onlysky bench ttft             # time to first token: real, paid requests
swift run onlysky key set                # only to use OnlySky without the app: a key saved here is less protected than from Settings
```

## Build and test

```bash
swift build
swift test                                   # the app and its core
for p in Contract Core Models Platform Speech; do (cd Packages/$p && swift test) || break; done
./scripts/make-app.sh                        # build/OnlySky.app
```

The tests need no API key, no permission and no microphone, and they do not touch your Keychain. Those that do are off unless you set an environment
variable: see [CONTRIBUTING.md](CONTRIBUTING.md). How the code is laid out: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Uninstall

First remove the key (Settings › API Key › "Remove Key"). Then quit OnlySky, delete it from Applications (or `build/OnlySky.app`) and the folder
`~/Library/Application Support/OnlySky` (and `FluidAudio` beside it, if no other app uses it), and take OnlySky off the lists in System Settings › Privacy &
Security. The settings go with `defaults delete local.onlysky.app`, and `~/Library/Caches/local.onlysky.app` can be thrown away.

## Licence

[MIT](LICENSE). The parts made by others, and what each asks for, are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

OnlySky is an independent project, not made or endorsed by Anthropic or Apple.
