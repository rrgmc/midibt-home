# Releases

A tag `vX.Y.Z` (or `vX.Y.Z-rc.N`, published as a prerelease) starts `.github/workflows/release.yml`:

1. `check`: the tag is a version and its commit is on `master`;
2. `version`: `pubspec.yaml` holds `version: X.Y.Z+N`;
3. `ci`: the full CI (Linux, Windows, macOS, iOS without signing);
4. `android`, `windows`, `macos`, `ios`: build the release files;
5. `publish`: the GitHub release, with the `CHANGELOG.md` section as notes and these files:

| File | What it is |
|---|---|
| `midibt-home-vX.Y.Z-android.apk` | Android, signed with the release key (updates the installed app) |
| `midibt-home-vX.Y.Z-windows-x64-setup.exe` | Windows: Inno Setup installer, per user, no administrator prompt; updates in place |
| `midibt-home-vX.Y.Z-macos-universal.dmg` | macOS: signed with Developer ID and notarized; drag the app to Applications |
| `midibt-home-vX.Y.Z-ios.ipa` | iOS/iPadOS: unsigned; a sideloading tool signs it when it installs it (below) |
| `SHA256SUMS.txt` | checksums of the files above |
| `update.json` | the version, notes and one download per platform, which the app reads to offer an update (below) |

The Windows installer comes from `windows/installer/`: `build.ps1` puts the VC++ runtime next to the
app and compiles `midibt-home.iss` with Inno Setup 6. After `flutter build windows --release`,
`pwsh windows/installer/build.ps1 -Version X.Y.Z` builds it locally into `dist/`. Never change the
`AppId` in the `.iss`: it is how Windows recognises an update.

The app fetches `releases/latest/download/update.json` at start-up, at most once a day (and from
*Check now* in Settings), with the `update_check` package of personal-ai-shared. A newer version
shows a notice with the download for that platform (keys `android`, `windows-x86_64`,
`macos-universal`, `ios`, guessed from the file names above); it never installs anything itself.
Prereleases are never `latest`, so they never reach it. Keep the file names: a new name that the
guess misses needs an `update-assets` line in `publish`.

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

## iOS: the unsigned .ipa

The release's `.ipa` is built with `flutter build ios --release --no-codesign` and is not signed,
so it needs no Apple secret. To install it, a sideloading tool (Sideloadly, AltStore) signs it with
your Apple ID and the bundle ID `dev.rrgmc.midibt.home`. For a build from a Mac instead, put
`DEVELOPMENT_TEAM = <team id>` in `local/Signing.xcconfig` (gitignored) and run from Xcode.
