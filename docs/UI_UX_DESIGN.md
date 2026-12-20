# NeatSprint — UI/UX Design System & Screen Specification

> **Status**: Approved v1.0 · **Version**: 1.0 · **Last updated**: 2026-11-21
> **Owner/Designer**: OpenCade (AI, chief UI/UX) · **Reviewer**: Laksiri Fernando
> **Scope**: Web app (MVP), Desktop agent (MVP), Mobile (Phase 2)
> **Related**: `SCOPE.md` FR-WEB/FR-DSK, `ARCHITECTURE.md`, `TEST_PLAN.md` TS-07

---

## 1. Design Principles

| # | Principle | In practice |
| :--- | :--- | :--- |
| 1 | **Calm over dense** | Generous whitespace, one primary action per screen, progressive disclosure |
| 2 | **The work is the hero** | Boards and lists dominate; chrome recedes; no decorative dashboards |
| 3 | **Honest by design** | Recording state always visible; destructive actions state exactly what will happen |
| 4 | **Fast feels trustworthy** | Optimistic UI with clear rollback; skeletons instead of spinners |
| 5 | **Keyboard-first, mouse-friendly** | Every core action has a shortcut; drag-and-drop is never the only path |
| 6 | **Accessible by default** | AA contrast, visible focus, semantic markup, reduced motion respected |
| 7 | **Consistent rhythm** | One spacing scale, one radius scale, one set of components |

### 1.1 Personality

NeatSprint should feel like a **well-organised workshop**: precise, quiet, confident. Not a
surveillance console, not a toy. Copy is direct and human. Visuals are flat with soft elevation;
no gradients on data surfaces, no glassmorphism, no emoji in navigation.

### 1.2 Anti-patterns (explicitly rejected)

- Red "recording" treatments that feel punitive. Recording is amber, not red.
- Gamified streaks or leaderboards for time worked (encourages overwork).
- Hiding the privacy controls behind a settings maze.
- Infinite-scroll-only tables for audit data (needs pagination + filters).
- Colour-only status encoding.

---

## 2. Brand & Visual Identity

### 2.1 Logo & mark

- Mark (final, 2026-12-08): a white **NS monogram** on a deep-navy circuit tile (22.5% corner
  radius); the N is drawn as a forward play/arrow. One master serves every size
  (`reference/neatsprint-logo-new.jpg`); the flat indigo tile
  (`reference/neatsprint-app-icon-1024.png`) is kept as the high-legibility alternative for
  16-32 px surfaces. Derived assets come from `scripts/brand_assets.py`.
- Sign-in lockup: the tile at 88 px with the wordmark and tagline **to its right**, not beneath.
- App-shell lockup: the 28 px tile in the sidebar with the wordmark and tagline **beneath** each
  other, to the tile's right; 25 px wordmark against the 8 px tagline, still width-matched.
- Wordmark: **NeatSprint** in Inter SemiBold, tightened tracking (-1%), sized so its rendered
  width matches the tagline beneath it (currently 46 px against 11 px / 0.18em
  "AI-POWERED ENTERPRISE AGILE"). Always live text, never baked into the mark; re-fit the size if
  either line's copy changes.
- Usage: app shell, favicon and desktop tray use the square mark; never place it on a mid-tone
  surface without its plate, and never stretch or recolour it. The tray "paused" variant adds an
  amber pause badge to the same mark.
- The 2026-11-28 neon brain mark is retired.

### 2.2 Colour tokens

Light theme:

| Token | Hex | Use |
| :--- | :--- | :--- |
| `--bg-canvas` | `#F8FAFC` | App background |
| `--bg-surface` | `#FFFFFF` | Cards, panels, tables |
| `--bg-subtle` | `#F1F5F9` | Hover rows, inset areas |
| `--bg-inverse` | `#0F172A` | Tooltips, toasts |
| `--border-default` | `#E2E8F0` | Dividers, card borders |
| `--border-strong` | `#CBD5E1` | Inputs, focusable outlines (non-focus) |
| `--text-primary` | `#0F172A` | Headings, body |
| `--text-secondary` | `#475569` | Labels, metadata |
| `--text-tertiary` | `#94A3B8` | Placeholders, disabled |
| `--text-inverse` | `#F8FAFC` | On dark surfaces |
| `--primary-600` | `#4F46E5` | Primary buttons, links, active nav |
| `--primary-700` | `#4338CA` | Hover |
| `--primary-100` | `#E0E7FF` | Selected row, chips |
| `--accent-500` | `#06B6D4` | Focus rings, data accents |
| `--success-600` | `#059669` | Done, success toast |
| `--warning-500` | `#F59E0B` | Recording state, pending, warnings |
| `--danger-600` | `#DC2626` | Destructive, errors |
| `--info-500` | `#0EA5E9` | Informational callouts |

Dark theme:

| Token | Hex |
| :--- | :--- |
| `--bg-canvas` | `#0B1120` |
| `--bg-surface` | `#111827` |
| `--bg-subtle` | `#1F2937` |
| `--border-default` | `#1F2937` |
| `--border-strong` | `#334155` |
| `--text-primary` | `#F1F5F9` |
| `--text-secondary` | `#94A3B8` |
| `--primary-600` | `#6366F1` |
| `--primary-700` | `#818CF8` |

**Status colours** (always paired with an icon and a label):

| Status | Light | Dark | Icon |
| :--- | :--- | :--- | :--- |
| To do | `#64748B` | `#94A3B8` | circle |
| In progress | `#2563EB` | `#60A5FA` | half-circle |
| In review | `#7C3AED` | `#A78BFA` | eye |
| Blocked | `#DC2626` | `#F87171` | octagon |
| Done | `#059669` | `#34D399` | check |

Priority: Low `#64748B`, Medium `#0EA5E9`, High `#F59E0B`, Urgent `#DC2626`.

Contrast: every text token pair must pass 4.5:1 (normal) / 3:1 (large). Accent is decorative only
and never the sole carrier of meaning.

### 2.3 Typography

| Role | Font | Size / line | Weight |
| :--- | :--- | :--- | :--- |
| Display | Inter | 36 / 44 | 600 |
| H1 (page title) | Inter | 24 / 32 | 600 |
| H2 (section) | Inter | 20 / 28 | 600 |
| H3 (card title) | Inter | 16 / 24 | 600 |
| Body | Inter | 14 / 22 | 400 |
| Body large | Inter | 16 / 26 | 400 |
| Label | Inter | 13 / 18 | 500 |
| Caption / meta | Inter | 12 / 16 | 400 |
| Mono (IDs, keys, time) | JetBrains Mono | 13 / 20 | 400 |

Rules: max line length 72ch for prose; numerals tabular in tables; no all-caps except 11px
overline labels with 2% tracking; never below 12px.

### 2.4 Spacing, radius, elevation, motion

- **Spacing**: 4px base — `4, 8, 12, 16, 24, 32, 40, 48, 64`.
- **Radius**: `sm 6`, `md 8`, `lg 12`, `xl 16`, `full 9999`. Buttons `md`, cards `lg`, drawer `xl`,
  avatars/chips `full`.
- **Elevation**:
  - `e1`: `0 1px 2px rgba(15,23,42,.06)`
  - `e2`: `0 4px 12px rgba(15,23,42,.08)`
  - `e3`: `0 12px 32px rgba(15,23,42,.14)` (drawer, popover)
- **Motion**: 120 ms micro, 200 ms panel, 280 ms page. Easing `cubic-bezier(.2,.8,.2,1)`.
  Respect `prefers-reduced-motion` (fade only, no transforms).
- **Focus ring**: 2px `--accent-500` with 2px offset; never removed.

### 2.5 Iconography

Lucide icons, 1.5 px stroke, 16/20/24 sizes. Icons always pair with a label in navigation; icon-only
buttons require `aria-label` and a tooltip.

---

## 3. Information Architecture

```text
NeatSprint (web)
├── Dashboard                 /
├── Work
│   ├── Projects              /projects
│   ├── Project → Backlog     /projects/:id/backlog
│   ├── Project → Board       /projects/:id/board
│   ├── Project → Planning    /projects/:id/planning
│   ├── Project → Settings    /projects/:id/settings
│   ├── Chat                  /chat
│   └── Item drawer           (overlay, deep-linkable)
├── My work
│   ├── Timesheet             /timesheet
│   ├── My screenshots        /me/screenshots
│   ├── Transparency log      /me/transparency
│   ├── Privacy & data        /me/privacy
│   ├── Notifications         /me/notifications
│   └── Security & MFA        /me/security
├── Team
│   ├── Teams                 /teams            (member cards inline)
│   └── Monitoring            /monitor
├── Insights
│   ├── Reports               /reports
│   ├── Time report           /reports/time
│   ├── Velocity              /reports/velocity
│   └── Monitoring report     /reports/monitoring
└── Admin
    ├── Users                 /admin/users
    ├── Roles                 /admin/roles
    ├── Settings              /admin/settings   (includes modules)
    ├── Integrations          /admin/integrations
    └── Audit log             /admin/audit
```

Navigation rules:

- Sidebar collapses to icons under 1280 px, hides under 768 px behind a menu button.
- Active section has a 3 px primary bar and `--primary-100` background.
- Nav items are hidden when the user lacks the corresponding view permission (never shown then
  disabled, except "My work" which is always present).
- Mobile web uses a bottom bar for Dashboard / Projects / My work / More.

---

## 4. Layout Shell

```text
┌──────────────────────────────────────────────────────────────┐
│ Topbar: [tenant + module]      [search]   [timer] [bell] [av]│
├──────────┬───────────────────────────────────────────────────┤
│ Sidebar  │ Page header: title · subtitle · actions            │
│          ├───────────────────────────────────────────────────┤
│ nav      │ Content (max 1440 px, 24 px gutters)              │
│          │                                                   │
│ [privacy]│                                                   │
└──────────┴───────────────────────────────────────────────────┘
```

- **Topbar** (56 px): global search (`Ctrl/⌘ K`), live timer pill, notification bell, theme toggle,
  and — flush right — a **Neat AI** pill (`aria-haspopup="dialog"`, 32 px tall) 16 px from the
  **avatar menu**. The avatar is a 32 px circle, the same height as the Neat AI control, showing the
  user's initials — or their profile picture once one is set; clicking it opens a menu with the full
  name, email, **Profile** (→ `/me`) and **Sign out**. The name and sign-out control live only in
  this menu, not inline in the topbar.
- **Sidebar brand**: the 28 px square mark with a two-line lockup to its right — **NeatSprint** at
  25 px SemiBold (-1% tracking) and `AI-POWERED ENTERPRISE AGILE` at 8 px beneath it. The wordmark is
  sized so both lines render at the same width (§2.1); the tagline is spread to fill that width.
- **Timer pill**: shows `● 01:24:36 · AUTH-142` when running; click opens the timer popover
  (switch task, stop, open desktop). Amber dot = recording; grey = idle.
- **Sidebar** (240 px): navigation, and at the bottom a **Privacy card** — shield icon + "Your
  privacy" and a chevron button. This is a permanent, visible affordance; clicking the chevron
  toggles the tooltip "Screenshots pause when your timer stops. Review and delete them anytime
  within the window." (click again, click outside or press Escape to close; it does not open on
  hover). The sentence is not repeated inline.
- **Page headers**: title + subtitle + optional actions, with no eyebrow/kicker line above the
  title. Reports, Users, Roles & permissions, Tenant settings, Audit log and Profile all start with
  their title at the top left.
- **Content**: max width 1440 px; tables may use full width; forms cap at 720 px.

---

## 5. Component Library

Built on shadcn/ui primitives with NeatSprint tokens. Stored in `components/ui` and demonstrated
on `/design` (internal page).

| Component | Variants | Notes |
| :--- | :--- | :--- |
| `Button` | primary, secondary, ghost, danger; sm/md | Loading state replaces label with spinner + keeps width |
| `IconButton` | ghost, subtle | Requires `aria-label` + tooltip |
| `Input`, `Textarea`, `Select` | default, error, disabled | Label above, helper text below, error replaces helper |
| `Combobox` | single/multi, async | Used for assignee, labels, teams |
| `Badge` | status, priority, neutral | Icon + text, never colour-only |
| `Avatar` | xs/sm/md, stack | Initials fallback; presence dot optional |
| `Card` | surface, interactive | `e1`, 12 px radius |
| `DataTable` | dense, comfortable | Sticky header, column chooser, pagination, selection |
| `KanbanColumn` | default, collapsed, WIP-limit | Drag handle, count, add button |
| `Drawer` | right, 480/640 | Item detail, filters; ESC closes; focus trap |
| `Modal` | sm/md/lg | Destructive confirmations, invitations |
| `Toast` | success, error, info | Bottom-right, 5 s, dismissible, `aria-live` |
| `Tabs` | underline | Project views |
| `Timeline` | compact | Item history, transparency log |
| `EmptyState` | illustration + title + body + action | Required for every list |
| `Skeleton` | text, card, table-row | Matches final layout |
| `PrivacyPill` | recording, paused, off | Icon + label + tooltip |
| `TimerPill` | running, paused, idle | Tabular numerals |
| `TimeCell` | duration, overtime | `hh:mm` with tooltip of exact seconds |
| `ConfirmDialog` | default, destructive | Requires explicit verb ("Delete screenshot") |

### 5.1 Interaction rules

- Destructive actions require a confirmation dialog naming the object and consequence.
- Optimistic updates: board moves and status changes apply instantly; on failure, revert with a
  toast explaining why.
- Autosave on blur for inline edits; explicit Save only for forms with multiple fields.
- Never block the whole screen for a single save; use inline progress.
- Dialogs close on ESC and restore focus to the trigger.
- All async actions expose pending/success/error states.

---

## 6. Screen Inventory — Web MVP

Each screen lists its purpose, primary action, key components, permissions and states.

### S-01 Login

- **Purpose**: authenticate, including the second factor.
- **Layout**: split — left brand panel with a one-line value statement, right form card (max 400 px).
- **Elements**: email, password, show/hide, "Sign in", "Continue with Google", "Forgot password?",
  invite-only note.
- **Second factor (ADR-026)**: when the account has TOTP, the card swaps to "Confirm it’s you" with
  a 6-digit code, "Use a recovery code" / "Use an authenticator code", "Back to sign in", and a
  "Lost your device? Contact your workspace administrator." note. The card never reveals whether the
  account exists beyond the normal credential result.
- **States**: idle, submitting, invalid credentials, locked, rate limited, SSO error, MFA step,
  invalid code, rate-limited second factor.
- **Copy**: heading "Welcome back"; sub "Sign in to your workspace."; MFA heading "Confirm it’s you".
- **A11y**: labels, autocomplete attributes (`one-time-code` on the MFA field), error summary
  announced, the code input focuses automatically.

### S-02 Accept invitation

- **Shows**: tenant name and logo, invited email (read-only), full name, password + confirm,
  optional Google button.
- **States**: valid, expired (with "Ask your admin to resend"), already accepted (link to login).

### S-03 Forgot / reset password

- Single email field; neutral confirmation "If that email exists, we sent a reset link." Reset form
  has password + confirm and a success state that redirects to login.

### S-04 Dashboard

- **Purpose**: answer "what should I do now?"
- **Header**: "Welcome, <first name>" only — no eyebrow or subtitle.
- **Widgets** (role-aware):
  - My day: running timer, today's logged time, and every item assigned to you in an **active
    sprint** (items outside an active sprint are excluded; Done is included), ordered
    In progress → To do → In review → Blocked → Done. The list shows up to five items, each with
    its status badge, and a **More… (n)** control expands the rest; **Show less** collapses it
    again. When nothing qualifies it shows the hint "No active-sprint items."
  - Sprint pulse: active sprint name, days left, progress bar, blocked count.
  - Team activity (managers): active members now, items moved yesterday.
  - Privacy summary (self): captures today, deletions, link to transparency log.
- **Primary action**: "Start timer" (or "Continue AUTH-142").
- **Empty state**: onboarding checklist (invite team, create project, install agent).
- **States**: no projects, no active sprint, agent not installed (callout with download link).

### S-05 Projects list

- **Layout**: header with count + "New project"; toolbar (search, status filter, sort); table or
  card grid toggle.
- **New project drawer**: name, key, optional start and end dates, teams (multi-select, shown when
  the user may edit projects and teams exist) and description. Teams link after creation; an
  end date before the start date is rejected inline.
- **Columns**: key, name, teams, open items, sprint state, updated.
- **States**: empty ("Create your first project"), filtered-empty, archived toggle.

### S-06 Project settings

- Tabs: General (name, key read-only after creation, description, dates, status), Teams, GitHub,
  Danger zone (archive).
- **GitHub** (`ADR-028`): map a repository (`owner/repo`) and optionally move linked items to Done on
  merge. Creating a mapping shows the webhook URL and secret **once** with copy; the list shows the
  URL and the toggle, and Remove asks for confirmation. Controls require `task:project:edit`.
- **Guard**: archive confirmation explains read-only behaviour.

### S-07 Backlog

- **Layout**: toolbar (search, type filter, priority, assignee, group by), table with inline edit.
- **Rows**: drag handle, type icon, key, title, status badge, priority, assignee avatar, estimate,
  sprint chip, updated.
- **Bulk bar** appears on selection: assign, move to sprint, set priority, delete.
- **New item drawer**: title, type, priority, assignee (when the user may assign), sprint
  ("Backlog" or a sprint), estimate and description; the item is created with those values in one
  request.
- **Keyboard**: `↑/↓` row focus, `Enter` open drawer, `Space` select, `E` edit title.
- **States**: empty backlog, no results, permission-limited (no create button).

### S-08 Board

- **Layout**: sprint header (name, dates, progress, complete button) + columns.
- **Columns**: To do, In progress, In review, Blocked, Done (configurable WIP limits).
- **Card**: key, title, priority dot, assignee, estimate, comment count, blocked icon.
- **Interactions**: drag between columns (keyboard: `Ctrl/⌘ + ←/→` moves focused card), quick-add
  at column footer.
- **Edge cases**: WIP limit reached (column header warning, drop still allowed with confirm),
  item hidden by filter (toast "1 item moved out of view").
- **Performance**: virtualised columns over 200 cards.

### S-00 Neat AI drawer (global, P3)

The top bar shows a **Neat AI** button (sparkle icon + label, `aria-haspopup="dialog"`) for every
signed-in user holding `ai:use`. It is an emphasised primary-tinted pill (the product's feature,
not a passive affordance) and sits 16px from the user menu so the two are not read as one control.
Pressing it opens the assistant in a right-hand drawer on whatever
page you are on; Escape, the close button and the backdrop dismiss it, and the drawer unmounts so an
answer is not kept around.

- **Drawer**: `Neat AI` + the single line *"Answers only from work you can see, and cites it."*
- **Input**: one question box, placeholder *"What is blocking AUTH-12? Who worked most on FlowX last
  week?"*.
- **Actions**: `Ask` (primary, streams), `Summarise my week` (secondary), `Draft an item`
  (secondary, only with `task:item:create`). Cost appears once known (`Cost $0.0001`, or `cost free`
  for the stub).
- **Drafting outside a board** carries a `Project for the draft` picker, defaulting to the first
  project the user can see.
- **Answer**: streamed text; when the question asks for hours, a small table (person, hours,
  entries) sits under it; then a `Sources` list where each chip reads `[n] title` and its tooltip
  carries source, permission and score. No sources means the answer explains what is missing -
  never a guess.
- **Draft review**: `Draft item - review before creating`, editable title/description/priority/
  estimate, the acceptance criteria, `Create item`, `Discard`, and the line *"Nothing is written
  until you create it. This draft expires in one hour."*
- **Errors**: the service's own sentence (for example *"Pilot paused"* for a switched-off
  workspace), never a generic failure.

Route-level `loading.tsx` is intentionally absent: in the Next 16 production build its fallback
never resolves (see `RETROSPECTIVE.md`), which leaves every page on "Loading…".
### S-09 Sprint planning

- **Layout**: two-pane. Left: backlog with filters and estimate sum. Right: sprint basket with
  capacity bar (committed vs team capacity).
- **Actions**: add/remove, "Start sprint" (disabled until at least one item), save draft.
- **States**: no planned sprint, sprint already active.

### S-10 Sprint detail / completion

- Header metrics: committed points, completed, carried over, velocity delta.
- Completion dialog: lists unfinished items with per-item choice (back to backlog / next sprint),
  and a note that history is preserved.
- Empty state: sprint not started.

### S-11 Item detail drawer

- **Header**: key + type, title (inline edit), status select, priority, close.
- **Body**: description (rich text), activity tabs (Comments / History / Attachments / Links / Time).
- **Links tab**: commits and pull requests linked by the item key, with kind, title, author, state
  chip (Open / Merged / Closed / Commit) and a GitHub link; empty state explains mentioning the key
  in a commit, branch or PR title (`ADR-028`).
- **Sidebar**: assignee, reporter, sprint, estimate, due date, labels, created/updated.
- **Actions**: assign, transition, delete (confirm).
- **Mobile**: full-screen sheet.
- **States**: read-only for viewer; archived project banner.

### S-12 My timesheet

- **Layout**: week switcher, grid (rows = items, columns = Mon–Sun), totals row/column, "Add entry".
- **Cells**: duration, click to edit; entries coloured by source (timer vs manual).
- **Header**: total hours, billable indicator (P3), export CSV.
- **Idle (ADR-025)**: each idle period is its own line, e.g.
  `25m idle · IDLE at 13:10 - Paper work   [Pending · Approve · Reject]`. The state chip reads
  Pending / Approved / Rejected. The owner edits the note in place (debounced autosave, 700 ms);
  the field stays focused and editable while a save is in flight (a "Saving…" hint appears, the
  input is never disabled). Once the segment is **Approved** the note is locked and shown with a
  "· locked after approval" hint. A supervisor sees it read-only and can approve, reject or reset a
  segment when they hold `work:idle:review` and cover the person; resetting to Pending reopens the
  note for the owner.
- **CSV export**: Date, Started, Ended, Tracked, Effective, Source, Project, Item, Sprint, Comment
  and Timezone. Times are formatted in the viewer's timezone; project, item (`KEY · title`) and
  sprint are names, never UUIDs.
- **Log time drawer**: "Log time" opens a drawer for a new manual entry (sprint, task, date, start,
  end, comment). The Date field defaults to the current local date, regardless of which week the
  timesheet is viewing; editing an existing entry pre-fills that entry's date. Times are saved in
  the viewer's timezone and converted to UTC for the API.
- **Page header**: title starts at the top left with no breadcrumb or eyebrow line.
- **Supervisor view**: a Person selector appears for `work:log:view_team`/`view_all`, defaulting to
  "Me"; `?user=` preserves the selection across week changes.
- **Totals**: day and week headers show tracked and effective time when idle exists
  (`15m tracked · 12m effective (3m pending)`); effective uses the server values only.
- **Empty state**: "No time logged this week" + start timer.

### S-13 My screenshots

- **Purpose**: fulfil the privacy promise in the UI.
- **Layout**: intro banner explaining the window ("You can delete any screenshot for 23 h 12 m
  after capture. After that, it stays in your team's activity record."), tabs Pending / Visible.
- **Card**: thumbnail (blurred until hover/click for shoulder-surfing), captured time, task,
  countdown, "Delete" button.
- **Delete dialog**: "Delete this screenshot permanently? Your manager will see that it was deleted,
  but not the image. This cannot be undone." Buttons: Cancel / Delete permanently.
- **After deletion**: card becomes a muted tombstone "Deleted by you · 10:42".
- **States**: no captures, agent not running, window closed (delete disabled with reason).

### S-14 Manager monitoring

- **Layout**: filters (team, member, date range), summary strip (sessions, active time, captures,
  deletions), timeline + thumbnail grid grouped by session.
- **Tombstone card**: hatched background, trash icon, "Deleted by user at 10:42", no image, no
  retry.
- **Pending**: never shown; if a date range includes pending captures the count says "in review".
- **Audit notice**: "Viewing a screenshot is recorded in the audit log." persistent, small.
- **Permission**: `monitor:data:view_team` / `view_all`. Team-scoped viewers see only their own
  and their team members' captures; tenant `OWNER` accounts are excluded from their team scope.

### S-15 Transparency log

- **Layout**: filterable timeline (date, project, status) with export.
- **Rows**: time, project/item, device, capture status, deletion time, shown in the tenant
  timezone (e.g. Asia/Colombo) with the zone noted on the page.
- **Copy**: "This is everything NeatSprint recorded about your work."

### S-16 Reports hub

- Cards: Time, Completion, Velocity, Burndown, Monitoring, Transparency, plus Export centre.
- Each card states the question it answers and the required permission; unavailable cards are
  hidden, not disabled.

### S-17 Time report

- Filters: date range presets (this week, last week, this sprint, custom), group by project/user/
  team, team/project filters.
- Visual: horizontal stacked bars + table. Toggle "Show table" for accessibility.
- **Time semantics**: bars and the default total count **effective** time, following the timesheet
  and ADR-025 — pending or rejected idle is excluded, approved idle counts. The header reads
  "X effective of Y tracked" and the table keeps a secondary Tracked column; the subtitle states
  that idle counts only once a supervisor approves it.
- Export CSV / PDF in the header; both report effective minutes and carry effective/tracked columns.

### S-18 Velocity & burndown

- Velocity: bar chart last 5–8 sprints + average line; table of committed/completed/carried over.
- Burndown: line chart with ideal dotted line; tooltip shows remaining points/items; blocked
  markers.
- Both include a "How this is calculated" disclosure.

### S-19 Monitoring summary report

- Heatmap (day × hour) of active time; deletion-rate card; table by member.
- Aggregation mode banner when individual rows are hidden, explaining the threshold.

### S-20 Export centre

- Table of jobs: type, filters, status, created, expires, download.
- Failed job shows reason and retry.

### S-21 Teams

- Team list with member counts; detail with members table, lead assignment, project associations.
- Lead gets add/remove controls; others read-only.

### S-22 Users (admin)

- Table: name, email, roles, status, last active, actions.
- **Pending invitations** panel: email, roles, teams, expiry, **Resend**, **Revoke**.
- **Actions** per user open a **Manage** drawer: role checkboxes (Save roles), **Deactivate** /
  **Reactivate** (with "signed out of every session immediately"), and **Reset MFA**. Each control
  is hidden when the viewer lacks `core:role:manage` or `core:user:update`; self-deactivation is
  disabled.
- The invite dialog refreshes the pending list on send.
- Bulk invite via CSV (P2).

### S-23 Roles (admin)

- System roles matrix (read-only in MVP), custom roles list (P3 for editing).
- Matrix rows = permissions grouped by domain, columns = roles, cells = check.
- Search permissions; "show only differences" toggle.

### S-24 Tenant settings (admin)

- Sections: General (name, timezone, week start), Monitoring policy (interval min/max, privacy
  window, retention, displays, idle threshold, allow-time-without-sprint, minimum agent version
  and enforcement, require-managed-devices), Modules (toggles with plan lock), Danger zone
  (close tenant).
- **Managed-device copy**: the **Require managed devices** toggle explains that only devices an
  administrator has approved as Managed on the Devices page can start timers, capture leases or
  send heartbeats; other devices receive `403 managed_device_required`, and Managed is
  administrative approval of the registered device key, not hardware attestation. The Devices
  page shows the requirement summary and **Approve as managed** / **Revoke managed trust**
  controls with audit feedback.
- **Copy guard**: changing the privacy window shows "This applies to new captures. Existing
  screenshots keep their original window."

### S-25 Modules

- Card per application: name, description, status, plan requirement, enable/disable.
- Disabled module shows what is hidden, not a broken screen.

### S-26 Audit log

- **Header**: title starts at the top left with no breadcrumb or eyebrow line (the old "Admin / Audit" line is gone).
- Filters: actor, action, target type, date range. Table with expandable before/after diff.
- Read-only, export CSV (admin).

### S-27 Onboarding checklist

- Three steps: invite your team, create a project, install the desktop agent.
- Dismissible; reappears in the dashboard empty state until complete.

### S-28 Design page (internal)

- Token swatches, typography scale, component gallery, states. Not linked in production nav.

### S-33 Integrations (admin) - *ADR-029*
- **API keys**: table (name, prefix, scope count, status, last used) with **New API key**; the create
  drawer picks scopes from the caller's own permissions and shows the plaintext **once** with copy.
  Revoke asks for confirmation and notes the 15-minute token window.
- **Webhooks**: list (name, URL, events, last delivery) with **New webhook**, **Test**, **Log**,
  **Pause/Resume**, **Remove**. The create drawer picks events and shows the signing secret once.
  The delivery log drawer lists event, status, attempts, response and last error.
- Controls require `core:apikey:manage` / `core:webhook:manage`; both sections are hidden otherwise
  with a plain explanation.

### S-29 Error pages

- 403 (permission), 404, 500, offline. Each has a clear headline, one sentence of cause, and a way
  forward ("Go to my projects", "Retry", "Contact admin").

### S-30 Command palette

- `Ctrl/⌘ K`: navigate, create item, start/stop timer, open my screenshots.
- Fuzzy search, grouped results, keyboard-only operation.

### S-31 Desktop device link (`/device`) - *ADR-021*
- **Purpose**: let a user signed in on the web (including Google-only accounts) approve a desktop
  agent sign-in request.
- **Unauthenticated entry**: visiting `/device?code=K7NP-4Q9M` while signed out redirects to
  `/login?next=/device%3Fcode%3DK7NP-4Q9M`; after Google or password sign-in the browser returns
  to `/device?code=K7NP-4Q9M`. The code is stripped from the address bar after load.
- **Elements**:
  - Code input (`XXXX-XXXX`, case- and hyphen-insensitive, pre-filled when `?code=` is present)
    with "Look up code" if opened without a query parameter.
  - Confirmation card showing: signed-in account and tenant, device name, platform badge,
    agent version, Ed25519 key fingerprint, request IP and approximate location, and how long ago
    the request was made.
  - Confirmation checkbox: **"I started this from my NeatSprint desktop app."** (required)
  - Primary button: **"Approve and sign in device"**; secondary button: **"Deny"**.
  - When both the browser and the agent report the same OS, a quiet hint: "Same device as this
    browser" (informational only, never a substitute for the checkbox).
- **Copy**:
  - Heading: `"Sign in your desktop agent"`
  - Subheading: `"Confirm that the code and device below match what is shown in your NeatSprint desktop app."`
  - Confirm label: `"I started this from my NeatSprint desktop app."`
  - Success state: `"Device approved. You can close this tab and return to the NeatSprint desktop app."`
  - Denied state: `"Sign-in request denied. If you did not start this request, your account remains secure."`
  - Expired state: `"This code has expired. Start a new sign-in from the desktop app."`
  - Revoked device: `"This device was revoked by an administrator. Contact your administrator before signing in again."`
  - Security notice: `"NeatSprint will never call or email you to approve a device. If someone asked you to approve this code, deny it and report it."`
- **Agent-side copy** (the same screen must show the matching values):
  - Heading: `"Sign in with your browser"`
  - Body: `"Open the link below and approve code K7NP-4Q9M. Only approve it if this app shows the same code."`
  - After approval: `"Signed in as laksiriben@gmail.com (Acme Labs)."` — the account and tenant are
    always shown, never a silent success.
  - Denied: `"The sign-in request was denied."`; expired: `"The code expired. Generate a new one."`

### S-32 Security & MFA (`/me/security`) — *ADR-026*

- **Purpose**: let a user change their password, enrol in TOTP, see their status, and manage
  recovery codes; give admins an audited reset.
- **Layout**: two cards — **Password**, then **Authenticator app** — with a status chip
  (`Enabled` / `Not enabled`) on the second.
- **Password card**: copy "Use at least 10 characters with uppercase, lowercase and a digit.
  Changing your password signs out your other sessions." By default the card shows only a
  **"Change password"** option; selecting it reveals the fields **Current password**, **New
  password**, **Confirm new password**, button **"Update password"** and **"Cancel"**. Cancel
  hides and clears the fields. Client checks the match and minimum length; a server policy
  message appears inline. Success closes the form, clears the fields and toasts "Password updated"
  / *"Your other sessions were signed out."* Google-only accounts (`has_password=false`) see a
  note instead of the option: "Your account signs in with Google and has no password here. Use
  Forgot password on the sign-in page if you want to set one."
- **Not enrolled**: explanatory line and **"Set up authenticator"**. Starting enrolment shows a QR
  code, the manual base32 key, a 6-digit confirm field and **"Confirm and enable"** / **"Cancel"**.
- **Just enabled**: a one-time panel listing 10 recovery codes with **"Copy codes"** and
  **"I saved them"**; the copy says this is the only time they are shown.
- **Enabled**: "N recovery codes remaining"; password (labelled optional for Google-only sign-in) +
  current code, then **"Regenerate recovery codes"** and **"Disable multi-factor"**.
- **Required roles**: a banner "Your role requires multi-factor authentication…" until enrolled.
- **Admin Users**: an **"Actions"** column with **"Reset MFA"** for holders of `core:user:update`;
  the confirm dialog names the user and warns that their authenticator and recovery codes stop
  working immediately.
- **Copy**: heading "Security"; sub "Change your password and protect your account with an
  authenticator app." No secret is ever shown again after confirmation.

### S-34 Chat (`/chat`) - *ADR-030*
- **Guide**: [`CHAT_GUIDE.md`](CHAT_GUIDE.md) covers permissions, scrum setup, moderation and limits.
- **Layout**: channel rail (name, unread badge, online count) and a message pane with header,
  scrollable history, typing line and composer.
- **Channels**: team-scoped; the rail lists only channels the user's teams own, plus all tenant
  channels for `chat:channel:manage` holders. Managers get an inline **New channel** form (name +
  team select).
- **Messages**: author name, time, edited marker; own messages are tinted. Deleted messages show
  "Message deleted". History loads older pages with **Load earlier messages**.
- **Live**: messages, edits, deletions and typing arrive over the ticket WebSocket; a "N online"
  indicator reflects presence. Opening it lists who is online and which client each connection came
  from — monitor (Web), laptop (Desktop app), phone (Mobile app); the current user is marked
  "(you)". Failed sends show an inline error and keep the draft.
- **Reporting**: others' messages carry **Report** (reason + optional detail); moderators see a
  **Reports (n)** button opening the queue, with **Delete message** and **Dismiss** actions.
- **Daily scrum**: a **Daily scrum** button by the channel header opens a drawer with **Yesterday**,
  **Today** and **Blockers** textareas; **Post update** sends one server-rendered message and clears
  the form. Managers get **Reminder**, which turns the daily prompt on/off, sets a UTC time and an
  optional prompt; the header shows "Daily scrum prompt at HH:MM UTC" when enabled. The scheduled
  prompt is a dashed **Daily scrum** card with no author and no Report action; `**Section**` lines
  render as small caps labels.
- **Delete a channel**: `chat:channel:manage` holders get **Delete** beside the channel name. It
  opens the destructive ConfirmDialog titled `Delete #<name>?` with the copy *"This removes the
  channel for everyone on the team. Messages are retained for audit but cannot be reopened from the
  app."*, buttons `Cancel` / `Delete channel`. On success the channel leaves the rail, the next
  channel is selected and a toast reads `Channel deleted` / *"Messages are retained for audit."*.
  Archiving stays the reversible option (the `archived` field on update); the delete cannot be
  undone from the app.
- **States**: no channels; empty channel ("No messages yet. Say hello."); offline pill when the
  socket cannot connect; permission-limited composer for users without `chat:message:send`.

### S-35 Notification preferences (`/me/notifications`) - *ADR-032*

- **Layout**: one card listing each configurable notification type with a label, description and
  **In-app** / **Email** checkboxes. Each toggle saves immediately with a spinner; failures revert
  the checkbox and show an inline error.
- **Copy guard**: "Security email (password resets, invitations and new device approvals) is always
  sent and cannot be turned off here." and "Push notifications arrive when you sign in to the
  mobile app."
- **States**: no configurable types yet; saved toast names the type.

### S-36 Profile (`/me`)

- **Purpose**: the account card reached from the avatar menu; shows name, sign-in email, roles and
  account status, and lets the user change their own name and profile picture.
- **Profile picture**: the identity card shows the stored image (or initials until one is set).
  **Choose a picture** / **Change picture** opens a file picker for PNG, JPEG or WebP up to 5 MB;
  **Take a photo** appears only when `navigator.mediaDevices.getUserMedia` is available and opens a
  camera dialog with a live preview and **Capture**. Images are centre-cropped to a square and
  downscaled to at most 512 px, uploaded through the existing IAM
  `POST /iam/users/{id}/avatar/presign` → bucket `PUT` → `POST /avatar/confirm` flow, and the web
  app serves the bytes at `GET /api/session/me/avatar`. On success the toast reads "Profile picture
  updated" and the header avatar refreshes immediately; failures keep the current picture and show
  the server message inline. The camera stream stops when the dialog closes.
- **Name form**: inside the profile card, a **Name** section with **First name** and **Last name**
  inputs (autocomplete given/family name), and **"Save name"**. First name is required; last name
  may be empty (single-name users), and compound surnames stay intact. Saving calls
  `PATCH /auth/me`; the header and avatar menu update immediately, and the toast reads "Name
  updated". A failed save keeps the values and shows the server message inline.
- **Links**: Security ("Password and two-factor"), Notifications, Privacy & data. Email stays
  read-only here; it is the sign-in identity.

---

## 7. Key Flows

### 7.1 First login → first tracked minute (target ≤ 3 min)

```text
Login → Dashboard (empty) → Onboarding card
  → [Install agent] download → tray login (device registered)
  → [Create project] name + key → project created
  → [Add item] title → item in backlog
  → Board → Start timer on item → Timer pill running
  → Toast: "Tracking AUTH-1. Screenshots are on — review them anytime."
```

Design notes: never show a blank dashboard; the checklist is the empty state. The agent download
includes a 3-step install guide with a "I've installed it" poll.

### 7.2 Delete a screenshot (trust-critical)

```text
My screenshots → Pending tab → card hover → Delete
  → ConfirmDialog (explicit consequence) → Delete permanently
  → Optimistic tombstone + toast "Screenshot deleted. It cannot be recovered."
  → (server) blob + embeddings destroyed, audit written
  → Manager view (later) shows tombstone only
```

Rules: the button is never hidden behind a menu; the countdown is always visible; a failed deletion
restores the card and explains the error; there is no "undo".

### 7.3 Sprint planning

```text
Project → Sprints → New sprint (name, goal, dates)
  → Planning: drag items from backlog to sprint; capacity bar updates
  → Start sprint (confirm: scope snapshot)
  → Board active; timer can attach
  → Complete sprint → carry-over dialog → summary
```

### 7.4 Invite a teammate

```text
Admin → Users → Invite
  → email + roles + teams → Send
  → row appears as "Invited" with resend/revoke
  → invitee accepts → status becomes Active
```

### 7.5 Manager reviews a day

```text
Reports → Monitoring → filters (team, yesterday)
  → summary strip → member timeline → screenshot grid
  → click thumbnail (audited) → drawer with capture time + task
  → tombstones visible as evidence of user deletion
```

---

## 8. Desktop Agent UI

Tray-first. The main window is only opened deliberately; the tray menu covers daily actions.

### 8.1 Tray menu

```text
NeatSprint
──────────────────────────────
● Tracking  AUTH-142  01:24:36
  Switch task…
  Pause
  Stop
──────────────────────────────
Screenshots: on (review 3)
Open NeatSprint
Settings
Quit
```

### 8.2 Main window

| Area | Contents |
| :--- | :--- |
| Header | logo, sync state (`Synced 1m ago` / `Offline — 12 items queued`), settings, minimise |
| Timer card | current task key/title, large elapsed time, Start/Pause/Stop, task switcher |
| Today | total tracked, sessions strip, idle time |
| Review strip | "3 screenshots waiting for review" with thumbnails and countdown |
| Footer | version, device name, privacy link |

### 8.3 Review tray

- Grid of pending captures with countdown badges.
- Click → preview (decrypted in memory), metadata (time, task, display).
- Actions: **Keep** (upload now), **Delete permanently** (confirm), close.
- Copy: "If you do nothing, this is shared with your team when the review window ends in 22 h 14 m."
- Amber banner: "Screenshots are only taken while your timer is running."

### 8.4 Agent states

| State | UI |
| :--- | :--- |
| Signed out | Every launch starts here: login window, device registration progress. Tokens from the previous run are discarded; the device registration and queued worklogs survive. |
| Idle (no timer) | Grey dot, "Not tracking" |
| Tracking | Amber dot, elapsed time, toast at each capture |
| Idle past the threshold | Clock keeps running; "idle Xm — logged separately" note (ADR-022); captures skip while idle |
| Offline | Cloud-off icon, queue count, "Still tracking locally" |
| Suspended by admin | Locked overlay with reason and contact |
| Revoked | Login screen, "This device was signed out by your admin" |
| Update available | Non-blocking banner with "Restart to update" |
| Error | Red banner with a specific cause and a diagnostics action |

### 8.5 Idle accounting (ADR-022, review per ADR-025)

There is no prompt and no auto-pause — the timer keeps running. Inactivity shorter than the
tenant setting `idle_threshold_minutes` (default 5) is not considered idle; once a continuous
idle period passes N, **the whole period counts as idle** (M, not M − N) and is recorded as its
own segment with the comment `IDLE at <idle-started-time>`.

- Top bar, past the threshold: `Running · idle 12m counted separately`.
- Stop dialog lists each period on its own line: `25m idle · IDLE at 13:10`, then
  `11m idle · IDLE at 14:11`; the total is shown as `idle 36m logged separately`.
- The timesheet shows one line per segment with its note and review state; supervisors approve,
  reject or reset each period. Only approved idle counts toward effective time. An approved
  segment's note is locked (owner sees a read-only note); a supervisor resets it to pending to
  allow a correction.
- Captures already stop while idle (5-minute skip); the same threshold setting governs both.

### 8.6 Stop confirmation

Stopping a timer asks what the user worked on; the text is optional and becomes the comment of the
time entry it creates. When the tracked task has a next workflow step, the dialog also offers an
optional status move.

```text
Stop tracking
00:42:18 on AUTH-142 · Fix the login redirect

What did you work on? (optional)
[ Saved as the comment of this time entry.      ]

Task status
( In progress → In review )  Click to move when you stop.
[Stop and queue]   [Cancel]
```

- `Ctrl+Enter` confirms; `Esc` or **Cancel** returns to tracking without stopping.
- An empty comment must still stop and queue the entry.
- The comment is kept through offline stops and sync retries.
- The status chip is off by default; clicking it toggles it to "Will move when you stop."
  The move is applied only after the entry is saved, and the next step follows
  `IN_PROGRESS → IN_REVIEW → DONE`. `DONE`, `BLOCKED` and `TODO` show no move option.
- If the status call fails, the entry is still saved and an error explains that the task did not
  move.

### 8.7 Start confirmation

Starting a task that is `IN_REVIEW` or `DONE` asks first, because the timer reopens completed work.

```text
Start this task?
AUTH-142 · Fix the login redirect

This task is In review. Starting the timer will move it to In progress.
[Start and move to In progress]   [Cancel]
```

- `DONE` uses "This task is Done."; both confirm to the same `IN_PROGRESS` transition.
- `TODO` starts without a prompt; `BLOCKED` is not moved by starting a timer.

### 8.8 Notifications

- Capture: `Screenshot taken · 10:42` (2 s, non-interactive, no thumbnail).
- Delete success: `Screenshot deleted permanently.`
- Sync failure: `Can't reach NeatSprint — your work is saved locally.`
- Revoked: persistent dialog.

---

## 9. Mobile App (Phase 2)

Screens: Sign in (biometric unlock), Home (my day), My work (list + detail), Timer remote,
Notifications, Chat, Profile.
Rules: read-first; status update and manual time are the only writes; chat is full-featured; no
screenshot review on mobile in P2 (desktop only) to avoid confusing the privacy story.
The API/storage/offline contract is [`MOBILE_GUIDE.md`](MOBILE_GUIDE.md).
`P2-T08` ships Sign in, Home, My work, item detail and Profile with the §2.2 tokens; `P2-T09` adds
status moves, the Log time modal, the offline banner and the Profile queue panel; `P2-T10` adds the
**Chat** tab (channel rail with unread badges and a live/offline pill), the thread (history paging,
composer, own-message tint, "Message deleted" tombstones, mark read), **Notifications** with a Home
bell badge and "Mark all read", and push/deep-link routing; `P2-T11` adds the Home **Timer running**
card with **Stop timer** (the desktop agent performs the stop, ADR-040).

---

## 10. Content & Microcopy

### 10.1 Voice

- Plain, calm, specific. Short sentences. No jargon, no exclamation marks, no blame.
- Always say what will happen, not just what the button does.
- Use "screenshot" (not "screen capture"), "review window" (not "grace period"), "your admin"
  (not "the administrator").

### 10.2 Standard strings

| Context | Copy |
| :--- | :--- |
| Empty project list | "No projects yet. Create one to start planning work." |
| Empty backlog | "This backlog is empty. Add your first item to get started." |
| No search results | "No matches for “{query}”. Try a different term or clear filters." |
| Delete screenshot title | "Delete this screenshot?" |
| Delete screenshot body | "Your manager will see that it was deleted, but never the image. This cannot be undone." |
| Delete confirm | "Delete permanently" |
| Delete success | "Screenshot deleted. It cannot be recovered." |
| Window closed | "The review window has closed. Contact your admin if this was a mistake." |
| Recording indicator tooltip | "Screenshots are taken at random intervals only while your timer is running." |
| Agent offline | "You're offline. NeatSprint is still tracking and will sync when you reconnect." |
| Permission denied | "You don't have permission to do that. Ask your admin if you need access." |
| Session expired | "Your session ended. Sign in again to continue." |
| Archive project | "Archive “{name}”? It becomes read-only and disappears from active views." |
| Invite sent | "Invitation sent to {email}." |
| Export ready | "Your export is ready. The link expires in 24 hours." |
| Aggregation mode | "Individual results are hidden because this team is smaller than {n} people." |
| Confirm sprint start | "Start “{name}”? Scope is saved as a snapshot for burndown and velocity." |

### 10.3 Dates, numbers, time

- Dates: `21 Nov 2026`; relative within 7 days (`Yesterday`, `Tue 18 Nov`).
- Time: 24-hour (`14:30`) in the tenant timezone from tenant settings; server-rendered
  monitoring, transparency, audit and device/user timestamps use that zone and label it.
- Durations: `1h 24m`, never `84m` in UI (exact seconds in tooltips).
- Numbers: locale-aware thousands separators; points shown without decimals unless half-points.

---

## 11. States (mandatory for every screen)

| State | Requirement |
| :--- | :--- |
| Loading | Skeleton matching final layout; no full-page spinner |
| Empty | Illustration/icon, one-sentence explanation, primary action |
| Filtered empty | Explains the filters applied + "Clear filters" |
| Error | What failed, whether data is safe, retry action, error id for support |
| Permission denied | What is missing and who to ask, no dead end |
| Offline | Banner with queue status; read-only caches marked "Last updated …" |
| Partial | Shows available data and flags what is missing |
| Success | Toast for actions; inline confirmation for settings |

---

## 12. Accessibility

- WCAG 2.1 AA baseline; AAA contrast for body text where the palette allows.
- Semantic landmarks: `header`, `nav`, `main`, `aside`; one `h1` per page.
- All interactive elements reachable by Tab in visual order; focus visible at all times.
- Drag-and-drop always has a keyboard alternative (documented per screen).
- Live regions announce toasts, save state, and timer changes (throttled to avoid chatter).
- Forms: explicit labels, `aria-describedby` for help/errors, error summary at the top on submit.
- Charts: data table alternative, patterns in addition to colour, accessible summaries.
- Images require alt text; decorative images are `alt=""`; screenshot thumbnails use
  "Screenshot of {task} at {time}" and never expose content in alt text.
- Motion: reduced-motion disables slides/scales; no autoplay animation.
- Target size: minimum 32×32 px (44×44 for mobile); spacing between targets ≥ 8 px.
- Screen-reader test matrix: NVDA + Chrome (Windows), VoiceOver + Safari (macOS/iOS).

---

## 13. Responsive Behaviour

| Breakpoint | Behaviour |
| :--- | :--- |
| ≥ 1440 px | Full shell, 5 board columns visible, right drawer 640 px |
| 1280–1439 | Sidebar icons-only optional, board horizontal scroll |
| 1024–1279 | Sidebar collapsible, tables drop secondary columns |
| 768–1023 | Drawer full-width, reports stack, board scrolls |
| < 768 | Bottom nav, single column, item drawer full-screen, tables become cards |

No horizontal page scroll at any breakpoint. Board columns scroll inside their container.

---

## 14. Design Deliverables & Handoff

| Item | Location |
| :--- | :--- |
| Tokens (source of truth) | `services/neatsprint-web/src/styles/tokens.css` + Tailwind config |
| Component gallery | `/design` route (dev/staging only) |
| Screen specs | this document |
| Copy deck | §10 + `services/neatsprint-web/src/i18n/en.json` |
| Icon set | Lucide via `lucide-react` |
| Assets | `services/neatsprint-web/public/brand/` |

Rules: no hard-coded hex values in components; no custom font sizes outside the scale; any new
component must be added to `/design` and documented here before use in a feature.

---

## 15. UI Acceptance Checklist (per milestone)

- [x] Every screen in this document exists with empty/error states *(route `loading.tsx` removed in v1.0.2; see §16)*
- [ ] All copy matches §10 and is externalised in `en.json`
- [x] Keyboard-only path works for every primary flow
- [x] axe: zero serious/critical violations on all routes
- [x] Light and dark themes reviewed
- [x] 1024 px and 1440 px layouts reviewed
- [x] No colour-only status encoding
- [x] Destructive actions name the object and consequence
- [x] Privacy affordances visible on every relevant screen (dashboard, gallery, agent tray)
- [x] Design page updated with new components

---

## 16. Required Improvements (Post-v1.0.2 Review)

The following UI/UX gaps and alignment items were identified during the post-v1.0.2 review:

- [x] **IMP-UX-01 (Enable `Reports` in desktop sidebar navigation — S2)**: In
  `services/neatsprint-web/src/components/app-shell.tsx:52`, `Reports` is still marked
  `enabled: false` without `href: "/reports"`, even though `/reports` and all sub-reports shipped in
  M4 and are linked on mobile nav and the dashboard (`IMP-T03`).
- [x] **IMP-UX-02 (Gate Backlog `New item` on `task:item:create` — S2)**:
  `projects/[id]/backlog/page.tsx:87` passes `canEdit` (`task:item:edit`) to `BacklogClient`, which
  uses it to gate the **New item** button. Because `MEMBER` holds `task:item:create` but not
  `task:item:edit`, members cannot create backlog items in the UI. Pass a separate `canCreate` prop
  (`IMP-T03`).
- [x] **IMP-UX-03 (Project sub-navigation `Settings` tab — S2)**: The project sub-navigation on
  `Board`, `Backlog` and `Planning` pages only shows `Board | Backlog | Planning`, omitting the
  `Settings` tab (`/projects/:id/settings`) which only appears when already on the Settings page
  (`IMP-T03`). Done in `IMP-T19` — Planning now carries the Settings tab.
- [ ] **IMP-UX-04 (Live topbar timer pill — S2)**: The topbar timer indicator in `AppShell`
  (`app-shell.tsx:148`) is hardcoded to `"No timer running"`. Connect it to
  `/api/session/work/current` so it displays the active session (`● hh:mm:ss · KEY`) and allows
  stopping the timer per §4 (`IMP-T03`).
- [x] **IMP-UX-05 (Reconcile IA route paths in §3)**: Update §3 Information Architecture to reflect
  the canonical implemented routes (`/projects/:id/planning` instead of `/sprints`, `/timesheet`
  instead of `/me/timesheet`, inline team member cards on `/teams`, and modules inside
  `/admin/settings`). **Done 2026-12-07**: §3 now matches the app, including `/me/privacy`,
  `/me/security`, `/monitor` and the report screens.
- [x] **IMP-UX-06 (Client-safe loading states & Next.js 16 streaming)**: Route-level `loading.tsx`
  files were removed in `v1.0.2` because Next.js 16 standalone streaming left pages stuck on
  `"Loading…"`. Provide client-side transition skeletons or resolve the Next.js 16 RSC streaming
  issue so §11 Loading state is met without hanging navigation. Done in `IMP-T19`: a root
  `loading.tsx` renders the shell plus `PageSkeleton`; Playwright navigation across projects,
  admin and board completes normally.
- [ ] **IMP-UX-07 (Externalise UI copy to `src/i18n/en.json` & link legal pages)**: Extract inline
  component strings into `services/neatsprint-web/src/i18n/en.json` (§14) and add footer links to
  Terms, Privacy Policy, DPA and Monitoring Disclosure (`IMP-T10`).

> **2026-12-05 audit note** (full review in [`UX_REVIEW.md`](UX_REVIEW.md)): IMP-UX-01 and IMP-UX-02
> are delivered and verified in code (`IMP-T03`, 2026-11-29). IMP-UX-03 and IMP-UX-06 closed in
> `IMP-T19` on 2026-12-07 (Planning Settings tab; root loading skeleton). IMP-UX-04 is **partial** —
> the pill is live but shows no task key, dot or stop action (`UX-W-04`). IMP-UX-07
> remains open and is echoed in `UX_REVIEW.md` §8.

---

**End of UI/UX Design**
