# Privacy

Labelfink collects nothing. There is no account, no server of ours, no ads and
no tracking, and nobody but you sees your labels.

## What stays on your phone or tablet

Labels, the pictures on them and your settings are kept in the app's own
storage. So is what is left of a print job that ended early, until you print or
close it. That includes the name and the Bluetooth address of your printer, so
the app finds it again; iPhone and iPad only give the app an id instead of the
address. Android's cloud backup is switched off for the app. When you move to a
new phone, Android may copy the data directly. On iPhone and iPad the data is
part of the backup of the device, if you make one.

## What leaves the app

- **Printing** sends the finished label to your printer over Bluetooth.
- **Sharing** hands a label to the app you choose. From then on that app's
  rules apply.

Nothing else. On Android the released app has no internet permission, so it
cannot send anything anywhere. iPhone and iPad have no such permission; the app
is the same and never goes online.

## Permissions

| Permission | Why |
| --- | --- |
| Nearby devices (Android 12 and later) | Find the printer and print. Marked as "never for location" |
| Bluetooth (before Android 12) | The same. The phone's own list of devices finds the printer, without the location permission |
| Notifications (Android 13 and later) | Show how far a job with several labels is, from its first label on, also when you leave the app. Asked at the first such job. If you refuse, it prints all the same; Android then only lists the app among the active apps |
| Keep working out of sight (Android) | So that this job goes on, until a few seconds after its last label: the app then looks once more whether the roll ran empty. Android grants it without a question |
| Bluetooth (iPhone and iPad) | Find the printer and print |
| Camera (iPhone and iPad) | Only when you take a photo for a label |
| Add to Photos (iPhone and iPad) | Only when you save the picture of a label there |

For developers, the names Android uses: `BLUETOOTH_SCAN` and
`BLUETOOTH_CONNECT`, before Android 12 `BLUETOOTH` and `BLUETOOTH_ADMIN`;
`POST_NOTIFICATIONS`; and to keep working out of sight `FOREGROUND_SERVICE`,
`FOREGROUND_SERVICE_CONNECTED_DEVICE` and `WAKE_LOCK`, which keeps the phone
from falling asleep between two labels.

The notification never says what is on a label, because a locked phone shows it
too.

Photos and files come from the phone's own picker or camera app. Labelfink gets
only what you pick there and cannot look through the rest.

## Deleting

Delete a label in the app, and what was left to print of it goes too. If it is
being printed just then, that goes when the job is over. Pictures that no label
uses any more go at the next start of the app.

Remove the app, and the phone or tablet deletes everything the app stored,
except what is in a backup of an iPhone or iPad. Files you shared or saved
elsewhere stay where you put them.

## Questions

Open an [issue](https://github.com/bostrot/labelfink/issues) or write to
**eric@bostrot.com**.

## Changes

This text belongs to the source code, so every change to it can be seen in the
history of the repository.

The app stores of Google, Apple and others, and GitHub, have their own rules for
what they learn when you download an app.
