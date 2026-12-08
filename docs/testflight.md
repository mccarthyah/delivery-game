# Building for iOS and uploading to TestFlight

The `iOS → TestFlight` workflow (`.github/workflows/ios-testflight.yml`) builds a
signed `.ipa` on a GitHub macOS runner and uploads it to App Store Connect.

Signing is **manual**. You provide a distribution certificate and an App Store
distribution provisioning profile as secrets. The workflow never passes
`-allowProvisioningUpdates`, so it cannot quietly fall back to Xcode's
cloud-managed signing.

> **Status:** working end to end. A signed `.ipa` is built and uploaded to
> App Store Connect (run 10, commit `472d42c`, build 17, version 0.1.0).

Three issues had to be fixed before the build worked, all now guarded:

| Problem | Fix |
| --- | --- |
| Bundle ID typo (`11t03` vs `11to3`) | Corrected to match the profile |
| Template installed to the Linux path | `~/Library/Application Support/Godot/...` |
| ETC2/ASTC import disabled | `rendering/textures/vram_compression/import_etc2_astc=true` |

## When it runs

| Trigger | Uploads? |
| --- | --- |
| Push a tag matching `v*` (e.g. `v0.2.0`) | Yes |
| Manual run, `dry_run` left on (the default) | No — builds and validates, then discards the `.ipa` |
| Manual run, `dry_run` turned off | Yes |

A manual run defaults to a dry run on purpose: the first build on a new signing
setup should not publish anything. A dry run builds and validates up to (but not
including) the upload, and then discards the `.ipa` — nothing is published and
nothing is retained.

## Values already configured

These are not secret and live in the repository:

| Setting | Value | Where |
| --- | --- | --- |
| Team ID | `9DYUUE6Y85` | `export_presets.cfg` and the workflow |
| Bundle identifier | `top.velocedigital.11to3` | `export_presets.cfg` |
| Minimum iOS | `15.0` | `export_presets.cfg` (Godot 4.7.2's floor) |

## Secrets to add

Only **three** signing values plus the API key are needed. Add them under
**Settings → Secrets and variables → Actions → New repository secret**.

> **Secrets, not variables.** Secrets and variables are separate namespaces, and
> a value added as a *variable* will not be found by `secrets.*`. If you already
> added something under one of the alternative names, the workflow accepts
> several names for each value, so no renaming is needed — see the table.

| Secret | What it holds | Also accepted |
| --- | --- | --- |
| `IOS_DIST_CERT_P12` | Base64 of a `.p12` containing the **Apple Distribution** certificate *and its private key*. | — |
| `IOS_DIST_CERT_PASSWORD` | The password you set when exporting that `.p12`. | — |
| `IOS_PROVISIONING_PROFILE` | Base64 of the `.mobileprovision` file. | — |
| API private key | The full text of `AuthKey_B9WMC98XA4.p8`, including the BEGIN/END lines. | `ASC_PRIVATE_KEY`, `APP_STORE_CONNECT_API_KEY`, `ASC_KEY_CONTENT` |

The Team ID, issuer ID and key ID are already supplied (see above); the workflow
also looks them up under `APPLE_TEAM_ID` / `APP_STORE_CONNECT_ISSUER_ID` /
`APP_STORE_CONNECT_KEY_ID` as secrets or variables, and prints which names it
found, so a mis-filed value is easy to spot.

The Team ID is visible at
[developer.apple.com → Membership details](https://developer.apple.com/account/#/membership).

### Creating the base64 values

On macOS:

```sh
base64 -i certificate.p12 | pbcopy          # paste into IOS_DIST_CERT_P12
base64 -i profile.mobileprovision | pbcopy  # paste into IOS_PROVISIONING_PROFILE
```

On Linux:

```sh
base64 -w0 certificate.p12                   # no trailing newline is fine
base64 -w0 profile.mobileprovision
```

### Creating the certificate `.p12`

In **Keychain Access**, find the *Apple Distribution: Your Name (TEAMID)*
certificate, expand it and confirm a private key is nested underneath, then
right-click the certificate → **Export Items…** → format **Personal Information
Exchange (.p12)**, and set a password.

Exporting only a `.cer` will not work — the private key must be included, or
`codesign` cannot sign. The workflow checks for this and stops with an explicit
message.

### Creating the App Store Connect API key

**App Store Connect → Users and Access → Integrations → App Store Connect API →
Team Keys**, generate a key with the **App Manager** role (or Admin). The `.p8`
can only be downloaded once — store it before closing the page.

## Preparing the provisioning profile

The profile must be an **App Store distribution** profile:

- Created from an App ID whose bundle identifier matches `IOS_BUNDLE_ID`.
- Contains the Apple Distribution certificate you exported.
- Created **after** the App Store record for the app exists, so it isn't tied to
  a specific device set.

Ad Hoc and Development profiles are rejected by TestFlight. The workflow inspects
the profile before building: it fails outright if `get-task-allow` is `true`
(a Development profile) and warns if the profile lists `ProvisionedDevices`
(typical of Ad Hoc) — flagged early rather than after a ten-minute archive.

## What the workflow does

1. Verifies the runner has Xcode and checks every required value is present,
   listing which secret names it resolved.
2. Installs Godot 4.7.2 for macOS and the iOS export template into
   `~/.local/share/godot/export_templates/4.7.2.stable/ios.zip`.
3. Creates a **temporary keychain** in `$RUNNER_TEMP`, imports the `.p12`, and
   runs `security set-key-partition-list` so `codesign` can use the key without
   an interactive prompt.
4. Installs the profile to
   `~/Library/MobileDevice/Provisioning Profiles/<UUID>.mobileprovision` and
   cross-checks its team and bundle identifier against the secrets.
5. Fills `IOS_TEAM_ID` / `IOS_BUNDLE_ID` into the `iOS` preset and sets
   `application/export_project_only=true`, then runs the headless test suite
   (**183 checks**) — a build that fails tests is never uploaded.
6. Exports the project. This produces a signed-ready Xcode project but no
   `.ipa`, because Godot's own packaging step hardcodes `-allowProvisioningUpdates`.
7. Runs `xcodebuild archive` and `xcodebuild -exportArchive` itself with
   `CODE_SIGN_STYLE=Manual`, `CODE_SIGN_IDENTITY="Apple Distribution"`,
   `DEVELOPMENT_TEAM`, and both `PROVISIONING_PROFILE_SPECIFIER` and
   `PROVISIONING_PROFILE` set explicitly. `ExportOptions.plist` uses
   `method=app-store` and `signingStyle=manual`.
8. Inspects the `.ipa` — prints the bundle identifier, versions, embedded
   profile name and signing authority — then validates and uploads with `altool`.
9. Deletes the keychain, profile and API key. No artifacts are uploaded: builds
   live in App Store Connect, not in Actions storage.

### Versions and build numbers

`CFBundleShortVersionString` comes from the tag (`v0.2.0` → `0.2.0`), the
`marketing_version` input, or `config/version` in `project.godot`, in that order.
`CFBundleVersion` defaults to the workflow run number, which always increases —
App Store Connect rejects a build number it has already seen for that version.

## The iOS export preset

`export_presets.cfg` now contains a third preset, `iOS` (targets iPhone and iPad,
iOS 13.0 minimum). Its team ID and bundle identifier are committed empty and
filled in at build time, so no account details live in the repository.

## Troubleshooting

| Symptom | Cause |
| --- | --- |
| `No "Apple Distribution" identity found` | The `.p12` holds only a certificate. Re-export it from Keychain Access with the private key. |
| `Profile team (...) does not match` | `IOS_TEAM_ID` is wrong, or the profile is from a different team. |
| `Profile application-identifier is ... but expected ...` | `IOS_BUNDLE_ID` doesn't match the App ID in the profile. |
| `requires a provisioning profile` during archive | The profile isn't installed, or its name doesn't match. Check the `name=` printed by the profile step. |
| Upload fails: `Invalid Provisioning Profile` | The profile is Ad Hoc/Development rather than App Store distribution. |
| Upload fails: duplicate build number | Re-run with a higher `build_number` input. |
| Upload fails: `ITMS-91061`/encryption question | Already handled — `ITSAppUsesNonExemptEncryption` is `false` in the generated `Info.plist`. |
| Build rejected for Xcode version | App Store Connect requires Xcode 26+ for iOS. `macos-latest` currently provides Xcode 26.4.1; the workflow warns if the image regresses. |
| `Cannot export ... due to configuration errors:` with an empty list | `rendering/textures/vram_compression/import_etc2_astc` is not `true`. Godot fails this check without adding a message. The workflow now says so explicitly. |
| `Godot did not produce an .xcodeproj` | The iOS export template is not where Godot looks. On macOS that is `~/Library/Application Support/Godot/export_templates/4.7.2.stable/ios.zip`, **not** `~/.local/share`. |
| `The job was not acquired by Runner of type hosted` | GitHub macOS capacity. Not a code problem — re-run it. |

## Known limitations

- The workflow drives `xcodebuild` manually rather than using Godot's one-click
  packaging, because Godot's step always passes `-allowProvisioningUpdates`.
  That is a deliberate trade: full manual control in exchange for owning the two
  `xcodebuild` invocations.
- Godot 4.7.2 reads the *release* provisioning profile UUID from the `_DEBUG`
  environment variable (an upstream quirk). The workflow sets both.
- Only builds for physical devices (`iphoneos`); no simulator builds.
- The app icon comes from `icon.png` (1024×1024, RGB, no alpha) via
  `application/icon_interpolation`, which Godot uses to generate every size in
  the asset catalogue. The file must stay 1024×1024 and **opaque**: App Store
  Connect rejects a marketing icon that carries an alpha channel, so
  transparency in this file would fail the upload rather than the build.
- `application/signature` (the legacy four-character `CFBundleSignature`) is
  left empty deliberately. Supply one only if App Store Connect asks for it.
- The workflow uses `xcrun altool`, which Apple has marked **deprecated in
  favour of `--upload-package`** for uploads (`notarytool` is for macOS
  notarization only, not iOS uploads). `altool --upload-app` still works; if it
  ever stops, swap it for Transporter's `iTMSTransporter` or `altool
  --upload-package`.

## The web build is the HTML5 export, and nothing else

The published game at https://mccarthyah.github.io/delivery-game/ is produced by
`./godot --export-release "HTML5"`, using the `HTML5` preset in
`export_presets.cfg`. There is no hand-written web version of the game: the only
hand-written web file is `web/index.html`, the custom HTML shell that draws the
load screen around the canvas. `tests/run_tests.gd::_test_html5_export_profile`
pins the preset's name (the literal `--export-release` argument), the shell path,
single-threaded export, and the base renderer.

Facts about the web target worth knowing before changing anything:

- **The renderer is not a free choice on web.** Godot 4 can only target WebGL 2.0
  in the browser, via the Compatibility rendering method. Forward+ and Mobile
  cannot run on the web at all - this is not a setting, and Godot has no WebGPU
  support yet. Effects that need a Forward-class renderer (SSAO, volumetric fog,
  SDFGI, SSR) are therefore unavailable in the browser. `world_env.gd` already
  gates SSAO on `get_current_rendering_method()` for exactly this reason; any
  future post-processing has to do the same rather than assume it will draw.
- **Feature tags resolve differently per platform.** `rendering/renderer/rendering_method`
  is the base setting; `.web` and `.mobile` are per-platform overrides that apply
  only on that platform. A key set for one tag and absent for the other means the
  two builds resolve different renderers from the same project file - worth
  checking whenever a change is meant to affect both.
- **Threaded exports need headers GitHub Pages cannot send.** `variant/thread_support`
  must stay `false`, or the published page fails with "SharedArrayBuffer is not
  defined". This is asserted by the test above.
