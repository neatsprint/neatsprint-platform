# NeatSprint Documentation

This directory contains the public documentation for users, operators and contributors.

> **Design documents are contributor-only.** Project scope, architecture, data model, delivery
> plans, decisions (ADRs), security/design specifications, test plan and the owner/AI conversation
> log live in the private [`neatsprint/neatsprint-docs`](https://github.com/neatsprint/neatsprint-docs)
> repository. Access to project scope and design documents is provided to contributors. See
> [Access to design documents](#access-to-design-documents) below.

The original input architecture set lives in [`../documents/`](../documents) and is kept as
read-only reference. The public product roadmap and website source are maintained in the private
`neatsprint-website` repository and published at [neatsprint.com](https://neatsprint.com). The
blog source is maintained in the private `neatsprint-blogs` repository and published at
[blog.neatsprint.com](https://blog.neatsprint.com). Owner-only operational utilities (agent
isolation, cleanup/restore, scoped AWS deploy and EC2 dev-host scripts) live in the separate
private `neatsprint-utilities` repository and are not needed for public use or contribution.

---

## Public documentation

| Document | Read it for |
| :--- | :--- |
| [`SETUP_GUIDE.md`](SETUP_GUIDE.md) | Local setup, Google OAuth, GitHub and operator checklist |
| [`RUNBOOKS.md`](RUNBOOKS.md) | Environment lifecycle, deployment and operational procedures |
| [`API_REFERENCE.md`](API_REFERENCE.md) | Merged OpenAPI 3.1 reference ([`api.html`](api.html), [`openapi.json`](openapi.json)) |
| [`CHAT_GUIDE.md`](CHAT_GUIDE.md) | Team chat, presence, daily scrum and moderation |
| [`INTEGRATIONS_GUIDE.md`](INTEGRATIONS_GUIDE.md) | GitHub linking, API keys and outbound webhooks |
| [`DESKTOP_AGENT_SETUP.md`](DESKTOP_AGENT_SETUP.md) | Building and running the desktop agent |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | Branching, standards, PR checklist and contributor rules |
| [`CHANGELOG.md`](CHANGELOG.md) | Delivered changes |
| [`RELEASE_NOTES.md`](RELEASE_NOTES.md) | Release history and current release notes |
| [`SBOM.md`](SBOM.md) | Container scan results and CycloneDX SBOM index ([`sbom/`](sbom/)) |
| [`SBOM_UNFIXED.md`](SBOM_UNFIXED.md) | Known unfixed base-image advisories |

For the product overview, quick start and demo credentials, start at the
[repository README](../README.md).

---

## Access to design documents

The authoritative design set is **not** stored in this public repository. It is kept in the
private `neatsprint-docs` repository:

- **Repository:** `neatsprint/neatsprint-docs` (private, contributors only)
- **Platform submodule path:** `services/neatsprint-docs` (optional; skipped by default for
  public clones)
- **Design documents start at:** `services/neatsprint-docs/README.md`
- **Conversation log:** `services/neatsprint-docs/agent/conversation.md` (was previously
  `agent/conversation.md` in this repository)

What lives there: `SCOPE.md`, `ARCHITECTURE.md`, `DATA_MODEL.md`, `API_SPEC.md`, `SECURITY.md`,
`UI_UX_DESIGN.md`, `DEVOPS.md`, `REPOSITORIES.md`, `DECISIONS.md`, `GLOSSARY.md`, `MASTER_PLAN.md`,
`DEVELOPMENT_PLAN.md`, `TEST_PLAN.md`, planning/review/evidence documents and the conversation log.

Contributors with access can initialize the private submodules from the platform repository root:

```bash
git -c submodule.services/neatsprint-docs.update=checkout \
    -c submodule.services/neatsprint-website.update=checkout \
    -c submodule.services/neatsprint-blogs.update=checkout \
    submodule update --init services/neatsprint-docs services/neatsprint-website services/neatsprint-blogs
```

To request contributor access, contact the NeatSprint maintainers.

---

## Conventions for internal design docs

The design documents are maintained in `neatsprint-docs`; use that repository's
[`README.md`](https://github.com/neatsprint/neatsprint-docs/blob/main/README.md) as the index.
Public documentation changes go through normal pull requests here.
