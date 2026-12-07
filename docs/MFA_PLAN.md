# TOTP MFA Plan (FR-IAM-10 / IMP-SCP-04)

> **Status**: Implemented (2026-12-07) — IAM PR #23, web `b8f8903`, gateway `bf54141` · **Author**: OpenCade (AI) · **Date**: 2026-12-07
> **Requirement**: `FR-IAM-10` (should) — multi-factor authentication (TOTP) for admin roles.
> **Task**: `IMP-T22`. **Gate**: `SCOPE.md` §14 `IMP-SCP-04` (before public cloud sign-ups).

---

## 1. Objective

Add a second factor to password and Google sign-in so that a stolen or guessed credential cannot
reach an `OWNER` or `ADMIN` account. TOTP (RFC 6238) is chosen because it needs no per-user
hardware and works with any authenticator app; SMS is excluded (sim-swap, cost, deliverability).

MFA is **required for `OWNER` and `ADMIN`** before public cloud onboarding. `MANAGER`/`LEAD` may
opt in. `MEMBER`/`VIEWER` may opt in. Enforcement is server-side; the UI only reflects it.

## 2. Decisions requested

| # | Question | Proposed default |
| :--- | :--- | :--- |
| M-1 | Which roles must use MFA? | `OWNER`, `ADMIN` (mandatory once enforcement is on) |
| M-2 | Enforcement timing | `MFA_ENFORCEMENT=off \| grace \| on`. `grace` lets admins log in but shows a persistent warning and a deadline; `on` blocks login until enrolled. Start in `grace`, flip to `on` at public launch |
| M-3 | Recovery | 10 single-use recovery codes, shown once, stored as Argon2 hashes; regenerating invalidates the old set |
| M-4 | Secret storage | TOTP secret encrypted at rest with AES-256-GCM using a key from `IAM_MFA_KEY` (KMS-wrapped in production); never returned after enrollment except once at start |
| M-5 | Google sign-in | Also challenged when the account has MFA — the second factor is account-level, not password-only |
| M-6 | Device link / desktop | The desktop device-link exchange mints tokens after the browser approves; the approving browser session must already satisfy MFA. No second prompt on the device |
| M-7 | Disable / reset | Users disable with password + current code; an `OWNER`/`ADMIN` can reset another admin's MFA (audited) for lost-device recovery |
| M-8 | Clock drift | Accept `±1` 30-second step, reject replay of an already-used step |

## 3. Current state

- IAM (`services/neatsprint-iam`) has password auth (Argon2id), RS256 JWT, refresh rotation, session
  listing/revoke, Google ID-token sign-in, password reset, invitations, device-link SSO, and audit.
- Dependencies: `argon2-cffi`, `pyjwt[crypto]`; **no TOTP library yet**.
- `POST /auth/login` returns `{access_token, refresh_token, user}` directly.
- Web login is a single step; the BFF stores httpOnly cookies (`ns_access`, `ns_refresh`).
- There is no `/me/security` page and no MFA fields on `users`.

## 4. Data model (db_iam)

New table `user_mfa`:

| Column | Type | Notes |
| :--- | :--- | :--- |
| `user_id` | UUID PK, FK users | one MFA enrolment per user |
| `tenant_id` | UUID | tenant scope |
| `secret_ciphertext` | BYTEA | AES-256-GCM sealed TOTP secret |
| `secret_nonce` | BYTEA | GCM nonce |
| `confirmed_at` | TIMESTAMPTZ NULL | null while enrolment is pending |
| `last_used_step` | BIGINT NULL | replay guard |
| `recovery_hashes` | TEXT[] | Argon2 hashes, single-use |
| `created_at/updated_at` | TIMESTAMPTZ | standard block |

Add `users.mfa_required BOOLEAN NOT NULL DEFAULT false` (set by the enforcement policy for
`OWNER`/`ADMIN`) so the login path does not recompute role policy per request. A migration
backfills it for existing admin accounts according to the current enforcement setting.

> **Implemented differently (2026-12-07):** the requirement is derived at request time from the
> user's roles and `MFA_REQUIRED_ROLES` (`OWNER,ADMIN` by default). No `users` column or backfill is
> needed, and a role change takes effect on the next request. The rest of this section is
> implemented as written (`user_mfa` + RLS in migration `iammfa0001`).

New permission is **not** needed; MFA is self-service plus the `core:user:update` admin reset.

## 5. API changes

| Method | Path | Purpose |
| :--- | :--- | :--- |
| `POST` | `/iam/me/mfa/totp/start` | Create a pending secret; returns `secret`, `otpauth_url`, `qr_svg` (once) |
| `POST` | `/iam/me/mfa/totp/confirm` | Body `{code}`; activates and returns 10 recovery codes (once) |
| `POST` | `/iam/me/mfa/totp/disable` | Body `{password, code}`; removes the enrolment |
| `POST` | `/iam/me/mfa/recovery-codes` | Body `{password, code}`; regenerates the set (returns once) |
| `GET` | `/iam/me/mfa` | Status: enrolled, confirmed, required, recovery codes remaining |
| `POST` | `/iam/users/{id}/mfa/reset` | Admin reset (audited; requires `core:user:update`) |
| `POST` | `/auth/login` | When MFA is enrolled and required: `200` with `{mfa_required: true, mfa_token, expires_in}` instead of tokens |
| `POST` | `/auth/login/mfa` | Body `{mfa_token, code}` (or `recovery_code`); returns the normal token pair |

`mfa_token` is a short-lived (5 min), single-use, audience-scoped JWT (`aud=neatsprint-mfa`) bound
to the user id, tenant and the login attempt; it cannot be used as an access token.

Errors (RFC 7807): `401 mfa_required`, `401 invalid_mfa_code`, `401 mfa_token_expired`,
`429 mfa_rate_limited`, `409 mfa_already_enrolled`, `409 mfa_not_enrolled`.

## 6. Login and enforcement flow

1. Password (or Google) succeeds.
2. If the user has a confirmed MFA enrolment → return `mfa_required` + `mfa_token`; no tokens issued.
3. Client posts `code` to `/auth/login/mfa`; IAM verifies the TOTP (or a recovery code), checks the
   replay step, then mints the normal access/refresh pair.
4. If `mfa_required` is true and the user is not enrolled: `MFA_ENFORCEMENT=on` returns
   `403 mfa_enrolment_required` with a short-lived enrolment token (only the MFA endpoints accept
   it); `grace` logs the user in and returns `user.mfa_grace_deadline`.
5. Failed second-factor attempts: 5 per 15 minutes per account, then `429`; every failure is
   audited. Recovery-code use is audited and consumes the code.

## 7. Web changes

- **Login**: after credentials, if the API returns `mfa_required`, show a 6-digit code step with
  “Use a recovery code” and “Lost your device? Contact your administrator”. Preserve the safe
  `next` redirect.
- **`/me/security`** (new, under Privacy & data or Account): MFA status, “Set up authenticator”
  dialog with QR + secret, confirm code, recovery codes with download/copy, disable and regenerate.
- **Admin Users**: an “Reset MFA” action for `OWNER`/`ADMIN` with a confirmation dialog, wired to
  `POST /iam/users/{id}/mfa/reset`; audited.
- Grace banner for admins: “Multi-factor authentication is required by <date>.”

## 8. Security controls

- Secret encrypted at rest; never logged; excluded from audit payloads and the DSAR export except
  the enrolment status (not the secret).
- Constant-time code comparison; `±1` step window; `last_used_step` replay guard.
- Recovery codes are single-use and hashed; a successful recovery-code login warns the user.
- `mfa_token` is single-use and audience-scoped; a replayed code is rejected.
- Audit events: `mfa.enrolled`, `mfa.confirmed`, `mfa.disabled`, `mfa.reset`, `mfa.challenge_ok`,
  `mfa.challenge_failed`, `mfa.recovery_used`.
- Rate limiting shared with the existing auth bucket; separate limiter for `/auth/login/mfa`.
- The device-link approve step requires an MFA-satisfied browser session.

## 9. Tests

- Unit: TOTP verification window, replay rejection, recovery-code hashing/consumption, secret
  sealing/unsealing, enforcement matrix by role and setting.
- Integration: enrol → confirm → login challenge → success; wrong code → audit + 401; replay → 401;
  recovery code → success + consumed; admin reset → user re-enrols; Google login challenged.
- Web/E2E: enrolment dialog, login step 2, recovery-code path, admin reset dialog.
- Regression: password-only users and non-admin roles are unchanged; device-link and refresh flows
  still work.

## 10. Rollout

1. Ship with `MFA_ENFORCEMENT=off` and the self-service pages; invite `OWNER`/`ADMIN` to enrol.
2. Switch staging to `grace`; monitor enrolment and failure rates.
3. At public cloud launch, set `on`; document recovery in `RUNBOOKS.md` and the support macros.
4. Record the decision as an ADR (draft in §14) before implementation.

## 11. Scope and effort

In scope: TOTP enrolment, login challenge, recovery codes, disable/reset, web surfaces, audit,
tests, docs. Estimate **3–5 engineering days** (IAM 2, web 1.5, tests/docs 0.5–1), plus a security
review pass. No new infrastructure; one new dependency (`pyotp`) and `qrcode` for the SVG.

Out of scope: SMS, WebAuthn/passkeys, hardware keys, tenant-wide MFA policy UI beyond the env flag,
and MFA for the desktop device itself (the device holds a bound key pair; the approving browser
session carries MFA).

## 12. Open questions

1. Should `MANAGER` be mandatory too, or opt-in? *Proposed: opt-in.*
2. Grace period length (proposed 14 days) and whether it starts at release or at first login.
3. Whether recovery codes should be downloadable as a text file or shown only once.
4. KMS key ownership for `IAM_MFA_KEY` (ops) — needed before production.

## 13. ADR-026 (draft)

**Title**: TOTP MFA for privileged roles
**Status**: Proposed
**Decision**: Add account-level TOTP as a second factor for `OWNER`/`ADMIN`, enforced by a
server-side setting before public cloud launch, with hashed single-use recovery codes and an
audited admin reset. Google sign-in and device-link approval inherit the same account-level check.
**Consequences**: new `user_mfa` table and login challenge endpoint; `pyotp` dependency; web login
becomes two-step for enrolled users; `FR-IAM-10` moves from should to met; `IMP-SCP-04` closes.

---

## 14. Implementation notes (2026-12-07)

- **Endpoints implemented**: `GET /iam/me/mfa`, `POST /iam/me/mfa/totp/start`,
  `POST /iam/me/mfa/totp/confirm`, `POST /iam/me/mfa/totp/disable`,
  `POST /iam/me/mfa/recovery-codes`, `POST /iam/users/{id}/mfa/reset`, and
  `POST /auth/login/mfa`. Password and Google login return a challenge when a confirmed enrolment
  exists.
- **Challenge token**: RS256, audience `<jwt_audience>-mfa`, `purpose=mfa`, 5-minute expiry,
  single-use via the 30-second step replay guard (`last_used_step`).
- **Recovery codes**: 10 single-use codes, canonical form `xxxxx-xxxxx`, Argon2-hashed; using one
  removes its hash.
- **Secret storage**: AES-256-GCM with `MFA_ENCRYPTION_KEY` (32 raw bytes or base64); the key is
  required for enrolment and for any verify, otherwise the endpoint returns `503 mfa_unavailable`.
- **Enforcement**: `MFA_ENFORCEMENT=off|grace|on` (compose default `grace`). Enrolled users are
  always challenged. A required-but-unenrolled user can still sign in in `grace`/`on`; the profile
  carries `mfa_required`/`mfa_enrolled` and `/me/security` shows the warning. A hard server-side
  block for unenrolled admins (an enrolment-only token) is a follow-up; it is not needed for the
  current AC.
- **Web**: the login page has a second step (code or recovery code); `/me/security` handles
  enrolment (QR + manual key), recovery-code display/copy, regenerate and disable; `/admin/users`
  has an audited reset action for holders of `core:user:update`. The sidebar links Security.
- **Gateway**: `/api/v1/auth/login/mfa` is on the public ForwardAuth allow-list.
- **Verified live**: 21 API assertions (enrol, challenge, replay rejection, recovery single-use,
  regeneration, disable, re-enrol, admin reset) and the browser login step + security page.
- **Default dev key**: `MFA_ENCRYPTION_KEY=dev-iam-mfa-key-0000000000000000` in compose/`.env.example`;
  production must set a real 32-byte key (KMS-wrapped is a follow-up).
