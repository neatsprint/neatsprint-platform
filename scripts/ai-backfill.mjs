#!/usr/bin/env node
/**
 * Backfill the assistant's retrieval library from existing task items (P3-T08).
 *
 * Indexing happens on write, so items created before the assistant existed are invisible to it.
 * This job walks the task service's internal item facts and pushes each one to the AI ingestion
 * endpoint, which is idempotent by content hash: running it twice costs nothing the second time.
 *
 *   node scripts/ai-backfill.mjs --tenant <uuid> [--task http://localhost:8008] [--ai http://localhost:8009]
 *
 * Tokens come from the environment (BOOTSTRAP_TOKEN or SERVICE_TOKEN), never from arguments.
 */

const args = process.argv.slice(2);
const flag = (name, fallback) => {
  const index = args.indexOf(`--${name}`);
  return index === -1 ? fallback : args[index + 1];
};

const tenant = flag("tenant");
const taskUrl = flag("task", process.env.TASK_INTERNAL_URL ?? "http://localhost:8003");
const worklogUrl = flag("worklog", process.env.WORKLOG_INTERNAL_URL ?? "http://localhost:8005");
const teamUrl = flag("team", process.env.TEAM_INTERNAL_URL ?? "http://localhost:8004");
const aiUrl = flag("ai", process.env.AI_INTERNAL_URL ?? "http://localhost:8009");
const token = process.env.SERVICE_TOKEN ?? process.env.BOOTSTRAP_TOKEN ?? "";

if (!tenant) {
  console.error("Usage: node scripts/ai-backfill.mjs --tenant <tenant-uuid> [--task url] [--ai url]");
  process.exit(2);
}
if (!token) {
  console.error("Set BOOTSTRAP_TOKEN or SERVICE_TOKEN in the environment.");
  process.exit(2);
}

const PAGE = 200;

async function page(baseUrl, resource, offset) {
  const url = `${baseUrl}/internal/${resource}?tenant_id=${tenant}&offset=${offset}&limit=${PAGE}`;
  const response = await fetch(url, { headers: { "X-Service-Token": token } });
  if (!response.ok) {
    throw new Error(`task ${resource} ${response.status}`);
  }
  return (await response.json()).data ?? [];
}

function document(item) {
  const lines = [
    `${item.key} · ${item.title}`,
    `Status: ${item.status}`,
    `Priority: ${item.priority}`,
    `Type: ${item.type}`,
  ];
  if (item.estimate_points != null) lines.push(`Estimate: ${item.estimate_points} points`);
  if (item.assignee_id) lines.push(`Assignee: ${item.assignee_id}`);
  lines.push("", (item.description || "").trim() || "(no description)");
  return {
    tenant_id: tenant,
    source: "task.item",
    source_id: item.item_id,
    title: `${item.key} ${item.title}`,
    content: lines.join("\n"),
    required_permission: "task:item:view",
    project_id: item.project_id,
    owner_id: null,
  };
}

function projectDocument(project) {
  const lines = [`${project.key} · ${project.name}`, `Status: ${project.status}`];
  if (project.start_date) lines.push(`Starts: ${project.start_date}`);
  if (project.end_date) lines.push(`Ends: ${project.end_date}`);
  lines.push("", (project.description || "").trim() || "(no description)");
  return {
    tenant_id: tenant,
    source: "task.project",
    source_id: project.project_id,
    title: `Project ${project.key} ${project.name}`,
    content: lines.join("\n"),
    required_permission: "task:project:view",
    project_id: project.project_id,
    owner_id: null,
  };
}

function sprintDocument(sprint) {
  const lines = [`${sprint.project_key} · ${sprint.name}`, `State: ${sprint.state}`];
  if (sprint.start_date) lines.push(`Starts: ${sprint.start_date}`);
  if (sprint.end_date) lines.push(`Ends: ${sprint.end_date}`);
  if (sprint.committed_points != null) lines.push(`Committed: ${sprint.committed_points} points`);
  lines.push("", (sprint.goal || "").trim() || "(no goal recorded)");
  return {
    tenant_id: tenant,
    source: "task.sprint",
    source_id: sprint.sprint_id,
    title: `Sprint ${sprint.name} (${sprint.project_key})`,
    content: lines.join("\n"),
    required_permission: "task:sprint:view",
    project_id: sprint.project_id,
    owner_id: null,
  };
}

function entryDocument(entry) {
  const started = new Date(entry.started_at);
  const stamp = `${started.toISOString().slice(0, 10)} ${started.toISOString().slice(11, 16)}`;
  const minutes = Math.floor(entry.duration_seconds / 60);
  const lines = [
    `Work on ${stamp}`,
    `Duration: ${minutes} minutes`,
    `Source: ${entry.source}`,
  ];
  if (entry.project_id) lines.push(`Project: ${entry.project_id}`);
  if (entry.item_id) lines.push(`Item: ${entry.item_id}`);
  if (entry.comment) lines.push("", entry.comment.trim());
  else lines.push("", "(no comment)");
  if (entry.idle_note) lines.push(`Idle note: ${entry.idle_note}`);
  return {
    tenant_id: tenant,
    source: "worklog.entry",
    source_id: entry.entry_id,
    title: [stamp.slice(0, 10), `${minutes}m`, (entry.comment || "").slice(0, 80)]
      .filter(Boolean)
      .join(" · "),
    content: lines.join("\n"),
    required_permission: "work:log:view_own",
    project_id: entry.project_id,
    owner_id: entry.user_id,
  };
}
let indexed = 0;
let unchanged = 0;
let failed = 0;

for (const [baseUrl, resource, toDocument] of [
  [taskUrl, "items", document],
  [taskUrl, "projects", projectDocument],
  [taskUrl, "sprints", sprintDocument],
  [worklogUrl, "entries", entryDocument],
]) {
  let offset = 0;
  for (;;) {
    const rows = await page(baseUrl, resource, offset);
    if (rows.length === 0) break;
    for (const row of rows) {
      const response = await fetch(`${aiUrl}/internal/documents`, {
        method: "POST",
        headers: { "Content-Type": "application/json", "X-Service-Token": token },
        body: JSON.stringify(toDocument(row)),
      }).catch(() => null);
      if (!response?.ok) {
        failed += 1;
        continue;
      }
      const payload = await response.json().catch(() => ({}));
      if (payload?.data?.changed) indexed += 1;
      else unchanged += 1;
    }
    offset += rows.length;
    if (rows.length < PAGE) break;
  }
}
// Teams are reindexed by the team service itself, because building the document needs member
// display names from IAM - duplicating that here would let the two formats drift.
let teamOffset = 0;
for (;;) {
  const response = await fetch(
    `${teamUrl}/internal/teams?tenant_id=${tenant}&offset=${teamOffset}&limit=${PAGE}`,
    { headers: { "X-Service-Token": token } },
  ).catch(() => null);
  if (!response?.ok) break;
  const teams = (await response.json()).data ?? [];
  if (teams.length === 0) break;
  for (const team of teams) {
    const reindexed = await fetch(
      `${teamUrl}/internal/teams/${team.team_id}/reindex?tenant_id=${tenant}`,
      { method: "POST", headers: { "X-Service-Token": token } },
    ).catch(() => null);
    if (reindexed?.ok) indexed += 1;
    else failed += 1;
  }
  teamOffset += teams.length;
  if (teams.length < PAGE) break;
}

console.log(
  `backfill complete: ${indexed} indexed, ${unchanged} unchanged, ${failed} failed (tenant ${tenant})`,
);
process.exit(failed > 0 ? 1 : 0);
