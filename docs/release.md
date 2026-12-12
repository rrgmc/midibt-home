# Releases

A tag `vX.Y.Z` (or `vX.Y.Z-rc.N`, published as a prerelease) starts `.github/workflows/release.yml`:

1. `check`: the tag is a version and its commit is on `master`;
2. `version`: `pubspec.yaml` holds `version: X.Y.Z+N`;
3. `ci`: the full CI (Linux, Windows, macOS, iOS without signing);
4. `android`, `windows`, `macos`: build the release files;
5. `publish`: the GitHub release, with the `CHANGELOG.md` section as notes and these files:

| File | What it is |
|---|---|
| `midibt-home-vX.Y.Z-android.apk` | Android, signed with the release key (updates the installed app) |
| `midibt-home-vX.Y.Z-windows-x64.zip` | Windows: unzip anywhere, run `midibt_home.exe` |
| `midibt-home-vX.Y.Z-macos-universal.dmg` | macOS: signed with Developer ID and notarized; drag the app to Applications |
| `SHA256SUMS.txt` | checksums of the files above |

iOS is not built by the release: it goes to TestFlight by hand (below).

## Cutting a release

1. Add changelog fragments in `changelog.d/` with the changes (see its `README.md`).
2. `/personal-rules:release <patch|minor|major>`. With `language: none`, the version change in
   `pubspec.yaml` is by hand: `version: X.Y.Z+N`, where `N` is one more than the last release's
   (Android's `versionCode`; the phone refuses an APK with a lower one). A release candidate
   `vX.Y.Z-rc.N` builds from `version: X.Y.Z+N` too, and is published as a prerelease.
3. Watch the `Release` run; a failed platform stops the release before anything is published.

The version change touches `pubspec.yaml`, which CI treats as a full change, so the release
commit builds every platform on `master` too.

## One-time setup (owner of the repository)

### The `release` environment

The signing secrets live in the GitHub environment `release`, which admits only `v*` tags:

```bash
gh api -X PUT repos/{owner}/{repo}/environments/release \
  -F "deployment_branch_policy[protected_branches]=false" \
  -F "deployment_branch_policy[custom_branch_policies]=true"
gh api -X POST repos/{owner}/{repo}/environments/release/deployment-branch-policies \
  -f name='v*' -f type=tag
```

### Android signing secrets

The APK must be signed with the same key as the installed app, or it cannot update it. Set the
four secrets from the keystore (PowerShell; `gh` asks for each value you do not pipe in):

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("<your keystore>.jks")) | gh secret set ANDROID_KEYSTORE_BASE64 --env release
gh secret set ANDROID_KEYSTORE_PASSWORD --env release
gh secret set ANDROID_KEY_ALIAS --env release
gh secret set ANDROID_KEY_PASSWORD --env release
```

`gh secret list --env release` shows the four names when it is done.

### macOS signing and notarization secrets

The macOS job signs the app with a Developer ID Application certificate and notarizes the disk
image with an App Store Connect API key. Five secrets in the `release` environment:

| Secret | Value |
|---|---|
| `MACOS_CERTIFICATE_P12` | base64 of the Developer ID Application certificate and its private key, exported as `.p12` |
| `MACOS_CERTIFICATE_PASSWORD` | the `.p12` export password |
| `NOTARY_API_KEY` | the API key's `.p8` file: its text, or base64 of it |
| `NOTARY_API_KEY_ID` | the key's ID |
| `NOTARY_API_ISSUER` | the issuer ID shown above the keys in App Store Connect → Users and Access → Integrations |

A missing secret fails the release before anything is published.

### Repository protection

`/personal-rules:establish` sets `stage: established` and protects `master` with a ruleset that
requires pull requests and the `CI result` check. Run it after the first CI run on `master` passed.

## iOS: TestFlight by hand

Needs a Mac with Xcode, and a paid Apple Developer account.

1. In App Store Connect, create the app with the bundle ID `dev.rrgmc.midibt.home` (register the ID
   under Certificates, Identifiers & Profiles first if Xcode does not offer it).
2. Put `DEVELOPMENT_TEAM = <team id>` in `local/Signing.xcconfig` (gitignored; both iOS xcconfigs
   include it), so the team ID never lands in a tracked file.
3. On the release tag: `git checkout vX.Y.Z`, then `flutter build ipa --release`.
4. Upload `build/ios/ipa/*.ipa` with the Transporter app (or Xcode → Organizer → Distribute App).
   `ITSAppUsesNonExemptEncryption` is `false` in `Info.plist`, so there is no export compliance
   question.
5. In App Store Connect → TestFlight, add the build to an internal testing group; the iPad installs
   it from the TestFlight app.

Later: an App Store Connect API key in the `release` environment and a release job that uploads
the build.
