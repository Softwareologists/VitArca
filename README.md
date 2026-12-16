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

### Pull requests and dependency updates

Submit changes to `main` through a pull request. The branch rules require one approving review, resolved conversations, an up-to-date branch, and the **Flutter verification** check; administrators have no bypass, and force pushes and deletion are blocked. Authors cannot approve their own PRs, so human-authored changes need another collaborator's review.

The [verification workflow](.github/workflows/verify.yml) runs locked dependency resolution, formatting, analysis, Flutter behavioral tests and release-version contract tests on PRs to `main`. It uses a read-only token when executing PR code and needs no Android signing secrets. Release Please directly invokes it for bot-created release PRs and publishes the result against the exact PR revision. To revalidate an existing release PR, use **Actions → Pull request verification → Run workflow** on `main` and enter its PR number.

[Dependabot](.github/dependabot.yml) checks Dart/Flutter packages, GitHub Actions and Android Gradle dependencies weekly on Monday at 06:00 Asia/Kolkata. Minor/patch updates are grouped per ecosystem; major updates stay separate for deliberate migration review, with at most five open version-update PRs per ecosystem. Commit messages use `chore(deps):` conventions. Updates must pass the same PR checks and are not auto-merged. Flutter SDK upgrades remain deliberate changes to the SDK constraints and CI pins; CocoaPods dependencies follow the Flutter plugins rather than an unsupported Dependabot CocoaPods ecosystem.

## Health sync

Open **Health Sync** for the selected profile and enable **Import** or **Export** for each desired metric. Enabling a metric opens the system authorization screen; opening the app alone does not request health access. If access is denied, use **Grant Permissions** to retry or update per-metric access in Health Connect / Apple Health settings.

Android uses Health Connect on Android 9 or newer (install/update Health Connect on older supported Android versions). Core vitals, steps and glucose are supported; Android clinical/medical records are not enabled in this build.

For iPhone deployment, use a signing/provisioning profile with **HealthKit** enabled. Runner includes the HealthKit entitlement and usage descriptions. Apple does not disclose read authorization: denied reads can look like an empty dataset even after the authorization screen has been presented.

## Mobile releases

The [Release Please workflow](.github/workflows/release-please.yml) parses Conventional Commits on `main` and maintains a release PR with grouped release notes, a root `CHANGELOG.md`, and an updated `pubspec.yaml` version. Merging that PR creates a version tag and GitHub release, then directly calls the [mobile release workflow](.github/workflows/release.yml). It validates the tag against `pubspec.yaml`, checks formatting, analyzes and tests the app, and builds a signed universal APK and AAB plus an unsigned iOS device app ZIP. Assets and SHA-256 checksums are attached only after both platform builds succeed; the GitHub release and notes exist before the builds finish. A failed build leaves the release without complete assets and can be retried through manual dispatch. Workflow artifacts are retained for 14 days.

Manual `v*` tag pushes remain supported. They create a release after both builds succeed if one does not already exist. Prerelease tags such as `v1.1.0-rc.1` are marked as prereleases.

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

### Release Please setup

Under **Settings → Actions → General → Workflow permissions**, enable **Allow GitHub Actions to create and approve pull requests** (organization policy must also permit it). The workflow grants the built-in `GITHUB_TOKEN` only the repository permissions needed for releases, labels and release PRs; no additional token secret is required.

The [configuration](release-please-config.json) groups features, fixes, performance improvements, reverts, documentation, refactoring, tests, build changes, CI changes and maintenance. The [manifest](.release-please-manifest.json) starts at the existing `1.0.1` release, with its tagged commit as the bootstrap boundary, so older changes are not replayed into the first automated changelog. Tags retain the `v1.2.3` format.

For squash merges, use Conventional Commit PR titles and select **Settings → General → Pull Requests → Allow squash merging → Default commit message → Pull request title**. Preserve breaking-change footers in the final commit body when applicable.

### Create a release

1. Commit changes using `feat:`, `fix:`, `docs:`, `refactor:`, `test:`, `chore:` or another configured type, and push them to `main`. `feat:` requests a minor bump, `fix:` requests a patch bump, and `!` or a `BREAKING CHANGE:` footer requests a major bump. Documentation/test/maintenance-only changes appear in the changelog but normally wait for a releasable feature or fix before opening a release PR.
2. Review the generated release PR. The Dart strategy updates the semantic version and increments the integer Android build number after `+` in `pubspec.yaml`; do not bump these manually for the automated path.
3. Merge the release PR when ready. Release Please creates the tag and grouped GitHub release notes, then the mobile jobs build and attach the artifacts without replacing those notes.

The built-in `GITHUB_TOKEN` does not trigger separate workflow runs for its tag/release or PR events. Direct reusable-workflow calls avoid that limitation for mobile builds and release PR verification, so no extra token secret is required. The verification workflow posts the required check against the exact release PR revision. Other unrelated event-triggered workflows are still not automatically triggered.

For a manual release, update `pubspec.yaml` and increment its Android build number, commit and push the changes, then push a matching annotated `v*` tag. The tag must match the version before `+` exactly. Use a new version tag for new code; re-running a workflow replaces assets for the same tag without duplicating its release.

If a workflow-only fix is needed after a tag is published, push the fixed workflow to `main`, then use **Actions → Tagged mobile release → Run workflow**, select `main`, and enter the existing tag (for example, `v1.0.0`). This runs the updated workflow against the original tagged source without moving or replacing the tag. Simply re-running the old failed run uses its original workflow definition and will not apply the fix. For Release Please releases, uploading assets preserves the grouped release body. For manually created releases, the body includes a commit changelist since the previous reachable `v*` tag followed by GitHub-generated pull request/contributor notes. A raw commit `CHANGELOG.md` is attached as an asset in both cases; this is separate from the grouped root changelog maintained by Release Please. The first manual release lists all non-merge commits.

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
