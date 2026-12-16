# VitArca

Local-first encrypted personal health records with lab report import, HL7 FHIR R4 interoperability, and health trends.

VitArca is a Flutter app for Android and iOS. It keeps health records in an encrypted local vault and supports multiple profiles, reviewed lab report extraction, normalized lab trends, PDF summaries, FHIR import/export, encrypted backups, and offline QR transfer. Optional cloud backup and user-configured AI extraction are opt-in.

## Development

Use Flutter **3.50.3** (Dart **3.14.3**), JDK **17**, and the Android SDK. Linux tests require host SQLCipher and Zstd shared libraries; CI builds pinned SQLCipher **4.6.1** against OpenSSL and installs Zstd before running tests. iOS builds require macOS, Xcode, and CocoaPods; the minimum supported iOS version is **15.5** for ML Kit OCR. Android is the directly tested platform. Tag releases build Android on Linux and unsigned iOS device apps on macOS.

Swift Package Manager is disabled for this project in `pubspec.yaml` because `google_mlkit_commons`, `google_mlkit_text_recognition`, and `sqlcipher_flutter_libs` currently require CocoaPods on iOS. Keep CocoaPods installed and build through `ios/Runner.xcworkspace` when using Xcode. This project-level setting applies locally and in CI without changing global Flutter configuration. Revisit it when all native dependencies support Swift Package Manager; Flutter plans to require it in a future release.

```bash
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed .
flutter analyze
flutter test
flutter run
```

See [Architecture](docs/ARCHITECTURE.md) for feature-first Clean Architecture boundaries and [Implementation plan](docs/PLAN.md) for completed work.

## Health sync

Open **Health Sync** for the selected profile and enable **Import** or **Export** for each desired metric. Enabling a metric opens the system authorization screen; opening the app alone does not request health access. If access is denied, use **Grant Permissions** to retry or update per-metric access in Health Connect / Apple Health settings.

Android uses Health Connect on Android 9 or newer (install/update Health Connect on older supported Android versions). Core vitals, steps and glucose are supported; Android clinical/medical records are not enabled in this build.

For iPhone deployment, use a signing/provisioning profile with **HealthKit** enabled. Runner includes the HealthKit entitlement and usage descriptions. Apple does not disclose read authorization: denied reads can look like an empty dataset even after the authorization screen has been presented.

## Mobile releases

Pushing a version tag such as `v1.0.0` runs the [release workflow](.github/workflows/release.yml). It validates the tag against `pubspec.yaml`, checks formatting, analyzes and tests the app, builds a signed universal APK and AAB plus an unsigned iOS device app ZIP, and publishes a GitHub release with automatically generated release notes and SHA-256 checksums. Publication waits for both platform builds to succeed. Prerelease tags such as `v1.1.0-rc.1` are marked as prereleases. Workflow artifacts are also retained for 14 days.

### One-time signing setup

Generate a release key locally. The command prompts for passwords; do not put passwords in shell commands or commit the key.

```bash
keytool -genkeypair -v -keystore "$HOME/vitarca-release.jks" \
  -alias vitarca -keyalg RSA -keysize 4096 -validity 10000
base64 -w 0 "$HOME/vitarca-release.jks"
```

Add these repository Actions secrets under **Settings → Secrets and variables → Actions**:

| Secret | Value |
| --- | --- |
| `ANDROID_KEYSTORE_BASE64` | Base64-encoded contents of the keystore |
| `ANDROID_KEYSTORE_PASSWORD` | Keystore password |
| `ANDROID_KEY_ALIAS` | Key alias (`vitarca` in the example) |
| `ANDROID_KEY_PASSWORD` | Key password |

Treat the base64 output as a secret. Keep a secure, encrypted off-device backup of the keystore and both passwords: future APK updates must use the same signing key. GitHub cannot return secret values after they are saved. If signing material is generated under `$HOME/.local/share/vitarca/signing`, back up both `vitarca-release.jks` and `recovery.json`; the recovery JSON contains plaintext passwords and must remain private. Signing secrets are required; CI never falls back to a debug key. Local release builds without signing environment variables produce unsigned artifacts; normal debug runs are unchanged. The same four signing values can be supplied locally using `ANDROID_KEYSTORE_PATH` instead of `ANDROID_KEYSTORE_BASE64`.

### Create a release

1. Set `version: 1.0.0+1` in `pubspec.yaml` for the first release. For each subsequent release, change the version and increase the integer after `+` so Android accepts upgrades.
2. Commit the changes on `main`, then push the commit and matching tag:

```bash
git push GitHub main
git tag -a v1.0.0 -m "VitArca 1.0.0"
git push GitHub v1.0.0
```

Tag pushes beginning with `v` trigger builds, and the tag must match the version before `+` exactly. Use a new version tag for new code; re-running a workflow replaces assets for the same tag without duplicating its release.

If a workflow-only fix is needed after a tag is published, push the fixed workflow to `main`, then use **Actions → Tagged mobile release → Run workflow**, select `main`, and enter the existing tag (for example, `v1.0.0`). This runs the updated workflow against the original tagged source without moving or replacing the tag. Simply re-running the old failed run uses its original workflow definition and will not apply the fix. The release body includes a commit changelist since the previous reachable `v*` tag, followed by GitHub-generated pull request/contributor notes. `CHANGELOG.md` is also attached as an asset. The first release lists all non-merge commits.

### Install on a phone

Download `VitArca-v1.0.0.apk` from the repository's **Releases** page, allow APK installation from that browser/file manager in Android settings, and open the APK. The universal APK includes supported Android ABIs. The `.aab` is intended for store distribution and cannot be installed directly. Optionally verify downloaded files against `SHA256SUMS.txt`:

```bash
sha256sum -c SHA256SUMS.txt
```

### iOS artifact

`VitArca-v1.0.0-ios-unsigned.zip` contains an unsigned device `Runner.app`, not an installable IPA or simulator build. It requires no Apple signing secrets. It cannot be installed directly on an iPhone or uploaded to App Store Connect; use a Mac with Xcode and appropriate Apple signing/provisioning for device deployment. iOS compilation is verified by the macOS CI job, not by local Linux tests.

Releases remain private while the repository is private; testers need repository access. No tag or release is created automatically by local setup. F-Droid publication is deferred and is not part of this pipeline.

## License

Licensed under [Apache License 2.0](LICENSE). Third-party dependencies and bundled assets retain their respective licenses. Review their notices before distribution.
