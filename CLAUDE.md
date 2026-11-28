# AutoSymlink — notes for AI agents

Read [CONTRIBUTING.md](CONTRIBUTING.md) first; its rules apply to agents too. The essentials:

- Everything in English (code, comments, commits, PRs). UI text only via `L("key")` with the key
  added to **every** `Resources/Localization/*.lproj/Localizable.strings`.
- Conventional Commits. Never push to `main` directly; open a PR from a `feat/…`/`fix/…` branch.
- Do not use `@State` (needs a SwiftUI macro plugin missing from the Command Line Tools); use an
  `ObservableObject` with `@StateObject`.
- Never run destructive tests against the real `~/Library`. Use `--self-test`.

Before finishing any change, run:

```bash
./build.sh
build/AutoSymlink.app/Contents/MacOS/AutoSymlink --self-test
Tools/check-localizations.sh
```
