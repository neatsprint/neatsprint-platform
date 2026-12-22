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

## December 2026 - January 2027 - Launch

*Bring the open-source project to a public home.*

- Launch the NeatSprint website at `neatsprint.com`, `www.neatsprint.com` and
  `tasks.neatsprint.com`.
- Launch `blog.neatsprint.com` with the first product and engineering posts.
- Publish the first NeatSprint announcement on LinkedIn.
- Cut the next tagged release (`v1.0.9` / `v1.1.0`).
- Begin external legal review of the Terms of Service, Privacy Policy and Data Processing
  Agreement.

## Q1 2027 (January - March) - Launch readiness

*Make the open-source release ready for everyday use.*

- Publish counsel-reviewed Terms of Service, Privacy Policy, Data Processing Agreement and
  subprocessor list.
- Ship signed desktop installers: Windows Authenticode and macOS Developer ID/notarisation.
- Release the mobile beta through Google Play and the App Store.
- Turn on real push notifications (FCM/APNs) and Google sign-in on mobile.
- Refresh the production self-hosting guide (Docker Compose on a server, backups, restore
  and upgrades).

## Q2 2027 (April - June) - Mobile GA and team administration

*Complete the mobile experience and give teams finer administrative control.*

- Mobile apps generally available on Android and iOS.
- macOS desktop agent signed release (if signing lands in Q1).
- Custom roles and permissions builder UI.
- Gmail integration: turn emails into tasks and receive a daily digest.

## Q3 2027 (July - September) - Voice, compliance and scale

*Expand how teams capture work and run NeatSprint at larger scale.*

- Voice push-to-talk on mobile (on-device speech-to-text first, cloud fallback).
- Advanced audit and compliance controls for self-hosted teams: legal hold and SIEM
  export.
- Kubernetes/Helm production deployment path for self-hosted installations.

## Later - Exploring

*Ideas we are researching. No dates yet.*

- Linux desktop agent.
- Additional integrations and workflow automation.
- Continued Neat AI assistant, privacy and security improvements.

---

*Timelines are indicative and may shift as priorities, feedback and dependencies change.*
