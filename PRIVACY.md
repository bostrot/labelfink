# Privacy

Labelfink collects nothing. There is no account, no server of ours, no ads and
no tracking, and nobody but you sees your labels.

## What stays on your phone or tablet

Labels, the pictures on them and your settings are kept in the app's own
storage. That includes the name and the Bluetooth address of your printer, so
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
| Bluetooth (iPhone and iPad) | Find the printer and print |
| Camera (iPhone and iPad) | Only when you take a photo for a label |
| Add to Photos (iPhone and iPad) | Only when you save the picture of a label there |

Photos and files come from the phone's own picker or camera app. Labelfink gets
only what you pick there and cannot look through the rest.

## Deleting

Delete a label in the app, or remove the app: the phone or tablet then deletes
everything the app stored, except what is in a backup of an iPhone or iPad. Files
you shared or saved elsewhere stay where you put them.

## Questions

Open an [issue](https://github.com/bostrot/labelfink/issues) or write to
**eric@bostrot.com**.

## Changes

This text belongs to the source code, so every change to it can be seen in the
history of the repository.

The app stores of Google, Apple and others, and GitHub, have their own rules for
what they learn when you download an app.
