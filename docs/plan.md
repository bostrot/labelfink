# Plan

What was decided and why. Change a decision here first, then in the code.

## Name

**Labelfink.** "Fink" is German for finch: small, quick, a bit loud. Easy to
say in all eight languages.

The texts say "Works with the NELKO P21. Not affiliated with NELKO." No logo,
picture, text or file of the vendor app is used.

| | Choice | Why |
| --- | --- | --- |
| Package id | `com.bostrot.labelfink` | Never changes, or phones see another app |
| Licence | AGPL-3.0-only | Whoever passes on a changed version shares its code too. MIT, Apache-2.0, OFL and AGPL parts fit in |
| Lowest iOS | 15.0, iPhone and iPad | The lowest that the packages for pictures and files allow |
| Lowest Android | 8.0 (API 26) | Has the system's device picker, so no location permission before Android 12 |
| Flutter | 3.50.1 (at least 3.47) | Material comes from the package `material_ui`; the copy in the SDK is deprecated |
| State | `flutter_riverpod` | Easy to test, no generated code |
| Navigation | `go_router` | One list of addresses in `lib/app/routes.dart` |
| Storage | One JSON file per label, pictures by content hash, settings in `shared_preferences` | A few hundred labels need no database. Files are easy to save, share and repair |

## Bluetooth

**BLE first**, with `universal_ble` (BSD-3-Clause, maintained). No pairing, no
PIN, some printers seem to have nothing else, and it works on iOS too.

**No classic Bluetooth.** BLE did everything on a real P21 on the first try,
some printers have only BLE, and none is known to have only classic.
`docs/protocol.md` has the reasons.

`flutter_blue_plus` is out: its licence asks companies for money, which does
not fit an open source app.

Permissions: Bluetooth, and on Android what a long job needs to go on out of
sight; `PRIVACY.md` has every one with its reason. Android 12 and later asks
once for "Nearby devices", with the promise not to use it for location. Before
that the system's own picker finds the printer. The release has no internet permission.

## iPhone and iPad

Same code, same screens. What differs is behind `onIos` in
`lib/printer/ios_device.dart` or in `ios/Runner`.

- iOS shows no Bluetooth address, only an id that this one device made up. On a
  new phone the printer has to be found again.
- iOS picks the packet size; the app reads it once the services are known and
  still sends at most 180 bytes.
- iOS asks for Bluetooth once, and only when the user looks for the printer.
  After a no, the app leads to the Settings.
- An app out of sight gets about 30 seconds. The app asks for them while it
  prints and stops after a whole label at 15. No background mode: Apple wants
  a better reason for it.
- Reasons are given for Bluetooth, camera, photos and saving to photos. iOS
  asks for the camera when it is used and for saving at "Save Image". Picking
  a photo asks nothing; the App Store wants the text because of the package.
- Android keeps labels out of its cloud backup. On iOS they are part of the
  backup the user set up, otherwise a new phone would start empty.

## From label to paper

```
LabelDocument ── LabelRenderer ── MonoBitmap ──┬── every preview on screen
 (elements in dots)                (1 bit)     └── P21Protocol.printJob
```

One renderer for everything. What you see are the dots that get printed.

- Elements are placed in printer dots (8 per mm). Nothing is scaled later.
- A dot turns black when 45 % of it is covered: thin strokes survive, holes in
  letters stay open.
- Bars and QR modules are whole dots wide.
- Photos are dithered (Atkinson or Floyd–Steinberg) with lighter mid tones,
  since heat makes dots grow.
- A 14 × 40 mm label is 320 × 96 dots. This is the default and the example
  everywhere.

## Quick path

Open the app, type, press Print: the home screen is a text field with a live
label. Design, copies and darkness are there when wanted, never in the way.
`test/app/quick_path_test.dart` counts the taps.

## Look

The screen is the backing paper; only labels are white. Colours come from a
goldfinch: wing yellow marks the one main action, face red means trouble, a
dark teal does the rest. Keys have a front edge like on an old label maker.
Font of the interface: Rubik; Arabic, Hindi and Chinese use the phone's font.

Pictures: `flutter test tool/pictures --dart-define=OUT=<folder>`.

## Cables

`CableFold` on a label says how it goes on a cable. What is on the label is
stored and edited once; the renderer copies it, dot by dot. So text, motifs,
codes, dates and numbers follow on every part, in the editor too.

- **Flag:** folded round the cable. The empty middle is the circumference plus
  2 mm. Both halves are the same way up: like the two covers of a book they can
  be read from both sides. "Turn the back" is for a flag that gets tipped over.
- **Wrap:** all the way round. The words run along the cable and come back every
  third of the way round, but never closer than 5 mm.
- **With a tail:** the tail goes round the cable, so the middle is only a fold.
- **One for each end:** each copy is a pair, in one job, so leaving the app and
  printing the rest work as for any long job. Questions name a label by its
  text; when two have the same text, only counting tells them apart.
- **Numbers on a pair:** each end counts from its own number, `Port 1` and
  `Panel 13`, then `Port 2` and `Panel 14`. An end without a number stays as it
  is. The print screen shows the first copy and the last one.
- The fold line is on the screen, never in print.
- Less than 5 mm for a half: the app says so and does not print, whatever way
  leads there (`PrintFailure.noRoom`). Letters below 2 mm type size: it says so.
  Words never break inside; they get smaller, then they are cut.
- Usual thicknesses: phone charger 4 mm, network 6 mm, power cord 7 mm.

## Text size

A text is as large as its box allows ("Automatic"), or has a fixed size. The
size is shown as the height of the letter H on paper: fonts draw their letters
differently at the same font size. Another font keeps the height.

`LabelSeries` on a label makes it several: the words for the others, and
whether all get the same size. The label itself holds the first words, so older
versions, small pictures and the editor show a normal label.

- A new list begins with "Same size on all labels". A list made before keeps
  what was chosen.
- "Same size on all labels" takes the size that the longest text gets by itself
  and gives it to all. So the longest one looks as before. It also works for
  numbered labels and for the two ends of a cable.
- With the same or a fixed size, texts of one line stand on one base line on
  all labels of a list: the highest and the deepest letters of all of them
  together are in the middle of the box (`TextElement.base`). When that does not
  fit, the same size gets a little smaller. Automatic sizes, single labels and
  texts of several lines stay in the middle of their box by their ink.
- Capitals of 1.4 mm are the limit (`leastLetterMm`), the height at which the
  cable screen warns too. A text that needs smaller ones does not set the size
  for the others: it is named, and "Make it fit" gives small letters to that
  label only. The app then says that they are hard to read. The key is only
  there when it helps; otherwise the app asks for fewer words.
- `settle()` works this out for the preview, the print screen and the printer,
  so they cannot differ. Nothing is stored but the choice: another word gives
  another size.
- A fixed size breaks lines between words. When that is not enough, the label
  says so, in a list by name, and before printing. "Make it fit" makes the
  letters of that label smaller, never those of the others.
- At most 200 labels in one go. Working out that many takes seconds, longer on
  a slow phone. A change ends the calculation before it (`PageWork`), a bar
  shows that it runs, and with more than 20 labels it waits while somebody
  scrolls or types (`Quiet`). The bar takes two steps a second (`WaitBar`): on
  an emulator a bar in motion made the drawing ten times slower. All words are
  measured in a few pictures (`prepare`), and no text is set twice. Small pictures and a text under the finger show
  the label on its own until the size is there.

## Motifs and fonts

1,362 motifs and 40 fonts are in.

| Source | Licence | For |
| --- | --- | --- |
| Noto Emoji (one colour) | OFL-1.1 | Food, animals, plants, things |
| Tabler Icons | MIT | Household, tools, office |
| Material Design Icons (Pictogrammers) | Apache-2.0 | Cables, plugs, devices. Not its brand logos |
| Phosphor Icons | MIT | Gaps in the above |
| Own drawings | AGPL-3.0-only | What nobody has |
| Google Fonts repository | OFL-1.1, Apache-2.0 | All fonts |
| Unicode CLDR | Unicode-3.0 | Search words in all eight languages |

Left out: OpenMoji (share-alike), game-icons (names needed at every picture),
Font Awesome (many brands, extra terms), anything with unclear rights, brand
logos and known characters. The textile care symbols (wash tub, triangle,
circle, dots on the iron) are out too: they are trademarks of GINETEX in many
countries. Washing machine, dryer, iron and clothes are plain drawings.

Every motif and font file names its source; the app shows the list under
Settings, and `docs/credits.md` has it for the repository. Scripts in
`tool/assets/` fetch pinned versions, convert and check.

Size: a motif is about 1 kB of path data plus words. A Latin font cut to what
the languages need is 20 to 60 kB. The Chinese fonts are 2.1 and 0.7 MB. Limit for the
release APK for one processor type: **25 MB**, for motifs and fonts together
**8 MB**.

The release APK for arm64 is 24.8 MB when built like this (26.3 MB without the
two `split` options). 11.3 MB of it are Flutter itself:

```sh
flutter build apk --release --split-per-abi --target-platform android-arm64 \
  --split-debug-info=build/symbols
```

Keep `build/symbols` of every release: `flutter symbolize` needs it to read a
crash report.

The search words from CLDR also have names of people, characters and brands.
`tool/assets/names.json` lists them, and the import leaves them out.

## Many labels

A label takes about 5 seconds, so 99 take eight minutes.

- The screen stays on while a job runs, on both systems. That needs no
  permission. A phone that locks counts as left, and iOS then ends the job.
- The printer service keeps how the last job ended (`PrinterState.last`), also
  while the printer is away. The print screen of that label shows it; the first
  screen shows it when nobody saw it there.
- What is left of a job (`PrinterState.rests`) stays until it is printed or
  closed, whatever else is printed. `FileRestStore` writes it down before every
  label, so it is offered at the next start when the app was closed or ended in
  the middle. The label that was at work is then in question.
- "Print the remaining" prints the dots that were made for the job, from the
  next label on. So numbers neither repeat nor go missing.
- When the connection broke or the printer stopped in the middle of a label,
  nobody knows whether that label came out. The app asks and never guesses.
- An empty roll shows late. So a label counts for sure only when the printer
  is still ready 4 seconds after it; the app does not wait for that, it goes on
  printing. When the roll turns out to be empty, all labels that were not yet
  sure are in question, also when the job had already ended.
- That last look is made out of sight too, and the iPhone's extra time is kept
  for it. When no look was possible within 8 seconds, the labels are in
  question: a needless question is better than a missing label. The same goes
  for a lid opened, or any other trouble, before they are sure: there may be a
  new roll in when the printer is ready again.
- On Android a job with several labels goes on when somebody leaves the app,
  switches the screen off or swipes the app away. `PrintJobService` is a
  foreground service of the type "connected device". It starts with the job,
  while the app is in sight, and ends with it; nothing else starts it, and
  Android does not bring it back. Ten minutes without a new label end it too.
- Its notification has no sound, a bar and Stop, which does the same as in the
  app. It never says what is on the label. The app asks for the permission at
  the first such job, and again at the next one when the question was closed
  without an answer; without it the job prints all the same.
- Swiped away, the app without its window lives on until the job is over
  (`PrintJob` in `PrintJobService.kt`). Opening it again leads to the same job.
- No picture is drawn on Android while the app is not in front (`inSight()`).
  Flutter 3.50 on OpenGL ES ended the app, and the job with it, when a preview
  was on its way as the window went. The service does not help against that.
  Tap Print and leave before the labels are ready, and a notification says that
  nothing is printed yet (`JobDrawing`). Back within a minute, the job starts;
  later it does not, and the notification and the app say so: nobody expects
  labels hours later. The minute counts in a split screen too, while the other
  half is in use, and on an iPhone. Cancel, or going back to the screen before,
  ends the job at once.
- The screen stays on from the tap on Print, not only from the first label: a
  phone that locks by itself would count as left.
- The count in the notification may be 15 seconds old. Android builds the Stop
  button anew with every update, and a tap at that moment is lost.
- The app has one window only (`singleTask`). A second one would be a second
  app: both would offer the same rest, and Stop could reach the wrong one.
- When the note about a job cannot be renewed, as on a full disk, it goes.
  After the app was closed no offer is better than one that prints labels twice.
- What is left of a job holds a copy of the label, so it goes when the label is
  deleted. Undo brings back the label, not the rest.
- One label needs none of this: it is out within seconds. The practice printer
  does not either, as nothing is printed.
- An iPhone cannot do this: "Keep the app open while printing" stays there.
- Open: on an iPhone the time out of sight is tight for labels of 75 mm. By
  calculation 15 seconds, one long label and the last look come close to the
  30 seconds iOS gives. Not measured; without that look the app asks.

## Files

A `.labelfink` file holds labels with their pictures; a backup also has the
recent and favorite motifs. Saving and opening go through the phone's own file
windows, so no permission is needed. Other apps can open such a file with
Labelfink. As most Android apps do not pass its name on, it is offered there for
every "any file" and says so when it is something else.

Pictures no label uses are removed when the app starts, never while it runs:
an undo step may still need them.

A picture is kept as it was cut. Cutting it again starts from there, not from
the original; keeping originals is for a later version.

## Languages

English, German, Simplified Chinese, Hindi, Spanish, Arabic, French,
Portuguese. Each feature has its own folder in `lib/l10n/parts`, so two
changes rarely meet in one file. The translations are written by a machine and no native
speaker has read them yet.

## Kept out

Accounts, cloud, tracking, ads. Firmware updates, writing roll tags, factory
reset.
