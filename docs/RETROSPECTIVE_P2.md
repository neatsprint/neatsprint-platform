# Phase 2 Retrospective and Phase 3 Kickoff (`P2-T22`)

> **Status**: draft for review · **Owner**: OpenCade · **Date**: 2026-12-11
> Covers `P2-T01…P2-T24` (chat, mobile, notifications, integrations, release pipelines,
> acceptance). Companion to the M0–M5 retrospective in `RETROSPECTIVE.md`; per-feature evidence
> stays in `DEVELOPMENT_PLAN.md`, `TEST_PLAN.md` and `P2_ACCEPTANCE.md`.

## 1. What shipped

| Group | Tasks | State |
| :--- | :--- | :--- |
| Chat | `P2-T01…T06` (schema, channels, messages, WebSocket, presence/client type, daily scrum) | Done |
| Notifications | `P2-T07`, `P2-T17` (service extraction, preferences UI) | Done |
| Mobile | `P2-T08…T11`, `P2-T13` (auth/biometrics, assigned work, status + manual time + offline queue, chat/push/deep links, remote timer stop, release pipelines) | Done |
| Integrations | `P2-T12`, `P2-T14` (GitHub linking, API keys + outbound webhooks) | Done |
| Hardening | `P2-T15`, `P2-T16`, `P2-T19` (chat fan-out benchmark, moderation, security review) | Done |
| Docs | `P2-T18` (chat, mobile, integrations guides) | Done |
| Admin | `P2-T23` (invitations, enable/disable, roles) | Done |
| Acceptance | `P2-T21` (matrix + device checklist + Maestro run) | Checks pass; 3 rows blocked |
| Retrospective | `P2-T22` | This document |
| Owner-gated | `P2-T20` (store submissions), `P2-T24` (Google sign-in) | Blocked on accounts |

20 of 24 tasks are closed and accepted, one is accepted with recorded blockers, three wait on
provisioning only Laksiri can do.

## 2. Delivery numbers (2026-12-05 → 2026-12-11)

| Repo | Commits | Notes |
| :--- | ---: | :--- |
| `neatsprint-web` | 30 | chat UI, notifications preferences, admin maintenance, GitHub settings |
| `neatsprint-mobile` | 14 | new Expo client, EAS pipelines, timer card, smoke test ids |
| `neatsprint-desktop` | 11 | remote `STOP_TIMER`, idle segments v4, other-device refusal |
| `neatsprint-iam` | 10 | push registry, API keys, webhooks, notification events |
| `neatsprint-worklog` | 9 | timer ownership, remote stop, idle review |
| `neatsprint-apigw` | 6 | chat socket and public webhook routes |
| `neatsprint-chat` | 5 | service, scrum job, moderation |
| `neatsprint-task` | 5 | links, mention hooks |
| `neatsprint-core` | 3 | notification fan-out |
| `neatsprint-monitoring` | 2 | device commands, owner checks |
| `neatsprint-contracts` / `team` / `reports` | 1 / 0 / 0 | contract updates only |

Seven EAS preview builds were produced, four installed on the physical phone. Every closed task
carries a live-assertion count, a test count and clean lint/type/format output; `platform-ci` and
`e2e` stayed green on every push.

## 3. What worked

1. **ADRs before code.** Twelve decisions (`ADR-025…ADR-041`) were written before implementation, and
   three of them were amended later with the field evidence rather than quietly contradicted
   (ADR-040 twice, ADR-037 for the queue). The amendments are why the timer rules are now correct.
2. **Live assertions instead of mocks.** Each task verified against the running stack (201/409/422
   shapes, deduped commands, row counts) and cleaned up its rows afterwards. This caught defects
   unit tests could not.
3. **Vertical slices.** Every mobile task ended in something usable on the phone, which is how the
   missing `device_id`, the stop-poll reset and the cleartext block surfaced early.
4. **Evidence tables in the plan.** Reading `DEVELOPMENT_PLAN.md` alone tells you what is proven and
   how, without archaeology in commits.
5. **Physical-device verification for mobile.** The emulator pass was necessary but not sufficient;
   the phone found release-only problems three times.

## 4. What hurt, and the rule adopted

| Incident | Root cause | Rule now |
| :--- | :--- | :--- |
| Release APK blocked cleartext to the gateway | Expo SDK 58 dropped the `android.usesCleartextTraffic` config key; only Expo Go had ever been used | Verify a **release/preview build**, not Expo Go, for anything network-related; keep HTTP opt-in behind `EXPO_PUBLIC_ALLOW_HTTP` |
| Phone showed "On the web app" for real desktop sessions | `/work/start` read the body `device_id`; the agent only signs `X-Device-ID` and never sends one | Identity comes from the **authenticated principal**, never a body claim; a second desktop gets `409 session_on_other_device` |
| Phone said "Stop sent" then "Ask again" while the desktop did stop | The card gave up after 20 s; the agent polls commands every 20 s | Derive client timeouts from the **remote cadence** (2× poll + slack); make the state machine **pure and per-session** so it cannot leak into the next timer |
| `STOP_TIMER` could be queued on another user's device | The internal endpoint trusted tenant only | Internal commands require the device's **own `user_id`**; ownership is checked in the write path, not the UI |
| Maestro tapped Android's system home button | `text: Home` matched both the tab label and `com.android.systemui:id/home` | Address UI in flows by **test id**; add ids as part of the feature, not the test |
| Maestro's "Sign in" tap did nothing | The IME covered the button | `hideKeyboard` before primary actions; device-size realities belong in the flow |
| Timer card kept "Timer stopped." forever | Component state was not cleared | Every transient state gets an explicit **expiry**, not a hope |

## 5. Knowledge and hygiene debt carried into P3

- `docs/UAT.md` still reads as the MVP script; P2 acceptance lives in `P2_ACCEPTANCE.md`. Decide
  whether to merge them at P3 close.
- The admin/desktop/phone split means three manual checklists. The mobile one is now automated
  (Maestro); desktop and admin remain manual.
- `P2-T12` shipped repository webhooks; the GitHub App installation flow and installation tokens are
  still deferred, so multi-repo tenants need one webhook per repository.
- Push delivery is registered and routed but never delivered end-to-end (no Firebase project), so
  `PUSH_ENABLED` remains untested in production shape.
- The store listings, screenshots and privacy answers exist as drafts with placeholders
  (`services/neatsprint-mobile/store/`); brand assets still need generating from the masters.

## 6. Phase 3 kickoff

P3 is the Intelligence phase: an AI service that answers questions over permitted project data,
drafts work, and audits everything, plus the enterprise and commercial blocks. The backlog is
`P3-T01…P3-T15`.

### Proposed waves

| Wave | Tasks | Why this order |
| :--- | :--- | :--- |
| **Safety rails first** | `P3-T01` service + provider adapter + prompt registry, `P3-T04` on-behalf-of auth, `P3-T09` audit log, `P3-T10` PII scrubbing + zero-retention, `P3-T11` quotas/cost/kill switch | Nothing user-facing ships before the AI cannot exceed the caller's permissions and every call is auditable and capped |
| **Core value** | `P3-T02` pgvector + embeddings, `P3-T08` deletion hooks, `P3-T03` permission-filtered retrieval, `P3-T05` `POST /ai/ask` with SSE + citations, `P3-T06` summaries/standup drafts, `P3-T07` confirmation-gated backlog assistant | `T08` must land with `T02`, or deletions leave stale vectors; `T05` needs `T03` + `T09` |
| **Commercial and enterprise** | `P3-T13` custom role builder, `P3-T14` legal hold + SIEM export, `P3-T15` Stripe billing | Customer-driven; can slip without blocking the AI core |
| **Deferred** | `P3-T12` voice push-to-talk | Highest uncertainty and mobile cost; only after `T05` proves latency and spend |

### Decisions needed before `P3-T01` starts

1. **First provider.** The adapter abstracts OpenAI/Anthropic/Gemini, but the first integration needs
   a key and a spend ceiling. Which provider, and which data-processing terms (zero retention, no
   training) do we accept? This is a vendor choice and is recorded in `DECISIONS.md`.
2. **Embedding model and dimension.** Drives the `pgvector` schema in `P3-T02`; changing it later
   means re-embedding every permitted text row.
3. **Quota defaults and kill switch.** Per-tenant monthly token caps, and whether the kill switch is
   global, per tenant, or both.
4. **Sequencing against launch.** Does P3 start before the store submission (`P2-T20`) and legal
   review complete, or after? AI features must not appear in a store build the privacy policy does
   not describe.
5. **Billing timing.** `ADR-015` keeps manual billing in the MVP; confirm Stripe (`P3-T15`) is really
   P3 and not a post-launch item.
6. **Enterprise scope.** Legal hold + SIEM (`P3-T14`) is customer-driven — is there a design partner
   asking for it, or does it trail?

### Risks carried in (from `MASTER_PLAN.md`)

- `R-09` LLM cost and latency: mitigated by the adapter, caching, per-tenant quotas and streaming.
- `R-10` key management: provider keys must live in KMS/secret storage with rotation; no keys on
  disk, ever, in any client.
- Prompt-injection and PII leakage are new attack surface; `P3-T10` and `P3-T09` are gates, not
  follow-ups.

## 7. Asks for Laksiri

- Answer the six kickoff questions above (or delegate defaults), so `P3-T01` can start on solid
  ground.
- Decide whether `P2-T21` closes now with the three blocked rows as documented waivers, or stays open
  until the store build and push delivery can run.
- Decide whether P2 store submission (`P2-T20`) or P3 kickoff comes first; both are ready to move.
