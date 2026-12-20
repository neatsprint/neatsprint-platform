# NeatSprint — Security & Privacy Model

> **Status**: Approved v1.0 · **Version**: 1.0 · **Last updated**: 2026-11-21
> **Owner**: Laksiri Fernando (approval) · **Author**: OpenCade (AI)
> **Supersedes**: `documents/step8-security-and-privacy-model.md`, `step9`, `step10`, `step11`, `step16`
> **Related**: `ARCHITECTURE.md` §4/§6, `DATA_MODEL.md`, `TEST_PLAN.md`, `DECISIONS.md`

---

## 1. Security Objectives

| Objective | Why it matters | Primary controls |
| :--- | :--- | :--- |
| **Tenant isolation** | One leak destroys the product's credibility | Token-derived tenant, repository scoping, isolation tests |
| **Least privilege** | Employees must not see more than their role allows | Feature permissions, resource-scope checks, deny-by-default |
| **Privacy honesty** | Monitoring is only acceptable if it is transparent and revocable | Privacy window, tombstone audit, personal transparency log |
| **Session integrity** | Stolen tokens must not become stolen accounts | Short-lived JWTs, rotating refresh, device binding, revocation |
| **Data-at-rest safety** | Laptops get lost; storage gets misconfigured | SQLCipher locally, encrypted volumes, KMS envelope for blobs |
| **Auditability** | Compliance and incident response need evidence | Append-only audit log, view audits, AI audit |
| **Supply-chain integrity** | Build pipelines are a prime target | Signed images, SBOM, pinned deps, secret scanning |

**Non-negotiable**: a `403`/`404` must never be turned into data exposure; a "deleted" screenshot
must never be recoverable by any role, including platform operators.

---

## 2. Threat Model (STRIDE)

Scope: public API, gateway, services, web app, desktop agent, storage, CI/CD.
Method: data-flow review per component; threats ranked by impact × likelihood.

| # | Category | Threat | Impact | Mitigation | Verified by |
| :--- | :--- | :--- | :--- | :--- | :--- |
| T-01 | Spoofing | Stolen access token replayed from another machine | Account takeover | Short TTL, device-bound refresh, `X-Device-ID` match, revocation | TC-IAM-012, TC-DSK-017 |
| T-02 | Spoofing | Forged `X-User-ID`/`X-Tenant-ID` headers | Tenant impersonation | Gateway strips inbound headers; services validate JWT via JWKS | TC-IAM-014, TC-SEC-005 |
| T-03 | Tampering | Client alters time entries / durations | Billing fraud | Monotonic client clock, server clamp, anomaly flags, audit | TC-WRK-004, TC-WRK-008 |
| T-04 | Tampering | Modified desktop binary disables monitoring or deletes local captures | False records / missing evidence | Signed updates, server-issued capture leases + signed receipts and gap detection, audited deletion intents, time verification states (ADR-049, planned); production code signing and watchdog/check remain owner/backlog items | TC-DSK-013, TC-AGT-001..008 (planned) |
| T-05 | Repudiation | User denies deleting/viewing a screenshot | Dispute | Append-only audit, deletion audit, view audit | TC-MON-007, TC-MON-015 |
| T-06 | Information disclosure | Cross-tenant IDOR on any resource | Catastrophic leak | Tenant filter helper, 404 for foreign ids, isolation suite | TC-SEC-004..009 |
| T-07 | Information disclosure | Deleted screenshot still retrievable from storage/backup | Privacy breach | Blob delete + tombstone, blobs excluded from backups, embeddings purged | TC-MON-003..005 |
| T-08 | Information disclosure | Manager sees pending (in-window) screenshots | Privacy violation | Pending state, `not_yet_visible` for non-owners | TC-MON-006 |
| T-09 | Information disclosure | Secrets in git, logs, or images | Full compromise | Secret scan, no secrets in env files committed, log scrubbing | CI gates |
| T-10 | Denial of service | Upload flood / auth brute force | Outage | Rate limits per IP/user/device, quotas, body size caps | TC-PERF, TC-IAM-002 |
| T-11 | Elevation of privilege | Member grants themselves a role | Full tenant takeover | Privilege guard, permission required to grant, audit | TC-SEC-003 |
| T-12 | Elevation of privilege | Report query with foreign `team_id` leaks data | Leak | Scoped query builder, 404/empty result | TC-SEC-008 |
| T-13 | Elevation of privilege | AI answers beyond caller permissions | Leak via assistant | On-behalf-of token, intersection of permissions, audit | TS-10 |
| T-14 | Supply chain | Typosquatted dependency / compromised base image | Backdoor | Lockfiles, pinned digests, Trivy, Dependabot, review | CI gates |
| T-15 | Insider | Platform operator reads tenant screenshots | Trust breach | Role separation, break-glass audit, encryption access logged | Audit review |
| T-16 | Physical | Stolen laptop with local DB | Data exposure | SQLCipher, OS-keychain-wrapped key, remote wipe | TC-DSK-007, TC-DSK-012 |
| T-17 | Privacy | Hidden capture (no indicator) | Legal/ethical breach | Mandatory visible indicator + toast; no silent mode in code | Manual checklist |
| T-18 | Availability | Redis loss blocks all auth | Outage | Fail-closed but documented; DB fallback for permissions | TC-REL-002 |

Residual risks accepted for MVP:

- A determined user with admin rights on their own machine can tamper with the agent; heartbeat
  and audit detect it, prevention is out of scope. ADR-049 (proposed) formalises this as a
  **tamper-evident, server-authoritative** model (server-issued capture leases, gap detection,
  audited deletion intents, unverified time labels) and offers a managed-device tier / VDI guidance
  instead of claiming unmanaged endpoints can be made unmodifiable.
- Single-region deployment has a regional outage risk.
- No third-party penetration test before v1.0 (scheduled post-MVP).

### 2.1 M5 hardening review (2026-11-24)

| Area | Finding | Status |
| :--- | :--- | :--- |
| Cross-tenant IDOR | Automated probe created a second tenant and attempted project, item, team, user and time reads | **PASS** — every foreign read returned `404` or an empty scoped result (`scripts/security/cross_tenant_probe.py`) |
| Tenant isolation | Task/Team use PostgreSQL RLS; other services filter `tenant_id` explicitly | Verified in code and probe |
| Auth headers | Gateway strips inbound `X-User-ID`/`X-Tenant-ID`; services verify JWTs via JWKS | Verified |
| Cookies | Access/refresh cookies are `HttpOnly`, `SameSite=Lax`, `Secure` in production, `Cache-Control: no-store` | Verified |
| Rate limits | Gateway applies per-IP auth/public buckets and per-user buckets | Verified in Traefik config |
| Security headers | Gateway and Next.js set nosniff, frame-deny, referrer and CSP headers | Added in M5 |
| Uploads | MIME allow-list, magic-byte sniffing, 25 MB cap, dedupe hash, quota; ClamAV INSTREAM scanner fails closed | **PASS** — EICAR `422 malware_detected`; scanner down `503 dependency_unavailable` |
| Screenshot deletion | Blob delete + tombstone + audit + view log | Verified live |
| Desktop agent | Device binding and SQLCipher store verified (Ed25519 in keychain, per-request proofs, Argon2id-wrapped DB key, plain SQLite cannot read the file); captures AES-256-GCM encrypted before disk and uploaded for server-side KMS encryption; live timer sessions mirrored; signed updater verified; remote wipe destroys keys and local data; crash reports opt-in and scrubbed | **Partial (M3-T23..T42)** |
| Dependency/container scans | Dependabot, CodeQL and Trivy 0.69.3 on every image | **PASS** — 0 high/critical across 10 images (`docs/SBOM.md`) |
| Login lockout | Redis counter, 5 failures / 15 minutes, shared across IAM replicas | **PASS** — `429 account_locked` verified |
| Secrets | No secrets in git; `.env` ignored; rotation runbook added | Verified |

Open M5 security work: desktop-agent verification (ADR-019) and the staging/UAT gates.

---

## 3. Authentication

### 3.1 Password authentication

- **Argon2id** with parameters `m=64MB, t=3, p=4` (tuned to ~250 ms on target hardware).
- Minimum 10 characters; breached-password check (k-anonymity API or bundled list) at registration
  and reset.
- Login responses are uniform ("Invalid email or password") with constant-time comparison.
- Progressive lockout: 5 failures → 15 min per account+IP pair, audited; no account enumeration.
- Password change invalidates all other sessions.
- **Global email uniqueness (ADR-012)**: an email identifies exactly one account in one tenant, so
  login needs no workspace selector. Inviting an email that already exists elsewhere returns a
  neutral `409 email_unavailable`; the API never discloses which tenant holds it.

### 3.2 Tokens

| Token | Format | Lifetime | Storage | Notes |
| :--- | :--- | :--- | :--- | :--- |
| Access | RS256 JWT | 15 min | Web: httpOnly cookie via BFF; Desktop: memory only; Mobile: SecureStore | Never `localStorage` |
| Refresh | Opaque or JWT, hashed at rest | 7 days | Web: httpOnly cookie; Desktop: OS keychain, discarded at startup; Mobile: SecureStore | Rotated every use; family revoked on reuse |
| Device | Key pair + registered public key | 30 days rolling | Private key in OS keychain/TPM | Requests signed over nonce + method + path + body hash |
| Service | JWT `aud=service:<name>` | 5 min | In-memory | Internal calls only |

**Web session refresh**: the BFF middleware refreshes the access cookie on any navigation or
`/api/session/*` call once it is within 60 seconds of expiry, so a working session lasts the 7-day
refresh lifetime rather than 15 minutes. Refresh tokens rotate on every use and replay revokes the
family, so concurrent refreshes are single-flighted per process and the rotated pair is reused for
30 seconds; a transient IAM/network failure redirects to sign-in without deleting the cookies.
**Desktop**: every launch starts signed out (the stored refresh token is discarded during startup)
and only an explicit sign-in unlocks the timer and background sync.

**Claims**: `iss`, `aud`, `sub`, `tid`, `sid`, `jti`, `roles`, `scope`, `device_id?`, `iat`, `exp`.
**Signing keys**: two active kids during rotation; JWKS published with cache headers; private keys
in KMS/Vault, never on disk.

### 3.3 Social login

- OAuth2 + OIDC with PKCE and `state`/`nonce` validation.
- `email_verified` must be true.
- Linking rules: an existing user with the same verified email may link; otherwise require an
  invitation unless the tenant enables `domain_auto_join`.
- Never auto-join across tenants on a shared email domain without explicit tenant opt-in.

### 3.4 Device binding (desktop/mobile)

Replaces the reference design's CPU-serial/MAC fingerprinting (spoofable and privacy-invasive).

```text
1. Agent generates Ed25519 key pair on first run.
2. Public key registered with IAM; private key stays in OS keychain (TPM-backed where available).
3. Login returns tokens bound to device_id = hash(public_key).
4. Each API call includes X-Device-ID and DPoP-style proof:
     proof = sign(private_key, method + path + sha256(body) + nonce + timestamp)
5. Server verifies signature, timestamp (±60 s), nonce uniqueness, and device status.
6. Revoking a device invalidates refresh tokens and rejects further proofs.
```

Fallback for browsers: no device binding; rely on httpOnly cookies, CSRF protection and refresh
rotation.

### 3.5 Browser-mediated device linking for desktop SSO — *ADR-021*

Allows social-only accounts (Google Sign-In, and future SAML/OIDC) to authenticate the desktop
agent without embedded-webview OAuth or a second Google Cloud OAuth client:

```text
1. Agent loads/creates its OS-keychain Ed25519 key pair, generates a 32-byte random
   code_verifier in memory (never persisted), and sends
   code_challenge = BASE64URL(SHA256(code_verifier)) plus { device_name, platform,
   public_key, agent_version } to POST /auth/device-link/start.
2. IAM creates a 5-minute Redis record keyed by link_id (UUIDv7) and user_code
   (XXXX-XXXX from a 32-char unambiguous alphabet, ~40 bits of entropy). The record
   holds link state only: challenge, public key, fingerprint, device metadata, request
   IP/UA and, after approval, the approving user id. It never holds tokens.
3. Agent opens {WEB_BASE_URL}/device?code=XXXX-XXXX in the system browser (origin checked
   against its configured web base; https only, or http + loopback in development) and
   shows the user_code, fingerprint and expiry. A copy-link fallback covers headless hosts.
4. If the browser has no session, /device redirects to /login?next=/device%3Fcode%3D...
   where the user signs in with Google (or email/password). The `next` parameter is
   validated as a same-origin relative path (`^/[a-zA-Z0-9/_?=&%-]*$`, never `//` or
   `/\`) and preserved across the GIS POST in a short-lived httpOnly cookie.
5. On /device, the signed-in user sees the account and tenant, device name, platform,
   agent version, key fingerprint, request IP/location and "requested N seconds ago",
   confirms "I started this from my desktop app", then Approves or Denies
   (POST /auth/device-link/approve). The page is served through the Next.js BFF, which
   attaches the httpOnly session token; it is never called with a browser-held bearer.
6. Agent long-polls POST /auth/device-link/poll (wait <= 20 s) with { link_id,
   code_verifier } and X-Device-Proof: v1:<ts>:<nonce>:<sha256(body)>:<sig>, the same
   canonical proof used by M3-T23, verified under the public_key stored on the record.
7. IAM checks SHA256(code_verifier) == code_challenge, verifies the proof
   (|now - timestamp| <= 60 s) and consumes the nonce, then atomically deletes the record
   (GETDEL). On approval it re-checks that the user is ACTIVE and only then mints a
   TokenPair. The agent runs register_device -> bind_session -> store_tokens.
```

Security controls:

- **Dual proof on exchange**: a phished or shoulder-surfed `user_code` cannot be redeemed because
  `/poll` requires both the in-memory `code_verifier` (PKCE) and a live Ed25519 proof from the key
  whose fingerprint was shown on the approval screen.
- **Short lifetime & attempt cap**: Redis TTL is 300 s; single use (`GETDEL`); after 5 failed
  verification attempts on `/poll` or `/approve`, the record is destroyed.
- **Tokens minted at exchange, not at approval**: a user suspended or erased between approval and
  exchange gets nothing; no credentials are ever written to Redis.
- **Rate limiting**: `/start` and `/poll` share the gateway `auth` bucket (30/min per IP). A healthy
  agent long-polls at ~3 requests/min, so the bucket keeps headroom for refresh. A per-IP cap of 5
  pending links and a global pending cap bound Redis growth.
- **No Host-header trust**: `verification_url` comes from the `WEB_BASE_URL` setting; the agent
  re-validates the origin before opening it.
- **CSRF / clickjacking**: `/device` and its BFF routes validate `Origin`/`Sec-Fetch-Site`, send
  `frame-ancestors 'none'`, and are covered by `IMP-SEC-04`. `?code` is stripped from the address
  bar and no referrer is sent.
- **Revocation honesty**: approval must not resurrect a `REVOKED` device or clear a pending remote
  wipe; the link fails with `device_revoked` and the user is told to contact an admin.
- **Audit & notification**: `auth.device_link_started`, `auth.device_link_approved`,
  `auth.device_link_denied` and `auth.device_link_exchange` are recorded with device name, key
  fingerprint, IP and user agent. A successful link sends an in-app/email notification with a
  one-click revoke, and tenants can disable device linking.
- **Residual risk**: device-code phishing (attacker starts a link and talks the victim into
  approving it). Accepted with the controls above; fresh re-authentication before approval can be
  added later as a tenant policy without changing the protocol.

### 3.6 Multi-factor authentication (TOTP) - *ADR-026*

`FR-IAM-10`. Account-level TOTP is the second factor; SMS is excluded. `OWNER` and `ADMIN` are
required by default (`MFA_REQUIRED_ROLES`); other roles may opt in.

- **Enrolment**: `POST /iam/me/mfa/totp/start` returns a base32 secret, an `otpauth://` URI and an
  SVG QR code once. `POST /iam/me/mfa/totp/confirm` activates it with a valid code and returns ten
  single-use recovery codes (shown once).
- **Secret at rest**: AES-256-GCM with `MFA_ENCRYPTION_KEY` (32 raw bytes or base64). The secret is
  never logged and never returned after enrolment. A missing/invalid key returns `503
  mfa_unavailable` rather than storing plaintext.
- **Login**: password and Google sign-in with a confirmed factor return a 5-minute, single-use,
  audience-scoped `mfa_token` instead of tokens; `POST /auth/login/mfa` exchanges it for the normal
  pair. A code cannot be replayed: the accepted 30-second step is stored in `last_used_step`.
  Recovery codes are Argon2 hashes, consumed on use.
- **Rate limiting**: 5 failed second-factor attempts per 15 minutes lock the challenge
  (`429 mfa_rate_limited`); every failure is audited.
- **Recovery and administration**: users disable/regenerate with password + current code (password
  optional for Google-only accounts). A holder of `core:user:update` can reset another user's MFA;
  the action is audited. Verify identity before resetting.
- **Enforcement**: `MFA_ENFORCEMENT=off|grace|on` (compose default `grace`). Enrolled users are
  always challenged. Required-but-unenrolled admins can still sign in in `grace`/`on`; the profile
  carries `mfa_required`/`mfa_enrolled` and `/me/security` warns them. A hard enrolment-only block is
  a follow-up.
- **Device link**: approval requires a signed-in browser session, which already satisfies MFA when
  the account is enrolled; the desktop exchange then mints its bound tokens.

### 3.7 Push notification tokens - *ADR-027*

Provider tokens (FCM/APNs) are bearer secrets: possession allows a push to the device. They are
stored in `push_tokens` per user, only the owner can register/refresh/delete them (`/iam/me/push-tokens`,
RLS-scoped), the API never returns the bearer value, and the token is never logged or written to the
audit payload. Re-registration refreshes `last_seen_at`; provider sends arrive with the mobile clients
(`P2-T10`). Email notifications carry no tracking pixels or per-recipient tokens.

### 3.8 GitHub webhooks - *ADR-028*

A repository mapping (`github_repositories`) carries a 32-byte secret generated by the service,
sealed with AES-256-GCM (`INTEGRATION_ENCRYPTION_KEY`) and shown once. GitHub posts to the public
`/api/v1/tasks/github/webhook/{link_id}`; the service verifies `X-Hub-Signature-256` (HMAC-SHA256 over
the raw body, constant-time) **before** parsing and returns `401 invalid_signature` otherwise. The
route bypasses ForwardAuth but is rate-limited per IP at the gateway. Payloads are untrusted input:
item keys are resolved only inside the mapped project and tenant, and an auto-DONE merge respects the
normal transition matrix. No GitHub App/installation token is stored in this slice, and webhook
secrets are never logged.

### 3.9 Public API keys and outbound webhooks - *ADR-029*

**API keys** are tenant-scoped bearer credentials. Only the SHA-256 hash and a display prefix are
stored (`api_keys`), the plaintext is shown once, and a key is exchanged for a 15-minute RS256 token
at the public `POST /auth/api-key/exchange` (header `X-API-Key` or `Authorization: Bearer
ns_live_…`). The token carries the key's tenant, its permission-code scopes and `roles=["API_KEY"]`;
services need no second auth path. Scopes must be a subset of the creator's permissions and cannot
include `core:apikey:manage`/`core:webhook:manage`, so a leaked key cannot mint keys or reconfigure
delivery. Revocation blocks new exchanges immediately and is audited (`api_key.created/revoked`);
already-issued tokens expire within 15 minutes, which is the documented revocation window.

**Outbound webhooks** send tenant data to a tenant-controlled URL, so they are egress: URLs must be
absolute http(s) without embedded credentials; the per-endpoint HMAC secret is sealed with
AES-256-GCM and shown once; every delivery is signed with HMAC-SHA256 over the raw body and carries
the delivery id for receiver-side idempotency. Delivery resolves the host and refuses
private/loopback/link-local/multicast addresses unless `WEBHOOK_ALLOW_PRIVATE_HOSTS` is explicitly
enabled (local development only; production must leave it false). Payloads contain the same
tenant-scoped event data as the internal stream, never secrets or screenshot pixels. Endpoint and
delivery management requires `core:webhook:manage`, and every change is audited. Delivery is
at-least-once: 5 attempts with exponential backoff, then `FAILED` in the log.

### 3.10 Chat - *ADR-030*

Channels are team-scoped and chat never trusts a client-supplied tenant or membership claim: every
channel read/send resolves the channel by id, compares `tenant_id`, then asks the Team service for
the member list (30 s cache, fail closed on error). Holders of `chat:channel:manage` may read for
moderation but must be a team member to post; `chat:message:moderate` allows deleting another
user's message. Message bodies are untrusted text rendered as text in the UI (no HTML/Markdown
execution), mention ids are validated as UUIDs and capped, and soft delete leaves a tombstone with
no body. Sends are rate-limited per user in Redis; the limiter fails open if Redis is unavailable
because losing a message is worse than a short burst. WebSocket access uses a **single-use opaque
ticket** stored as `sha256(ticket)` in Redis for 60 s (consumed with `GETDEL`), so long-lived tokens
never appear in URLs or proxy logs; the ticket carries tenant, roles and permissions from the
authenticated `POST /chat/tickets` call. The gateway strips ForwardAuth for only `/api/v1/chat/ws`
and does **not** IP-rate-limit the upgrade: one upgrade consumes one ticket minted through the
authenticated, per-user rate-limited HTTP API, and an office behind one NAT address must be able to
hold many sockets (`P2-T15`). A socket has a **30-minute maximum lifetime** (`CHAT_WS_MAX_MINUTES`)
and then closes with `4401` after a `reconnect` notice, so a revoked session or role change is
bounded; a heartbeat refreshes the presence TTL every 30 s so idle readers stay online. At most
**8 concurrent sockets per user** are allowed (`CHAT_MAX_CONNECTIONS_PER_USER`; the next closes with
`4429`), and malformed or non-object frames return `invalid_message` without dropping the socket
(review: [`SECURITY_REVIEW_P2.md`](SECURITY_REVIEW_P2.md)). Presence stores connection ids per
tenant, and a dropped socket removes only its own entry. Each connection records the client it declared when minting the ticket
(`WEB`/`DESKTOP`/`MOBILE`, default `WEB`, unknown values rejected). That value is presentation
metadata only: it comes from the client, is never used for authorisation, and one user's multiple
connections are merged into a single presence row with the distinct clients.

**Reporting.** A report exposes the reporter's identity and free-text detail, so `GET /chat/reports*`
requires `chat:message:moderate` and is tenant-scoped; ordinary members cannot read the queue. A
report is allowed only for another member's non-deleted message in a channel the reporter belongs to,
one row per `(message, reporter)` (repeat submissions are idempotent and do not leak whether another
report exists). Resolution is explicit: `DELETE_MESSAGE` soft-deletes with a tombstone and
auto-resolves sibling reports; `DISMISS` retains the message. Report rows are kept for
accountability, never exposed in message history, and the author is not automatically told who
reported them.

### 3.11 Notification preferences - *ADR-032*

Preferences control only work notifications, stored as explicit per-user overrides and readable only
by their owner (`GET/PUT /iam/me/notification-preferences`, RLS-scoped). Security email — password
resets, invitations and device-link approvals — bypasses preferences and cannot be disabled, so an
attacker with a session cannot silence account-recovery mail. The consumer checks `in_app` and
`email` independently and stores nothing when both are off. Preferences are not push permission:
push delivery requires a registered mobile device (`P2-T10`). The API rejects unknown types instead
of silently accepting typos.

### 3.12 Daily scrum reminder - *ADR-033*

Only `chat:channel:manage` holders can change a channel's schedule or prompt; posting an update
requires `chat:message:send` plus channel membership, like any message. Prompt text is capped at
500 characters and posted as plain text (no markup beyond the rendered section labels), so a
compromised manager cannot inject HTML. The scheduler runs as the service without a tenant setting
to find due channels, but every message row is written with the channel's `tenant_id`, and RLS
still governs reads. Dedup is a conditional update on `standup_last_posted_on`, so a replica
restart cannot double-post. Prompt messages are `system` with a null author: they cannot be edited
or reported, only moderators can delete them, and they contain no user-identifying data.

### 3.13 Mobile storage - *P2-T19, ADR-035, ADR-037*

`P2-T08` ships the client with tokens in the OS secure store (Keychain/Keystore via SecureStore,
`WHEN_UNLOCKED_THIS_DEVICE_ONLY`), an OS biometric check before using the refresh token
(`disableDeviceFallback`, so cancellation falls back to the password form and never a PIN), and
allow-listed logging that drops tokens, passwords, emails and work content. Logout revokes the
session and wipes tokens, the query cache and the offline queue; failed network calls never leave
tokens behind.

`P2-T09` adds the encrypted write queue (ADR-037): one SecureStore key per queued status change or
manual time entry, a chunked index, only the fields the API needs, a 100-entry cap and purge on
sign-out/sign-out-everywhere/session expiry. Time entries carry a client UUIDv7 and the batch sends
an `Idempotency-Key`; a 4xx is kept as a failed entry for explicit Retry/Discard, transient errors
back off. The read cache stays in memory, so a cold start without connectivity needs one successful
load before new writes can be queued.

Mobile is refresh-token-only in Phase 2 (ADR-035): no device key, with rotation, revoke-all and
session revocation as the compensating controls. Deep links carry ids only and are API-authorised
(MOB-04, ADR-036, `P2-T10`). Mobile never holds screenshots or monitoring pixels. Remaining gates
are tracked in [`SECURITY_REVIEW_P2.md`](SECURITY_REVIEW_P2.md) §3.

---

### 3.14 Tenant lifecycle operations - *ADR-047*

Provisioning, backup, restore, suspension and purge are **operator-only**. They live on the internal
API (container network, never routed by the gateway) and require `X-Bootstrap-Token` in Core or
`X-Service-Token` between services; a tenant user cannot trigger or download a backup.

- **Archive confidentiality**: `NSBK` archives are encrypted with AES-256-GCM under a key derived by
  scrypt from `BACKUP_PASSPHRASE` (never stored, never in git). Frames are bound to their index, and
  the manifest is written last with a SHA-256 per part, so truncation, reordering or tampering fails
  closed. If the passphrase is missing, backup and restore refuse rather than write plaintext.
- **Archive contents are credential material**: password hashes, sessions, API keys and audit rows
  are included so a restore is usable. Treat archives like a secrets backup: encrypted storage, least
  privilege, delete local copies after transfer.
- **Screenshot pixels are excluded** from every archive, and purge deletes the tenant's object
  prefix. A restore cannot resurrect a screenshot inside or outside the privacy window.
- **Suspension** sets the tenant status, revokes sessions and makes IAM refuse sign-in
  (`tenant_suspended`). The status cache stores only positive answers, so a suspension cannot
  outlive a restore.
- **Purge** requires a suspended tenant and the slug as confirmation, deletes rows in all nine
  services plus object prefixes, and writes a tombstone (slug hash, counts, archive name). The
  append-only `audit_log` trigger permits DELETE only under `app.allow_audit_purge`, which the purge
  endpoint sets for its own transaction; normal writes still cannot mutate audit rows.
- **Isolation**: every export, import and purge binds the session to the target tenant, so RLS
  applies without a user; a wrong tenant id cannot read or delete another tenant's rows.

---

## 4. Authorisation

### 4.1 Model

```text
Access = f( permission in token, tenant match, resource scope, module enabled )
```

- **Deny by default.** Every route declares its permission; a missing declaration fails the
  route-registration test.
- **Two gates**: gateway (signature, expiry, coarse check) and service (JWKS, permission, scope).
- **Resource scope** is resolved in the owning service:
  - Task: a project with no linked teams is open to the tenant; otherwise membership in a
    linked team is required (`task:project:create` holders bypass).
  - Team: membership or tenant-wide permission.
  - Worklog/Monitoring: own / team / tenant scope. Team scope is the caller plus members of
    their teams; tenant `OWNER` accounts are excluded from another user's team scope, so a team
    lead sees only their own and team members' captures/time, never the owner's.
- **Assignment scope.** An assignee must be an active tenant user and, for team-scoped projects,
  a member of a linked team; IAM is the source of truth, cached 60 s.
- Permission checks are centralised in a dependency/decorator, never copy-pasted.

### 4.2 Roles

| Code | Name | Summary |
| :--- | :--- | :--- |
| `OWNER` | Tenant Owner | Full control incl. billing, tenant closure, all monitoring |
| `ADMIN` | Administrator | Users, roles, settings, all projects, all monitoring |
| `MANAGER` | Project Manager | Projects, sprints, team reports, team monitoring |
| `LEAD` | Team Lead | Team board, team membership, team reports |
| `MEMBER` | Team Member | Own work, own time, own screenshots, comments |
| `VIEWER` | Stakeholder | Read-only across projects they can see |

Roles are **additive**; a user may hold several. `AI_AGENT` is a non-human service identity.

### 4.3 Permission catalogue (MVP)

Format: `domain:resource:action`.

**Core / IAM**

| Permission | OWNER | ADMIN | MANAGER | LEAD | MEMBER | VIEWER |
| :--- | :-: | :-: | :-: | :-: | :-: | :-: |
| `core:tenant:read` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `core:tenant:update` | ✅ | ❌ | ❌ | ❌ | ❌ | ❌ |
| `core:role:read` | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| `core:role:manage` | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |
| `core:user:read` | ✅ | ✅ | ✅ | ✅ | ✅* | ✅ |
| `core:user:invite` | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |
| `core:user:update` | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |

\* `MEMBER` may read users only within their teams/projects (directory scope).

**Task**

| Permission | OWNER | ADMIN | MANAGER | LEAD | MEMBER | VIEWER |
| :--- | :-: | :-: | :-: | :-: | :-: | :-: |
| `task:project:view` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `task:project:create` | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| `task:project:edit` | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| `task:project:archive` | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |
| `task:item:view` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `task:item:create` | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| `task:item:edit` | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |
| `task:item:transition` | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| `task:item:assign` | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |
| `task:item:delete` | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| `task:item:comment` | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| `task:item:moderate` | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| `task:sprint:view` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `task:sprint:manage` | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |

**Team**

| Permission | OWNER | ADMIN | MANAGER | LEAD | MEMBER | VIEWER |
| :--- | :-: | :-: | :-: | :-: | :-: | :-: |
| `team:team:view` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `team:team:manage` | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |
| `team:member:manage` | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |

**Worklog**

| Permission | OWNER | ADMIN | MANAGER | LEAD | MEMBER | VIEWER |
| :--- | :-: | :-: | :-: | :-: | :-: | :-: |
| `work:timer:start` | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| `work:log:write` | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| `work:log:view_own` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `work:log:view_team` | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |
| `work:log:view_all` | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |
| `work:log:edit_any` | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |
| `work:idle:review` | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |

**Idle review (ADR-025)**: `work:idle:review` is necessary but not sufficient. Reviewing another
user's idle also requires a view permission that covers them — `work:log:view_all`, or
`work:log:view_team` scoped to teams the target belongs to (looked up through the Team service;
a failed lookup fails closed with `503`). Reviewers may not review their own segments
(`403 self_review_forbidden`). Only `APPROVED` idle counts toward effective time; `PENDING` and
`REJECTED` are excluded. Owners may edit a segment `note` while it is `PENDING` or `REJECTED`;
reviewers see it read-only. An `APPROVED` segment is immutable — `PATCH /work/idle/{id}` returns
`409 idle_note_locked` for every caller (including `work:log:edit_any`), and a supervisor must reset
it to `PENDING` before the owner can correct it.

**Monitoring**

| Permission | OWNER | ADMIN | MANAGER | LEAD | MEMBER | VIEWER |
| :--- | :-: | :-: | :-: | :-: | :-: | :-: |
| `monitor:data:view_own` | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| `monitor:data:view_team` | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |
| `monitor:data:view_all` | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |
| `monitor:config:manage` | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |
| `monitor:device:manage` | ✅ | ✅ | ✅ | ❌ | ❌ | ❌ |

Note: team-scoped callers (`monitor:data:view_team` without `view_all`) see only themselves
and members of their teams. Tenant `OWNER` accounts are excluded from another user's team scope
(via IAM's internal role lookup), so a team lead cannot view the owner's captures even when the
owner is listed on the team. A failed scope lookup fails closed with `503`. Viewing **content**
is additionally constrained by the pending/visible state and the deletion tombstone. No
permission grants access to deleted pixels.

**Reports**

| Permission | OWNER | ADMIN | MANAGER | LEAD | MEMBER | VIEWER |
| :--- | :-: | :-: | :-: | :-: | :-: | :-: |
| `report:productivity:view` | ✅ | ✅ | ✅ | ✅ | ❌ | ✅ |
| `report:agile:view` | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |
| `report:monitoring:view` | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |
| `report:audit:view` | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |
| `report:export` | ✅ | ✅ | ✅ | ✅ | ❌ | ❌ |
| `report:transparency:view` (self) | ✅ | ✅ | ✅ | ✅ | ✅ | ✅ |

**AI (P3)**

| Permission | OWNER | ADMIN | MANAGER | LEAD | MEMBER | VIEWER |
| :--- | :-: | :-: | :-: | :-: | :-: | :-: |
| `ai:use` | ✅ | ✅ | ✅ | ✅ | ✅ | ❌ |
| `ai:audit:view` | ✅ | ✅ | ❌ | ❌ | ❌ | ❌ |

### 4.4 Escalation guards

1. You cannot grant a role containing a permission you do not hold.
2. You cannot remove the last `OWNER`.
3. You cannot change your own roles.
4. All role changes require an audit entry in the same transaction.
5. Permission cache is invalidated on change; a stale cache may never grant a **new** permission
   (invalidation is publish-first, then apply).

---

## 5. Tenant Isolation

| Layer | Control |
| :--- | :--- |
| Token | `tid` is authoritative; mismatched `X-Tenant-ID` → `403 tenant_mismatch` |
| Repository | Base repository requires a tenant context; unscoped query raises |
| Query | `WHERE tenant_id = :tid` on every tenant-owned read/write, including counts and aggregates |
| IDs | UUIDv7 (unguessable); foreign IDs return `404`, never `403`, to avoid existence leaks |
| Storage | Object keys prefixed `tenant/<tenant_id>/...`; presigned URLs scoped and short-lived |
| Cache | Keys include `tenant_id`; no global key may contain tenant data |
| Logs | `tenant_id` included, PII excluded |
| Reports | Every projection row carries `tenant_id`; aggregation cannot cross tenants |
| Admin | No platform-wide data browser in MVP; operator actions are audited and break-glass |
| Invitations | An email held by another tenant receives a neutral conflict; no tenant name, no ownership leak |

A dedicated isolation test suite runs on every PR (`TEST_PLAN.md` §6.2). A new endpoint without an
isolation test fails CI.

---

## 6. Privacy Model (the flagship feature)

### 6.1 Principles

1. **Transparency** — recording is always visible: tray indicator, toast, personal log.
2. **Containment** — capture only during an active timer, only on selected displays, never audio,
   keyboard content, clipboard or camera.
3. **Agency** — the user can inspect and delete their own pending screenshots.
4. **Irreversibility** — deletion destroys pixel data and derived text permanently.
5. **Accountability** — deletion is not anonymous; it is logged and visible as a tombstone.

### 6.2 Privacy window (canonical)

```text
tenant setting privacy_window_hours (default 24, range 1–72)

capture ──► encrypted upload ──► PENDING (owner-only)
                                   │
                    ┌──────────────┼───────────────┐
                    │              │               │
              owner deletes   window ends     owner approves
                    │              │               │
                 DELETED        VISIBLE         VISIBLE
             (blob+embeddings      │
                destroyed)         │
                              manager view (audited)
                                   │
                              retention expiry
                                   │
                                EXPIRED (tombstone)
```

Rules:

- Managers cannot see pending content, even with `monitor:data:view_all`.
- Deletion inside the window is immediate and idempotent.
- After the window, deletion is refused with `403 window_closed`; retention handles the rest.
- Tombstones remain: `id`, `user_id`, `captured_at`, `deleted_at`, `deleted_by`, `source`.
  No path, no hash of content, no thumbnail, no caption.
- An exception exists for **legal hold** (Phase 3): retention is suspended, but user deletion inside
  the window still applies unless the hold explicitly covers that user's captures and the user is
  notified in-product.

### 6.3 What is never captured

- Audio, video, camera, clipboard, keystroke contents, browser history, files, private messages.
- Screens outside the tenant's configured displays.
- Anything while the timer is stopped or the device is suspended.

### 6.4 Transparency log

Each user has an immutable personal log: timestamp, project/item, capture status (stored/deleted),
session duration, device. It is readable by the user and by nobody else (except aggregated counts
for compliance). It is the product's ethical backstop.

---

## 7. Encryption & Key Management

| Data | At rest | In transit | Keys |
| :--- | :--- | :--- | :--- |
| Postgres | Volume encryption (cloud) + TDE where available | TLS | Cloud KMS |
| Screenshots | **KMS envelope**: data key per object, wrapped by tenant key; AES-256-GCM | TLS 1.3 | Tenant key in KMS; data keys never persisted unwrapped |
| Local desktop DB | SQLCipher (AES-256) | — | Argon2id(user password + device salt), wrapped in OS keychain |
| Backups | Encrypted by provider, separate key | TLS | KMS |
| Secrets | Vault / cloud secret manager, CSI mount | TLS | Rotation schedule |
| Password hashes | Argon2id | — | — |

**Why envelope, not end-to-end**: managers must view screenshots and the AI (P3) must summarise
them. True E2E would make both impossible. Instead: encryption at rest with strict access control,
short-lived decryption only for authorised requests, and per-access audit. This is recorded as
ADR-005 and must be disclosed honestly in marketing and the privacy policy.

**Deletion and crypto-shredding**: deleting a screenshot destroys the blob and the wrapped data key.
Even if a storage snapshot survived, the key is gone.

**Key rotation**: tenant data keys rotate annually (re-wrap, no re-encrypt needed for envelope);
JWT signing keys rotate every 90 days with overlapping JWKS; secrets every 180 days.

---

## 8. AI Guardrails (Phase 3)

| Guardrail | Implementation |
| :--- | :--- |
| **Permission mirror** | AI calls services with the caller's token (OBO); effective permission = AI service permission ∩ caller permission |
| **Deleted data** | Structured filter excludes `state IN (DELETED, EXPIRED)`; embeddings cascade-deleted in the same job |
| **No training** | Provider configured for zero-retention/no-training; contractual DPA clause |
| **PII scrubbing** | Emails, phone numbers, tokens replaced before provider call; raw text never leaves the region |
| **Write confirmation** | AI may only create drafts; a user action is required to persist |
| **Audit** | Prompt, tool calls, source IDs, response, tokens, latency, model version |
| **Kill switch** | Per-tenant and global feature flag disables AI instantly |
| **Prompt injection** | Retrieved content is treated as data; tool calls restricted to allow-listed operations with schema validation |
| **Cost control** | Per-tenant token quotas and alerts |

---

## 9. Desktop Agent Security

| Control | Implementation |
| :--- | :--- |
| Code signing | **Production code signing is deferred** by owner decision ADR-051 (2026-12-20) because certificate services are costly: Windows Authenticode and macOS Developer ID/notarisation are not configured yet, and development/unsigned artifacts are for testing only, not official signed releases. Development signing exists in the desktop repo (`IMP-AGT-05`/`05b` remain open). Ed25519 signed updates are implemented |
| Update integrity | Signature verified before install; monotonic version prevents downgrade |
| Local encryption | SQLCipher; key wrapped in OS keychain; never written to disk unwrapped |
| Tamper detection | Device proofs, audit, session heartbeat and clock-skew checks are implemented. **Implemented (`IMP-AGT-01..04`, `IMP-AGT-06`)**: server-issued capture leases with deterministic slots, Ed25519-signed capture receipts and per-lease chains, `VERIFIED`/`LEGACY_UNVERIFIED` capture labels, signed deletion intents/tombstones, expectation-gap reconciliation with metrics/alerts, `VERIFIED`/`UNVERIFIED` time states with reason codes (totals unchanged), tenant/platform `min_agent_version` policy with log-only rollout, `426 agent_upgrade_required` enforcement, IAM audit/outbox events and the admin device inventory, and the `STANDARD`/`MANAGED` device trust tier with audited admin approval/revocation and optional tenant `require_managed_devices` enforcement (`403 managed_device_required`). Legacy uploads/entries remain unverified and old agents stay compatible while policy is off. `MANAGED` is administrative approval of a registered device key, not hardware attestation; `ATTESTED` is a reserved hook. **Implemented (`IMP-AGT-07`, D-9)**: a lightweight signed resource manifest check verifies SHA-256 hashes of bundled resources at startup and every five minutes in an in-process best-effort watchdog (`INTEGRITY_SIGNING_KEY` at build time; unsigned development builds report `UNSIGNED_DEV`; signed-in diagnostics can read `integrity_status`). This is defense-in-depth only: a local administrator can patch the binary/resources or remove the watchdog and bypass both; it is not a tamper-proof control |
| Secure time | Monotonic clock for durations; server clamp on sync; per-entry `VERIFIED`/`UNVERIFIED` state and reason codes are implemented (`IMP-AGT-03`) and exposed in API, timesheet, reports and CSV |
| Remote controls | Suspend, revoke, wipe - delivered as signed commands, acknowledged |
| Least privilege | No admin rights required to run; no kernel drivers in MVP |
| Diagnostics | Local log readable by the user; no screen content in logs |
| Uninstall | Removes local DB and temp captures; documented residual files |
| Crash reports | Opt-in, PII-scrubbed, no screenshots attached |

> **Trust model (ADR-049, accepted 2026-12-17)**: on employee-administered devices the agent is
> **tamper-evident, not tamper-proof**. An administrator can patch or block any local client;
> NeatSprint instead makes skipped captures, silent deletions and unleased/forged time visible on
> the server and marks unverified records. Official clients are intended to be code-signed, but
> production Authenticode/Developer ID signing is deferred (ADR-051) and development/unsigned
> builds are for testing only. Customers requiring non-bypassable monitoring should use
> employer-managed devices or a controlled VDI environment. Full design:
> `docs/AGENT_INTEGRITY_PLAN.md`.
>
> **Trust statement (customer/admin/contract copy; legal review tracked in
> `docs/RELEASE_READINESS_REVIEW.md`)**: On employee-administered devices, NeatSprint is
> tamper-evident: server-issued capture leases and signed receipts make skipped captures and
> silent deletions visible, and time entries without server-backed provenance are marked
> unverified. NeatSprint cannot prevent a local administrator from modifying or blocking the
> agent on a machine they control. For non-bypassable monitoring, deploy the agent on an
> employer-managed device or in a controlled remote environment.

---

## 10. Application Security Controls (Web)

- CSP with nonces, `default-src 'self'`, no inline scripts, strict `connect-src`.
- `Strict-Transport-Security`, `X-Content-Type-Options`, `Referrer-Policy: no-referrer`,
  `Permissions-Policy` disabling microphone/geolocation and allowing `camera=(self)` only for the
profile-picture capture dialog on the web origin.
- Cookies: `HttpOnly`, `SameSite=Lax`, `Secure` in production, and a `__Host-` prefix when the
  request is HTTPS (directly or via a TLS-terminating proxy); local HTTP development keeps the
  unprefixed names. Server code reads and clears both forms.
- CSRF: same-origin `Origin`/`Referer` validation on every state-changing `/api/session/**` BFF
  route (missing, opaque or cross-site sources return `403 csrf_failed`); no double-submit token.
- Output encoding by framework; no `dangerouslySetInnerHTML` without sanitisation (DOMPurify).
- File uploads: allow-list of types, size caps, content sniffing, re-encode images.
- SSRF: no user-supplied URLs fetched server-side in MVP.
- Dependency policy: no unmaintained packages; `npm audit`/`pip-audit` clean at release.

---

## 11. Audit & Monitoring

| Event | Logged fields | Retention |
| :--- | :--- | :--- |
| Login success/failure, lockout | actor, ip, ua, result, request_id | 1 year |
| Token refresh/reuse detection | session, device, result | 1 year |
| Role/permission change | before/after, actor | 7 years (archive) |
| Invitation lifecycle | actor, email hash, result | 1 year |
| Screenshot view | viewer, subject, screenshot id, ip | 1 year |
| Screenshot deletion | actor, screenshot id, source, blob/embedding confirmation | 7 years |
| Device register/revoke/wipe | actor, device, reason | 1 year |
| Report export | actor, filters hash, row count | 1 year |
| AI prompt/tool/response | actor, model, source ids | 1 year |
| Admin break-glass access | actor, justification, scope | 7 years |

Alerts (see `DEVOPS.md`): repeated 401/403 spikes, cross-tenant attempts, deletion rate anomaly,
audit write failures, KMS access errors.

---

## 12. Data Lifecycle & Retention

| Data | Retention | Deletion mechanism |
| :--- | :--- | :--- |
| Screenshot blobs | tenant setting (default 30 d) | lifecycle job + object delete |
| Screenshot tombstones | 1 year | partition drop |
| Time entries | 7 years | archive + purge |
| Audit log | 1 year hot / 7 years archive | partition drop |
| Soft-deleted items | 30 days | nightly purge |
| Sessions | 30 days after expiry | purge |
| Invitations | 30 days after expiry | purge |
| AI conversations | 90 days | purge |
| Backups | 30 days | provider lifecycle |

**GDPR/CCPA operations**

| Right | Implementation |
| :--- | :--- |
| Access | Self-service JSON export of profile, sessions, entries, captures metadata |
| Rectification | Profile and entry edit endpoints |
| Erasure | Anonymise identity (`Deleted User`, void email), delete credentials/social, delete screenshots + embeddings, retain anonymised work history for tenant reporting |
| Restriction | Account suspension stops processing except retention |
| Portability | JSON/CSV export via reports |
| Objection | Monitoring can be paused by the tenant admin for a user; record kept |

Erasure is asynchronous with a status endpoint; completion is audited and reported to the tenant
admin. Implementation: `GET /iam/me/export`, `POST /iam/me/erasure` and
`GET /iam/me/erasure/{id}` (`IMP-T10`); the Monitoring service exposes
`POST /internal/users/{id}/erase` for capture, heartbeat, session and device purging.

---

## 13. Incident Response

| Phase | Action |
| :--- | :--- |
| Detect | Alerts, user report, audit anomaly, dependency advisory |
| Triage | Severity matrix; S1 = data exposure, privacy breach, auth bypass, destructive data loss |
| Contain | Revoke tokens/devices, rotate keys, disable module flag, block IP |
| Eradicate | Patch, deploy hotfix, verify with targeted tests |
| Recover | Restore from backup if needed, monitor 72 h |
| Notify | Tenant admins within 24 h for confirmed personal-data incidents; regulator per GDPR (72 h) |
| Learn | Post-incident review within 5 days; add regression test; update threat model |

**Break-glass**: a platform operator can access tenant metadata only via an audited, time-boxed,
justified elevation. Screenshot content is never accessible to operators.

---

## 14. Secure SDLC

| Stage | Control |
| :--- | :--- |
| Design | Threat model updated per epic; ADR for security-relevant choices |
| Code | Reviewed PRs, mandatory authz checklist, no secrets, parameterised SQL |
| Test | Authz matrix, isolation suite, privacy deletion tests, upload abuse tests |
| Build | Pinned deps, lockfiles, SBOM, signed images (cosign), Trivy scan |
| Release | Signed artefacts, changelog, rollback plan, feature flags |
| Operate | Least-privilege IAM, no SSH to prod, audited admin, encrypted backups |
| Maintain | Weekly dependency PRs, monthly patch window, quarterly access review |

---

## 15. Compliance Mapping (MVP)

| Framework (in-scope subset) | How we address it |
| :--- | :--- |
| **GDPR** | Lawful basis via tenant contract; DPA; DSAR endpoints; retention; erasure; sub-processor list |
| **OWASP ASVS L2** | Auth, session, access control, validation, crypto, logging items tracked in M5 checklist |
| **OWASP Top 10** | Covered by controls in §3–§10; verified by tests and ZAP baseline |
| **SOC 2 readiness (future)** | Audit logs, access reviews, change management, incident process documented |
| **ISO 27001 (future)** | Asset inventory, risk register, supplier review, documented procedures |

NeatSprint does not claim SOC 2 or ISO certification for v1.0. The documentation and controls are
built so certification work is an audit exercise, not a rebuild.

---

## 16. Verification Checklist (per release)

- [x] Isolation suite green; one manual cross-tenant probe performed
- [x] Authz matrix covers 100% of protected routes (route-registration test)
- [x] Privacy deletion verified against storage (blob, key, embeddings)
- [x] Pending screenshots inaccessible to managers
- [x] Secret scan clean; SBOM generated; container scan no high/critical
- [ ] JWT/key rotation rehearsed in staging
- [x] Backup restore verified and documented
- [ ] Audit log immutability verified (attempted update fails)
- [ ] Incident contact list and runbook current
- [x] Legal pages published and linked (M5)

---

## 17. Required Improvements (Post-v1.0.2 Review)

- [x] **IMP-SEC-01 (Tenant check in Reports burndown - S1)**: In `neatsprint-reports`
  `GET /reports/burndown` (`src/neatsprint_reports/api/router.py:275`), `session.get(ReportSprintFact, sprint_id)`
  must verify `snapshot.tenant_id == principal.tenant_id` so a foreign `sprint_id` cannot leak
  sprint start/completion dates (`IMP-T01`). **Done 2026-12-07**: delivered by `IMP-T01`.
- [x] **IMP-SEC-02 (PostgreSQL RLS across all services - S2)**: Extend PostgreSQL Row-Level Security
  from Task and Team to Reports, Worklog, Monitoring and tenant-scoped IAM tables (`IMP-T02`).
  **Done 2026-12-07**: `rptrls0001`, `wrkrls0001`, `monrls0001`, `iamrls0001` (and `corerls0001`)
  enable and force tenant policies.
- [x] **IMP-SEC-03 (Web CSP for Google Identity Services & dynamic API/S3 origins - S2)**:
  `services/neatsprint-web/next.config.ts` currently blocks `https://accounts.google.com/gsi/client`
  in `script-src` and hardcodes `http://localhost:8000` / `http://localhost:9000`. Update the CSP
  to allow Google GIS when enabled, derive API/S3 origins from environment configuration, and
  migrate toward per-request CSP nonces (§10, `IMP-T04`). **Done 2026-12-07**: delivered by
  `IMP-T04`.
- [x] **IMP-SEC-04 (BFF CSRF Origin check & cookie prefix)**: Add explicit `Origin`/`Referer`
  validation on state-changing BFF routes (`/api/session/**`) and use `__Host-` cookie prefixes
  when running behind HTTPS in production (done 2026-12-20: middleware rejects state-changing `/api/session/**` requests without a same-origin `Origin`/`Referer` with `403 csrf_failed`, honouring forwarded host/proto; session cookies use `__Host-ns_access`/`__Host-ns_refresh` when HTTPS is detected and fall back to plain names on local HTTP, with both forms read/cleared; password, MFA and Google login routes share the helper; Web `9b5c822`; tests added) (§10).
- [x] **IMP-SEC-05 (Close remaining §16 release checklist items)**:
  1. Add an automated route-registration test asserting 100% of FastAPI routes declare a permission
     dependency or an explicit public allow-list entry (`IMP-T08`). Done 2026-11-29: every service
     runs `neatsprint_lib.authz.assert_authorised_routes` with its public allow-list; `/internal/`
     service-token routers are the only prefixes exempted.
  2. Add an automated integration test asserting `UPDATE`/`DELETE` on `audit_log` fails via the DB
     trigger.
  3. Rehearse JWT key rotation (`two active kids`) on staging and record evidence.
  4. Render and link the legal documents (`legal/*.md`) in the web footer (`IMP-T10`). Done
     2026-11-29: `/legal/terms`, `/legal/privacy` and `/legal/dpa` render the source documents and
     are linked from the login page, the app shell footer and the privacy page.

---

**End of Security & Privacy Model**
