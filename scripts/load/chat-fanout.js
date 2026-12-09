import http from "k6/http";
import ws from "k6/ws";
import { check, sleep } from "k6";
import { Counter, Rate, Trend } from "k6/metrics";

// Chat fan-out benchmark (P2-T15).
//
// One channel, N subscribers on the ticket WebSocket, and a single publisher sending
// sequential messages over HTTP. Every subscriber records end-to-end fan-out latency
// (server `created_at` to client receive) and any sequence gaps, so a lost fan-out is
// visible as `fanout_gaps` rather than hidden in the average.

const fanoutLatency = new Trend("fanout_latency", true);
const sendLatency = new Trend("send_latency", true);
const fanoutGaps = new Counter("fanout_gaps");
const received = new Counter("fanout_messages");
const connectFailures = new Rate("connect_failures");

const VUS = Number(__ENV.VUS || 100);
const RATE = Number(__ENV.RATE || 20);
const HOLD_SECONDS = Number(__ENV.HOLD_SECONDS || 40);
const SEND_DURATION = Number(__ENV.SEND_DURATION || 25);
const BASE = __ENV.BASE_URL || "http://host.docker.internal:8000/api/v1";
const WS_URL = __ENV.WS_URL || "ws://host.docker.internal:8000/api/v1/chat/ws";

export const options = {
  setupTimeout: "60s",
  scenarios: {
    subscribers: {
      executor: "per-vu-iterations",
      exec: "subscribe",
      vus: VUS,
      iterations: 1,
      maxDuration: `${HOLD_SECONDS + 10}s`,
      gracefulStop: "5s",
    },
    publisher: {
      executor: "constant-vus",
      exec: "publish",
      vus: 1,
      startTime: "8s",
      duration: `${SEND_DURATION}s`,
      gracefulStop: "5s",
    },
  },
  thresholds: {
    http_req_failed: ["rate<0.001"],
    connect_failures: ["rate<0.01"],
    send_latency: ["p(95)<500"],
    fanout_latency: ["p(95)<1000", "p(99)<2500"],
    ws_connecting: ["p(95)<3000"],
  },
};

function login(email) {
  const response = http.post(
    `${BASE}/auth/login`,
    JSON.stringify({ email, password: "NeatSprint!2026" }),
    { headers: { "Content-Type": "application/json" }, tags: { endpoint: "login" } },
  );
  check(response, { "login ok": (r) => r.status === 200 });
  return {
    token: response.json("data.access_token"),
    id: response.json("data.user.id"),
  };
}

export function setup() {
  const accounts = [
    "owner@acme-labs.com",
    "admin@acme-labs.com",
    "manager@acme-labs.com",
    "lead@acme-labs.com",
    "member@acme-labs.com",
    "viewer@acme-labs.com",
  ].map(login);
  const owner = accounts[0].token;
  const auth = { headers: { Authorization: `Bearer ${owner}` } };

  const teams = http.get(`${BASE}/teams`, auth).json("data") || [];
  const team = teams.find((row) => row.name === "Backend Squad") || teams[0];
  for (const account of accounts.slice(1)) {
    // Idempotent enough for a benchmark: 409 just means the user is already a member.
    http.post(`${BASE}/teams/${team.id}/members`, JSON.stringify({ user_id: account.id }), {
      headers: { Authorization: `Bearer ${owner}`, "Content-Type": "application/json" },
    });
  }

  const name = `load-fanout-${Date.now()}`;
  const created = http.post(
    `${BASE}/chat/channels`,
    JSON.stringify({ team_id: team.id, name }),
    { headers: { Authorization: `Bearer ${owner}`, "Content-Type": "application/json" } },
  );
  check(created, { "channel created": (r) => r.status === 201 });

  // Spread subscribers over users: ticket minting is limited per user, and a real
  // tenant would not have hundreds of sockets on one account.
  return {
    tokens: accounts.map((account) => account.token),
    owner,
    channelId: created.json("data.id"),
    name,
  };
}

export function subscribe(data) {
  const token = data.tokens[__VU % data.tokens.length];
  const ticket = http.post(
    `${BASE}/chat/tickets`,
    JSON.stringify({ client: "WEB" }),
    {
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      tags: { endpoint: "ticket" },
    },
  );
  if (ticket.status !== 200) {
    connectFailures.add(true);
    return;
  }

  let lastSeq = 0;
  const response = ws.connect(
    `${WS_URL}?ticket=${ticket.json("data.ticket")}`,
    { tags: { endpoint: "ws" } },
    (socket) => {
      socket.on("open", () => {
        connectFailures.add(false);
        socket.send(JSON.stringify({ type: "subscribe", channel_id: data.channelId }));
      });
      socket.on("message", (raw) => {
        let event;
        try {
          event = JSON.parse(raw);
        } catch (error) {
          return;
        }
        if (event.type === "message" && event.channel_id === data.channelId) {
          received.add(1);
          const match = /loadseq:(\d+)/.exec(event.message.body || "");
          if (match) {
            const seq = Number(match[1]);
            if (lastSeq > 0 && seq > lastSeq + 1) {
              fanoutGaps.add(seq - lastSeq - 1);
            }
            if (seq > lastSeq) lastSeq = seq;
          }
          const sentAt = Date.parse(event.message.created_at);
          if (!Number.isNaN(sentAt)) {
            const latency = Date.now() - sentAt;
            if (latency >= 0) fanoutLatency.add(latency);
          }
        }
      });
      socket.on("error", () => connectFailures.add(true));
      // ws.connect stays active until the socket closes; closing on a timer holds the
      // connection for the scenario duration while k6 still dispatches `message` events.
      socket.setTimeout(() => socket.close(), HOLD_SECONDS * 1000);
    },
  );
  if (response && response.status !== 101) connectFailures.add(true);
}

export function publish(data) {
  const headers = {
    Authorization: `Bearer ${data.owner}`,
    "Content-Type": "application/json",
  };
  const end = Date.now() + SEND_DURATION * 1000;
  let seq = 1;
  while (Date.now() < end) {
    const started = Date.now();
    const response = http.post(
      `${BASE}/chat/channels/${data.channelId}/messages`,
      JSON.stringify({ body: `loadseq:${seq}` }),
      { headers, tags: { endpoint: "send" } },
    );
    sendLatency.add(Date.now() - started);
    check(response, { "message sent": (r) => r.status === 201 });
    seq += 1;
    sleep(1 / RATE);
  }
}

export function teardown(data) {
  if (!data.channelId) return;
  http.del(`${BASE}/chat/channels/${data.channelId}`, null, {
    headers: { Authorization: `Bearer ${data.owner}` },
  });
}
