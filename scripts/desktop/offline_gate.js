// 4-hour offline capture+sync gate run.
//
// Assumes a signed-in agent is running with the embedded UI and a CDP port:
//   WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=9222 \
//   NEATSPRINT_API_BASE=http://localhost:8000/api/v1 <exe>
//
// The script starts the timer online, restarts the agent pointed at a blackhole API
// (127.0.0.1:9) so only the agent is offline, waits OFFLINE_MINUTES, stops the timer
// offline (queueing the entry), restarts the agent online and waits for the queue to
// drain. Everything else on the machine keeps working.
//
// Run from services/neatsprint-web so Playwright resolves:
//   NODE_PATH=node_modules OFFLINE_MINUTES=240 node ../../scripts/desktop/offline_gate.js

const { chromium } = require("playwright");
const { spawn, spawnSync } = require("child_process");
const fs = require("fs");
const path = require("path");

const API = process.env.NEATSPRINT_GATE_API || "http://localhost:8000/api/v1";
const EXE =
  process.env.NEATSPRINT_GATE_EXE ||
  path.resolve(
    __dirname,
    "../../services/neatsprint-desktop/src-tauri/target/debug/neatsprint-agent.exe",
  );
const OFFLINE_MINUTES = Number(process.env.OFFLINE_MINUTES || 240);
const OFFLINE_BASE = process.env.NEATSPRINT_OFFLINE_BASE || "http://127.0.0.1:9/api/v1";
const REPORT =
  process.env.OFFLINE_REPORT || path.join(process.cwd(), "offline-gate-report.json");
const CDP = "http://127.0.0.1:9222";

const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

function log(message) {
  console.log(`[${new Date().toISOString()}] ${message}`);
}

async function waitCdp(timeoutMs = 60000) {
  const deadline = Date.now() + timeoutMs;
  while (Date.now() < deadline) {
    try {
      const response = await fetch(`${CDP}/json/version`);
      if (response.ok) return;
    } catch {
      // not up yet
    }
    await sleep(1000);
  }
  throw new Error("the agent did not expose the CDP port");
}

async function connect() {
  await waitCdp();
  const browser = await chromium.connectOverCDP(CDP);
  const page = browser.contexts().flatMap((context) => context.pages())[0];
  if (!page) throw new Error("no agent page found");
  return { browser, page };
}

async function invoke(page, command, args) {
  return page.evaluate(
    ([cmd, payload]) => window.__TAURI_INTERNALS__.invoke(cmd, payload),
    [command, args ?? {}],
  );
}

function killAgent() {
  spawnSync("taskkill", ["/IM", "neatsprint-agent.exe", "/F"], { stdio: "ignore" });
}

function launchAgent(apiBase) {
  const child = spawn(EXE, [], {
    detached: true,
    stdio: "ignore",
    env: {
      ...process.env,
      NEATSPRINT_API_BASE: apiBase,
      WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS: "--remote-debugging-port=9222",
    },
  });
  child.unref();
}

async function login() {
  const response = await fetch(`${API}/auth/login`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      email: "owner@acme-labs.com",
      password: "NeatSprint!2026",
    }),
  });
  if (!response.ok) throw new Error(`login failed: ${response.status}`);
  return (await response.json()).data.access_token;
}

async function api(token, route) {
  const response = await fetch(`${API}${route}`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  return { status: response.status, body: await response.json().catch(() => null) };
}

(async () => {
  const report = {
    startedAt: new Date().toISOString(),
    offlineMinutes: OFFLINE_MINUTES,
    phases: {},
  };

  // Phase 1: online start, so the server has a work + monitoring session.
  let { browser, page } = await connect();
  let timer = await invoke(page, "timer_status");
  if (timer.state !== "idle" && timer.state !== "stopped") {
    await invoke(page, "timer_stop");
    await page.waitForTimeout(2000);
  }
  await invoke(page, "timer_start", { itemId: null });
  await page.waitForTimeout(2500);
  timer = await invoke(page, "timer_status");
  const token = await login();
  const online = await api(token, "/work/current");
  const onlineSession = online.body?.data ?? null;
  report.phases.online_start = {
    timer_state: timer.state,
    server_session: onlineSession?.id ?? null,
    at: new Date().toISOString(),
  };
  log(`online start: timer=${timer.state} session=${onlineSession?.id ?? "none"}`);
  if (timer.state !== "running" || !onlineSession) {
    throw new Error("the online start did not create a running session");
  }
  await browser.close();

  // Phase 2: restart the agent with a blackhole API -> only the agent is offline.
  killAgent();
  await sleep(2500);
  launchAgent(OFFLINE_BASE);
  ({ browser, page } = await connect());
  timer = await invoke(page, "timer_status");
  if (timer.state === "paused") {
    // The crash-safe timer pauses after a >10 s absence; resume for the offline run.
    await invoke(page, "timer_resume");
    await page.waitForTimeout(1500);
    timer = await invoke(page, "timer_status");
  }
  report.phases.offline_start = {
    timer_state: timer.state,
    elapsed_seconds: timer.elapsedSeconds,
    at: new Date().toISOString(),
  };
  log(`offline start: timer=${timer.state} elapsed=${timer.elapsedSeconds}s`);
  if (timer.state !== "running") {
    throw new Error("the timer did not survive the offline restart");
  }

  const offlineStart = Date.now();
  const deadline = offlineStart + OFFLINE_MINUTES * 60 * 1000;
  const samples = [];
  while (Date.now() < deadline) {
    const remaining = deadline - Date.now();
    await sleep(Math.min(remaining, 30 * 60 * 1000));
    const current = await invoke(page, "timer_status");
    const sync = await invoke(page, "sync_status");
    samples.push({
      at: new Date().toISOString(),
      state: current.state,
      elapsed_seconds: current.elapsedSeconds,
      pending_screenshots: sync.pendingScreenshots,
      pending_worklogs: sync.pendingWorklogs,
      last_error: sync.lastError,
    });
    report.phases.offline_samples = samples;
    log(
      `offline sample: state=${current.state} elapsed=${current.elapsedSeconds}s ` +
        `captures_queued=${sync.pendingScreenshots}`,
    );
  }

  // Phase 3: stop offline, then bring the agent back online and drain the queue.
  const stopped = await invoke(page, "timer_stop");
  await page.waitForTimeout(3000);
  const queued = await invoke(page, "sync_status");
  report.phases.offline_stop = {
    stopped_seconds: stopped.stoppedSeconds,
    pending_worklogs: queued.pendingWorklogs,
    pending_screenshots: queued.pendingScreenshots,
    at: new Date().toISOString(),
  };
  log(
    `offline stop: seconds=${stopped.stoppedSeconds} queued entries=${queued.pendingWorklogs} ` +
      `captures=${queued.pendingScreenshots}`,
  );
  await browser.close();

  killAgent();
  await sleep(2500);
  launchAgent(API);
  ({ browser, page } = await connect());

  let finalSync = null;
  const syncDeadline = Date.now() + 90 * 60 * 1000;
  while (Date.now() < syncDeadline) {
    await sleep(15000);
    finalSync = await invoke(page, "sync_status");
    log(
      `sync: pending ${finalSync.pendingWorklogs} worklogs, ` +
        `${finalSync.pendingScreenshots} captures, error=${finalSync.lastError ?? "none"}`,
    );
    if (finalSync.pendingWorklogs === 0 && finalSync.pendingScreenshots === 0) break;
    await invoke(page, "sync_now").catch(() => null);
  }

  // Phase 4: server-side reconciliation (fresh token; access tokens are 15 min).
  const evidenceToken = await login();
  const cutoff = new Date(Date.parse(report.startedAt) - 5 * 60 * 1000).toISOString();
  const sheet = await api(evidenceToken, "/work/timesheet?from=2020-01-01&to=2030-01-01");
  const entries = (sheet.body?.data?.entries ?? []).filter(
    (entry) => entry.started_at >= cutoff,
  );
  const shots = await api(evidenceToken, "/monitor/screenshots/mine");
  const captures = (shots.body?.data ?? []).filter(
    (row) => row.captured_at >= cutoff,
  );
  const uniqueCaptures = new Set(captures.map((row) => row.captured_at));

  report.phases.reconnect = {
    final_sync: finalSync,
    server_entries: entries.map((entry) => ({
      id: entry.id,
      started_at: entry.started_at,
      duration_seconds: entry.duration_seconds,
    })),
    server_captures: captures.length,
    unique_captures: uniqueCaptures.size,
    at: new Date().toISOString(),
  };
  report.captures = captures.length;
  report.duplicate_captures = captures.length - uniqueCaptures.size;
  report.entry_seconds = entries.reduce(
    (total, entry) => total + Number(entry.duration_seconds || 0),
    0,
  );
  report.passed =
    finalSync?.pendingWorklogs === 0 &&
    finalSync?.pendingScreenshots === 0 &&
    report.duplicate_captures === 0 &&
    report.captures > 0 &&
    entries.length > 0 &&
    report.entry_seconds >= OFFLINE_MINUTES * 60 - 120;

  fs.writeFileSync(REPORT, JSON.stringify(report, null, 2));
  log(`report written to ${REPORT} (passed=${report.passed})`);
  process.exit(report.passed ? 0 : 1);
})().catch((error) => {
  console.error(error);
  fs.writeFileSync(
    REPORT,
    JSON.stringify({ error: String(error), at: new Date().toISOString() }, null, 2),
  );
  process.exit(1);
});




