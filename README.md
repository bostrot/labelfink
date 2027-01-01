<p align="center"><img src="docs/images/icon.png" width="128" alt="" /></p>

<h1 align="center">Labelfink</h1>

<p align="center"><b>Type it. Print it. Stick it.</b></p>

<p align="center">
  A free app for the NELKO P21 label printer, for Android, iPhone and iPad.<br/>
  Works offline, without an account, without ads and without tracking.
</p>

---

> **Early days.** Labels came out of a real NELKO P21, sent from an Android phone
> and from an iPhone. Other printers and rolls are untested.
>
> Labelfink is an independent project, not made or endorsed by NELKO.

<p align="center">
  <img src="docs/images/home.webp" width="24%" alt="Type a word and print it">
  <img src="docs/images/editor.webp" width="24%" alt="The editor with a spice label">
  <img src="docs/images/motifs.webp" width="24%" alt="Searchable motifs">
  <img src="docs/images/templates.webp" width="24%" alt="Ready-made templates">
</p>

## What it does

- **Quick**: open, type, print. Three taps at most.
- **What you see is what you get**: the preview shows the exact dots.
- **Many labels in one go**: one line for each, with the same letter size on all
  of them if you like.
- **Design**: text, motifs, photos, QR codes and barcodes, frames, dates.
- **More than 1,300 motifs and 40 fonts**, found in your language.
- **67 templates** for the kitchen, cables, moving, the office, children, the
  garden and medicine.
- **Your labels**: search, favorites, sharing, and everything in one file as a
  backup.
- **Knows the printer**: battery, label size, open lid, no paper.
- **Speaks** English, German, Chinese, Hindi, Spanish, Arabic, French and
  Portuguese. The translations are machine-made; corrections are welcome.

## Privacy

Labels stay on your device. The app never goes online. It asks for Bluetooth, to
reach the printer. Android also asks whether it may show how far a long print
job is, an iPhone before you take a photo for a label.

## Printers

| Printer | State |
| --- | --- |
| NELKO P21 | Made for it, with 14 × 40 mm labels first |
| NELKO P22 | Should speak the same language; untested |

What is known about the printer is in [docs/protocol.md](docs/protocol.md).

## Build

You need Flutter 3.50.1 or later, and the Android SDK (Android 8 or later) or
Xcode (iPhone and iPad with iOS 15 or later).

```sh
flutter pub get
dart run tool/l10n.dart
flutter run
```

Debug builds talk to a fake printer. `flutter run --release` uses the real one.
More in [AGENTS.md](AGENTS.md), the plan
in [docs/plan.md](docs/plan.md).

## Help

Something does not work, or a motif is missing? Open an
[issue](https://github.com/bostrot/labelfink/issues). Corrections of the
translations and reports from other printers help most; see
[CONTRIBUTING.md](CONTRIBUTING.md). Security problems:
[SECURITY.md](SECURITY.md).

## Chat
Questions or ideas? Join the Matrix room for all bostrot projects: [#bostrot:matrix.aachen.dev](https://matrix.to/#/#bostrot:matrix.aachen.dev). Please report bugs as issues.

## Thanks

To everybody who worked out how the P21 talks and wrote it down; they are named
in [docs/protocol.md](docs/protocol.md). Motifs and fonts come from the projects
in [docs/credits.md](docs/credits.md).

## Licence

[AGPL-3.0-only](LICENSE). Motifs, fonts and packages keep their own licences.

Labelfink is an independent project. It works with the NELKO P21 and is not
affiliated with or endorsed by NELKO. NELKO is a name of its owner.
