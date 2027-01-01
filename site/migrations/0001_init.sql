-- Proofpage status schema (local D1).
CREATE TABLE IF NOT EXISTS projects (
  id TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  repo TEXT NOT NULL
);

CREATE TABLE IF NOT EXISTS runs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  project_id TEXT NOT NULL REFERENCES projects(id),
  commit_sha TEXT NOT NULL,
  run_id TEXT NOT NULL,
  compiler TEXT NOT NULL DEFAULT '',
  timestamp TEXT NOT NULL,
  created_ms INTEGER NOT NULL,
  UNIQUE (project_id, commit_sha, run_id)
);

CREATE TABLE IF NOT EXISTS results (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  run_pk INTEGER NOT NULL REFERENCES runs(id),
  compiler TEXT NOT NULL,
  file TEXT NOT NULL,
  line INTEGER NOT NULL,
  status TEXT NOT NULL CHECK (status IN ('pass', 'fail', 'skip')),
  diagnostic TEXT NOT NULL DEFAULT ''
);

CREATE INDEX IF NOT EXISTS runs_project_created ON runs (project_id, created_ms);
CREATE INDEX IF NOT EXISTS results_run ON results (run_pk);
