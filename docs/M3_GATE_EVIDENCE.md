# M3 Exit-Gate Evidence

Recorded runs for the M3 gate: a real-time capture soak, the 4-hour offline capture/sync
scenario and screenshot-deletion irreversibility on the same agent build.

**Environment**

| Item | Value |
| :--- | :--- |
| Host | Windows 11 development workstation |
| Agent | Tauri v2 debug build (`neatsprint-agent`), device `Demo workstation` |
| API | local `docker compose` stack (gateway `:8000`, web `:3000`) |
| Capture interval | 3-7 minutes, randomised (production default) |
| Privacy window | 24 hours |

---

## 1. Real-time capture soak (30 minutes)

Status: **PASS** - 2026-11-29 16:03:14Z to 16:33:45Z.

- Timer started from the agent and kept `RUNNING` for 30 minutes (30 one-minute samples, all
  `running`); stopped cleanly to `idle`.
- **6 captures** in 30 minutes at the 3-7 minute interval, all `1920x1080`, every one uploaded
  within 3-18 seconds of capture.
- Local queue after stop: `0` worklogs, `0` screenshots; `lastError` null.
- Transparency log shows a `capture.created` + `capture.uploaded` pair per frame and no capture
  errors.
- The machine was kept active (simulated pointer input) so the idle gate behaved like a working
  user.

Sample timeline (`soak-report.json`): state `running` at every minute, `capture_pending: 0`,
`lastCaptureAt 16:32:45Z`; final sync `pendingScreenshots: 0`, `pendingWorklogs: 0`.

## 2. 4-hour offline capture + sync

Status: **RUNNING** - started 2026-11-30 14:49Z (240 minutes).

Automated by `scripts/desktop/offline_gate.js`:

1. Start the timer online so the server has a work + monitoring session.
2. Restart the agent with `NEATSPRINT_API_BASE=http://127.0.0.1:9/api/v1`, so **only the agent**
   is offline and the rest of the workstation keeps working.
3. After 4 hours, stop the timer offline (queues the entry and captures), restart the agent online
   and wait up to 20 minutes for the queue to drain.
4. Reconcile `/work/timesheet` and `/monitor/screenshots/mine`: entry duration, capture count and
   duplicate check. The report is written to `offline-gate-report.json`.

Manual procedure (if run by hand):

1. Sign in and start the timer, then block the agent's network path (stop the gateway container or
   disable the adapter).
2. Keep the timer running for 4 hours; captures queue locally in SQLCipher (bounded disk), the UI
   shows offline and the transparency log records retries.
3. Reconnect and run sync; every queued worklog and capture uploads exactly once.
4. Compare the local queue (0 remaining) with `/work/timesheet` and `/monitor/screenshots/mine`;
   totals reconcile and no duplicate rows exist.

The session-id fix below makes step 3 possible for captures taken before the timer stopped.

## 3. Screenshot deletion irreversibility

Status: **PASS** - 2026-11-29, on a capture from the soak above
(`01a22826-eeee-7def-afd7-589c424a9533`, 1,900,097 bytes).

| Check | Result |
| :--- | :--- |
| Blob present before delete | `PRESENT 1900097` |
| Owner delete inside the privacy window | `204` |
| Row after delete | `DELETED` tombstone |
| Blob after delete | `ABSENT 404` |
| Owner content request | `404 not_found` |
| Manager gallery | one `DELETED` row, content `404 not_found` |
| `deletion_audit` | `blob_confirmed_deleted = t`, `embedding_confirmed_deleted = t`, source `WEB` |

---

## Fixes found while preparing the gate

- The agent cleared the active monitoring session on stop, so captures queued offline could never
  upload. Captures now persist their own `session_id` (local schema v2) and Monitoring accepts
  uploads against a `STOPPED` session within the capture window
  (`1d770d3` desktop, `659a892` monitoring).
- Reading the session inside `LocalStore::with_store` deadlocked the non-reentrant store mutex and
  froze the agent after the timer started; the worker and `capture_now` now read it before taking
  the lock.
