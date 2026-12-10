# Mobile Guide (Phase 2 contract)

> **Status: P2-T08 shipped, the rest is a contract.** The Expo app was seeded in `P2-T08` (auth,
> biometrics, assigned work, item detail) and grows in `P2-T09` (writes + offline queue), `P2-T10`
> (chat, push, deep-link routing) and `P2-T11` (remote timer stop). This page fixes the behaviour and
> the API surface so backend and UI do not drift; update it with actual screens and evidence as
> those tasks land. Security review: [`SECURITY_REVIEW_P2.md`](SECURITY_REVIEW_P2.md).

## 1. Scope

> **Shipped in `P2-T08`**: sign-in + MFA, biometric unlock, SecureStore tokens, `My day`,
> `My work`, item detail, profile/sign-out, `neatsprint://` scheme (ADR-036).
> **Shipped in `P2-T09`**: status moves, manual time, encrypted offline queue with retry/backoff and
> the sync banner (ADR-037).
> **Shipped in `P2-T10`**: chat over the ticket socket, in-app notifications, push-token
> registration and deep-link routing (ADR-039, MOB-04 closed).
> **Shipped in `P2-T11`**: the Home timer card and remote stop through a `STOP_TIMER` device command
> (ADR-040). On-device push delivery still needs a dev build (`P2-T13`).

| Requirement | Delivered capability |
| :--- | :--- |
| `FR-MOB-01` | Sign in, MFA challenge, biometric unlock, tokens in the OS secure store |
| `FR-MOB-02` | My day, assigned items, item detail, notifications |
| `FR-MOB-03` | Status update and manual time (the only writes) |
| `FR-MOB-04` | Stop the user's running timer from the phone (`P2-T11`) |
| `FR-MOB-05` | Team chat, presence with the mobile client icon, push notifications, deep links |

Screens follow [`UI_UX_DESIGN.md`](UI_UX_DESIGN.md) §9: Sign in, Home (my day), My work, Timer
remote, Notifications, Chat, Profile. Read-first: no screenshot review, no project administration,
no report exports on mobile.

Client stack: **Expo (React Native) + TypeScript**, same API as web and desktop through the gateway.

## 2. Authentication and storage

1. `POST /auth/login` with email/password. If the account has MFA, the response is a challenge and
   the app calls `POST /auth/login/mfa` with a TOTP or recovery code.
2. Store the access and refresh tokens in **expo-secure-store** (iOS Keychain / Android Keystore).
   Never `AsyncStorage`, never a file, never logs.
3. On launch, require a biometric check (`expo-local-authentication`) before using the refresh
   token. If biometrics are unavailable or the user cancels, fall back to the password form.
4. Refresh with `POST /auth/refresh`; refresh tokens rotate on every use and reuse revokes the
   family, so persist only the newest token.
5. `POST /auth/logout` revokes the current session; **Sign out everywhere** uses
   `/auth/logout-all`. Removing the app must clear the secure store.

The access token is a normal 15-minute bearer token. Mobile is **refresh-token-only in Phase 2**:
by ADR-035 it does not register a device key, relying instead on SecureStore, the biometric gate,
refresh rotation with reuse revocation, `/auth/logout-all` and session revocation. Revisit device
binding in Phase 3 if an enterprise buyer requires it (the desktop agent remains device-bound).

**Google sign-in** is not in the current build: the phone app signs in with email/password + TOTP
only, so an account provisioned through Google with no password (in the demo tenant,
`laksiriben@gmail.com`) cannot sign in on mobile yet. `P2-T24` (ADR-038) adds **Continue with
Google** after the `P2-T13` release signing exists and before store submission: the app obtains a
Google ID token and calls the existing `POST /auth/social/google`, then follows the same session,
biometric and MFA path described above. It is blocked on owner-provisioned Google Cloud OAuth
clients (Android package `com.neatsprint.app` + release SHA-1, iOS bundle ID, optional Web client
for Expo Go).

## 3. API surface the client uses

| Screen / action | Endpoint |
| :--- | :--- |
| Sign in / MFA / refresh / logout | `POST /auth/login`, `/auth/login/mfa`, `/auth/refresh`, `/auth/logout` |
| Profile and permissions | `GET /auth/me` |
| My day | `GET /tasks/my-day` |
| Assigned items | Assigned items from `/tasks/my-day`; project lists via `GET /tasks/projects` + `/tasks/projects/{id}/backlog` |
| Item detail | `GET /tasks/backlog/{id}`, comments, attachments as needed |
| Status update | `POST /tasks/backlog/{id}/transition` with `{ status, reason? }` |
| Manual time | `POST /work/entries` (the client uses `/work/sync` for replay-safe queued writes) |
| Today's timer | `GET /work/current`, `GET /work/today` |
| Stop the timer | `POST /work/stop` (P2-T11 may add a desktop-targeted command; the stop endpoint is the baseline) |
| Offline work flush | `POST /work/sync` with `Idempotency-Key` |
| Notifications | `GET /iam/notifications`, `POST /iam/notifications/{id}/read`, `/read-all` |
| Push registration | `POST /iam/me/push-tokens` (`provider` `FCM`/`APNS`, `platform` `ANDROID`/`IOS`) |
| Chat history / send | `GET/POST /chat/channels/{id}/messages` |
| Chat live | `POST /chat/tickets` with `{ "client": "MOBILE" }`, then `GET /chat/ws?ticket=…` |
| Daily scrum | `POST /chat/channels/{id}/standup` |

Chat reuses the shared contract: team membership is checked server-side, presence shows the phone
icon, and the daily-scrum drawer posts the same three-section template as web.

## 4. Offline behaviour

The phone is read-mostly and can lose connectivity; writes must never double-apply. Implemented in
`P2-T09` (ADR-037).

- **Timer remote** (`P2-T11`, ADR-040): Home shows **only the signed-in user's own session** from
  `GET /work/current` with elapsed time and where it runs. **Stop timer** calls
  `POST /work/timer/stop-remote`, which queues a `STOP_TIMER` device command for the desktop that
  owns the session; the agent stops within 20 seconds and records the entry with its idle segments.
  A web-started timer (`409 no_device`) or a revoked device (`409 device_not_found`) is stopped
  server-side with `POST /work/stop`. The card polls for 20 seconds and then says the desktop is
  offline — it never fakes a stop. A timer whose desktop never reconnects is stopped manually from
  the agent when it returns. A user can run a timer on **one desktop at a time**: a second desktop
  is refused (`409 session_on_other_device`) until the first timer is stopped.
- Status changes and manual time enter an **encrypted queue** in SecureStore: one key per entry plus
  a chunked index, minimum fields (ids, timestamps, duration, comment, status), capped at 100
  entries, purged on sign-out, sign-out-everywhere and session expiry. AsyncStorage and files are
  never used.
- Every queued write carries a **client-generated UUIDv7** and its queue time. Time entries batch to
  `POST /work/sync` with an `Idempotency-Key`, so a replayed batch returns the same result and a lost
  response cannot double-log time. Status changes post to `POST /tasks/backlog/{id}/transition`; a
  repeated change is a server-side no-op.
- Retry network errors, `408`, `429` and `5xx` with the desktop ladder: 30 s, 2 m, 10 m, 30 m, then
  hourly. Do **not** auto-retry other `4xx`: mark the entry failed, keep the server's message and
  let the user Retry or Discard.
- The UI shows one banner on every signed-in screen — "Offline — N changes will sync", "Syncing N
  changes…" or "N changes could not be saved" — with Sync now, plus a queue panel in Profile. Never
  show a write as saved before the server confirms it; item detail says "Moving to X. It will sync
  automatically."
- When an item refresh fails, the last loaded copy stays visible with an offline note so a change can
  still be queued. The read cache is in memory: after a cold start without connectivity the user
  needs one successful load before queueing new writes (a persisted read cache is deferred).
- Chat is **live over the ticket WebSocket** (`P2-T10`): `POST /chat/tickets` with `client=MOBILE`
  mints a single-use ticket, the socket subscribes per channel and reconnects with exponential
  backoff (250 ms → 30 s, jitter) because the server closes over-age sockets with `4401` after a
  `reconnect` frame. History pages use `?before=<message id>`; sends carry a client UUIDv7 so a
  retry is idempotent. Edits and deletions arrive on the socket; a deleted message stays as
  "Message deleted". If the socket is down the thread still loads over REST and shows "Offline".

## 5. Push and deep links

- Register the **device** token after login and on every app start (tokens rotate): `POST
  /iam/me/push-tokens` with `provider` `FCM` (Android) or `APNS` (iOS), `platform`, and a device
  name. Only the newest token is kept per device; `DELETE /iam/me/push-tokens/{id}` runs on
  sign-out before the session is cleared. The token lives in SecureStore and is never logged.
- Notification types follow the workspace catalogue (assignment, mention, invitation, sprint
  start/end). Security mail is email-only and cannot be muted.
- Tapping a notification opens the related item, channel or notification list. Deep links use the
  registered `neatsprint://` scheme (ADR-036): **ids only**, never tokens, and the target screen
  calls the API so tenant/team access is enforced server-side. Accepted shapes:
  `neatsprint://item/<uuid>`, `neatsprint://channel/<uuid>`, `neatsprint://notifications`, plus web
  backlog links carrying `?item=<uuid>`. Anything that is not a UUID resolves to the not-found
  screen (MOB-04). A tap while the app is locked is ignored; unlock first. HTTPS universal links
  wait for the production domain.
- IAM sends with **FCM HTTP v1** (`P2-T10`, ADR-039) and is disabled unless `PUSH_ENABLED=true`
  and `FCM_SERVICE_ACCOUNT_JSON` are set; without them the event consumer logs
  `push_delivery_skipped reason=disabled`. FCM `UNREGISTERED`/404 removes the stale row. APNs
  delivery is wired with the iOS release build in `P2-T13`.
- Expo Go cannot receive remote pushes (Expo removed that support in SDK 53+), so on-device push
  evidence is collected on a development/standalone build. Local notifications still work there for
  routing checks.

## 6. Security rules

- TLS only; certificate pinning is optional and decided in `P2-T19`.
- No tokens, message bodies or item text in logs, crash reports or screenshots.
- Biometric unlock gates access to the stored refresh token, not a separate PIN.
- The app never displays screenshots or monitoring pixels; that stays on the desktop.
- Sign-out clears the secure store, the offline queue and the cached user data.
- API errors are rendered as the server's problem detail; do not invent permission checks client-side
  (hide controls for UX, but rely on the API to deny).

## 7. Open items for `P2-T10…T11`

- Final screen-by-screen copy and states (loading/empty/error) against `UI_UX_DESIGN.md` — the
  read screens in `P2-T08` use the token palette and plain problem details.
- A persisted read cache so a cold start without connectivity can still browse and queue writes
  (the `P2-T09` queue is encrypted and persists; React Query's read cache is memory-only).
- Chat is online-only for sending: a failed send keeps the draft and shows an inline error.
- Remote timer stop semantics when the desktop is offline (queue vs fail) - `P2-T11`.
- HTTPS universal links after the production domain exists; today only `neatsprint://`.
- A preview build reaches the dev gateway over `http://localhost:8000` through adb reverse; the
  `preview` EAS profile opts into cleartext (`EXPO_PUBLIC_ALLOW_HTTP=1`), while production builds
  keep cleartext off and need an HTTPS `EXPO_PUBLIC_API_URL`.
- Owner-provisioned accounts: Expo (EAS project id + `EXPO_TOKEN`), Google Play, Apple Developer,
  plus legal policy URLs. Build profiles and the submission checklist are ready in
  [`RELEASE_PIPELINES.md`](RELEASE_PIPELINES.md); signed builds start at `P2-T20`.
- On-device push verification and the Maestro smoke run against the `preview` EAS profile
  (`P2-T13`/`P2-T21`), because Expo Go cannot receive remote pushes.
