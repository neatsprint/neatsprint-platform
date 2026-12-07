# NeatSprint — UX / UI Review

> **Status**: Draft for review · **Version**: 1.0 · **Last updated**: 2026-12-05
> **Owner**: Laksiri (approve) · **Author**: OpenCade (AI, chief UI/UX)
> **Scope**: Web app (MVP, `v1.0.2` + post-MVP hardening `IMP-T03..T14`) and Desktop agent
> (MVP, tabbed layout). Mobile is Phase 2 and is excluded.
> **Related**: `UI_UX_DESIGN.md` (design source of truth), `SCOPE.md` (`FR-WEB-*`, `FR-DSK-*`),
> `DEVELOPMENT_PLAN.md` §8.1, `UAT.md`, `M3_GATE_EVIDENCE.md`

---

## 1. Method

- **Static audit** of the shipped UI code against `UI_UX_DESIGN.md` v1.0: tokens (§2), screen
  specs S-01…S-31, key flows (§7), desktop spec (§8), copy deck (§10), mandatory states (§11),
  accessibility (§12) and responsive rules (§13). Nielsen's heuristics (visibility of system
  status, error prevention/recovery, consistency, recognition over recall, flexibility) provided
  the second lens.
- Web surfaces read end to end (`services/neatsprint-web/src/app/**`, `src/components/**`),
  desktop agent read end to end (`services/neatsprint-desktop/src/App.tsx`,
  `src-tauri/src/{tray,timer,live,paused_indicator,capture,idle}.rs`).
- Desktop behaviour is cross-checked against the live verification notes from `IMP-T11..IMP-T14`
  (2026-12-01…03) and `M3_GATE_EVIDENCE.md`; web behaviour against the `IMP-T03` fixes and the
  Playwright journeys in CI.
- **No code was changed for this review.** This document records findings and recommendations
  only; nothing below has been implemented.
- Severity model:

| Level | Meaning |
| :--- | :--- |
| **P0** | Blocks a core journey or breaches a stated promise (none found — the system works end to end) |
| **P1** | Significant friction, confusion, trust or accessibility issue on a frequent path |
| **P2** | Polish; worth fixing in a batch, not blocking |

---

## 2. What Already Works Well (keep and protect)

These are strengths the recommendations must not regress:

1. **A calm, token-driven visual system.** Colour, radius, elevation and spacing follow
   `UI_UX_DESIGN.md` §2 in both surfaces; dark mode is complete (tokens + no-flash theme script).
2. **Honest privacy language everywhere it matters.** Sidebar privacy card, dashboard privacy
   widget, My screenshots intro ("managers see a tombstone, never the image"), monitor audit
   notice, desktop capture copy. The aggregation-suppression copy matches §10.2 verbatim.
3. **The desktop stop/start dialogs match the spec** (§8.6/§8.7): optional comment with
   Ctrl+Enter, offline-safe comments, status chip applied only after the entry is saved, and a
   start confirmation that cancels inert. This is the newest UI and it shows.
4. **The device-link sign-in flow matches S-31 closely** — code + device + fingerprint + IP +
   explicit "I started this" checkbox, expired/denied/already-decided states, `aria-live`.
5. **Optimistic updates with rollback** on the board and backlog, with inline error text.
6. **Keyboard support in the backlog** (arrows, Space select, `E`/Enter edit) — the best
   keyboard story in the web app.
7. **Consistent empty states with a next action** across projects, backlog, timesheet,
   reports, exports, teams, monitoring.
8. **Accessibility basics are genuinely present**: skip-link, global `:focus-visible`, reduced
   motion (web), semantic landmarks, `role` on dialogs/menus/switches, labelled icon buttons,
   chart tables as alternatives to `aria-hidden` charts, and an `accessibility.test.tsx` suite.
9. **GDPR self-service** (export/erasure) and legal footers are surfaced, not buried.

---

## 3. Findings — Web App

### 3.1 Shell and navigation

- **UX-W-01 (P1) The sidebar ignores permissions.** `app-shell.tsx:36-68` renders every nav item
  (`enabled: true`) for every role. Design §3 requires items to be **hidden** when the user lacks
  the view permission. Today a `MEMBER` sees Monitoring, Reports and the whole Admin section and
  dead-ends into redirect/403 screens. The profile is already fetched in the shell; gate the
  sections on `profile.permissions`.
- **UX-W-02 (P1) No loading feedback during navigation.** `loading.tsx` was removed in `v1.0.2`
  (see `UI_UX_DESIGN.md` §16 IMP-UX-06) and `PageSkeleton` exists but is used by **zero** routes,
  so every server-rendered page paints blank until the gateway round-trips finish. §11 mandates
  skeletons; this is the single most noticeable "the app feels slow" cause.
- **UX-W-03 (P1) No toast system.** Design §5 lists `Toast` and §11 requires "Success: Toast for
   actions". No toast component exists anywhere in `src/`; success/error feedback is ad-hoc
   inline `<p>` text, invisible when the user has scrolled past it (e.g. board move failures).
- **UX-W-04 (P1) The topbar timer pill is only half-built.** It shows elapsed time from a 30 s
  poll (lags by up to 30 s), shows **no task key**, has no amber "recording" dot, no popover, and
  clicking it navigates to `/timesheet` instead of offering stop/switch (§4; §16 IMP-UX-04 is
  therefore only partially delivered).
- **UX-W-05 (P2) Mobile nav is a subset with no active state.** The `md:hidden` bar
  (`app-shell.tsx:250-270`) omits Dashboard, My screenshots/Transparency/Privacy and all Admin
  items, and its links never show which page is active. Design §3 specifies a bottom bar with
  Dashboard / Projects / My work / More.
- **UX-W-06 (P2) The topbar lacks tenant identity and the app switcher** designed in §4; only
  the initials avatar identifies the workspace.
- **UX-W-07 (P2) Dead "Available in a later milestone" branch.** With every item enabled, the
  disabled-nav rendering path in `NavLink` is unreachable — remove it or use it for genuinely
  future items.

### 3.2 Dashboard

- **UX-W-08 (P1) The dashboard is a query fan-out.** `page.tsx:53-112` issues ~21 gateway calls
  in four sequential waves (5 parallel + per-project backlog + per-project sprints for the first
  8 projects + sprint items). On a real tenant this is seconds of blank card. Recommend a
  dedicated "my day" aggregate (one call, cached 30 s), or at minimum parallelise the waves.
- **UX-W-09 (P1) Assigned items are not interactive.** `assigned-items.tsx` renders plain rows —
  no link, no drawer, no "Start/Continue AUTH-142" action (§S-04 primary action). The user reads
  "FLOWX-3 Fix …" and then must navigate Projects → Board manually. Also, only the **first 8
  projects** are considered (silent truncation, see UX-W-08).
- **UX-W-10 (P1) The onboarding checklist is missing the agent step.** Design S-27 and flow §7.1
  define three steps: invite team, create project, **install the desktop agent**. The implemented
  checklist (`page.tsx:134-138`) replaces the agent step with "Start a timer", and no web screen
  links to the agent download at all. First-run users have no path to the primary work interface.
- **UX-W-11 (P2) "Finish setup" is informational only** — checklist rows are not links. Cheap
  win: link each step to its screen.

### 3.3 Authentication and first run

- **UX-W-12 (P1, production blocker) Demo credentials are pre-filled.** `/login` seeds
  `owner@acme-labs.com` / `NeatSprint!2026` (`login/page.tsx:14-15`) and the desktop agent seeds
  the same email (`App.tsx:172`), plus a "Local development build" label. Correct for local
  demos; must be gated behind `NODE_ENV`/an env flag before any real tenant sees it.
- **UX-W-13 (P1) Accept-invitation strips the context.** The page shows neither the tenant name
  nor the invited email, has no password confirmation, no distinct "already accepted/expired"
  states (S-02), and no Google-join option. A new user's very first screen currently gives them
  zero confirmation they are joining the right workspace.
- **UX-W-14 (P1) Accept/reset forms bypass the BFF and skip CAPTCHA.** `accept-form.tsx` and
  `reset-form.tsx` POST directly to `NEXT_PUBLIC_API_BASE_URL` (unlike every other flow, which
  goes through `/api/session/*`), and neither renders a Turnstile/CAPTCHA widget. IAM **does**
  enforce `captcha_required` when `CAPTCHA_SECRET` is set (`services/captcha.py`), so enabling
  CAPTCHA in production silently breaks invitation acceptance and password reset.
- **UX-W-15 (P2) Login form gaps** (S-01): no show/hide password toggle, no invite-only note.
  Error copy passes raw RFC 7807 `detail` through — mostly human, occasionally technical.
- **UX-W-16 (P2) Reset/forgot dead ends.** Reset succeeds silently and redirects to `/login`
  with no "password changed" confirmation; forgot-password's "Check your inbox" state has no
  link back to sign-in.
- **UX-W-17 (P2) No password strength feedback** on accept/reset (rule hint only on accept).

### 3.4 Projects, backlog, board

- **UX-W-18 (P1) Board cards are not keyboard reachable.** Cards are `<article draggable
  onClick>` with no `tabIndex`/`role` (`board-client.tsx:128-141`). A keyboard user cannot open
  the item drawer at all, and drag-and-drop has no keyboard alternative (§5.1, §12; S-08
  specifies `Ctrl/⌘ + ←/→`). This is the app's most serious accessibility defect.
- **UX-W-19 (P1) The item drawer is read-only.** S-11 specifies inline title edit, status select,
  sidebar edits (assignee, estimate, sprint, labels) and History/Time tabs. The implementation
  shows badges and text; every edit requires leaving the board for the backlog table. Comments
  and attachments work; history and time do not exist in the drawer.
- **UX-W-20 (P1) Attachment and comment failures are silent.** `uploadAttachment` returns
  without setting any error on presign/PUT/confirm failure (`board-client.tsx:242-257`), and
  `addComment` ignores failures the same way. Users believe a file uploaded when it did not.
- **UX-W-21 (P2) The board shows one sprint only** (active or first, `board/page.tsx:39`) with no
  selector; the sprint header lacks dates, progress and the complete action (S-08/S-10 —
  completion lives only on Planning).
- **UX-W-22 (P2) Backlog status dropdown allows any transition.** The backlog offers all five
  statuses (`backlog-client.tsx:809-826`) while the board restricts to `TRANSITIONS` — the same
  action has two rule sets depending on the screen.
- **UX-W-23 (P2) Native `window.prompt`/`confirm` in the backlog** (saved-view naming, bulk
  delete) clash with the drawer-based create flow and cannot be styled or made accessible.
- **UX-W-24 (P2) Backlog has no item drawer** — `Enter` opens title edit, and comments/
  attachments are only reachable via the board. Consider routing `Enter` to the same drawer as
  the board (design S-07: `Enter` open drawer).
- **UX-W-25 (P2) Projects list is a flat card grid** — no search, filter, sort, archived toggle,
  open-item count or sprint state (S-05). Fine at 5 projects, unworkable at 50.
- **UX-W-26 (P2) "Unknown user" fallbacks** appear when the user directory exceeds the
  `per_page=100/200` caps fetched per screen (board/backlog/monitor/reports).

### 3.5 Sprint planning

- **UX-W-27 (P1) Sprint creation takes only a name.** `planning-client.tsx:56-65` posts
  `{ project_id, name }` — no goal, no start/end dates, despite flow §7.3 and S-10. Sprints
  without dates weaken the board header, the burndown day axis and the "days left" widget.
- **UX-W-28 (P1) Planning surfaces exactly one sprint** (`planning/page.tsx:45-48`: ACTIVE ??
  PLANNED ?? null) with no selector, so the next sprint cannot be prepared while one is active,
  and completed sprints cannot be inspected. Also the Planning sub-nav still lacks the Settings
  tab (`planning/page.tsx:76-95`) — `UI_UX_DESIGN.md` §16 IMP-UX-03 is therefore only partially
  delivered (board and backlog have it).
- **UX-W-29 (P2) No capacity bar and no start-sprint confirmation** (S-09, §10.2 "Start
  “{name}”? Scope is saved as a snapshot…"). "Complete sprint" uses `window.confirm`.

### 3.6 Timesheet

- **UX-W-30 (P1) Raw dates everywhere.** The week label renders `2026-12-07 – 2026-12-13` and
  day cards render `12-07` with **no weekday names** and no "today" marker
  (`timesheet-client.tsx:243,300`). §10.3 requires `21 Nov 2026` style and the tenant
  `date_format` setting exists but is unused here.
- **UX-W-31 (P2) Entry deletion uses `window.confirm`**, and entries are grouped strictly by
  start date (a cross-midnight entry appears only on its start day with no indication).

### 3.7 Monitoring, screenshots and privacy

- **UX-W-32 (P1) Screenshot thumbnails are sharp on arrival.** Design S-13 requires
  blur-until-hover/click to defeat shoulder-surfing; `my-screenshots-client.tsx:108-129` renders
  the full image immediately. This is the privacy-first product's most visible privacy gap in
  its own UI.
- **UX-W-33 (P1) Screenshot deletion uses `window.confirm`.** §5 `ConfirmDialog` and §10.2
  specify a designed dialog with "Delete permanently". The single most trust-critical action in
  the product currently presents a native browser dialog.
- **UX-W-34 (P1) The monitor gallery lacks the designed summary and paging.** No summary strip
  (sessions, active time, captures, deletions — S-14), sessions silently truncated to 12
  (`monitor/page.tsx:166`), the captures grid is unpaginated (a 7-day default loads every image),
  there is no team filter, no per-capture drawer, and cards don't show the tracked task.
- **UX-W-35 (P2) My screenshots has no date filter/pagination** and deleted captures vanish
  instead of showing the designed tombstone row ("Deleted by you · 10:42", S-13).
- **UX-W-36 (P2) Transparency log** renders raw `toLocaleString()` timestamps and offers no
  export (S-15 lists export).

### 3.8 Reports

- **UX-W-37 (P1) Sprints are identified by UUID fragments.** The velocity table shows
  `sprint_id.slice(0, 8)` and the chart labels are `S1…Sn` (`reports/velocity/page.tsx:67,134`).
  Sprint names exist in the Task service; the report payload should carry them (or the page
  should join them) — a manager cannot tell which sprint "a94f2c1e" is.
- **UX-W-38 (P2) Burndown is only for the latest sprint**, with no selector, no ideal reference
  line and no "How this is calculated" disclosure (S-18 requires all three; velocity also lacks
  its average line).
- **UX-W-39 (P2) Monitoring report deviations**: active time renders raw minutes (`125m`)
  violating §10.3 ("never `84m` in UI"); the heatmap is day-tiles rather than the designed
  day × hour grid (acceptable for MVP, but say so on the screen).
- **UX-W-40 (P2) Export centre**: no retry for `FAILED` jobs and no "expires" column (S-20).

### 3.9 Administration

- **UX-W-41 (P1) The users page cannot do the admin's job.** Invitations exist, but there is no
  invitations list (resend/revoke), no enable/disable control, and no role editing — the
  `POST /iam/users/{id}/roles`, `PATCH /iam/users/{id}` and invitations APIs all exist
  (S-22; see also the 2026-12-05 tenancy/RBAC walkthrough). Every user-maintenance task beyond
  inviting currently requires raw API calls.
- **UX-W-42 (P2) The invite form offers one role and no teams** (flow §7.4: email + roles +
  teams; the API accepts `role_ids` and `team_ids`).
- **UX-W-43 (P1) The audit log is unreadable for humans.** Actors and targets render as UUID
  prefixes (`admin/audit/page.tsx:124-130`), there is no actor/target-type filter (only free-text
  action), no before/after diff expansion (S-26), and a hard `limit=200` with no "showing N of M".
- **UX-W-44 (P1, decision) ADMIN cannot edit tenant settings.** The permission matrix grants
  `core:tenant:update` only to OWNER, while the ADMIN role description says admins manage
  settings and the settings page says "Only the tenant owner can change settings." One of the
  three is wrong; this needs a decision (adjust the matrix or the copy) — same item flagged in
  the 2026-12-05 scope walkthrough.
- **UX-W-45 (P2) Tenant settings form details**: timezone is a free-text input (should be an
  IANA select/datalist), interval min/max have no client-side cross-validation, and module cards
  show no plan requirement or "what gets hidden when off" copy (S-25); module toggle failures
  surface raw `detail` text.

---

## 4. Findings — Desktop Agent

- **UX-D-01 (P1) The tray menu is not the daily driver the spec promises.** `tray.rs:24-26`
  installs only Show / Hide to tray / Quit. Design §8.1 specifies the tracking line
  (`● Tracking AUTH-142 01:24:36`), Switch task…, Pause, Stop, "Screenshots: on (review 3)",
  Settings and Open. As shipped, every tracking action requires restoring the window — the
  "tray-first" agent is currently "window-first with a tray icon".
- **UX-D-02 (P1) Idle minutes are logged as work.** Idle detection exists (`idle.rs`) and
  captures are skipped while idle (`capture.rs:521`), and the header shows an idle counter — but
  the timer keeps running and the §8.5 idle prompt (`You've been idle for 8 minutes. [Keep 8 min]
  [Discard]`) is not implemented. Time entries silently absorb coffee breaks and lunches,
  undermining the product's core honesty promise. Needs a product decision: prompt after N
  minutes (spec) or auto-pause; either is better than silence.
- **UX-D-03 (P1) Offline/queue state is not visible at a glance.** §8.2 puts `Synced 1m ago` /
  `Offline — 12 items queued` in the header and §8.4 defines an offline state with queue count.
  As shipped the top bar shows only the clock; queue counts live on the Sync/Track tabs, and the
  fixed bottom status bar carries the **latest transient message**, which is replaced by the
  next notice. After a network drop the agent looks identical to a healthy one unless the user
  opens Sync.
- **UX-D-04 (P1) The sign-in form pre-fills the demo owner email** (`App.tsx:172`) — same
  production-blocker concern as UX-W-12.
- **UX-D-05 (P2) No "Today" summary.** §8.2 specifies total tracked, sessions strip and idle
  time on the main window; the Track tab has the timer and task list only.
- **UX-D-06 (P2) Review tray deviations** (§8.3): no explicit "Keep (upload now)" action
  (captures upload only when the window closes), and deletion uses `window.confirm` while the
  stop/start flows use proper in-app modals — inconsistent for the agent's most sensitive
  action.
- **UX-D-07 (P2) Update flow is manual.** §8.4 specifies a non-blocking banner when an update is
  available; the agent requires opening About → Check. Consider checking on launch.
- **UX-D-08 (P2) Per-capture notification is missing** (§8.8 "Screenshot taken · 10:42", 2 s,
  non-interactive). Captures are counted on the Capture tab only.
- **UX-D-09 (P2) Task list has no search or context.** Rows show key + title + status with no
  project/sprint; at 15+ assigned tasks finding the right one is scrolling and squinting.
- **UX-D-10 (P2) "Test signed request" is a developer probe** living in the production Account
  tab; gate it behind a debug flag.
- **UX-D-11 (P2) Desktop status colours diverge from web** (`In review` and `In progress` share
  the same tint in `app.css`; web uses different tokens again — see UX-C-02), and the desktop CSS
  has no `prefers-reduced-motion` handling.

---

## 5. Cross-Cutting Themes

- **UX-C-01 (P1) The brand fonts are never loaded.** `globals.css`/`app.css` name Inter and
  JetBrains Mono, but no `next/font`/`@font-face` exists in either app — users without Inter
  installed silently get system fallbacks, so the single most visible brand property (typography,
  §2.3) is unenforced. One-line fix per app.
- **UX-C-02 (P1) Status colours have three contradictory sources.** `UI_UX_DESIGN.md` §2.2 (In
  review purple `#7C3AED`, Blocked red `#DC2626`), `/design` (In review `--primary-600`, Blocked
  `--danger-600`) and `task-badges.tsx` (In review `--info-500`, Blocked `--warning-500`) — plus
  a fourth mapping in the desktop CSS. Same for priority chips. Pick the spec, put it in one
  token set, and delete the rest.
- **UX-C-03 (P1) No unified date/duration/relative-time helper.** Screens mix `toLocaleString()`,
  raw ISO slices (`2026-12-07`, `12-07`), and `formatDuration`; §10.3 (`21 Nov 2026`,
  relative within 7 days, `1h 24m`, tenant `date_format`) is implemented nowhere in the app UI
  even though exports already honour it. One small `lib/dates.ts` would close UX-W-30/36/39 and
  most of the raw-timestamp findings.
- **UX-C-04 (P1) `window.confirm`/`window.prompt` in eight places** — timesheet delete,
  screenshot delete, bulk backlog delete, saved-view naming, sprint complete, project archive,
  desktop capture delete, desktop update install. None are styled, focusable-restore-able or
  consistent with the app's own `Drawer`/modal patterns (§5 `ConfirmDialog`).
- **UX-C-05 (P2) Raw identifiers and enums leak into copy**: audit actors (`a94f2c1e`),
  velocity sprints (`a94f2c1e`), teams page "you are OWNER", session state chips, mono module
  codes. §10.1 voice says plain, human language.
- **UX-C-06 (P2) Dialog accessibility gaps**: `Drawer` has no focus trap and does not restore
  focus to the trigger (§5.1); `UserMenu` has no arrow-key navigation. The axe suite should grow
  drawer/menu cases.
- **UX-C-07 (P2) `/design` is not environment-gated** (§14 says dev/staging only) and the copy in
  it has drifted from the tokens actually used (see UX-C-02).
- **UX-C-08 (P2) The sidebar privacy card is static** — §4 describes a live Privacy card
  ("Screenshots are on / paused. Review your captures.") that reflects actual state.

---

## 6. Prioritised Backlog

Forty-five findings; the table maps each to a proposed remediation batch. **These are
suggestions only — nothing has been added to `DEVELOPMENT_PLAN.md` yet.**

| ID | Area | Severity | Effort | Summary |
| :--- | :--- | :--- | :--- | :--- |
| UX-W-01 | Shell | P1 | S | Permission-gate the sidebar sections |
| UX-W-02 | Shell | P1 | M | Loading skeletons (IMP-UX-06) |
| UX-W-03 | Shell | P1 | M | Toast component + adoption |
| UX-W-04 | Shell | P1 | S | Timer pill: task key, live tick, stop action |
| UX-W-05 | Shell | P2 | S | Mobile nav: full set + active state |
| UX-W-06 | Shell | P2 | S | Tenant name + app switcher in topbar |
| UX-W-07 | Shell | P2 | S | Remove dead disabled-nav branch |
| UX-W-08 | Dashboard | P1 | M | "My day" aggregate endpoint |
| UX-W-09 | Dashboard | P1 | S | Clickable assigned items + Continue action |
| UX-W-10 | Dashboard | P1 | S | Agent-install onboarding step + download link |
| UX-W-11 | Dashboard | P2 | S | Checklist rows as links |
| UX-W-12 | Auth | P1 | S | Gate demo prefill behind env (web + desktop) |
| UX-W-13 | Auth | P1 | S | Accept-invitation: tenant, email, confirm, states |
| UX-W-14 | Auth | P1 | M | BFF routes for accept/reset + CAPTCHA widget |
| UX-W-15 | Auth | P2 | S | Password toggle, invite note, error copy pass |
| UX-W-16 | Auth | P2 | S | Reset success + forgot back-link |
| UX-W-17 | Auth | P2 | S | Password strength feedback |
| UX-W-18 | Board | P1 | S | Focusable cards + keyboard move |
| UX-W-19 | Board | P1 | M | Editable item drawer (sidebar fields, History, Time) |
| UX-W-20 | Board | P1 | S | Surface attachment/comment failures |
| UX-W-21 | Board | P2 | M | Sprint selector + sprint header (dates/progress) |
| UX-W-22 | Backlog | P2 | S | Same transition rules as the board |
| UX-W-23 | Backlog | P2 | S | Replace prompt/confirm with app dialogs |
| UX-W-24 | Backlog | P2 | M | Item drawer on Enter |
| UX-W-25 | Projects | P2 | M | Search/filter/sort + archived + counts |
| UX-W-26 | Board | P2 | S | Directory paging (drop "Unknown user") |
| UX-W-27 | Planning | P1 | S | Sprint goal + dates fields |
| UX-W-28 | Planning | P1 | M | Sprint selector/list; add Settings tab (IMP-UX-03) |
| UX-W-29 | Planning | P2 | M | Capacity bar + start confirmation |
| UX-W-30 | Timesheet | P1 | S | Weekday names, friendly range, today marker |
| UX-W-31 | Timesheet | P2 | S | ConfirmDialog + midnight indication |
| UX-W-32 | Privacy | P1 | S | Blur thumbnails until hover/click |
| UX-W-33 | Privacy | P1 | S | Designed delete dialog for screenshots |
| UX-W-34 | Monitor | P1 | M | Summary strip, paging, task on cards, team filter |
| UX-W-35 | Privacy | P2 | M | My screenshots filter/pagination + tombstones |
| UX-W-36 | Privacy | P2 | S | Transparency: friendly dates + export |
| UX-W-37 | Reports | P1 | S | Sprint names in velocity/burndown |
| UX-W-38 | Reports | P2 | M | Burndown selector, ideal line, calculation note |
| UX-W-39 | Reports | P2 | S | Duration format + heatmap caveat |
| UX-W-40 | Reports | P2 | S | Export retry + expires column |
| UX-W-41 | Admin | P1 | — | Users page: invitations, disable, roles → **Phase 2 (ADR-024, `P2-T23`)** |
| UX-W-42 | Admin | P2 | S | Invite form: multiple roles + teams |
| UX-W-43 | Admin | P1 | M | Audit: names, filters, diffs, pagination |
| UX-W-44 | Admin | P1 | — | **Decided (ADR-023):** owner-only; matrix unchanged, copy aligned via `IMP-T15` |
| UX-W-45 | Admin | P2 | S | Timezone select, min<max validation, module copy |
| UX-D-01 | Desktop | P1 | M | Tray menu: tracking line, pause/stop, review count |
| UX-D-02 | Desktop | P1 | M | **Decided (ADR-022):** idle logged in full once past N, with `IDLE at <start>` comment → `IMP-T20` |
| UX-D-03 | Desktop | P1 | S | Persistent offline/queue indicator in the header |
| UX-D-04 | Desktop | P1 | S | Remove demo email prefill |
| UX-D-05 | Desktop | P2 | S | "Today" card (tracked, sessions, idle) |
| UX-D-06 | Desktop | P2 | S | Keep (upload now) + designed delete dialog |
| UX-D-07 | Desktop | P2 | S | Update check on launch + banner |
| UX-D-08 | Desktop | P2 | S | Capture toast (2 s, non-interactive) |
| UX-D-09 | Desktop | P2 | S | Task search/filter in the agent |
| UX-D-10 | Desktop | P2 | S | Gate "Test signed request" |
| UX-D-11 | Desktop | P2 | S | Align status tokens + reduced motion |
| UX-C-01 | Brand | P1 | S | Load Inter + JetBrains Mono (both apps) |
| UX-C-02 | Brand | P1 | S | One status-colour source of truth |
| UX-C-03 | Brand | P1 | S | `lib/dates.ts` implementing §10.3 |
| UX-C-04 | System | P1 | M | Replace all window.confirm/prompt |
| UX-C-05 | Copy | P2 | S | Human names instead of IDs/enums |
| UX-C-06 | A11y | P2 | S | Drawer focus trap/restore; menu arrow keys |
| UX-C-07 | Design | P2 | S | Environment-gate `/design` |
| UX-C-08 | Shell | P2 | S | Live privacy card in the sidebar |

Effort: **S** ≤ half a day, **M** 1–3 days, decisions marked where Laksiri must choose.

**Shipped (2026-12-07):** IMP-T15 delivered UX-W-04, UX-W-09, UX-W-10, UX-W-12, UX-W-18,
UX-W-20, UX-W-30, UX-W-37, UX-W-39, UX-C-01…03 and UX-D-03/-04 (web `4bf215d`, desktop
`d028ce1`, IAM PR #19). Two deliberate adjustments: the timer pill does not stop timers from
the web (that would desync the agent's local timer), and assigned items link to the project
board because item drawers are not deep-linkable yet.

**Shipped (2026-12-07):** IMP-T18 delivered UX-D-01, UX-D-05…UX-D-11 (desktop `e808e93`). The
tray is now the daily driver (tracking line, pause/resume, stop, review line), with two
adjustments: Stop opens the window so the stop-comment dialog still runs, and the Today card
shows this device's session plus unsynced time because synced history lives on the server.
Live tray interaction smoke is pending the next rebuilt agent run.

**Shipped (2026-12-07, final):** IMP-T16 is complete (web `382e2d7`, `a5618cc`, `8608918`;
desktop `41da2fd`; IAM `867f52d` / PR #20; core `67c585d`; gateway `a03bee4`): UX-W-32 (blur),
UX-W-33 + UX-C-04 (shared ConfirmDialog, inline view naming), UX-W-34 (monitor summary and
pagination), UX-D-06 (agent confirms), UX-W-13/-14 (invitation preview, confirm-password,
BFF, Turnstile/CSP). Playwright covers the confirmation dialog and the invalid-invitation
state; no native confirm/prompt remains in either client.

**Shipped (2026-12-07):** IMP-T20 delivered UX-D-02 (core `8fb0d6e`/`189487f`, worklog
`2f82f4f`/`90bd80d`, web `c517168`, desktop `14e5839`): the idle threshold is a tenant setting,
the agent logs qualifying idle in full with the `IDLE at HH:MM` marker, and stop/sync/timesheet
carry the totals. Verified live through `/work/sync` (900 s entry, 720 s idle) and by 39 Rust
tests.

**Shipped (2026-12-07):** IMP-T17 delivered UX-W-42/-43/-45 (web `36ff23c`, IAM `add90bc` /
PR #21): named audit actors with filters, diffs, filtered CSV and pagination; timezone presets,
inline interval validation and module descriptions; multi-role/team invitations. User
maintenance UI stays Phase 2 per ADR-024.

**Shipped (2026-12-07):** IMP-T19 delivered UX-W-01/-02/-03/-08/-19/-27/-28 (web `01ba87e`,
task `7b9f41d`, worklog `ce5fb9f`): sidebar and mobile nav gated on permissions; a toast system
adopted by board/backlog/timesheet/planning/admin actions; a route-level skeleton; a three-call
dashboard using `/tasks/my-day` and `/work/today`; a shared editable item drawer with
Comments/Attachments/History/Time tabs; sprint goal and dates at creation plus a sprint selector
and the restored Settings tab on planning. UX-W-05 improvement starts (mobile active state);
UX-W-09 items already linked and now cover every active sprint, not the first eight projects.

---

## 7. Recommended Execution Order

Suggested as the next post-MVP improvement tasks (conventional `IMP-T15+` numbering, **not yet
added to `DEVELOPMENT_PLAN.md`** — awaiting approval):

1. **IMP-T15 — Quick wins (≈2 days total, S-effort, high visibility):** UX-C-01 (fonts),
   UX-C-02 (status colours), UX-C-03 (date helper) + UX-W-30/39 (apply it), UX-W-37 (sprint
   names), UX-W-12/UX-D-04 (demo prefill gating), UX-W-18 (board keyboard), UX-W-20 (silent
   upload errors), UX-W-04 (timer pill), UX-W-09 (clickable assigned items), UX-W-10 (agent
   onboarding step), UX-D-03 (offline indicator).
2. **IMP-T16 — Trust & privacy polish:** UX-W-32 (blurred thumbnails), UX-W-33 + UX-C-04
   (designed confirmations), UX-W-13/14 (accept-invitation identity, BFF + CAPTCHA),
   UX-W-34 (monitor summary/paging).
3. **IMP-T17 — Admin usability (scoped by ADR-024):** UX-W-43 (audit readability),
   UX-W-45 (settings details), UX-W-42 (invite roles + teams). UX-W-41 (user-maintenance UI)
   moved to Phase 2 as **`P2-T23`**.
4. **IMP-T18 — Desktop daily loop:** UX-D-01 (tray menu), UX-D-05/06/07/08 (today card,
   keep-upload, update banner, capture toast). The idle item UX-D-02 is decided — see
   **`IMP-T20`** below.
5. **IMP-T19 — Feedback & flow (larger):** UX-W-02/03 (skeletons + toasts), UX-W-08 (dashboard
   aggregate), UX-W-19 (editable drawer), UX-W-27/28 (sprint fields + selector).
6. **IMP-T20 — Idle time accounting (ADR-022, D-1):** tenant setting `idle_threshold_minutes`,
   full-period idle reclassification once the threshold is crossed, `idle_segments`
   (`resolution` = `AUTO`, comment `IDLE at <start>`) on the session/entry, active-vs-idle in
   the stop dialog, timesheet, monitor sessions and reports.

Decisions — **recorded 2026-12-05 (Laksiri)**; full ADRs in `docs/DECISIONS.md`:

- **D-1 → ADR-022 (UX-D-02, clarified same day):** idle time is **logged separately** — no
  prompt, no auto-pause. Inactivity shorter than N is not idle; a continuous period longer
  than N counts as idle **in full** (M, not M − N), recorded with the comment
  `IDLE at <idle-started-time>`; N = tenant setting `idle_threshold_minutes` (default 5).
  Implementation task **`IMP-T20`**; `FR-WRK-04` rewritten accordingly.
- **D-2 → ADR-023 (UX-W-44):** **only the owner** changes tenant settings. The permission
  matrix stays as implemented; the ADMIN role description, `SCOPE.md` persona and `GLOSSARY.md`
  copy are corrected (`IMP-T15`).
- **D-3 → ADR-024 (UX-W-41):** admin user-maintenance UI (resend/revoke, disable, role
  editing) is **Phase 2** (`P2-T23`). MVP keeps the invite-only Users page; the APIs remain
  available.

All six batches were added to `docs/DEVELOPMENT_PLAN.md` §8.1 as `IMP-T15…IMP-T20` on 2026-12-05.

---

## 8. Deliberately Out of Scope

- **Mobile app, chat, Neat AI, custom-role builder UI** (Phase 2/3 per `SCOPE.md` §3).
- **Tenant lifecycle (suspend/close/offboard)** — no endpoint or UI exists; a product decision
  and a task of its own (already flagged in the 2026-12-05 tenancy walkthrough).
- **Items already tracked elsewhere**, to avoid duplication:
  `UI_UX_DESIGN.md` §16 IMP-UX-05 (IA route paths), IMP-UX-06 (loading states, = UX-W-02),
  IMP-UX-07 (copy externalisation to `src/i18n/en.json`; much of UX-C-05 lands with it).
- **Visual redesign.** The token system is sound; nothing here proposes a new look, only
  consistency with the approved spec.

---

## 9. Sign-Off Checklist

- [ ] Laksiri reviews the full findings list and signs off priorities
- [x] Decisions D-1…D-3 recorded in `docs/DECISIONS.md` (ADR-022/023/024, 2026-12-05)
- [x] Approved batches added to `docs/DEVELOPMENT_PLAN.md` §8.1 as `IMP-T15…IMP-T20` (2026-12-05)
- [ ] Items resolved here are ticked and folded back into `UI_UX_DESIGN.md` §16 where they
      overlap

---

**End of UX Review**
