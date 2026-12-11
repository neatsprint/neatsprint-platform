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

async function page(offset) {
  const url = `${taskUrl}/internal/items?tenant_id=${tenant}&offset=${offset}&limit=${PAGE}`;
  const response = await fetch(url, { headers: { "X-Service-Token": token } });
  if (!response.ok) {
    throw new Error(`task items ${response.status}`);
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
    owner_id: item.assignee_id ?? null,
  };
}

let offset = 0;
let indexed = 0;
let unchanged = 0;
let failed = 0;

for (;;) {
  const rows = await page(offset);
  if (rows.length === 0) break;
  for (const row of rows) {
    const response = await fetch(`${aiUrl}/internal/documents`, {
      method: "POST",
      headers: { "Content-Type": "application/json", "X-Service-Token": token },
      body: JSON.stringify(document(row)),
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

console.log(
  `backfill complete: ${indexed} indexed, ${unchanged} unchanged, ${failed} failed (tenant ${tenant})`,
);
process.exit(failed > 0 ? 1 : 0);
