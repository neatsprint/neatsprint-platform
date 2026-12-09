# Chat Fan-out Load Test

Date: 2026-12-09 · Tool: k6 (Docker) · Script: `scripts/load/chat-fanout.js` · Task: `P2-T15`

## Scenario

One channel in the demo **Backend Squad** team. Subscribers hold a ticket-authenticated WebSocket
and subscribe to the channel; one publisher posts sequential `loadseq:<n>` messages over HTTP. Each
subscriber records:

- **fan-out latency** — server `created_at` to client receive (same host, so clocks align);
- **sequence gaps** — a missed message shows as `fanout_gaps` instead of disappearing into an
  average;
- connect/upgrade failures and HTTP send latency (`NFR-PERF-02`).

Subscribers are spread over five demo accounts because ticket minting is rate-limited per user, and
a real tenant would not have hundreds of sockets on one account.

## Results

Local Docker Desktop, chat container limited to `cpus: 1.0`, `mem_limit: 512m`.

| Subscribers | Effective publish rate | Fan-out delivered | p95 fan-out | Max | Connect failures | Send p95 |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 50 | ~8 msg/s | ~400 msg/s | **15 ms** | 24 ms | 0 / 50 | 29 ms |
| 200 | ~10 msg/s | ~2,150 msg/s | **35 ms** | 94 ms | 0 / 200 | 54 ms |

At 200 sockets the chat container peaked at **226 MiB / 512 MiB**, used about one full core while
the 200 sockets connected, then settled around 25% of a core for the rest of the run. No message
was lost: sequence-gap counting reported zero gaps in both runs, and no socket was refused.

An exploratory 500-subscriber run connected all 500 sockets but is **not** a usable latency result:
the k6 client itself saturated (the publisher VU issued no sends) while presence connect/disconnect
broadcasts alone reached ~5.2k messages/s. The chat container pinned its single core and reached
338 MiB. Treat it as the end of the comfortable single-container range on this profile, not a
throughput figure.

## Connection limit fixed

The first 50-socket run failed on exactly 20 sockets. `/api/v1/chat/ws` was routed through the
`ratelimit-auth` middleware — the **30 requests/minute per IP** limiter meant for login — so a load
test, an office behind one NAT address, or a browser reconnect storm could not open more than 30
sockets per minute. The upgrade is already authenticated by a single-use ticket minted through the
per-user rate-limited HTTP API, so the WebSocket router no longer applies an IP limiter:

```yaml
# before
middlewares: [cors, security-headers, compress, ratelimit-headers-auth, errors-5xx, ratelimit-auth]
# after
middlewares: [cors, security-headers, compress, errors-5xx]
```

After the fix, 0 of 50 and 0 of 200 upgrades failed. Ticket minting stays protected by
`ratelimit-user` (600/min per user, burst 100), so connection churn is still bounded per account.

## Tuning guidance

- **Scale out, not up.** One uvicorn worker per container, and every socket holds its own Redis
  Pub/Sub subscription. Presence and fan-out are shared through Redis, so replicas serve the same
  stream and a subscriber can land on any instance. The local `cpus: 1.0` cap is the ceiling
  visible above.
- **200–300 sockets per single-core container** is the comfortable range on this profile with
  headroom; beyond that, add replicas before raising CPU.
- **Keep the default `--ws-max-queue` (32)** until a burst benchmark shows drops. The 200-socket
  steady run had no losses.
- **`CHAT_RATE_LIMIT_PER_MINUTE`** (compose, default 30) governs HTTP sends. The benchmark raises it
  so the publisher is not the bottleneck; tenants should keep a human-typing policy and let fan-out
  scale independently.
- The gateway's file provider does not always notice edits through a Windows bind mount; restart
  the gateway after changing `services/neatsprint-apigw/dynamic/*.yml`.

## What this does not prove

TLS/network overhead, multi-replica fan-out, browser clients (one socket each in this script),
Redis failover/reconnect, or larger channels than the demo team. Those belong to the Phase 3 scale
benchmark.

## Reproduce

```bash
# 1. remove the per-user send guard for the benchmark and apply the gateway router
$env:CHAT_RATE_LIMIT_PER_MINUTE="100000"; docker compose up -d neatsprint-chat
docker compose restart gateway

# 2. 200 subscribers, ~10 msg/s, 40 s hold
Get-Content -Raw scripts/load/chat-fanout.js | docker run --rm -i `
  -e VUS=200 -e RATE=10 -e HOLD_SECONDS=40 -e SEND_DURATION=25 grafana/k6 run -

# 3. restore defaults
docker compose up -d neatsprint-chat
```
