# How the NELKO P21 talks

What public projects found out about the printer, and what our own first print
showed. The code for it is in `lib/printer/`.

Each point carries a mark:

- **[measured]** this app saw it on a real P21, see the next section
- **[sure]** several independent sources agree
- **[one]** one source only, or several that copy each other
- **[open]** sources disagree or nobody knows

Without **[measured]** a point is still taken from others.

We did not take the vendor app apart. Two of the sources did; where a point
comes from there it says "from the vendor app".

## The first real print

On 2026-12-25: one P21 (firmware 4.2.14, hardware 0.2.2), one phone with
Android 17, a stock roll of 14 × 40 mm, battery at 75 %, over BLE. Two labels
were sent, two came out. One printer, one phone, one roll: others may differ.
No photo of the labels has been looked at yet.

Labels were printed from an iPhone later, over BLE as well. That job was not
recorded, so all numbers here are from the Android phone.

The printer's answers, as recorded. The fake printer gives the same ones, and
`test/printer/recorded_test.dart` compares them byte for byte.

| Question | Answer | Read as |
| --- | --- | --- |
| `ESC ! ?` | `00` | ready |
| `ESC ! o` | `00 0c 01 12 03 00 03 01 12 12 15 28 0f 0e ed 03` | ready, 14 × 40 mm, gap, white, checksum right |
| `BATTERY?` | `BATTERY ` `75 00` CR LF | 75 %, not charging |
| `CONFIG?` | `CONFIG ` `00 cb` `00 02 02` `04 02 0e` `02` `01` CR LF | 203 dpi, hardware 0.2.2, firmware 4.2.14, off after 30 minutes, beep on |

Times:

| What | Label 1 | Label 2 |
| --- | --- | --- |
| Sending 3942 bytes in 22 packets | 1.40 s | 1.44 s |
| First `20` after the end of sending | 0.2 s | 0.2 s |
| Last `20` | 3.7 s | 3.8 s |
| First `00` | 4.5 s | 4.2 s |

So the printer is busy for about 4 seconds after sending. An answer took 20 to
260 ms while connecting and up to 360 ms after a second or more of silence.

## Sources

| Short name | Project | Licence | What it adds |
| --- | --- | --- | --- |
| merlin | [merlinschumacher/nelko-p21-print](https://github.com/merlinschumacher/nelko-p21-print), [merlinschumacher/nelko-p21-capture](https://github.com/merlinschumacher/nelko-p21-capture) | AGPL-3.0 | Commands, answers, BLE service, print border test |
| tyler | [TylerCode/Fyne-P21-Print](https://github.com/TylerCode/Fyne-P21-Print) | MIT | Classic Bluetooth, commands |
| vincent | [julienvincent/nelko-p21-rs](https://github.com/julienvincent/nelko-p21-rs) | MIT | Commands, status |
| kaleb | [KalebCole/nelko-p21-cli](https://github.com/KalebCole/nelko-p21-cli) | MIT | Classic Bluetooth, answer after a job |
| logon | [LogON/P22-NFC-Writer](https://github.com/LogON/P22-NFC-Writer) | MIT | Roll tag and model table (from the vendor app) |
| stampe | [allan-stampe/nelko-p21-ask-mobile](https://github.com/allan-stampe/nelko-p21-ask-mobile) (Android) | MIT | Classic Bluetooth on Android |
| studio | [mocchan0221/p21studio](https://github.com/mocchan0221/p21studio) | MIT | BLE, timing, commands that do nothing |
| stickler | [nerd-industries/stickler](https://github.com/nerd-industries/stickler) | MIT | Status codes, tags |
| ha | [smw42/ha-nelko](https://github.com/smw42/ha-nelko) | MIT | BLE, density, polling |
| carny | [lab759/carny-labels](https://github.com/lab759/carny-labels) | MIT | Label sizes |
| keegan | [keeganovitt/nelko-p21-ble-labels](https://github.com/keeganovitt/nelko-p21-ble-labels) | AGPL-3.0 | BLE timing |
| spelech, drdrew, stormr, jensundso, kennedn | [spelech/NelkoP21WebPrint](https://github.com/spelech/NelkoP21WebPrint), [drdrew42/nelko-p21](https://github.com/drdrew42/nelko-p21), [stormr-doteth/nelko-label](https://github.com/stormr-doteth/nelko-label), [jensundso/p21-ble-printing-notes](https://github.com/jensundso/p21-ble-printing-notes), [kennedn/nelko-p21](https://github.com/kennedn/nelko-p21) | **none** | Read for facts only; no code may be copied |

MIT and AGPL code may go into this app (AGPL-3.0-only) when the author is
named. So far nothing was copied. A project for another printer (PL70e,
[christopherarter/open-nelko-cli](https://github.com/christopherarter/open-nelko-cli)) looks alike but proves nothing about the P21.

## Connection

| Point | Mark |
| --- | --- |
| The same commands work over classic Bluetooth and over BLE | [sure], BLE [measured] |
| Classic: serial port profile, RFCOMM channel 1, `00001101-0000-1000-8000-00805F9B34FB` | [sure] |
| Classic on Android works, tried with a Galaxy S22 | [one] stampe |
| BLE: service `ff00`; write to `ff02` without response, answers come from `ff01` as notifications | [measured] |
| BLE needs no pairing and no PIN | [sure]; the app never asked for one |
| BLE from a native Android app works | [measured] |
| `ff03` sends credits: `01 n` = n more packets, `02 lo hi` = packet size. Some units report 7 credits of 127 bytes. Ours has `ff03` and sent nothing, and printed all the same | none sent [measured], the format [open] |
| `ff04`, `ff05`, `ff10` and the services `ae00` and `ae3a` exist | [measured], purpose [open] |
| The name on air is `P21` or `P22`, sometimes with an ending | [sure] |
| One connection at a time; no BLE advertising while a classic link is up | [sure] |
| It sleeps after the set time and is then gone until its key is pressed | [sure] |
| Some units may have BLE only (seen with firmware 0.0.1) | [one] studio |
| USB shows up as a serial port but only answers `ERROR0` | [one] |

**Packets: 180 bytes every 60 ms work** [measured]: MTU 517, no credits, two of
two labels whole. Whether it can go faster was not tried; sending takes 1.4 of
about 6 seconds, so there is little to win.

Others report different sizes [open]. Writing 20 bytes every 12 ms works for
merlin and stormr; keegan reports that 20-byte writes are silently ignored and
uses 180 bytes every 60 ms. The vendor app was seen using 182 bytes every 20 ms,
studio 200 bytes every 15 ms. The negotiated MTU was 23 in one report and 185
in two others. So: ask for a large MTU, write at most MTU − 3, obey credits
when they come, pause between writes when they don't.

What the app does (`lib/printer/bluetooth/`):

- Asks for an MTU of 517. Packets have at most 180 bytes, 60 ms apart.
- Falls back to 20 bytes every 12 ms when the connection carries no more. The
  test screen can send that too. This app has not tried it on a printer [open].
- Counts credits from the first `01 n` on and then leaves out the pause. A
  packet size from `02 lo hi` is a further limit. When credits stay away for
  3 seconds, it notes that and goes on without them: whether every printer
  keeps sending them is open, and half a job is worse.
- Tries to connect a second time when the first try fails. A job is never sent
  a second time; when one packet is refused, the app hangs up.
- Android 12 and later: looks for names starting with P21 or P22. Before that
  the system's own device picker does (`DevicePicker.kt`), without location.

## Commands

Lines of ASCII ending in CR LF, close to the TSPL family.

| Command | Meaning | Mark |
| --- | --- | --- |
| `SIZE 14.0 mm,40.0 mm` | Width and length of the label | [sure] |
| `GAP 5.0 mm,0 mm` | Space between labels; 0 for continuous tape | [sure] for 5 mm, [one] for 0 |
| `DIRECTION 1,1` | Sent by everyone, no effect seen | [one] |
| `DENSITY n` | 1 to 15. The vendor sends 15, others 8 or 12; we use 12 | [sure] range, 12 looked good on both test labels [measured], photos and small codes [open] |
| `CLS` | Clears the picture memory | [sure] |
| `BITMAP 0,0,12,rows,1,` + data | The picture, see below | [measured] |
| `PRINT n` | Prints n copies. The app always sends 1 | 1 [measured], more [sure] |
| `BATTERY?` | `BATTERY ` + percent as BCD + charging flag. Shows 99 while charging | percent [measured], charging [sure] |
| `CONFIG?` | `CONFIG ` + dpi (2 bytes), hardware (3), firmware (3), auto-off, beep. A 20-byte form exists | [measured], long form [one] |
| `ESC ! ?` | One status byte | [measured] |
| `ESC ! o` | Status and roll, 16 bytes | [measured] |
| `BEEP ` + byte | 0 off, 1 on. A raw byte, not a digit | [sure] |
| `TIMER ` + byte | Auto-off: 0 never, 1 = 15, 2 = 30, 3 = 60 minutes. Two sources call it `TIMEOUT` | [open] name |
| `SELFTEST` | Prints a test page | [one] |
| `BARCODE`, `QRCODE`, text | Do nothing. Everything is a picture | [one] studio |

The two `ESC` questions need CR LF behind them over BLE [sure: ha, keegan]; we
send it and get answers [measured].
Answers can contain CR or LF as data, so read them by length.

**Never send:**

- `INITIALPRINTER`: a factory reset.
- `BAR`, or a `GAP` that does not match the roll: one printer beeped and
  switched itself off [one, drdrew].

## Picture

| Point | Mark |
| --- | --- |
| 203 dpi, 8 dots per mm | [sure] |
| Always 96 dots wide = 12 mm, for every roll. On 14 mm labels 1 mm stays white on both sides | [sure] |
| 1 bit per dot, highest bit first, 12 bytes per row, **0 is black** | [measured] |
| Rows run along the label; a landscape picture is turned clockwise. It comes out the right way round, not mirrored | [measured] |
| 40 mm = 320 rows prints over the whole length: the numbers 0 and 40 at the ends of the ruler can both be read | [measured] |
| The vendor app sends only 284 rows (35.5 mm) for 40 mm | [one] capture |
| The outer 1 mm at both ends is printed too, as far as the numbers show: they reach to 3 dots (0.4 mm) from each end and could be read | [measured] on one label, no photo yet |
| The outermost 3 dots, and whether the paper sits a little differently on every label | [open] |
| Compression | none known |

On screen a 14 × 40 mm label is a canvas of 320 × 96 dots. The editor warns
only when something reaches into the outermost 3 dots at an end. New content
still keeps 1 mm away from the ends because it looks better.

## Labels

Known rolls: 14 × 40 (the usual one), 12 × 40, 14 × 30, 14 × 50, 14 × 75,
15 × 30, 15 × 40 mm with gaps; 12 mm continuous. The gap is 5 mm on every
gapped roll anyone measured.

One roll has labels for cables, "14x75+47mm" [one, from the vendor's public
list of rolls, in logon]. 14 × 75 mm can be printed on; the tail of 47 mm comes
on top, 122 mm in all, and the fold is in the middle of the 75. That is how the
picture in the list has it, drawn to scale. Its tag,
`0122470003010512154B0F0E`, says "14 × 75 mm with a gap" and nothing about a
cable, so the app knows it by its number (bytes 3 and 4: `22 47`). On which side
the tail leaves the printer is [open].

### Roll recognition

The roll has an NFC tag the printer reads. `ESC ! o` answers:

```
byte   0      status
byte   1      0x0c, length of the tag data
byte   2..13  tag data
byte  14..15  CRC-16/MODBUS over bytes 0..13, high byte first
```

A stock 14 × 40 mm white roll answers `000c 0112 0300 0301 1212 1528 0f0e ed03`,
the same on our printer as in other projects [measured]. Every other roll is
still taken from others.

| Byte | Meaning | Mark |
| --- | --- | --- |
| 3, high half | Tag format. 0: width is in byte 12. 1 and 2: width is in byte 13 | [one] logon |
| 4 | Colour: 2 clear, 3 white, 4 pink, 5 blue, 6 yellow | [one] |
| 7, low half | 0 continuous, 1 gap, 2 black mark | [one] |
| 7, high half | 5 to 8: side of the cable tail | [one] |
| 11 | Length in mm | [sure] |

Without a tag the bytes are zero and printing still works [sure]. The number of
labels left is not in the answer.

## Status and errors

| Code | Meaning | Seen on a printer |
| --- | --- | --- |
| 00 | Ready | yes [measured] |
| 01 | Lid open | by others |
| 02 | Feeding | no |
| 03 | Paper error | no |
| 04 | No paper, also paper jam | by others |
| 10 | Paused | no |
| 20 | Busy | yes [measured] |
| 24 | Out of paper | no |
| 30 | Battery low | no |
| 80 | Too hot | no |
| 90 | No power | no |

- After a job the status is `20` for about 4 seconds, then `00` [measured]. The
  app says "Printed" when `20` goes back to `00`. If it never sees `20`, it
  looks a second time after 2 seconds.
- An empty roll shows up only seconds after the job [one]. The app looks again
  2 seconds after "Printed" and then says that the roll is empty. Whether `20`
  also goes back to `00` when no label was left to print is [open].
- After a job some printers send the 16-byte block by themselves (kaleb,
  studio), others nothing (merlin). Ours sent nothing but the answers to our
  questions in 10 seconds [measured].
- When the connection breaks during a job nobody can know what was printed. The
  app says so and never sends the job again by itself.

## P21 and P22

Same commands [one]. The P22 also takes continuous tape and black mark rolls
and longer labels, up to 1000 mm instead of 75 [one, from the vendor app].
Nobody shows a P22 test in detail. The app treats both alike and offers the
long sizes only when the printer calls itself P22.

## Is classic Bluetooth needed?

No. BLE did everything on the first try: search, connect, all four questions
and two whole labels, without a break. Some printers seem to have BLE only, and
none is known to have classic only. A second way would mean more code, pairing
and more to test. Think again only if a report shows a phone or a printer on
which BLE fails.

## What still needs a real label

Free, with the test label that is already there: scan the QR code on it, and
take a photo of it next to a ruler. It has lines of 1 to 3 dots, four greys and
a frame on the outermost dots.

At most three new labels with the finished app, at the normal darkness:

1. **Small things** (14 × 40 mm): the smallest QR code and the smallest barcode
   the app allows, one line of text 2.5 mm high, a line of 1 dot, white text on
   black. Do both codes scan? Can the text be read, is the white still open?
2. **Photo** (14 × 40 mm): one face or landscape over the whole label. Are the
   greys apart, or is it all too dark?
3. **Cable label**, only with a roll of cable labels: does the print start at
   the edge of the label, and is the tail behind it? Without such a roll this stays open.

Without a label: open the lid and look at the printer in the app; it should say
so within half a minute. Take the roll out, close the lid, look again. When a
roll really ends one day, write down what the app said after the last label.

Also open: `TIMER` or `TIMEOUT`, other rolls, P22, 20-byte packets, credits.

## The Android app that exists

allan-stampe's app (MIT) is a small tool for one job.

Good: works offline without the internet permission, shows exactly the dots it
prints, uses Android's own Bluetooth without a package, never repeats a job by
itself, has a log for finding faults.

Missing: only 14 × 40 mm; text only, in one font; one copy; nothing is saved;
no motifs, codes, pictures or templates; Danish and English only; does not read
status or roll; no BLE.
