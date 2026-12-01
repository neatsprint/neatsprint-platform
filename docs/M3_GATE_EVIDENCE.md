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

Status: **PASS** - 2026-11-30 14:49:51Z to 18:50:26Z offline, reconnect + sync completed the
same evening.

| Check | Result |
| :--- | :--- |
| Timer state | `running` at all 8 half-hour samples; stopped offline at 14410 s |
| Captures queued offline | 33 (one every ~3-7 min while the workstation was active) |
| Queue after reconnect | drained to `0`; all 33 captures present server-side |
| Duplicates | 0 (33 unique timestamps, no duplicate content hashes) |
| Time entry | `14410 s` (4 h 10 s), source `TIMER` |
| Local `lastError` | only the expected offline network error; no capture lost |

Notes:

- The agent was made offline by restarting it with a blackhole API base, so the rest of the
  workstation and the NeatSprint web/API stayed usable.
- The automated drain window (20 min) expired with 21 captures still queued; the queue finished by
  20:21Z because upload retries back off (30 s, 2 min, 10 min, hourly). The helper now allows
  90 minutes. Zero loss and zero duplicates, but the retry pacing is worth tuning.
- The run exposed that the monitoring session stayed `ACTIVE` after the timer stopped. The agent
  now stops it on a live stop and on a replayed pending stop (`e0bbd0c`); verified live
  (`STOPPED`, ended 4 s after start).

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
- The monitoring session was never stopped when the timer stopped, leaving it `ACTIVE` forever.
  `stop_timer`, the pending-stop replay and the stale-session cleanup now call
  `/monitor/sessions/{id}/stop` (`e0bbd0c`).
- Offline capture uploads retry with the worklog backoff (30 s, 2 min, 10 min, hourly), so a large
  offline queue can take over an hour to drain. No data loss, but the pacing should be tuned for
  capture uploads separately.
