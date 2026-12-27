# Chat Guide

Audience: everyone who uses `/chat`, plus workspace admins who configure channels. The wire contract
is in [`API_REFERENCE.md`](API_REFERENCE.md); the design detail is in the contributor-only
`API_SPEC.md` §2.9, and the design is ADR-030 (chat) and ADR-033 (daily scrum).

## 1. Who can see what

Chat is **team-scoped**: a channel belongs to a team, and only that team's members can read or post
in it. Membership comes from the Team service on every access (cached briefly); a failed membership
lookup denies access rather than guessing.

| Permission | Roles | What it allows |
| :--- | :--- | :--- |
| `chat:channel:view` | all roles | See team channels, history and presence |
| `chat:message:send` | member and above | Post, edit own messages, post a scrum update |
| `chat:channel:manage` | manager, lead, admin, owner | Create/rename/archive channels, configure the daily scrum |
| `chat:message:moderate` | manager, lead, admin, owner | Read the report queue, delete any message |

Managers can list channels across the tenant for moderation, but they still must be a team member to
post. Non-members get `404` for a channel rather than learning that it exists.

## 2. Channels and messages

- **Channels** appear in the left rail with an unread badge. The rail shows only channels your teams
  own; managers see all tenant channels. Unread counts exclude your own messages and reset when you
  open the channel.
- **Creating a channel** (managers) uses the **New channel** form at the bottom of the rail: a name
  and a team. Names are unique per team; the duplicate error is `409 channel_exists`.
- **History** loads the latest 50 messages; **Load earlier messages** pages backwards.
- **Messages** show author, time and an "edited" marker. Your own messages are tinted.
- **Editing** is allowed for 15 minutes (`CHAT_EDIT_WINDOW_MINUTES`); after that the API returns
  `409 edit_window_closed`. You can delete your own message; moderators can delete any.
- **Mentions** are stored as `@[Display Name](uuid)` tokens. The composer inserts the token; the API
  validates the ids and accepts at most 20 mentions per message.
- **Sending is rate-limited** to 30 messages/minute per user by default
  (`CHAT_RATE_LIMIT_PER_MINUTE`). Exceeding it returns `429 rate_limited` with `Retry-After`; the
  draft is kept.
- **Archived channels** are read-only; new messages return `409 channel_archived`.
- **Live updates** (messages, edits, deletions, typing, presence) arrive over a single-use-ticket
  WebSocket. If the socket cannot connect, the "offline" pill shows and the client retries; history
  still loads over HTTP.

## 3. Presence

The online indicator lists who is connected and from which client: monitor (Web), laptop (Desktop
app), phone (Mobile app). The current user is marked "(you)". Presence is refreshed by socket
activity and expires after 120 seconds, so a crashed client disappears within about two minutes.
Presence is presentation only — it never grants access.

## 4. Daily scrum

The daily scrum is one scheduled prompt plus a fixed three-section template.

**Managers configure it** with **Reminder** in the channel header:

- **Post a prompt each day** turns the reminder on or off.
- **Time (UTC)** is the minute the prompt is posted. Times are UTC because the workspace has no
  tenant timezone; enabling without a time is rejected.
- **Prompt (optional)** replaces the default wording. Leave it blank to use
  "Daily scrum: post your **Yesterday**, **Today** and **Blockers**."

The channel header shows "Daily scrum prompt at HH:MM UTC" while it is enabled. The service polls
once a minute and posts **at most one prompt per channel per UTC day**; the daily claim is a
conditional database update, so restarts and multiple replicas cannot double-post.

**Everyone posts** with **Daily scrum** in the channel header. The drawer asks for Yesterday, Today
and Blockers; empty answers render as "—". The service renders one message:

```text
**Yesterday**
Fixed the gateway bug

**Today**
Ship the reminder job

**Blockers**
None
```

The scheduled prompt is a **system message**: it shows as a dashed "Daily scrum" card, has no
author, cannot be edited or reported, and counts as unread for everyone. Only moderators can delete
it. Posting an update requires channel membership and `chat:message:send`, and uses the same rate
limit and retry-safe `client_id` as a normal message.

Deferred: per-user timezones, nudging people who have not answered, and skip days. Do not promise
those in demos.

## 5. Reporting and moderation

- **Report** appears on other people's messages (not your own, deleted, or system messages). Choose
  Spam, Harassment or abuse, Off topic, or Something else, with optional detail.
- One report per `(message, reporter)` is stored; repeat submissions return the original report
  without revealing other reporters.
- Your name is visible to moderators. The message author is not notified automatically.
- **Moderators** see **Reports (n)** in the header. The queue shows the channel, reporter, reason,
  detail and a snapshot of the message. **Delete message** soft-deletes it (everyone sees "Message
  deleted" live) and resolves sibling reports; **Dismiss** keeps the message. A resolved report
  cannot be resolved again (`409 report_resolved`).

## 6. Troubleshooting

| Symptom | Meaning | Action |
| :--- | :--- | :--- |
| `403 permission_denied` when posting | You can read this channel but are not on its team | Ask a manager to add you to the team |
| `404 not_found` for a channel | You are not a member (existence is not disclosed) | Same as above |
| `429 rate_limited` | More than the per-minute send limit | Wait for `Retry-After`; the draft stays |
| `409 channel_archived` | The channel was archived | Use an active channel |
| `409 edit_window_closed` | The 15-minute edit window passed | Send a correction instead |
| "offline" pill | The WebSocket could not connect | Check the gateway; HTTP history still works |
| A prompt did not appear | Reminder is off, no time is set, or today's prompt already posted | Check **Reminder**; it is once per UTC day |
| Someone shows online after leaving | Presence expires after 120 s | Wait for the next presence update |
| `503 dependency_unavailable` | The Team service could not confirm membership | Retry; the chat API fails closed |
