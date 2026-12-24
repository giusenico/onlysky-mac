# Security

OnlySky can click, type and look at the screen on the Mac it runs on, so security reports are taken seriously even when they look small.

## Reporting

Please **do not open a public issue**. Use GitHub's private form instead: [report a vulnerability](https://github.com/giusenico/onlysky-mac/security/advisories/new), also under the **Security** tab.

Tell us the version or commit, the macOS version, the mode (Guide or Act), the confirmation profile, and the steps. Do **not** attach your journal, your API key or
pictures of your screen: describe them, or remake them with invented data.

This is a small project run in spare time: there is no guaranteed response time and no bounty.

## What counts

- An action that should ask or be refused, and runs without a physical click of the user.
- Anything other than a physical click that can press the approval button.
- Text on a page, in a document or in a message that makes OnlySky do something the user did not ask for (prompt injection).
- An excluded app, or a password field, that is read, captured or sent.
- The API key, or anything the README says never leaves the Mac, ending up in a log, a file or a request.
- Esc twice not stopping it.

## Known limits, not vulnerabilities by themselves

They are in the README, under [Safety](README.md#safety): for example, unnamed buttons that do not ask in the default profile, and voices from a video taken for
requests while continuous listening is on. A new way to turn one of them into real harm is worth reporting.

## Supported versions

Only the latest version on the main branch.
