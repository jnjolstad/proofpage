// Local Worker tests against a running `wrangler dev --local` (default http://127.0.0.1:8799).
// Usage: node tests/worker.test.mjs [BASE_URL]
import { execFileSync } from "node:child_process";

const base = process.argv[2] || "http://127.0.0.1:8799";
const token = process.env.REPORT_TOKEN || "local-dev-token";
let passed = 0;
let failed = 0;

function check(name, cond, detail = "") {
  if (cond) {
    passed++;
    console.log(`ok   ${name}`);
  } else {
    failed++;
    console.log(`FAIL ${name} ${detail}`);
  }
}

function noindex(res) {
  return (res.headers.get("x-robots-tag") || "").includes("noindex");
}

async function post(body, auth) {
  const headers = { "content-type": "application/json" };
  if (auth !== undefined) headers.authorization = auth;
  return fetch(base + "/api/reports", { method: "POST", headers, body });
}

function d1(sql) {
  const out = execFileSync("npx", ["wrangler", "d1", "execute", "proofpage-preview", "--local", "--json", "--command", sql], { encoding: "utf8" });
  return JSON.parse(out)[0].results;
}

const report = (extra = {}) => JSON.stringify({
  schema_version: 1,
  repository: "proofpage-fixtures/clean",
  commit: "feedface0001",
  run_id: "upload-test-1",
  timestamp: new Date().toISOString().replace(/\.\d+Z$/, "Z"),
  results: [
    { file: "README.md", line: 4, compiler: "0.0.29", status: "pass", diagnostic: "" },
    { file: "docs/a.md", line: 9, compiler: "0.0.29", status: "fail", diagnostic: "type error" },
  ],
  ...extra,
});

// Pages and headers
for (const p of ["/", "/p/proofpage-fixtures--demo", "/badge/proofpage-fixtures--demo.svg", "/feed.xml", "/robots.txt", "/p/does-not-exist", "/nope.txt"]) {
  const res = await fetch(base + p);
  await res.arrayBuffer();
  check(`noindex header on ${p}`, noindex(res), res.headers.get("x-robots-tag"));
  check(`nosniff header on ${p}`, res.headers.get("x-content-type-options") === "nosniff");
}
const root = await fetch(base + "/");
const rootHtml = await root.text();
check("list renders seeded projects", root.status === 200 && rootHtml.includes("Fixture demo") && rootHtml.includes("Fixture clean"));
check("list has meta robots noindex", rootHtml.includes('name="robots" content="noindex, nofollow"'));
check("footer has independence notice", rootHtml.includes("Not affiliated with or endorsed by Anomaly"));
const robots = await (await fetch(base + "/robots.txt")).text();
check("robots.txt disallows all", robots.includes("Disallow: /"));
const detail = await fetch(base + "/p/proofpage-fixtures--demo");
const detailHtml = await detail.text();
check("detail links failures to GitHub commit", detailHtml.includes("https://github.com/proofpage-fixtures/demo/blob/10ca1f1xture0001/README.md#L24"));
check("detail shows 30-day history", detailHtml.includes("30-day history"));
check("unknown project is 404", (await fetch(base + "/p/does-not-exist")).status === 404);
const badge = await fetch(base + "/badge/proofpage-fixtures--demo.svg");
check("badge is SVG", badge.status === 200 && (badge.headers.get("content-type") || "").includes("image/svg+xml") && (await badge.text()).startsWith("<svg"));
const feed = await fetch(base + "/feed.xml");
check("feed is Atom", feed.status === 200 && (await feed.text()).includes("<feed xmlns=\"http://www.w3.org/2005/Atom\">"));

// Upload auth
let res = await post(report());
check("upload without token is 401", res.status === 401, String(res.status));
check("noindex header on API error", noindex(res));
res = await post(report(), "Bearer wrong-token");
check("upload with wrong token is 401", res.status === 401, String(res.status));

// Invalid and oversized reports
res = await post("{bad", "Bearer " + token);
check("invalid JSON is 400", res.status === 400, String(res.status));
res = await post(report({ schema_version: 2 }), "Bearer " + token);
check("unsupported schema is 400", res.status === 400, String(res.status));
res = await post(report({ results: [{ file: "../etc/passwd", line: 1, compiler: "0.0.29", status: "pass" }] }), "Bearer " + token);
check("path traversal in results is 400", res.status === 400, String(res.status));
res = await post(report({ results: [{ file: "README.md", line: 1, compiler: "0.0.29", status: "maybe" }] }), "Bearer " + token);
check("invalid status is 400", res.status === 400, String(res.status));
res = await post(report({ repository: "proofpage-fixtures/unknown", project: "not-registered" }), "Bearer " + token);
check("unknown project upload is 404", res.status === 404, String(res.status));
res = await post(JSON.stringify({ pad: "x".repeat(300000) }), "Bearer " + token);
check("oversized report is 413", res.status === 413, String(res.status));

// Authorised upload and idempotency
res = await post(report(), "Bearer " + token);
check("authorised upload is 200", res.status === 200, String(res.status));
res = await post(report(), "Bearer " + token);
check("repeated upload is 200", res.status === 200, String(res.status));
const runs = d1("SELECT COUNT(*) AS n FROM runs WHERE project_id = 'proofpage-fixtures--clean' AND run_id = 'upload-test-1'");
check("repeated upload is idempotent (one run)", runs[0].n === 1, JSON.stringify(runs));
const results = d1("SELECT COUNT(*) AS n FROM results WHERE run_pk IN (SELECT id FROM runs WHERE run_id = 'upload-test-1')");
check("repeated upload does not duplicate results", results[0].n === 2, JSON.stringify(results));
const cleanHtml = await (await fetch(base + "/p/proofpage-fixtures--clean")).text();
check("uploaded failure appears on detail page", cleanHtml.includes("docs/a.md#L9") && cleanHtml.includes("type error"));
const cleanBadge = await (await fetch(base + "/badge/proofpage-fixtures--clean.svg")).text();
check("badge reflects uploaded failure", cleanBadge.includes("1 failing"), cleanBadge);

// History: an older run stays listed, a run older than 30 days is removed by the next upload.
d1("INSERT INTO runs (project_id, commit_sha, run_id, compiler, timestamp, created_ms) VALUES ('proofpage-fixtures--clean', 'older00000001', 'older-1', '0.0.29', '2026-12-28T00:00:00Z', " + (Date.now() - 4 * 86400000) + ")");
d1("INSERT INTO runs (project_id, commit_sha, run_id, compiler, timestamp, created_ms) VALUES ('proofpage-fixtures--clean', 'expired000001', 'expired-1', '0.0.29', '2026-11-01T00:00:00Z', " + (Date.now() - 40 * 86400000) + ")");
res = await post(report({ run_id: "upload-test-2", commit: "feedface0002" }), "Bearer " + token);
check("second authorised upload is 200", res.status === 200, String(res.status));
const hist = await (await fetch(base + "/p/proofpage-fixtures--clean")).text();
check("history lists older run", hist.includes("older00000"));
check("history drops runs older than 30 days", !hist.includes("expired000"));
const expired = d1("SELECT COUNT(*) AS n FROM runs WHERE run_id = 'expired-1'");
check("expired run deleted from D1", expired[0].n === 0, JSON.stringify(expired));

console.log(`
${passed} passed, ${failed} failed`);
process.exit(failed === 0 ? 0 : 1);
