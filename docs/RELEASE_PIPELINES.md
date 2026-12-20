# Release Pipelines (`P2-T13`)

How each client is built and released. Service images are covered by `DEVOPS.md` §2.4; this page
covers the **mobile app** and the end-to-end checks that gate a release.

> **Status**: pipelines are configured and validated in CI. Signed builds, store submission and
> public URLs stay blocked until the owner provisions an Expo account, the Play Console ($25) and
> the Apple Developer Program ($99/yr) and legal publishes the policy pages (`P2-T20`).

## 1. Versioning

| Field | Owner | Rule |
| :--- | :--- | :--- |
| `version` (marketing) | `package.json` + `app.json` | Semver; the two files must match (`npm run version:check`) |
| Android `versionCode` | EAS (`appVersionSource: remote`) | `autoIncrement` in the production profile |
| iOS `buildNumber` | EAS | Same |

`npm run version:check` also pins the identifiers a release cannot change silently: slug
(`neatsprint`), scheme (`neatsprint`), Android package and iOS bundle id
(`com.neatsprint.app`). `RELEASE_STRICT=1` additionally requires the EAS project id, so a release
build cannot run before `eas init`.

## 2. EAS profiles (`services/neatsprint-mobile/eas.json`)

| Profile | Use | Output |
| :--- | :--- | :--- |
| `preview` | Device testing, push verification, QA | Internal APK (Android), ad-hoc iOS |
| `production` | Store binaries | AAB (Android), App Store build, versions auto-incremented |

`preview` sets `EXPO_PUBLIC_ALLOW_HTTP=1`. `app.config.js` then adds the local manifest plugin
`plugins/with-cleartext.js`, which sets `android:usesCleartextTraffic="true"` (SDK 58 has no
first-class app-config key for it). This is what lets a preview build reach the Compose gateway at
`http://localhost:8000` through adb reverse. **Production builds keep Android's secure default
(cleartext off) and must point `EXPO_PUBLIC_API_URL` at the HTTPS API.** A release build against a
plain-HTTP URL fails with "Cannot reach NeatSprint" — that is the platform working as intended.

## 3. One-time owner setup

1. Create an Expo account and run `npx eas-cli login`, then `npx eas-cli init` inside
   `services/neatsprint-mobile`. This writes `extra.eas.projectId` into `app.json`; commit it.
2. Create an Expo **access token** (build + submit scope) and store it as the `EXPO_TOKEN` secret in
   `neatsprint/neatsprint-mobile` (and in the platform repo if a release is triggered there).
3. EAS generates and holds the Android keystore on the first production build. Read the release
   **SHA-1** with `npx eas-cli credentials` — `P2-T24` binds the Google Android OAuth client to it.

### Android signing fingerprint (recorded 2026-12-10)

The first EAS preview build (`ac0a8dc7`, app version `0.1.0`, build `1`, commit `b3dc9f5`) is signed
with the project keystore. Its certificate fingerprint, which the Google Android OAuth client must
carry (`P2-T24`):

```
SHA-1:   DE:B8:CE:82:0D:EA:18:3D:D9:33:FB:56:55:63:C2:96:C6:3B:28:03
SHA-256: 34:15:ED:30:56:BE:6E:C7:A3:BF:92:74:BF:BA:EF:23:38:2A:FB:DF:F8:4D:9C:FC:77:E3:E8:6F:8D:F1:6C:17
```

Re-derive it from any built APK with the Android build tools:

```bash
apksigner verify --print-certs path/to/app.apk
```

If Play App Signing is enabled at `P2-T20`, the Play console shows a **second** (app signing) SHA-1;
add both to the Google OAuth client, because Play re-signs the uploaded bundle.
4. Apple: add the App Store Connect API key to EAS when the developer account exists.

## 4. Build a preview (also the build where push is verified)

```bash
cd services/neatsprint-mobile
npx eas-cli build --profile preview --platform android
```

The APK is installed on the test device; this is the build used to verify FCM push delivery, since
Expo Go cannot receive remote pushes (ADR-039).

## 5. Release workflow (`.github/workflows/release.yml`)

Manual `workflow_dispatch` with three inputs: profile (`preview`/`production`), platform
(`android`/`ios`/`all`) and `submit`. It fails fast with a clear message when `EXPO_TOKEN` is absent,
runs `version:check` in strict mode, builds with `eas build --non-interactive`, and only submits when
`submit` is true **and** the profile is `production`.

## 6. Submission checklist (`P2-T20`)

- [ ] Expo account, `EXPO_TOKEN`, EAS project id committed.
- [ ] Play Console account; app created; data-safety answers from `store/android/`.
- [ ] Apple Developer Program; app record; privacy answers from `store/ios/`.
- [ ] Legal: privacy policy, terms and support URLs published and pasted into both listings.
- [ ] Graphics: icon, feature graphic, phone/tablet screenshots from the branded assets.
- [ ] Demo account confirmed (seeded owner) and written into the review notes.
- [ ] Production build green on both platforms; versions incremented by EAS.
- [ ] Internal track first, then staged rollout; halt rollout on a block-level defect.

## 7. End-to-end checks

| Client | Check | Where |
| :--- | :--- | :--- |
| Web | Playwright critical journeys (auth, board, chat, admin, GitHub) | `e2e` workflow |
| Mobile | Unit tests + Android bundle export | mobile `ci` workflow |
| Mobile | Maestro smoke: sign in → Home → My work → Chat → Notifications → sign out | `maestro/smoke.yaml` |
| Mobile | Device checklist: biometrics, offline queue, push tap, remote timer stop | `services/neatsprint-mobile/README.md` |
| Desktop | Manual/UAT checklist incl. remote suspend/wipe and phone-initiated stop | `docs/UAT.md`, `DESKTOP_AGENT_DEBUG.md` |
| Services | Contract drift, compose config, secret scan, submodule pins | `platform-ci` |

Maestro runs on an emulator or USB device against a preview build:

```bash
maestro test -e DEMO_EMAIL=owner@acme-labs.com -e DEMO_PASSWORD='NeatSprint!2026' maestro/smoke.yaml
```

Prerequisites: Maestro CLI (`brew install maestro` on macOS; on Windows download `maestro.zip` from
the [releases page](https://github.com/mobile-dev-inc/maestro/releases), unpack it to
`%USERPROFILE%\.maestro` and add `%USERPROFILE%\.maestro\bin` to `PATH`), a JDK 11+, the phone over
USB with `adb reverse tcp:8000 tcp:8000`, and the app **not** signed in (the flow starts with
`clearState: true`). The flow addresses the tabs by test id (`tab-home`, `tab-work`, `tab-chat`,
`tab-profile`) because the visible "Home" label also matches Android's system home button.

On MIUI/HyperOS the CLI's own `adb install` of its driver is refused with
`INSTALL_FAILED_USER_RESTRICTED`. It writes the APK to `%TEMP%\maestro-app<id>.apk` before trying;
push that file and install it from the device shell once, then rerun:

```bash
adb push "$TEMP/maestro-app*.apk" /data/local/tmp/maestro-driver.apk
adb shell pm install -r /data/local/tmp/maestro-driver.apk
```

It is not wired into CI yet: a hosted Android emulator plus Maestro adds roughly ten minutes and a
new runner image, which is not worth it before the first store build. Run it as the release gate
and rerun it at `P2-T21`.

## 8. Desktop signing and integrity (ADR-049, ADR-051)

- **Production code signing is deferred** by owner decision ADR-051 (2026-12-20): Windows
  Authenticode and macOS Developer ID/notarisation are not configured yet; development/unsigned
  artifacts are for testing only, not official signed releases. `IMP-AGT-05` and `IMP-AGT-05b`
  remain open until the owner approves certificate budget/credentials.
- **Update signing** stays Ed25519 (minisign) via `TAURI_SIGNING_PRIVATE_KEY`/`..._PASSWORD`;
  unsigned releases must not be presented as official.
- **Signed resource manifest**: `services/neatsprint-desktop/src-tauri/build.rs` hashes files in
  `src-tauri/resources/` into `manifest.json` and signs it with `INTEGRITY_SIGNING_KEY` (base64
  32-byte Ed25519 seed) when that CI secret is present. The matching public key is embedded; the
  agent verifies the signature and resource hashes at startup and every five minutes in an
  in-process best-effort watchdog, exposing `integrity_status` to signed-in diagnostics. Without
  the secret a build reports `UNSIGNED_DEV`.
- **Limits**: this check and watchdog are defense-in-depth only. A local administrator can patch
  the binary/resources or remove the watchdog; they are not tamper-proof controls. No private
  signing key is stored in the agent or repository.

## 8. Rollback

- **Store**: halt the staged rollout; the previous version stays available. No OTA channel exists,
  so there is no silent rollback path.
- **Backend**: roll forward with a new image; migrations are forward-only (`DEVOPS.md`).
- **Kill switches**: push delivery can be disabled by setting `PUSH_ENABLED=false` and restarting
  IAM; the gateway can stop routing a path if a client misbehaves.
