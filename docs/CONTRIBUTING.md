# Contributing to NeatSprint

> **Status**: Active · **Last updated**: 2026-11-21
> **Audience**: Laksiri, AI agents, and any future contributor

---

## 1. Before You Start

1. Read `AGENTS.md` (process) and `services/neatsprint-docs/SCOPE.md` (what matters).
2. Find the next unchecked task in `services/neatsprint-docs/DEVELOPMENT_PLAN.md`.
3. Check `services/neatsprint-docs/DECISIONS.md` for settled choices — do not reopen them silently.
4. For anything security-, privacy- or contract-related, read the relevant section of
   `services/neatsprint-docs/SECURITY.md` or `services/neatsprint-docs/API_SPEC.md` first.

Project scope and design documents are contributors-only in the private `neatsprint-docs`
repository. Public user docs remain in `docs/`. If you do not yet have access, contact the
maintainers; the public contribution rules in this file still apply.

---

## 2. Local Setup

```bash
git clone --recurse-submodules https://github.com/neatsprint/neatsprint-platform.git
cd neatsprint-platform
./scripts/bootstrap.ps1          # Windows (or ./scripts/bootstrap.sh)
docker compose up -d --build
```

Contributors with access to the private repos can initialize the design-docs, website and blog
submodules (skipped by default for public clones):

```bash
git -c submodule.services/neatsprint-docs.update=checkout \
    -c submodule.services/neatsprint-website.update=checkout \
    -c submodule.services/neatsprint-blogs.update=checkout \
    submodule update --init services/neatsprint-docs services/neatsprint-website services/neatsprint-blogs
```

- Web: <http://localhost:3000>
- API: <http://localhost:8000/api/v1>
- Traefik dashboard: <http://localhost:8089>
- MinIO console: <http://localhost:9001>
- Mailpit: <http://localhost:8025>
- Grafana (observability profile): <http://localhost:3001>

Demo credentials are printed by the seed script and documented in `services/README.md`.

### 2.1 Working in a service

```bash
cd services/neatsprint-iam
uv sync
uv run pytest
uv run ruff check .
uv run mypy src
```

### 2.2 Working on the web app

```bash
cd services/neatsprint-web
pnpm install
pnpm dev
pnpm lint && pnpm tsc --noEmit && pnpm test
```

---

## 3. Branching & Commits

- Branches: `feat/<area>-<slug>`, `fix/<area>-<slug>`, `chore/<slug>`, `docs/<slug>`.
- Conventional Commits, imperative, ≤ 72 chars in the subject.
- Reference the plan task: `feat(worklog): idempotent offline sync (M3-T05)`.
- Squash-merge to `main`. Never force-push `main` or a tag.
- One logical change per PR. Refactors and behaviour changes go in separate PRs.

Examples:

```text
feat(iam): rotate refresh tokens with reuse detection (M1-T08)
fix(monitoring): refuse manager access to pending screenshots (M3-T14)
docs(scope): clarify one-tenant-per-user assumption
chore(submodules): bump task to v0.4.2
```

---

## 4. Pull Request Checklist

`.github/PULL_REQUEST_TEMPLATE.md` is the default PR template. Complete its evidence section:

```markdown
## What
-

## Why
- Requirement: FR-.
- Task:

## How
-

## Evidence
- Commit: `<sha>`
- Required CI run: <link to green required workflow run>
- Independent check / live check: <command, URL, screenshot path or output>
- Changed tests or CI config: no / yes (explain why; owner review required)
- Security review: n/a, or tenant scope + permission check notes

## Risk
- Tenant isolation: scoped? yes/no
- Permission: required permission + test
- Migration: none / name
- Breaking change: no / yes (ADR)

## Checklist
- [ ] Unit tests for the change
- [ ] Integration / contract tests (if API or event changed)
- [ ] Docs updated and `docs/CHANGELOG.md` entry
- [ ] Required CI checks green; no red or skipped required check
- [ ] Agent-authored changes include the commit SHA and green CI run link as evidence
```

Reviewer focuses on: correctness, tenant scoping, permission enforcement, error codes, migration
safety, test quality, docs.

---

## 5. Coding Standards

### Python

- Ruff for lint + format, mypy strict on `src/`.
- Routers: validation + dependency wiring only. Domain logic in `core/`. SQL in `db/`.
- No f-strings in SQL. No ORM objects returned from routers — map to Pydantic schemas.
- Exceptions: raise typed domain errors that map to RFC 7807 problem details.
- Logging: structured, `logger.info("event", extra={...})`, no PII, no tokens.
- Time: inject a clock; never call `datetime.now()` inside domain logic.

### TypeScript

- `strict: true`, no `any` without a justifying comment, no non-null assertions in new code.
- Server state via TanStack Query; local UI state via Zustand. No global fetch wrappers duplicating
  the generated client.
- Components: small, typed props, no inline hex colours (use tokens), no business logic in render.
- Accessibility attributes are part of the definition of done, not a follow-up.

### SQL / Migrations

- Forward-only, descriptive names, no data manipulation in schema migrations.
- Add indexes with the query that needs them in the PR description.
- Never edit a merged migration.

### Contracts

- The OpenAPI/AsyncAPI change lands in `neatsprint-contracts` first.
- Additive changes only within `/api/v1`. Breaking changes need a major version and an ADR.
- Every error `code` is documented and tested.

---

## 6. Testing Requirements

| Change | Required tests |
| :--- | :--- |
| New endpoint | Unit + integration + authz matrix entry + isolation case |
| New domain rule | Unit tests including invalid paths |
| Bug fix | Regression test that fails without the fix |
| Schema change | Migration up test + repository test |
| UI screen | Component test + loading/empty/error states + axe |
| Security control | Negative test proving the bypass is blocked |

Run `make test` before pushing. CI is the authority; a red pipeline blocks merge.

---

## 7. Documentation Rules

- Behaviour change ⇒ update the matching public document in `docs/` or private design document in
  `services/neatsprint-docs/` in the **same PR** (private docs changes are committed to the
  `neatsprint-docs` repo and pinned here).
- New decision ⇒ ADR in `services/neatsprint-docs/DECISIONS.md` (context, decision, consequences,
  alternatives).
- New term ⇒ `services/neatsprint-docs/GLOSSARY.md`.
- New screen or component ⇒ `services/neatsprint-docs/UI_UX_DESIGN.md`.
- New endpoint ⇒ `services/neatsprint-docs/API_SPEC.md` (catalogue) and the contract repo.
- Tick checkboxes only when the Definition of Done is met.
- Keep `docs/CHANGELOG.md` current for user-visible changes.

---

## 8. Submodule Workflow

```bash
# after cloning (initializes public service submodules; private docs/website/blog are skipped)
git submodule update --init --recursive

# contributors with access: opt in to the private docs, website and blog submodules too
git -c submodule.services/neatsprint-docs.update=checkout \
    -c submodule.services/neatsprint-website.update=checkout \
    -c submodule.services/neatsprint-blogs.update=checkout \
    submodule update --init services/neatsprint-docs services/neatsprint-website services/neatsprint-blogs

# work
cd services/neatsprint-task
git switch -c feat/ranking
# ... commit, push, open PR, merge ...

# bump the pin from the orchestrator
cd ../..
git add services/neatsprint-task
git commit -m "chore(submodules): bump task to v0.5.0 (M2-T05)"
```

Rules:

- Push the submodule commit before bumping the pin.
- Never leave a dirty submodule when committing the orchestrator.
- `git submodule foreach` is your friend for bulk status checks.

---

## 9. Environment & Secrets

- Copy `.env.example` to `.env`; never commit `.env`.
- Local dev keys are generated by `scripts/bootstrap` and are obviously non-production.
- Shared environments receive secrets from the secret manager only.
- If you suspect a secret was committed: rotate it first, then remove it from history.

---

## 10. Security & Privacy Rules for Contributors

**Never**:

- Add silent capture, hidden processes, or disable the recording indicator.
- Log screenshots, tokens, passwords, or PII.
- Query without a tenant scope.
- Return `403` for a foreign-tenant ID (return `404`).
- Ship an endpoint without a declared permission.
- Add analytics or third-party scripts that see tenant data.
- Keep a deleted blob or derived embedding "just in case".

**Always**:

- Treat deletion as irreversible.
- Ask "who can see this?" before adding a field to an API response.
- Prefer 404 for existence privacy.
- Add a test for the negative path.
- Record a decision when you deviate.

---

## 11. Reporting a Security Issue

Do not open a public issue. Contact the maintainers privately, or use GitHub private vulnerability
reporting. Expect acknowledgement within 48 hours. Do not test against production tenants without
written permission. The detailed security policy is in the contributor design docs
(`services/neatsprint-docs/SECURITY.md`).

---

## 12. Licence

Contributions are accepted under **AGPLv3**. By opening a PR you confirm you have the right to
submit the code under that licence. Do not copy code with incompatible licensing.

---

## 13. Required Improvements (Post-v1.0.2 Review)

- [ ] **IMP-CNT-01 (Web package manager & scripts — §2.2)**: Update §2.2 from `pnpm` to `npm`
  (`npm ci`, `npm run dev`, `npm run typecheck`, `npm test`, `npm run build`) and add an
  `npm run lint` script to `services/neatsprint-web/package.json` (`IMP-T09`).
- [ ] **IMP-CNT-02 (Demo credentials reference — §2)**: Update §2 line 34 to reference `README.md`
  and `docs/SETUP_GUIDE.md` §1.4 (`services/README.md` documents submodule workflow, not credentials).
- [ ] **IMP-CNT-03 (Pre-commit & branch protection parity)**: Apply the `neatsprint-iam` branch
  protection ruleset across all remaining component repositories so direct pushes to `main` are
  uniformly blocked.

---

**End of Contributing Guide**
