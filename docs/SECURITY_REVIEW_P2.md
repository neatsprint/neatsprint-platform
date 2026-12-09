# Phase 2 Security Review — WebSocket Auth & Mobile Storage

Date: 2026-12-09 · Task: `P2-T19` · Scope owner: OpenCade (AI) · Reviewer: Laksiri (approval)

## 1. Scope and method

Reviewed:

- **WebSocket auth path**: `POST /chat/tickets` (ticket minting), `GET /chat/ws` (handshake,
  subscriptions, typing, presence), the gateway `api-chat-ws` router (ADR-030, ADR-034), and the
  chat settings that bound tickets, sockets and presence.
- **Mobile storage**: the Phase 2 contract in [`MOBILE_GUIDE.md`](MOBILE_GUIDE.md) because the Expo
  client is not built yet (`P2-T08…T11`); token storage rules in [`SECURITY.md`](SECURITY.md) §3.2
  and §3.4.
- **Evidence used**: code inspection, the 34 chat unit tests, an 8-assertion live WebSocket check
  (cap, heartbeat, lifetime, malformed frames), the 200-subscriber fan-out benchmark
  ([`CHAT_LOAD_TEST.md`](CHAT_LOAD_TEST.md)), and the chat Playwright journeys.

Findings are `Fixed` (code changed here), `Accepted` (risk understood, compensating control), or
`Open` (must close in a named task).

## 2. WebSocket findings

### WS-01 — A socket outlived token, session and role changes — High — **Fixed**

The ticket carries a permission snapshot and the socket never re-checked the session, so a
deactivated user or a role change only took effect when the client happened to disconnect. Fix: a
socket now has a **maximum lifetime** (`CHAT_WS_MAX_MINUTES`, default **30**). The heartbeat sends
`{"type":"reconnect"}` and closes with `4401`; the client mints a fresh ticket, which re-runs
ForwardAuth and re-reads roles. Revocation therefore lags at most 30 minutes instead of forever.
Evidence: with the cap overridden to one minute, the live check observed `4401` at 60 s.

### WS-02 — Idle sockets fell out of presence — Medium — **Fixed**

Presence values live in a tenant hash with a 120 s TTL, refreshed only when a client sent an
application message. A browser that only reads never did, so its presence entry (and potentially the
whole tenant hash) expired while the socket stayed open. Fix: the heartbeat refreshes the presence
TTL every 30 s (`CHAT_WS_PING_SECONDS`). Evidence: after 35 s idle the live check read a presence TTL
above 100 s; the web E2E still shows the online indicator.

### WS-03 — No per-user connection cap — Medium — **Fixed**

A single account could mint tickets at the gateway limit (600/min) and hold many sockets, exhausting
a container (the fan-out test puts a single-core container at 200–300 comfortable sockets). Fix:
`CHAT_MAX_CONNECTIONS_PER_USER` (default **8**) is enforced from the tenant presence hash before the
socket joins; the ninth connection is closed with `4429`. Evidence: 8 sockets open, the 9th refused.

### WS-04 — Malformed frames crashed the receive loop — Low — **Fixed**

`receive_json()` output was assumed to be an object with `.get`. A JSON array or invalid JSON raised
inside the handler and closed the socket with a server error. Fix: invalid JSON and non-object frames
return `{"type":"error","code":"invalid_message"}` and the socket stays usable. Evidence: both cases
followed by a successful `ping`/`pong`.

### WS-05 — Ticket appears in gateway access logs — Medium — **Accepted (compensating controls)**

Browsers cannot set headers on a WebSocket, so the single-use ticket is passed as
`/chat/ws?ticket=…`, and Traefik's access log records the request path. Controls: the ticket is
random (32 bytes url-safe), stored only as `sha256(ticket)`, valid for **60 s**, consumed with
`GETDEL` so a replay after use fails, and the socket still needs an authenticated `POST
/chat/tickets` to obtain another. Residual risk is a log reader racing a 60-second window. Action
for ops: restrict access-log retention/readers and prefer query-string redaction if the ingress
supports it. No code change here.

### WS-06 — Presence is tenant-wide — Low — **Accepted**

Any signed-in chat user sees the tenant's online user ids and client types, including people outside
their teams. It exposes presence metadata, not channel content or names beyond what IAM shows. It is
treated as workspace presence; if tenants object, scope the presence hash by team in P3.

### WS-07 — No Origin check on the upgrade — Low — **Accepted**

The ticket is the credential and cannot be obtained cross-site: minting requires the session (or a
same-origin BFF call) and the ticket is single-use. Browser same-origin policy and the gateway CORS
list protect the minting call. Revisit only if a browser threat model shows a ticket leak.

### WS-08 — Permission snapshot is stale for the socket's life — Medium — **Reduced / Accepted**

The ticket freezes roles/permissions. WS-01's 30-minute cap bounds staleness; any action that
requires a fresh permission (message writes) is HTTP-only and re-evaluated per request. Accepted.

### Verified without findings

- Message writes are HTTP only, so rate limits, idempotency and RBAC apply uniformly; the socket
  carries live updates, typing and presence.
- `subscribe` checks channel tenant and team membership on every channel; `typing` is ignored unless
  the socket subscribed to that channel.
- Ticket storage is hash-only with `GETDEL`; an unknown/expired ticket closes with `4401`.
- Redis Pub/Sub channels are internal; clients cannot publish.

## 3. Mobile storage findings

The client is built in `P2-T08…T11`; these are review outcomes and mandatory acceptance criteria for
those tasks, not verified runtime behaviour yet.

### MOB-01 — Token storage and biometric gate — **Open (gate for P2-T08)**

Access and refresh tokens must live in **expo-secure-store** (iOS Keychain / Android Keystore),
never `AsyncStorage` or files. Launch requires an OS biometric check before the refresh token is
used; cancellation falls back to the password form, never to a local PIN. Refresh rotation means
only the newest token is persisted; logout clears the store.

### MOB-02 - Offline queue may persist work content in plaintext - **High - Fixed (P2-T09)**

The queue holds item ids, timestamps, durations, status targets and a short comment. `P2-T09` stores
each entry in **SecureStore** (`WHEN_UNLOCKED_THIS_DEVICE_ONLY`) with a chunked index and a
100-entry cap, keeps only API fields, and purges on sign-out, sign-out-everywhere and session expiry
(ADR-037). No AsyncStorage or file is used. Time entries carry a client UUIDv7 and an
`Idempotency-Key`, so retries cannot double-log. Residual: the in-memory read cache is not persisted,
so a cold start without connectivity cannot queue new writes until one successful load.

### MOB-03 — No mobile device binding in Phase 2 — **Medium — Open (decision in P2-T08)**

Desktop uses an Ed25519 device key with signed requests (SECURITY §3.4). The mobile contract
currently relies on SecureStore + refresh rotation + revoke-all. Decide in `P2-T08` whether to add
the device key and `X-Device-ID` proof; if deferred, record it as an ADR with the revoke-all
mitigation rather than leaving it implicit.

### MOB-04 — Deep links must not bypass authorisation — **Medium — Fixed (P2-T10)**

Notification links may open an item, channel or notification. The app must call the API and let it
deny access; it must not trust an id from the link, put tokens in a URL, or cache another tenant's
payload. Validate the resolved object belongs to the signed-in tenant/team before rendering.

**Fixed in `P2-T10`.** `lib/links.ts` accepts only `neatsprint://item|channel|notifications` and web
backlog links carrying `?item=<uuid>`; every id must parse as a UUID, otherwise the target is
`unknown` and the app shows the not-found screen. The target screens (`item/[id]`, `chat/[id]`) fetch
through the normal API, so tenant/team checks stay server-side; a link cannot widen access. Links are
ids only, never tokens; a tap while the app is locked is ignored and the user unlocks first.
`tests/links.test.ts` covers both accepted shapes plus traversal, non-UUID, foreign-host and
`javascript:` inputs (all rejected).

### MOB-05 — Push registry — **Pass**

`POST /iam/me/push-tokens` stores provider/platform/device/last-seen; `GET` never returns the bearer
token, and only the owner can delete. Push credentials are not in the app bundle. From `P2-T10` the
IAM FCM sender reads these rows (`services/push_delivery.py`), never logs the token, and deletes a row
when FCM answers `UNREGISTERED`/404. Delivery is disabled unless `PUSH_ENABLED` and a Firebase service
account are configured.

### MOB-06 — Monitoring pixels stay off mobile — **Pass**

Mobile has no screenshot review or monitoring capture; that scope remains desktop-only, matching the
privacy story.

### MOB-07 — Logs and crash reports — **Open (gate for P2-T08)**

Tokens, message bodies, item text and email addresses must never reach logs or crash reporting.
Add a redaction check to the `P2-T08` acceptance run.

### MOB-08 — Sign-out and remote revoke — **Open (gate for P2-T08)**

Logout must clear SecureStore, the offline queue and cached user data, and call `/auth/logout`.
The web already supports revoke-all; verify a revoked refresh token cannot unlock the app.

## 4. Changes shipped by this review

| Change | Where |
| :--- | :--- |
| 30-minute socket lifetime with `reconnect` + `4401` | chat `ws.py`, `CHAT_WS_MAX_MINUTES` |
| Presence heartbeat every 30 s | chat `ws.py`, `CHAT_WS_PING_SECONDS` |
| Per-user cap of 8 sockets (`4429`) | chat `ws.py`, `CHAT_MAX_CONNECTIONS_PER_USER` |
| Invalid JSON / non-object frames answer `invalid_message` | chat `ws.py` |
| Unit test for the per-user connection count | `tests/test_presence.py` (34 tests) |

## 5. Follow-up — `P2-T08` (2026-12-09)

- **MOB-01** and **MOB-08** closed: tokens live only in SecureStore, the unlock screen requires the
  OS biometric before the refresh token is used, and sign-out/sign-out-everywhere revoke the session
  then wipe tokens and the query cache. Cancelling biometrics falls back to the password form.
- **MOB-03** decided (ADR-035): no mobile device key in Phase 2; rotation, revoke-all and the
  biometric gate are the compensating controls. Revisit in Phase 3.
- **MOB-07** closed: `lib/logging.ts` is allow-listed and `tests/logging.test.ts` asserts that
  tokens, passwords, emails, titles and message bodies are dropped.
- **MOB-02** closed in `P2-T09` (ADR-037): queued writes live in SecureStore with minimum fields,
  a chunked index, a 100-entry cap and purge on sign-out/expiry; time batches carry a client UUIDv7
  and an `Idempotency-Key`.

## 5a. Follow-up — `P2-T10` (2026-12-09)

- **MOB-04** closed: `lib/links.ts` (ADR-036) resolves ids only, fails closed on anything that is not
  a UUID, and the target screens are authorised by the API. Unit tests cover traversal, foreign hosts
  and `javascript:` inputs; live chat/push checks pass (`scripts/chat-smoke.mjs`, 23 assertions).
- Push tokens now have a server-side consumer (ADR-039). Tokens stay bearer secrets: the registry
  never echoes them, `push_delivery` does not log them, and FCM's `UNREGISTERED` answer removes the
  row. Push is off unless `PUSH_ENABLED=true` and a service account is configured.
- Expo Go cannot receive remote pushes (Expo removed that support in SDK 53+), so on-device delivery
  is verified at `P2-T13` with a dev build. The notification handler, tap routing and local
  notification path are covered by unit tests and the manual checklist.
- Device-only steps (Keychain/Keystore, Face ID/fingerprint, Expo Go) remain a manual checklist in
  `services/neatsprint-mobile/README.md`; rerun them at `P2-T21`.
- Android API 36 emulator evidence: live sign-in, Home/My work/detail/Profile, force-stop → unlock
  with the persisted SecureStore session, password fallback, and sign-out → force-stop → password
  form. Biometric enrolment was unavailable on the emulator.

## 6. Sign-off

- WebSocket review: **complete**; three fixes verified live and the residual risks above are
  accepted with named compensating controls or ops actions.
- Mobile storage review: **contract complete**; `MOB-04` closed in `P2-T10` (deep-link
  authorisation) and `MOB-01`/`MOB-02`/`MOB-03`/`MOB-07`/`MOB-08` closed in `P2-T08`/`P2-T09`.
  Re-run this section with runtime evidence at the `P2-T21` acceptance pass.
- Public cloud launch remains blocked on legal, not on this review.
