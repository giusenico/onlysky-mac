**OnlySky listens, looks at the screen and acts on your Mac. You approve what matters, with a click.**

New in this version: alerts, timers and reminders, continuous dictation, work on the selected text, numbers on every control, up to three background tasks at once, many everyday commands done by the Mac itself, at once, and a new panel under the icon in the menu bar. It also fixes defects of 0.2.1, some of them in the panel that asks before a message is sent. Everybody should update.

### Install

1. Download `OnlySky.dmg` below, open it and drag OnlySky to Applications.
2. Open it. macOS does not let it start: the app is not notarised by Apple, which needs a paid developer account.
3. If you trust it: **System Settings › Privacy & Security**, scroll down, **Open Anyway**.

Needs macOS 26 or later, Apple silicon and, for all but the simple commands, your own [Anthropic API key](https://platform.claude.com/), billed by Anthropic.

It is an early version that moves a real pointer and a real keyboard. It starts in Guide mode, which touches nothing: read [Safety](https://github.com/giusenico/onlysky-mac#safety) before you choose Act.

### Check where it comes from

```bash
gh attestation verify ~/Downloads/OnlySky.dmg -R giusenico/onlysky-mac \
  --signer-workflow giusenico/onlysky-mac/.github/workflows/release.yml
```

[All changes](https://github.com/giusenico/onlysky-mac/blob/main/CHANGELOG.md) · [In italiano](https://github.com/giusenico/onlysky-mac/blob/main/README.it.md)
