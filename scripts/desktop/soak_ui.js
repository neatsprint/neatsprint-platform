// Desktop gate helper: drives a running Tauri agent over the WebView2 CDP port.
//
//   WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=9222 npm run tauri dev
//   cd services/neatsprint-web
//   NODE_PATH=node_modules SOAK_MINUTES=30 node ../../scripts/desktop/soak_ui.js
//
// It starts the timer over the Tauri IPC (not UI clicks), samples every minute and
// stops the timer at the end, writing soak-report.json. Keep the workstation active
// (pointer input) so the agent's idle gate behaves like a working user.

const { chromium } = require("playwright");
const fs = require("fs");

const MINUTES = Number(process.env.SOAK_MINUTES || 30);
const REPORT = process.env.SOAK_REPORT || "soak-report.json";

(async () => {
  const browser = await chromium.connectOverCDP("http://127.0.0.1:9222");
  const page = browser.contexts().flatMap((context) => context.pages())[0];
  const invoke = (command, args) =>
    page.evaluate(
      ([cmd, payload]) => window.__TAURI_INTERNALS__.invoke(cmd, payload),
      [command, args ?? {}],
    );

  const before = await invoke("timer_status");
  if (before.state !== "stopped") {
    await invoke("timer_stop");
    await page.waitForTimeout(2000);
  }

  const startedAt = new Date();
  await invoke("timer_start", { itemId: null });
  await page.waitForTimeout(2000);
  const running = await invoke("timer_status");

  const samples = [];
  const deadline = startedAt.getTime() + MINUTES * 60 * 1000;
  while (Date.now() < deadline) {
    await page.waitForTimeout(60 * 1000);
    const timer = await invoke("timer_status");
    const sync = await invoke("sync_status");
    const capture = await invoke("capture_status");
    samples.push({
      at: new Date().toISOString(),
      state: timer.state,
      pending_screenshots: sync.pending_screenshots,
      captures_last_at: capture.last_capture_at,
      capture_pending: capture.pending,
    });
  }

  const stopped = await invoke("timer_stop");
  await page.waitForTimeout(15000);
  await invoke("sync_now").catch(() => null);
  await page.waitForTimeout(10000);
  const after = await invoke("sync_status");
  const capture = await invoke("capture_status");

  const report = {
    startedAt: startedAt.toISOString(),
    finishedAt: new Date().toISOString(),
    minutes: MINUTES,
    started_state: running.state,
    stopped_state: stopped.state,
    stopped_seconds: stopped.stopped_seconds,
    elapsed_seconds: stopped.elapsed_seconds,
    samples,
    final_sync: after,
    final_capture: capture,
  };
  fs.writeFileSync(REPORT, JSON.stringify(report, null, 2));
  console.log(JSON.stringify(report, null, 2));
  process.exit(0);
})().catch((error) => {
  console.error(error);
  process.exit(1);
});
