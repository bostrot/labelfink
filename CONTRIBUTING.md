# Contributing to Labelfink

Thanks for wanting to help. You need no printer: debug builds talk to a fake
one.

## Set up

```sh
git clone https://github.com/bostrot/labelfink.git
cd labelfink
flutter pub get
dart run tool/l10n.dart
flutter run
```

[AGENTS.md](AGENTS.md) has the checks to run before a commit, the folders and
the house rules. They are for people too. [docs/plan.md](docs/plan.md) says why
things are the way they are.

## What helps most

- **Printer reports.** Settings, "Test print and report", then open an issue.
  P22 owners: nobody has tried it yet.
- **Translations.** All but English and German were written by a machine. The
  texts are in `lib/l10n/parts/<topic>/<language>.arb`; the store texts are in
  `fastlane/metadata/`. Correct them in a pull request or in an issue.
- **Bug fixes** with a test that failed before.
- **Motifs and templates.** The licence has to allow it, see below.

For something large, open an issue first so we can agree on the shape.

## Pull requests

Small, with a sentence on what changes for the person using the app. Write the
test with the change.

- No permission beyond those in `PRIVACY.md`, no internet, no tracking, no ads.
- Pictures, fonts and code only with a licence that fits AGPL-3.0 **and** the
  app stores: MIT, BSD, Apache-2.0, OFL or your own work. Code of others under
  the GPL or AGPL cannot go in, because the App Store's terms do not allow it.
- No brand logos, no known characters, no textile care symbols (they are
  trademarks of GINETEX).
- Do not take the vendor's app apart for this project, and copy nothing from it.

## Licence

Labelfink is [AGPL-3.0-only](LICENSE) and also meant for the App Store and
Google Play. Opening a pull request means you agree to the short
[contributor licence agreement](CLA.md), which lets your code ship there too.
You keep your copyright.

Be kind: [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
