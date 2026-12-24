# Contributing

Thank you for looking. OnlySky controls a real computer, so small, well-tested changes are worth more than big ones.

Bugs and ideas go in the [issues](https://github.com/giusenico/onlysky-mac/issues); for anything big, open one before you write the code. What you contribute is published under the project's
[MIT licence](LICENSE).

## Set up

```bash
./scripts/setup.sh --check     # is this Mac ready?
swift build
swift test
for p in Contract Core Models Platform Speech; do (cd Packages/$p && swift test) || break; done
```

You need macOS 26 or later, Apple silicon and Xcode. You do not need an API key to build or to run the tests.

Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) first: it explains the words the code uses ("the owner", "turn", "level", "gate").

## Tests that touch the real system

All off by default. Turn one on only on a Mac you are happy to test on.

| Variable | What it does |
|---|---|
| `ONLYSKY_PLATFORM_E2E=1` | Reads the real Accessibility tree and screen, and writes a test item in the Keychain. Posts no input |
| `ONLYSKY_SPEECH_E2E=1` | Uses the real speech models: the first run downloads several hundred MB |
| `ONLYSKY_SPEECH_E2E_AUDIBLE=1` | With the one above: also plays sound |
| `ONLYSKY_SPEAKER_MODEL`, `ONLYSKY_SPEAKER_CLIPS` | Folders for the speaker recogniser's tests |
| `ONLYSKY_UI_PREVIEWS=<folder>` | Writes pictures of every window to that folder: `ONLYSKY_UI_PREVIEWS=/tmp/ui swift test --filter UIPreview` |

`BoardLayoutTests` has a time limit and can fail on a busy Mac. Run it alone before you worry: `cd Packages/Core && swift test --filter BoardLayoutTests`.

## Rules of the house

- **A change of behaviour comes with a test** that fails without it.
- **Safety first.** A change to `Safety/`, to confirmations, to `UserInput`, or to what is sent to a model must say in the pull request what could go wrong and
  which test shows that it does not. Making something ask less often needs a better reason than convenience.
- **Privacy.** Nothing new leaves the Mac without a line in the README's privacy table (both languages) and in the app's own explanation.
- **Never put real data in tests, comments or issues**: no names, addresses, chats, screenshots or journals of real people. Use `example.com` and invented names.
- **No new dependencies** without an issue first.
- Comments say *why*, in plain English. Match the style around you; there is no formatter.
- Interface texts are Italian for now. If you do not write Italian, put the English text in the pull request and say so.

## Good places to start

1. **Make the speech language a setting.** `AppleTranscriber` is fixed to `it-IT` and `ParakeetTranscriber` to Italian and English. This is what most stands between
   OnlySky and people who do not speak Italian.
2. **An English interface.** The texts are plain Swift strings, mostly gathered in `Messages.swift`, `EscalationMessages.swift`, `PlannerMessages.swift` and the
   `*Texts.swift` files. The first step is to move them into a String Catalog without changing any of them.
3. **More apps in the tables**: names, browsers, chat and mail apps, password managers (`GrammarTables.swift`, `SafetyPolicy` in `SafetyGate.swift`).
4. **Grammar in English.** The Italian tables are much richer.

## Pull requests

One subject each. Say what changes for the person using it, how you tested it, and on which macOS version. Continuous integration builds and runs every suite.

By taking part you agree to the [code of conduct](CODE_OF_CONDUCT.md). Security problems go through [SECURITY.md](SECURITY.md), never through an issue.
