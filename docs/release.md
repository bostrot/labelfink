# Releases

`pubspec.yaml` has the version and the build number: `0.1.0+2` is version 0.1.0,
build 2. Both stores refuse a build number they have seen, so raise it for every
upload.

Releases are built and signed by hand. The repository holds no key and no
secret.

1. Set `version:` in `pubspec.yaml`, write a part `## <version>` in
   `CHANGELOG.md`, put the store's short text into
   `fastlane/metadata/*/*/` (`changelogs/default.txt`, `release_notes.txt`).
2. Merge to `main`, wait for green checks.
3. Build from a fresh clone of that commit, as below.
4. `gh release create v<version> --target <commit>` with the APKs and
   `SHA256SUMS.txt`. That also makes the tag.

`.github/workflows/release.yaml` runs at the tag. Without secrets it checks the
version and skips the rest.

## Android

```sh
flutter pub get --enforce-lockfile
dart run tool/l10n.dart
flutter build apk --release --split-per-abi --split-debug-info=build/symbols
flutter build appbundle --release --split-debug-info=build/symbols
dart run tool/permissions.dart
apksigner verify --print-certs build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

The certificate must be `CN=Labelfink`, not `CN=Android Debug`. The APKs go to
GitHub, the bundle (`.aab`) to the Play Console. Keep `build/symbols`.

## iPhone and iPad

Xcode signs in the cloud: no certificate and no profile has to be made or kept.
You need Xcode with the iOS 27 SDK, signed in with an account of the team.

```sh
flutter build ios --release --config-only --no-codesign
open ios/Runner.xcworkspace
```

Choose the team under Signing & Capabilities with "Automatically manage
signing", then Product, Archive, Distribute App, App Store Connect. Do not
commit the team: Xcode writes it into `project.pbxproj`.

## Signing on Android

`android/key.properties` (never in the repository) names the key:

```
storeFile=/somewhere/safe/labelfink.jks
storePassword=…
keyAlias=labelfink
keyPassword=…
```

Without the file the debug key signs. That is fine for trying things out, never
for a release.

The key is made once, and kept in two safe places:

```sh
keytool -genkeypair -v -keystore labelfink.jks -alias labelfink \
  -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Labelfink"
```

**It cannot be replaced.** Android updates an installed app only when the key is
the same. For Play it is only the upload key; Google keeps the final one. So an
app from Play and an APK from GitHub do not update each other.

## Letting GitHub build it

Not in use. The workflow can do all of this once the secrets are there
(repository, Settings, Secrets and variables, Actions). Each job runs only when
all of its own are set. They have to be secrets of the repository, not of the
environment.

| Secret | What | Job |
| --- | --- | --- |
| `ANDROID_KEYSTORE_BASE64` | `base64 -i labelfink.jks` | APKs, release page |
| `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | as in `key.properties` | the same |
| `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON` | key of a service account that may manage test releases | Play |
| `APPLE_TEAM_ID` | team | TestFlight |
| `APP_STORE_CONNECT_KEY_ID`, `APP_STORE_CONNECT_ISSUER_ID`, `APP_STORE_CONNECT_KEY_P8_BASE64` | key for uploads | TestFlight |
| `IOS_DISTRIBUTION_P12_BASE64`, `IOS_DISTRIBUTION_P12_PASSWORD` | "Apple Distribution" certificate with its key | TestFlight |
| `IOS_PROFILE_BASE64` | App Store profile for `com.bostrot.labelfink` | TestFlight |

| Variable | Value |
| --- | --- |
| `STORE_UPLOAD` | `true` to also fill Play's internal test and TestFlight |
| `PLAY_RELEASE_STATUS` | empty (draft) until the app was published once, then `completed` |
| `IOS_RUNS_ON` | name of a runner with the iOS 27 SDK, when `macos-latest` has an older one |

Give the environment `stores` a reviewer: then every upload waits for a click.
Nothing goes public by itself: that is a click in each console.

## The public main and the old history

The public history starts with one clean commit. Local `main` continues from
it, with the remote `origin`. The commits before it are on the local branch
`history-private` and never leave the maintainer's machine. Branches from
before the first public commit still carry them: move such work over with
`git cherry-pick`, do not merge or push it.

Push one branch by name (`git push origin main`), never with `--all`,
`--mirror` or `--tags`.
