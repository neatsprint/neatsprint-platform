# NeatSprint — API Specification (Conventions & Catalogue)

> **Status**: Approved v1.0 · **Version**: 1.0 · **Last updated**: 2026-11-21
> **Owner**: Laksiri Fernando · **Author**: OpenCade (AI)
> **Supersedes**: `documents/step12-api-contracts.md`, `documents/step13-detailed-api-spec.md`
> **Machine-readable source of truth**: `neatsprint-contracts` repo (OpenAPI 3.1). This document
> explains the contract; the spec governs on conflict, and code generation follows the spec.

---

## 1. Global Conventions

| Item | Rule |
| :--- | :--- |
| Base URL (dev) | `http://localhost:8000/api/v1` (gateway) |
| Base URL (prod) | `https://api.neatsprint.com/api/v1` |
| Transport | HTTPS + HTTP/1.1 (HTTP/2 at the edge) |
| Content type | `application/json; charset=utf-8`; uploads use `multipart/form-data` or presigned PUT |
| Dates | ISO 8601 UTC (`2026-11-21T10:15:30Z`); dates without time as `YYYY-MM-DD` |
| Durations | Seconds, integer |
| IDs | UUIDv7 strings |
| Field naming | `snake_case` |
| Versioning | Path version `/api/v1`; additive changes only within a version |
| Deprecation | `Deprecation` + `Sunset` headers; minimum 90 days notice |
| Compression | gzip/br accepted |
| Tracing | `X-Request-ID` accepted or generated; echoed in response and logs |
| Timeout | Gateway 30 s upstream; clients should use 15 s + retry with backoff |

### 1.1 Required headers

| Header | When | Notes |
| :--- | :--- | :--- |
| `Authorization: Bearer <access_token>` | All protected endpoints | RS256 JWT |
| `X-Device-ID` | Desktop/mobile requests | Must match the token claim when present |
| `X-Request-ID` | Optional | UUID; generated if absent |
| `Idempotency-Key` | Required on specified write endpoints | UUIDv7; 24 h retention |
| `If-Match` / `ETag` | Optional optimistic concurrency | Supported on item update |

> `X-Tenant-ID` is **derived from the token**, not trusted from the client. Clients may send it
> for diagnostics; the server ignores it if it disagrees with `tid`.

### 1.2 Response envelope

Success:

```json
{
  "data": { "id": "018f...", "name": "Login flow" },
  "meta": { "request_id": "018f...", "trace_id": "..." }
}
```

List:

```json
{
  "data": [ { "id": "018f..." } ],
  "meta": {
    "page": 1, "per_page": 50, "total": 128,
    "next_cursor": "eyJpZCI6IjAxOGYifQ",
    "request_id": "018f..."
  }
}
```

Rules:

- Always wrap in `data`; never return a bare array at the top level.
- `meta` is present on every response (request id at minimum).
- `204 No Content` has no body.
- Nulls are explicit (`"assignee_id": null`), not omitted, for fields documented as nullable.

### 1.3 Errors (RFC 7807 + stable code)

```json
{
  "type": "https://docs.neatsprint.com/errors/permission-denied",
  "title": "Permission denied",
  "status": 403,
  "code": "permission_denied",
  "detail": "You do not have permission 'task:item:create' in this project.",
  "instance": "/api/v1/tasks/backlog",
  "request_id": "018f...",
  "errors": [ { "field": "title", "code": "too_long", "message": "Max 240 characters." } ]
}
```

| Status | When | Stable codes (examples) |
| :--- | :--- | :--- |
| 400 | Malformed request | `malformed_request` |
| 401 | Missing/invalid/expired token | `unauthenticated`, `token_expired`, `token_revoked`, `invalid_mfa_code`, `mfa_token_expired`, `invalid_signature`, `invalid_api_key` |
| 403 | Authenticated but not allowed | `permission_denied`, `tenant_mismatch`, `module_disabled`, `window_closed`, `not_yet_visible`, `self_review_forbidden`, `review_out_of_scope`, `invalid_password`, `self_report_forbidden` |
| 404 | Not found **or not visible to this tenant** | `not_found`, `idle_segment_not_found` |
| 409 | State conflict | `duplicate_key`, `active_sprint_exists`, `timer_already_running`, `version_conflict`, `email_unavailable`, `idempotency_key_reused`, `idempotency_in_progress`, `idle_note_locked`, `mfa_already_enrolled`, `mfa_not_enrolled`, `repository_already_linked`, `channel_exists`, `channel_archived`, `edit_window_closed`, `duplicate_message`, `report_resolved` |
| 410 | Gone permanently | `invitation_expired` |
| 413 | Payload too large | `payload_too_large` |
| 415 | Unsupported media | `unsupported_media_type` |
| 422 | Semantic validation | `invalid_transition`, `single_assignee`, `assignee_not_eligible` |
| 429 | Rate limited | `rate_limited`, `quota_exceeded`, `mfa_rate_limited` |
| 500 | Unexpected | `internal_error` |
| 503 | Dependency unavailable | `service_unavailable`, `dependency_unavailable`, `team_scope_unavailable`, `mfa_unavailable` |

`code` is the contract; `title`/`detail` are for humans and may change.

Gateway-generated failures use the same shape: the Traefik `Errors` middleware rewrites `429`,
`502`, `503` and `504` responses with `application/problem+json` from the web app
(`/api/problem/{status}`), preserving the status code. A rate-limited response also carries
`Retry-After` (see §1.6).

### 1.4 Pagination

- Default `per_page=50`, max `200`.
- Offset pagination (`page`, `per_page`) for admin tables.
- Cursor pagination (`cursor`) for activity feeds, audit log, messages, screenshots.
- Sort parameter format `sort=-created_at,title` (`-` = descending) with allow-listed fields.

### 1.5 Idempotency

Required on:

- `POST /work/start`, `POST /work/stop`, `POST /work/sync`
- `POST /monitor/screenshots`
- `POST /tasks/backlog`, `PATCH /tasks/backlog/{id}`
- `POST /reports/exports`

Behaviour: same key + same body → replay stored response (status + body, plus
`Idempotent-Replay: true`); same key + different body → `409 idempotency_key_reused`; a key whose
original request is still running → `409 idempotency_in_progress` after a short wait. Entries are
scoped to tenant, user, method and path and retained for 24 h in Redis. Multipart fingerprints
cover the form fields plus the file SHA-256, so repeated capture uploads of identical bytes replay
instead of duplicating.

Implementation: `neatsprint_lib.idempotency` (`replay_if_seen` / `remember_response`), called by
each handler after authentication, so a replay never bypasses a permission check. Only responses
below 500 and up to 256 KiB are stored.

### 1.5.1 Optimistic concurrency (backlog items)

`GET /tasks/backlog/{id}`, `POST /tasks/backlog`, `PATCH /tasks/backlog/{id}` and the
`transition`/`assign`/`rank` endpoints return a strong `ETag` of the item `version` (for example
`ETag: "3"`). Sending `If-Match: "3"` on `PATCH` updates only when the version still matches;
otherwise the API returns `409 version_conflict` with the current `ETag`, so the client can
refresh and retry. Omitting `If-Match` keeps the previous last-write-wins behaviour for older
clients.

### 1.6 Rate limits

| Bucket | Limit | Scope |
| :--- | :--- | :--- |
| `auth` | 30/min per IP | login, reset, refresh, social sign-in |
| `public` | 60/min per IP | unauthenticated (defined; used by future public prefixes) |
| `user` | 600/min per user (`X-User-ID`) | standard authenticated routes |
| `upload` | 20/min per device | screenshots |
| `export` | 5/hour per user | report exports |

Headers on every rate-limited response: `RateLimit-Limit` and `RateLimit-Policy` (for example
`600;w=60`). A `429` additionally carries `Retry-After: 60` and an RFC 7807 body
(`code: rate_limited`).

**Known deviation:** OSS Traefik 3.3 (`ratelimit` middleware) does not expose the live token
bucket, so `RateLimit-Remaining` and `RateLimit-Reset` cannot be emitted per request; the gateway
publishes the static limit/policy instead and clients must treat `Retry-After` as authoritative.
Restoring the remaining/reset counters needs a custom limiter (plugin or sidecar) and is tracked
as a gateway hardening item; the values in this table are the contract either way.

---

## 2. Endpoint Catalogue (MVP)

Legend: **P** = permission required. All endpoints require authentication unless noted.

### 2.1 IAM — `/api/v1/auth`

| Method | Path | Purpose | P |
| :--- | :--- | :--- | :--- |
| POST | `/auth/login` | Email/password login (returns an MFA challenge when enrolled) | public |
| POST | `/auth/login/mfa` | Complete the MFA challenge (TOTP or recovery code) | public (`mfa_token`) |
| POST | `/auth/refresh` | Rotate refresh token | public (refresh token) |
| POST | `/auth/device-session` | Bind the session to a registered device (Ed25519 proof, body hash) | - |
| POST | `/auth/logout` | Revoke current session | — |
| POST | `/auth/logout-all` | Revoke every session | — |
| POST | `/auth/forgot-password` | Start reset | public |
| POST | `/auth/reset-password` | Complete reset | public (token) |
| POST | `/auth/social/google` | Sign in with a Google ID token (GIS) | public |
| POST | `/auth/device-link/start` | Start browser-mediated desktop sign-in (PKCE + Ed25519 key) — *ADR-021* | public |
| GET | `/auth/device-link/codes/{user_code}` | Inspect a pending desktop sign-in code in the web browser — *ADR-021* | signed-in user |
| POST | `/auth/device-link/approve` | Approve or deny a pending desktop sign-in code — *ADR-021* | signed-in user |
| POST | `/auth/device-link/poll` | Poll & exchange an approved desktop sign-in code (PKCE verifier + Ed25519 proof) — *ADR-021* | public |
| GET | `/auth/me` | Current user + permissions (`full_name`, derived `first_name`/`last_name`, `has_password`) | - |
| PATCH | `/auth/me` | Update my first and last name (`first_name`, `last_name`) | - |
| POST | `/auth/me/password` | Change my password (`current_password`, `new_password`) | - |
| GET | `/auth/sessions` | My sessions | - |
| DELETE | `/auth/sessions/{id}` | Revoke a session | - |
| GET | `/auth/verify` | ForwardAuth endpoint (internal) | internal |

**Profile and password.** Users have one canonical `full_name` stored on `users`; `GET /auth/me`
derives `first_name` as the first word and `last_name` as the remainder (so a compound surname stays
together) and reports `has_password` (false for Google-only accounts). `PATCH /auth/me` accepts
`{ "first_name": "Ada", "last_name": "Lovelace" }` (first required, last may be empty), collapses
whitespace, stores `full_name = "<first> <last>"` (max 160), audits `user.profile_updated`, emits
`user.updated`, and returns the updated profile. It needs no extra permission: a signed-in user can
change only their own name.

`POST /auth/me/password` accepts `{ "current_password": "...", "new_password": "..." }` and answers
`204`. The current password is verified against the stored hash (`403 invalid_password` when wrong;
`409 password_not_set` for a Google-only account), the new password must satisfy the tenant policy
(`422 validation_failed` with per-rule messages) and differ from the current one (`422
password_unchanged`). Other sessions and their refresh tokens are revoked (`password_changed`); the
current session stays signed in. The change is audited as `auth.password_changed`.

### 2.2 IAM - `/api/v1/iam`

| Method | Path | Purpose | P |
| :--- | :--- | :--- | :--- |
| GET | `/iam/users` | List tenant users | `core:user:read` |
| POST | `/iam/users` | Create user directly | `core:user:invite` |
| GET | `/iam/users/{id}` | User detail | `core:user:read` or self |
| PATCH | `/iam/users/{id}` | Update profile/status | `core:user:update` or self (limited) |
| POST | `/iam/users/{id}/roles` | Assign roles | `core:role:manage` |
| DELETE | `/iam/users/{id}/roles/{roleId}` | Remove role | `core:role:manage` |
| POST | `/iam/users/{id}/avatar/presign` | Prepare an avatar upload | self or `core:user:update` |
| POST | `/iam/users/{id}/avatar/confirm` | Confirm the uploaded avatar | self or `core:user:update` |
| GET | `/iam/users/{id}/avatar` | Read the avatar | `core:user:read` or self |

`GET /auth/me` and `GET /iam/me/profile` include `avatar_url` (relative API path) once an avatar is
set and `null` before that. The web app proxies the bytes at `GET /api/session/me/avatar` and the
upload steps at `POST /api/session/me/avatar/presign` and `POST /api/session/me/avatar/confirm`.
| GET | `/iam/me/mfa` | My MFA status (enrolled/confirmed/required/recovery codes) | self |
| POST | `/iam/me/mfa/totp/start` | Begin TOTP enrolment (secret + QR) | self |
| POST | `/iam/me/mfa/totp/confirm` | Activate enrolment, return recovery codes | self |
| POST | `/iam/me/mfa/totp/disable` | Disable MFA (password + code) | self |
| POST | `/iam/me/mfa/recovery-codes` | Regenerate recovery codes (password + code) | self |
| POST | `/iam/users/{id}/mfa/reset` | Reset another user's MFA | `core:user:update` |
| POST | `/iam/invitations` | Invite (collapses duplicate pending invite) | `core:user:invite` |
| GET | `/iam/invitations` | List invitations | `core:user:invite` |
| DELETE | `/iam/invitations/{id}` | Revoke | `core:user:invite` |
| POST | `/iam/invitations/{id}/resend` | Rotate the token and resend | `core:user:invite` |
| POST | `/iam/invitations/accept` | Accept invite | public (token) |
| GET | `/iam/invitations/preview?token=…` | Preview an invitation (email, workspace, state) | public (token) |
| GET | `/iam/roles` | List roles | `core:role:read` |
| POST | `/iam/roles` | Create custom role | `core:role:manage` |
| PATCH | `/iam/roles/{id}` | Update custom role | `core:role:manage` |
| DELETE | `/iam/roles/{id}` | Delete custom role | `core:role:manage` |
| GET | `/iam/permissions` | Permission catalogue | `core:role:read` |
| GET | `/iam/audit` | Audit log query | `report:audit:view` |
| GET | `/iam/notifications` | My notifications and unread count | signed-in user |
| POST | `/iam/notifications/{id}/read` | Mark one notification read | owner of the notification |
| POST | `/iam/notifications/read-all` | Mark all my notifications read | signed-in user |
| GET | `/iam/me/notification-preferences` | My per-type channel preferences | signed-in user |
| PUT | `/iam/me/notification-preferences/{type}` | Update in-app/email for one type | signed-in user |
| GET | `/iam/me/push-tokens` | My push destinations (no bearer value) | signed-in user |
| POST | `/iam/me/push-tokens` | Register or refresh a push token | signed-in user |
| DELETE | `/iam/me/push-tokens/{id}` | Remove one of my push tokens | signed-in user |
| GET | `/iam/api-keys` | List tenant API keys (hash/prefix only) | `core:apikey:manage` |
| POST | `/iam/api-keys` | Create a key (returns the plaintext once) | `core:apikey:manage` |
| POST | `/iam/api-keys/{id}/revoke` | Revoke a key | `core:apikey:manage` |
| POST | `/auth/api-key/exchange` | Exchange `X-API-Key` for a 15-minute token | public (key) |
| GET | `/iam/webhooks` | List webhook endpoints with last delivery | `core:webhook:manage` |
| POST | `/iam/webhooks` | Create an endpoint (returns the secret once) | `core:webhook:manage` |
| PATCH | `/iam/webhooks/{id}` | Update name/URL/events/active | `core:webhook:manage` |
| DELETE | `/iam/webhooks/{id}` | Delete an endpoint and its log | `core:webhook:manage` |
| GET | `/iam/webhooks/event-types` | Subscribable event catalogue | `core:webhook:manage` |
| POST | `/iam/webhooks/{id}/test` | Queue a test delivery (202) | `core:webhook:manage` |
| GET | `/iam/webhooks/{id}/deliveries` | Recent delivery log | `core:webhook:manage` |
| GET | `/iam/me/export` | Self-service GDPR JSON export (profile, sessions, entries, capture metadata) | signed-in user |
| POST | `/iam/me/erasure` | Request erasure of my account and monitoring data | signed-in user |
| GET | `/iam/me/erasure/{id}` | Erasure job status | signed-in user (own job) |

> **Erasure (NFR-SEC-07)**: the job anonymises the identity (name, email, avatar, job title),
> removes credentials, social accounts, sessions and notifications, and asks Monitoring to destroy
> captures, heartbeats, sessions and devices. Anonymised work history is retained for tenant
> reporting. The last active `OWNER` cannot erase themselves (`409 last_owner`); monitoring data
> removal is fail-fast so the job reports `FAILED` rather than silently leaving blobs behind.

#### 2.2.1 Notifications and push delivery — *ADR-027*

In-app notifications are created from domain events by the IAM consumer. `item.assigned` also sends
a digest-safe email (subject `"N items assigned to you"`) with the item key/title, the project name
and an absolute link; there are no tracking pixels or per-recipient tokens. Email failures are
logged and never fail the event consumer; duplicates are skipped by `source_event_id`.

**Preferences (ADR-032).** `GET /iam/me/notification-preferences` returns every catalogue type with
its effective `in_app`/`email` values; `PUT /iam/me/notification-preferences/{type}` body
`{ "in_app": true, "email": false }` stores an override. A missing row means the type defaults.
The consumer checks both channels independently before creating the in-app row or sending email.
Security email (password reset, invitations, device-link approval) bypasses these preferences, and
push is governed by mobile device enrollment.

`POST /iam/me/push-tokens` body `{ "token": "…", "provider": "FCM" | "APNS" | "WEB",
"platform": "ANDROID" | "IOS" | "WEB", "device_name": "…" }` registers or refreshes a destination
(re-registration updates `last_seen_at`). `GET` lists provider/platform/device/last-seen but never
returns the bearer token. `DELETE` removes one of the caller's tokens.

From `P2-T10` the registry has a consumer (ADR-039): the IAM event consumer sends `item.assigned`
to a user's `FCM` tokens with FCM HTTP v1, carrying `data: { type, link }` so a tap can deep link.
Delivery is disabled unless `PUSH_ENABLED=true` and `FCM_SERVICE_ACCOUNT_JSON` are configured; a
token FCM reports `UNREGISTERED` is deleted. APNs rows are stored but not sent until the iOS build
(`P2-T13`). Assignment notification links are
`/projects/{project_id}/backlog?item={item_id}`; the `item` parameter is additive and the web
ignores it.

#### 2.2.2 Public API keys and outbound webhooks — *ADR-029*

**API keys.** `POST /iam/api-keys` body `{ "name": "Reporting", "scopes": ["task:item:view"],
"expires_in_days": 365 }` returns the key **once**:

```json
{ "data": { "id": "018f…", "name": "Reporting", "prefix": "ns_live_ab12cd34ef56",
  "scopes": ["task:item:view"], "status": "ACTIVE", "key": "ns_live_ab12cd34ef56_…" } }
```

Scopes are permission codes and must be a subset of the creator's permissions; integration
management (`core:apikey:manage`, `core:webhook:manage`) cannot be granted to a key. `GET` lists
keys without the plaintext and derives `ACTIVE`/`EXPIRED`/`REVOKED`; `POST …/revoke` is idempotent
(204).

Exchange the key for a normal access token:

```http
POST /api/v1/auth/api-key/exchange
X-API-Key: ns_live_…
```

```json
{ "data": { "access_token": "eyJ…", "token_type": "bearer", "expires_in": 900,
  "scopes": ["task:item:view"], "tenant_id": "018f…" } }
```

The token carries the key's tenant and scopes, `roles=["API_KEY"]`, and works on every existing
gateway/service route. Cache it until expiry (15 minutes) and exchange again. A revoked or expired
key returns `401 invalid_api_key`; tokens already issued live until they expire. The token cannot
manage integrations.

**Webhooks.** `POST /iam/webhooks` body
`{ "name": "Warehouse", "url": "https://example.com/hook", "event_types": ["item.created",
"item.assigned"], "description": "…", "active": true }` returns the endpoint plus a one-time
`secret`. `PATCH`/`DELETE` manage it; `POST …/test` queues a `webhook.test` delivery (202);
`GET …/deliveries` returns the recent log (`PENDING`/`DELIVERED`/`FAILED`, attempts, response
status, last error).

Each delivery is a POST with JSON `{ id, type, occurred_at, tenant_id, aggregate_id, actor_id,
version, data }` and headers `X-NeatSprint-Signature: sha256=<hmac>`, `X-NeatSprint-Event`,
`X-NeatSprint-Delivery`. Signature is HMAC-SHA256 over the raw body using the endpoint secret.
Five attempts with 30 s / 2 m / 10 m / 1 h / 6 h backoff; a non-2xx, timeout or blocked destination
counts as a failure. Destinations that resolve to private/loopback addresses are refused unless
`WEBHOOK_ALLOW_PRIVATE_HOSTS` is enabled (local only).

> **Tenancy note (ADR-012)**: a tenant has many users, and each user logs in independently. Email
> addresses are globally unique, so an invitation for an email that already belongs to another
> tenant returns `409 email_unavailable` with neutral copy (never naming the other tenant). A
> tenant admin can invite, deactivate and re-role any number of users within their seat limit.

### 2.3 Core — `/api/v1/core`

| Method | Path | Purpose | P |
| :--- | :--- | :--- | :--- |
| GET | `/core/tenants/current` | Tenant detail | — |
| PATCH | `/core/tenants/current` | Update tenant | `core:tenant:update` |
| GET | `/core/tenants/current/settings` | Settings | — |
| PATCH | `/core/tenants/current/settings` | Update settings | `core:tenant:update` |
| GET | `/core/applications` | Module registry | — |
| GET | `/core/tenant-applications` | Enabled modules | — |
| PUT | `/core/tenant-applications/{code}` | Enable/disable | `core:tenant:update` |
| GET | `/core/plans` | Available plans | — |
| GET | `/core/usage` | Seats/projects usage | `core:tenant:read` |
| POST | `/core/tenants` | Provision tenant (operator) | `platform:tenant:create` |

**Agent version policy and device trust (`IMP-AGT-04` / `IMP-AGT-06`, ADR-049):**
`GET/PATCH /core/tenants/current/settings` include nullable `min_agent_version` (semver `x.y.z`;
explicit `null` clears it), `enforce_agent_version` (default `false` = log-only) and
`require_managed_devices` (default `false`). The deployment `PLATFORM_MIN_AGENT_VERSION` floor can
raise but never lower the effective minimum and is always enforced. Core's internal
`GET /internal/tenants/{id}/agent-policy?agent_version=` returns `tenant_min_version`,
`platform_min_version`, `effective_min_version`, `enforce_tenant_version`, `status`
(`NOT_CONFIGURED`, `COMPLIANT`, `LOG_ONLY`, `UPGRADE_REQUIRED`), `enforced`, `allowed` and
`require_managed_devices`. Unknown or missing versions count as below a configured policy.

When `require_managed_devices` is true, Monitoring session start/heartbeat/capture-leases and
Worklog `/work/start` / `/work/sync` reject a device whose `trust_level` is not `MANAGED` (or a
future `ATTESTED` tier) with `403 managed_device_required`. Monitoring sessions without a device
are also rejected while the tenant requires managed devices.

### 2.4 Task — `/api/v1/tasks`

| Method | Path | Purpose | P |
| :--- | :--- | :--- | :--- |
| GET | `/tasks/projects` | List projects | `task:project:view` |
| POST | `/tasks/projects` | Create project | `task:project:create` |
| GET | `/tasks/search?q=` | Search visible projects and items | `task:item:view` |
| GET | `/tasks/my-day` | Dashboard aggregate (projects, active sprints, assigned items, completions) | `task:item:view` |
| GET | `/tasks/projects/{id}` | Project detail | `task:project:view` |
| PATCH | `/tasks/projects/{id}` | Update | `task:project:edit` |
| POST | `/tasks/projects/{id}/archive` | Archive | `task:project:archive` |
| GET | `/tasks/projects/{id}/teams` | Project teams | `task:project:view` |
| PUT | `/tasks/projects/{id}/teams` | Set teams | `task:project:edit` |
| GET | `/tasks/projects/{id}/views` | My saved views (optional `view_type`) | `task:item:view` |
| POST | `/tasks/projects/{id}/views` | Save a view | `task:item:view` |
| DELETE | `/tasks/projects/{id}/views/{viewId}` | Delete my saved view | `task:item:view` |
| GET | `/tasks/projects/{id}/backlog` | Backlog list | `task:item:view` |
| GET | `/tasks/projects/{id}/board` | Board payload | `task:item:view` |
| POST | `/tasks/backlog` | Create item | `task:item:create` |
| GET | `/tasks/backlog/{id}` | Item detail | `task:item:view` |
| PATCH | `/tasks/backlog/{id}` | Update item | `task:item:edit` |
| DELETE | `/tasks/backlog/{id}` | Soft delete | `task:item:delete` |
| POST | `/tasks/backlog/{id}/transition` | Status change | `task:item:transition` |
| POST | `/tasks/backlog/{id}/assign` | Assign/unassign | `task:item:assign` |
| POST | `/tasks/backlog/{id}/rank` | Reorder | `task:item:edit` |
| GET | `/tasks/backlog/{id}/history` | Change history | `task:item:view` |
| GET | `/tasks/backlog/{id}/comments` | Comments | `task:item:view` |
| POST | `/tasks/backlog/{id}/comments` | Add comment | `task:item:comment` |
| PATCH | `/tasks/comments/{commentId}` | Edit a comment | author or `task:item:moderate` |
| DELETE | `/tasks/comments/{commentId}` | Soft-delete a comment | author or `task:item:moderate` |
| GET | `/tasks/backlog/{id}/attachments` | List attachments | `task:item:view` |
| POST | `/tasks/backlog/{id}/attachments/presign` | Presign upload | `task:item:edit` |
| POST | `/tasks/backlog/{id}/attachments` | Confirm the uploaded attachment | `task:item:edit` |
| GET | `/tasks/attachments/{attachmentId}/url` | Download link | `task:item:view` |
| GET | `/tasks/sprints?project_id=` | List sprints | `task:sprint:view` |
| POST | `/tasks/sprints` | Create sprint | `task:sprint:manage` |
| PATCH | `/tasks/sprints/{id}` | Update name, goal or dates | `task:sprint:manage` |
| GET | `/tasks/sprints/{id}/items` | Items committed to a sprint | `task:sprint:view` |
| POST | `/tasks/sprints/{id}/start` | Start | `task:sprint:manage` |
| POST | `/tasks/sprints/{id}/complete` | Complete + carry-over | `task:sprint:manage` |
| POST | `/tasks/sprints/{id}/items` | Add items to sprint | `task:sprint:manage` |
| DELETE | `/tasks/sprints/{id}/items/{itemId}` | Remove item | `task:sprint:manage` |
| GET | `/tasks/projects/{id}/github` | List GitHub repository mappings | `task:project:view` |
| POST | `/tasks/projects/{id}/github` | Map a repository (returns the secret once) | `task:project:edit` |
| PATCH | `/tasks/projects/{id}/github/{linkId}` | Toggle auto-DONE on merge | `task:project:edit` |
| DELETE | `/tasks/projects/{id}/github/{linkId}` | Remove a mapping | `task:project:edit` |
| GET | `/tasks/backlog/{id}/links` | Commits and PRs linked to an item | `task:item:view` |
| POST | `/tasks/github/webhook/{linkId}` | GitHub webhook receiver (HMAC) | public (signature) |

**GitHub linking (ADR-028).** `POST /tasks/projects/{id}/github` body
`{ "repository": "owner/repo", "auto_done_on_merge": false }` returns the mapping plus a one-time
`secret` and `webhook_url`. Configure that URL in GitHub → Settings → Webhooks (content type
`application/json`, secret as returned). `push` and `pull_request` events are verified with
`X-Hub-Signature-256` before parsing; item keys in commit messages, PR titles/bodies and branch
names are linked. PR state tracks `OPEN`/`CLOSED`/`MERGED`; when `auto_done_on_merge` is on and a
linked PR merges, a valid transition moves the item to `DONE`. Unsupported events return `202`
ignored.

**Contract gaps.** Sprint editing and comment edit/soft-delete are implemented (2026-12-08). The
`GET /tasks/sync?since=` is implemented (2026-12-20) for the desktop task delta: it returns
accessible `projects`, `sprints`, active `items` and `deleted_item_ids` changed after an optional
UTC `since` cursor (omitted returns a full non-deleted snapshot), plus `server_time` for the next
cursor. The desktop agent still pulls `/tasks/projects`
and each project backlog instead. It is tracked in `PRE_PHASE2_CLOSEOUT.md` §6. Comment edits set
`edited_at`; the list payload now returns it.

**Project visibility.** A project with no linked teams is visible to every tenant member. When
teams are linked, only members of a linked team may list or open it; holders of
`task:project:create` (manager, admin, owner) always retain access. Denied requests return `404`
so project existence is not disclosed. Team membership is resolved through the Team internal API
and cached for 60 s per process; `team.member_added` / `team.member_removed` events invalidate the
affected entry immediately. Project-to-team mapping is read on every request, so mapping
changes take effect immediately.

**Assignees.** Creating, editing or assigning an item validates the assignee with IAM: the user
must exist, be `ACTIVE`, and — when the project has linked teams — belong to at least one of them.
Outsiders return `422 assignee_not_eligible`; an unreachable IAM returns
`503 dependency_unavailable`.

### 2.5 Team — `/api/v1/teams`

| Method | Path | Purpose | P |
| :--- | :--- | :--- | :--- |
| GET | `/teams` | List teams | `team:team:view` |
| POST | `/teams` | Create team | `team:team:manage` |
| GET | `/teams/{id}` | Detail | `team:team:view` |
| PATCH | `/teams/{id}` | Update | `team:team:manage` or team lead |
| POST | `/teams/{id}/members` | Add member | `team:member:manage` or lead |
| DELETE | `/teams/{id}/members/{userId}` | Remove member | `team:member:manage` or lead |
| GET | `/teams/{id}/members` | List members | `team:team:view` |

### 2.6 Worklog — `/api/v1/work`

| Method | Path | Purpose | P |
| :--- | :--- | :--- | :--- |
| POST | `/work/start` | Start timer | `work:timer:start` |
| POST | `/work/stop` | Stop timer | `work:timer:start` |
| POST | `/work/timer/stop-remote` | Ask the desktop agent to stop the timer (`P2-T11`) | `work:timer:start` |
| GET | `/work/current` | Current session | — |
| GET | `/work/today` | Dashboard totals: open session, tracked and idle seconds today | `work:log:view_own` |
| POST | `/work/pause` | Pause (idle) | `work:timer:start` |
| POST | `/work/resume` | Resume | `work:timer:start` |
| POST | `/work/idle` | Report idle segment | `work:timer:start` |
| POST | `/work/sync` | Batch offline entries | `work:log:write` |
| GET | `/work/entries` | List entries | `work:log:view_own` / `view_team` |
| POST | `/work/entries` | Manual entry | `work:log:write` |
| PATCH | `/work/entries/{id}` | Edit entry | owner + `work:log:write` |
| DELETE | `/work/entries/{id}` | Delete entry | owner within 24 h |
| GET | `/work/timesheet` | Weekly aggregate | `work:log:view_own` / `view_team` / `view_all` |
| GET | `/work/export` | Timesheet CSV (`from`, `to`, `user`, optional `tz_offset` minutes): Date, Started, Ended, Tracked, Effective, Source, project/item/sprint **names**, Comment, Timezone; no ids | `report:export` |
| PATCH | `/work/idle/{id}` | Edit the note on an idle segment | entry owner or `work:log:edit_any` |
| POST | `/work/idle/{id}/review` | Approve/reject/reset an idle segment | `work:idle:review` + view scope |

`POST /work/stop` accepts `elapsed_seconds`, an optional idempotency `client_id` and an optional
`comment` (≤ 2000 characters) describing the work carried out. The stop comment overrides the one
recorded at `/work/start`, is stored on the work session and becomes the `comment` of the created
time entry; omitting it keeps the session comment.

**Timer ownership (ADR-040 amendment).** `/work/start` binds the session to the authenticated
device: a device-bound token always uses its own `did`, a body `device_id` that contradicts it is
`422 invalid_device`, and the named device must belong to the caller in Monitoring (`422
invalid_device` otherwise). One open session per user is enforced: a start from a **second desktop**
answers `409 session_on_other_device` and leaves the first timer untouched; the same device retry
keeps `409 session_exists` (the crash-restart path). To move to another desktop, stop the first
timer there or from the phone.

**Remote timer stop (ADR-040).** `POST /work/timer/stop-remote` answers `202 Accepted` and queues a
`STOP_TIMER` device command in Monitoring for the agent that owns the open session. The desktop
stops its own timer on its next 20-second poll, so the entry keeps the idle segments and client id a
local stop would have produced. `409 no_device` means the timer was started on the web (or the
device id is not a UUID) and the caller should use `/work/stop`; `409 device_not_found` means the
device was revoked; `404 no_active_session` means nothing is running. A pending `STOP_TIMER` for the
same device is reused, so a double tap stops once. If the agent is offline the command waits and is
applied when it reconnects.

`GET /work/entries` accepts `from`, `to`, `user_id` and `item_id`. The item filter powers the
drawer's Time tab and always returns the caller's own entries (or the target user's when the
caller holds `work:log:view_team`/`view_all`).

**Agent policy gate (`IMP-AGT-04`, ADR-049):** Device-backed `/work/start` and
`/work/sync` carry optional `agent_version` and are evaluated against the tenant/platform
policy. A blocked agent receives `426 agent_upgrade_required`; log-only decisions allow the
request with `X-Agent-Policy: LOG_ONLY` and write an `agent.policy_logged` outbox event plus
an IAM audit record; enforced blocks do the same with `agent.policy_blocked`. Web requests
without a device skip the gate, and old agents stay compatible while the policy is off.

#### 2.6.1 Idle review and effective time (ADR-025)

`POST /work/stop` and `POST /work/sync` accept an optional `idle_segments` array; each item is
`{ "started_at", "ended_at", "idle_seconds" }` (1–20 items). When present, the worklog stores one
`idle_segments` row per period with `review_state = PENDING` and the `IDLE at HH:MM` comment.
Entries that only carry the legacy totals (`idle_seconds`/`idle_note`) are materialised as one
synthetic PENDING segment on read, so old agents keep working.

Each entry returned by `/work/timesheet` (and `/work/entries`) carries:

- `idle_segments[]`: `id`, `entry_id`, `started_at`, `ended_at`, `idle_seconds`, `comment`, `note`,
  `resolution`, `review_state` (`PENDING` | `APPROVED` | `REJECTED`), `reviewed_by`, `reviewed_at`.
  `comment` is the server-generated `IDLE at HH:MM` marker (formatted in UTC for storage); clients
  that show local time should format `started_at` in the viewer's timezone instead.
- `effective_seconds`: `max(0, duration_seconds − Σ idle where review_state != APPROVED)`.
- `verification_state`: `VERIFIED` or `UNVERIFIED`; `verification_reasons`: array of stable codes
  (`MANUAL`, `LEGACY`, `OFFLINE_NO_LEASE`, `CLOCK_SKEW`, `NO_HEARTBEAT`, `IMPORT`, `EDITED`, ...).
  `VERIFIED` requires a server work session with heartbeat/clock-skew checks within policy; totals
  are unchanged and both fields appear on entry APIs, timesheet rows, events and reports.

`/work/timesheet` also returns `total_effective_seconds` and per-day `effective_seconds`. The
`/work/export` CSV appends `Verification` and `Reasons` columns before `Timezone`.
`GET /work/timesheet?user={uuid}` targets a subordinate when the caller holds `view_team`
(team-scoped) or `view_all`; `user_id` is accepted as an alias for compatibility.

`PATCH /work/idle/{id}` body `{ "note": "…" }` (≤ 500 chars, `null` clears). Only the entry owner
may edit the note (or `work:log:edit_any`). Once a segment is `APPROVED` the endpoint returns
`409 idle_note_locked` for every caller; a supervisor resets it to `PENDING` to reopen it.

`POST /work/idle/{id}/review` body `{ "state": "APPROVED" | "REJECTED" | "PENDING" }`. The caller
needs `work:idle:review` **and** a view permission covering the target:
`work:log:view_all`, or `work:log:view_team` scoped to the target's teams. Self-review is
forbidden. A reviewed segment may be reset to `PENDING`; effective time recalculates immediately.
See §3.7 for payload examples.

### 2.7 Monitoring — `/api/v1/monitor`

| Method | Path | Purpose | P |
| :--- | :--- | :--- | :--- |
| POST | `/monitor/devices` | Register device | — |
| GET | `/monitor/devices` | My devices | — |
| DELETE | `/monitor/devices/{id}` | Revoke device | `monitor:device:manage` or self |
| POST | `/monitor/devices/{id}/wipe` | Remote wipe | `monitor:device:manage` |
| POST | `/monitor/devices/{id}/suspend` | Suspend a device | `monitor:device:manage` |
| POST | `/monitor/devices/{id}/capture-leases` | Issue or renew the device's capture lease | `work:timer:start` (self) |
| POST | `/monitor/capture-deletions` | Signed deletion intent/tombstone for a lease slot | `work:timer:start` (device-bound owner) |
| GET | `/monitor/capture-gaps` | Manager list of reconciled capture gaps | `monitor:data:view_team` |
| GET | `/monitor/admin/devices` | Admin device inventory: version, heartbeat, policy state, trust tier, recent gaps/deletions | `monitor:device:manage` |
| POST | `/monitor/admin/devices/{id}/trust` | Approve (`MANAGED`) or revoke (`STANDARD`) managed-device trust; audited | `monitor:device:manage` |
| GET | `/monitor/devices/{id}/commands` | Pending device commands | self or `monitor:device:manage` |
| POST | `/monitor/devices/{id}/commands/{commandId}/ack` | Acknowledge command | self or `monitor:device:manage` |
| POST | `/monitor/sessions/start` | Start monitoring session | `work:timer:start` |
| POST | `/monitor/sessions/{id}/heartbeat` | Activity pulse | `work:timer:start` |
| POST | `/monitor/sessions/{id}/stop` | Stop session | `work:timer:start` |
| POST | `/monitor/screenshots` | Upload (pending) | `work:timer:start` |
| POST | `/monitor/screenshots/presign` | Presigned PUT | `work:timer:start` |
| GET | `/monitor/screenshots/mine` | My gallery | — |
| DELETE | `/monitor/screenshots/{id}` | Privacy delete | owner, inside window |
| POST | `/monitor/screenshots/{id}/promote` | Share early (visible now) | owner |
| GET | `/monitor/screenshots` | Manager gallery | `monitor:data:view_team` / `view_all` |
| GET | `/monitor/screenshots/{id}/content` | Decrypt + stream | owner or `monitor:data:view_*` |
| GET | `/monitor/sessions` | Session list | `monitor:data:view_team` |
| GET | `/monitor/transparency` | Personal log | self |
| GET | `/monitor/policy` | Effective capture policy | — |

For `monitor:data:view_team` without `view_all`, `/monitor/screenshots`, `/monitor/sessions`,
`/monitor/capture-gaps` and `/monitor/screenshots/{id}/content` are limited to the caller and
members of their teams resolved through Team `/internal/users/{id}/scope`; tenant `OWNER`
accounts are excluded from another user's team scope. Out-of-scope captures are omitted (or
`404` for content/filter), and a failed scope lookup returns `503`. `view_all` (OWNER) sees the
whole tenant.

`from`/`to` on `/monitor/screenshots`, `/monitor/screenshots/mine`, `/monitor/sessions`,
`/monitor/capture-gaps` and `/monitor/transparency` are calendar days in the tenant's configured
timezone (`tenant_settings.timezone`, read through Core `GET /internal/tenants/{id}/display-settings`;
UTC fallback when missing or invalid) and are converted to UTC query bounds. Response timestamps
stay UTC ISO values; the web renders them in the tenant timezone and labels the zone.

**Capture leases and signed receipts (`IMP-AGT-01`, ADR-049):**

`POST /monitor/devices/{id}/capture-leases` returns the device's ACTIVE lease (`id`, `tenant_id`,
`user_id`, `device_id`, `seed`, `issued_at`, `expires_at`, `min_interval_seconds`,
`max_interval_seconds`, `max_slots`, `status`). In the last hour before expiry it closes the old
lease and issues a fresh one. Slot `i` is `min_interval_seconds +` the first 8 bytes (big-endian)
of `SHA-256("neatsprint-capture-slot-v1" || seed_bytes || i_be_u64)` modulo
`(max-min+1)` seconds after the previous slot; slots after `expires_at` do not exist.

`POST /monitor/screenshots` accepts optional lease fields `lease_id`, `slot_index`,
`client_capture_id` (UUIDv7), `ciphertext_sha256` (SHA-256 of the uploaded file bytes),
`prev_hash` and `receipt_signature`. All six are required together. The receipt signs canonical
sorted-key compact JSON over `captured_at` (UTC milliseconds `...Z`), `ciphertext_sha256`,
`client_id`, `device_id`, `lease_id`, `prev_hash`, `slot_index`, `tenant_id`, `user_id` with the
device Ed25519 key; `receipt_hash = SHA-256(canonical)` becomes the lease's next chain head.
Screenshot payloads expose `verification_state` (`VERIFIED` or `LEGACY_UNVERIFIED`), `lease_id`,
`slot_index` and `client_capture_id`. Omitting all lease fields keeps legacy uploads accepted with
`LEGACY_UNVERIFIED`.

Stable errors: `capture_lease_not_found` (404), `capture_slot_invalid` (422; unknown/mistimed/
expired slot), `capture_receipt_invalid` (422; bad signature/content hash), `capture_receipt_duplicate`
(409; same slot or capture id with different contents), `capture_receipt_out_of_order` (409;
`prev_hash` does not match the lease chain head). An identical retry with the same
`client_capture_id` returns the original capture. Expected slots are computed only inside active
heartbeat-covered intervals; sleep/power-off/lock/untracked periods create no expectations. The
`/monitor/policy` response adds `capture_min_interval_seconds`, `capture_max_interval_seconds`,
`capture_lease_hours` and `verification_states`.

**Agent policy (`IMP-AGT-04`, ADR-049):** Device registration accepts `agent_version`.
`/monitor/devices/{id}/capture-leases`, `/monitor/sessions/start` and
`/monitor/sessions/{id}/heartbeat` evaluate the tenant/platform policy using the reported or
stored version. Blocked agents get `426 agent_upgrade_required`; log-only responses carry
`X-Agent-Policy: LOG_ONLY`. Notable decisions/transitions enqueue `agent.policy_logged`/
`agent.policy_blocked`/`agent.policy_compliant` and append IAM audit records. Device payloads
add `agent_version`, `last_heartbeat_at`, `policy_state`, `policy_checked_at` and
`trust_level` (`STANDARD`/`MANAGED`). `GET /monitor/admin/devices?user_id=&status=`
(`monitor:device:manage`) returns `{policy, devices}`, where `policy` carries the tenant
minimum, enforcement mode, platform floor, effective minimum and `require_managed_devices`, and
each device includes recent capture gaps/deletions and counts.

**Managed-device trust (`IMP-AGT-06`, ADR-049/ADR-050):** `POST /monitor/admin/devices/{id}/trust`
accepts `{trust_level: "MANAGED" | "STANDARD", reason?}` for `monitor:device:manage`. Approval
sets the administrative trust tier on the registered device key, appends an IAM audit entry
(`device.trust_approved` / `device.trust_revoked`) and enqueues `device.trust_changed` (with
`previous_trust_level`, `trust_level`, fingerprint hash and optional reason). Repeating the same
tier is an idempotent `200`; a revoked device returns `409 device_revoked`. `MANAGED` is not
hardware attestation and `ATTESTED` is a reserved future tier/hook, not accepted by this route.
When `require_managed_devices` is true, capture leases, monitoring session start/heartbeat and
Worklog timer start/offline sync reject non-managed devices with `403 managed_device_required`.
The internal device lookup exposes `trust_level` for Worklog.

**Deletion intents and gaps (`IMP-AGT-02`, ADR-049):**

`POST /monitor/capture-deletions` takes `{lease_id, slot_index, client_id, slot_time, signature}`.
The device signs canonical sorted-key compact JSON for `DELETE_CAPTURE`:
`{action:"DELETE_CAPTURE", client_id, device_id, lease_id, slot_index, slot_time, tenant_id, user_id}`
(`slot_time` equals the scheduled slot in UTC milliseconds). The server requires a device-bound
session for the lease's active device and records a tombstone in `capture_deletions` even when
the slot was never uploaded; if an uploaded screenshot exists it must still be inside the privacy
window and its blob/embeddings are destroyed with a `DeletionAudit` row. Repeating a slot returns
the existing tombstone (200); errors are `capture_lease_not_found` (404), `capture_slot_invalid`
or `capture_deletion_invalid` (422), `window_closed`, `device_required` or `permission_denied`
(403). Web `DELETE /monitor/screenshots/{id}` on a leased capture also writes a `WEB` tombstone
and clears any gap for that slot.

The reconciliation worker processes closed/expired leases, computes expected slots only from
heartbeat-covered awake intervals, ignores slots with a receipt or deletion intent, and inserts
`capture_gaps` (`reason=MISSING_CAPTURE`) idempotently. Counters:
`neatsprint_capture_gaps_total{reason}` and `neatsprint_capture_deletions_total{source}`.
`GET /monitor/transparency` adds `capture_gaps` and `capture_deletions` arrays (metadata only);
`GET /monitor/capture-gaps?user_id=&from=&to=` lists gaps for permitted managers.

**Deletion contract** (important):

```http
DELETE /api/v1/monitor/screenshots/{id}
→ 204 No Content            # blob + embeddings destroyed, tombstone written
→ 403 window_closed         # after privacy window
→ 404 not_found             # foreign tenant or unknown
→ 409 deletion_in_progress  # retry shortly
```

### 2.8 Reports — `/api/v1/reports`

| Method | Path | Purpose | P |
| :--- | :--- | :--- | :--- |
| GET | `/reports/time` | Time by project/user/team; rows and totals add `verified_seconds`/`unverified_seconds` | `report:productivity:view` |
| GET | `/reports/completion` | Created vs completed (agile permission) | `report:agile:view` |
| GET | `/reports/velocity` | Velocity, last N sprints | `report:agile:view` |
| GET | `/reports/burndown` | Sprint burndown | `report:agile:view` |
| GET | `/reports/monitoring` | Activity + deletion summary | `report:monitoring:view` |
| GET | `/reports/transparency` | Personal transparency | self |
| GET | `/reports/projection` | Projection health and lag | `report:audit:view` |
| GET | `/reports/export` | Immediate CSV export | `report:export` |
| POST | `/reports/exports` | Queue an export job (202) | `report:export` |
| GET | `/reports/exports` | My export jobs | `report:export` |
| GET | `/reports/exports/{id}` | Read one export job status (owner/tenant scoped) | `report:export` |
| GET | `/reports/exports/{id}/download` | Download a completed export | `report:export` |

`GET /reports/exports/{id}` returns the job status payload for its owner and `404 not_found` for
foreign rows. Backfill is internal: `POST /internal/backfill` (§4).

### 2.9 Chat (P2) - `/api/v1/chat` — *ADR-030*

| Method | Path | Purpose | Permission |
| :--- | :--- | :--- | :--- |
| GET | `/chat/channels` | My channels with unread counts | `chat:channel:view` |
| POST | `/chat/channels` | Create a team channel | `chat:channel:manage` + team membership |
| PATCH | `/chat/channels/{id}` | Rename, edit description, archive toggle | `chat:channel:manage` |
| DELETE | `/chat/channels/{id}` | Delete the channel for everyone (soft delete; history kept for audit, archive is the `archived` field on PATCH) | `chat:channel:manage` |
| GET | `/chat/channels/{id}/messages` | History (`before` cursor + `limit`) | `chat:channel:view` |
| POST | `/chat/channels/{id}/messages` | Send (`body`, optional `client_id`, `mentions`) | `chat:message:send` + membership |
| PATCH | `/chat/messages/{id}` | Edit own within the edit window | `chat:message:send` |
| DELETE | `/chat/messages/{id}` | Soft delete own, or any with moderate | `chat:message:send` / `chat:message:moderate` |
| POST | `/chat/messages/{id}/report` | Report another member's message | `chat:channel:view` + membership |
| GET | `/chat/reports` | Moderator queue (`status=OPEN/RESOLVED/DISMISSED/ALL`) | `chat:message:moderate` |
| GET | `/chat/reports/count` | Open report count | `chat:message:moderate` |
| POST | `/chat/reports/{id}/resolve` | Delete the message or dismiss (`action`, `note`) | `chat:message:moderate` |
| POST | `/chat/channels/{id}/read` | Mark read up to a message | `chat:channel:view` |
| PATCH | `/chat/channels/{id}/standup` | Daily scrum reminder config (`enabled`, `time`, `prompt`) | `chat:channel:manage` |
| POST | `/chat/channels/{id}/standup` | Post a daily scrum update (`yesterday`, `today`, `blockers`) | `chat:message:send` + membership |
| POST | `/chat/tickets` | Mint a single-use WebSocket ticket (`client` = `WEB`/`DESKTOP`/`MOBILE`) | signed-in user |
| GET | `/chat/ws?ticket=` | WebSocket upgrade | ticket |

Channels belong to a team; membership is checked against the Team service and a failed lookup
returns `503 dependency_unavailable` (fail closed). `chat:channel:manage` holders may read tenant
channels for moderation but must be a member to post. Message bodies accept
`@[Display Name](uuid)` mention tokens; the stored `mentions` array also unions explicit ids.
`client_id` is idempotent per channel: reposting it returns the original message. Sends are
rate-limited per user per minute (`429 rate_limited` with `Retry-After`), and archived channels
reject new messages (`409 channel_archived`).

**WebSocket protocol.** `POST /chat/tickets` accepts an optional
`{ "client": "WEB" | "DESKTOP" | "MOBILE" }` (default `WEB`; an unknown value is `422`) and returns
`{ ticket, expires_in, ws_path }`. Connect to `/api/v1/chat/ws?ticket=…`; the ticket is single-use
and valid for 60 seconds. Presence is per user with the clients they hold connections from, so one
person on the web and the desktop app appears once with both. Server messages:

```json
{ "type": "ready", "user_id": "…", "client": "WEB", "user_ids": ["…"], "users": [{ "user_id": "…", "clients": ["WEB"] }] }
{ "type": "presence", "user_ids": ["…"], "users": [{ "user_id": "…", "clients": ["DESKTOP", "WEB"] }] }
{ "type": "subscribed", "channel_id": "…" }
{ "type": "message", "channel_id": "…", "message": { … } }
{ "type": "message_updated", "channel_id": "…", "message": { … } }
{ "type": "message_deleted", "channel_id": "…", "id": "…" }
{ "type": "typing", "channel_id": "…", "user_id": "…" }
{ "type": "pong" }
```

Client messages: `{"type":"subscribe","channel_id":…}`, `{"type":"unsubscribe",…}`,
`{"type":"typing","channel_id":…}` and `{"type":"ping"}`. The socket carries live updates only;
sending stays on HTTP so idempotency and rate limits apply uniformly. Fan-out, typing and presence
use Redis Pub/Sub; presence is a tenant-scoped hash refreshed by socket activity.

A socket lives at most **30 minutes** (`CHAT_WS_MAX_MINUTES`): the server sends
`{"type":"reconnect"}`, closes `4401`, and the client mints a fresh ticket, which re-checks the
session and roles. At most **8 concurrent sockets per user** are allowed; the next closes `4429`.
A heartbeat refreshes the presence TTL every 30 s, so idle readers stay online. Invalid JSON or a
non-object frame returns `{"type":"error","code":"invalid_message"}` without dropping the socket;
`1013` means Redis was unavailable.

**Reporting.** `POST /chat/messages/{id}/report` body
`{ "reason": "SPAM" | "ABUSE" | "OFF_TOPIC" | "OTHER", "detail": "…" }` stores one report per
`(message, reporter)`; repeats return the original (200). Self-reports return
`403 self_report_forbidden`, deleted messages `404`, and reporting requires channel membership.
Moderators read `GET /chat/reports?status=OPEN` (message snapshot, channel name, reporter id),
`GET /chat/reports/count`, then `POST /chat/reports/{id}/resolve` with
`{ "action": "DELETE_MESSAGE" | "DISMISS", "note": "…" }`. Deleting soft-deletes the message, emits
`message_deleted` live and auto-resolves sibling open reports; a second resolve returns
`409 report_resolved`.

**Daily scrum (ADR-033).** `PATCH /chat/channels/{id}/standup` takes
`{ "enabled": true, "time": "09:30", "prompt": "…" }`; `time` is UTC `HH:MM`, `prompt` is optional
and falls back to "Daily scrum: post your **Yesterday**, **Today** and **Blockers**.". Enabling
without a stored time returns `422 validation_failed`; a non-manager gets `403`. Channel payloads
carry `standup_enabled`, `standup_time`, `standup_prompt` and `standup_last_posted_on`.
`POST /chat/channels/{id}/standup` takes `{ "yesterday": "…", "today": "…", "blockers": "…" }`
(optional `client_id` for idempotency) and renders one message server-side:

```text
**Yesterday**
Fixed the gateway bug

**Today**
Ship the reminder job

**Blockers**
None
```

Empty sections render as `—`; an all-blank update returns `422`. The chat lifespan polls once a
minute and posts at most one prompt per channel per UTC day; the claim is a conditional update, so
replicas cannot double-post. Prompt messages are `system: true` with `author_id: null`; they cannot
be edited or reported (`403 system_message`) and only `chat:message:moderate` holders may delete
them. Delivery is the channel prompt only — no per-member nudges (deferred).

### 2.10 AI (P3) - `/api/v1/ai`

Implemented across the safety-rails, retrieval and core-value slices (`P3-T01`..`T07`, ADR-042..044).
Every route declares a permission; the pipeline redacts PII, enforces quotas before spending and
writes one append-only audit row per call. Answers are grounded in retrieved sources with citations.

| Method | Path | Permission | Purpose |
| :--- | :--- | :--- | :--- |
| POST | `/ai/ask` | `ai:use` | Grounded answer with citations |
| POST | `/ai/ask/stream` | `ai:use` | The same answer as SSE (`meta`, `token`, `done`, `error`) |
| POST | `/ai/summaries/work` | `work:log:view_own` | Summary of my own logged work |
| POST | `/ai/summaries/standup` | `work:log:view_own` | My daily scrum draft (Yesterday/Today/Blockers) |
| POST | `/ai/drafts/backlog-item` | `task:item:create` | Draft an item; nothing is written |
| GET | `/ai/actions/{id}` | `ai:use` | My own draft |
| POST | `/ai/actions/{id}/confirm` | `task:item:create` | Create the item with my own token |
| POST | `/ai/actions/{id}/discard` | `ai:use` | Drop my draft |
| POST | `/ai/search` | `ai:use` | Vector search over indexed text, filtered by permission |
| GET | `/ai/prompts` | `ai:use` | Prompts this caller may use (no template text) |
| GET | `/ai/usage` | `ai:use` | My requests/tokens today and the workspace month, with limits |
| GET | `/ai/audit` | `ai:audit:view` | Audit log, newest first (`limit`, `offset`, `meta.total`) |
| GET | `/ai/admin/state` | `core:tenant:update` | Workspace switch and quota overrides |

`POST /ai/ask` takes `{"question": "...", "prompt_id": "ask"}` and answers
`{"answer", "action", "prompt_version", "provider", "model", "usage": {"prompt_tokens",
"completion_tokens", "cost_micros"}, "redactions", "tools", "sources", "citations", "audit_id",
"latency_ms"}`. `facts` appears when the question asks for time totals: the platform computes the numbers (per-user hours and entries for the named project over the implied period) and the model only phrases them; `citations` lists the retrieved sources the model was given (`index`, `document_id`,
`source`, `source_id`, `title`, `snippet`, `score`, `permission`); `sources` carries the same
document ids onto the audit row. `tools` lists only what the caller **and** the service account may
use. The model is instructed to answer only from those sources and to say what is missing, so an
empty library produces an honest refusal rather than a guess.

`POST /ai/ask/stream` returns `text/event-stream`: one `meta` event (`action`, `prompt_version`,
`citations`), then `token` events (`{"text": "..."}`), then `done` with the same body as `/ai/ask`,
or `error` (`{"code", "detail"}`). Anything that can be a normal status code (auth, quota, switch,
provider configuration) is raised **before** the stream starts.

`POST /ai/summaries/work` takes `{"from_date"?, "to_date"?, "focus"?}` (default: last 7 days) and
reads the caller's own entries through Worklog's internal API; the response adds `period` and
`entries`. `POST /ai/summaries/standup` reads the last two days and answers with exactly three
headings (Yesterday, Today, Blockers).

`POST /ai/drafts/backlog-item` takes `{"brief", "project_id"?}` and returns
`{"action_id", "status": "DRAFT", "expires_at", "draft": {"title", "description",
"acceptance_criteria", "estimate_points", "priority"}, "audit_id"}`. Nothing is written to the
backlog. `POST /ai/actions/{id}/confirm` creates the item with the **caller's own token** (so the
task service applies its own permission check) and marks the action `CONFIRMED`; a second confirm is
`409 action_confirmed`, an expired draft is `409 action_expired`, and another user's draft is
`404 not_found`. `POST /ai/actions/{id}/discard` closes it without writing.

Error codes: `409 ai_disabled` (platform or workspace switch; the detail carries the reason -
`503` would be replaced by the gateway's generic page), `429 ai_quota_exceeded` (daily per-user
requests or monthly per-tenant tokens; the gateway renders its rate-limit page, so clients read
`/ai/usage` for the limit and remaining allowance), `403 ai_scope_denied`, `404 prompt_unknown`,
`409 action_confirmed` / `action_expired` / `action_discarded` / `action_not_draft`,
`422 question_required` / `question_too_long` / `prompt_variables_missing` / `unknown_source` /
`project_required` / `invalid_period`, `502 draft_unusable` (the model did not return usable JSON),
`503 provider_not_configured` / `provider_terms_rejected` / `provider_not_implemented`.

`POST /ai/search` takes `{"query": "...", "limit"?: 1-50, "min_score"?: 0-1, "sources"?: [...]}`
and returns `{"results": [{"document_id", "source", "source_id", "title", "snippet", "score",
"permission", "project_id"}], "permissions": [...]}` where `permissions` is the intersection of
caller and service actually applied. Only documents whose `required_permission` is in that
set are candidates, and the best chunk per document is returned.

Ingestion is internal only (`POST /internal/documents`, `DELETE /internal/documents/{source}/{id}`,
`X-Service-Token`, mounted outside `/api/v1`): producers push permitted text with the permission a
reader needs, and a delete purges the chunks immediately (`P3-T08`).

Indexed sources today: `task.item`, `task.comment`, `task.project`, `task.sprint`, `worklog.entry`
and `team.team` (`worklog.entry` and `chat.message` are allowed; chat has no producer yet). A
document with `owner_id` is returned **only to that user** - worklog text is personal - while
documents without an owner are governed by their permission in the caller and service intersection.

Internal facts endpoints used by `scripts/ai-backfill.mjs`: `GET /internal/items`,
`GET /internal/projects`, `GET /internal/sprints` (task), `GET /internal/entries` (worklog, now
with `comment` and `idle_note`), `GET /internal/teams` and `POST /internal/teams/{id}/reindex`
(team, which reuses that service's own document formatting).

Not covered yet: chat messages (allowed as a source, no producer, and they need a team id in the
document contract before membership scoping is safe), reports aggregates, and the Phase 3
enterprise items (`P3-T12`..`T15`).

### 2.11 Platform endpoints

| Method | Path | Purpose |
| :--- | :--- | :--- |
| GET | `/healthz` | Liveness (no auth, no DB) |
| GET | `/readyz` | Readiness (DB/Redis check) |
| GET | `/metrics` | Prometheus (internal only) |
| GET | `/openapi.json` | Spec (dev/staging; restricted in prod) |

---

## 3. Representative Payloads

### 3.1 Login

```http
POST /api/v1/auth/login
Content-Type: application/json

{
  "email": "jane@acme.test",
  "password": "correct horse battery staple",
  "device": { "name": "Jane's laptop", "platform": "windows", "app_version": "1.4.0" }
}
```

```json
{
  "data": {
    "access_token": "eyJhbGciOiJSUzI1NiIs...",
    "token_type": "Bearer",
    "expires_in": 900,
    "refresh_token": "rt_018f...",
    "user": {
      "id": "018f1c...",
      "email": "jane@acme.test",
      "full_name": "Jane Doe",
      "tenant_id": "018f0a...",
      "roles": ["MANAGER"],
      "permissions": ["task:project:view", "task:item:create", "..."]
    }
  },
  "meta": { "request_id": "018f2b..." }
}
```

### 3.2 Create backlog item

```http
POST /api/v1/tasks/backlog
Idempotency-Key: 018f3c9e-...
Content-Type: application/json

{
  "project_id": "018f1d...",
  "type": "TASK",
  "title": "Implement device-bound sessions",
  "description": "Bind refresh tokens to the device key pair.",
  "priority": "HIGH",
  "estimate_points": 5,
  "assignee_id": "018f1c..."
}
```

```json
{
  "data": {
    "id": "018f3d...",
    "key": "AUTH-142",
    "status": "TODO",
    "assignee_id": "018f1c...",
    "created_at": "2026-11-21T10:15:30Z",
    "version": 1
  },
  "meta": { "request_id": "..." }
}
```

### 3.3 Offline sync batch

```http
POST /api/v1/work/sync
Idempotency-Key: 018f4a...
```

```json
{
  "device_id": "018f0b...",
  "batch_id": "018f4a...",
  "entries": [
    {
      "client_id": "018f4b...",
      "item_id": "018f3d...",
      "started_at": "2026-11-21T08:00:00Z",
      "duration_seconds": 1830,
      "monotonic_elapsed_seconds": 1830,
      "source": "TIMER",
      "comment": "Offline work"
    }
  ],
  "deleted_screenshot_client_ids": ["018f4c..."]
}
```

```json
{
  "data": {
    "accepted": 1,
    "duplicates": 0,
    "rejected": [],
    "server_time": "2026-11-21T11:05:00Z"
  }
}
```

### 3.4 Screenshot upload (multipart)

```http
POST /api/v1/monitor/screenshots
Content-Type: multipart/form-data; boundary=...

session_id=018f5a...
device_id=018f5b...
captured_at=2026-11-21T10:00:00Z
width=2560
height=1440
display_index=0
file=<binary>
```

`session_id`, `device_id`, `captured_at`, `width`, `height` and `file` are required; `display_index`
defaults to 0. The server checks that the device belongs to the caller and that the monitoring
session is `ACTIVE` or `STOPPED` (offline captures remain valid shortly after the stop).

```json
{
  "data": {
    "id": "018f5b...",
    "state": "PENDING",
    "visible_after": "2026-11-22T10:00:00Z",
    "deletable_until": "2026-11-22T10:00:00Z"
  }
}
```

### 3.5 Report query

```http
GET /api/v1/reports/time?from=2026-11-01&to=2026-11-21&group_by=project&project_id=...
```

```json
{
  "data": {
    "from": "2026-11-01",
    "to": "2026-11-21",
    "group_by": "project",
    "total_seconds": 184320,
    "rows": [
      { "key": "018f...", "seconds": 64800 },
      { "key": "018f...", "seconds": 40320 }
    ]
  }
}
```

### 3.6 Desktop device-link SSO flow — *ADR-021*

**1. Start (desktop agent → IAM, public)**

```http
POST /api/v1/auth/device-link/start
Content-Type: application/json
```

```json
{
  "device_name": "LAKSIRIL14",
  "platform": "WINDOWS",
  "public_key": "dGVzdC1lZDI1NTE5LXB1YmxpYy1rZXktMzItYnl0ZXM=",
  "code_challenge": "E9Melhoa2OwvFrEMTgu3chv2K1t8URRObuGJSstw-cM"
}
```

`device_name` is 1–64 printable characters; `public_key` must decode to exactly 32 bytes (Ed25519);
`platform` is one of `WINDOWS`, `MACOS`, `LINUX`.

Response `201 Created`:

```json
{
  "data": {
    "link_id": "019384a0-7c10-7000-8000-112233445566",
    "user_code": "K7NP-4Q9M",
    "verification_url": "http://localhost:3000/device",
    "verification_url_complete": "http://localhost:3000/device?code=K7NP-4Q9M",
    "public_key_fingerprint": "a3f901c4b2e87d12",
    "expires_in": 300,
    "interval": 20,
    "server_time": "2026-12-01T10:00:00Z"
  },
  "meta": { "request_id": "019384a0-..." }
}
```

`verification_url` is built from the `WEB_BASE_URL` setting, never from the request `Host` header.

**2. Inspect & approve (signed-in browser → Next.js BFF → IAM)**

The web never sends a bearer token from the browser; the BFF proxies the httpOnly session cookie:
`GET /api/session/device-link/{code}` and `POST /api/session/device-link/approve`.

```http
GET /api/v1/auth/device-link/codes/K7NP-4Q9M
Authorization: Bearer <web_access_token>
```

```json
{
  "data": {
    "user_code": "K7NP-4Q9M",
    "device_name": "LAKSIRIL14",
    "platform": "WINDOWS",
    "agent_version": "0.1.0",
    "public_key_fingerprint": "a3f901c4b2e87d12",
    "request_ip": "203.0.113.10",
    "request_location": "Colombo, LK",
    "requested_at": "2026-12-01T09:58:41Z",
    "status": "PENDING",
    "expires_in": 241
  }
}
```

```http
POST /api/v1/auth/device-link/approve
Authorization: Bearer <web_access_token>
Content-Type: application/json
```

```json
{ "user_code": "K7NP-4Q9M", "decision": "APPROVE" }
```

- `200` returns `{ "data": { "status": "APPROVED", "device_name": "...", "expires_in": 120 } }`.
- Re-approving an already-approved or denied code returns `409 device_link_state`.
- Only the `PENDING → APPROVED | DENIED` transition is allowed, and it is atomic.

**3. Poll & exchange (desktop agent → IAM, public)**

```http
POST /api/v1/auth/device-link/poll?wait=20
Content-Type: application/json
X-Device-Proof: v1:1796090123:3f2c...:9a1b...:MEUCIQ...
```

```json
{
  "link_id": "019384a0-7c10-7000-8000-112233445566",
  "code_verifier": "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk"
}
```

The proof follows the device-proof canonical form used by `M3-T23`:

```text
v1
POST
/api/v1/auth/device-link/poll
<timestamp>
<nonce>
<sha256(body)>
```

signed with the agent's Ed25519 private key and verified against the `public_key` stored on the
link record. `|now - timestamp| <= 60 s`; each nonce is single-use for 120 s
(`device-link:nonce:{link_id}:{nonce}`).

- `wait` is capped at 20 s; the server holds the request until the state changes or the timeout.
- While waiting: `202 Accepted` `{ "data": { "status": "PENDING", "expires_in": 187, "interval": 20,
  "server_time": "..." } }`.
- Denied by user: `403 Forbidden` (`code: "device_link_denied"`).
- Expired, unknown, consumed, or too many failed attempts: `410 Gone`
  (`code: "device_link_expired"`).
- Approved: `200 OK` with the standard `TokenPair`, minted **at exchange time** after re-checking
  that the approving user is still `ACTIVE`. The record is deleted atomically (`GETDEL`) before the
  response. The agent then calls `POST /monitor/devices` and `POST /auth/device-session`.

Rate limits: `/start` and `/poll` share the gateway `auth` bucket (30/min per IP). Long-polling
keeps a healthy agent at roughly 3 requests/min, leaving headroom for refresh. Responses carry
`Cache-Control: no-store`.

### 3.7 Idle review and effective time — *ADR-025*

Stop/sync payload fragment (two idle periods; totals remain for compatibility):

```json
{
  "client_id": "018f...",
  "started_at": "2026-12-07T09:00:00Z",
  "ended_at": "2026-12-07T16:00:00Z",
  "duration_seconds": 25200,
  "idle_seconds": 1380,
  "idle_note": "IDLE at 13:10; IDLE at 14:11",
  "idle_segments": [
    { "started_at": "2026-12-07T13:10:00Z", "ended_at": "2026-12-07T13:22:00Z", "idle_seconds": 720 },
    { "started_at": "2026-12-07T14:11:00Z", "ended_at": "2026-12-07T14:22:00Z", "idle_seconds": 660 }
  ]
}
```

Timesheet entry fragment (before review — both segments PENDING, so neither counts):

```json
{
  "id": "018f...",
  "duration_seconds": 25200,
  "idle_seconds": 1380,
  "idle_segments": [
    {
      "id": "018f...",
      "entry_id": "018f...",
      "started_at": "2026-12-07T13:10:00Z",
      "ended_at": "2026-12-07T13:22:00Z",
      "idle_seconds": 720,
      "comment": "IDLE at 13:10",
      "note": "Paper work",
      "review_state": "PENDING",
      "reviewed_by": null,
      "reviewed_at": null
    }
  ],
  "effective_seconds": 23820
}
```

Review request and response:

```http
POST /api/v1/work/idle/018f.../review
{ "state": "APPROVED" }
```

```json
{ "data": { "id": "018f...", "review_state": "APPROVED", "reviewed_by": "018f...",
  "reviewed_at": "2026-12-07T17:02:00Z" }, "meta": { "request_id": "018f..." } }
```

Errors: reviewing your own segment → `403 self_review_forbidden`; target outside your teams →
`403 review_out_of_scope`; team scope lookup unavailable → `503 team_scope_unavailable`; unknown
segment → `404 idle_segment_not_found`; editing the note of an approved segment →
`409 idle_note_locked`.

**Reports projection**: `time_entry.recorded` and `time_entry.updated` carry `effective_seconds`
alongside `duration_seconds`, and a review re-emits `time_entry.updated` for the entry. The reports
service stores both and `/reports/time` sums effective time, so the report and the timesheet agree:
only approved idle counts toward the effective total.

### 3.8 TOTP MFA — *ADR-026*

Enrolment (authenticated):

```http
POST /api/v1/iam/me/mfa/totp/start
```

```json
{
  "data": {
    "secret": "JBSWY3DPEHPK3PXP",
    "otpauth_url": "otpauth://totp/NeatSprint:owner@acme-labs.com?secret=JBSWY3DPEHPK3PXP&issuer=NeatSprint",
    "qr_svg": "<svg …></svg>"
  },
  "meta": { "request_id": "018f..." }
}
```

`POST /iam/me/mfa/totp/confirm` with `{ "code": "123456" }` returns the recovery codes once:

```json
{ "data": { "recovery_codes": ["3db3c-a21d1", "…"] }, "meta": { "request_id": "018f..." } }
```

Login when the account has a confirmed factor:

```json
{ "data": { "mfa_required": true, "mfa_token": "eyJ…", "expires_in": 300 }, "meta": { "request_id": "018f..." } }
```

```http
POST /api/v1/auth/login/mfa
{ "mfa_token": "eyJ…", "code": "123456" }
```

`recovery_code` may replace `code`. Success returns the normal `TokenPair`; a failed or replayed
code returns `401 invalid_mfa_code`, five failures in 15 minutes returns `429 mfa_rate_limited`, and
an expired challenge returns `401 mfa_token_expired`. `GET /iam/me/mfa` returns
`{ enrolled, confirmed, required, enforcement, recovery_codes_remaining }`. Disable/regenerate
accept `{ password, code }` (password optional for Google-only accounts); the admin reset is
`POST /iam/users/{id}/mfa/reset` (204).

---

## 4. Internal Service APIs

Service-to-service calls are authenticated with a service token (`aud=service:<name>`) and are
**never** routed through the public gateway.

| Caller | Callee | Endpoint | Purpose |
| :--- | :--- | :--- | :--- |
| Task | IAM | `POST /internal/users/lookup` | Validate assignees (batch, tenant-scoped) |
| Team | IAM | `POST /internal/users/lookup` | Membership validation and role codes for team-scope owner exclusion |
| Task / Worklog | Team | `GET /internal/teams/{id}/members` | Access scope |
| Worklog / Monitoring | Team | `GET /internal/users/{id}/scope` | Team-scoped idle review, timesheet and monitoring scope (ADR-025) |
| Worklog | Task | `GET /internal/items/{id}` | Item/project existence |
| Monitoring | Worklog | `GET /internal/sessions/{id}` | Session validity |
| Reports | IAM | `POST /internal/users/lookup` | User display names in exports |
| Reports | Core | `GET /internal/tenants/{id}/display-settings` | Tenant name, date format and timezone for exports/invitations |
| Reports | Task | `GET /internal/projects/{id}` | Project names in exports |
| Reports | Task | `GET /internal/items/{id}` | Item key/title in exports |
| Reports | all | event stream only | Projections |
| Operator / Reports | Reports | `POST /internal/backfill` | Rebuild projections from the event stream (service token) |
| AI | all | public APIs with user token | On-behalf-of |

Internal endpoints live under `/internal/*`, require service auth, are not exposed by Traefik, and
are versioned with the service.

---

## 5. Webhooks (Phase 2) - *ADR-029*

Tenants register endpoints under `POST /api/v1/iam/webhooks` (see §2.2.2). Delivery is a POST of
JSON `{ id, type, occurred_at, tenant_id, aggregate_id, actor_id, version, data }` with:

| Header | Value |
| :--- | :--- |
| `X-NeatSprint-Signature` | `sha256=<HMAC-SHA256(raw body, endpoint secret)>` |
| `X-NeatSprint-Event` | Event type, e.g. `item.created` |
| `X-NeatSprint-Delivery` | Delivery id (use for idempotency) |

Subscribable events: `item.created`, `item.updated`, `item.transitioned`, `item.assigned`,
`item.deleted`, `sprint.started`, `sprint.completed`, `time_entry.recorded`,
`work.session_started`, `work.session_stopped`, `screenshot.deleted`, plus the `webhook.test`
probe. Retries: 5 attempts with 30 s / 2 m / 10 m / 1 h / 6 h backoff; the delivery log is exposed
in the admin UI (`GET /iam/webhooks/{id}/deliveries`). Private/loopback destinations are refused
unless `WEBHOOK_ALLOW_PRIVATE_HOSTS` is enabled for local development.

---

## 6. API Governance

1. The OpenAPI document is generated from code and validated in CI (`spectral`, `schemathesis`).
2. A breaking change requires: major version path or a new field with a deprecation window, an
   ADR, and a changelog entry.
3. Every response schema has examples; every endpoint has at least one contract test.
4. TypeScript clients are generated in CI; hand-written request types are rejected in review.
5. Error `code` values are a closed list per service; new codes require a test and docs update.

---

## 7. Required Improvements (Post-v1.0.2 Review)

- [x] **IMP-API-01 (Reconcile endpoint catalogue with implemented routes)**:
  - **Task (§2.4)**: Updated attachment routes to `POST /tasks/backlog/{item_id}/attachments/presign`,
    `POST /tasks/backlog/{item_id}/attachments`, and `GET /tasks/attachments/{attachment_id}/url`;
    added `GET /tasks/search`, saved views (`GET`/`POST /tasks/projects/{id}/views`,
    `DELETE .../views/{view_id}`), `GET /tasks/sprints/{id}/items`, and `GET /tasks/backlog/{id}/attachments`.
  - **Reports (§2.8)**: Added `GET /reports/projection`, `GET /reports/export`,
    `GET /reports/exports/{id}/download`; `GET /reports/completion` now records
    `report:agile:view`; backfill is documented as `POST /internal/backfill` (§4).
  - **Payload examples (§3.4, §3.5)**: §3.4 now lists the actual multipart fields (`session_id`,
    `device_id`, `captured_at`, `width`, `height`, `display_index`, `file`); §3.5 shows
    `total_seconds` and `rows: [{ key, seconds }]`.
  - **Gaps surfaced**: the v1 catalogue listed sprint edit, comment edit/delete and
    `GET /tasks/sync?since=`. Sprint edit and comment edit/delete were implemented on 2026-12-08
    (this follow-up); the task delta remains open in `PRE_PHASE2_CLOSEOUT.md` §6.
    **Done 2026-12-07; gaps closed 2026-12-08.**
- [x] **IMP-API-02 (Idempotency-Key enforcement — §1.5)**: Implement server-side `Idempotency-Key`
  storage in Redis (24 h TTL) for `POST /tasks/backlog`, `PATCH /tasks/backlog/{id}`,
  `POST /work/start`, `POST /work/stop`, and `POST /reports/exports`, returning
  `409 idempotency_key_reused` when the same key is sent with a different payload (`IMP-T07`).
  Done 2026-11-29: `neatsprint_lib.idempotency` adds Redis-backed replay (24 h), in-progress
  markers, and tenant/user/path scoping; applied to the endpoints above plus `POST /work/sync` and
  `POST /monitor/screenshots` (fingerprint includes the file SHA-256). Verified live: repeated
  create/patch/start/stop/export/upload replays returned the original status and body with
  `Idempotent-Replay: true`; a changed body returned `409 idempotency_key_reused`.
- [x] **IMP-API-03 (ETag / `If-Match` optimistic concurrency — §1.1)**: Add `version` / `ETag`
  checking on `PATCH /tasks/backlog/{id}` returning `409 version_conflict` on stale updates
  (`IMP-T07`). Done 2026-11-29: `backlog_items.version` (migration `b7c1d2e3f4a5`) is exposed in
  payloads and as a strong `ETag` on read/create/patch/transition/assign/rank; stale `If-Match`
  returned `409 version_conflict` with the current `ETag`, and a matching one bumped the version
  (`"1"` → `"2"`).
- [x] **IMP-API-04 (Rate-limit response headers — §1.6)**: Emit `RateLimit-Limit`,
  `RateLimit-Remaining`, `RateLimit-Reset` and `Retry-After` headers from the gateway/rate-limit
  middleware (`IMP-T06`). Done 2026-11-29: every API router now returns `RateLimit-Limit` /
  `RateLimit-Policy`, and `429`/`502`/`503`/`504` responses are rewritten as RFC 7807
  `application/problem+json` (429 with `Retry-After`). OSS Traefik 3.3 cannot expose the live
  bucket, so `RateLimit-Remaining`/`RateLimit-Reset` remain a documented deviation (§1.6).
- [ ] **IMP-API-05 (Generated OpenAPI TypeScript types in Web)**: Wire `openapi-typescript`
  generation from `docs/openapi.json` into `neatsprint-web` and CI so client types cannot drift from
  service schemas (§6 #4).

## 9. Internal operator API - tenant lifecycle

Internal only: bound to the container network, never routed by the gateway, and guarded by
`X-Bootstrap-Token` (Core) or `X-Service-Token` (services). See `docs/TENANT_LIFECYCLE.md` and
ADR-047.

| Method | Path | Purpose |
| :--- | :--- | :--- |
| GET | `/internal/tenants` | List tenants (operator) |
| GET | `/internal/tenants/{id}` | Read one tenant and its status |
| POST | `/internal/tenants/{id}/backup` | Write an encrypted `NSBK` archive to `BACKUP_DIR` |
| POST | `/internal/tenants/restore` | Restore an archive into an empty slot (`filename`, optional `slug`) |
| POST | `/internal/tenants/{id}/suspend` | Block sign-in and revoke sessions |
| POST | `/internal/tenants/{id}/resume` | Undo a suspension |
| DELETE | `/internal/tenants/{id}?confirm={slug}` | Purge a suspended tenant |
| GET | `/internal/tenant-operations/{id}` | Read a lifecycle operation |
| GET | `/internal/tenant-operations/{id}/artifact` | Download its archive |

Per service, with `X-Service-Token`: `POST /internal/tenants/{id}/export` (NDJSON),
`POST /internal/tenants/{id}/import`, `DELETE /internal/tenants/{id}`. Overall status codes: `200`
success, `401` bad token, `404` unknown tenant, `409` wrong state (`tenant_exists`, `slug_taken`,
`tenant_active`, `confirmation_mismatch`, `backup_not_configured`), `422` invalid archive name,
`502` a service leg failed (the operation row carries the service and message).
---

**End of API Specification**
