# The store entries

Texts are in `fastlane/metadata/android/` (Google Play, F-Droid) and
`fastlane/metadata/ios/` (App Store), one folder per language, one file per
field. `test/store/store_texts_test.dart` checks lengths and rules. Change a
feature in the app, then change it here.

| | Google Play | App Store |
| --- | --- | --- |
| Name | Labelfink: Label Maker, and the same in each language | the same |
| Category | Tools | Utilities, second: Productivity |
| Price | Free, no purchases, no ads | the same |
| Support | <https://github.com/bostrot/labelfink/issues> | the same |
| Privacy | <https://github.com/bostrot/labelfink/blob/main/PRIVACY.md> | the same |
| Default language | English (US) | English (US) |

NELKO and P21 are names of somebody else. They stand only in the running text,
as "works with", next to "not affiliated". Never in the name, subtitle,
keywords, icon or captions.

The App Store texts do not mention Android; Apple refuses that.

## What the app really does

Every answer below rests on these facts. When one changes, change the answers.

| Fact | Where to see it |
| --- | --- |
| No internet permission on Android | `AndroidManifest.xml`; `tool/permissions.dart` fails a release that asks for more than `PRIVACY.md` lists |
| No server, no analytics, no crash reports, no ads, no purchases | `pubspec.yaml` has no such package; nothing in `lib/` opens a web connection |
| Bluetooth only finds the printer and prints | `lib/printer/`; `BLUETOOTH_SCAN` is marked `neverForLocation` |
| Labels, pictures, settings and the printer's address stay on the phone | `lib/core/storage/`; `allowBackup="false"` |
| Pictures come from the system's picker or camera app | `lib/features/editor/tools/image/picture_source.dart` |
| Labels leave the app only when the user prints, shares or saves them | `lib/features/saved/label_files.dart` |
| No encryption of its own, none in use | nothing in `lib/` encrypts; the package `crypto` only makes checksums |

## Google Play, "App content"

| Question | Answer | Why |
| --- | --- | --- |
| Privacy policy | the address above | |
| App access | All parts work without sign-in. Add the reviewer note below | There is no account |
| Ads | No | |
| Content rating | Category "Utility, productivity, communication or other"; No to everything | The app shows only what the user types. No chat, no content of others, no web, no purchases, no location |
| Target age | 13 and over | Motifs for children are for parents and teachers; the app is not made for children |
| Data safety: collects or shares user data? | **No** | Data that stays on the phone does not count as collected. Printing and sharing are started by the user |
| Data safety: encrypted in transit, can be deleted? | Not asked after "No" | |
| Government, finance, health, news app | No to each | Medicine labels are plain text, no medical function |
| Foreground service, type connected device | Yes: "Continuous Data Transfer to an External Device". Needs a text and a video | A job with several labels goes on out of sight, `PrintJobService.kt` |
| Advertising ID | No | The permission is not there |

## App Store Connect

| Question | Answer | Why |
| --- | --- | --- |
| App privacy | **Data not collected** | As above; `ios/Runner/PrivacyInfo.xcprivacy` says the same |
| Tracking | No | |
| Age rating | None or No to everything, so the lowest rating | As above. No web access, no messages between users |
| Export compliance | Uses no non-exempt encryption: `ITSAppUsesNonExemptEncryption` is `false` in `Info.plist` | No network, no encryption. Then no question comes up at an upload |
| Content rights | Contains third-party content, and we have the rights | Motifs and fonts under free licences, `docs/credits.md` |
| License agreement | Apple's standard one | |
| Sign-in needed for the review | No | |

## Notes for the reviewers

For App Review (Notes) and Play (App access):

> Labelfink designs small labels and prints them on a NELKO P21, a Bluetooth
> label printer. There is no account and no sign-in, and the app works offline.
>
> No printer is needed to try the app, a practice printer is built in: on the
> first screen tap "Look around first", open "Settings" and tap "Practice
> printer". It answers like a real one and prints nothing; every screen that
> would print says "Nothing is printed, this is practice". "Disconnect" ends
> it. The same printer is offered as "Try without a printer" when a search
> finds none.
>
> Then type a word on the first tab: the preview shows the exact dots that
> would be printed, and "Print" runs the whole job. "New label" opens the
> editor with text, motifs, pictures, codes, frames and dates. "Templates" and
> "Motifs" have ready-made parts, "Saved" keeps labels and shares them as a
> picture.
>
> Bluetooth is used only to find the printer and print, never for location.
>
> Labelfink is an independent open source project and not affiliated with
> NELKO. The name is used only to say which printer it works with.
>
> A video of the app printing on a real printer: [address of the video]

Apple often asks for such a video when an app needs a device. One minute is
enough: phone and printer in one picture, type, print, label comes out.

### A practice printer

A release has no other printer to try, and reviewers as well as people whose
printer is still in the post need one. `lib/printer/practice_printer.dart`
passes one printer to `FakeTransport` and everything else to Bluetooth.

- Offered on the "No printer found" screen and in the Settings, nowhere else.
  A search never lists it.
- It needs no Bluetooth and no permission.
- Where a real print says "Printed", it says "Nothing is printed, this is
  practice". The label is kept but not marked as printed.
- The printer screen shows no battery, roll or printer settings.

The "No printer found" screen only appears when Bluetooth is on and allowed.
Without that, the Settings are the way in.

## Pictures

Real screens with invented labels, taken by a test, with a line of text on a
label above. `tool/pictures/captions.json` has the lines. No phone frame and no
store badge: Play does not want them.

```sh
sh tool/assets/setup.sh
tool/assets/.cache/venv/bin/python tool/pictures/interface_fonts.py
for language in en de es fr pt zh hi ar; do
  flutter test tool/pictures/store_test.dart \
    --dart-define=STORE_OUT=fastlane --dart-define=LANGUAGE=$language
done
```

| For | Size | Folder |
| --- | --- | --- |
| Play phone | 1080 × 1920 | `metadata/android/<language>/images/phoneScreenshots` |
| Play tablet, 7 and 10 inch | 1440 × 2560 | `metadata/android/<language>/images/tenInchScreenshots` |
| Play wide picture | 1024 × 500 | `metadata/android/<language>/images/featureGraphic.png` |
| iPhone 6.3 inch, required | 1206 × 2622 | `screenshots/<language>` |
| iPhone 6.9 inch, optional | 1320 × 2868 | `screenshots/<language>` |
| iPad 13 inch, required | 2064 × 2752 | `screenshots/<language>` |

The PNGs have no alpha channel; both stores refuse one. About 10 MB per
language, so they are not kept in the repository.
