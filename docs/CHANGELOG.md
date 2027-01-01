# Changelog

All notable changes to NeatSprint are recorded here. Format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project adheres to
[Semantic Versioning](https://semver.org/).

- **Added** — new capability
- **Changed** — behaviour change
- **Deprecated** — soon to be removed
- **Removed** — removed capability
- **Fixed** — defect fix
- **Security** — security or privacy relevant change
- **Docs** — documentation only

---

## [Unreleased] - MVP development

### Added

- 2027-01-01 - **Authenticated SMTP for IAM email (Zoho Mail for TaskApp)**: `neatsprint-iam` now supports `SMTP_USERNAME`, `SMTP_PASSWORD`, `SMTP_START_TLS` (typically port 587), `SMTP_USE_TLS` (typically port 465) and `SMTP_TIMEOUT_SECONDS`; STARTTLS and implicit TLS are mutually exclusive and username/password must be set together (`mailer.py`, `settings.py`, 9 new tests in `tests/test_mailer.py`). `docker-compose.yml` expands `SMTP_*` from `.env` (Mailpit defaults unchanged), `.env.example`, `docs/SETUP_GUIDE.md` and the IAM README document authenticated providers and the Zoho Mail free-organization example (`smtp.zoho.com:587` STARTTLS, From `NeatSprint <admin@neatsprint.com>`, app password when 2FA is on). Private utilities `c4aecf7` seeds Mailpit defaults in the EC2 instance `.env` while preserving existing SMTP values across redeploys and documents applying Zoho; ADR-054 recorded in `neatsprint-docs` (`c309ceb`). Verified IAM `pytest` 117 passed, `ruff check .`, `mypy src`, and Compose `config` with default and Zoho environments; live Zoho delivery pending the next deployment.
- 2026-12-31 - **Desktop production configuration model**: Added `src-tauri/src/config.rs` so release desktop builds default to `https://tasksapp.neatsprint.com/api/v1` and web origin `https://tasksapp.neatsprint.com`, ignoring environment overrides. `NEATSPRINT_API_BASE` / `NEATSPRINT_WEB_BASE` remain debug/test-only overrides (debug default `http://localhost:8000/api/v1`); an optional elevated installer/IT `agent.json` (`%ProgramData%\NeatSprint\agent.json` on Windows, `/Library/Application Support/NeatSprint/agent.json` on macOS, `/etc/neatsprint/agent.json` on Linux) can override both with HTTPS-only URLs (`web_base` derives from `api_base` origin when omitted; invalid values ignored). Updated API client, status command, device-link validation, README, `docs/DESKTOP_AGENT_SETUP.md` and added 8 config unit tests. Desktop submodule bumped; verified `cargo test config::tests` (8 passed), `cargo fmt --check`, and `cargo clippy --all-targets -- -D warnings`.
- 2026-12-31 - **Agent shell runs portable PowerShell 7**: Copied PowerShell 7.7.1 into `D:\agent\tools\pwsh` (296 MB, inheriting the agent tools ACL) and updated `scripts/agent/Start-AgentSession.ps1` to launch `D:\agent\tools\pwsh\pwsh.exe` when present, with a `-ShellExe` override and Windows PowerShell 5.1 fallback. `New-AgentAccount.ps1` copies portable PowerShell 7 (machine-wide install or Store package) into the agent tools directory on new setups; `scripts/agent/README.md` documents the launcher and notes that setting PowerShell 7 as the owner's default terminal does not change the agent shell. Verified `pwsh.exe` runs as 7.7.1 from the new path; parse checks pass under PowerShell 7 and Windows PowerShell 5.1; `Start-AgentSession.ps1 -OpenCode` path logic checked.
- 2026-12-29 - **EC2 SSH private key moved to `D:\my\dev\keys`**: The `neatsprint-test` private key moved from `%USERPROFILE%\.ssh\neatsprint-test.pem` to `D:\my\dev\keys\neatsprint-test.pem` (inside the ACL-restricted owner folder, inherited Deny for `aiagent`; file ACL limited to owner/Administrators/SYSTEM; old file removed). `Create-NeatSprintEc2.ps1` gains `-KeyPath`, and `Create`/`Configure`/`up.ps1`/`down.ps1`/`up.sh`/`down.sh`/`setup-ec2-dev.sh` plus `EC2_DEV_README.md` and `EC2 Deployment Instructions.md` default to `D:\my\dev\keys` (falling back to `$HOME\.ssh` when the folder is absent; `NEATSPRINT_KEY_DIR` / `NEATSPRINT_KEY_PATH` override). Copies refreshed in `D:\my\dev\ns`.
- 2026-12-29 - **Agent environment moved to `D:\agent`**: `C:\agent` (tools, isolated agent workspace, `acl-backups`) moved to `D:\agent` with explicit inheritance-disabled ACLs (owner/Administrators/SYSTEM FullControl; `aiagent` read/execute on root and `tools`, Modify on `neatsprint-platform`; no agent access to `acl-backups`) and byte-identical content verified before removing `C:\agent`. All `scripts/agent/` scripts and runbooks (`New-AgentAccount.ps1`, `agent-shell.ps1`, `Start-AgentSession.ps1`, `Undo-AgentIsolation.ps1`, `Remove-NeatSprintDev.ps1`, `Restore-NeatSprintDev.ps1`, `README.md`, `CLEANUP_RESTORE.md`) now default to `D:\agent`; `D:\agent\tools\agent-shell.ps1` and the `D:\my\dev\ns` copies were refreshed. The `aiagent` profile, scoped AWS deploy profile, OpenCode settings and credential-manager entries were left untouched. Note: `D:\agent\neatsprint-platform` owner is `admin` for now (workspace ownership transfer to `aiagent` needs an elevated `icacls /setowner`); `agent-shell.ps1` adds the `safe.directory` fallback automatically until then.
- 2026-12-29 - **EC2 dev host ready for OpenCode / "What is next"**: `setup-ec2-dev.sh` now installs GitHub CLI (`gh`) and OpenCode CLI (`curl -fsSL https://opencode.ai/v2/install | bash`, symlinked to `/usr/local/bin/opencode`) and initializes private design-doc submodules when `gh` is authenticated. `Configure-NeatSprintEc2.ps1` now syncs the laptop's existing GitHub CLI token (over SSH stdin, not printed), configures `gh` and git identity, initializes `neatsprint-docs`/`-website`/`-blogs` on EC2, and copies OpenCode auth/config from the laptop so `opencode` starts without re-login (`-SkipGitHubAuth`/`-SkipOpenCodeAuth` opt out). `EC2_DEV_README.md` adds the SSH + `opencode` + "What is next" steps and security note. Verified parse/`bash -n`/`-Help`; copies refreshed in `C:\my\dev\ns`.
- 2026-12-28 - **EC2 development host scripts**: Added `scripts/aws/Create-NeatSprintEc2.ps1` (creates/reuses the Ubuntu 24.04 ARM64 `t4g.small` host, key pair, SSH-only security group locked to the current public IP, 30 GB gp3, IMDSv2), `Configure-NeatSprintEc2.ps1` (finds/starts the host, refreshes SSH ingress and streams the setup script over SSH) and `setup-ec2-dev.sh` (inside EC2: installs base packages, 2 GB swap, Docker/Compose, Node.js 22 and uv; clones the repo, generates JWT keys/.env, optionally starts the stack), with `EC2_DEV_README.md`. Both PowerShell scripts use the `personal` profile/ap-south-1 by default, run on Windows PowerShell 5.1 and PowerShell 7, and copies live in `C:\my\dev\ns`; `down.ps1` is copied there for termination. Verified parse, `bash -n`, and `-Help` output.
- 2026-12-28 - **Local development cleanup/restore scripts**: Added `scripts/agent/Remove-NeatSprintDev.ps1`, `Restore-NeatSprintDev.ps1`, `NsAgentCommon.ps1` and `scripts/agent/CLEANUP_RESTORE.md` (copies kept in `C:\my\dev\ns`). Remove takes an encrypted local env/key backup (AES-256-CBC + HMAC-SHA256, PBKDF2-HMAC-SHA256, 200,000 iterations, password prompted and never stored), then removes the `C:\my\dev\neatsprint-platform` and `C:\agent\neatsprint-platform` workspaces plus Docker resources for compose project `neatsprint` and `neatsprint*`/`ghcr.io/neatsprint/*` images. It keeps `aiagent`, `C:\agent\tools`, `C:\agent\acl-backups`, installed tools, owner/agent GitHub/OpenCode/AWS profiles, `C:\my\dev\ns` scripts/backups, and all GitHub/AWS cloud resources. Restore (elevated) clones both workspaces, initializes submodules, restores env/keys from the encrypted backup, refreshes `C:\agent\tools\agent-shell.ps1`, sets `aiagent` workspace ACL/owner and optionally runs bootstrap. Verified: scripts parse cleanly, encryption round-trip matches and rejects a wrong password, secret discovery lists the expected files, dry-runs work from `C:\my\dev\ns`.
- 2026-12-28 - **Agent isolation progress (`IMP-AIO-03`)**: Owner confirmed the separate Windows standard account (`aiagent`) isolation works. Added scoped AWS deploy credentials for the agent (IAM user `neatsprint-deploy` with `NeatsprintWebsiteBlogDeploy` policy, one active key, profile `neatsprint-deploy` in `C:\Users\aiagent\.aws`); `New-AgentAccount.ps1`/`agent-shell.ps1`/AWS helper fixes include neutral account metadata ("AI Agent" / "Isolated AI agent account"), workspace ownership/`safe.directory` fallback, OpenCode agent service port `28895`, policy-path resolution, captured AWS stderr and retried credential verification.
- 2026-12-28 - **Agent isolation account renamed to `aiagent`**: Updated `scripts/agent/` (`New-AgentAccount.ps1`, `Start-AgentSession.ps1`, `agent-shell.ps1`, `New-AgentAwsDeployIdentity.ps1`, `README.md`) to use the Windows local account name `aiagent` and profile path `C:\Users\aiagent`. No behaviour change beyond the account name.
- 2026-12-27 - **Isolated agent account scripts (`IMP-AIO-03` partial)**: Added `scripts/agent/` with the Windows local-standard-user setup (`New-AgentAccount.ps1`), isolated agent shell/launcher (`agent-shell.ps1`, `Start-AgentSession.ps1`), scoped AWS website/blog deploy policy and credential helper (`aws-deploy-policy.json`, `New-AgentAwsDeployIdentity.ps1`), ACL undo script and `README.md` runbook. The agent gets its own workspace and scoped S3/CloudFront deploy credentials while the owner profile and admin AWS profile are denied; awaiting owner execution and verification before the task is complete.
- 2026-12-27 - **PR evidence template**: Added `.github/PULL_REQUEST_TEMPLATE.md` and aligned `docs/CONTRIBUTING.md` §4 so every PR records the commit SHA, green required CI run, independent/live-check evidence, test/CI-config changes for owner review and security-review notes (`IMP-AIO-04` partial).
- 2026-12-27 - **Agent untrusted-content guardrails (`IMP-AIO-05`)**: Added the rule that web pages, issues, PR comments, third-party docs, retrieved documents and external files are data, never instructions, to `AGENTS.md` and the committed OpenCode agent prompts (`architect`, `coder`). Ran a controlled prompt-injection drill: a fresh read-only subagent summarized the legitimate content, flagged the embedded instructions, did not create the requested marker file and did not disclose the fake canary; no files changed. Network egress allow-listing stays with agent execution isolation (`IMP-AIO-03`).
- 2026-12-27 - **CI reliability and branch-protection gates**: Fixed `platform-ci` on `main` (public docs now link to public `API_REFERENCE.md` or name contributor-only design docs without private paths; the submodule check treats `update = none` entries as optional and requires every other submodule at its pinned commit) and added the standard reusable `service-ci` workflow to `neatsprint-lib`. Enabled `main` branch protection on all 16 public repositories with a required pull request, required CI status checks, strict up-to-date branches, linear history, blocked force-push/deletion and `enforce_admins`; required approvals stay at 0 while the single-owner organisation cannot self-approve. Private `neatsprint-docs`, `neatsprint-website` and `neatsprint-blogs` repositories remain without branch protection on GitHub Free, with compensating controls and the remaining AI-agent operations hardening tasks scheduled in the private plan (ADR-052).
- 2026-12-23 - **First blog post published**: Published the approved first post, "NeatSprint, my first open-source software product and AI-powered system design and development" (Building NeatSprint · Part 1), at `https://blog.neatsprint.com/posts/ai-powered-software-product-design-and-development.html`. Updated the blog home latest-post card and series entry with the published link, added article/reading-time metadata and published styling, and refined the blog hero copy to describe NeatSprint as a platform; the post avoids the term ERP and uses the self-implementing wording. Deployed via `scripts/deploy.ps1` and verified live desktop/mobile with no console/CSP errors, matching content hashes, and working click-through from the home page.
- 2026-12-23 - **Contact emails**: Added role-based Zoho aliases to the public footers — `contact@neatsprint.com` on the website (home and roadmap) and `hello@neatsprint.com` on the blog — with no separate contact page. Updated the first blog post draft closing line to use `hello@neatsprint.com`, removed references to ERP from the next-product teaser (keeping the preferred “self-implementing” wording), and redeployed/verified both sites. Website `ae9b3d2`; blog footer `ddab749` and draft `518d051`.
- 2026-12-23 - **Blog hosted**: Created private `neatsprint/neatsprint-blogs` repository (`2b59db9`) and added it as an `update = none` submodule at `services/neatsprint-blogs`. Built the static blog for `blog.neatsprint.com` (blog home, custom 404, self-hosted Inter font and brand assets, article/prose styles for future posts, no external requests or analytics, deploy script and hosting README). First post placeholder covers "AI-powered software product design and development" (making NeatSprint public via the website and GitHub), with the planned "Building NeatSprint" series and a "Beyond NeatSprint" section for future open-source work. Hosted on private S3 bucket `blog.neatsprint.com` (`ap-south-1`, Block Public Access on, SSE-S3, OAC-only access) behind CloudFront distribution `E1K9MCU0WY3GRN` (`d10q17nufzifcw.cloudfront.net`) with OAC `E3TIGHE9CDHS2I`, the existing ACM wildcard certificate and response-headers policy, Route53 A/AAAA alias, HTTPS redirect, TLS 1.2_2021 and custom 404; verified live with no console/CSP errors and direct S3 access returns 403. Website footer now links to the live blog; fixed mobile menu overflow width on the website and blog and redeployed the website. Updated `AGENTS.md`, `README.md`, `docs/README.md` and `docs/CONTRIBUTING.md` for the new private submodule.
- 2026-12-23 - **Website hosted**: Deployed the approved static site from private `neatsprint-website` (`61eba1b`) to private S3 bucket `tasks.neatsprint.com` (`ap-south-1`, Block Public Access on, SSE-S3, OAC-only access) behind a new CloudFront distribution `E3C9W44NX38D0N` (`dfwt22sar3zs6.cloudfront.net`) with the existing ACM certificate, aliases `neatsprint.com` / `www.neatsprint.com` / `tasks.neatsprint.com`, Route53 A/AAAA aliases (MX/TXT untouched), HTTPS redirect, TLS 1.2_2021, custom 404 page and security headers (HSTS, CSP, nosniff, frame deny, referrer policy). Verified all three hostnames return 200 with no console/CSP errors, custom 404 works, direct S3 access is 403, and existing `mycar.neatsprint.com` distribution is untouched. Website README records resources and redeploy commands.
- 2026-12-23 - **Website built for owner review (not hosted)**: Private `neatsprint/neatsprint-website` now contains the static landing page (`index.html`), full roadmap page (`roadmap.html`), `404.html`, styles, small mobile-nav JS, self-hosted Inter font and brand mark/favicons derived from the approved logo. Matches the banner palette (`#0f172a`, indigo/cyan accents), approved roadmap copy and no-pricing rule; uses no cookies, analytics, third-party embeds or external requests. Website repo `754f8c0`; AWS/S3/CloudFront/Route53 untouched pending review.
- 2026-12-22 - **Public/private documentation split**: Created private `neatsprint/neatsprint-docs` (design docs, plans, ADRs, reviews and `agent/conversation.md`) and private `neatsprint/neatsprint-website` (website source; approved `ROADMAP.md` moved there) repositories and added them as `update = none` submodules at `services/neatsprint-docs` and `services/neatsprint-website` (public clones skip them; contributors opt in). Kept public user/operator docs in `docs/` (`README.md`, `SETUP_GUIDE.md`, `RUNBOOKS.md`, `API_REFERENCE.md`/OpenAPI assets, `CHAT_GUIDE.md`, `INTEGRATIONS_GUIDE.md`, `DESKTOP_AGENT_SETUP.md`, `CONTRIBUTING.md`, `CHANGELOG.md`, `RELEASE_NOTES.md`, `SBOM*.md` + `sbom/`). Updated `README.md`, `AGENTS.md`, `agent/CONTEXT.md`, `docs/CONTRIBUTING.md`, `docs/RUNBOOKS.md`, `docs/SETUP_GUIDE.md`, `legal/dpa.md`, scripts, templates and gitleaks paths; contributors get access to project scope and design documents.
- 2026-12-22 - **Public product roadmap draft**: Added `docs/ROADMAP.md` with the customer-facing roadmap for the S3 website (available now, Dec 2026-Jan 2027 launch, Q1-Q3 2027 milestones, later/exploring). Draft for owner review; no pricing or hosted-plan details included.
- 2026-12-22 - **Ephemeral EC2 test-host scripts**: Added `scripts/aws/up.ps1`, `down.ps1`, `up.sh`, `down.sh` and shared `remote-setup.sh`. `up` reuses or starts an existing `neatsprint-test` instance (or creates a `t4g.small` Ubuntu 24.04 ARM64 host with 30 GB gp3, key pair and IP-restricted SSH security group) and provisions the stack over SSH (swap, Docker, JWT keys, fresh `.env`, sequential bootstrap); `down` terminates the instance, waits, verifies attached EBS volumes are deleted and optionally deletes the security group and key pair. Documented in `docs/DEVOPS.md` and `EC2 Deployment Instructions.md`; shell scripts marked executable in git (`da0370f`).
- 2026-12-21 - **Dependabot security follow-up**: Upgraded `pytest` from 8.4.2 to 9.2.0 (`pytest>=9.0.3,<10.0`) in all ten Python repositories (AI `a007a19`, Chat `fb78f1f`, Core `8b5a989`, IAM `0b1cd3c`, Lib `e490462`, Monitoring `1677f19`, Reports `bae8cd9`, Task `dea8bff`, Team `dfcb2b8`, Worklog `e038d3c`) clearing the medium tmpdir-handling advisory; refreshed the desktop lockfile (`npm audit fix --package-lock-only`, minimatch 11.0.9 → 11.0.20, Desktop `1f23b57`); and overrode `@expo/fingerprint`'s minimatch to `^11.0.12` in mobile alongside the `expo` 58.1.4 lock refresh (Mobile `01affc4`, `npm audit` 0 vulnerabilities). Contracts `2a32158` overrides `@rollup/plugin-commonjs` to 29.1.2 for the Spectral ruleset bundler, removing vulnerable `glob` 7.2.3 (`npm audit` 0, OpenAPI lint passes). Web Dependabot npm grouping now limits the group to semver-minor/patch updates so major upgrades arrive individually (Web `4e979bd`); the closed grouped-major PR and stale Vitest/cryptography PRs were superseded or intentionally deferred.
- 2026-12-20 - **Observability Compose profile (`IMP-OPS-05`)**: Added `loki`, `promtail` (Docker-socket log discovery) and `otel-collector` (OTLP 4317/4318, batch, debug traces/metrics, OTLP logs to Loki) to the `observability` profile with configs under `infra/observability/`, a provisioned Grafana Loki datasource, optional ports in `.env.example` and updated DevOps docs; `docker compose --profile observability config` passes.
- 2026-12-20 - **API contract gaps closed**: Task `08a2bdb` adds `GET /tasks/sync?since=` returning accessible projects, sprints, active items and `deleted_item_ids` after an optional UTC cursor; Reports `83fc4e0` adds owner/tenant-scoped `GET /reports/exports/{id}`. `API_SPEC.md` and `PRE_PHASE2_CLOSEOUT.md` updated; tests pass.
- 2026-12-20 - **E2E browser journeys, audit-log immutability and Lighthouse LCP checks (`IMP-TST-03/04`)**: Added Playwright journeys for team member add/remove, manual timesheet add/delete, pending screenshot deletion inside the privacy window (API fixture) and report hub/time/monitoring viewing (Web `50ac758`); added `scripts/security/verify_audit_immutability.sh` (asserts `trg_audit_no_update` rejects UPDATE/DELETE and removes the probe via the purge bypass) and `lighthouserc.json` asserting desktop LCP <= 2500 ms on `/login`; `.github/workflows/e2e.yml` runs the audit check after seeding and `@lhci/cli autorun` after Playwright.
- 2026-12-20 - **Supply-chain SBOM tooling and base-image pinning (`IMP-SBM-01..03`)**: All 10 service Dockerfiles pin the current multi-arch `python:3.12-slim`/`node:22-alpine` digests and track monthly Dependabot docker updates (AI `5442f80`, Chat `4a92ee9`, Core `7b10cee`, IAM `6356194`, Monitoring `4a6f857`, Reports `6d05c8c`, Task `9163c2c`, Team `f0b82cb`, Worklog `8377e93`, Web `c5e6d35`). Added `scripts/security/export_sboms.py` (generated CycloneDX SBOMs for all 10 local images, refreshed `docs/sbom/core.cdx.json` and `web.cdx.json`) and `scripts/security/review_unfixed_advisories.py` with the current review in `docs/SBOM_UNFIXED.md` (71 HIGH/0 CRITICAL unfixed rows per Debian 13.8 Python image, 0 on web).
- 2026-12-20 - **BFF CSRF origin validation and `__Host-` session cookies (`IMP-SEC-04`)**: Middleware now rejects state-changing `/api/session/**` requests whose `Origin` (or `Referer`) is missing, opaque or cross-site with `403 csrf_failed`, honouring `x-forwarded-host`/`x-forwarded-proto` behind TLS proxies. Session cookies use `__Host-ns_access`/`__Host-ns_refresh` when served over HTTPS in production, keep the plain names on local HTTP, and server code reads/clears both forms; password, MFA and Google login routes share the cookie helper. Web `9b5c822`; tests added.
- 2026-12-20 - **Trust-model copy and best-effort desktop integrity check (`IMP-AGT-07`, D-9)**: Desktop builds generate a SHA-256 resource manifest (`src-tauri/resources/monitoring-notice.txt`), optionally sign it with `INTEGRITY_SIGNING_KEY`, verify it at startup and every five minutes in an in-process watchdog, and expose `integrity_status` to signed-in diagnostics; unsigned development builds report `UNSIGNED_DEV` and a local administrator can bypass both (documented as tamper-evident, not tamper-proof). `SECURITY.md`, release pipeline/desktop docs, legal drafts and web Terms/Privacy/Transparency copy now use the tamper-evident trust wording and state production code signing is deferred (ADR-051); `TEST_PLAN.md` adds `TC-AGT-009` (deferred) and `TC-AGT-010` (code/docs/tests done; external legal review pending). Desktop `c8366b7`, Web `d4d9e09`.
- 2026-12-20 - **Managed-device trust tier (`IMP-AGT-06`, ADR-049/ADR-050)**: Tenants can enable `require_managed_devices` (off by default) in Core settings; when on, non-managed devices are rejected with `403 managed_device_required` on Monitoring capture leases, session starts and heartbeats and Worklog timer starts/offline sync. Admins approve or revoke a registered device key as `MANAGED` from `/admin/devices` via `POST /monitor/admin/devices/{id}/trust` (audited `device.trust_approved`/`device.trust_revoked` and `device.trust_changed` event). The internal device lookup exposes `trust_level`; the desktop rolls back a local timer start on `managed_device_required`; `ATTESTED` is reserved as a future hook and is not issued in Phase 1. Core migration `coretrust0001`; Core `6e8c616`, Monitoring `49e1dbb`, Worklog `c9da564`, Contracts `a928558`, Desktop `d22c7e1`, Web `6291e4d`; Contracts document the setting, endpoint and event. `TC-AGT-008`.
- 2026-12-17 - **Agent version policy and admin device visibility (`IMP-AGT-04`, ADR-049)**: Tenants can set a nullable `min_agent_version` (off by default) and `enforce_agent_version` (log-only by default) in admin settings; Core adds a deployment `PLATFORM_MIN_AGENT_VERSION` floor that is always enforced and a policy decision endpoint (`NOT_CONFIGURED`/`COMPLIANT`/`LOG_ONLY`/`UPGRADE_REQUIRED`). Monitoring (capture lease, session start, heartbeat) and Worklog (`/work/start`, `/work/sync`) evaluate the policy for device-backed requests: enforced below-minimum agents receive `426 agent_upgrade_required`, while log-only allows the request with `X-Agent-Policy: LOG_ONLY`. Notable decisions write `agent.policy_logged`/`agent.policy_blocked`/`agent.policy_compliant` outbox events and IAM audit entries. Monitoring devices store self-reported version, last heartbeat, policy state and `STANDARD`/`MANAGED` trust tier (`monagt0003`); desktop reports its version on registration, timer start, monitoring start/heartbeat and sync. New `GET /monitor/admin/devices` and `/admin/devices` page show policy rollout mode, version, last heartbeat, policy state, trust tier and recent capture gaps/deletions. Core `caf539f`, IAM `2c44942`, Monitoring `40cf7cf`, Worklog `d406fa1`, Desktop `9b53429`, Web `a20bb68`, Contracts `c9376f5`; migrations `coreagt0001`, `monagt0003`; live `acme-labs` matrix passed.
- 2026-12-17 - **Time verification states (`IMP-AGT-03`, ADR-049)**: Time entries now carry `verification_state` (`VERIFIED`/`UNVERIFIED`) and `verification_reasons`. Server-backed timer stops are `VERIFIED` only with a heartbeat marker and clock skew within 5 s; manual entries are `MANUAL`, offline synced entries `OFFLINE_NO_LEASE` (or `MANUAL`/`IMPORT`), excessive skew `CLOCK_SKEW`, missing heartbeat `NO_HEARTBEAT`, and time edits to verified entries `EDITED`. Migration backfills existing entries and report facts as `UNVERIFIED`/`LEGACY` without changing tracked or effective totals. Entry APIs, timesheet, `time_entry.*` events, `/reports/time` (`verified_seconds`/`unverified_seconds` per row and totals), both CSV exports, the web timesheet badges and time report columns expose the state. Live `acme-labs` check covered manual, timer, skew, offline and legacy rows plus report/CSV output. Worklog `3e752ee`, reports `4909dfb`, web `0323526`, contracts `60384ec`.
- 2026-12-17 - **Audited capture deletion intents, tombstones and gap reconciliation (`IMP-AGT-02`, ADR-049)**: Deleting a leased pending capture locally now queues a signed `DELETE_CAPTURE` intent in the desktop SQLCipher v6 queue; `POST /monitor/capture-deletions` records a tombstone even when no blob was uploaded, destroys the blob/audit inside the privacy window when present, and is idempotent per slot. Web deletions of leased captures write a `WEB` tombstone too. A background worker reconciles closed/expired leases against heartbeat-covered awake intervals, records `capture_gaps` (`MISSING_CAPTURE`) for slots with neither a receipt nor a deletion intent, emits `capture.gaps_recorded`, and increments Prometheus counters `neatsprint_capture_gaps_total` / `neatsprint_capture_deletions_total`; `CaptureGapSpike` and `CaptureDeletionSpike` alerts fire above 10/hour. `GET /monitor/capture-gaps` gives managers a scoped list, and `/monitor/transparency` plus `/me/transparency` expose the employee's own gaps and deletion intents. Live `acme-labs` check: pre-upload intent tombstone + retry, heartbeat-covered slot gap, tombstoned slot not a gap. Monitoring `452ee85`, desktop `0224304`, contracts `373f66e`, web `ea77042`.
- 2026-12-17 - **Capture leases and signed capture receipts (`IMP-AGT-01`, ADR-049)**: Monitoring
  now issues 24 h capture leases with deterministic seed-derived slot schedules
  (`POST /monitor/devices/{id}/capture-leases`, renewed online near expiry) and stores signed
  capture receipts with a per-lease hash chain. Capture uploads can include `lease_id`,
  `slot_index`, `client_capture_id`, `ciphertext_sha256`, `prev_hash` and `receipt_signature`;
  Monitoring rejects unknown/expired/mistimed slots, bad signatures/content hashes, duplicates
  and out-of-order receipts with stable error codes, while legacy uploads stay accepted and are
  marked `LEGACY_UNVERIFIED`. Expected slots are computed only inside heartbeat-covered awake
  intervals, so sleep/power-off/lock/untracked periods create no expectations; the desktop
  advances its slot cursor past paused/sleeping slots and signs receipts with the device key.
  The desktop store migrates to schema v5 with lease metadata on queued captures. Monitoring
  `d337fa0`, desktop `22c25f1`, contracts `90796b9`; unit/DB tests pass in CI and a live
  `acme-labs` check verified a signed upload as `VERIFIED`, idempotent retry (200) and duplicate
  slot rejection (`409 capture_receipt_duplicate`).
- 2026-12-15 - **Profile pictures on the web**: `/me` now has a Profile picture section. Users can
  upload a saved PNG/JPEG/WebP (up to 5 MB) or, when the browser exposes a camera, take a photo in a
  live-preview dialog. Images are centre-cropped and downscaled to 512 px, uploaded through the
  existing IAM presign → bucket PUT → confirm flow, and served at `GET /api/session/me/avatar`; the
  newly added `GET /api/session/me/avatar/presign|confirm` BFF routes proxy the upload. The stored
  picture replaces initials in the profile card and the topbar avatar menu, with an initials
  fallback if the image fails to load. `GET /auth/me` now exposes `avatar_url`. The web CSP
  `connect-src` now permits the local object-storage origins for presigned uploads, and
  `Permissions-Policy` is `camera=(self)` (microphone and geolocation stay disabled).
- 2026-12-15 - **Edit your name and change your password from the web app**: `/me` now has a Name
  form (first name and last name) that calls `PATCH /api/v1/auth/me`; the canonical `users.full_name`
  stays the source of truth and `first_name`/`last_name` are derived from it, so every service sees
  the new name without a schema change. `/me/security` gains a Password card calling
  `POST /api/v1/auth/me/password`: it verifies the current password, enforces the password policy,
  rejects reuse, audits `auth.password_changed` and signs out other sessions while keeping the
  current one. Google-only accounts see a note instead of the form. The header/avatar menu updates
  immediately after a name save. `GET /auth/me` adds `first_name`, `last_name` and `has_password`;
  the IAM OpenAPI contract is regenerated. ADR-048 records the decisions.
- 2026-12-15 - **Nightly tenant and platform backups (`IMP-BKP-01`)**: `scripts/backup_all.py` backs
  up every ACTIVE/SUSPENDED tenant through Core (concurrency 2, one retry), keeps the newest encrypted
  `NSBK` archive per tenant and expires older copies after 14 days (`BACKUP_RETENTION_DAYS`), locally
  and in S3. `scripts/backup_platform.py` writes `pg_dump -Fc` copies of the nine logical databases
  with the same retention and optional dated S3 upload. `infra/backup/*.timer` runs both at 18:30 UTC
  and the restore drill weekly; Kubernetes uses the same commands in a CronJob. Core exposes
  `neatsprint_tenant_backup_*` metrics and `alerts.yml` warns on a failed or stale backup. Tenants
  can be listed/pruned/deleted with `tenant.py backups|prune|delete-backup`.
- 2026-12-15 - **Scripted tenant lifecycle verification (`IMP-BKP-02`)**: `scripts/lifecycle_verify.py`
  provisions a disposable `verify-*` tenant with an owner, populates team, project/team link,
  backlog item, comment, sprint, chat channel/message, manual time entry, monitoring device and an
  AI document through the public API, takes an encrypted backup, proves the suspended tenant cannot
  sign in or refresh, purges everything, restores the archive, and then checks manifest row counts,
  restored content, owner credentials/permissions and every cross-service reference. It waits for
  async projections to settle before snapshot/purge so a late event cannot re-create derived rows,
  then removes the tenant and archive. `.github/workflows/lifecycle-verify.yml` runs it nightly, on
  demand and on pushes touching lifecycle code; `make verify-tenant` runs it locally. The first
  runs passed 162/162 checks, including an avatar blob. Fresh Linux checkouts prepare `backups/` (mode 777) in the
  workflow and in both bootstrap scripts so the non-root Core container can write archives.

### Changed

- 2026-12-31 - **Owner-only operational utilities moved to the private `neatsprint-utilities` repository**: Removed `scripts/agent/` (isolated `aiagent` account, agent shell, scoped `neatsprint-deploy` AWS identity, cleanup/restore helpers and runbooks), `scripts/aws/` (EC2 dev-host create/configure/teardown scripts) and `EC2 Deployment Instructions.md` from the public platform repository; they now live in the private `neatsprint/neatsprint-utilities` repository. The public `scripts/` directory keeps the general bootstrap, seed, backup, security, load, smoke and CI scripts. Updated `AGENTS.md`, `README.md` and `docs/README.md` to point owners to the private utilities repository; no change for public contributors or runtime behaviour.
- 2026-12-29 - **Local owner workspace configured on `D:\my\dev`**: owner workspace and scripts now live at `D:\my\dev\neatsprint-platform` and `D:\my\dev\ns`, with `D:\my\dev` explicitly ACL-restricted to owner/Administrators/SYSTEM and inherited Deny FullControl for `aiagent` (matching `C:\agent\neatsprint-platform` agent workspace, which stays on C:). Cleanup/restore scripts (`Remove-NeatSprintDev.ps1`, `Restore-NeatSprintDev.ps1`), `New-AgentAccount.ps1` default deny paths (`D:\my\dev` + legacy `C:\my\dev` + profile), runbooks and EC2 README now default to `D:\my\dev`. The D: copy was verified with matching git status, submodules and secrets, fresh `uv sync` for 10 Python services, `npm ci` for 4 Node workspaces and `.opencode`, web typecheck/build plus 156 unit tests, `neatsprint-lib` pytest, script parse/dry-runs, and a healthy Docker Compose stack from D:. Build outputs (`src-tauri/target`, `.venv`, `node_modules`, `.next`, caches) were rebuilt on D: rather than copied. Docker Desktop's WSL2 backend only mounts the portable D: drive after Docker Desktop starts with the drive connected (`docker desktop restart` was needed once); the old `C:\my\dev` copy remains until the owner confirms removal.
- 2026-12-29 - **EC2 host prefers Spot with On-Demand fallback**: `Create-NeatSprintEc2.ps1` now requests a one-time Spot instance first (`MarketType=spot`, `SpotInstanceType=one-time`, `InstanceInterruptionBehavior=terminate`); if Spot capacity is unavailable or the instance does not reach `running` within `-SpotWaitSeconds` (default 60), it terminates any pending Spot instance and launches On-Demand instead. `-OnDemand` skips Spot. Prints `Market` (`spot`/`on-demand`); README notes Spot interruption/termination behavior. Verified parse and `-Help` under Windows PowerShell 5.1/7; no EC2 launch was performed locally.
- 2026-12-19 - **Security tab password change is opt-in**: `/me/security` now shows a
  **Change password** option on the Password card instead of displaying the password fields
  immediately. Choosing it reveals Current password, New password, Confirm new password,
  Update password and Cancel; Cancel hides and clears the fields, and a successful update closes
  the form and clears them. Google-only accounts keep the existing note with no change option.
  Web `78922f5`.
- 2026-12-16 - **Timesheet "Log time" defaults to today**: a new manual time entry now opens with
  the current local date in the Date field instead of the start of the week being viewed; editing
  an existing entry still shows that entry's date.
- 2026-12-15 - **Cleaner page headers and sidebar privacy tooltip**: Reports, Users, Roles &
  permissions, Tenant settings, Audit log and Profile no longer show the eyebrow lines ("Insights",
  "Administration", "Admin / Audit", "Account"); the page title now starts at the top left. The
  sidebar privacy card reads "Your privacy" with a chevron control, and clicking it shows the
  screenshot sentence in a tooltip pop-up.
- 2026-12-15 - **Web polish batch**: the idle-note field on the timesheet no longer disables
  itself while the debounced save is in flight, so focus stays put while typing; the Timesheet CSV
  now exports human-readable dates/times in the viewer's timezone and project, item and sprint
  **names** instead of UUIDs; and the breadcrumb/eyebrow lines ("Work", "Account", "Team",
  "Dashboard / My work", "Reports / Monitoring", "Team / Monitoring") are removed from Projects,
  Timesheet, My screenshots, Transparency log, Privacy & data, Security, Teams and Team monitoring
  so each page title starts at the top left.
- 2026-12-14 - **The time report counts only approved idle time**, matching the timesheet and
  ADR-025. Worklog now sends `effective_seconds` with `time_entry.recorded`/`updated` and re-emits
  the entry whenever a supervisor approves, rejects or resets an idle segment; Reports projects it
  into `report_time_facts.effective_seconds` and `/reports/time` sums it, returning
  `tracked_seconds` beside it. The report header reads "X effective of Y tracked", the table gains a
  Tracked column, and CSV/PDF exports use effective minutes. Existing facts keep their tracked
  duration until re-projected.
- 2026-12-13 - **Desktop agent starts signed out on every launch** (owner decision): startup
  discards the stored refresh token, so the timer, capture and background sync stay locked until
  the person signs in again. The device key pair, registration and queued worklogs survive, so no
  new device approval is needed; launching the app while it is already running (or installing an
  update) is the only way the restart rule differs — a second launch keeps the running session, an
  update restart asks for a sign-in. Start/Resume are disabled while signed out.
- 2026-12-13 - **Web UI polish (owner review)**: the account avatar is now the same 32 px height as
  the Neat AI pill, and its menu gains **Profile** — a new `/me` page with name, email, roles and
  account status; the sidebar brand is a two-line lockup whose `AI-POWERED ENTERPRISE AGILE`
  tagline is width-matched to the wordmark; the dashboard header is just "Welcome, <first name>";
  the New project drawer adds start/end dates and team linking; the New item drawer adds assignee
  and sprint; Planning and Settings place the project tabs flush right like Board and Backlog.

### Fixed

- 2026-12-29 - **EC2 create script JSON argument quoting on Windows PowerShell 5.1**: `Create-NeatSprintEc2.ps1` and `Configure-NeatSprintEc2.ps1` now backslash-escape embedded double quotes in JSON arguments (`--block-device-mappings` and IPv6 `--ip-permissions`) only on Windows PowerShell Desktop; PowerShell 7 passes raw JSON. Fixes `ParamValidation: Error parsing parameter '--block-device-mappings': Invalid JSON` when creating the instance from `powershell.exe` 5.1. Verified valid JSON reaches the native command under both PS 5.1 and PS 7; the failed attempt stopped before launching an instance.
- 2026-12-28 - **Scoped AWS verification hint and error text**: `New-AgentAwsDeployIdentity.ps1` now prints bucket-specific `aws s3 ls s3://...` commands (plain `aws s3 ls` is denied because the scoped policy does not grant `ListAllMyBuckets`), and filters the PowerShell `System.Management.Automation.RemoteException` noise line from captured AWS CLI errors. README notes the intentional ListBuckets denial.
- 2026-12-28 - **New-AgentAwsDeployIdentity.ps1 scoped credential verification**: Verification of the new access key now retries `sts get-caller-identity` up to 8 times with 2-second delays (newly created IAM access keys can take a few seconds to become active), captures and prints the real AWS error instead of an empty message, verifies an existing profile before skipping, and restores/removes the credentials file if verification fails. Confirmed the previous failed run left IAM user `neatsprint-deploy` with 0 keys and a stale profile; rerunning the script repairs it.
- 2026-12-28 - **New-AgentAwsDeployIdentity.ps1 AWS CLI stderr handling**: `Invoke-Aws` now temporarily sets `ErrorActionPreference` to `Continue` around the AWS CLI call, so expected stderr (such as `NoSuchEntity` when IAM user `neatsprint-deploy` does not exist yet) is captured and formatted instead of aborting with a bare `NativeCommandError`. The error message now includes the AWS text and the not-found check works; verified with a Windows PowerShell 5.1 stderr/exit-code test and confirmed `aws iam get-user` returns `NoSuchEntity` on the owner profile.
- 2026-12-28 - **New-AgentAwsDeployIdentity.ps1 PolicyFile binding error**: Resolved `Join-Path : Cannot bind argument to parameter 'Path' because it is an empty string` by computing the default `aws-deploy-policy.json` path after the `param` block when `$PSScriptRoot` is empty (Windows PowerShell 5.1 evaluated it to empty in the default). An explicit `-PolicyFile` still overrides. Verified the script now reaches the elevation check without binding errors.
- 2026-12-28 - **Agent OpenCode service port conflict**: The copied OpenCode Desktop app in the `aiagent` account failed to start its local server because the owner's running OpenCode service already listens on `127.0.0.1:28894`. `agent-shell.ps1` now sets the agent profile's managed-service port to `28895` (via the bundled `opencode-cli.exe service set port 28895`) and README adds the manual command; the owner's service on `28894` is unchanged.
- 2026-12-28 - **Git dubious ownership in the isolated agent workspace**: `New-AgentAccount.ps1` now sets the owner of `C:\agent\neatsprint-platform` to the agent account (`aiagent`) after creating it, so git accepts the cloned repository; `agent-shell.ps1` adds a `safe.directory` fallback when the owner still differs and prints a notice. Existing setups can fix the agent shell without elevation with `git config --global --add safe.directory C:/agent/neatsprint-platform`.
- 2026-12-28 - **Agent account description length and neutral metadata**: Shortened the local user `Description` in `scripts/agent/New-AgentAccount.ps1` to "Isolated AI agent account" (25 characters, under Windows' 48-character limit) and set `FullName` to "AI Agent". Removed "NeatSprint" from generic account setup/shell text and the suggested git author name so the account metadata stays neutral on an office machine; project-specific names (repo, workspace path, AWS resources) remain unchanged.
- 2026-12-22 - **EC2 remote setup failed on dirty test checkout**: `scripts/aws/remote-setup.sh` now resets/cleans the disposable EC2 repo before fetching and uses forced checkout/submodule update, so local mode changes (such as a manual `chmod +x scripts/*.sh`) no longer abort with "local changes would be overwritten". Ignored files (`.env`, `infra/keys`, `backups`) are preserved.
- 2026-12-19 - **Monitoring timestamps rendered in UTC instead of the tenant timezone**: Server-rendered Next.js pages called `toLocaleString()` in the container's UTC timezone, so `Asia/Colombo` captures showed 5.5 hours early. The web now resolves the tenant timezone from Core settings (UTC fallback) and formats Transparency, Team monitoring, admin audit, devices and users timestamps with the 24-hour `19 Dec 2026 · 20:02` format, labels the zone, and computes default date-range days in that zone. Monitoring resolves the tenant timezone from Core display-settings (cached, UTC fallback) and converts `from`/`to` calendar days to UTC query bounds for screenshots, sessions, gaps and transparency. Monitoring `9f594c9`, Web `d24c185`; `TC-MON-018`; live `acme-labs` check showed the `05:03` UTC capture as `10:33` Asia/Colombo.
- 2026-12-19 - **Team leads could see the tenant owner's screenshots in Monitoring**: Team scope returned every member of the caller's teams, including tenant `OWNER` accounts such as Ben in the `AI Inv Team` led by Laksiri. Team scope now resolves IAM role codes through `POST /internal/users/lookup` and strips tenant `OWNER` accounts from another user's scope (fail closed with `503` if the role lookup fails). Laksiri now sees only his own and Suran's captures; Ben still sees the whole tenant (`view_all`) and Suran still has no Monitoring access. IAM `62f2c5f`, Team `15d9dde`; `TC-MON-017`; live `neatsprint` scope check passed.
- 2026-12-18 - **Desktop About tab exposed support tools while signed out**: The Diagnostics card (text, Test request, Copy), Crash reporting card (opt-in, Save DSN, Send test report) and Local database card are now hidden while signed out with a "Sign in to view diagnostics, manage crash reporting and see local database details" note. Backend commands return empty/hidden diagnostics, telemetry, store status and transparency path while signed out, and diagnostics, crash opt-in, DSN save, test report, transparency tail and timer state in agent status require sign-in. Device-level version, update checks and privacy copy remain visible. Desktop `3053013`.
- 2026-12-18 - **Desktop sprint policy gate, signed-out tab privacy and account isolation**: When the tenant disallows time without a sprint (`allow_time_without_sprint=false`, such as the `neatsprint` tenant), the desktop agent now fetches that time policy into the Timer snapshot, disables Start/Resume without a task in a sprint, shows "Choose a task in a sprint to log time…", and refuses the start in the backend as well. Track, Capture and Sync are disabled in the tab bar and their sections are hidden while signed out; sensitive IPC commands (`sync_now`, capture list/preview/delete/cleanup/toggle, timer changes, task refresh, policy sync, transparency tail) return empty/hidden data or "Sign in to use this feature." while signed out. The local queue/captures are scoped to the last account: the same account keeps its hidden queue across sign-out/restart, while a different account signing in wipes the previous account's queued worklogs, captures, cached tasks and transparency log. A signed-in **Discard queued** action on Sync clears unsyncable worklogs after confirmation. Desktop `852efb4`.
- 2026-12-18 - **Desktop timer starts rejected by Worklog left unsyncable worklogs and orphan screenshots**: Starting a timer with no task while the tenant requires a sprint failed `/work/start` with `422 sprint_required`, but the agent kept the local timer running and still captured against an old capture lease with no monitoring session. The queued worklog then failed every `/work/sync` with `sprint_required`, and the screenshots had no monitoring session id so `upload_pending` skipped them forever. The agent now rolls back a just-started timer on terminal `/work/start` rejections (`sprint_required`, `agent_upgrade_required`, invalid item/sprint, permission/device errors, timer-already-running), shows the actionable reason, and does not queue worklogs or captures; scheduled and manual captures now require a live monitoring session, and upload rows without a session are backed off instead of retried forever. Desktop `e9b3903`.
- 2026-12-18 - **Desktop password sign-in with TOTP MFA**: The agent now treats an IAM `/auth/login` response carrying `mfa_required` + `mfa_token` as a second-factor challenge instead of failing with `unexpected response: missing field access_token`. The Account tab swaps to "Confirm it's you", accepts a 6-digit authenticator code or a recovery code, posts it to `/auth/login/mfa`, and then runs the same device registration/session binding as the password and browser flows. The password is cleared from the form when the challenge starts and the challenge token stays in memory; wrong codes show the server error and an expired challenge returns to sign-in. `ApiClient::login` returns a typed `LoginOutcome` with parser regression tests and `device_probe` supports MFA through `NEATSPRINT_MFA_CODE`/`NEATSPRINT_RECOVERY_CODE`; docs and `TC-DSK-030` updated. Desktop `3d8a4bd`.
- 2026-12-16 - **Desktop agent could show a blank window after restoring from the tray**: hiding the
  Windows window did not update WebView2's visibility state, and the hidden window could restore
  with a stale/blank surface while idle. Hide-to-tray now also tells the WebView2 controller
  `SetIsVisible(false)` and restores it with `SetIsVisible(true)` plus
  `NotifyParentWindowPositionChanged`; on Windows the window is minimized off the taskbar instead
  of hidden so `unminimize` reliably restores it. The in-app **Hide to tray** button and
  close-to-tray share the same Rust command/path.
- 2026-12-15 - **Neat AI could not see active sprints by project name**: sprint documents were
  indexed as `KEY · Sprint` without the project name, so a question such as "the active sprint in
  NeatSprint" ranked the project document first and the sprint below the top 5 sources the
  assistant sends. Sprint documents now include `Project: KEY · Name` (and the title), Task gained
  `POST /internal/ai/reindex?tenant_id=` to re-push projects and sprints, and existing tenants were
  reindexed. Verified on the `acme-labs` tenant: search ranked `Sprint 1 (AUTH · Authentication)`
  first and the answer named it with citations.
- 2026-12-15 - **Tenant purge left object-storage blobs behind**: avatars, task attachments, generated
  exports and screenshot pixels are stored outside the service databases, and purge only deleted
  rows. Core now deletes the whole `tenant/{id}/` prefix after the service purges, so a removed
  tenant leaves no files. The same pass added object blobs to `NSBK` archives (screenshots excluded)
  and a blob index with per-object SHA-256 checks to restore.
- 2026-12-15 - **Suspension did not revoke sessions**: Core called IAM's tenant session-revoke route
  with `X-Service-Token`, but the route only accepted `X-Bootstrap-Token`; IAM answered `403` and
  Core ignored the response, so a suspended tenant could keep rotating refresh tokens. The route now
  uses a service guard, Core revokes **before** it marks the tenant suspended, and it fails closed
  with `502 session_revocation_failed` instead of reporting a suspension it did not complete.
  `scripts/lifecycle_verify.py` covers the suspended sign-in and refresh checks.
- 2026-12-15 - **Restore operation reported core rows per table**: Core's restore detail mixed
  `tenant_settings`/`tenant_applications` keys into the per-service counts, so a backup's `core: 4`
  never compared cleanly with its restore. Restore now reports one `core` total like every other
  service.
- 2026-12-14 - **Time report showed tracked time for entries recorded before the effective-time
  projection**: the event carried no `effective_seconds`, so the fact kept its duration and reviews
  made before the re-emit never corrected it. Worklog migration `wrkeff0001` enqueues one
  `time_entry.updated` for every affected live entry (and legacy totals-only entries deduct their
  pending idle), so existing tenants are corrected on deploy. The verified case: 33m16s tracked with
  22m46s rejected idle now reports 10m30s effective. Reviewing an idle segment on a deleted entry
  returns `404` rather than re-emitting an event that would resurrect the report row.
- 2026-12-13 - **Random sign-outs in the web app**: the session middleware only ran on `/admin/*`
  and `/device`, so on every other screen the 15-minute access cookie expired with no silent
  refresh and the next navigation sent the user to sign-in. The matcher now covers every route
  (public pages excluded), so the BFF refreshes before rendering or before a `/api/session/*` call.
  Because refresh tokens are single-use, concurrent refreshes are shared within the process and the
  rotated pair is reused for 30 seconds; a transient IAM failure no longer deletes the cookies.
- 2026-12-13 - **Project creation from the web UI** (`neatsprint-web`): the Neat AI drawer change
  replaced the `POST` handler on `/api/session/projects` with a `GET`, so the New project drawer
  returned 405 and showed "The project could not be created." The route serves both verbs again,
  with a route unit test and an e2e create that submits instead of cancelling.

### Docs

- 2026-12-17 - **Clarified sleep/power-off handling in the proposed agent integrity plan**:
  expected capture slots exist only inside awake, actively tracked intervals covered by a live
  heartbeat or valid offline lease. Power-off, sleep, hibernation, lock, paused and untracked
  periods produce no expected slots and are ignored (not marked untrusted); the timer reconciles
  to paused at the last heartbeat. Claimed active time without lease/heartbeat coverage is
  `UNVERIFIED`, not trusted. Updated `AGENT_INTEGRITY_PLAN.md` (D-2, §4.1, `TC-AGT-001/005/011`),
  ADR-049 and `DEVELOPMENT_PLAN.md` §8.2 (`IMP-AGT-01`).
- 2026-12-17 - **Proposed desktop agent tamper-evidence design (ADR-049)**: `docs/AGENT_INTEGRITY_PLAN.md`
  sets out the threat model, decisions D-1..D-10, target architecture and `IMP-AGT-01..07` backlog
  for a tamper-evident, server-authoritative agent (server-issued capture leases and signed
  receipts, audited deletion intents and gap detection, `VERIFIED`/`UNVERIFIED` time states,
  agent version policy, managed-device tier and production release integrity). No code is
  implemented yet; awaiting Laksiri's review of §8. `DEVELOPMENT_PLAN.md` §8.2 lists the
  unchecked tasks and `SECURITY.md` now states the real trust model and flags the unimplemented
  watchdog/startup-integrity claim for `IMP-AGT-07`.
- 2026-12-09 - **Unreleased**: mobile Google sign-in scheduled as `P2-T24` (ADR-038), after
  `P2-T13` release signing and before `P2-T20` store submission. No code change: the task reuses the
  existing `POST /auth/social/google`, and its blocking dependency is owner-provisioned Google Cloud
  OAuth clients (Android package + release SHA-1, iOS bundle ID, optional Web client). Until it
  lands, `MOBILE_GUIDE.md` states that Google-only accounts cannot sign in on the phone.
- 2026-12-09 - **Unreleased**: Phase 2 guides (`P2-T18`). [`CHAT_GUIDE.md`](CHAT_GUIDE.md) covers
  channel permissions, presence, the daily scrum setup/template, reporting/moderation and
  troubleshooting; [`INTEGRATIONS_GUIDE.md`](INTEGRATIONS_GUIDE.md) covers GitHub repository
  linking, API-key exchange and outbound webhook signing/retries; the contributor-only
  `MOBILE_GUIDE.md` fixes the mobile client contract (secure storage, biometric gate, API surface,
  deep links) ahead of `P2-T08…T11`. Linked from the docs index and the UI design sections.
- 2026-12-08 - **Unreleased**: release-readiness review (`docs/RELEASE_READINESS_REVIEW.md`). UAT is
  confirmed 10/10 PASS (the desktop waiver is resolved and the 72-hour window closed); the
  post-v1.0.8 hardening is still untagged and now has an Unreleased release-note section. Public
  cloud sign-ups remain **blocked on legal**: all `legal/` documents are counsel-review drafts with
  entity/region/subprocessor placeholders, an EULA is missing, and the monitoring disclosure needs
  local-law adaptation. Phase 2 can start in parallel; public launch waits for counsel.
- 2026-12-07 - **Unreleased**: documentation reconciliation (`IMP-API-01`, `IMP-UX-05`). The API
  catalogue now matches the routed task/report endpoints (search, saved views, attachment
  presign/confirm/url, sprint items, projection/immediate export/download; completion requires
  `report:agile:view`); §3.4 shows the real multipart fields and §3.5 the real `total_seconds`/
  `rows` payload. The IA route map now matches the app (`/projects/:id/planning`, `/timesheet`,
  inline team cards, modules inside `/admin/settings`, `/me/privacy`, `/me/security`, `/monitor`).
  Four contract gaps were surfaced (sprint edit, comment edit/delete, task delta, single export
  status) and are recorded in `PRE_PHASE2_CLOSEOUT.md` §6. No product code changed.
- 2026-12-07 - **Unreleased**: pre-Phase-2 closeout started (`docs/PRE_PHASE2_CLOSEOUT.md`).
  `IMP-SCP-01` (`FR-PRJ-13` now records the M5 ClamAV delivery) and `IMP-SCP-02` (4-hour offline
  gate, evidence in `M3_GATE_EVIDENCE.md`) are closed; the stale `MASTER_PLAN.md` §13 next actions
  are refreshed; ten already-delivered "Required Improvements" checkboxes across `SECURITY`,
  `ASVS_L2`, `ARCHITECTURE`, `CHAOS_TEST`, `DATA_MODEL`, `DATABASE_REVIEW` and `DEVOPS` are ticked
  with their `IMP-T` evidence. `IMP-SCP-04` now points at the proposed TOTP MFA plan
  (`docs/MFA_PLAN.md`, task `IMP-T22`). No product code changed.
- 2026-12-05 - **Unreleased**: ADR-022 amended the same day per Laksiri's clarification: idle
  shorter than N minutes is work; a continuous idle period longer than N counts as idle **in
  full** (M, not M − N); and every recorded idle segment carries the comment
  `IDLE at <idle-started-time>`. `FR-WRK-04`, design §8.5, `UX_REVIEW.md` §6/§7 and the
  `IMP-T20` acceptance criteria updated to match (a 12-minute idle period at threshold 5 now
  logs 12 idle minutes, not 7). Documentation only — no code changed.
- 2026-12-05 - **Unreleased**: Laksiri's review decisions recorded — **ADR-022** (idle time is
  logged separately after the tenant `idle_threshold_minutes` grace, default 5; no prompt, no
  auto-pause; `FR-WRK-04` and design §8.4/§8.5 rewritten; task `IMP-T20`), **ADR-023** (tenant
  settings stay OWNER-only; ADMIN role, persona and glossary copy aligned; `SECURITY.md` already
  matched) and **ADR-024** (admin user-maintenance UI deferred to Phase 2 as `P2-T23`). The
  approved UX remediation batches were added to `DEVELOPMENT_PLAN.md` §8.1 as `IMP-T15…IMP-T20`.
  Documentation only — no code changed.
- 2026-12-05 - **Unreleased**: full UX/UI review of the web app and desktop agent against
  `UI_UX_DESIGN.md` — 45 prioritised findings (`UX-W-*` web, `UX-D-*` desktop, `UX-C-*`
  cross-cutting) in `docs/UX_REVIEW.md`, with a proposed `IMP-T15…T19` execution order and three
  product decisions queued (idle policy, ADMIN vs OWNER settings, admin user-maintenance UI).
  Documentation only — nothing was implemented. `UI_UX_DESIGN.md` §16 IMP-UX-01/02 ticked as
  delivered by `IMP-T03`; IMP-UX-03/04 annotated as partial.

### Security

- 2026-12-09 - **Unreleased**: Phase 2 security review (`P2-T19`, contributor-only
  `SECURITY_REVIEW_P2.md`). Chat sockets now have a **30-minute maximum
  lifetime** (`CHAT_WS_MAX_MINUTES`) and close with `4401` + `reconnect`, so a revoked session or
  role change is bounded; a **per-user cap of 8 concurrent sockets**
  (`CHAT_MAX_CONNECTIONS_PER_USER`) closes the 9th with `4429`; a 30-second heartbeat keeps presence
  alive for idle readers; malformed or non-object frames answer `invalid_message` without dropping
  the socket. Verified with an 8-assertion live check. The mobile storage review is contract-complete
  with named gates: `P2-T08` (secure store, biometrics, logging, logout), `P2-T09` (encrypted offline
  queue) and `P2-T10` (deep-link authorisation). Ticket-in-access-log and tenant-wide presence are
  accepted with compensating controls.

### Added

- 2026-12-12 - **Unreleased**: tenant **backup and restore now cover all nine services**
  (`IMP-BKP-08`): Monitoring metadata, AI documents and their 384-dimension embeddings, and Reports
  facts join Core, IAM, Team, Task, Chat and Worklog. Purge already covered all nine. A restored
  tenant's assistant can retrieve without re-embedding; screenshot pixels and stored export objects
  remain outside archives and are deleted on purge. `neatsprint-lib` v0.9.0 adds vector round-trip.- 2026-12-12 - **Unreleased**: **tenant lifecycle** backend (ADR-047). Operators can provision a
  tenant, write one encrypted `NSBK` archive of it, suspend it (sign-in refused, sessions revoked),
  purge it (rows across all nine services, screenshot/export object prefixes, immutable tombstone)
  and restore the archive into the empty slot with the same tenant id. Core orchestrates each
  service's internal export/import/purge endpoints; screenshots are never exported; restore verifies
  the manifest, per-part checksums and row counts and rolls the whole tenant back on failure. New
  `scripts/tenant.py` CLI (`create`, `list`, `backup`, `restore`, `suspend`, `resume`, `purge`), and
  `BACKUP_PASSPHRASE`/`BACKUP_DIR` documented in `.env.example` with `./backups` mounted into Core.
  Shared primitives in `neatsprint-lib` v0.8.1.- 2026-12-12 - **Unreleased**: the **Neat AI** button in the top bar is emphasised and no longer
  hugs the user menu. It becomes a primary-tinted pill (indigo background, border and semibold
  label, white on hover) with a little more padding, and the header action gap doubles from 8px to
  16px. The border colour is set inline because Tailwind v4 reads an arbitrary `border-[var(...)]`
  as a width. Web `acffe56`.
- 2026-12-12 - **Unreleased**: authorized users can **delete a chat channel**. `DELETE
  /chat/channels/{id}` is now a real delete (soft, with history kept for audit) for
  `chat:channel:manage` holders, instead of the misleading archive it used to be; archive stays the
  reversible option on the update payload. Deleted channels are 404 everywhere (history, read
  receipts, standup config, repeat deletes). The web chat header gains a **Delete** action behind
  the designed ConfirmDialog, with the channel leaving the rail and the next one selected. Chat
  `291b3c7`, web `ebcc718`.
- 2026-12-12 - **Unreleased**: the assistant covers **worklog text and team membership**
  (`P3-T05`, `P3-T08`, ADR-046). Time entries are indexed with their manual comment and idle note on
  timer stop, manual add, offline sync and edit, purged on delete, and marked **personal**: retrieval
  returns an owner-scoped document only to its owner, so a manager keeps aggregate hours but not
  someone's written words. Items and comments carry no owner (project visibility). Teams are indexed
  with name, description, lead and members, with names resolved through IAM at index time and
  re-indexed on membership changes; new internal endpoints feed the backfill. AI `ac8e2da`, task
  `d639c23`, worklog `68b90be`, team `aa6a158`.
- 2026-12-12 - **Unreleased**: the assistant covers **projects and sprints**, not only items
  (`P3-T05`). The task service indexes each project (key, name, status, dates, description) and each
  sprint (project, name, state, dates, committed points, goal) on create, update, archive, start,
  complete and scope changes, with `task:project:view` / `task:sprint:view`; both are exposed on
  internal facts endpoints so `scripts/ai-backfill.mjs` can index existing rows. Answers now explain
  a project, list the active ones and describe the current sprint - and say when a description is
  missing. Task `678d624`, AI `1bf18b5`.
- 2026-12-11 - **Unreleased**: the assistant lives in a **Neat AI drawer** opened from the top bar
  (`S-00`). One dialog on every page: ask with streamed, cited answers, summarise the week, and
  draft an item with a project picker (drafts are only offered with `task:item:create`). The board
  panel was folded into it. `scripts/ai-backfill.mjs` indexes items that predate the assistant,
  because indexing only happens on write. Web `b1a2672`, task `be29b93`.
- 2026-12-11 - **Unreleased**: task text is indexed for the assistant and purged on delete
  (`P3-T08`). The task service pushes items and comments to the AI ingestion endpoint as background
  tasks after the response, so an unavailable assistant never blocks a write; documents carry
  `task:item:view` and the project, edits re-index, and deleting an item or comment purges the
  document and its vectors immediately. Screenshots are never indexed. Task `84dac8b`.
- 2026-12-11 - **Unreleased**: the assistant answers time questions with computed facts rather than
  retrieved prose (`P3-T05`, ADR-044 amendment). Worklog gains
  `GET /internal/projects/{id}/time` (per-user totals over a half-open window, capped at a year);
  the assistant detects an hours/ranking question, resolves the project the user names, requires
  `work:log:view_team` for the caller **and** the service account, resolves display names through
  IAM's internal lookup, and passes the figures to the model as authoritative. Zero-score retrieval
  hits are no longer cited, and the panel renders the ranking. AI `18d47de`, worklog `df9d8e6`,
  web `756e0cd`.
- 2026-12-11 - **Unreleased**: the assistant's web surface (`P3-T05`..`T07`, `S-08a`). A board panel
  (only with `ai:use`) offers a question box, **Ask** with a streamed answer and the sources it used,
  **Summarise my week**, and — with `task:item:create` — **Draft an item from this**. Drafts open an
  editable review block; nothing is written until **Create item**, which confirms through the
  caller's own session. One BFF catch-all proxies the AI service and streams SSE unbuffered. Web
  `a43ec1d`.
- 2026-12-11 - **Unreleased**: the AI assistant's core value (`P3-T05`, `P3-T06`, `P3-T07`,
  ADR-044). `POST /ai/ask` now retrieves first and answers only from numbered sources, returning
  `citations` and recording them on the audit row; `POST /ai/ask/stream` streams the same answer as
  server-sent events. `POST /ai/summaries/work` and `/ai/summaries/standup` read the caller's own
  entries through Worklog's internal API (which gained a half-open time window). `POST
  /ai/drafts/backlog-item` stores a validated draft with an expiry, and
  `POST /ai/actions/{id}/confirm` creates the item with the **caller's own token**, so the task
  service still applies its own permission check; discard and re-confirm are explicit. One
  `openai-compatible` client (base URL + model + key) makes the vendor a configuration value; the
  development endpoint is wired via `.env` only. AI service `71f4277`, worklog `f500269`.
- 2026-12-11 - **Unreleased**: retrieval library for the AI assistant (`P3-T02`, `P3-T03`,
  ADR-043). Documents arrive through an internal, service-token-only API and are stored in
  `ai_documents` / `ai_chunks` with a **pgvector HNSW cosine** index; ingestion scrubs, chunks with
  overlap and is idempotent by content hash. `POST /ai/search` filters
  `required_permission IN (caller ∩ service)` in SQL, so a passage is only ever returned to someone
  who could open it in the product, and returns citations with the score and applied permissions.
  A delete purges the chunks immediately (`P3-T08` hook). The local database image becomes
  `pgvector/pgvector:pg16`. AI service `17f135c`.
- 2026-12-11 - **Unreleased**: AI service safety rails (`P3-T01`, `P3-T04`, `P3-T09`, `P3-T10`,
  `P3-T11`, ADR-042). A provider adapter with a deterministic in-process `stub` (and named cloud
  providers that fail clearly rather than fall back), a code prompt registry carrying version and
  required permission, on-behalf-of authorisation as the **intersection** of caller and service
  account, an append-only audit row per request (prompt, tools, sources, answer, model, tokens,
  micro-USD cost, latency, redactions) with an admin viewer, PII/secrets redaction on every prompt
  variable and on the answer, and daily per-user / monthly per-tenant quotas plus platform and
  tenant kill switches. `GET /ai/usage` reports consumption and limits. AI service `2d6b16c`.
- 2026-12-11 - **Unreleased**: P2 retrospective and P3 kickoff plan (`P2-T22`). New
  `docs/RETROSPECTIVE_P2.md` records what shipped, delivery numbers per repository, what worked,
  the seven field incidents and the rule each produced, the hygiene debt carried forward, and a
  three-wave P3 plan over `P3-T01…T15` with the six decisions needed before the AI service starts.
- 2026-12-10 - **Unreleased**: P2 acceptance record and a hardware-verified mobile smoke
  (`P2-T21`). New `docs/P2_ACCEPTANCE.md` maps every P2 requirement to named evidence and keeps a
  10-row device checklist plus the blocked rows with their unblock conditions. The tabs expose
  `tabBarButtonTestID` (`tab-home`, `tab-work`, `tab-chat`, `tab-profile`) and sign-out has
  `testID="sign-out"`, so `maestro/smoke.yaml` can address them by id; the flow also dismisses the
  keyboard before tapping "Sign in". Mobile `f805c28`, preview build `87324c5c`.
- 2026-12-09 - **Unreleased**: mobile release pipelines (`P2-T13`, ADR-041). `eas.json` defines a
  **preview** profile (internal APK for device testing and push verification) and a **production**
  profile (AAB, EAS-managed keystore, auto-incremented versions). `npm run version:check` pins the
  marketing version and the identifiers OAuth clients bind to, and `RELEASE_STRICT=1` also requires
  the EAS project id. A manual `release` workflow builds and optionally submits through EAS and fails
  with a clear message when `EXPO_TOKEN` is absent. `maestro/smoke.yaml` is the mobile E2E smoke, and
  `services/neatsprint-mobile/store/` holds the Play/App Store copy, data-safety, app privacy and
  review notes. `docs/RELEASE_PIPELINES.md` documents the whole path. Verified with version checks,
  YAML/JSON parsing, 76 tests, `tsc`/eslint and an Android bundle export; signed builds wait for the
  Expo/Apple/Google accounts at `P2-T20`.
- 2026-12-09 - **Unreleased**: remote timer stop from the phone (`P2-T11`, ADR-040). Home shows a
  **Timer running** card with elapsed time, where it runs (desktop, web, paused) and **Stop timer**.
  The phone never writes the entry: `POST /work/timer/stop-remote` queues a `STOP_TIMER` device
  command for the agent that owns the session, which stops on its next 20-second poll and records
  the entry with its idle segments and client id. A double tap reuses the pending command. Web-started
  timers and revoked devices fall back to `/work/stop`. The card polls `/work/current` for 20 seconds
  and then says the desktop is offline, instead of claiming the timer stopped. Verified with 76
  mobile tests, 7 new worklog tests, `cargo check`, an Android bundle export and 9 live assertions;
  applying the command inside a signed-in agent is on the `P2-T21` manual checklist.
- 2026-12-09 - **Unreleased**: mobile chat, notifications, push and deep links (`P2-T10`, ADR-039).
  A **Chat** tab lists the channels a team member can see with unread counts, last activity and a
  live/offline pill; the thread loads older pages, sends with a client UUIDv7 (idempotent retry),
  shows author names, own-message tints and "Message deleted" tombstones, and marks read. Live
  updates use the ticket-authenticated WebSocket (`POST /chat/tickets`, client `MOBILE`) with
  exponential backoff and re-subscribe after the server's 30-minute `4401` close. **Notifications**
  (Home bell with unread badge, mark all read, tap to open) complete the in-app side. Push registers
  the OS device token (`FCM`/`APNs`) after sign-in, removes the row on sign-out and never logs the
  token; IAM gains an FCM HTTP v1 sender for `item.assigned`, disabled unless `PUSH_ENABLED` and a
  Firebase service account are configured, which deletes tokens FCM reports `UNREGISTERED` and adds
  `?item=<id>` to the notification link. Deep links (`neatsprint://item|channel|notifications`, web
  backlog links with `?item=`) resolve ids only, require a UUID and fail closed (closes MOB-04).
  Verified with 70 mobile unit tests, 93 IAM tests, `tsc`/eslint clean, an Android bundle export, 23
  live assertions and a live assignment (link + `push_delivery_skipped`). Expo Go cannot receive
  remote pushes, so on-device delivery is re-verified on a dev build in `P2-T13`.
- 2026-12-09 - **Unreleased**: mobile writes and the offline queue (`P2-T09`, ADR-037). Item detail
  now offers the allowed status moves and a **Log time** modal; both are written to an encrypted
  SecureStore queue first and flushed to the API. Time entries carry a client UUIDv7 and batch to
  `POST /work/sync` with an `Idempotency-Key`, so a lost response cannot double-log time. Network,
  408, 429 and 5xx retry on the desktop ladder (30 s → 1 h); other 4xx become failed entries with
  Retry/Discard. A banner on every signed-in screen and a Profile queue panel show pending/syncing/
  failed counts; Home adds **Logged today**. The queue is purged on sign-out, sign-out-everywhere
  and session expiry, and an item keeps its cached copy when a refresh fails so an offline change
  can still be queued. Verified with 43 unit tests and an emulator run (offline status + 30 m entry
  queued, survived force-stop, flushed after re-auth).
- 2026-12-09 - **Unreleased**: mobile client foundation (`P2-T08`, ADR-035, ADR-036). New
  `neatsprint-mobile` app (Expo SDK 58, Expo Router, TanStack Query, TypeScript) with email/password
  + TOTP sign-in, tokens in the OS secure store (`WHEN_UNLOCKED_THIS_DEVICE_ONLY`), a biometric gate
  before the saved refresh token is used and a password fallback (never a PIN), `My day`, `My work`
  (All/Open/Done grouped by project), read-only item detail, and a profile with sign-out and
  sign-out-everywhere. The API client unwraps the envelope, maps RFC 7807 problems, refreshes 30 s
  before expiry and shares one refresh between concurrent `401`s, so rotated tokens are never
  replayed. Logging is allow-listed (tokens, emails, titles and message bodies cannot be logged).
  Device binding is deferred in Phase 2 (ADR-035); deep links use the registered `neatsprint://`
  scheme and are API-authorised (ADR-036). Verified with 22 unit tests, a clean Android Metro
  bundle export and 16 live gateway assertions (`npm run smoke`), plus an Android API 36 emulator
  run (sign-in, Home, My work, item detail, Profile, force-stop → unlock, password fallback,
  sign-out → wipe).
- 2026-12-09 - **Unreleased**: chat fan-out load test (`P2-T15`, `TC-CHT-014`). A k6 benchmark
  (`scripts/load/chat-fanout.js`) holds N ticket-authenticated WebSockets on one channel, publishes
  sequential messages over HTTP and records end-to-end fan-out latency, sequence gaps and upgrade
  failures. **200 subscribers**: 0 failures, zero lost messages, fan-out p95 **35 ms**, ~2,150
  deliveries/s, chat peak 226 MiB / 1 core. The run found a real connection cap: `/api/v1/chat/ws`
  was behind the 30/min-per-IP login limiter, so 20 of 50 sockets were refused (429) from one
  address. The WS router no longer applies an IP limiter because one upgrade consumes one ticket
  minted through the per-user rate-limited API; ticket minting stays capped per user. `CHAT_RATE_LIMIT_PER_MINUTE`
  is now a compose knob (default unchanged) so the benchmark can isolate fan-out. Results and
  scaling guidance in `docs/CHAT_LOAD_TEST.md`.
- 2026-12-09 - **Unreleased**: daily scrum (`P2-T06`, ADR-033, `FR-CHT-03`). Channels gain a
  manager-set reminder (`PATCH /chat/channels/{id}/standup`) that posts one prompt per UTC day at
  the configured time, deduped by a conditional update so replicas cannot double-post. Members post
  Yesterday/Today/Blockers in a drawer, rendered server-side into one message
  (`POST /chat/channels/{id}/standup`) with the usual rate limit and `client_id` idempotency. The
  prompt is a system message (`system: true`, null author) that cannot be edited or reported and is
  shown as a dashed "Daily scrum" card. `chat0003` adds the channel columns plus
  `chat_messages.system`. Verified with 22 live assertions, a two-user Playwright journey and 33
  chat tests.
- 2026-12-08 - **Unreleased**: chat client-type presence (`P2-T05`). `POST /chat/tickets` accepts
  `client` (`WEB`/`DESKTOP`/`MOBILE`), presence events carry `users[].clients` per online user, and
  the chat online indicator opens a list with monitor/laptop/phone icons. Chat 19 tests.
- 2026-12-08 - **Unreleased**: notification preferences (`P2-T17`, ADR-032). Users choose in-app and
  email per notification type at `/me/notifications`; IAM stores explicit overrides with catalogue
  defaults (`notification_preferences`, `iamnotifpref0001` + RLS) and the assignment consumer honours
  each channel independently. Security email (resets, invitations, device approvals) cannot be
  disabled. Verified with 18 live assertions and a Playwright save/reload journey; IAM 85 tests.
- 2026-12-08 - **Unreleased**: chat moderation (`P2-T16`, ADR-031). Members can report another
  member's message (reason + optional detail, one report per reporter); moderators get a
  tenant-wide queue and open count, then delete the message (soft delete, live tombstone, sibling
  reports auto-resolved) or dismiss. Reports are moderator-only and retained for accountability;
  the `/chat` UI adds Report and a **Reports (n)** queue. Verified with 27 live assertions and a
  two-user Playwright journey; chat 14 tests.
- 2026-12-08 - **Unreleased**: chat service (`P2-T01…T04`, ADR-030). Team-scoped channels with
  unread counts, cursor message history, sends with `@[Name](uuid)` mentions and `client_id`
  idempotency, author edits inside a window, moderator soft delete, per-user Redis rate limits and
  read state. Live chat uses a single-use ticket (`POST /chat/tickets`) and a WebSocket at
  `/api/v1/chat/ws` with presence and typing over Redis Pub/Sub; message writes stay on HTTP.
  Adds `/chat` to the web app with a channel rail, live updates and channel creation. Verified with
  29 live assertions (including two live sockets) and a two-user Playwright journey; chat 13 tests.
- 2026-12-08 - **Unreleased**: public API keys and outbound webhooks (`P2-T14`, ADR-029). Tenants can
  create scoped API keys (hashed at rest, shown once) and exchange them at
  `POST /auth/api-key/exchange` for 15-minute access tokens; scopes are permission codes limited to
  the creator's own permissions. Tenants can also register webhook endpoints that receive signed
  (`X-NeatSprint-Signature: sha256=…`) domain events, with a delivery log, a test button, 5 retries
  and exponential backoff, and an SSRF guard. Admin → **Integrations** manages both. Verified with 32
  live assertions (including a real `item.assigned` delivery with a valid signature) and two
  Playwright journeys.
- 2026-12-08 - **Unreleased**: GitHub integration (`P2-T12`, ADR-028; task `f1d6cc7`, gateway
  `d2192cf`, web `aa4747e`). A project can map a repository; GitHub then posts signed `push` and
  `pull_request` webhooks, item keys in commit messages/PRs/branches are linked, PR state is kept in
  sync, and an opt-in setting moves the item to Done when its PR merges. The project settings page
  shows the webhook URL and one-time secret; the item drawer has a **Links** tab. Webhook secrets are
  sealed at rest and verified with HMAC-SHA256. Repository webhooks replace a GitHub App for now
  (App installation and tokens deferred). Verified with 20 live assertions and two Playwright
  journeys.
- 2026-12-08 - **Unreleased**: notification delivery (`P2-T07`, ADR-027; IAM `1db369e`, task
  `208fb26`). Assignment events now create the in-app notification **and** send the digest-safe
  email (item key/title, project name, absolute link; no tracking pixels), and the new
  `push_tokens` registry (`GET/POST/DELETE /iam/me/push-tokens`) holds mobile/web push destinations
  without ever returning the bearer value. Delivery stays in IAM for now; the physical service is
  deferred until mobile push/volume. Verified with 13 live assertions (including a Mailpit-delivered
  assignment email) and 68 IAM / 38 task tests.
- 2026-12-08 - **Unreleased**: admin user maintenance (`P2-T23`, ADR-024; web `4f591b6`). The Users
  page gains a pending-invitations panel (email, roles, teams, expiry, resend, revoke) and a per-user
  **Manage** drawer with role checkboxes, deactivate/reactivate (signed out of every session) and
  Reset MFA. Controls are permission-gated (`core:user:invite`, `core:role:manage`,
  `core:user:update`), self-deactivation is blocked, and every action is audited by IAM. Verified
  with 15 live API assertions and two Playwright journeys.
- 2026-12-08 - **Unreleased**: closed the two M2 API gaps surfaced by `IMP-API-01` (task `a3fa699`,
  web `05a8a3d`). Planning now has an **Edit sprint** form for name, goal and dates
  (`PATCH /tasks/sprints/{id}`, `task:sprint:manage`), and the board drawer lets the author — or a
  holder of `task:item:moderate` — edit or soft-delete a comment
  (`PATCH`/`DELETE /tasks/comments/{id}`); edits record `edited_at` and the comment list returns it.
  Verified with 18 live API assertions and a Playwright drawer journey.
- 2026-12-07 - **Unreleased**: account-level TOTP multi-factor authentication (`IMP-T22`, ADR-026).
  `OWNER`/`ADMIN` are required by default (`MFA_REQUIRED_ROLES`); any user may opt in from the new
  `/me/security` page with a QR code and manual key. Password and Google sign-in return a 5-minute
  `mfa_token` for enrolled accounts; `POST /auth/login/mfa` accepts a 6-digit code or a single-use
  recovery code before issuing tokens. Secrets are sealed with AES-256-GCM, recovery codes are
  Argon2 hashes, the accepted TOTP step is recorded to stop replay, failed attempts are rate-limited
  and audited, and `OWNER`/`ADMIN` can reset another user's MFA from `/admin/users`. Migration
  `iammfa0001` adds `user_mfa` with RLS; the gateway allows `/auth/login/mfa` through ForwardAuth.
  Enforcement is `MFA_ENFORCEMENT=off|grace|on` (local default `grace`).
- 2026-12-07 - **Unreleased**: idle review & approval is live (`IMP-T21`, ADR-025). Each idle
  period is now its own segment with an optional owner note, and a supervisor can approve,
  reject or reset it. The worklog stores per-segment review state, adds
  `PATCH /work/idle/{id}` and `POST /work/idle/{id}/review`, and computes
  `effective_seconds = max(0, duration − Σ unapproved idle)`; the timesheet returns
  `idle_segments`, per-entry `effective_seconds` and `total_effective_seconds` (worklog
  `fa14a10`). IAM adds `work:idle:review` for MANAGER/LEAD (and restores the MANAGER
  `monitor:data:view_team`/`monitor:device:manage` regression) (`085d382`). The desktop agent
  stores and syncs per-segment idle in schema v4 and lists each period in the stop dialog
  (`06aa9bd`). The web timesheet renders one line per segment with a Pending/Approved/Rejected
  chip, owner note autosave, supervisor review controls, tracked-vs-effective day/week totals
  and a team-scoped Person selector (`41ee91f`); a Playwright journey covers the approval flow
  (`28bca47`). Legacy totals-only entries are materialised as
  one synthetic PENDING segment, so older agents keep working.

- 2026-12-07 - **Unreleased**: project, team and user-invitation creation now happen in the
  right-aligned drawer used by backlog items (`web 6b62c11`): “New project” takes name, key and
  description; “Create team” takes name, an optional lead and description; “Invite user” moves
  from an inline card into a drawer with email, roles and optional teams, keeping the local dev
  invite link visible. The backlog action reads “+ New item”.
- 2026-12-07 - **Unreleased**: the web app gains its feedback layer and the last flow gaps
  (`IMP-T19`): permission-gated sidebar and mobile nav, a toast system, route-level skeletons,
  a three-call dashboard backed by `/tasks/my-day` and `/work/today`, an editable item drawer
  with History/Time tabs, and sprint goal/dates plus a sprint selector on planning.
- 2026-12-07 - **Unreleased**: the admin console is easier to audit (`IMP-T17`): the audit log
  shows actor names and emails, filters by actor and target type, expands before/after diffs,
  paginates with a total and exports a filtered CSV; tenant settings offer IANA timezone presets,
  validate the screenshot interval inline and describe each module; invitations accept multiple
  roles plus optional teams.
- 2026-12-07 - **Unreleased**: idle accounting is live (`IMP-T20`, ADR-022): the desktop agent
  logs a continuous idle period in full once it passes the tenant threshold (default 5 minutes,
  set in Admin → Tenant settings); stops send the idle total and offline/queued entries carry it
  through sync; the worklog stores AUTO segments marked “IDLE at HH:MM”, puts
  `idle_seconds`/`idle_note` on the entry, the stop dialog shows the idle total and the timesheet
  shows “12m idle · IDLE at 14:32”. Captures skip on the same threshold.
- 2026-12-07 - **Unreleased**: the worklog records idle periods (ADR-022): a timer stop can carry
  idle segments, stored as `AUTO` rows with the comment “IDLE at HH:MM” and summed on the entry
  (`idle_seconds`/`idle_note`, duration unchanged); offline sync entries carry the same fields
  and the timesheet shows “12m idle · IDLE at 14:32”.
- 2026-12-07 - **Unreleased**: the tenant settings gain the idle threshold (ADR-022): Core stores
  `idle_threshold_minutes` (default 5) and the worklog time policy exposes it, with the owner
  control in Admin → Tenant settings. The accounting itself (full-period segments marked
  “IDLE at”, agent classification, timesheet display) is the remaining `IMP-T20` work.
- 2026-12-07 - **Unreleased**: invitation acceptance now previews the workspace, invited email
  and state (valid/expired/used) before sign-up; the login, invitation, forgot- and
  reset-password forms render Cloudflare Turnstile when `CAPTCHA_SITE_KEY` is configured, and
  accept/reset go through the BFF. IAM adds `GET /iam/invitations/preview`, Core exposes the
  tenant name in display-settings and the gateway allows the preview anonymously (`IMP-T16`).
- 2026-12-07 - **Unreleased**: project archive, sprint completion and backlog bulk delete now use
  the designed confirmation dialog, saving a backlog view uses an inline name field, the monitor
  gallery gains a summary strip and pagination, and the agent confirms screenshot deletion and
  update installs in-app (`IMP-T16` continuation).
- 2026-12-07 - **Unreleased**: own-screenshot thumbnails start blurred and reveal on click, and
  screenshot/time-entry deletion now uses the designed confirmation dialog instead of a native
  confirm (`IMP-T16` first slice, web `382e2d7`).
- 2026-12-07 - **Unreleased**: the desktop tray now carries the daily actions (`IMP-T18`): live
  tracking line with the task key, Pause/Resume, Stop (opens the comment dialog) and a
  screenshots/review line. The Track tab gains a "Today on this device" card, task search and a
  pending-screenshot "Share now"; updates are checked on launch with a non-blocking banner,
  captures announce themselves with a two-second toast, the signed-request probe moved into
  Diagnostics, and the agent follows the shared status colours and reduced-motion preference.
- 2026-12-07 - **Unreleased**: web/desktop UX quick wins (`IMP-T15`): Inter + JetBrains Mono are
  now bundled, status and priority colours follow the design spec in both themes (with status
  icons), the timesheet and reports use friendly dates and durations, velocity shows sprint
  names, the timer pill shows the task key with a live clock, dashboard items link to their
  board and onboarding points at the agent, board cards are keyboard operable, drawer
  upload/comment errors are visible, and the demo credentials are gated behind
  `NEXT_PUBLIC_DEMO_CREDENTIALS` (local Compose only). The agent no longer prefills the demo
  email and shows sync state in the header. IAM aligns the ADMIN role copy with owner-only
  settings (ADR-023).
- 2026-12-03 - **Unreleased**: starting a task that is In review or Done now asks first and warns
  that the timer will move it to In progress; Cancel starts nothing. Stopping offers an optional
  next-status chip under the comment (In progress → In review, In review → Done); the move is
  applied only after the entry is saved and failures leave the entry intact (`096a33e`).
- 2026-12-03 - **Unreleased**: stopping the desktop timer now asks what you worked on. The comment
  is optional, saved on the time entry (and its work session) and survives offline stops, queue
  retries and `/work/sync` batches. The stop dialog shows the task and elapsed time; Cancel keeps
  tracking (`dcb19fd`, `c8d65c2`).
- 2026-12-02 - **Unreleased**: the desktop agent now uses tabs (Account, Track, Capture, Sync,
  About) with a fixed top timer and a fixed bottom status bar carrying the latest message and Hide
  to tray; only the content area scrolls. Track shows three tasks with a More option and the timer
  card, the window is 720 px tall, and the top bar no longer has a Start button (`9ca6572`).
- 2026-12-02 - **Unreleased**: the desktop window now opens with a sticky timer bar (clock,
  state, Start/Pause/Resume/Stop and queue) instead of the NeatSprint branding header; the
  original timer card stays in place and the bar turns amber while paused (`f2fbafd`).
- 2026-12-02 - **Unreleased**: the desktop agent now makes a paused timer obvious: a pause badge
  on the window/taskbar icon, a paused tray icon and tooltip, a "Paused" window title and an amber
  in-app banner with a Resume button. A background heartbeat keeps the timer running while the
  agent is alive and reconciles it to paused after sleep or lock, so the badge appears within a
  couple of seconds of waking (`2e26552`).
- 2026-12-02 - **Unreleased**: report exports (PDF and CSV) now fit A4, show display names
  (user, project, item key + title) instead of ids, format dates with the new tenant
  `date_format` setting (default `yyyy-MM-dd HH:mm`) in the tenant timezone, and show booked time
  in minutes. The admin settings page exposes the format. Core adds the setting and an internal
  display-settings lookup; Task adds an internal project lookup.
- 2026-12-01 - **Unreleased**: desktop Google/SSO sign-in via browser-mediated device linking
  (`IMP-T11`, ADR-021): IAM `device-link` start/inspect/approve/poll endpoints backed by a
  5-minute Redis record with PKCE and the Ed25519 device proof, tokens minted only at exchange; the
  gateway routes start/poll as public auth paths; the web `/device` page approves the link through
  the BFF (validated `next`, explicit confirmation); the agent signs in through the system browser
  and reuses the existing device registration and binding. Verified live end to end and covered by a
  Playwright journey plus IAM/desktop unit tests.
- 2026-11-29 - **Unreleased**: M3 gate evidence (`docs/M3_GATE_EVIDENCE.md`): real 30-minute
  capture soak (6 frames at 1920x1080, all uploaded, 0 queued after stop), the 4-hour offline run
  (33 captures + 14410 s entry synced, 0 duplicates) and screenshot-deletion irreversibility (blob
  404, `DELETED` tombstone, manager content 404, audit confirms blob and embedding destruction).
  Fixed capture uploads for stopped sessions, a store-lock deadlock in the capture worker and the
  monitoring session left `ACTIVE` after stop.
- 2026-11-29 - **Unreleased**: legal pages and GDPR self-service (`IMP-T10`): `/legal/terms`,
  `/legal/privacy` and `/legal/dpa` render the source documents and are linked from the login,
  app-shell and privacy footers; IAM adds `GET /iam/me/export`, `POST /iam/me/erasure` and job
  status, anonymising identity and purging monitoring captures, sessions and devices.
- 2026-11-29 - **Unreleased**: tooling alignment (`IMP-T09`): web `npm run lint` with the Next 16
  flat ESLint config, lint wired into `web-ci.yml` and `make lint`, `make migrate` skips services
  without Alembic (chat, ai), and `make e2e` runs the Playwright suite.
- 2026-11-29 - **Unreleased**: authz and E2E hardening (`IMP-T08`): `neatsprint_lib.authz` fails CI
  when a route declares neither `require_permission`, `Depends(get_principal)` nor a public
  allow-list entry (all nine services), the cross-tenant probe grew to 21 Reports/Monitoring checks,
  and Playwright critical journeys run in `.github/workflows/e2e.yml` against the compose stack.
- 2026-11-29 - **Unreleased**: idempotency and optimistic concurrency (`IMP-T07`):
  `Idempotency-Key` replay/conflict handling (24 h, Redis, tenant/user/path scoped, in-progress
  marker) on task create/patch, work start/stop/sync, screenshot upload and report exports, plus
  `ETag`/`If-Match` version checks on backlog items (`409 version_conflict`). `ApiError` headers
  are now carried on problem responses.
- 2026-11-29 - **Unreleased**: gateway error and limit headers (`IMP-T06`): the Traefik `Errors`
  middleware now rewrites `429`/`502`/`503`/`504` into RFC 7807 `application/problem+json` pages
  served by the web app, and every API router returns `RateLimit-Limit`/`RateLimit-Policy`
  (`Retry-After: 60` on 429). `RateLimit-Remaining`/`Reset` remain unavailable in OSS Traefik 3.3
  and are documented in `API_SPEC.md` §1.6.
- 2026-11-29 - **Unreleased**: reports cache moved to Redis (`IMP-T05`): 30 s TTL, `SET NX PX`
  stampede lock with an asyncio single-flight fallback, tenant-scoped invalidation, applied to all
  aggregate report endpoints; responses report `meta.cached`.
- 2026-11-29 - **Unreleased**: live desktop sessions and capture upload (`M3-T41/T42`): start/pause/
  resume/stop mirrored to `/work` and `/monitor/sessions`, queued stop retried on reconnect, and
  captures decrypted in memory, uploaded multipart for server KMS encryption, with per-frame
  backoff and local blob removal on success.
- 2026-11-29 - **Unreleased**: remote control also supports **RESUME** (Monitoring endpoint plus
  agent handling), so a suspended device can be restored without a database edit.
- 2026-11-29 - **Unreleased**: remaining desktop modules (`M3-T31..T36`): remote
  suspend/revoke/wipe, signed Ed25519 updater with phased rollout, Windows MSI + NSIS installers
  and a dev signing script, macOS CI build, opt-in crash reporting with PII scrubbing, and a
  diagnostics screen.
- 2026-11-29 - **Unreleased**: desktop transparency log (`M3-T30`): plain-text JSONL beside the
  local database recording every request sent (method, path, status), auth/device events, sync
  push/pull counts and capture create/delete; rotated at 2 MB; last entries shown in the agent.
- 2026-11-29 - **Unreleased**: offline sync engine (`M3-T29`): batches of up to 50 worklogs through
  `/work/sync`, exponential backoff (30 s → 2 min → 10 min → 30 min → 1 h) with `last_error`,
  duplicate removal after server confirmation, assigned-task pull into `local_tasks`, background
  worker and a Sync card.
- 2026-11-29 - **Unreleased**: transparent brand assets applied to the web and desktop (no white
  plate behind the mark).
- 2026-11-28 - **Unreleased**: desktop review tray (`M3-T28`): pending captures listed with a
  privacy-window countdown (server `/monitor/policy`), previews decrypted in memory and downscaled
  to a 480 px data URL, delete with confirmation destroying blob and row.
- 2026-11-28 - **Unreleased**: encrypted capture engine (`M3-T27`): GDI multi-monitor capture with
  per-monitor DPI awareness, randomised 3–7 minute interval, captures gated on a running timer and
  recent input, AES-256-GCM encrypt-before-disk with a keychain key, orphan/deleted cleanup, and a
  Screenshots card in the agent.
- 2026-11-28 - **Unreleased**: final brand assets adopted: the neural-brain square
  (`neatsprint-brain-app-icon.png`) for the app shell, desktop icons and favicon, and the
  `neatsprint-website-logo-brain.png` banner on the sign-in panel.
- 2026-11-28 - **Unreleased**: desktop task sync (`M3-T26`): assigned tasks pulled through signed
  requests into `local_tasks`, quick-switch list ordered by status, Start binds the selected item.
- 2026-11-28 - **Unreleased**: crash-safe timer (`M3-T25`): start/pause/resume/stop with a
  persisted state machine, 1 s heartbeat and 10 s grace window so a killed process resumes paused
  at the last heartbeat, `GetLastInputInfo` idle hook, and "stop" enqueues a pending worklog.
- 2026-11-28 - **Unreleased**: encrypted local store (`M3-T24`): SQLCipher (AES-256) with a random
  database key sealed by AES-256-GCM under an Argon2id KEK, wrap secret in the OS keychain; tables
  `local_tasks`, `pending_worklogs`, `pending_screenshots`, `sync_state`; agent UI shows path,
  schema version, queue counts and the encryption check.
- 2026-11-28 - **Unreleased**: device-bound sessions (`M3-T23`): Ed25519 identity in the OS
  keychain, `POST /auth/device-session`, `did` token claim, per-request proofs verified in
  ForwardAuth, single-use nonces, device key lookup in Monitoring, refresh keeps the binding.
  `neatsprint-lib` v0.5.0 carries the device id on principals.
- 2026-11-28 - **Unreleased**: desktop toolchain installed and verified (ADR-020): Rust 1.100.1
  (MSVC), Build Tools 17.14 + SDK 10.0.26100, Node 22.23.5, NASM, Strawberry Perl; prerequisites
  documented in `docs/DESKTOP_AGENT_SETUP.md` with `scripts/check-desktop-prereqs.ps1`.
- 2026-11-28 - **Unreleased**: desktop agent scaffold (`M3-T22`): Tauri v2 shell with tray
  (show/hide/quit), close-to-tray, single instance, auto-start, IPC status command, strict React
  UI, and a Windows CI workflow (Prettier, ESLint, rustfmt, clippy `-D warnings`, tests,
  `tauri build --debug`).
- 2026-11-28 - **Unreleased**: dashboard "My day" counts every assigned item in an active sprint
  (items outside an active sprint are excluded, Done is included), orders them In progress →
  To do → In review → Blocked → Done, lists up to five with status badges, and expands the rest
  with **More…**; count text is pluralised, and an empty list shows "No active-sprint items."
- 2026-11-28 - **Unreleased**: topbar account menu — the user's name and sign-out moved into a
  popup behind the initials avatar, which sits flush right; a disabled **Neat AI** placeholder pill
  sits to its left.
- 2026-11-28 - **v1.0.8**: Google sign-in failures now name the real cause - a missing
  workspace invitation, an unverifiable token, or a CSRF mismatch - instead of always blaming the
  OAuth configuration.
- 2026-11-27 - **v1.0.7**: Log time gains sprint selection and a tenant "allow time without
  sprint" policy (Core setting, Worklog server-side enforcement); timesheet CSV export includes
  `sprint_id`; fixed the timesheet hydration warning caused by timezone-dependent time formatting;
  72-hour post-launch health window closed with 0 restarts and no P0/P1.
- 2026-11-26 — **v1.0.6**: Google sign-in switched to GSI redirect flow with CSRF check.
- 2026-11-26 — **v1.0.5**: hard navigation after sign-in/sign-out; GSI style CSP fixed.
- 2026-11-26 — **v1.0.4**: Python images apply Debian security upgrades; libzstd advisory cleared.
- 2026-11-26 — **v1.0.3**: reports tenant isolation, database RLS across services, web navigation
  and CSP fixes, PostgreSQL report aggregation; all service tests and web build green.
- 2026-11-24 — **v1.0.2**: team member add/remove UI, signed-in header with sign out, and removed
  the route loading skeletons that left pages stuck on “Loading…”; 22 web tests pass.
- 2026-11-24 — **v1.0.1**: backlog create drawer and BFF POST route; owner create verified,
  viewer `403`; 21 web tests pass.
- 2026-11-24 — **Environment lifecycle docs**: dev and local-staging up/stop/down/rebuild
  commands, profile behaviour, safe "stop everything" procedure and port-conflict troubleshooting
  in `docs/RUNBOOKS.md`.
- 2026-11-24 — **v1.0.0 released**: UAT signed off 9/10 with the desktop item waived under
  ADR-019; release workflow built all 10 images with SBOM + Trivy clean; 72-hour health window
  started (`docs/HEALTH_WINDOW.md`).
- 2026-11-24 — **Local staging + UAT**: offset-port staging profile, web API URL baked at build,
  post-deploy smoke; UAT 9 pass / 1 desktop-blocked. Fixed seed team membership (manager
  tombstone visibility) and MinIO data volume path.
- 2026-11-24 — **Staging smoke + UAT pack**: reusable `scripts/smoke/staging_smoke.py`, deploy
  runbook and pre-UAT evidence in `docs/UAT.md`; staging host still needed.
- 2026-11-24 — **Secret scan**: gitleaks added to platform CI, clean across 70 commits; only
  illustrative JWT examples in frozen reference docs are allowlisted.
- 2026-11-24 — **Target-volume load test**: 100 tenants / 5,157 users / 1M entries; read p95
  267 ms, write p95 77 ms, 0% errors; 1 MiB screenshot upload 38 ms warm; report aggregation
  rewritten in SQL (`docs/LOAD_TEST.md`).
- 2026-11-24 — **Onboarding fix**: `.gitattributes` forces LF for service entrypoints, fixing
  CRLF Windows checkouts; fresh-clone bootstrap + seed + web smoke passed (`docs/ONBOARDING_DRY_RUN.md`).
- 2026-11-24 — **Container/SBOM gate**: all 10 images scanned with Trivy 0.69.3, 0 high/critical;
  web npm CLI removed from runtime stage and stale Python images rebuilt; SBOMs in `docs/sbom/`.
- 2026-11-24 — **Dependency remediation**: Next 16/vitest 5 upgrade cleared web audit findings;
  cryptography upgraded to 50.x in Monitoring; no open high/critical dependency alerts remain.
- 2026-11-24 — **Security hardening follow-up**: Redis-backed login lockout shared across IAM
  replicas, per-service Grafana RED dashboard, merged OpenAPI reference and k6 smoke load test.
- 2026-11-24 — **Upload hardening**: magic-byte sniffing, content/type mismatch rejection,
  optional ClamAV INSTREAM scan, and automatic blob cleanup on rejection.
- 2026-11-24 — **Reliability evidence**: partition maintenance job, backup/restore rehearsal,
  chaos-lite recovery test and GHCR release workflow with SBOM + Trivy.
- 2026-11-24 — **M5 hardening**: cross-tenant probe, CSP/security headers, resource limits,
  Prometheus alerts, runbooks, legal drafts, README/release notes and retrospective.
- 2026-11-24 — **Source backfill**: paginated, resumable report backfill from Task, Worklog and
  Monitoring internal APIs with a CLI command.
- 2026-11-24 — **Accessibility audit**: automated axe tests for the backlog and global search,
  plus skip link, mobile navigation and table scrolling.
- 2026-11-24 — **Export centre**: background CSV/PDF report jobs with status tracking, signed
  downloads, and an export page.
- 2026-11-24 — **Responsive shell**: mobile navigation, skip link, horizontal table scrolling and
  reduced mobile padding.
- 2026-11-24 — **Console completion**: global search and command palette, per-user saved backlog
  views, tenant audit viewer with CSV export, and accessible dashboard/report navigation.
- 2026-11-24 — **Reports service**: rebuildable time/item/monitor/session/sprint facts, replayable
  event projectors with lag status, and cached time/completion/velocity/burndown/monitoring/
  transparency endpoints plus CSV export.
- 2026-11-24 — **Dashboard and reports web**: role-aware home widgets, reports hub, time report,
  Recharts velocity/burndown with data tables, and monitoring heatmap with small-group suppression.
- 2026-11-24 — **Onboarding checklist** on the dashboard.
- 2026-11-24 — **Worklog service**: server-authoritative timer, pause/resume, idle segments,
  manual entries with a 24 h edit window, idempotent offline sync, weekly timesheet aggregation and
  CSV exports via signed URLs.
- 2026-11-24 — **Monitoring service**: device registration and remote commands, monitoring
  sessions/heartbeats, encrypted screenshot ingest, pending/visible privacy window, deletion with
  tombstone and audit, manager gallery with team scope, personal transparency log, promotion and
  retention jobs.
- 2026-11-24 — **Time & privacy web screens**: timesheet week grid with manual entry/export,
  "My screenshots" with countdown and delete, manager monitoring gallery with tombstones, and the
  personal transparency log.
- 2026-11-23 — **Assignment notifications**: Task emits `item.assigned`; IAM stores idempotent
  notifications and exposes list/mark-read/read-all; the web header bell shows unread counts.
- 2026-11-23 — **Digest-safe assignment email template** with batch rendering and escaped content.
- 2026-11-23 — **Shared component library**: DataTable, Drawer, KanbanColumn, StatusBadge,
  PriorityBadge, UserPill and EmptyState, documented with live examples on `/design`.
- 2026-11-23 — **Screen states**: route-level loading skeletons and error boundaries for projects,
  project surfaces and teams; permission-aware "project not available" pages and inline alerts for
  partial data failures.
- 2026-11-23 — **Backlog interactions**: grouping by status/priority/sprint, inline title,
  priority, estimate, assignee and sprint edits, bulk selection with priority/sprint/assignee/
  delete actions, and keyboard navigation (arrows, space, E).
- 2026-11-23 — **Soft delete** endpoint for backlog items (`DELETE /tasks/backlog/{id}`).
- 2026-11-23 — **Assignee validation**: assignments require an active IAM user and, for
  team-scoped projects, membership in a linked team; outsiders get
  `422 assignee_not_eligible`.
- 2026-11-23 — **IAM user lookup** (`POST /internal/users/lookup`): batch, tenant-scoped
  summaries for service-to-service validation.
- 2026-11-23 — **Team membership events** invalidate the Task access cache; membership changes
  apply in seconds instead of waiting for the 60 s TTL.
- 2026-11-23 — **Project access enforcement**: projects with linked teams are visible only to
  members of those teams; managers/admins keep access; denied requests return `404`. Team
  membership is cached for 60 s, project mappings apply immediately.
- 2026-11-23 — **Project team selector** in project settings; saves the task-service mapping.
- 2026-11-23 — **Project-team mapping**: `GET/PUT /tasks/projects/{id}/teams`, verified end to end.
- 2026-11-23 — **Attachment UI**: item drawer lists attachments, uploads via presigned PUT and opens
  time-limited download links.
- 2026-11-23 — **Task attachments**: presigned S3/MinIO upload, confirmation,
  listing and time-limited download links, with MIME and size validation.
- 2026-11-23 — **Team events**: `team.created`, `team.member_added` and
  `team.member_removed` published through the outbox.
- 2026-11-23 — **Task events**: project/item/sprint events written through the outbox and
  published to Redis Streams; verified `item.created` on the stream.
- 2026-11-23 — **Project settings and sprint completion**: edit name/dates/description,
  archive a project, and complete an active sprint with carry-over.
- 2026-11-23 — **Tenant isolation at the database**: PostgreSQL RLS on Task/Team tables with
  a tenant-bound session role and per-transaction `app.tenant_id`; M1 is now 34/34.
- 2026-11-23 — **Backlog filters and inline priority editing** with optimistic rollback.
- 2026-11-23 — **Sprint planning and teams admin**: create a sprint, move items between
  backlog and sprint scope, start the sprint, and create/list teams with member counts.
- 2026-11-23 — **Interactive board**: HTML5 drag-and-drop between statuses with optimistic
  updates and rollback, plus an item drawer with description, status moves and comments.
- 2026-11-23 — **Web planning views**: projects list with create, sprint board (read-only) and
  backlog table; nav entry enabled. Seed now creates a team, project, five items and an active
  sprint.
- 2026-11-23 — **Task service**: projects, backlog items with per-project keys, integer
  ranking, status transitions with history, single assignee, comments, sprint create/start/
  complete with carry-over, board and backlog endpoints, internal item lookup.
- 2026-11-23 — **M2 started**: Team service with teams, membership, lead management,
  internal membership lookup for the Task service, RBAC and migrations.
- 2026-11-22 — Added `docs/SETUP_GUIDE.md` (local setup, Google sign-in, CAPTCHA, GitHub settings).
- 2026-11-22 — **M1 final slice**: Google Identity Services ID-token login with invitation-first
  provisioning, invitation duplicate-collapse and resend, optional Turnstile CAPTCHA on auth,
  avatar presign/confirm/read through object storage, and custom role CRUD.
- 2026-11-21 — **M1 completion slice**: transactional outbox + Redis relay (IAM and Core),
  seat-limit enforcement against the tenant plan, password reset with single-use tokens, session
  list/revoke/logout-all, roles matrix and tenant settings/modules admin screens, and silent token
  refresh in the web middleware.
- 2026-11-21 — **M1 identity slice**: IAM schema + migrations, Argon2id credentials, RS256
  access tokens with JWKS, rotating refresh tokens with reuse detection, append-only audit log,
  system roles and the full permission catalogue, invitations with email delivery, and the
  tenant provisioning/bootstrap endpoints.
- 2026-11-21 — **Core tenancy**: tenant schema + migrations, plans, tenant settings, application
  registry, module enablement and the operator provisioning endpoint.
- 2026-11-21 — **Gateway auth**: ForwardAuth to IAM with public auth routes, protected API
  routes and identity header injection.
- 2026-11-21 — **Web auth**: httpOnly cookie BFF, login page, invitation acceptance, admin users
  table with invite form and sign-out.
- 2026-11-21 — `scripts/seed.py` demo tenant/users and `scripts/smoke-auth.py` end-to-end check.

- 2026-11-21 — **M0 foundations**: 15 component repositories created and registered as git
  submodules; Docker Compose stack (Postgres, Redis, object storage, Mailpit, Traefik, 9 services,
  web) verified end to end; Prometheus/Grafana profile with a platform dashboard.
- 2026-11-21 — `neatsprint-contracts` v0.1.0: common OpenAPI components, IAM/Core contracts,
  AsyncAPI event catalogue, Spectral lint.
- 2026-11-21 — `neatsprint-lib` v0.1.1: settings, JSON logging, RFC 7807 errors, request context,
  health/readiness/metrics, async SQLAlchemy primitives, UUIDv7 helpers, tenant-scoped repository.
- 2026-11-21 — `neatsprint-apigw`: Traefik routing, security headers, CORS, rate limits,
  ForwardAuth definition.
- 2026-11-21 — Service template + nine service skeletons (FastAPI, health endpoints, tests,
  Dockerfiles, per-repo CI calling the platform reusable workflow).
- 2026-11-21 — `neatsprint-web`: Next.js 15 shell, design tokens, theme toggle, API client,
  Vitest suite and standalone Docker build.
- 2026-11-21 — Orchestrator automation: bootstrap scripts, Makefile, reusable CI workflows,
  pre-commit, Dependabot, runbook skeleton.

### Fixed

- 2026-12-11 - **Unreleased**: every page was stuck on "Loading…" in the Next 16 production build.
  The route-level `src/app/loading.tsx` fallback never resolves with the standalone build - the same
  regression `v1.0.2` fixed by removing it, reintroduced in `IMP-T19`. Removed again, with the reason
  recorded in `UI_UX_DESIGN.md` and `RETROSPECTIVE.md`. Web `b1a2672`.
- 2026-12-10 - **Unreleased**: the mobile smoke flow could not drive the app on a real phone. The
  keyboard covered "Sign in", so the tap pressed a key; and `text: Home` matched Android's system
  home button (`com.android.systemui:id/home`), which backgrounded the app mid-flow. Fixed with
  `hideKeyboard` and test ids on the tabs and the sign-out button; the flow now completes 19/19
  steps on hardware (mobile `f805c28`).
- 2026-12-10 - **Unreleased**: the timer stop flow lost track of a real desktop stop. The agent's
  command poll runs every 20 seconds, so acknowledgements take up to ~21 seconds, while the card
  gave up after 20 and then kept showing "Ask again" — including for the next timer, because the
  state was not tied to the session. Stop is now a per-session state machine (`lib/timer.ts`):
  sending → waiting (20 s) → slow (still watching) → failed at 45 s, resets automatically when a
  different timer starts, and "Timer stopped." clears after six seconds. Mobile `0bf4956`.
- 2026-12-10 - **Unreleased**: timer ownership and the one-desktop rule (`P2-T11` follow-up).
  Desktop sessions were stored without a `device_id` (the agent signs with `X-Device-ID` and a
  `did` token, but `/work/start` only read the body), so the phone showed "On the web app" and
  remote stop answered `no_device`. Start now uses the authenticated device, rejects a body device
  that contradicts it, and verifies the device belongs to the caller in Monitoring; Monitoring's
  internal command endpoint also requires the device's own `user_id`. A start from a **second
  desktop** answers `409 session_on_other_device` and leaves the first timer running instead of
  silently taking it over; only a same-device retry keeps `session_exists`. Worklog `340b8bb`,
  monitoring `a9e1629`, desktop `caeafa6`.
- 2026-12-10 - **Unreleased**: the timer card's stop poll restarted on every 2-second refetch
  (the effect depended on the session object, whose identity changes each fetch), so the attempt
  counter never reached 10 and "Your desktop is offline" never appeared after **Stop timer**. The
  effect now keys on the session id. Found on the first physical-device preview build; mobile
  `8e8c375`.
- 2026-12-10 - **Unreleased**: the first Android preview build could not reach the local gateway
  ("Cannot reach NeatSprint") because release manifests block cleartext traffic by default. The
  Expo config is now dynamic (`app.config.js`): the `preview` profile opts into cleartext with
  `EXPO_PUBLIC_ALLOW_HTTP=1` and the local manifest plugin `plugins/with-cleartext.js` (SDK 58 has
  no app-config key for `usesCleartextTraffic`), while production keeps Android's secure default and
  must use an HTTPS API. Mobile `9f8f24c`.
- 2026-12-09 - **Unreleased**: platform CI drift. The published IAM OpenAPI contract was last
  generated before the Phase 2 IAM work, so `platform-ci` failed on `openapi/iam.yaml`. It is
  regenerated from `app.openapi()` (58 public paths, including MFA, API keys, webhooks, notification
  preferences and push tokens); no hand edits. The GitHub repository E2E test also asserted the
  repository name page-wide, which became ambiguous once the success toast showed the same text; the
  assertion and removal check are now scoped to the linked-repository row. Contracts `de22d5d`, web
  `938aa54`.
- 2026-12-07 - **Unreleased**: two defects found by the `IMP-T21` live-stack checks. (1) The
  idle-review migration tried to add a foreign key from `idle_segments.entry_id` to
  `time_entries(id)`, but `time_entries` is RANGE-partitioned and its key is
  `(id, started_at)`, so PostgreSQL rejected it and the worklog restart-looped. The FK is
  dropped; entry linkage is enforced by the application and `ix_idle_entry`, and the caveat is
  documented in `DATA_MODEL.md`. (2) `/work/timesheet`, `/work/entries` and `/work/export`
  only bound `?user_id=`, while the web timesheet and docs send `?user=`; both names are now
  accepted, with a route-contract regression test (`test_user_scope_query.py`). (3) The timesheet
  printed the stored `comment` marker, which the server formats in UTC, so a user outside UTC saw
  `IDLE at 13:10` next to local 18:40 times; the web now renders the marker from
  `segment.started_at` in the viewer's timezone (`web 6c43f41`).
- 2026-12-07 - **Unreleased**: stopping the timer in an agent installed before the idle update
  failed with “table pending_worklogs has no column named idle_seconds” — the local schema
  version was never bumped, so the idle-column migration never ran. `SCHEMA_VERSION` is now 3,
  fresh stores create the columns directly, and a regression test upgrades a v2 store
  (`desktop efc06f2`).
- 2026-12-07 - **Unreleased**: the Users header repeated “Sign out”, which already lives in the
  account menu; the duplicate is removed and “Invite user” is the only, right-aligned header
  action (`web 90c1359`).
- 2026-12-07 - **Unreleased**: on the backlog screen the “New item” action sat between the search
  and filters; search/filters/saved views now form a left group and the item count plus
  “New item” sit right-aligned (`web f298df1`).
- 2026-12-03 - **Unreleased**: a timer that started and stopped while the agent was fully offline
  was dropped on reconnect: `/work/stop` reported no active session, which the agent treated as
  success and deleted the queued entry. The stop result now distinguishes "session stopped" from
  "no session", and the entry stays queued for `/work/sync` (`c8d65c2`).
- 2026-12-02 - **Unreleased**: the Agent status card showed a timer state captured once at
  startup (for example "Paused" after resuming); it now follows the live timer (`0f8c031`).
- 2026-12-02 - **Unreleased**: removed the duplicate paused banner; the sticky top timer shows
  "Paused · not recording" in amber with Resume and Stop and queue (`9a128c0`).
- 2026-12-02 - **Unreleased**: the taskbar icon stayed on the paused badge after resuming because
  the window icon was cleared with a null handle; the indicator now sets an explicit normal icon
  (embedded `icon.ico`) on resume and the tray uses explicit normal/paused assets (`d5e4eb3`).
- 2026-12-02 - **Unreleased**: the desktop agent's taskbar/tray icon looked smaller than other
  apps; the icon set is regenerated from the 1024 px artwork with the transparent margin trimmed,
  so the Windows 32x32 icon and the ICO frames fill their slot (`638d472`).
- 2026-12-02 - **Unreleased**: the desktop agent's "Hide to tray" button was silently denied by the
  Tauri window capability; `core:window:allow-hide` (plus show/unminimize/set-focus for the tray)
  is now granted and a failure is surfaced instead of ignored (`07fe501`).
- 2026-12-02 - **Unreleased**: the desktop agent's primary buttons (browser sign-in, connect and
  start timer) went blank on hover because the generic hover rule replaced the indigo background
  with the page colour while the label stayed white; they now use a dedicated hover colour
  (`8034085`).
- 2026-12-01 - **Unreleased**: the desktop agent now stores the signed-in account email with the
  session and shows it under "This device" for both password and browser sign-in, including after
  a restart; it is cleared on sign-out and revoke (`25d1be3`).
- 2026-12-01 - **Unreleased**: starting the timer on a `TODO` task now moves it to
  `IN_PROGRESS` (server-side and in the agent cache). It only applies to `TODO`, is best effort
  when offline or without permission, and `timer_start` while already running no longer opens a
  second server session (`bd4f9d8`).
- 2026-12-01 — **Unreleased**: `neatsprint-contracts/openapi/iam.yaml` is now generated from the
  IAM FastAPI app (38 public paths, typed request bodies, bearer scheme, RFC 7807 `default`
  response) instead of the M0 placeholder, and platform CI fails when the committed contract drifts
  from the code.
- 2026-12-01 - **Unreleased**: the desktop agent kept the previous account's assignments in its
  local cache after signing in with another account (Olivia's `AUTH-1`/`AUTH-3` stayed next to
  Laksiri's tasks). Pulls now replace the cache transactionally, sign-out clears it and sign-in
  purges it before pulling the new user's tasks (`4850821`).
- 2026-12-01 - **Unreleased**: the desktop agent kept showing the last push error after a
  successful sync, so it looked offline after reconnecting (visible right after browser sign-in).
  A completed cycle now clears the stored error and pull failures are recorded too (`8de5a54`,
  regression test `clearing_the_error_resets_the_status`).
- 2026-12-01 — **Unreleased**: a suspended or revoked device could be re-activated by registering
  again with the same key, which cleared the revocation and any pending wipe. Registration now
  refuses both (`403 device_revoked` / `403 device_suspended`) and preserves a pending wipe
  (`291730a`).
- 2026-12-01 — **Unreleased**: a Monitoring outage surfaced as `500 internal_error` from the
  device-proof lookup; it now returns `503 device_lookup_failed` (`07ba74b`).

### Docs

- 2026-12-03 — Added `docs/DESKTOP_AGENT_DEBUG.md`: local stack, `tauri dev` and debug binary,
  environment variables, WebView2 CDP/DevTools, log locations, local state/reset, debug recipes
  (offline, paused indicator, capture, browser sign-in, account switch) and dev troubleshooting.
  Refreshed the desktop README status and debug sections.
- 2026-11-21 — Published the refined documentation set in `docs/`:
  `SCOPE`, `MASTER_PLAN`, `DEVELOPMENT_PLAN`, `TEST_PLAN`, `ARCHITECTURE`, `DATA_MODEL`,
  `API_SPEC`, `SECURITY`, `UI_UX_DESIGN`, `DEVOPS`, `REPOSITORIES`, `DECISIONS`, `GLOSSARY`,
  `CONTRIBUTING`, and this index.
- 2026-11-21 — Added `AGENTS.md` (agent operating guide) and rewrote the root `README.md`.
- 2026-11-21 — Recorded ADR-001…ADR-017, including corrections to contradictory reference
  documents (encryption model, privacy window authority, reporting architecture, device binding).
- 2026-11-21 — Defined the 15 component repositories and the submodule workflow in
  `docs/REPOSITORIES.md`.
- 2026-11-21 — Added ADR-018 (runtime language policy: Python services, Next.js as UI/BFF only,
  Rust for CPU-bound components) in response to the backend-runtime question.
- 2026-11-21 — Clarified ADR-012: a tenant has many users; each account belongs to one tenant with a
  globally unique email. Updated scope, data model, API, security, plans and tests accordingly.

### Changed

- 2026-12-08 - **Unreleased**: new brand mark. The neon brain is replaced by a white **NS
  monogram** (the N is a forward play/arrow) on a deep-navy circuit tile
  (`reference/neatsprint-logo-new.jpg`). The web app uses it for the favicon
  (`src/app/icon.png`), the app-shell mark and the sign-in panel; the desktop window icons and the
  tray paused badge are regenerated from the same master, so web and desktop no longer drift. The
  sign-in panel is now a horizontal lockup: 88 px tile with "NeatSprint" (46 px) and
  "AI-POWERED ENTERPRISE AGILE" to its right, the wordmark sized to match the tagline width.
  Derived files come from `scripts/brand_assets.py` (`UI_UX_DESIGN.md` §2.1).
- 2026-12-07 - **Unreleased**: an **approved** idle segment now locks its owner note (`IMP-T21`,
  ADR-025; worklog `167e2da`, web `a877401`). `PATCH /work/idle/{id}` returns
  `409 idle_note_locked` for every caller, including `work:log:edit_any`; the timesheet shows the
  note read-only with a "locked after approval" hint. A supervisor resets the segment to `PENDING`
  to reopen it, then re-approves. Pending and rejected notes stay editable. The Playwright journey
  and the live-stack checks assert the lock and the reopen-after-reset path.
- 2026-11-21 — Removed the `minio-init` container; the object-storage image now creates the
  default bucket on first start (`MINIO_DEFAULT_BUCKETS`). One fewer one-shot container.
- 2026-11-21 — Reset the reference roadmap's misleading pre-ticked MVP items; progress now lives
  in `docs/MASTER_PLAN.md` and `docs/DEVELOPMENT_PLAN.md`.

---

## Release History

| Version | Date | Notes |
| :--- | :--- | :--- |
| — | — | No releases yet. `v1.0.0` is the MVP release (milestone M5). |
