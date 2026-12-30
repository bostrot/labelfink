# Working on Labelfink

Read `docs/plan.md` (decisions) and `docs/protocol.md` (printer) first.

## Set up

```sh
flutter pub get
dart run tool/l10n.dart        # texts; again after every change in lib/l10n/parts
flutter run                    # debug builds use a fake printer
```

Motifs and fonts only: `sh tool/assets/setup.sh`, then the scripts it names.

## Before every commit

```sh
dart run tool/l10n.dart
dart format lib test tool
dart run tool/credits.dart --check
flutter analyze
flutter test -j 4
flutter test tool/brand        # only after changes to the icon
```

One `flutter test` per checkout at a time. Clean up with `flutter clean`.

## Where things are

| Folder | What |
| --- | --- |
| `lib/core/model` | Label, elements, label sizes. Units are printer dots, 8 per mm |
| `lib/core/render` | `LabelRenderer`: label in, black dots out. Used by every preview and by the printer |
| `lib/core/catalog` | Motifs and fonts from `assets/` |
| `lib/core/storage` | Saved labels, settings |
| `lib/printer` | Protocol, service, transports, `FakeTransport` |
| `lib/design` | Colours, theme, keys, label view, small parts |
| `lib/features/<name>` | One folder per screen or topic |
| `lib/app` | Routes, providers, app widget |
| `lib/l10n/parts/<name>` | Texts of one topic in eight languages |
| `tool` | Texts, credits, permissions, motif and font import, pictures |
| `tool/brand` | App icon and start screen, all made from `finch.svg` |

## House rules

- Import `package:material_ui/material_ui.dart`, never
  `package:flutter/material.dart`.
- Colours and distances from `lib/design`, no numbers of your own. Yellow is
  for the one main action of a screen.
- `start` and `end`, never `left` and `right`, except on the label itself.
- No text in code. Short, plain words.
- No internet permission, no permission beyond those in `PRIVACY.md`, no
  tracking.
- Never print twice by itself. Never send `INITIALPRINTER`.
- Tests use `test/support/harness.dart` and `FakeTransport`. Never connect to
  a real printer from a build machine.
- Pictures, fonts and code only with a licence that allows it, and listed in
  `docs/credits.md`. No brand logos.
- Commit messages: one plain line, ten words at most.
