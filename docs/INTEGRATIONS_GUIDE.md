# Integrations Guide

Audience: workspace admins and project managers configuring GitHub linking, API keys and outbound
webhooks. The public contract is [`API_REFERENCE.md`](API_REFERENCE.md); the contributor-only
design detail is in `API_SPEC.md` §2.2 and §2.4. The ADRs are ADR-028 (GitHub),
ADR-029 (API keys/webhooks) and ADR-027 (notifications).

Everything below is managed in the web app at **Admin → Integrations** (tenant keys and webhooks)
or **Project → Settings → GitHub** (repository linking).

## 1. GitHub commit and PR linking

NeatSprint links commits and pull requests to backlog items by **item key**, using a repository
webhook — no GitHub App installation and no repository OAuth scopes.

### Set it up

1. Open the project → **Settings → GitHub** → **Connect repository**.
2. Enter `owner/repo` and choose whether a merged PR should move linked items to **DONE**
   (`auto_done_on_merge`).
3. Copy the one-time **secret** and the **webhook URL** shown. The secret is never shown again;
   remove and re-add the mapping if it is lost.
4. In GitHub → repository → **Settings → Webhooks → Add webhook**:
   - **Payload URL**: the URL from step 3.
   - **Content type**: `application/json`.
   - **Secret**: the secret from step 3.
   - **Events**: at least **Pushes** and **Pull requests**.

### What gets linked

Item keys look like `PROJ-123` and are matched case-insensitively in commit messages, PR titles,
PR bodies and branch names. The project key must match the project the repository is mapped to.

- A `push` links commits that mention a key and records the short SHA, message and author.
- A `pull_request` links the PR and tracks `OPEN` / `CLOSED` / `MERGED`.
- With `auto_done_on_merge` on, a merged linked PR triggers a normal status transition to `DONE`
  (subject to the same transition rules as the board; an invalid transition is ignored).
- Unsupported events are acknowledged with `202` and ignored.
- Linked commits and PRs appear in the item drawer → **Links**.

### Security

- GitHub signs the raw body with `X-Hub-Signature-256: sha256=<hmac>`; the receiver verifies it with
  the mapping secret before parsing anything. A bad or missing signature returns `401`.
- The receiver path is public only for `/tasks/github/webhook/{linkId}`; the HMAC is the auth.
- Delivery is idempotent per event/commit, so GitHub retries do not duplicate links.

## 2. API keys

API keys are for scripts and services that read tenant data without a human session.

1. **Admin → Integrations → API keys → New key**.
2. Name the key, pick **scopes** (permission codes such as `task:item:view`) and an expiry.
3. Copy the key once — it is stored as a SHA-256 hash and the plaintext is never shown again.

Scopes must be a subset of the creating user's permissions; integration management
(`core:apikey:manage`, `core:webhook:manage`) can never be granted to a key. Revoking a key is
immediate for new exchanges; tokens already issued keep working until they expire.

### Exchange a key for a token

```http
POST /api/v1/auth/api-key/exchange
X-API-Key: ns_live_ab12cd34ef56_…
```

```json
{ "data": { "access_token": "eyJ…", "token_type": "bearer", "expires_in": 900,
  "scopes": ["task:item:view"], "tenant_id": "018f…" } }
```

The token behaves like a normal 15-minute access token on every gateway route, with
`roles=["API_KEY"]` and only the key's scopes. Cache it until expiry and exchange again. A revoked or
expired key returns `401 invalid_api_key`. The exchange endpoint is public but rate-limited; do not
exchange on every request.

## 3. Outbound webhooks

NeatSprint can POST tenant events to your endpoint.

1. **Admin → Integrations → Webhooks → New webhook**.
2. Enter a name, an absolute `https://` URL and the event types to receive.
3. Copy the signing secret (one-time) and configure your receiver.

The catalogue currently includes:

| Event | Fires when |
| :--- | :--- |
| `item.created` / `item.updated` / `item.deleted` | A backlog item changes |
| `item.transitioned` | An item changes status |
| `item.assigned` | An item is assigned or unassigned |
| `sprint.started` / `sprint.completed` | Sprint lifecycle |
| `time_entry.recorded` | A time entry is created |
| `work.session_started` / `work.session_stopped` | A timer session starts or stops |
| `screenshot.deleted` | An owner deletes a screenshot (metadata only) |
| `webhook.test` | Sent by **Test** in the UI |

### Payload and signature

```http
POST /your/endpoint
X-NeatSprint-Signature: sha256=<hmac>
X-NeatSprint-Event: item.transitioned
X-NeatSprint-Delivery: 018f…
Content-Type: application/json
```

```json
{ "id": "018f…", "type": "item.transitioned", "occurred_at": "2026-12-09T09:30:00Z",
  "tenant_id": "018f…", "aggregate_id": "018f…", "actor_id": "018f…", "version": 1,
  "data": { "key": "PROJ-123", "from": "IN_PROGRESS", "to": "DONE" } }
```

Verify by computing HMAC-SHA256 over the **raw request body** with the endpoint secret and comparing
it to the hex digest after `sha256=`. Reject the request before parsing if it does not match. Use
`X-NeatSprint-Delivery` to deduplicate retries.

### Delivery

- Five attempts with 30 s / 2 min / 10 min / 1 h / 6 h backoff. A non-2xx response, timeout or
  blocked destination counts as a failure.
- The delivery log (**Log** on the endpoint) shows `PENDING` / `DELIVERED` / `FAILED`, attempts,
  response status and the last error.
- Destinations resolving to private or loopback addresses are refused. Local development can opt in
  with `WEBHOOK_ALLOW_PRIVATE_HOSTS=true`; never enable that in production.
- Disabling an endpoint stops new deliveries without deleting its log.

## 4. Notifications

Assignment notifications are delivered in-app and by digest-safe email. Users choose per-type
channels at **Me → Notifications**; security mail (password resets, invitations, device approvals)
always sends and cannot be disabled. Mobile push uses the registered device tokens from
`POST /iam/me/push-tokens`; provider sends arrive with the mobile client (`P2-T10`).

## 5. Troubleshooting

| Symptom | Meaning | Action |
| :--- | :--- | :--- |
| GitHub webhook shows `401` | Signature missing or wrong secret | Re-copy the secret; content type must be `application/json` |
| GitHub deliveries `202` but nothing links | Event type not push/PR, or no key in the text | Check the commit/PR/branch contains `PROJ-123` |
| Item not linked | Key belongs to another project or the repo is mapped elsewhere | Check the project key and mapping |
| Auto-DONE did not fire | Toggle is off, PR not merged, or the transition is invalid | Check the mapping and the item's workflow |
| API key `401 invalid_api_key` | Revoked, expired or wrong tenant | Create a new key |
| API key works but `403` on a route | The key's scopes do not include that permission | Widen scopes (still limited to the creator's own) |
| Webhook delivery `FAILED` | Non-2xx, timeout, or blocked private address | Check the log's last error; verify the endpoint is public |
| Webhook never arrives | Endpoint disabled or no matching event | Re-enable it and send a **Test** delivery |
| Test delivery arrives but HMAC fails | Signing secret mismatch or body was re-serialised | Verify against the raw bytes |
