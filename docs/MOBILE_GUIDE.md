# Mobile Guide (Phase 2 contract)

> **Status: P2-T08 shipped, the rest is a contract.** The Expo app was seeded in `P2-T08` (auth,
> biometrics, assigned work, item detail) and grows in `P2-T09` (writes + offline queue), `P2-T10`
> (chat, push, deep-link routing) and `P2-T11` (remote timer stop). This page fixes the behaviour and
> the API surface so backend and UI do not drift; update it with actual screens and evidence as
> those tasks land. Security review: [`SECURITY_REVIEW_P2.md`](SECURITY_REVIEW_P2.md).

## 1. Scope

> **Shipped in `P2-T08`**: sign-in + MFA, biometric unlock, SecureStore tokens, `My day`,
> `My work`, item detail, profile/sign-out, `neatsprint://` scheme (ADR-036). Still contract-only:
> writes/offline queue (`P2-T09`), chat/push/deep-link routing (`P2-T10`), remote timer stop
> (`P2-T11`).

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

## 3. API surface the client uses

| Screen / action | Endpoint |
| :--- | :--- |
| Sign in / MFA / refresh / logout | `POST /auth/login`, `/auth/login/mfa`, `/auth/refresh`, `/auth/logout` |
| Profile and permissions | `GET /auth/me` |
| My day | `GET /tasks/my-day` |
| Assigned items | Assigned items from `/tasks/my-day`; project lists via `GET /tasks/projects` + `/tasks/projects/{id}/backlog` |
| Item detail | `GET /tasks/backlog/{id}`, comments, attachments as needed |
| Status update | `POST /tasks/backlog/{id}/transition` with `{ status, reason? }` |
| Manual time | `POST /work/entries` |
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

The phone is read-mostly and can lose connectivity; writes must never double-apply.

- Queue status changes and manual time locally with a **client-generated UUIDv7** and the time it
  happened. On reconnect, flush in order and keep the server response as the source of truth.
- Worklog batches use `POST /work/sync` with an `Idempotency-Key`; a replayed batch returns the same
  result. Manual entries use `POST /work/entries`.
- Retry network errors and `5xx`/`429` with backoff. Do **not** retry `4xx` except `408`/`429`; show
  the server's message and keep the item in the queue as failed.
- The UI shows a single "Offline — changes will sync" banner plus per-item pending state. Never show
  a write as saved before the server confirms it.
- Chat is online-only in Phase 2; failed sends keep the draft and show an inline error.

## 5. Push and deep links

- Register the device token after login and on every app start (tokens rotate): `POST
  /iam/me/push-tokens` with provider/platform/device name. Removing a device calls `DELETE
  /iam/me/push-tokens/{id}` on sign-out.
- Notification types follow the workspace catalogue (assignment, mention, invitation, sprint
  start/end). Security mail is email-only and cannot be muted.
- Tapping a notification opens the related item, channel or notification list. Deep links use the
  registered `neatsprint://` scheme (ADR-036): ids only, never tokens, and the target screen calls
  the API so tenant/team access is enforced server-side. HTTPS universal links wait for the
  production domain. Route handling is implemented in `P2-T10`.
- Provider sends (FCM/APNs) are added in `P2-T10`; the registry already stores destinations.

## 6. Security rules

- TLS only; certificate pinning is optional and decided in `P2-T19`.
- No tokens, message bodies or item text in logs, crash reports or screenshots.
- Biometric unlock gates access to the stored refresh token, not a separate PIN.
- The app never displays screenshots or monitoring pixels; that stays on the desktop.
- Sign-out clears the secure store, the offline queue and the cached user data.
- API errors are rendered as the server's problem detail; do not invent permission checks client-side
  (hide controls for UX, but rely on the API to deny).

## 7. Open items for `P2-T09…T11`

- Final screen-by-screen copy and states (loading/empty/error) against `UI_UX_DESIGN.md` — the
  read screens in `P2-T08` use the token palette and plain problem details.
- Deep-link route handling and HTTPS universal/app links (`P2-T10`).
- Remote timer stop semantics when the desktop is offline (queue vs fail).
- Push provider credentials and app-store identifiers (`P2-T13`, `P2-T20`).
