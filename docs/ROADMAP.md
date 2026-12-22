# NeatSprint Roadmap

<!-- Public roadmap copy for the NeatSprint website. Dates are targets, not guarantees; update as work lands. -->

Where NeatSprint is today and what we are building next. NeatSprint is an open-source,
privacy-first workspace for agile teams - planning, time, collaboration and transparent work
tracking in one place. We ship in the open and update this roadmap as milestones land.

**Last updated:** December 2026

## Available now

- **Workspace and access:** multi-tenant workspaces, invitations, role-based permissions,
  profile and avatar, password management and TOTP multi-factor authentication.
- **Agile planning:** projects, backlog, sprints, board, teams and item comments.
- **Time tracking:** desktop and web timers, manual time, timesheets, idle detection and
  review/approval, CSV and PDF exports.
- **Desktop agent (Windows, early builds):** offline-capable timer and sync, idle detection,
  task switching, personal capture review and signed server sync.
- **Privacy-first monitoring:** screenshots only while the timer runs, a visible capture
  indicator, personal review, permanent deletion with tombstones, tamper-evident audit
  receipts, and optional administrator-approved managed devices.
- **Reports and administration:** dashboards, time and productivity reports, audit log,
  user/role administration and tenant settings.
- **Team collaboration:** project team chat, daily scrum posts, in-app and email
  notifications with per-user preferences.
- **Integrations:** GitHub commit/PR linking with item status sync, API keys and outbound
  webhooks.
- **Neat AI assistant (beta):** permission-aware questions with citations, weekly work
  summaries, standup drafts, backlog item drafts with confirmation, and tenant-level usage
  and audit controls.
- **Mobile preview (beta, Android):** sign-in with biometrics, assigned work, manual time
  with an encrypted offline queue, team chat, notifications and remote desktop timer stop.

## December 2026 - January 2027 - Website launch

*Give NeatSprint a public home on the web.*

- Launch the NeatSprint website at `neatsprint.com`.

## Q1 2027 (January - March) - Mobile foundations and team workflows

*Make mobile access production-ready and give teams finer control over roles and email.*

- Enable push notifications on Android and add Google sign-in on mobile (iOS follows in Q3).
- Add a custom roles and permissions builder UI.
- Gmail integration: turn emails into tasks and receive a daily digest.

## Q2 2027 (April - June) - Voice, compliance and self-hosting at scale

*Expand how teams capture work and comply with policy, and make production self-hosting
easier.*

- Voice push-to-talk on mobile (on-device speech-to-text first, optional cloud fallback).
- Advanced audit and compliance controls for self-hosted teams: legal hold and SIEM
  export.
- Refresh the production self-hosting guide (Docker Compose on a server, backups, restore
  and upgrades).
- Kubernetes/Helm production deployment path for self-hosted installations.

## Q3 2027 (July - September) - Signed releases and mobile store launch

*Ship signed desktop applications and take the mobile apps from store beta to general
availability.*

- Ship signed desktop installers: Windows Authenticode and macOS Developer ID/notarisation.
- Complete iOS push notifications and Google sign-in.
- Release the mobile beta through Google Play and the App Store.
- Make the mobile apps generally available on Android and iOS.

## Later - Exploring

*Ideas we are researching. No dates yet.*

- Linux desktop agent.
- Additional integrations and workflow automation.
- Continued Neat AI assistant, privacy and security improvements.

---

*Timelines are indicative and may shift as priorities, feedback and dependencies change.*
