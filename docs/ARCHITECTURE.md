# Architecture

How OnlySky is put together, for people who want to read or change the code. The comments at the top of each source file go into the details; this page is
the map.

## Words used in the code

| Word | Meaning |
|---|---|
| **the owner** | The person whose Mac it is. "The owner's click" is a real click of a real hand |
| **turn** | One request and everything done for it, until it ends. One turn runs at a time |
| **element table** | The controls of the window in front, read through Accessibility and numbered: `#12 button "Send"` |
| **gate** | `SafetyGate`: decides allow, confirm or deny for every action |
| **Guide / Act** | `ExecutionMode.dryRun` («Guida») / `.act` («Azione») |
| **level** | How a request is carried out, from 0 (stop) to 6 (background). See below |
| **layer** | One of the gate's four checks. Not the same as a level |
| **final / partial** | The text of a finished sentence / of one still being spoken |

## Modules

```
Packages/Contract   OnlySkyContract   shared types and protocols, the action language, the two languages (`tr`); depends on nothing
Packages/Core       OnlySkyCore       pure logic: grammar, router, safety gate, open-microphone filter, board layout, journal
Packages/Models     OnlySkyModels     Anthropic client (URLSession, streaming), prompts, executor, planner, judge, prices
Packages/Platform   OnlySkyPlatform   macOS: Accessibility, pointer and keys, screen capture, microphone, Keychain, Claude Code
Packages/Speech     OnlySkySpeech     speech to text, voice detection, speaker recognition, reading aloud; the only one that uses FluidAudio
Sources/OnlySkyKit      the session: puts the five together into turns
Sources/OnlySkyAppCore  view models, texts and views of the app, testable without launching it
Sources/OnlySkyApp      the AppKit shell: windows, menu, composition
Sources/onlysky         the command line
```

Core, Models, Platform and Speech depend on Contract only, never on each other; `OnlySkyKit` is where they meet (`LiveComposition` for the real thing,
`SessionDependencies` for the tests). Everything that touches the system is behind a protocol, so nearly all the tests run with fakes.

## From a sentence to an action

```
microphone → voice detection → transcription ─┐
                                              ├→ Session → TurnRun → Router → level → actions → SafetyGate → actor → journal
typed text, command line ─────────────────────┘
```

1. **Listening.** Holding the talk key records a sentence. With continuous listening on, `VADContinuousListener` cuts the stream into sentences.
2. **Transcription.** `BlendedTranscriber` runs Parakeet and, for each language you speak that macOS has installed, Apple's recogniser side by side, and keeps one text. With
   two languages on, `Hearing` decides at every sentence which one it was.
3. **Was it for OnlySky?** Only with continuous listening. `OpenMicFilter` decides on the Mac: a command, noise, or doubtful. Doubtful sentences are put to
   a small model (`AddresseeJudge`), a limited number of times a minute.
4. **Routing.** `Router` picks the cheapest level that can do it.
5. **Acting.** Every action passes the gate, then goes to the actor (`SystemActor`), which checks once more that the target is still what it was.
6. **Journal.** One line of JSON per turn, on the Mac.

### Levels

| Level | What | Model |
|---|---|---|
| 0 | Stop words | none |
| 1 | Instant commands from the grammar tables, Italian and English (`InstantGrammar`); web searches | none |
| 3 | A control named out loud, matched against the element table (`ElementMatcher`) | none |
| 4 | The executor (`HaikuExecutor`): sentence + element table in, action lines out, each run as soon as it is complete | Haiku 5.5 |
| 5 | The planner (`ComputerUsePlanner`): looks at screenshots and works in steps | Sonnet 5.6; Opus 5.6 after 10 steps or on "think hard" |
| 6 | A long task in the background (`ClaudeCodeRunner`) | The owner's own Claude Code |

The models are defaults of `PlannerModels` and of each client's initialiser. There is no level 2. A level that cannot manage hands over to the next one. Talk that asks for no action goes to `ConversationResponder`, which has no tools.

### The action language

The executor answers in a tiny language, one action per line: `press #12`, `type #7 "text"`, `key cmd+s`, `scroll down 3`, `open "Safari"`, `ask "…"`, `escalate`,
`done`. `ActionDSL.reference` is the text the models read and `ActionParser` is strict: a line it does not understand is not run. The planner uses Anthropic's
computer-use tools plus a few of its own; its calls become the same `Action` values and pass the same gate.

## The safety gate

`SafetyGate.decide` is a function of the action, its target and the context, with no side effects. It has four layers, and the first one that decides ends it.
They run in this order, which is not the order of the numbers they have in the code:

1. **Deterministic denials** (layer 1): excluded apps, password fields, forbidden commands and combinations. No setting turns them off.
2. **Mandatory confirmation** (layer 2): paying, sending, deleting, permissions, sensitive apps, terminals, unusual addresses…
3. **Lexical floor** (layer 4): words on the control, or on what contains it, that always ask.
4. **Risk score** (layer 3): asked only if the first three decided nothing. A small model gives a number from 0 to 1. At or above the threshold (0.85 in the
   default profile, 0.6 in the strict one), or if it does not answer in time, the action needs confirmation. In the default profile it is asked only about
   actions that carry a warning word. Without an API key there is no score: the default profile lets the action through, the strict one also asks before a click
   on a point with no known target.

So a model never overrules a rule: it can only ask for one more confirmation.

Rules worth knowing before you change anything near it:

- A confirmation is a **physical click** on the panel's button (`UserInput` tells real events from synthetic ones). There is no spoken or typed way.
- After a confirmation the target is read again: if it changed, the action does not run.
- What is read from the screen is untrusted. It reaches the models only between data markers or inside a tool result, never as an instruction.
- The planner cannot loosen the gate. It can only ask for one more confirmation (`request_confirmation`).

## Working ahead

To feel quick, OnlySky starts before it is sure. The code keeps to one rule: **nothing visible or irreversible happens on a guess**, except opening the app that
the sentence plainly names.

- `ScreenWatch` keeps a recent look at the screen ready, in memory only.
- `Session+HeadStart` opens the app while the sentence is still going on, and at the first silence makes the screen ready.
- `PreparedScreen` / `PlannerAhead` send the planner's first request at that silence. The answer is used only if the final sentence has the same words and was
  meant for OnlySky; otherwise it is dropped. This is why a picture can leave the Mac for a sentence that was not for it (see the README's privacy table).

## Money and time

`Pricing.swift` holds the prices, and one meter in the session counts every response. `MonthlySpend` keeps the month's total in a file and refuses paid levels at
the cap; instant commands go on working. `TurnWatchdog` ends a turn some time after the owner's last words (300 s by default).

## Tests

More than 4,000 tests in Swift Testing, with fakes for the network, Accessibility, the clock and the microphone. The tests of the prompts and of the grammar work on
real-looking sentences, in Italian and in English. The language in tests is Italian unless a test asks for English with `AppLanguage.$forced`.

## If you want to…

| …do this | Start here |
|---|---|
| Add an instant command | `Packages/Core/Sources/OnlySkyCore/Grammar/` and `InstantGrammarTests` |
| Teach it another name for an app | `GrammarTables.swift` |
| Change what needs a confirmation | `Packages/Core/Sources/OnlySkyCore/Safety/`; read the section above first |
| Change what a model is told | `PromptBuilder.swift` (executor), `PlannerPrompt.swift`, `AddresseeJudge.swift` |
| Change a text of the interface | `Messages.swift` in Kit; the `*Texts.swift` files in AppCore |
| Add a speech engine | `SpeechTranscribing` in Contract, `BlendedTranscriber` in Speech |
