# Desktop Agent - Development Run & Debug Guide

How to run the Tauri agent against the local stack, inspect it while it runs, and recover from a
bad local state. For toolchain installation see `DESKTOP_AGENT_SETUP.md`.

Repository: `services/neatsprint-desktop` (Tauri v2 + Rust + React/TypeScript).

---

## 1. Start the local stack

From the platform repository root:

```powershell
docker compose up -d --build
docker compose ps
```

| Service | URL / port |
| :--- | :--- |
| Web (management console) | http://localhost:3000 |
| Gateway (API) | http://localhost:8000/api/v1 |
| Mailpit (email) | http://localhost:8025 |
| MinIO console | http://localhost:9001 |

Seed data is idempotent:

```powershell
python scripts/seed.py        # demo tenant acme-labs, users, projects, tasks
```

Demo login: `owner@acme-labs.com` / `NeatSprint!2026` (OWNER), plus admin/manager/lead/member/
viewer accounts. Social sign-in uses the browser flow (see section 7.4).

---

## 2. Run in development (hot reload)

```powershell
cd services/neatsprint-desktop
npm install
npm run tauri dev
```

- Starts Vite on `http://localhost:1420` and opens the agent window.
- React/CSS changes hot-reload. Rust changes rebuild and restart the window (first run is slow).
- Closing the window hides it to the tray; quit from the tray menu (right-click the tray icon).
- The app uses the gateway at `http://localhost:8000/api/v1` by default.

---

## 3. Debug binary (no installer)

```powershell
cd services/neatsprint-desktop
npx tauri build --debug --no-bundle
# binary: src-tauri/target/debug/neatsprint-agent.exe
```

Run it with the environment below. In PowerShell:

```powershell
$env:NEATSPRINT_API_BASE = "http://localhost:8000/api/v1"
$env:RUST_LOG = "neatsprint_agent=debug"
$env:WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS = "--remote-debugging-port=9222"
& ".\src-tauri\target\debug\neatsprint-agent.exe"
```

| Variable | Default | Purpose |
| :--- | :--- | :--- |
| `NEATSPRINT_API_BASE` | `http://localhost:8000/api/v1` | Gateway the agent talks to. Point at a blackhole for offline tests. |
| `NEATSPRINT_WEB_BASE` | unset | When set, the browser sign-in link must match this origin. |
| `RUST_LOG` | `neatsprint_agent=info` | Rust tracing filter (`neatsprint_agent=debug`, `neatsprint_agent=trace`). |
| `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` | unset | WebView2 flags; `--remote-debugging-port=9222` enables CDP. |

Rust logs go to stderr. To keep them while running detached:

```powershell
Start-Process -FilePath ".\src-tauri\target\debug\neatsprint-agent.exe" `
  -RedirectStandardError "C:\Users\admin\AppData\Local\Temp\agent.err" `
  -RedirectStandardOutput "C:\Users\admin\AppData\Local\Temp\agent.out"
```

The agent is tray-first: if the window is hidden, the process keeps running. Use the tray menu or
start a second instance (single-instance plugin focuses the window) to bring it back.

---

## 4. Inspecting the UI (WebView2 / CDP)

Debug builds expose WebView2 DevTools. The most reliable automation path is Chrome DevTools
Protocol:

1. Start the agent with `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS=--remote-debugging-port=9222`.
2. Connect from the web workspace (Playwright is installed there):

```javascript
const { chromium } = require("playwright");
const browser = await chromium.connectOverCDP("http://127.0.0.1:9222");
const page = browser.contexts().flatMap((context) => context.pages())[0];

// Tauri IPC from the page
const timer = await page.evaluate(() =>
  window.__TAURI_INTERNALS__.invoke("timer_status"),
);
console.log(timer);
```

Useful commands (all are `window.__TAURI_INTERNALS__.invoke(name, args)`):

| Command | Returns |
| :--- | :--- |
| `agent_status` | version, API base, signed-in flag, timer state at load |
| `device_status` | device id, public key, signed in, account email |
| `timer_status` | state, elapsed seconds, idle seconds, selected item, queue counts |
| `timer_start` / `timer_pause` / `timer_resume` / `timer_stop` | timer snapshot (`timer_stop` takes an optional `comment`) |
| `task_transition` | move a task to a status (stop dialog's next step); returns the status |
| `sync_status` / `sync_now` | queue, last push/pull, last error; force a sync |
| `cached_tasks` | the local task cache (selected task list) |
| `capture_status` / `capture_now` / `captures_list` | capture settings, force a frame, pending frames |
| `db_status` | SQLCipher path, schema, queue, cached tasks, encryption |
| `diagnostics_text` | the same snapshot the About tab shows |
| `transparency_tail` / `transparency_path` | last transparency events and the log path |
| `device_state` | `active`, `suspended` or `revoked` |

The platform scripts use this path: `scripts/desktop/soak_ui.js` (30-minute soak) and
`scripts/desktop/offline_gate.js` (offline capture/sync gate).

---

## 5. Logs and in-app diagnostics

| What | Where |
| :--- | :--- |
| Rust tracing | stderr; filter with `RUST_LOG` |
| Transparency log (plain JSON lines, auto-rotated `.1`) | `%APPDATA%\NeatSprint\transparency.log` |
| Crash reports | `%APPDATA%\NeatSprint\crashes.log` |
| In-app diagnostics | **About** tab -> Diagnostics -> **Copy** |
| Sync/queue state | **Sync** tab and `sync_status` |
| Local DB | `%APPDATA%\NeatSprint\agent.db` (SQLCipher) |

The transparency log records every request (method, path, status, request id) and every capture
created/deleted. It never records tokens, request bodies or image data.

---

## 6. Local state and reset

| Item | Location |
| :--- | :--- |
| SQLCipher database | `%APPDATA%\NeatSprint\agent.db` (+ `db.key` envelope) |
| Transparency/crash logs | `%APPDATA%\NeatSprint\` |
| Device key, local/server ids, refresh token | Windows Credential Manager, service `com.neatsprint.agent` |

- **Sign out** (Account tab) clears the refresh token and cached tasks; the device identity stays.
- **Remote suspend/revoke/wipe** is applied on the next command poll (Sync tab or within a minute). A `STOP_TIMER` command from the phone (P2-T11) stops the live timer through the same path as the Stop button, so the entry keeps its idle segments.
- **Full reset** (new device identity): quit the agent, delete `%APPDATA%\NeatSprint`, remove the
  `com.neatsprint.agent` credentials in Credential Manager, then start again. The next sign-in
  registers a new device; queued worklogs/screenshots are lost, so sync first.
- Do **not** open `agent.db` with plain `sqlite3`; it is encrypted.

---

## 7. Debug recipes

### 7.1 Offline queue

```powershell
$env:NEATSPRINT_API_BASE = "http://127.0.0.1:9/api/v1"   # connection refused
& ".\src-tauri\target\debug\neatsprint-agent.exe"
```

Start/pause/stop the timer and capture frames; `sync_status` shows pending worklogs/screenshots and
the expected network error. Restart with the real base, run `sync_now`, and confirm the queue drains
to `0` with no duplicates. `offline_gate.js` automates the 4-hour variant.

### 7.2 Paused indicator

Pause the timer (top bar or Track tab) and check: window title `NeatSprint Agent - Paused`, taskbar
icon badge, tray icon/tooltip, top bar `Paused - not recording`. Resume and confirm all revert.
The agent auto-pauses after sleep/lock once the heartbeat is stale (10 s grace); see
`paused_indicator.rs` and `timer.rs`.

### 7.3 Capture

`capture_status` shows the interval (3-7 min), monitors and pending count. `capture_now` forces a
frame; `captures_list` returns pending frames, and the Capture tab previews/deletes them. Frames are
skipped while the user is idle for more than 5 minutes (`IDLE_SKIP_SECONDS` in `capture.rs`).

### 7.4 Browser sign-in (Google / SSO)

Account tab -> **Sign in with your browser**. The agent shows a code and opens `/device` in the
system browser. Sign in with Google (or a password) and approve; the agent polls and then registers
and binds the device. If the browser cannot open (headless/RDP), use **Copy link**.

### 7.5 Account switch

Sign out and sign in with another account; the task cache is replaced (only the new user's tasks).
`device_status.email` and the Account tab confirm the active account.

---

## 8. Tests and checks

```powershell
cd services/neatsprint-desktop
cargo fmt --check --manifest-path src-tauri/Cargo.toml
cargo clippy --manifest-path src-tauri/Cargo.toml --all-targets -- -D warnings
cargo test --manifest-path src-tauri/Cargo.toml
npm run lint
npm run format:check
npm run build
npx tauri build --debug --no-bundle
```

CI runs the same on `windows-latest` (`.github/workflows/ci.yml` in the desktop repo).

---

## 9. Troubleshooting the dev build

| Symptom | Fix |
| :--- | :--- |
| Blank window in `tauri dev` | Vite must be on `http://localhost:1420`; check `devUrl` and the Vite port. |
| Port 1420 in use | Change `devUrl` and the Vite port together. |
| `link.exe` / `cl.exe` not found | Install VS Build Tools with the C++ workload and the Windows SDK. |
| SQLCipher build fails (`nasm`/`perl`) | Install NASM and Strawberry Perl, clean `target/`, rebuild. |
| Taskbar icon looks stale | Restart the agent; Windows caches taskbar bitmaps per process. |
| Window is 720 px tall and looks clipped | Default is 440x720 (WxH); resize or change `app.windows` in `tauri.conf.json`. |
| SmartScreen warning on the debug exe | Expected: debug builds are unsigned; use the dev run for day-to-day work. |
| Agent signs out unexpectedly | Check the transparency log and Credential Manager; a remote revoke/wipe clears identity. |
| Window from tray is blank | Fixed 2026-12-16: hide-to-tray syncs WebView2 visibility and on Windows minimizes off-taskbar before restoring. Rebuild/update the agent; if it still happens, capture the transparency log and whether the window was idle (no timer). |

---

## 10. Security notes

- The CDP port is a **local debug surface**; never enable `--remote-debugging-port` in a release
  build or leave it exposed.
- Do not paste tokens, screenshot contents or customer data into issues; the diagnostics copy is
  already redacted.
- The transparency log is intentionally readable; it contains no bodies, tokens or image data.
