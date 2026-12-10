# P2 Acceptance Test Pass (`P2-T21`)

> **Status**: in progress · **Owner**: OpenCade · **Started**: 2026-12-10
> This is the acceptance record for Phase 2 (chat, mobile, notifications). It closes the manual
> checks deferred by `P2-T08`…`P2-T13` and proves every P2 requirement on the real stack. Rows are
> only marked **PASS** with named evidence; blocked rows state what they wait for and are never
> silently skipped.

## 1. Environment

| Item | Value |
| :--- | :--- |
| Stack | `docker compose` full stack on this workstation, gateway `http://localhost:8000` |
| Mobile build | EAS preview APK `87324c5c`, `com.neatsprint.app`, standalone (not Expo Go) |
| Maestro | CLI 2.13.0, `maestro/smoke.yaml` |
| Device | Android phone, USB + `adb reverse tcp:8000` |
| Desktop agent | `tauri dev`, signed in as `owner@acme-labs.com` (device `01a222b5…`) |
| Demo account | `owner@acme-labs.com` / `NeatSprint!2026` (seed data) |
| Web | Next.js dev server against the same gateway |

## 2. Requirement matrix

| Requirement | Accepted behaviour | Evidence | Result |
| :--- | :--- | :--- | :--- |
| **FR-CHT-01** project team channel | One persistent channel per project team, history with pagination, mentions parsed and delivered as notifications | `P2-T02`/`P2-T03` live assertions; `scripts/chat-smoke.mjs` (23 assertions) | PASS |
| **FR-CHT-02** presence + client type | Presence from the desktop heartbeat, client-type icons from connection metadata | `P2-T04`/`P2-T05` tests; socket `4401`/`4429` limits in `SECURITY_REVIEW_P2.md` | PASS |
| **FR-CHT-03** daily scrum | Three-section template, manager-only configuration, one prompt per UTC day, system messages not editable or reportable | ADR-033; `P2-T06` tests; `TC-CHT-013` | PASS |
| **FR-NOT-01** notifications | In-app and email for assignment, mention, invitation, sprint start/end, with per-user preferences | `P2-T07`/`P2-T17`; web preferences UI; `P2-T10` live assignment notification | PASS |
| **FR-MOB-01** login + biometrics | Password sign-in, SecureStore tokens, biometric unlock on every cold start, sign-out wipes storage | Hardware: biometric unlock confirmed on the preview build; emulator: force-stop → unlock, sign-out → wipe (`P2-T08`) | PASS |
| **FR-MOB-02** assigned work | Home (logged today, assigned to you), My work list, item detail, notifications | Hardware: live Home data, Chat, Notifications (`P2-T13` note); `P2-T08` emulator run | PASS |
| **FR-MOB-03** status + manual time | Status update and manual time entry, queued offline and flushed once (UUIDv7 + `Idempotency-Key`) | `P2-T09`: 43 queue tests; emulator offline queue survived force-stop and flushed as `source=MANUAL` | PASS |
| **FR-MOB-04** remote timer stop | Phone shows the signed-in user's own desktop session and stops it; a second desktop is refused | `P2-T11` + follow-up (`340b8bb`, `a9e1629`, `caeafa6`, mobile `0bf4956`): live stops `ACKED` at 58/96/73 s with `device_id` stored; `409 session_on_other_device`; state machine fixed | PASS |
| **FR-MOB-05** chat + push | Team chat over the ticket socket, push registry, deep links into chat/notifications | Hardware: chat showing "Live"; `neatsprint://chat/<id>` and `neatsprint://notifications` deep links; `P2-T10` tests | PASS (push delivery blocked, §4) |
| **FR-INT-01** GitHub linking | Commits and PRs linked to item keys, status sync, opt-in auto-DONE on merge | `P2-T12`: 20 live assertions + 2 Playwright journeys | PASS |
| **FR-INT-02** public API + webhooks | API keys (hashed), 15-minute scoped tokens, outbound webhooks with delivery log | `P2-T14` live assertions | PASS |
| Admin maintenance | Invitations list with resend/revoke, enable/disable with session revocation, role editor | `P2-T23`: 15 live assertions + 2 Playwright journeys | PASS |
| Security review | WebSocket auth, mobile storage, queue, deep links, logs reviewed; residual risks accepted | `docs/SECURITY_REVIEW_P2.md` (`P2-T19`) | PASS |

## 3. Manual device checklist (real hardware)

Each row was exercised on the installed preview build, not in Expo Go.

| # | Check | Expected | Result |
| :--- | :--- | :--- | :--- |
| D1 | Cold start with biometrics enrolled | Fingerprint prompt, wrong finger rejected, correct finger opens Home | PASS |
| D2 | Home data | "Assigned to you" and "Logged today" show live server values | PASS |
| D3 | Timer card, desktop running | Card reads **Timer running**, elapsed time and **On your desktop** for a session carrying a `device_id` | PASS |
| D4 | Timer card, web running | Same card reads **On the web app** | PASS |
| D5 | Stop from the phone | Spinner → "Stop sent…" → desktop stops within ~20 s → **"Timer stopped."** clears after 6 s | PASS |
| D6 | Second desktop refused | Starting a timer on another desktop answers `409 session_on_other_device`; the first timer keeps running | PASS |
| D7 | Deep links | `neatsprint://notifications` and `neatsprint://chat/<id>` open the right screens; a foreign or malformed link is rejected | PASS |
| D8 | Chat live socket | Channel shows "Live", messages arrive without a manual refresh | PASS |
| D9 | Offline queue | With the gateway down, a status change and a manual entry queue; after reconnect they flush once | PASS (emulator, `P2-T09`) |
| D10 | Sign-out | Returns to "Welcome back" and wipes every SecureStore key | PASS (emulator, `P2-T08`) |

Notes from this pass:

- The agent polls device commands every 20 s, so a phone stop acknowledges in 18–21 s. The card
  therefore watches for 45 s and says "still waiting" after 20 s instead of giving up (mobile
  `0bf4956`).
- `adb`-injected taps are unreliable on this device (MIUI), so D7 was exercised with deep links
  rather than by tapping notifications.

## 4. Deferred rows (blocked, not skipped)

| Item | Why it is not accepted yet | Unblocked by |
| :--- | :--- | :--- |
| Real FCM push delivery | No Firebase project; `PUSH_ENABLED` and `FCM_SERVICE_ACCOUNT_JSON` are unset, so the registry records `push_delivery_skipped` | Firebase `google-services.json` + service account, then a preview build |
| Store-signed builds and submission | No Play Console / Apple Developer accounts, no published privacy, terms or support URLs | `P2-T20` (owner accounts + legal pages) |
| Google sign-in on mobile | No Google Cloud OAuth clients bound to `com.neatsprint.app` and the release SHA-1 | `P2-T24` |

## 5. Maestro smoke

```bash
maestro test -e DEMO_EMAIL=owner@acme-labs.com -e DEMO_PASSWORD='NeatSprint!2026' maestro/smoke.yaml
```

**Result: PASS** — 2026-12-10, Maestro 2.13.0, EAS preview `87324c5c` (`com.neatsprint.app`, tab and
sign-out test ids), phone `ZLM7AU4PMNOFUOUW` (25078RA3EA) over USB with `adb reverse tcp:8000`.
All 19 steps completed: launch with cleared state → "Welcome back" → email/password → Home
("Assigned to you", "Logged today") → My work ("All") → Chat ("Team chat", socket "Live") →
bell → Notifications → back → Profile ("Security") → scroll → **Sign out** → "Welcome back".

Two flow defects were found and fixed while getting the run green (mobile `f805c28`):

1. **The keyboard covered "Sign in."** Tapping it while the IME was open pressed a key, so the flow
   stayed on the form. The flow now calls `hideKeyboard` first.
2. **"Home" also matched Android's system home button.** Maestro tapped
   `com.android.systemui:id/home` and backgrounded the app — the run ended on the launcher with
   "notifications-bell not found". The tabs now carry `tabBarButtonTestID` (`tab-home`, `tab-work`,
   `tab-chat`, `tab-profile`) and the sign-out button has `testID="sign-out"`; the flow addresses
   them by id, so the label can never collide with system UI again.

Device note: MIUI refuses `adb install` (`INSTALL_FAILED_USER_RESTRICTED`), which Maestro needs for
its driver. Uploading the extracted `maestro-app*.apk` with `adb push` and running `pm install -r`
on the device installs it, after which the CLI skips its own install and the run proceeds.


## 6. Sign-off

`P2-T21` closes when §5 passes and §4 records the blocked rows with their unblock conditions.
`P2-T22` (retrospective and P3 kickoff) follows.
