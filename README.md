# Proofpage

Proofpage is a docs example checker for Blood. It extracts Blood code blocks from README and documentation files, checks each block with one or more pinned Blood compilers, and reports the exact file and line of every failure. A composite GitHub Action runs it in your own CI.

Independent project by Njølstad Digital. Not affiliated with or endorsed by Anomaly. Blood is named only to describe compatibility or subject matter.

## Status

Local build. Nothing is published: there is no release, no Marketplace listing and no hosted status page. The status page in `site/` has only been run locally with `wrangler dev --local`. Tested with Blood 0.0.28 and 0.0.29 on Linux x86-64.

## Setup

Install Blood 0.0.29, Clang and LLD, then build the CLI:

```sh
blood build proofpage.main -o proofpage
```

Proofpage itself is built with Blood 0.0.29. The compilers it checks examples with are separate and are chosen per run.

## Usage

```sh
proofpage check [DIR] [options]
proofpage install VERSION...
```

| Option | Meaning |
| --- | --- |
| `--config FILE` | Config file (default `DIR/proofpage.json` if present) |
| `--compilers LIST` | Comma-separated explicit versions, e.g. `0.0.28,0.0.29` |
| `--required LIST` | Versions whose failure fails the run (default: all compilers) |
| `--allow-run` | Execute `blood run` blocks and tests (off by default) |
| `--allow-empty` | Succeed when no Blood blocks are found |
| `--offline` | Never download compilers |
| `--format text\|json\|github` | Terminal text (default), JSON report, or GitHub workflow annotations |
| `--json-out FILE` | Also write the JSON report to FILE |
| `--summary FILE` | Append a Markdown job summary to FILE (for example `$GITHUB_STEP_SUMMARY`) |
| `--annotations FILE` | Append GitHub workflow annotations to FILE |
| `--repo NAME` | Repository name for the JSON report |

Exit codes: 0 when every required version passes; 1 for failed examples or when no Blood blocks are found; 2 for usage, installation or configuration errors.

The CLI is native and uploads nothing. It runs each compiler through `env -i` with a minimal environment (`PATH`, a private `HOME`, `BLOOD_TOOLCHAIN` set to the requested version), so CI secrets are not passed to compilers or examples.

## Block modes

Only fenced blocks whose info string starts with `blood` are checked. Backtick and tilde fences follow CommonMark: the closing fence uses the same character and is at least as long as the opening fence, so fences shown inside a longer outer fence are ignored.

| Info string | Meaning |
| --- | --- |
| `blood` | A complete module or declarations. Checked with `blood check`. |
| `blood fragment fixture=NAME` | A fragment wrapped by the named fixture from the config. |
| `blood fail=TEXT` | Passes only if the compiler fails and its diagnostic contains TEXT. Timeouts, missing compilers and infrastructure errors never count as expected failures. |
| `blood run` | Opt-in execution. The program's stdout is compared with the following fenced `text` block. Skipped unless `--allow-run` is given. |
| `blood skip` | Reported as skipped, never as passed. |
| `blood include=PATH` | The displayed block must match the repository file PATH, which is then checked. |

### Includes and fragments in package or workspace context

- `blood include=PATH` first checks that the displayed block matches the repository file. Proofpage then looks upwards from that file for the nearest `package.blood` or `workspace.blood`. If a workspace is found, the file is checked from the workspace root, so dependencies on sibling packages and vendored packages resolve. Otherwise it is checked from the package directory. A file that is not inside any package is checked on its own in a temporary package, as before.
- `blood fragment fixture=NAME` works the same way when the fixture file is inside a package or workspace. Proofpage copies that package or workspace into its temporary work directory, writes the wrapped fragment there as a temporary `.blood` file, and checks it in that copy. The checked repository is never written to. A fixture outside any package is checked in a temporary package.
- These in-context compiler runs can read the caller's Blood package cache (`$XDG_CACHE_HOME`, or `$HOME/.cache`) so that locked dependencies resolve offline. They still run with a private `HOME` and without CI secrets.
- With `--allow-run`, tests in included files and fragments are run with `blood test` in the same context.
- Diagnostics from included files and context fragments are mapped back to the line in the Markdown file.
- A `blood run` block is built and executed as a program, and its stdout is compared with the following `text` block. It needs a `main` function.

A complete block keeps its own `namespace`; if it has none, a default namespace is prepended and line numbers are adjusted. A `test "..."` shares the function namespace in Blood, so a test whose name equals a function name is a duplicate definition.

## Configuration

`proofpage.json` in the checked directory:

```json
{
  "docs": ["README.md", "docs/**/*.md"],
  "compilers": ["0.0.28", "0.0.29"],
  "required": ["0.0.28", "0.0.29"],
  "fixtures": { "body": "fixtures/body.blood" },
  "timeout_ms": 120000,
  "default_namespace": "proofpage_example",
  "allow_empty": false
}
```

A fixture is a repository-relative template containing exactly one `{{snippet}}` placeholder. Paths that escape the repository, including through symlinks, are rejected. Windows path separators in config paths are accepted.

## Compiler versions and pins

- Versions must be explicit `X.Y.Z` values. `dev`, `latest` or a leading `v` are rejected, so a development build is never used silently.
- Proofpage looks for a compiler in its cache (`$PROOFPAGE_CACHE`, default `~/.cache/proofpage`) and then in `~/.blood/toolchains/vX.Y.Z`. Otherwise it downloads the official release archive and checks it against the release's `SHA256SUMS.txt`. A checksum mismatch stops the installation with exit code 2.
- Each compiler runs with `BLOOD_TOOLCHAIN` set to the requested version. This overrides the `toolchain` pin in the checked project's manifest for that run only. Proofpage never rewrites manifests or lockfiles.
- `BLOOD_OFFLINE=1` is set for compiler runs.

## GitHub Action

The repository root contains a composite `action.yml`. It builds the CLI from the action's own checkout with Blood 0.0.29, writes annotations and a job summary, and fails when a required version fails.

```yaml
- uses: jnjolstad/proofpage@main
  with:
    compilers: "0.0.28,0.0.29"
```

Inputs: `compilers`, `required`, `paths`, `config`, `allow-run` (default false), `allow-empty`, `report-url`, `upload-token`, `trusted-upload`. A report is uploaded only when `trusted-upload` is `"true"` and the event is not a pull request. Never pass an upload token to pull-request jobs, especially from forks, and never use `pull_request_target`. Example workflows for push, pull request and weekly runs are in `examples/workflows/`. The repository `jnjolstad/proofpage` does not exist yet; the examples are for after it is created and approved.

## Example

```sh
proofpage check . --compilers 0.0.28,0.0.29
```

```text
PASS README.md:4 [0.0.29] complete
FAIL README.md:22 [0.0.29] complete: [check] rejected type_mismatch: ... at line 23:5 ...
SKIP README.md:52 [0.0.29] skip: skipped by blood skip
Blood 0.0.29: 10 passed, 10 failed, 6 skipped
```

## Tests

```sh
blood check
blood test
blood lint
sh scripts/build.sh   # builds the CLI and runs tests/integration.sh
```

## Status page (local preview)

`status/` is a Cloudflare Worker written in Blood on blood-web's `worker_v2` contract (pinned commit `26f3f38`, vendored as a submodule in `vendor/blood-web`). It stores reports in D1 and never compiles or runs user code.

- `GET /` lists projects with the latest pass, fail and skip counts per compiler.
- `GET /p/ID` shows a project's latest failures, linked to the file and line on GitHub, and its 30-day history.
- `GET /badge/ID.svg` returns an SVG status badge, and `GET /feed.xml` returns an Atom feed.
- `POST /api/reports` accepts a schema version 1 JSON report with `Authorization: Bearer TOKEN`. The token is compared with the `REPORT_TOKEN` secret. Bodies over 256 KiB are rejected with 413. Uploads are idempotent by project, commit and run id.
- Every response carries `X-Robots-Tag: noindex, nofollow, noarchive` and `X-Content-Type-Options: nosniff`. HTML pages include a robots meta tag, and `robots.txt` disallows all.

```sh
git submodule update --init
scripts/build-status.sh
cd site
npm ci
cp .dev.vars.example .dev.vars
npx wrangler d1 migrations apply proofpage-preview --local
npx wrangler d1 execute proofpage-preview --local --file seed/seed.sql
npx wrangler dev --local            # http://127.0.0.1:8787
node tests/worker.test.mjs http://127.0.0.1:8787
npx wrangler deploy --dry-run --outdir /tmp/proofpage-dry
```

`site/seed/seed.sql` is generated by `scripts/seed-status.py` from Proofpage runs on local fixture repositories only. The D1 database id in `wrangler.jsonc` is a placeholder, and the config has no routes or custom domain.

## Known limitations

- Linux only. Windows is rejected, and macOS and arm64 downloads are not tested.
- Only fenced blocks are read; indented code blocks and inline code are ignored.
- Blocks are compiled as a single `main.blood` in a temporary package. Examples that need other files, dependencies or package capabilities beyond filesystem, environment, process and stdio are not supported.
- `blood check` compiles tests but does not run them. Tests run only with `--allow-run`.
- `run` blocks are executed as native programs with a timeout and a minimal environment, but without a network sandbox.
- Diagnostic line mapping assumes the compiler reports `main.blood:LINE`. Messages without a location keep the block's first content line.
- The JSON report's `commit` is empty when the directory is not a Git checkout.
- Version differences: `pub impl` is accepted by Blood 0.0.28 and rejected by 0.0.29 (covered by the integration tests). Other differences between releases are not catalogued.
- Status page: preview only, run locally. Projects must be registered in the `projects` table first; uploads for unknown projects are rejected with 404. If a report has no `project` field, the `repository` value is used with `/` replaced by `--`.
- Status page: the project list shows the latest run per compiler. GitHub links are built from the repository stored for the project, not from the uploaded report.
- Status page: runs older than 30 days are deleted when a report is uploaded and by a daily scheduled cleanup. The scheduled cleanup has not been triggered in local tests; deletion on upload is tested.

## License

MIT. See `LICENSE` and `THIRD-PARTY-NOTICES.md`.
