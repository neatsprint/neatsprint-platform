# NeatSprint — Architecture Decision Records (ADRs)

> **Status**: Living document · **Last updated**: 2026-11-21
> **Owner**: Laksiri Fernando (approver) · **Author**: OpenCade (AI)
> **Rule**: Any decision that changes architecture, vendor, cost, licensing or scope is recorded
> here **before** implementation. "Proposed" means the default is assumed until Laksiri objects.

Status values: `Proposed` · `Accepted` · `Rejected` · `Superseded by ADR-xxx`.

---

## ADR-001 — Backend services use Python 3.12 + FastAPI

- **Status**: Accepted
- **Context**: The reference set is contradictory: Step 1 says "Node.js/Go/Rust", while
  `tech-design.md` and its standard layout specify FastAPI with `pyproject.toml`. We need one
  language for nine services, sharing libraries for auth, DB, events and errors.
- **Decision**: All backend services use Python 3.12, FastAPI, Pydantic v2, SQLAlchemy 2 async,
  Alembic, Ruff, mypy, pytest and `uv` for dependency resolution.
- **Rationale**: Strongest alignment with the existing design documents; best ecosystem for the
  later AI service; fastest path for one small team; generated TS clients remove the need for a
  shared language with the frontend.
- **Consequences**: Two languages (Python + TypeScript) in the codebase; performance is adequate
  for the stated scale; heavy AI/CPU work can be isolated in workers.
- **Alternatives considered**: NestJS/TypeScript (single language, weaker AI ecosystem, more
  boilerplate); Go (fast, but slower iteration and weaker AI ergonomics); **Next.js as the backend
  (rejected — see ADR-018; it is a UI framework, not a service runtime)**.
- **Clarification (2026-11-21)**: the comparison is Python vs Node/TypeScript for services, not
  FastAPI vs Next.js. Next.js remains the web UI and BFF only.
- **Revisit if**: p95 targets cannot be met after profiling, or the team grows a strong TS backend
  preference.

---

## ADR-002 — Database per service on one cluster for MVP

- **Status**: Accepted
- **Context**: Microservice isolation requires owned data. Separate physical clusters multiply cost
  and operational burden for a small team.
- **Decision**: Each service owns a **logical database** (`db_iam`, `db_task`, …) on a single
  PostgreSQL 16 cluster in MVP. Credentials are per service, cross-database access is forbidden,
  and migrations are per service. Move to separate clusters when scale or compliance requires.
- **Consequences**: Cost-efficient; isolation enforced by credentials and code review plus tests;
  a noisy neighbour can affect all services (mitigated by limits and monitoring).
- **Alternatives**: Schema-per-service in one DB (weaker boundary); separate clusters (expensive).

---

## ADR-003 — API gateway is Traefik v3

- **Status**: Accepted
- **Context**: Need routing, TLS, rate limiting, ForwardAuth, headers and observability with minimal
  configuration in Compose and Kubernetes.
- **Decision**: Traefik v3 with ForwardAuth to IAM, Redis-backed rate limiting, security-header
  middleware, and OpenTelemetry tracing.
- **Consequences**: Auto-discovery in Compose; configuration is declarative; plugin ecosystem is
  smaller than Kong's, which we do not need.
- **Alternatives**: Kong (heavier, stronger plugin ecosystem), Nginx (manual config), Envoy (steep).

---

## ADR-004 — UUIDv7 for all identifiers, client-generated where offline

- **Status**: Accepted
- **Context**: Desktop and mobile must create records offline; sequential IDs leak volume and are
  unusable offline.
- **Decision**: UUIDv7 primary keys everywhere. Offline-capable entities (time entries, screenshots,
  comments) are generated on the client and used as idempotency keys.
- **Consequences**: Time-sortable indexes, no central sequence, larger keys (16 bytes); clients must
  have a correct UUIDv7 implementation (provided in `neatsprint-lib` and the TS SDK).
- **Alternatives**: UUIDv4 (no sort order), ULID (similar but less standard support), bigint
  sequences (offline-hostile).

---

## ADR-005 — Screenshots use KMS envelope encryption, not end-to-end encryption

- **Status**: Accepted
- **Context**: The reference documents claim both "the server never sees the image" and "AI analyses
  screenshots" / "managers view screenshots". These are mutually exclusive.
- **Decision**: Screenshots are encrypted at rest with per-object data keys wrapped by a tenant KMS
  key (AES-256-GCM). The server can decrypt only for an authorised request, and every decryption is
  audited. Local capture is encrypted on the device before upload.
- **Rationale**: Manager review and AI summaries are core product requirements. True E2E would make
  them impossible without client-side key sharing, which contradicts browser-based manager review.
- **Consequences**: Marketing must not claim end-to-end encryption; privacy relies on access control,
  audit, deletion and key destruction. Deleting an object also destroys its wrapped key
  (crypto-shredding).
- **Alternatives**: True E2E (drops manager gallery and AI); no encryption at rest (unacceptable).

---

## ADR-006 — The privacy window is server-authoritative with a pending state

- **Status**: Accepted
- **Context**: The reference design describes the deletion window both as a local-only grace period
  (Step 8) and as a server-side API check (Step 14). Two sources of truth would allow bypasses.
- **Decision**: Uploaded screenshots enter `PENDING` (owner-only). The server owns `visible_after`.
  Deletion is allowed only while pending and destroys the blob, the wrapped key, and any derived
  embeddings. At window end the row becomes `VISIBLE`. Managers can never fetch pending content.
  Blobs are excluded from backups.
- **Consequences**: A device that stays offline past the window may still show local pending items;
  the agent must reconcile state on reconnect. Backups cannot restore a deleted screenshot, by
  design.
- **Alternatives**: Client-only window (bypassable by clock/agent tampering); immediate visibility
  (removes the trust feature).

---

## ADR-007 — Defence in depth: services validate JWTs as well as the gateway

- **Status**: Accepted
- **Context**: Step 4 says services trust injected headers; Step 9 says zero trust. Header trust
  makes a gateway bypass catastrophic.
- **Decision**: The gateway validates and injects identity, **and** each service validates the JWT
  signature/claims against JWKS, re-checks tenant and permission, and strips untrusted identity
  headers. Internal calls use short-lived service tokens.
- **Consequences**: Small per-request cost (cached JWKS, parsed claims); a compromised gateway alone
  cannot impersonate users; tests must cover both layers.
- **Alternatives**: Gateway-only (faster, fragile); mTLS-only (does not carry user identity).

---

## ADR-008 — Reports use read-model projections, not cross-database joins

- **Status**: Accepted
- **Context**: Step 19 proposes querying read replicas of several service databases. PostgreSQL
  cannot join across databases, and direct replica access violates service ownership.
- **Decision**: The reports service maintains its own projection tables fed by domain events
  (outbox → Redis Streams). Projections are idempotent, replayable and rebuildable. A backfill job
  seeds history from source APIs.
- **Consequences**: Eventual consistency (seconds), extra storage, projector code to maintain; in
  exchange, report queries never touch operational databases and can be optimised independently.
- **Alternatives**: Cross-DB foreign data wrappers (fragile), shared reporting schema (coupling),
  data warehouse at MVP (premature).

---

## ADR-009 — Events use transactional outbox + Redis Streams in MVP

- **Status**: Accepted
- **Context**: Services must notify each other reliably without a heavyweight broker in MVP.
- **Decision**: Domain events are written to an outbox table in the same transaction as the state
  change, then published to Redis Streams with consumer groups and idempotency keys. Dead-letter
  stream for poison messages.
- **Consequences**: At-least-once delivery; consumers must be idempotent; Redis becomes
  infrastructure-critical (outbox buffers outages). Kafka can replace the transport later without
  changing producers.
- **Alternatives**: Kafka from day one (operational overhead), direct HTTP calls (fragile, coupling),
  DB triggers (hidden behaviour).

---

## ADR-010 — Desktop device binding uses a key pair, not hardware fingerprints

- **Status**: Accepted
- **Context**: Step 16 proposes CPU serial, disk UUID and MAC address. These are spoofable, change
  on hardware upgrades, and are privacy-invasive to collect.
- **Decision**: The agent generates an Ed25519 key pair, registers the public key, keeps the private
  key in the OS keychain (TPM/Secure Enclave when available), and signs a per-request proof over
  method, path, body hash, nonce and timestamp. Revocation is server-side.
- **Consequences**: Stronger and less invasive; requires clock-skew tolerance and replay protection;
  a copied token is useless without the private key.
- **Alternatives**: Hardware fingerprint hash (brittle, spoofable), mTLS client certificates
  (heavier operations for a desktop fleet).

---

## ADR-011 — Chat and mobile are Phase 2; MVP excludes them

- **Status**: Accepted
- **Context**: The MVP must prove trust (tracking + privacy) and planning before adding surface area.
- **Decision**: MVP ships web + desktop + 9 backend services. Chat, notifications, mobile and
  GitHub integration are Phase 2. Contracts and IDs are designed to accept them later.
- **Consequences**: Faster MVP, lower risk; competitive gap on mobile until P2.
- **Alternatives**: Include chat (scope creep, WebSocket complexity), include mobile (doubles client
  QA).

---

## ADR-012 — Tenants have many users; each account belongs to one tenant

- **Status**: Accepted (clarified 2026-11-21)
- **Context**: "One user, one tenant" was ambiguous. The intended model is **one tenant → many
  users**, each logging in and working independently. The restriction is the inverse: a user
  account is a member of exactly one tenant. Consultants and agencies, however, often need one
  person in several workspaces.
- **Decision**:
  1. A tenant has many users (seats limited by plan).
  2. A user account has exactly one `tenant_id`; tokens carry a single `tid`.
  3. **Email addresses are globally unique** across the platform (`UNIQUE(email)`), so login and
     Google/OIDC linking are unambiguous. The same email cannot be invited into a second tenant.
  4. A person needing two workspaces uses two accounts with distinct emails in MVP.
  5. Inviting an email that already belongs to another tenant returns a neutral `409
     email_unavailable`; it must never reveal the other tenant's name or existence.
  6. Single-login multi-tenant access (identity + memberships + workspace selector) is a later
     feature requiring its own ADR and migration.
- **Consequences**: Simple login (`email + password`), simple tokens, simple scoping; a documented
  limitation for consultants; support process needed for account/tenant moves. Global email
  uniqueness slightly reduces signup flexibility but removes a whole class of ambiguity.
- **Alternatives**: Per-tenant email uniqueness with a workspace selector at login (better for
  consultants, more auth complexity and enumeration surface); subdomain-per-tenant (clean but adds
  TLS/routing/cookie complexity); full identity + many memberships (correct long-term model, larger
  MVP).

---

## ADR-013 — Multi-repo with git submodules and a contracts repository

- **Status**: Accepted
- **Context**: The brief requires separate repositories per service/client, while a small team needs
  a single integration point.
- **Decision**: 15 component repositories plus this orchestrator; `neatsprint-contracts` is the
  single source of API/event schemas; `neatsprint-lib` holds shared Python code; the orchestrator
  pins submodule commits and deploys from a platform tag.
- **Consequences**: Independent releases and clear ownership; more CI setup and version juggling.
  Mitigated by templates and contract generation.
- **Alternatives**: Monorepo (simpler CI, contradicts the brief), few large repos (loses independent
  release cadence).

---

## ADR-014 — Web stack is Next.js 15 + Tailwind + shadcn/ui

- **Status**: Accepted
- **Context**: Need a fast, accessible, maintainable management console with server rendering for
  first paint and an auth BFF for httpOnly cookies.
- **Decision**: Next.js App Router, TypeScript strict, Tailwind CSS, shadcn/ui primitives, TanStack
  Query for server state, Zustand for UI state, Recharts for charts.
- **Consequences**: Strong ecosystem and hiring pool; App Router complexity must be managed with
  conventions; server components keep tokens off the client.
- **Alternatives**: Vite SPA (simpler, weaker auth story), Remix (viable), plain React (more glue).

---

## ADR-015 — Billing is manual in MVP; Stripe arrives in Phase 3

- **Status**: Accepted
- **Context**: Plans and limits are in scope; payment processing is not part of the trust story.
- **Decision**: The platform operator assigns a plan to a tenant via an operator endpoint/script.
  Plan limits are enforced. Stripe (subscriptions, seats, invoices, webhooks) is Phase 3.
- **Consequences**: No self-serve checkout at launch; finance handled manually for early customers.
- **Alternatives**: Stripe at MVP (adds PCI scope, webhooks, dunning, and weeks of work).

---

## ADR-016 — Screenshot blobs are excluded from backups

- **Status**: Accepted
- **Context**: If deleted screenshots could be restored from a backup, the privacy promise would be
  false.
- **Decision**: Object storage backups/cross-region replication exclude the screenshot bucket.
  Only metadata (including tombstones) is backed up with the database.
- **Consequences**: A storage failure loses active screenshots (acceptable: they are transient
  evidence, retention-bounded). Restore cannot resurrect deleted images.
- **Alternatives**: Back up blobs with short retention (risk of resurrection), legal-hold exception
  (P3, explicit and disclosed).

---

## ADR-017 — Monotonic client clocks plus server clamp for durations

- **Status**: Accepted
- **Context**: Desktop time tracking is vulnerable to system clock changes and sleep/hibernate.
- **Decision**: Measure elapsed time with a monotonic clock; send elapsed seconds with each sync;
  the server clamps against wall-clock time, flags discrepancies beyond a threshold, and stores the
  skew in the session.
- **Consequences**: Clock rollback cannot inflate time; legitimate long offline sessions still work;
  anomalies are visible to admins instead of silently trusted.
- **Alternatives**: Trust client timestamps (fraud-prone), server-only timing (breaks offline).

---

## ADR-018 — Runtime language policy: Python services, Rust for CPU-bound components, TypeScript clients

- **Status**: Accepted
- **Context**: Question raised by Laksiri (2026-11-21): "why FastAPI over Next.js?" and "how about
  Rust for CPU-intensive work?" The platform is inherently polyglot (Next.js web, Tauri/Rust
  desktop), so the real question is where each runtime earns its place.
- **Decision**:
  1. **Domain services** remain Python 3.12 + FastAPI (ADR-001).
  2. **Next.js is never a service runtime.** It is the web UI plus a thin BFF for httpOnly cookie
     sessions. Using it as a backend would mean 9 React-bundled deployments with no long-lived
     consumers, no durable queue workers, weak WebSocket support for P2 chat, and serverless-shaped
     timeouts — the wrong shape for this architecture.
  3. **Rust is the default for CPU-bound, memory-constrained, or endpoint-resident components.**
     Already true for the desktop agent (capture, image encode, AES-GCM, hashing, SQLCipher, idle
     detection). It becomes the choice for a new component only when profiling proves CPU-bound
     work that cannot be solved by a library or configuration.
  4. **Exhaust the boring option first**: `libvips`/`pyvips`, OpenCV, Pillow, `orjson`, PostgreSQL
     aggregation, and worker parallelism before adding Rust. A Rust rewrite of a DB-bound CRUD
     service is prohibited by this policy.
  5. **Rust integration shape**: a narrow-interface worker/CLI (or a PyO3 extension when the call
     overhead dominates), with a versioned contract, deployed beside the service. Never a
     big-bang rewrite.
  6. **TypeScript backend (NestJS/Fastify)** remains a legitimate alternative but requires a new
     ADR with a team-capability rationale; it is not selected for MVP.
- **Rationale**: Python maximises delivery speed for I/O-bound orchestration (auth, CRUD,
  validation, reporting SQL) and keeps the AI/analytics headroom. Rust is genuinely superior where
  cycles and memory matter (desktop, media, crypto) and is already required for Tauri, so it is a
  targeted tool rather than a second backend platform. Contract-first OpenAPI generation preserves
  end-to-end TypeScript types for clients, so a Python backend does not cost the frontend its type
  safety.
- **Consequences**: Two backend languages on the server side (Python, plus Rust only in isolated
  components); a benchmark gate at M3 decides whether the media pipeline needs Rust; CI must build
  Rust artefacts only for the desktop and any approved worker.
- **Benchmark gate (M3)**: encrypt + thumbnail + hash of a 1 MB capture should complete in
  < 50 ms and the agent should stay < 2% average CPU / < 250 MB RSS. If Python/libvips misses this
  on the capture path, the media pipeline moves to Rust.
- **Alternatives**: All-Rust backend (Axum + sqlx): excellent runtime, slower CRUD/iteration and
  thinner LLM/reporting ecosystem; all-TypeScript backend: fewest languages, but poor fit for
  background consumers and AI data work; Next.js backend: rejected outright.

---

## ADR-019 - Desktop agent stays Tauri v2 + Rust; desktop build deferred

- **Status**: Accepted
- **Date**: 2026-11-24
- **Context**: Laksiri asked whether .NET or another stack would be better for the desktop
  agent. The machine has .NET 10 but no Rust/Tauri toolchain. The agent is tray-first and needs
  native capture, idle detection, OS keychain, SQLCipher, signed updates and low memory.
- **Decision**: Keep **Tauri v2 + Rust + React/TypeScript** as planned. Do not switch to .NET,
  Avalonia, Electron, Flutter or Qt. Park `M3-T22..T36` until a Rust/Tauri toolchain and Windows
  capture lab are available; continue with the rest of the MVP (M4 and M5) in the meantime.
- **Why**: No desktop code exists yet, so either stack was viable, but switching buys little:
  both Tauri and Avalonia still require per-OS capture/idle/keychain code; Tauri keeps the
  smallest footprint, the strongest sandbox/security story, and reuses TypeScript UI skills. .NET
  would be faster on Windows-only capture, but adds a third runtime and a later cross-platform
  rewrite or Avalonia dependency.
- **Consequences**: M3 remains 25/40; the M3 exit gate (4-hour offline run and desktop deletion
  evidence) is carried forward. Notification/monitoring web screens and backend privacy work are
  already delivered. Revisit only if the Windows capture spike with Tauri fails its CPU/RSS gate.
- **Alternatives**: .NET 10 + Avalonia (strong Windows capture and packaging, but stack change and
  larger footprint); .NET MAUI/WinUI (Windows lock-in); Electron (memory/attack surface).

---

## ADR-020 - Desktop agent development resumed on a Windows toolchain

- **Status**: Accepted
- **Date**: 2026-11-28
- **Context**: ADR-019 parked `M3-T22..T36` until a Rust/Tauri toolchain and a Windows capture lab
  were available. Laksiri has decided to start desktop development now. The workstation is Windows
  11 Pro (12 cores, 88 GB free) with WebView2 158, Node 24 via nvm4w, Git and winget, but no Rust,
  no MSVC C++ tools and no Windows SDK.
- **Decision**: Resume the desktop agent as **Tauri v2 + Rust + React/TypeScript**, Windows first,
  and lift the deferral in ADR-019. Baseline toolchain: Rust stable `x86_64-pc-windows-msvc`,
  Visual Studio 2022 Build Tools with the C++ workload and Windows 11 SDK, **Node 22 LTS** for
  parity with web/CI, and NASM + Strawberry Perl so SQLCipher can build against vendored OpenSSL.
  Setup steps live in `docs/DESKTOP_AGENT_SETUP.md`; `scripts/check-desktop-prereqs.ps1` verifies a
  machine.
- **Consequences**: `M3-T22..T36` are actionable again and the M3 exit gate (4-hour offline run,
  desktop deletion evidence) is still open until they land. The desktop repo gains a Windows CI
  workflow. macOS builds stay deferred (unsigned dev build at `M3-T34` only). No change to the stack
  choice itself; ADR-019's rationale stands.
- **Alternatives**: stay on the deferred path until M6; switch to .NET/Avalonia (rejected again for
  the same reasons as ADR-019).

---

## ADR-021 - Browser-mediated device linking for desktop Google / SSO sign-in

- **Status**: Accepted (implemented 2026-12-01)
- **Date**: 2026-12-01
- **Context**: Users provisioned via Google Sign-In on the web (e.g. `laksiriben@gmail.com`) have a
  `social_accounts` row in IAM but no `user_credentials` password row. The desktop agent currently
  only supports `POST /auth/login` (email + password), so Google-only users cannot sign in on the
  desktop. Running Google OAuth inside the embedded Tauri WebView2 is blocked by Google's
  embedded-webview policy (RFC 8252), and a direct loopback redirect (`http://127.0.0.1:<port>`)
  would require provisioning a separate Google Cloud **Desktop** OAuth client (with a public client
  secret) alongside the existing **Web application** client ID, as well as re-implementing OAuth in
  Rust for every future SSO provider.
- **Decision**: Implement **browser-mediated device linking** (RFC 8628-inspired, hardened with PKCE
  and the existing Ed25519 device proof) between the desktop agent, IAM, and the Next.js web app:
  1. The agent generates a one-time 32-byte `code_verifier` in memory and calls
     `POST /api/v1/auth/device-link/start` with `{ device_name, platform, public_key, code_challenge }`.
     IAM stores a 5-minute Redis record (link state only, never tokens) and returns
     `{ link_id, user_code, verification_url_complete, public_key_fingerprint, expires_in, interval,
     server_time }`.
  2. The agent opens `verification_url_complete` (`{WEB_BASE_URL}/device?code=XXXX-XXXX`) in the
     system browser via `tauri-plugin-opener`, after checking the origin against its configured web
     base and requiring `https` (or `http` + loopback in development). It displays the 8-character
     code, key fingerprint and expiry, with a copy-link fallback for headless/remote sessions.
  3. In the system browser, if the user is not signed in, `/device` redirects to
     `/login?next=/device%3Fcode%3D...`; `next` is validated as a same-origin relative path, held in
     a short-lived httpOnly cookie so it survives the Google GIS POST, and honoured after **Google or
     password** sign-in. `/device` is served through the Next.js BFF (tokens are httpOnly cookies)
     and shows the signed-in account and tenant, device name, platform, key fingerprint, request
     IP/approximate location, agent version and "requested N seconds ago", with an explicit
     "I started this from my desktop app" confirmation before **Approve**.
  4. The agent long-polls `POST /api/v1/auth/device-link/poll` with `{ link_id, code_verifier }` and
     the canonical device-proof header (`X-Device-Proof: v1:<ts>:<nonce>:<body_sha256>:<sig>`,
     verified under the `public_key` stored in the link record, with a single-use nonce). A 20 s
     server-side wait keeps polling under the `auth` rate-limit bucket; `202` on timeout,
     `403 device_link_denied`, `410 device_link_expired`.
  5. On exchange, IAM mints the `TokenPair` **at that moment** — after re-checking that the approving
     user is still `ACTIVE` — then atomically deletes the link (`GETDEL`). The agent runs the existing
     `M3-T23` sequence (`register_device` → `bind_session` → `store_tokens`), keeping Monitoring as
     the single owner of device records.
- **Consequences**: Zero changes to Google Cloud Console; works with the existing `GOOGLE_CLIENT_ID`;
  automatically supports any future SSO or MFA added to the web login page; private keys never leave
  the OS keychain; email + password remains available directly in the agent for offline-first or
  headless setups. `POST /monitor/devices` must not resurrect a revoked device or clear a pending
  remote wipe as part of this flow.
- **Residual risk (accepted)**: a device-code phishing attack remains possible: an attacker starts a
  link, obtains `user_code`, and persuades the victim to approve it, giving the attacker tokens for
  the victim's account. Mitigations: 5-minute TTL, single use, 5-attempt cap, IP-keyed rate limits,
  full device/request metadata on the approval screen, explicit "I started this" confirmation, a
  security notification with one-click revoke, and a tenant switch to disable device linking.
  Requiring fresh re-authentication before approval was considered and rejected for UX; it can be
  added later as a tenant policy without changing the protocol.
- **Alternatives**:
  - *Direct Google OAuth loopback in Rust (`127.0.0.1:<port>`)*: rejected because it requires a
    second Google OAuth client of type "Desktop app" (plus client secret distribution) and couples
    the agent to Google-specific OAuth endpoints.
  - *Custom URL scheme callback (`neatsprint://auth`)*: rejected because any process can register the
    scheme and the one-time code would land in browser history.
  - *Setting a separate password for Google users*: rejected as primary UX because social-only users
    expect single sign-on without managing a second credential.

---

## ADR-022 - Idle time is logged separately once it exceeds a tenant-configured threshold

- **Status**: Accepted (2026-12-05; semantics amended the same day — see Amendment)
- **Date**: 2026-12-05
- **Context**: `FR-WRK-04` originally specified "after the configured idle threshold the timer is
  paused and the user is asked to keep or discard the idle segment" (design §8.5). The 2026-12-05
  UX review (`docs/UX_REVIEW.md` UX-D-02) found that idle minutes are silently absorbed into work
  entries: idle detection exists (`idle.rs`), captures skip after 5 minutes
  (`IDLE_SKIP_SECONDS = 300`, `capture.rs`), heartbeats already carry `active_seconds`/
  `idle_seconds` (FR-MON-10) and the `idle_segments` table exists from `M3-T01` — but nothing
  separates idle from active time on an entry. Three options were tabled: a keep/discard prompt,
  auto-pause, or separate logging.
- **Decision** (Laksiri, 2026-12-05, semantics clarified the same day): **log idle time
  separately** — no prompt, no auto-pause. The timer keeps running. A continuous idle period
  **shorter than N minutes is not considered idle** — it stays work time. Once a continuous
  idle period exceeds N minutes, **the entire period counts as idle** (M minutes, not M − N),
  reclassified from the moment the idle began. Each continuous idle period is evaluated
  independently; classification happens when activity resumes or the timer stops. Every recorded
  idle segment carries the comment **`IDLE at <idle-started-time>`** (formatted with the tenant
  date/time policy, e.g. `IDLE at 14:32`), so the timesheet shows how much was idle and when it
  started. N is the tenant setting **`idle_threshold_minutes`** (default 5, matching the existing
  capture-skip threshold), edited in Admin → Tenant settings next to the monitoring policy. Idle
  is stored as `idle_segments` rows (`resolution` = `AUTO`) and totalled on the work session and
  its time entry; the stop dialog, timesheet, monitoring session view and reports show
  **active vs idle** (FR-RPT-05 already promises idle time in the monitoring summary). The entry
  duration is unchanged (start → stop); idle is an additional breakdown, so
  active time = duration − idle.
- **Amendment (2026-12-05, Laksiri)**: the first record of this ADR described an "N-minute grace
  that counts as work, with idle accrued as M − N". The owner clarified the same day: idle under
  N is simply work; idle over N counts **in full** (M, not M − N); and each recorded idle segment
  is marked with the comment `IDLE at <idle-started-time>`. Nothing was implemented in the
  meantime, so there is no migration impact; `FR-WRK-04`, `UI_UX_DESIGN.md` §8.5 and the
  `IMP-T20` acceptance criteria were written to the amended semantics.
- **Consequences**: `FR-WRK-04` rewritten (`SCOPE.md` §4.6, `IMP-SCP-05`); `UI_UX_DESIGN.md`
  §8.4/§8.5 replace the idle prompt with idle accounting; the `ACCEPTED`/`DISCARDED` resolution
  values retire in favour of `AUTO` (forward-only migration) and `idle_segments` gains a
  comment/metadata field to carry the `IDLE at <time>` marker; the agent must persist idle
  accounting offline and sync it idempotently with its entry; idle bursts shorter than N
  deliberately remain work time (accepted trade-off — N is a noise filter, not a deduction).
  Implementation task: **`IMP-T20`**.
- **Alternatives**:
  - *Keep/discard prompt (original `FR-WRK-04` / design §8.5)*: rejected — it interrupts the user
    and leaves data honesty to a two-second decision.
  - *Auto-pause after N*: rejected — a paused timer needs manual resume and silently stops
    accruing anything when nobody is at the desk.

## ADR-023 - Only the OWNER changes tenant settings

- **Status**: Accepted (2026-12-05)
- **Date**: 2026-12-05
- **Context**: UX review UX-W-44 — the `ADMIN` system-role description ("Manages users, roles,
  settings and all projects"), the `SCOPE.md` persona table and `GLOSSARY.md` imply admins edit
  tenant settings, while the implemented matrix grants `core:tenant:update` only to `OWNER`
  (`ADMIN` = ALL − `core:tenant:update` − `monitor:data:view_all`) and the web settings page
  already says "Only the tenant owner can change settings."
- **Decision** (Laksiri, 2026-12-05): **only the owner can do tenant changes.** The permission
  matrix stays exactly as implemented; role descriptions and documentation are corrected to
  match. Tenant name, date/timezone policy, monitoring policy, retention, aggregation threshold
  and module toggles remain OWNER-only.
- **Consequences**: copy fixes in IAM `permissions.py`, `SCOPE.md` §2 and `GLOSSARY.md` (task
  `IMP-T15`); `SECURITY.md` §5 and the settings page already match — no functional change; any
  future delegation (e.g. module toggles for admins) needs a new ADR.

## ADR-024 - Admin user-maintenance UI is Phase 2

- **Status**: Accepted (2026-12-05); delivered 2026-12-08 (`P2-T23`, web `4f591b6`)
- **Date**: 2026-12-05
- **Context**: UX review UX-W-41 — the IAM APIs exist (`POST /iam/users/{id}/roles`,
  `PATCH /iam/users/{id}`, invitation resend/revoke) but the web Users page ships only the invite
  dialog, while design S-22 lists edit roles / deactivate / resend as screen actions.
- **Decision** (Laksiri, 2026-12-05): **Phase 2.** MVP hardening keeps the Users page read-only
  plus invite; resend/revoke, enable/disable and the role-assignment editor arrive as
  **`P2-T23`**. The APIs remain available and audited in the interim.
- **Consequences**: `DEVELOPMENT_PLAN.md` §9 gains `P2-T23`; `UI_UX_DESIGN.md` S-22 gains a phase
  note; `FR-IAM-05`/`FR-IAM-08` remain satisfied at API level (no scope change); `UX_REVIEW.md`
  UX-W-41 re-pointed to Phase 2. **Delivered 2026-12-08** (`P2-T23`): the Users page now has a
  pending-invitations panel (resend/revoke), a per-user role editor, deactivate/reactivate with the
  session-revocation warning, and Reset MFA in one Manage drawer (`web 4f591b6`).

## ADR-025 - Idle review and approval with effective time

- **Status**: Accepted (2026-12-07)
- **Date**: 2026-12-07
- **Context**: ADR-022 logs idle in full with the `IDLE at HH:MM` marker, but no one reconciles it.
  A manager cannot decide whether reported idle was justified work, and totals silently treat all
  idle as productive.
- **Decision** (Laksiri, 2026-12-07, per `docs/IDLE_REVIEW_PLAN.md` v2):
  - Idle is reported as **discrete segments** (start + duration), not one total. Every segment has
    an optional owner note.
  - A new permission **`work:idle:review`** lets supervisors (`OWNER`, `ADMIN`, `MANAGER`, `LEAD`)
    approve, reject or reset individual segments; `MEMBER` and `VIEWER` do not get it.
  - Review needs both the review permission **and** a view permission covering the target. It is
    team-scoped via `work:log:view_team` unless the caller holds `work:log:view_all`. Reviewers
    may not review their own time.
  - **`effective_seconds = max(0, duration − Σ idle where review_state != APPROVED)`**. PENDING and
    REJECTED idle are excluded; only approved idle counts as effective time.
  - The default review state is `PENDING`, so reported idle is not counted until a supervisor
    approves it. A reviewed segment may be reset to `PENDING`.
  - **An approved segment's note is immutable.** `PATCH /work/idle/{id}` returns
    `409 idle_note_locked` once the segment is `APPROVED`, including for `work:log:edit_any`.
    Corrections go through a supervisor resetting the segment to `PENDING`; the owner can then
    edit and the supervisor re-approves.
  - Stop and sync remain idempotent per `client_id`; segment dedupe uses a partial unique index on
    `(tenant_id, entry_id, started_at)`.
  - The web timesheet renders one line per segment with a state chip; owners edit notes until a
    segment is approved, allowed supervisors approve/reject/reset, and day/week totals show
    tracked vs effective time.
- **Consequences**: `FR-WRK-10` added to `SCOPE.md`; `worklog` gains the review endpoints, the
  `idle_segments` review columns and migration `wrkreview0001`; the desktop agent stores and syncs
  per-segment idle (schema v4); the web timesheet adds note editing and review controls; IAM
  gains the permission (MANAGER/LEAD) and the earlier MANAGER `monitor:*` regression is fixed.
  Legacy totals-only entries materialise as one synthetic PENDING segment, so old agents keep
  working.
- **Update (2026-12-14)**: the report projection now follows the same rule. Worklog sends
  `effective_seconds` with every `time_entry.recorded`/`updated` event and re-emits the entry when a
  segment is reviewed; Reports stores it in `report_time_facts.effective_seconds` and `/reports/time`
  sums it, so the time report and the timesheet agree. Entries recorded before that change (and
  reviews made before the re-emit) are repaired once by migration `wrkeff0001`, which enqueues one
  `time_entry.updated` per affected live entry with the effective figure; legacy totals-only entries
  deduct their pending idle. Deleted entries are skipped, and reviewing an idle segment on a deleted
  entry now returns `404 idle_segment_not_found` so a repair event cannot resurrect a fact.
  Implementation task: **`IMP-T21`**.

## ADR-026 - TOTP MFA for privileged roles

- **Status**: Accepted (2026-12-07)
- **Date**: 2026-12-07
- **Context**: `FR-IAM-10` (should) asks for multi-factor authentication for admin roles before
  public cloud onboarding. A password or a Google session alone could otherwise reach an `OWNER`
  or `ADMIN` account. SMS is excluded (sim-swap, cost, deliverability); WebAuthn is a later option.
- **Decision** (per `docs/MFA_PLAN.md`):
  - Add **account-level TOTP** (RFC 6238) as a second factor. `OWNER` and `ADMIN` are required by
    default (`MFA_REQUIRED_ROLES`); `MANAGER`/`LEAD` and others may opt in.
  - Enrolled users must present a valid code or recovery code before tokens are issued. Password and
    Google sign-in both return a short-lived, audience-scoped `mfa_token`; `POST /auth/login/mfa`
    exchanges it for the normal token pair. Device-link approval inherits the browser session.
  - Secrets are sealed with AES-256-GCM (`MFA_ENCRYPTION_KEY`); 10 single-use recovery codes are
    Argon2 hashes; the 30-second step is recorded so a code cannot be replayed.
  - Enforcement is a server setting (`MFA_ENFORCEMENT=off|grace|on`) and the requirement is derived
    from roles at request time. Users and admins can manage/reset MFA; every action is audited.
  - The requirement is **not** stored on `users`; a role change takes effect on the next request.
- **Consequences**: new `user_mfa` table and migration `iammfa0001` (RLS included); `pyotp`/`qrcode`
  dependencies; two-step web login and a `/me/security` page; an admin reset action on `/admin/users`;
  `FR-IAM-10` moves from should to met; `IMP-SCP-04` closes. A hard server-side block for required
  admins who have not enrolled, and KMS-wrapped key management, are follow-ups. Implementation task:
  **`IMP-T22`**.

## ADR-027 - Notification delivery stays in IAM until push volume justifies a service

- **Status**: Accepted (2026-12-08, implementation decision; the physical service is a deferred
  option Laksiri can trigger)
- **Date**: 2026-12-08
- **Context**: `P2-T07` calls for a notification service (in-app, email, push tokens). The repository
  topology has no `neatsprint-notify`; `neatsprint-chat` is an empty P2 stub. IAM already owns the
  notification table, the `item.assigned` consumer, the audit log and the mailer, and email is not
  on any hot path. A new repo would add CI, compose, gateway, migrations and a second database for
  little current benefit.
- **Decision** (OpenCade, 2026-12-08, for the P2-T07 slice; physical extraction remains a
  Laksiri-triggered option):
  - Keep the notification domain **inside IAM** as a clean module: in-app table + endpoints, the
    event consumer with digest-safe email, and a `push_tokens` registry.
  - The repository topology and Compose stack are unchanged; no new service or database.
  - Physical extraction to a `neatsprint-notify` service is **deferred** until there is a scale
    trigger: mobile push delivery (FCM/APNs) or sustained notification volume that contends with
    identity traffic. The module is written so the consumer and mailer can move without API changes.
  - Actual push sends arrive with the mobile clients (`P2-T10`); `P2-T17` adds the preferences UI.
- **Consequences**: `push_tokens` + migration `iampush0001` (RLS), `/iam/me/push-tokens`, assignment
  digest email wired to the consumer, and `project_name` added to the `item.assigned` payload. No
  new repo, compose service or gateway route. `P2-T07` is delivered; the "extract notification
  service" line in `MASTER_PLAN.md` remains open as the deferred physical step.

## ADR-028 - GitHub linking uses repository webhooks, not a GitHub App

- **Status**: Accepted (2026-12-08, implementation decision for P2-T12)
- **Date**: 2026-12-08
- **Context**: `P2-T12` asks for commits/PRs linked to item keys with status sync. A GitHub App
  needs an App registration (client ID, private key, installation flow, org approval) that is not
  available in this environment, and it would also need installation-token storage. A repository
  webhook delivers the same events with a per-repository HMAC secret and no GitHub credentials.
- **Decision**:
  - An admin maps a repository (`owner/repo`) to a project (`github_repositories`). The service
    generates a 32-byte webhook secret, seals it with AES-256-GCM (`INTEGRATION_ENCRYPTION_KEY`) and
    shows it once with the per-mapping webhook URL.
  - GitHub posts `push` and `pull_request` events to the public
    `/api/v1/tasks/github/webhook/{link_id}`; the service verifies `X-Hub-Signature-256` before
    parsing. Item keys in commit messages, PR titles/bodies and branch names are linked
    (`item_links`); PR state is kept in sync.
  - `auto_done_on_merge` (default off) moves the item to `DONE` when its PR merges, using the
    mapping creator as the history/event actor. Transition validity is respected.
  - The GitHub App installation flow, auto-discovered repositories and installation tokens are
    **deferred**; the repository/second service topology is unchanged.
- **Consequences**: `github_repositories` and `item_links` + migration `taskgh0001` (RLS), the
  project settings GitHub section, an item drawer **Links** tab, a public webhook route in the
  gateway, and `INTEGRATION_ENCRYPTION_KEY`/`PUBLIC_API_BASE_URL` settings. Webhooks are the MVP
  integration; an App can replace it later without changing the item-link API.

## ADR-029 - Public API keys exchange for short-lived tokens; webhooks deliver from IAM

- **Status**: Accepted (2026-12-08)
- **Date**: 2026-12-08
- **Context**: `P2-T14` (FR-INT-03) needs tenant-scoped API keys and outbound webhooks. Every
  service already trusts RS256 access tokens from IAM (ADR-007) and derives tenant identity from
  the token, never a header. Teaching each service a second credential type would duplicate
  verification and risk scope drift. The event stream already carries the domain events a webhook
  needs, and IAM already consumes it for notifications.
- **Decision**:
  - **API keys live in IAM.** `api_keys` stores only the SHA-256 hash and a display prefix. Key
    format is `ns_live_<prefix>_<secret>`; the plaintext is returned once.
  - **Key exchange, not per-request key auth.** `POST /api/v1/auth/api-key/exchange` accepts
    `X-API-Key` (or `Authorization: Bearer ns_live_…`) and returns a 15-minute RS256 token whose
    `scope` is the key's scopes, `roles` is `["API_KEY"]`, and `tid` is the key's tenant. Clients
    cache the token until expiry. Revocation blocks new exchanges immediately; already-issued
    tokens expire within the token TTL. The gateway bypasses ForwardAuth for that single path.
  - **Scopes are permission codes** and must be a subset of the creator's effective permissions.
    `core:apikey:manage` and `core:webhook:manage` cannot be granted to a key, so a leaked key
    cannot mint more keys or reconfigure delivery. New permissions:
    `core:apikey:manage`, `core:webhook:manage` (OWNER/ADMIN).
  - **Webhooks live in IAM as a tenant module.** `webhook_endpoints` holds the URL, subscribed
    events and an AES-256-GCM sealed HMAC secret (shown once). The event consumer fans out one
    `webhook_deliveries` row per matching endpoint; a worker POSTs JSON with
    `X-NeatSprint-Signature: sha256=…`, `X-NeatSprint-Event` and `X-NeatSprint-Delivery`, retrying
    **5 attempts** with 30 s / 2 m / 10 m / 1 h / 6 h backoff. The delivery log is exposed in the
    admin UI.
  - **SSRF guard**: delivery resolves the host and rejects private/loopback/link-local addresses
    unless `WEBHOOK_ALLOW_PRIVATE_HOSTS` is explicitly enabled (dev defaults true; production must
    set false).
- **Consequences**: `api_keys`, `webhook_endpoints`, `webhook_deliveries` + migration
  `iaminteg0001` with RLS; management endpoints under `/iam/api-keys` and `/iam/webhooks`; the
  public exchange route and its gateway allow-list entry; the Admin → **Integrations** screen.
  No new repository or compose service. Deferred: OAuth client-credentials, per-key IP allow
  lists, webhook secret rotation, and a customer-facing developer portal.

## ADR-030 - Chat is team-scoped, ticket-authenticated and Redis-fanned

- **Status**: Accepted (2026-12-08)
- **Date**: 2026-12-08
- **Context**: `P2-T01…T04` introduce the chat service. The architecture doc leaves DM scope
  ambiguous; SCOPE says "one channel per team", and membership already lives in the Team service.
  Browsers cannot set `Authorization` on a WebSocket, and the gateway's ForwardAuth middleware
  would reject a header-less upgrade.
- **Decision**:
  - **Channels belong to a team** (`chat_channels.team_id`), optionally naming a project
    (`project_id`, type `PROJECT`). DMs are out of scope for Phase 2; the schema can add a
    `DIRECT` type later without changing message storage.
  - **Membership is checked against Team on access.** Chat calls
    `GET /internal/teams/{team_id}/members` with the service token and caches the result for 30 s;
    a lookup failure fails closed (`503 dependency_unavailable`), never open. Holders of
    `chat:channel:manage` may read tenant channels for moderation but must still be a member to
    post. Permissions: `chat:channel:view` (all roles), `chat:channel:manage` (manager/lead/admin),
    `chat:message:send` (member and above), `chat:message:moderate` (manager/lead/admin).
  - **Messages** are tenant-scoped rows with soft delete, `@[Name](uuid)` mention parsing plus
    explicit mention ids, and `client_id` idempotency per channel. Sends are rate-limited per user
    per minute in Redis (fail-open if Redis is down). History is cursor-based (`before` + limit).
  - **WebSocket handshake uses a single-use ticket**, not a JWT in the URL: authenticated
    `POST /chat/tickets` stores `sha256(ticket)` in Redis for 60 s; `GET /chat/ws?ticket=` consumes
    it with `GETDEL`. The gateway exposes only `/api/v1/chat/ws` without ForwardAuth; every other
    chat route stays behind it. Presence is a tenant-scoped Redis hash refreshed by socket activity;
    fan-out, typing and presence use Redis Pub/Sub so instances share one stream. Message writes
    stay on HTTP; the socket carries live updates, typing and presence.
- **Consequences**: `chat_channels`, `chat_messages`, `chat_reads` + migration `chat0001` with RLS;
  chat service gains Alembic, JWKS auth, Redis and a Team client; the gateway gains the WS
  allow-list route. Deferred: DMs, message attachments, read receipts beyond last-read, mention
  notifications/email, message search, and WebSocket fan-out load testing (`P2-T15`).

## ADR-031 - Chat moderation uses a moderator-only report queue

- **Status**: Accepted (2026-12-08)
- **Date**: 2026-12-08
- **Context**: `P2-T16` adds moderation/reporting. Deleting a message already exists behind
  `chat:message:moderate`, but moderators need a way to receive and triage complaints without
  watching every channel. Reports contain personal data (reporter identity, free-text detail), so
  they must not be visible to ordinary members.
- **Decision**:
  - A member who participates in a channel can report another member's message with a reason
    (`SPAM`, `ABUSE`, `OFF_TOPIC`, `OTHER`) and optional detail. Self-reports and reports on deleted
    messages are rejected; one report per `(message, reporter)` is stored and repeat submissions
    return the original (idempotent).
  - Reports live in `chat_message_reports` as `OPEN`, `RESOLVED` or `DISMISSED`. The queue is
    tenant-wide and readable only with `chat:message:moderate`; each row carries a message snapshot,
    the channel name and the reporter id. Regular members cannot read reports.
  - Resolving chooses **delete the message** (soft delete, publishes `message_deleted` on the live
    channel, and auto-resolves any sibling open reports for that message) or **dismiss** with an
    optional note. A resolved report cannot be resolved again.
  - There is **no automatic hiding** and no automatic author notification in this slice; moderators
    act explicitly. Reports are retained with the message tombstone for accountability.
- **Consequences**: `chat_message_reports` + migration `chat0002` with RLS; `POST
  /chat/messages/{id}/report`, `GET /chat/reports`, `GET /chat/reports/count`,
  `POST /chat/reports/{id}/resolve`; report/dismiss controls in the `/chat` UI. Deferred:
  auto-flagging thresholds, appeals, reporter anonymity, notification to the author, report export,
  and a retention/erasure policy for report detail.

## ADR-032 - Notification preferences are per-user overrides, not a delivery engine

- **Status**: Accepted (2026-12-08)
- **Date**: 2026-12-08
- **Context**: `P2-T07` delivers in-app notifications and assignment email. Users need control over
  those channels (`P2-T17`), but security mail (password reset, invitations, device-link approval)
  must never be silenceable, and push sending does not exist until the mobile clients land.
- **Decision**:
  - `notification_preferences` stores **explicit per-user, per-type overrides** for `in_app` and
    `email`; a missing row means the type's catalogue defaults. New types can ship without a data
    migration.
  - The catalogue currently lists only implemented types (`ITEM_ASSIGNED`); reserved types are added
    when their producer ships.
  - `GET/PUT /iam/me/notification-preferences` is self-service (authenticated, no extra
    permission); unknown types are rejected.
  - The `item.assigned` consumer checks the assignee's preferences before creating the in-app row
    and before sending email, independently. When both are off, nothing is stored or sent. The
    in-app row remains the idempotency ledger for duplicate events; with in-app off, email is
    at-least-once (the usual stream contract).
  - Security mail bypasses preferences; push delivery is governed by device enrollment (`P2-T10`)
    and is not exposed here.
- **Consequences**: `notification_preferences` + migration `iamnotifpref0001` with RLS; preference
  endpoints; `/me/notifications` UI. No new permission and no changes to gateway or other services.
  Deferred: per-project muting, quiet hours/digest scheduling, push preferences and a preferences
  audit trail.

## ADR-033 - Daily scrum is one scheduled prompt plus a server-rendered template

- **Status**: Accepted (2026-12-09)
- **Date**: 2026-12-09
- **Context**: `P2-T06` adds the daily scrum flow (`FR-CHT-03`: yesterday / today / blockers).
  Chat already carries the message stream, but reminders must fire without a user request, and the
  tenancy model cannot depend on one user's timezone. The tenant has no timezone setting; users do,
  and per-user scheduling would scatter the feature across chat and IAM.
- **Decision**:
  - **The reminder is one prompt message in the channel.** The chat service posts it at the
    channel's configured UTC minute; no fan-out of per-member notifications and no cross-service
    scheduling. Members open the channel and answer. A mention/nudge of non-posters is deferred.
  - **Schedule config lives on the channel**: `standup_enabled`, `standup_time` (UTC `HH:MM`),
    `standup_prompt` (nullable, default copy) and `standup_last_posted_on` (date). Managers set it
    with `PATCH /chat/channels/{id}/standup` (`chat:channel:manage`). Enabling requires a time.
  - **Dedup is a conditional `UPDATE`**, not Redis: the scheduler claims the day by setting
    `standup_last_posted_on = today` only when the column is null or earlier. The claim row count
    decides who posts, so replicas and restarts cannot double-post, and a Redis outage only costs
    live fan-out (the message is still stored).
  - **The template is rendered server-side** (`render_standup`): `**Yesterday**`, `**Today**`,
    `**Blockers**`, one section per line with an em dash for empty answers, so web, desktop and
    mobile later get byte-identical posts. `POST /chat/channels/{id}/standup` requires
    `chat:message:send` + membership and applies the usual rate limit and `client_id` idempotency.
  - **System messages** are flagged (`chat_messages.system`) and have a null `author_id`. Clients
    label them "Daily scrum" instead of a person; they cannot be edited or reported, and only
    moderators can delete them.
- **Consequences**: `chat0003` adds the four channel columns, `chat_messages.system`, and relaxes
  `author_id` to nullable. The chat lifespan starts a polling scheduler (60 s) that can be disabled
  with `STANDUP_SCHEDULER_ENABLED`; unread counts treat system messages as unread by everyone.
  Deferred: per-user timezones, non-poster nudges, public holidays/skip days, escalations, and
  wiring standup answers into reports or AI summaries (`P3-T06`).

## ADR-034 - Chat WebSocket upgrades are ticket-authenticated, not IP-throttled

- **Status**: Accepted (2026-12-09)
- **Date**: 2026-12-09
- **Context**: `P2-T15` load-tested fan-out. The first 50-socket run had exactly 20 upgrades refused
  with `429`: `/api/v1/chat/ws` was routed through `ratelimit-auth`, the 30/min-per-IP limiter
  intended for login. An office behind one NAT address, a browser reconnect storm, or any
  high-connection client would hit the same wall, even though every upgrade already carries a
  single-use ticket.
- **Decision**:
  - Remove the IP rate limiter from the **WebSocket router only**. The upgrade remains
    authenticated by the opaque ticket minted at `POST /chat/tickets`, which is behind ForwardAuth
    and `ratelimit-user` (600/min per user, burst 100).
  - Keep `ratelimit-auth` on the public login/refresh endpoints where IP throttling is the point.
  - Treat concurrent sockets per user as a service concern, not an edge one.
    `P2-T19` later added a **per-user cap of 8 concurrent sockets** (`CHAT_MAX_CONNECTIONS_PER_USER`,
    close `4429`) with a 30-minute socket lifetime; presence already recorded per-connection ids, so
    no protocol change was needed. See `SECURITY_REVIEW_P2.md` WS-01/WS-03.
- **Consequences**: Gateway commit `17afa56` changes only the `api-chat-ws` middleware chain
  (`cors`, `security-headers`, `compress`, `errors-5xx`). Verified: 0/50 and 0/200 upgrade failures
  after the change; the Traefik router API shows the new chain. HTTP chat routes keep the per-user
  limiter. Deferred: distributed rate-limit counters (Traefik's limiter is per instance) and
  connection draining on deploy.

## ADR-035 - Mobile sessions stay refresh-token-only in Phase 2 (no device-bound key)

- **Status**: Accepted (2026-12-09)
- **Date**: 2026-12-09
- **Context**: `P2-T19` (MOB-03) asked whether the Expo client should mirror the desktop agent's
  Ed25519 device key and `X-Device-ID` proof. The desktop needs it because the agent runs unattended
  on an endpoint; the phone already has an OS keystore, a biometric gate and a user present at every
  unlock, and device binding would add a registration ceremony, key rotation and a recovery path
  before the first mobile release.
- **Decision**:
  - Mobile does **not** register a device key in Phase 2. It relies on SecureStore
    (`WHEN_UNLOCKED_THIS_DEVICE_ONLY`), a biometric check before the refresh token is used,
    refresh-token rotation with reuse revocation, 15-minute access tokens, `/auth/logout-all`, and
    the admin/self "revoke session" controls.
  - Access and refresh tokens are never written to AsyncStorage, files, logs or crash reports.
  - Revisit in Phase 3 (or earlier if an enterprise buyer requires it) with the same Ed25519
    registration used by desktop and an explicit device-management screen.
- **Consequences**: A rooted/jailbroken device with an extracted keystore can replay a refresh token
  until it is rotated or revoked; the blast radius is bounded by rotation, the biometric gate and
  revoke-all. No backend change. The mobile contract in `MOBILE_GUIDE.md` records this; the desktop
  agent remains device-bound.

## ADR-036 - Mobile deep links use the `neatsprint://` scheme and are API-authorised

- **Status**: Accepted (2026-12-09)
- **Date**: 2026-12-09
- **Context**: `P2-T10` needs notification taps to open an item, channel or notification. The app
  also needs a stable scheme for Expo Router and for store review. A link must never become an
  authorisation bypass, and universal/app links need a verified domain that is not decided yet.
- **Decision**:
  - Register the custom scheme `neatsprint://` in `app.json` now (Expo Router resolves
    `neatsprint://item/<id>`); HTTPS universal links wait for the production domain decision.
  - Links carry **ids only** — never tokens, emails or titles. The target screen fetches the object
    through the normal API and renders the server's answer; a `403`/`404` shows the standard error
    state instead of cached or guessed content.
  - Unknown routes fall through to the not-found screen, not to Home with partial state.
- **Consequences**: `P2-T10` implements the notification router and validates tenant/team access by
  calling the API. Deep links cannot leak cross-tenant data because the API scopes every read.

## ADR-037 - Mobile offline writes use SecureStore, not a SQLCipher database

- **Status**: Accepted (2026-12-09)
- **Date**: 2026-12-09
- **Context**: `P2-T09` needs status changes and manual time to survive connectivity loss. `P2-T19`
  (MOB-02) requires the queue to be encrypted at rest, and allows either a SQLCipher-backed database
  or SecureStore with minimum fields. The queue is small (two write kinds, no attachments), must
  work in Expo Go, and should not add a native build or a second encryption key lifecycle before the
  first store release.
- **Decision**:
  - Store each queued write as one **SecureStore** value (`WHEN_UNLOCKED_THIS_DEVICE_ONLY`) with a
    chunked index key; keep only the fields the API needs (ids, timestamps, duration, comment,
    status) and cap the queue at **100** entries.
  - Time entries carry a client **UUIDv7**; flush batches them to `POST /work/sync` with a stable
    `Idempotency-Key`, so a lost response cannot double-log time. Status changes post one at a time
    (a repeated change is a no-op).
  - Retry network/408/429/5xx with the desktop ladder (30 s, 2 m, 10 m, 30 m, 1 h); other 4xx mark
    the entry failed and keep it visible for Retry/Discard. Purge the queue on sign-out,
    sign-out-everywhere and session expiry.
- **Consequences**: No native SQLCipher dependency, and the queue is testable in Node. Each entry
  must stay under the SecureStore value guidance, so comments are capped at 500 characters and
  attachments are out of scope. Reads stay in the in-memory React Query cache: after a cold start
  without connectivity the user needs one successful load before queueing new writes; revisit a
  persisted read cache (and SQLCipher) if mobile grows bulk edits, chat drafts or attachments.

## ADR-038 - Mobile Google sign-in ships in Phase 2 as `P2-T24`, after release signing exists

- **Status**: Accepted (2026-12-09)
- **Date**: 2026-12-09
- **Context**: `FR-IAM-02` requires Google OAuth2/OIDC sign-in. `M1-T10` implemented
  `POST /auth/social/google`, and both the web app (`M1-T29`) and the desktop agent (ADR-021) use
  it. Mobile `P2-T08`/`P2-T09` shipped email/password + TOTP only, so accounts provisioned through
  Google that have no password — such as the demo tenant's `laksiriben@gmail.com` — cannot sign in
  on the phone at all, and an invitation accepted via Google leaves the user unable to use mobile.
  Google requires an OAuth client bound to the app's package name and signing-certificate SHA-1;
  the release keystore only exists after `P2-T13`, and `P2-T20` must not submit a build that
  excludes Google-provisioned users.
- **Decision**:
  - Add **`P2-T24` Mobile Google sign-in**, scheduled after `P2-T13` (release pipelines) and before
    `P2-T20` (store submissions). It is in scope for Phase 2, not deferred to Phase 3.
  - No backend change. The app obtains a Google ID token and calls the existing
    `POST /auth/social/google`, then reuses the normal session path: SecureStore tokens, refresh
    rotation, the biometric gate and the `/auth/login/mfa` step for TOTP accounts.
  - No client secret ships in the app; the flow uses PKCE and the server keeps verifying issuer and
    audience. Account linking by Google `sub`/email stays an IAM responsibility.
  - Local testing uses `expo-auth-session` with a **Web** client ID through Expo's auth proxy
    (works in Expo Go); the standalone build uses native Google Sign-In with the Android/iOS
    clients.
  - Credentials are **owner-provisioned** in Google Cloud (no licence cost): project + consent
    screen, Android client (`com.neatsprint.app` + release SHA-1), iOS client (bundle ID), optional
    Web client for Expo Go. They are recorded as a task dependency: if they are missing when the
    task starts, `P2-T24` is blocked and stays open, never silently descoped.
  - Building it earlier with a debug SHA-1 client is allowed if the owner asks, but is not the
    default because the client would have to be recreated for release.
- **Consequences**: Mobile reaches sign-in parity with web and desktop before submission, so
  Google-only invitees and store reviewers can use the phone app. The build gains an EAS
  environment distinction (debug vs release OAuth client) and one owner-side setup step. Until
  `P2-T24` lands, mobile sign-in remains email/password + TOTP and this limitation is documented
  in `MOBILE_GUIDE.md`.

## ADR-039 - Push delivery is direct FCM from IAM, disabled without a service account

- **Status**: Accepted (2026-12-09)
- **Date**: 2026-12-09
- **Context**: `P2-T10` completes the push path that `P2-T07` left as registry-only. `API_SPEC.md`,
  `DATA_MODEL.md` and `ARCHITECTURE.md` already specify provider tokens (`FCM`/`APNS`) and IAM as
  the delivery owner (ADR-027), and `SECURITY.md` treats provider tokens as bearer secrets. Expo Go
  cannot receive remote pushes sent from our own Firebase project (Expo removed remote push from
  Expo Go in SDK 53+), so delivery can only be exercised on a development build; Expo's own push
  service would work in Expo Go but adds a data subprocessor the architecture does not need.
- **Decision**:
  - Deliver from the IAM event consumer with the **FCM HTTP v1** API, authenticated by a Firebase
    service-account JSON (`FCM_SERVICE_ACCOUNT_JSON`) and guarded by `PUSH_ENABLED` (default off),
    mirroring how email is optional (`EMAIL_ENABLED`).
  - The payload carries `notification` (title/body) and `data` (`type`, `link`) so a tap can deep
    link. Assignment notification links gain `?item=<id>`; the web ignores the extra parameter and
    the mobile router opens the item.
  - Tokens are never logged. An FCM `UNREGISTERED`/404 answer deletes the stale registry row.
  - APNs is stored by the registry but not sent yet; iOS delivery is added with the iOS release
    build in `P2-T13`, when the APNs key exists.
  - No Expo push service and no new subprocessor. The Firebase project is owner-provisioned and
    free; without it push is skipped with `push_delivery_skipped` and nothing else changes.
- **Consequences**: The code path, token lifecycle and deep-link routing are testable now (unit
  tests plus live registry checks); real on-device delivery is verified in `P2-T13` with a dev
  build, and `P2-T21` reruns it. Because the sender lives in IAM, moving notifications to a
  dedicated service later (ADR-027 trigger) moves this module with them.

## ADR-040 - Remote timer stop asks the desktop agent to stop; the phone never writes the entry

- **Status**: Accepted (2026-12-09)
- **Date**: 2026-12-09
- **Context**: `FR-MOB-04` lets a user stop the desktop timer from the phone (`P2-T11`). The phone
  cannot stop the session server-side without losing data: idle segments, the `IDLE at` comments
  and the client UUIDv7 live on the agent, and a server-side `/work/stop` from the phone would
  create an entry with zero idle time and then race the agent into a duplicate. The agent already
  polls Monitoring every 20 seconds for device commands (SUSPEND/RESUME/REVOKE/WIPE).
- **Decision**:
  - `POST /work/timer/stop-remote` checks the caller owns the open session, then asks Monitoring's
    internal API to queue a `STOP_TIMER` command for the session's `device_id`. It answers
    `202 Accepted`; a pending command of the same type is reused.
  - The agent handles `STOP_TIMER` by running the same stop path as the Stop button (idle segments,
    client id, transparency entry) and acknowledges. If the agent is offline the command waits and
    is applied on its next successful poll; the phone says so instead of claiming the timer
    stopped.
  - Timers started on the web (no device) answer `409 no_device`, and the phone falls back to
    `POST /work/stop`, which is correct because there are no agent-side idle segments to preserve.
  - Revoked or unknown devices answer `409 device_not_found`; the phone falls back to the server
    stop for the same reason.
- **Consequences**: Time data stays authoritative on the agent, so idle time and privacy rules keep
  working. The phone cannot stop a timer whose desktop is offline; the interface states that and
  the agent stops as soon as it reconnects (the command has no TTL). A future hardening step could
  expire the command and offer a "force stop" that closes the session server-side with an explicit
  `STOPPED_REMOTELY` marker.

### Amendment (2026-12-10) - the timer belongs to a user on one owned device

Field testing showed three gaps, now closed:

- **Device identity comes from the authenticated device.** The agent never sends `device_id` in the
  body; it holds a device-bound token (`did`) and signs requests with `X-Device-ID`. `/work/start`
  now uses the principal's device, so real desktop sessions carry a `device_id` (without this the
  phone said "On the web app" and stop-remote answered `no_device`).
- **A caller can only name its own device.** A body device that contradicts the signed device is
  rejected (`422 invalid_device`), and the named device must exist in Monitoring under the same
  tenant **and** user. Monitoring's internal command endpoint also requires `user_id`, so a command
  can never be queued on somebody else's machine.
- **One timer per user, on one device.** The database already allows one open session per user; a
  start from a second desktop now answers `409 session_on_other_device` and leaves the first timer
  running. Only a same-device start (the agent re-opening after a crash) keeps `session_exists`,
  which the agent handles by stopping its own session and starting again. To move to a second
  desktop, the user stops the first timer there or from the phone.

## ADR-041 - Mobile releases build with EAS; credentials and stores stay owner-provisioned

- **Status**: Accepted (2026-12-09)
- **Date**: 2026-12-09
- **Context**: `P2-T13` needs signed Android and iOS artifacts, an E2E gate and a repeatable release
  path. The team has Windows hosts and no Mac, so local iOS signing is not available. The app is
  Expo-based and `P2-T24` needs the release signing SHA-1, which only exists once a keystore does.
  Apple's developer programme and the Play Console are paid accounts the owner must hold.
- **Decision**:
  - Build with **EAS Build** (`preview` internal APK, `production` store binary) and submit with
    **EAS Submit** at `P2-T20`. EAS manages the Android keystore and build numbers
    (`appVersionSource: remote`, `autoIncrement` in production).
  - The pipeline is a manual `workflow_dispatch` in the mobile repo, gated on an `EXPO_TOKEN`
    secret; it fails with a clear message instead of silently skipping. No signing material is
    committed, and no credentials live in the repository.
  - `npm run version:check` pins the marketing version and the identifiers Google/Apple bind OAuth
    clients to; `RELEASE_STRICT=1` also requires the EAS project id.
  - Store listing, data-safety and privacy answers live in `services/neatsprint-mobile/store/` so
    submissions are reviewed in git. No public URL is invented; legal placeholders stay explicit.
  - Mobile E2E is Maestro (`maestro/smoke.yaml`) against a preview build, run as a release gate and
    at `P2-T21`; it is not a CI job yet because a hosted emulator plus Maestro is slow and adds a
    runner dependency before the first store build.
- **Consequences**: Releases do not depend on a Mac, and the keystore exists before the Google
  sign-in task. The build path depends on Expo's service; the project remains a standard React
  Native app, so leaving EAS later means recreating the keystore and CI steps. Store accounts and
  legal URLs remain explicit blockers for `P2-T20`, not hidden assumptions.

## ADR-042 - The AI assistant mirrors the caller's permissions, audits everything and can be switched off

- **Status**: Accepted (2026-12-11)
- **Date**: 2026-12-11
- **Context**: `P3-T01/T04/T09/T10/T11` must land before any AI feature, because permission
  mirroring, auditability, PII handling and spend control cannot be retrofitted onto a working
  assistant. The vendor is not chosen yet, and the choice carries cost, latency and data-processing
  terms (risk `R-09`/`R-10`), so the service cannot hard-code one provider.
- **Decision**:
  - **Provider adapter with a first-class stub.** `LLM_PROVIDER` selects `stub` (default),
    `openai`, `anthropic` or `gemini`. `stub` is deterministic, in-process and free, so
    development, tests and CI exercise scrubbing, quotas and audit without a key. A cloud provider
    without its key fails with `provider_not_configured`; a keyed provider whose client is not built
    fails with `provider_not_implemented`. There is no silent fallback between vendors.
  - **Zero retention is enforced.** `LLM_ALLOW_TRAINING` must stay `false`; setting it to `true`
    makes the service refuse to build a cloud provider rather than quietly accept weaker terms.
    The concrete clients land with the vendor decision (open question 1 in `RETROSPECTIVE_P2.md`).
  - **On-behalf-of is an intersection, not a union.** A tool is usable only when the caller *and*
    the AI service account hold its permission (`TOOL_PERMISSIONS` + `AI_SERVICE_PERMISSIONS`). The
    prompt itself declares the permission it needs, so a prompt cannot be used by someone without
    the underlying right.
  - **Audit before the answer is returned.** One row per request records the scrubbed prompt, tools,
    sources, scrubbed response, provider, model, tokens, micro-USD cost, latency and redaction
    count. The table is append-only: a trigger rejects `UPDATE` and `DELETE`, so a bug cannot
    rewrite history (NFR-SEC-05), and rows are kept for `AI_AUDIT_RETENTION_DAYS`.
  - **PII and secrets are redacted twice** — on every supplied prompt variable and on the answer
    before it is stored or returned — with category markers (`[email]`, `[phone]`, `[api_key]`,
    `[card_number]`, `[url_credentials]`, `[ip_address]`).
  - **Quotas and switches**: `AI_ENABLED` is a platform switch; `ai_tenant_state` holds a per-tenant
    switch with a reason plus optional `daily_requests`/`monthly_tokens` overrides, where `0` means
    "blocked" and `null` means "use the default". A daily per-user request cap and a monthly
    per-tenant token cap are checked before the provider is called, using local token estimates, so
    a refused request costs nothing. Cost is stored as integer micro-USD, never a float.
  - **Status codes respect the gateway.** A disabled assistant answers `409 ai_disabled` (not 503),
    because the gateway rewrites 5xx bodies into a generic problem page and the reason would be
    lost. Quota refusals stay `429`; the gateway renders its rate-limit page there, so clients read
    `GET /ai/usage` for which limit was hit and what is left.
- **Consequences**: No AI feature can bypass permissions, audit, redaction or quotas, and the
  vendor decision becomes a configuration change plus one client module. The stub produces
  obviously synthetic text, so it is unusable as a "demo AI" — a deliberate trade to avoid
  shipping an answer that looks real. Quota and cost figures rely on provider-reported token
  counts; the local estimate only guards the pre-call check.

## ADR-043 - Retrieval is a permission-filtered vector library fed by internal ingestion

- **Status**: Accepted (2026-12-11)
- **Date**: 2026-12-11
- **Context**: `P3-T02`/`T03` add retrieval over project text. The AI service may not read another
  service's database (`ADR-002`), and every retrieved passage must be something the caller could
  have opened themselves (`FR-AI-01`, `FR-AI-04`). Deletions must never leave a stale vector behind
  (`FR-AI-05`, `P3-T08`).
- **Decision**:
  - **Documents arrive through an internal API**, `POST /internal/documents`, guarded by the shared
    service token and mounted outside `/api/v1` so the gateway never exposes it. Ownership services
    push `{tenant, source, source_id, title, content, required_permission, project_id, owner_id}`
    and call `DELETE /internal/documents/{source}/{source_id}` when the record disappears; deletes
    remove the chunks immediately.
  - **One permission per document, enforced in SQL.** Retrieval filters
    `required_permission IN (caller ∩ service)`, so a document is reachable only with a right both
    sides hold; there is no post-filtering in the prompt layer.
  - **Chunking is fixed-window with overlap** (900/120 by default) split on sentence then word
    boundaries, because chunk size affects retrieval quality more than the model does.
  - **pgvector with an HNSW cosine index**, embedding `vector(384)`, `pgvector/pgvector:pg16` as the
    local image (same PG 16, existing data preserved). The embedding model name is stored per
    document and per chunk, so a model change is detectable and a re-embed is a job, not a guess.
  - **Idempotent ingestion by content hash**: re-pushing an unchanged document does no embedding
    work, which keeps "save on every edit" cheap.
  - **Embedding adapter mirrors the chat adapter**: `EMBEDDING_PROVIDER=stub` hashes tokens into a
    fixed vector (deterministic, offline, free); `openai`/`gemini`/`cohere` answer
    `embedding_not_implemented` until chosen. Changing the embedding provider means re-embedding the
    library and a new dimension in the schema.
  - **Sources are an allow-list** (`AI_DOCUMENT_SOURCES`), so a caller cannot invent a source that
    bypasses a permission mapping.
- **Consequences**: No cross-service database access and no unpermissioned retrieval. Two
  operational costs: producers must call the two internal endpoints (which lands with each
  feature's integration), and a model change requires a re-embed job. The stub embedder makes
  ranking demonstrable but not production-quality; it is clearly labelled by its model name.

## ADR-046 - Personal text is owner-scoped; projects, sprints and teams join the corpus

- **Status**: Accepted (2026-12-12)
- **Date**: 2026-12-12
- **Context**: The assistant answered about tasks, then about projects and sprints (ADR-043 lineage). Two more sources were requested: worklog text (what a person wrote) and team membership.
  Worklog text is *personal*: a manager may already read aggregate hours, but that must not imply
  reading someone's written words. Team membership needs names, which the team service does not
  store.
- **Decision**:
  - **Owner scoping in retrieval.** A document with `owner_id` is returned only to that user.
    Documents without an owner (items, comments, projects, sprints, teams) remain governed by their
    permission in the caller ∩ service intersection. Items and comments therefore carry **no**
    owner, even when assigned: their visibility is the project, not the assignee.
  - **Worklog entries are personal documents** (`worklog.entry`, `work:log:view_own`, `owner_id` =
    the entry's user), containing the manual comment, the idle note, duration and links. They are
    indexed on timer stop, manual add, offline sync and edit, and purged on delete. Managers keep
    aggregate hours from the computed facts endpoint; they do not read the text.
  - **Teams are shared documents** (`team.team`, `team:team:view`), containing name, description,
    lead and members with roles. Member names are resolved through IAM's internal lookup at index
    time (ids when it is unavailable), because the team service stores only ids. Re-indexed on team
    update and on member add/remove, so membership answers stay current.
  - **Backfill stays in one place per format.** Items, projects, sprints and entries are formatted by
    `scripts/ai-backfill.mjs` mirroring the service builders; teams are reindexed through the team
    service's own `POST /internal/teams/{id}/reindex`, because their document needs IAM lookups and
    duplicating that in Node would let the formats drift.
- **Consequences**: Personal text cannot leak to a manager through the assistant, and team answers
  name people instead of ids. The cost is one more rule to remember when adding a source
  (`owner_id` means personal; absence means permission-governed), and the assistant now returns
  somewhat more documents per query, so the score floor and limit matter more.

## ADR-044 - One OpenAI-compatible client; the development vendor is OpenCode Go, production stays open

- **Status**: Accepted (2026-12-11)
- **Date**: 2026-12-11
- **Context**: `P3-T05`–`T07` need real model output to be worth building, but the production
  vendor is undecided and every candidate bills, holds data and words its terms differently. The
  owner subscribes to **OpenCode Go**, whose inference endpoint is OpenAI-compatible at
  `https://opencode.ai/inference/go/openai/v1` (DeepSeek V4.1 Flash, $0.15/$0.60 per Mtok, 0-day
  retention under a ZDR agreement renewed monthly). Its documentation says Go is built for coding
  agents and asks clients to identify themselves and send a stable `x-opencode-session`; embedding
  and decision endpoints need neither.
- **Decision**:
  - **One client, configured not coded.** The cloud provider is `openai-compatible` with
    `LLM_BASE_URL`, `LLM_MODEL`, `OPENAI_API_KEY` and the two price values. OpenAI, Azure, DeepSeek,
    a local vLLM/Ollama server and the development endpoint are therefore the same code. Native
    Anthropic/Gemini clients stay unbuilt until a vendor is chosen.
  - **OpenCode Go is development and testing only.** It is wired through `.env` (gitignored) with
    `OPENCODE_API_KEY`, a product user agent and a per-conversation session id. No customer data
    belongs there: production uses a separate vendor, and switching is those environment values
    plus, if the vendor is not OpenAI-shaped, one client module.
  - **Grounded answers.** `POST /ai/ask` retrieves first and instructs the model to answer only
    from numbered sources, returning the citations it was given; an empty library yields an honest
    "no source matched" answer rather than a guess.
  - **Streaming is additive.** `POST /ai/ask/stream` speaks SSE (`meta`, `token`, `done`, `error`)
    with `X-Accel-Buffering: no`; anything that can be a normal status code is raised before the
    stream opens, so clients never parse errors out of an event body. `/ai/ask` stays JSON.
  - **Writes stay confirm-gated.** A draft is stored in `ai_actions` with an expiry and belongs to
    its creator; confirming creates the item with the **caller's own token**, so the task service
    applies its own permission check and audit. The AI service holds no write credential.
  - **Output budget of 1600 tokens.** An 800-token cap was exhausted by reasoning on a summary,
    returning an empty answer; the cap is now explicit and configurable.
  - **Numbers are computed, never generated** (amendment, same day). A question that asks for
    hours or a ranking (for example "who worked most this week in FLOWX") is answered from
    `GET /internal/projects/{id}/time` in Worklog — per-user totals over a half-open window — with
    names from IAM's internal lookup. The model receives the figures as authoritative facts and
    only phrases them; it cannot recalculate them. Reading team time requires `work:log:view_team`
    for the caller **and** the service account. Retrieval stays for text ("what is blocking
    AUTH-12"), because a `SUM` is not a passage.
- **Consequences**: The vendor decision is configuration, and development is unblocked without a
  new account. The development endpoint is not covered by any SLA and is intended for coding
  agents, so it must not be treated as the production path; its ZDR agreement is also renewed
  monthly, which is another reason production data never goes there. Streaming token counts are
  estimates when the provider omits usage on the final chunk; quota enforcement still relies on the
  pre-call estimate.

---

## Decision Log Summary

| ADR | Title | Status | Milestone |
| :--- | :--- | :--- | :--- |
| 001 | Python + FastAPI | Accepted | M0 |
| 002 | DB per service on one cluster | Accepted | M0 |
| 003 | Traefik gateway | Accepted | M0 |
| 004 | UUIDv7 identifiers | Accepted | M0 |
| 005 | KMS envelope encryption for screenshots | Accepted | M3 |
| 006 | Server-authoritative privacy window | Accepted | M3 |
| 007 | Defence-in-depth JWT validation | Accepted | M1 |
| 008 | Reporting projections | Accepted | M4 |
| 009 | Outbox + Redis Streams | Accepted | M0 |
| 010 | Device key-pair binding | Accepted | M3 |
| 011 | Chat/mobile in Phase 2 | Accepted | — |
| 012 | Many users per tenant; account belongs to one tenant (global unique email) | Accepted | M1 |
| 013 | Multi-repo + contracts | Accepted | M0 |
| 014 | Next.js web stack | Accepted | M0 |
| 015 | Manual billing in MVP | Accepted | M1 |
| 016 | No screenshot backups | Accepted | M3 |
| 017 | Monotonic time + server clamp | Accepted | M3 |
| 018 | Runtime language policy (Python / Rust / TS) | Accepted | M3 |
| 019 | Desktop agent stays Tauri v2 + Rust; deferred | Accepted | M3/M4 |
| 020 | Desktop agent development resumed on a Windows toolchain | Accepted | M3 |
| 021 | Browser-mediated device linking for desktop Google / SSO sign-in | Accepted | M3 |
| 022 | Idle logged in full once past the tenant threshold, with an `IDLE at <start>` comment | Accepted | Post-MVP |
| 023 | Tenant settings are OWNER-only; ADMIN role copy aligned | Accepted | Post-MVP |
| 024 | Admin user-maintenance UI deferred to Phase 2 | Accepted | Phase 2 |
| 025 | Idle review & approval with effective time | Accepted | Post-MVP |
| 026 | TOTP MFA for privileged roles | Accepted | Pre-launch |
| 027 | Notification delivery in IAM until a service is justified | Accepted | Phase 2 |
| 028 | GitHub linking via repository webhooks | Accepted | Phase 2 |
| 029 | API keys exchange for tokens; webhooks delivered from IAM | Accepted | Phase 2 |
| 030 | Team-scoped chat with ticket-authenticated WebSocket | Accepted | Phase 2 |
| 031 | Chat moderation uses a moderator-only report queue | Accepted | Phase 2 |
| 032 | Notification preferences are per-user overrides | Accepted | Phase 2 |
| 033 | Daily scrum is a scheduled channel prompt with a server-rendered template | Accepted | Phase 2 |
| 034 | Chat WebSocket upgrades are ticket-authenticated, not IP-throttled | Accepted | Phase 2 |
| 035 | Mobile sessions stay refresh-token-only in Phase 2 (no device-bound key) | Accepted | Phase 2 |
| 036 | Mobile deep links use the `neatsprint://` scheme and are API-authorised | Accepted | Phase 2 |
| 037 | Mobile offline writes use SecureStore, not a SQLCipher database | Accepted | Phase 2 |
| 038 | Mobile Google sign-in (`P2-T24`) ships after release signing, before store submission | Accepted | Phase 2 |
| 039 | Push delivery is direct FCM from IAM, disabled without a service account | Accepted | Phase 2 |
| 042 | AI mirrors the caller's permissions, audits everything, and has provider/quota/kill switches | Accepted | Phase 3 |
| 043 | Retrieval is a permission-filtered vector library fed by internal ingestion | Accepted | Phase 3 |
| 044 | One OpenAI-compatible client; OpenCode Go for development, production vendor still open | Accepted | Phase 3 |
| 046 | Personal documents are owner-scoped; projects, sprints and teams join the corpus | Accepted | Phase 3 |
| 040 | Remote timer stop queues a `STOP_TIMER` device command instead of writing the entry | Accepted | Phase 2 |
| 041 | Mobile releases build with EAS; credentials and stores stay owner-provisioned | Accepted | Phase 2 |

## Change Log

| Date | Change |
| :--- | :--- |
| 2026-11-21 | ADR-001…017 recorded during initial planning |
| 2026-11-21 | ADR-018 added: runtime language policy (Python services, Rust for CPU-bound work, Next.js not a backend) |
| 2026-11-24 | ADR-019 added: keep Tauri v2 + Rust for the desktop agent; defer M3 desktop tasks |
| 2026-11-28 | ADR-020 added: desktop agent development resumed on the Windows Rust/Tauri toolchain |
| 2026-12-01 | ADR-021 proposed: browser-mediated device linking (PKCE + Ed25519 proof) for desktop Google sign-in |
| 2026-12-01 | ADR-021 accepted after implementation (IAM `d3dfd11`, gateway `7082113`, web `281b513`, desktop `5b5d7d3`) |
| 2026-12-05 | ADR-022/023/024 added from the UX review decisions: idle time logged separately after the tenant `idle_threshold_minutes` grace (no prompt, no auto-pause); tenant settings stay OWNER-only with copy aligned; admin user-maintenance UI deferred to Phase 2 (`P2-T23`) |
| 2026-12-05 | ADR-022 amended the same day per Laksiri's clarification: idle under N is work; idle over N counts in full (M, not M − N); each recorded idle segment carries the comment `IDLE at <idle-started-time>` |
| 2026-12-07 | ADR-025 added and accepted: per-segment idle review, `work:idle:review`, effective time excludes PENDING/REJECTED idle, self-review forbidden, team-scoped review, approved note locked until reset to PENDING (`IMP-T21`) |
| 2026-12-07 | ADR-026 added and accepted: account-level TOTP MFA for OWNER/ADMIN, RS256 MFA challenge, AES-GCM secrets, Argon2 recovery codes, step replay guard, enforcement off/grace/on, audited admin reset (`IMP-T22`) |
| 2026-12-08 | ADR-027 added and accepted: notification delivery stays in IAM (in-app, email, push registry); physical service extraction deferred until mobile push/volume (`P2-T07`) |
| 2026-12-08 | ADR-028 added and accepted: GitHub linking via per-project repository webhooks with HMAC secrets and sealed secrets; GitHub App deferred; opt-in auto-DONE on merge (P2-T12) |
| 2026-12-08 | ADR-029 added and accepted: tenant API keys hash-only in IAM, exchanged for 15-minute scoped tokens; outbound webhooks with HMAC-SHA256, 5 retries and an SSRF guard, delivered from the IAM event consumer (P2-T14) |
| 2026-12-09 | ADR-033 added and accepted: daily scrum posts one scheduled prompt per channel per UTC day, deduped by a conditional update; template rendered server-side; system-authored messages with null author (P2-T06) |
| 2026-12-09 | ADR-034 added and accepted: the chat WebSocket upgrade is authenticated by its single-use ticket and no longer IP-rate-limited; ticket minting stays per-user limited (P2-T15) |
| 2026-12-09 | ADR-035/036/037 added and accepted: mobile stays refresh-token-only with no device key, `neatsprint://` deep links carry ids only and are API-authorised, offline writes queue in SecureStore with an `Idempotency-Key` (P2-T08/P2-T09) |
| 2026-12-09 | ADR-038 added and accepted: mobile Google sign-in is scheduled as `P2-T24`, after `P2-T13` release signing and before `P2-T20` store submission; it reuses `/auth/social/google`, and the owner-provisioned Google OAuth clients are the blocking dependency |
| 2026-12-09 | ADR-039 added and accepted: mobile push delivers directly through FCM HTTP v1 from the IAM event consumer, disabled without `PUSH_ENABLED` + a service account; Expo push service avoided, APNs deferred to `P2-T13` (`P2-T10`) |
| 2026-12-09 | ADR-040 added and accepted: the phone stops a desktop timer by queueing a `STOP_TIMER` device command, so the agent writes the entry with its idle segments; web-started timers fall back to `/work/stop` (`P2-T11`) |
| 2026-12-09 | ADR-041 added and accepted: mobile builds and submission use EAS (preview APK, production store binary, EAS-managed keystore/versions); the release workflow is manual and gated on `EXPO_TOKEN`; store metadata lives in the repo, accounts and legal URLs stay owner blockers (`P2-T13`) |
| 2026-12-11 | ADR-042 added and accepted: the AI service uses a provider adapter with a deterministic stub, enforces on-behalf-of permissions as an intersection, writes an append-only audit row per request, redacts PII twice, and gates spend with quotas plus platform and tenant switches (`P3-T01/T04/T09/T10/T11`) |
| 2026-12-11 | ADR-043 added and accepted: retrieval uses pgvector with an HNSW cosine index over internally ingested documents, one `required_permission` per document filtered in SQL against the caller ∩ service intersection, idempotent ingestion by content hash, and an embedding adapter whose stub keeps CI vendor-free (`P3-T02/T03`) |
| 2026-12-11 | ADR-044 added and accepted: one OpenAI-compatible client configured by base URL/model/key makes the vendor a config value; OpenCode Go (DeepSeek V4.1 Flash, ZDR monthly) is development/testing only, production uses a separate vendor; answers are grounded with citations, streaming is additive SSE, and writes stay confirm-gated with the caller's own token (`P3-T05/T06/T07`) |
| 2026-12-12 | ADR-046 added and accepted: retrieval hides owner-scoped documents from everyone but their owner, so worklog text (comment, idle note) is indexed as personal; items and comments carry no owner (project visibility); teams are shared documents with member names resolved through IAM at index time (`P3-T05`, `P3-T08`) |
| 2026-12-12 | ADR-047 added and accepted: tenant lifecycle is Core-orchestrated per-service snapshots (NDJSON in one NSBK encrypted archive), screenshots excluded, suspension then purge with a tombstone, restore into the same tenant id, and a positive-only tenant-status cache |

---

## ADR-047 - Tenant lifecycle is Core-orchestrated per-service snapshots, encrypted, and two-step to delete

**Status**: Accepted (2026-12-12) · **Deciders**: Laksiri, OpenCade

**Context**: Tenants can be onboarded but could not be backed up, removed or restored. Full-database
dumps (the rehearsal in `BACKUP_REHEARSAL.md`) cannot be restored per tenant and require database
credentials on the operator machine; the product also has no tenant-delete path.

**Decision**:
1. Core owns lifecycle operations and calls each service's internal `/internal/tenants/{id}/export`,
   `import` and `DELETE` with the service token. No service reads another's database.
2. Backups are one encrypted file (`NSBK` v1: scrypt + AES-256-GCM with framed AAD, manifest last,
   SHA-256 per part) written to `BACKUP_DIR`; the passphrase comes from `BACKUP_PASSPHRASE` and is
   never stored.
3. Screenshot pixels are never exported, and purge removes the tenant's object prefix; deletion is
   final and `deletion_audit` survives.
4. Removal is `suspend` (sign-in refused, sessions revoked) then `purge` (requires the slug and a
   suspended tenant), which writes an immutable tombstone with counts and the last archive name.
5. Restore reuses the archived tenant id and refuses when it exists or the slug is taken; it verifies
   manifest checksums and per-service row counts, and purges the whole tenant on any failure.
6. Suspension uses a positive-only status cache (30s), so a suspension cannot outlive a restore.

**Consequences**: objectionable scripts never hold database credentials; archives are portable across
environments; Monitoring/AI/Reports are purged now and join backup in the second pass; lifecycle calls
run synchronously in the request until a worker is justified; cross-service backup is per-service
consistent, not transactionally global.

**Amendment (2026-12-15)**: Suspension is fail-closed and ordered: Core asks IAM to revoke the
tenant's sessions and refresh tokens with the service token, waits for `200`, and only then sets
`SUSPENDED`; a refusal surfaces as `502 session_revocation_failed` and the tenant stays active. The
IAM route accepts `X-Service-Token` (it previously expected only `X-Bootstrap-Token`, so the call was
rejected and ignored). Restore's operation detail reports one `core` total alongside the other
service totals, so a backup and its restore are directly comparable. `IMP-BKP-02` adds a scripted
round trip (`scripts/lifecycle_verify.py`, CI `lifecycle-verify.yml`) that waits for event projections
to settle before snapshot/purge, proving purge completeness and restore fidelity on every lifecycle
change. Purge still runs at a point in time: an event published by an in-flight background task
afterwards can re-create derived rows, so operators suspend first and allow in-flight work to finish.

**Amendment (2026-12-15, `IMP-BKP-01`)**: Nightly backups use two independent units. Per tenant,
`scripts/backup_all.py` takes an `NSBK` archive for every `ACTIVE` or `SUSPENDED` tenant and keeps the
newest archive per tenant for 14 days. The archive now includes avatars, task attachments and
generated exports from object storage (Core lists `tenant/{id}/` and excludes `screenshots/`), while
screenshot pixels remain excluded by design; purge deletes the whole prefix, pixels included. When
`BACKUP_S3_BUCKET` is set, Core copies the archive to S3 in addition to `BACKUP_DIR`. For whole-platform
recovery, `scripts/backup_platform.py` runs `pg_dump -Fc` for the nine logical databases with the same
retention. The units run at 18:30 UTC via `infra/backup/*.timer` (or a Kubernetes CronJob), expose
Prometheus metrics and two alerts, and a weekly restore drill reuses the disposable tenant
verification. Passphrases live in the deployment secret store, never in the repository.

## ADR-048 - Self-service profile names derive from canonical `full_name`; password change keeps the current session

**Status**: Accepted (2026-12-15) · **Deciders**: Laksiri, OpenCade

**Context**: Users could read `/me` but not edit their name, and `/me/security` only managed MFA;
a signed-in user could only change a password through the emailed reset link. Every service (JWT
claims, chat, notifications, AI indexing, reports, invitations and admin lists) reads one
`users.full_name` string; there are no `first_name`/`last_name` columns.

**Decision**:
1. Keep `users.full_name` canonical. `GET /auth/me` derives `first_name` (first word) and
   `last_name` (everything after it, preserving compound surnames) and reports `has_password`.
2. `PATCH /auth/me` takes `{first_name, last_name}` (first required, last optional), stores
   `full_name = "<first> <last>"` and emits `user.updated`, so no downstream service changes.
3. `POST /auth/me/password` verifies the current password, enforces the existing password policy
   and rejects reuse of the current password. It revokes every other session and refresh token
   (`password_changed`) while keeping the current session signed in. Google-only accounts get
   `409 password_not_set` and the web hides the form.
4. Both actions are audited (`user.profile_updated`, `auth.password_changed`); the emailed reset
   flow stays unchanged.

**Consequences**: No migration and no changes to other services; a multi-word given name is not
representable separately from the family name (documented in the profile UI), and changing a
password signs out other devices by design.

## ADR-049 - Desktop monitoring is tamper-evident and server-authoritative, not tamper-proof

**Status**: Accepted (2026-12-17) - Laksiri approved the decision and all proposed defaults in `docs/AGENT_INTEGRITY_PLAN.md` 3/8
**Deciders**: Laksiri (owner), OpenCade (author)

**Context**: NeatSprint is open source and the desktop agent runs on endpoints the employee can
usually control. An administrator can patch/rebuild the agent, skip captures, delete a local
pending capture before upload, block updates, or submit fabricated time. The current controls
(Ed25519 device proof, SQLCipher, AES-GCM local captures, KMS envelope, signed updater, monotonic
time/server clamp, privacy-window tombstones) protect records once they reach the server, but they
do not let the server prove that an expected capture was skipped or deleted locally before upload.
`SECURITY.md` currently also claims a watchdog/startup integrity check that is not present in the
desktop source. No client-side mechanism can make an admin-controlled endpoint unmodifiable.

**Decision**: Adopt a **tamper-evident, server-authoritative** trust model and deliver it in
`IMP-AGT-01..07` (design in `docs/AGENT_INTEGRITY_PLAN.md`):

1. **Positioning**: product, contracts, admin UI and legal copy describe the agent as
   tamper-evident on employee-administered devices; never claim tamper-proof there. Customers who
   need non-bypassable monitoring use employer-managed devices or a controlled VDI environment.
2. **Capture expectations**: Monitoring issues server-recorded capture leases (device/user, random
   seed, window, tenant min/max interval, max slots). Slot times derive from the seed, so the
   server can compute expected slots for timer-active intervals. Expected slots exist only during
   awake, actively tracked intervals (timer running, not paused/idle-skipped, covered by live
   heartbeat or valid offline lease); sleep, hibernation, power-off, lock, paused and untracked
   periods have no expected slots and are ignored, not treated as untrusted. Default lease
   validity is 24 h, renewable online. Expected slots without a capture or deletion intent become
   `CAPTURE_GAP` records when reconciliation closes/expires the lease. Claimed active time without
   lease/heartbeat coverage is `UNVERIFIED` instead of trusted. Legacy uploads stay accepted during
   transition and are marked `LEGACY_UNVERIFIED`.
3. **Deletion**: Owner deletion inside the privacy window stays allowed, but it is a signed
   `DELETE_CAPTURE` intent to Monitoring. The server writes the tombstone/audit immediately (even
   if the blob never uploaded) and destroys content if present; only dropping the intent leaves a
   gap. Local file deletion queues the same intent. Gaps/deletion metadata are visible to the
   employee's transparency log and tenant admins.
4. **Receipts**: Each capture/deletion receipt is signed by the device key over canonical fields
   `{tenant, device, user, lease_id, slot_index, client_id, captured_at, ciphertext_sha256,
   prev_hash}`. Monitoring enforces one owner per slot, verifies the hash chain per device/lease,
   and rejects unknown, expired, duplicate, replayed or bad-signature receipts.
5. **Time verification**: Worklog tags entries/sessions `VERIFIED` or `UNVERIFIED` with reason codes
   (`MANUAL`, `LEGACY`, `OFFLINE_NO_LEASE`, `CLOCK_SKEW`, `AGENT_POLICY`, ...). `VERIFIED` requires a
   server work session with heartbeat/monotonic/clamp checks within policy; manual, legacy and
   unleased offline time are `UNVERIFIED`. Existing rows backfill as `UNVERIFIED (LEGACY)`. Totals
   are unchanged; API, timesheet, reports and CSV expose the state. Capture gaps and time
   verification remain separate signals.
6. **Agent policy**: Add tenant `min_agent_version` (nullable, off by default) plus a deployment
   floor. Session start, heartbeat and sync evaluate policy and return a documented
   upgrade-required error for blocked agents. Version/build reports are advisory, not integrity
   proof; signed releases and managed enrollment complement them.
7. **Managed-device tier**: Add `device.trust_level` (`STANDARD` default / `MANAGED`), an admin
   approval or one-time MDM enrollment-token flow, and optional tenant `require_managed_devices`.
   `MANAGED` is administrative trust, not hardware attestation. Reserve an `ATTESTED` hook for a
   separate future ADR; no attestation vendor is selected.
8. **Release integrity**: Require production Authenticode and Apple Developer ID/notarisation,
   signed release manifests with SHA-256/SBOM, reproducible-build verification and CI provenance.
   Certificates are owner-supplied; no secrets ship in the agent.
9. **Documentation reconciliation**: In `IMP-AGT-07`, either implement a signed resource manifest
   startup check plus a best-effort watchdog or remove the claim from `SECURITY.md`; do not leave
   unimplemented tamper-detection claims. Add `TC-AGT-001..010` to `TEST_PLAN.md` as slices land.
10. **Scope/cost**: No new vendor or paid attestation service in the first delivery. Only
    production code-signing certificates are an expected owner cost. Out of scope: kernel
    anti-tamper/DRM, content spoofing over VDI/remote desktop, and automatic payroll rejection of
    unverified time.

**Consequences**: A modified agent can still choose not to report or upload, but skipping expected
captures, deleting pending captures silently, replaying slots and presenting unleased/forged time
give the server evidence and an unverified/gap record instead of being trusted. It requires new
Monitoring/Worklog/desktop/contracts/web work, a migration/backlog and a rollout flag with legacy
compatibility, plus legal review of the "tamper-evident" wording. The product stops overstating
what BYOD endpoints can guarantee and offers a clearer enterprise path (managed devices or VDI).

**Open questions for the owner**: the defaults in `docs/AGENT_INTEGRITY_PLAN.md` §8 (positioning,
24 h lease, deletion tombstone semantics, label-only time states, min-version rollout,
managed-tier approval, certificate ownership, watchdog decision, and scheduling versus blocked P2
items).

- [ ] **IMP-ADR-01 (Update ADR-014 for Next.js 16 & npm)**: Record an amendment to ADR-014 noting
  the M5 upgrade from Next.js 15 to **Next.js 16.4.6** (Vitest 5 / Vite 7) to clear high/critical
  dependency advisories, the use of `npm` (`package-lock.json`), and the removal of route-level
  `loading.tsx` files in `v1.0.2` to work around Next.js 16 standalone RSC streaming behavior.
- [ ] **IMP-ADR-02 (Record PDF rendering decision from M4)**: Add a brief note or ADR recording the
  selection of **ReportLab** over headless Chromium/WeasyPrint for M4 PDF exports (`ARCHITECTURE.md`
  §17, `RELEASE_NOTES.md`).


## ADR-050 - Managed-device enrollment is administrator approval of a registered device key

**Status**: Accepted (2026-12-20) - owner asked to proceed with the unblocked IMP-AGT-06 slice
**Deciders**: Laksiri (owner), OpenCade (author)
**Related**: ADR-049, `docs/AGENT_INTEGRITY_PLAN.md` 4.5 / 5

**Context**: ADR-049 approved a `MANAGED` device trust tier with an admin approval or one-time
MDM enrollment-token flow and a tenant `require_managed_devices` setting, while reserving
`ATTESTED` for a future hardware-attestation ADR. No MDM vendor or paid identity service is in
scope for Phase 1, and the owner wants cost-free unblocked delivery now.

**Decision**:

1. The Phase 1 enrollment UX is **administrator approval of an already registered desktop device
   key** from `/admin/devices`: `POST /monitor/admin/devices/{device_id}/trust` accepts
   `{trust_level: "MANAGED" | "STANDARD", reason?}` for callers with `monitor:device:manage`.
   Approving records the device fingerprint in IAM audit (`device.trust_approved`) and enqueues
   `device.trust_changed`; revoking writes `device.trust_revoked`. Repeating the current tier is
   an idempotent `200`; a revoked device returns `409 device_revoked`.
2. No one-time enrollment-token or MDM integration ships in Phase 1. If a customer needs
   zero-touch enrollment, that is a later ADR that may add a token flow on top of the same
   `trust_level` field.
3. Tenant `require_managed_devices` is off by default and exposed through Core tenant settings
   and the internal agent-policy decision. Monitoring (monitoring session start, heartbeat and
   capture lease) and Worklog (timer start and offline sync) reject non-managed devices with
   `403 managed_device_required`. Web-started monitoring sessions without a device are rejected
   when the tenant requires managed devices.
4. `MANAGED` is **administrative trust**, not hardware attestation. `ATTESTED` remains a reserved
   enum/protocol hook (`evaluate_attestation`) and is never issued in Phase 1.
5. The admin Devices page shows the requirement and approve/revoke controls; tenant settings
   shows the `Require managed devices` toggle.

**Consequences**: Admins can approve a known device key and require managed devices without a
new vendor or cost. A stolen/presented device key can still be approved by an admin and
`MANAGED` does not prove endpoint integrity or prevent a local administrator from acting; it
complements signed releases and behavioral gap detection rather than replacing them. Desktop
clients need no new enrollment UI; they receive `managed_device_required` and roll back a
local timer start when the tenant requires an approved device.

## ADR-051 - Defer production code signing and the v1.0.9/v1.1.0 tag

**Status**: Accepted (2026-12-20) - owner decision
**Deciders**: Laksiri (owner), OpenCade (author)
**Related**: ADR-049 D-8, `IMP-AGT-05`, `IMP-AGT-05b`, `docs/RELEASE_NOTES.md`

**Context**: Production code-signing services (Windows Authenticode and Apple Developer
ID/notarisation) are expensive for the current stage. The owner also wants to test the system on
an AWS EC2 instance, publish a simple S3-based NeatSprint website and an S3-based blog before
posting about NeatSprint on LinkedIn.

**Decision**:

1. Defer `IMP-AGT-05` (Windows Authenticode production signing, signed manifest/SBOM/reproducible
   build verification) and `IMP-AGT-05b` (macOS Developer ID + notarisation) until the owner
   approves the certificate budget and provides credentials. They remain open backlog items.
2. Do not cut, tag or announce `v1.0.9`/`v1.1.0` yet. Keep collecting verified changes in the
   [Unreleased] CHANGELOG/RELEASE_NOTES on `main`; cut the release after the owner's AWS EC2
   testing, S3 website and blog milestones (and revisit signing timing then).
3. Until production signing lands, docs and release notes must not claim signed production
   installers or notarised macOS builds. Existing Ed25519 update signing and development signing
   stay as documented; development/unsigned desktop artifacts are for testing only.
4. The unblocked hardening slices (`IMP-AGT-06`, `IMP-AGT-07` excluding legal review, `IMP-SEC-04`,
   `IMP-SBM-*`, `IMP-TST-*`, observability, API contract gaps and Dependabot cleanup) proceed now,
   followed by the AWS EC2/S3 website/blog tasks.

**Consequences**: The desktop release lacks OS-level code-signing assurance for now; this is a
recorded owner cost/risk acceptance and must be stated in the trust-model and release
documentation. The release tag and LinkedIn announcement wait for the AWS test and web
milestones. `IMP-AGT-05`/`05b` can resume without rework once certificates are approved.
