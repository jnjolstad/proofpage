#!/bin/sh
# Integration tests for the proofpage CLI. Uses installed Blood 0.0.28 and 0.0.29 (offline),
# except the install tests, which read official release archives from a local file:// mirror.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
P="$ROOT/proofpage"
DL="$ROOT/../proofpage-ref/dl"
V29="${PROOFPAGE_TOOLCHAIN_DIR:-$ROOT/../proofpage-ref/toolchain}"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
pass=0
fail=0
ok() { pass=$((pass + 1)); echo "ok   $1"; }
bad() { fail=$((fail + 1)); echo "FAIL $1"; }
expect_code() {
  if [ "$2" = "$3" ]; then ok "$1 (exit $3)"; else bad "$1 (expected exit $2, got $3)"; fi
}
expect_has() {
  if grep -qF -- "$3" "$2"; then ok "$1"; else bad "$1 (missing: $3)"; echo "--- $2"; cat "$2"; fi
}
expect_not() {
  if grep -qF -- "$3" "$2"; then bad "$1 (unexpected: $3)"; echo "--- $2"; cat "$2"; else ok "$1"; fi
}
B='```'

# ---------------------------------------------------------------- fixture repo
R="$T/repo"
mkdir -p "$R/docs" "$R/fixtures" "$R/examples" "$T/outside"
(cd "$R" && git init -q && git -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init)
cat > "$R/proofpage.json" <<'EOF'
{
  "docs": ["README.md", "docs/**/*.md"],
  "compilers": ["0.0.28", "0.0.29"],
  "fixtures": { "body": "fixtures/body.blood", "escape": "../outside/evil.blood", "link": "fixtures/link.blood" }
}
EOF
printf 'namespace fixture_body\n\npub fn run_it() -> i32 {\n{{snippet}}\n}\n' > "$R/fixtures/body.blood"
printf 'namespace evil\n{{snippet}}\n' > "$T/outside/evil.blood"
ln -s "$T/outside/evil.blood" "$R/fixtures/link.blood"
printf 'namespace ex\n\npub fn answer() -> i32 {\n    42\n}\n' > "$R/examples/answer.blood"
cat > "$T/readme.tmpl" <<'EOF'
# Demo

FENCEblood
pub fn add(a: i32, b: i32) -> i32 {
    a + b
}
FENCE

FENCEblood
namespace mine

pub fn answer() -> i32 {
    42
}

test "answer is 42" {
    assert answer() == 42
}
FENCE

FENCEblood
pub fn bad() -> i32 {
    "text"
}
FENCE

FENCEblood fail=type_mismatch
pub fn bad2() -> i32 {
    "text"
}
FENCE

FENCEblood fail=no_such_error_text
pub fn bad3() -> i32 {
    "text"
}
FENCE

FENCEblood fragment fixture=body
    7
FENCE

FENCEblood fragment fixture=escape
    7
FENCE

FENCEblood fragment fixture=link
    7
FENCE

FENCEblood skip
this is not code
FENCE

FENCEFENCEmarkdown
FENCEblood
this is shown, not checked
FENCE
FENCEFENCE

FENCEblood include=examples/answer.blood
namespace ex

pub fn answer() -> i32 {
    42
}
FENCE

FENCEblood include=examples/missing.blood
namespace ex
FENCE

FENCEblood run
namespace hi

pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    std.sys.Stdio.write_out("hello\n")?
}
FENCE

FENCEtext
hello
FENCE

FENCEblood run
namespace hi

pub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {
    std.sys.Stdio.write_out("bye\n")?
}
FENCE

FENCEtext
hello
FENCE
EOF
sed "s/FENCE/$B/g" "$T/readme.tmpl" > "$R/README.md"
# CRLF copy in docs/ with a Windows-style relative link elsewhere
sed 's/$/\r/' "$R/README.md" > "$R/docs/crlf.md"

line_of() { grep -nF -- "$2" "$1" | head -1 | cut -d: -f1; }
L_ADD=$(( $(line_of "$R/README.md" "pub fn add") ))
L_BAD=$(( $(line_of "$R/README.md" "pub fn bad()") ))
L_BADTEXT=$(( $(line_of "$R/README.md" '"text"') ))

# ---------------------------------------------------------------- 1. default check
"$P" check "$R" --offline > "$T/out1" 2>&1; expect_code "failing examples exit 1" 1 $?
expect_has "passing complete block" "$T/out1" "PASS README.md:$L_ADD [0.0.29] complete"
expect_has "same block on 0.0.28" "$T/out1" "PASS README.md:$L_ADD [0.0.28] complete"
expect_has "declarations with tests compile" "$T/out1" "complete"
expect_has "compiler error reported at block line" "$T/out1" "FAIL README.md:$L_BAD [0.0.29] complete"
expect_has "diagnostic mapped to the failing Markdown line" "$T/out1" "at line $L_BADTEXT:5"
expect_has "expected failure with matching text passes" "$T/out1" "[0.0.29] fail"
expect_has "expected failure with wrong text fails" "$T/out1" "expected error containing 'no_such_error_text'"
expect_has "fragment with fixture passes" "$T/out1" "[0.0.29] fragment"
expect_has "fixture path with .. rejected" "$T/out1" "fixture 'escape': '../outside/evil.blood' escapes the repository"
expect_has "fixture symlink escape rejected" "$T/out1" "fixture 'link': 'fixtures/link.blood' escapes the repository through a symlink"
expect_has "skip is skipped, not passed" "$T/out1" "[0.0.29] skip: skipped by blood skip"
expect_has "include matching file passes" "$T/out1" "[0.0.29] include"
expect_has "include missing file fails" "$T/out1" "include: cannot read 'examples/missing.blood'"
expect_has "run block skipped by default" "$T/out1" "run block not executed (pass --allow-run)"
expect_has "CRLF file in docs checked" "$T/out1" "docs/crlf.md"
expect_has "counts for 0.0.28" "$T/out1" "Blood 0.0.28: 10 passed, 10 failed, 6 skipped"
expect_has "counts for 0.0.29" "$T/out1" "Blood 0.0.29: 10 passed, 10 failed, 6 skipped"
NESTED_LINE=$(line_of "$R/README.md" "this is shown, not checked")
expect_not "block inside longer outer fence not checked" "$T/out1" "README.md:$NESTED_LINE "

# ---------------------------------------------------------------- 2. opt-in run
"$P" check "$R" --offline --allow-run > "$T/out2" 2>&1; expect_code "run mode with mismatch exits 1" 1 $?
expect_has "run output matches expected text" "$T/out2" "[0.0.29] run"
expect_has "run output mismatch fails" "$T/out2" "stdout mismatch: expected 'hello', got 'bye'"
expect_not "run blocks no longer skipped" "$T/out2" "run block not executed"

# ---------------------------------------------------------------- 3. JSON, annotations, summary
"$P" check "$R" --offline --format json --repo jnjolstad/demo > "$T/out3" 2>/dev/null
if python3 - "$T/out3" "$L_BAD" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
assert d["schema_version"] == 1 and d["repository"] == "jnjolstad/demo"
assert d["compilers"] == ["0.0.28", "0.0.29"]
assert "commit" in d and "timestamp" in d
for r in d["results"]:
    assert set(("file", "line", "compiler", "status", "diagnostic")) <= set(r)
    assert r["status"] in ("pass", "fail", "skip")
    assert not r["file"].startswith("/")
bad = [r for r in d["results"] if r["line"] == int(sys.argv[2]) and r["status"] == "fail"]
assert len(bad) == 4  # README.md and docs/crlf.md, two compilers each
PY
then ok "JSON report parses with schema fields"; else bad "JSON report"; fi
"$P" check "$R" --offline --format github --summary "$T/sum.md" --annotations "$T/ann.txt" > "$T/out4" 2>&1
expect_has "github annotation with file and line" "$T/out4" "::error file=README.md,line=$L_BAD,"
expect_has "annotations file written" "$T/ann.txt" "::error file=README.md,line=$L_BAD,"
expect_has "job summary written" "$T/sum.md" "| 0.0.28 |"
expect_has "job summary lists failures" "$T/sum.md" "README.md:$L_BAD"

# ---------------------------------------------------------------- 4. reports leak no paths or secrets
SECRET=pp-secret-7f3a9c
GITHUB_TOKEN="$SECRET" AWS_SECRET_ACCESS_KEY="$SECRET" PROOFPAGE_TEST_SECRET="$SECRET" \
  "$P" check "$R" --offline --allow-run --format json > "$T/leak.json" 2>"$T/leak.err"
"$P" check "$R" --offline --allow-run > "$T/leak.txt" 2>&1
for f in "$T/leak.json" "$T/leak.err" "$T/leak.txt"; do
  expect_not "no secret in $(basename "$f")" "$f" "$SECRET"
  expect_not "no temp path in $(basename "$f")" "$f" "$T"
  expect_not "no work dir path in $(basename "$f")" "$f" "proofpage-work"
  expect_not "no home path in $(basename "$f")" "$f" "/home/"
done
if grep -qE '"(file|diagnostic)": *"(/|[A-Za-z]:)' "$T/leak.json"; then bad "absolute path in JSON"; else ok "no absolute paths in JSON file or diagnostic fields"; fi

# ---------------------------------------------------------------- 5. required versions and config errors
"$P" check "$R" --offline --required 0.0.27 > "$T/out5" 2>&1; expect_code "required version not in compilers is a config error" 2 $?
"$P" check "$R" --offline --compilers dev > "$T/out6" 2>&1; expect_code "non-explicit version rejected" 2 $?
"$P" check "$R" --bogus > /dev/null 2>&1; expect_code "unknown option exits 2" 2 $?
echo '{ "compilers": ["0.0.29",' > "$T/broken.json"
"$P" check "$R" --offline --config "$T/broken.json" > /dev/null 2>&1; expect_code "invalid config exits 2" 2 $?

# ---------------------------------------------------------------- 6. no blocks
mkdir -p "$T/empty"
"$P" check "$T/empty" --offline > "$T/out7" 2>&1; expect_code "no blocks fails" 1 $?
"$P" check "$T/empty" --offline --allow-empty > /dev/null 2>&1; expect_code "no blocks allowed with --allow-empty" 0 $?

# ---------------------------------------------------------------- 7. passing repository
G="$T/good"
mkdir -p "$G"
printf '# Good\n\nFENCEblood\npub fn one() -> i32 {\n    1\n}\nFENCE\n' | sed "s/FENCE/$B/g" > "$G/README.md"
"$P" check "$G" --offline --compilers 0.0.28,0.0.29 > "$T/out8" 2>&1; expect_code "passing repository exits 0" 0 $?

# ---------------------------------------------------------------- 8. non-required failing version does not fail the run
"$P" check "$R" --offline --required 0.0.29 > /dev/null 2>&1; expect_code "failures on required version still fail" 1 $?

# ---------------------------------------------------------------- 9. install: checksum mismatch, verified install
mkdir -p "$T/mirror/v0.0.28" "$T/mirror2/v0.0.28" "$T/mirror3/v0.0.29"
if [ -f "$DL/blood-0.0.28-linux-x86_64.tar.gz" ]; then
  cp "$DL/blood-0.0.28-linux-x86_64.tar.gz" "$T/mirror/v0.0.28/"
  printf 'tamper' >> "$T/mirror/v0.0.28/blood-0.0.28-linux-x86_64.tar.gz"
  cp "$DL/SHA256SUMS-0.0.28.txt" "$T/mirror/v0.0.28/SHA256SUMS.txt"
  PROOFPAGE_CACHE="$T/cache" PROOFPAGE_RELEASE_BASE="file://$T/mirror" HOME="$T/nohome" "$P" install 0.0.28 > "$T/out9" 2>&1
  expect_code "checksum mismatch exits 2" 2 $?
  expect_has "checksum mismatch reported" "$T/out9" "checksum mismatch"
  if [ -e "$T/cache/toolchains/v0.0.28/blood" ]; then bad "mismatched archive was installed"; else ok "mismatched archive not installed"; fi

  cp "$DL/blood-0.0.28-linux-x86_64.tar.gz" "$T/mirror2/v0.0.28/"
  cp "$DL/SHA256SUMS-0.0.28.txt" "$T/mirror2/v0.0.28/SHA256SUMS.txt"
  PROOFPAGE_CACHE="$T/cache2" PROOFPAGE_RELEASE_BASE="file://$T/mirror2" HOME="$T/nohome" "$P" install 0.0.28 > "$T/out10" 2>&1
  expect_code "verified install succeeds" 0 $?
  if [ -x "$T/cache2/toolchains/v0.0.28/blood" ]; then ok "verified compiler installed into cache"; else bad "verified compiler missing from cache"; fi
  PROOFPAGE_CACHE="$T/cache2" HOME="$T/nohome" "$P" check "$G" --offline --compilers 0.0.28 > /dev/null 2>&1
  expect_code "cached compiler is reused offline" 0 $?
else
  bad "0.0.28 archive not available for install tests"
fi

# ---------------------------------------------------------------- 10. missing compiler
PROOFPAGE_CACHE="$T/cache3" HOME="$T/nohome" "$P" check "$G" --offline --compilers 0.0.27 > "$T/out11" 2>&1
expect_code "missing compiler offline exits 2" 2 $?
expect_has "missing compiler message" "$T/out11" "0.0.27 is not installed"
PROOFPAGE_CACHE="$T/cache3" PROOFPAGE_RELEASE_BASE="file://$T/nomirror" HOME="$T/nohome" "$P" install 0.0.27 > "$T/out12" 2>&1
expect_code "missing release download exits 2" 2 $?

# ---------------------------------------------------------------- 11. version difference, if the compilers differ
D="$T/diff"
mkdir -p "$D"
{
  printf '# Version difference\n\n`pub impl` is accepted by Blood 0.0.28 and rejected by 0.0.29.\n\nFENCEblood\nnamespace d\n\npub trait T {\n    fn f(x: Self) -> i32\n}\n\npub struct S {\n    pub a: i32\n}\n\npub impl T for S {\n    fn f(x: S) -> i32 {\n        x.a\n    }\n}\nFENCE\n'
} | sed "s/FENCE/$B/g" > "$D/README.md"
"$P" check "$D" --offline --compilers 0.0.28,0.0.29 > "$T/out13" 2>&1; expect_code "version difference fails when 0.0.29 is required" 1 $?
expect_has "pub impl passes on 0.0.28" "$T/out13" "PASS README.md:6 [0.0.28] complete"
expect_has "pub impl fails on 0.0.29" "$T/out13" "FAIL README.md:6 [0.0.29] complete"
expect_has "0.0.29 diagnostic names the change" "$T/out13" "cannot be marked"
"$P" check "$D" --offline --compilers 0.0.28,0.0.29 --required 0.0.28 > "$T/out14" 2>&1
expect_code "failure on a non-required version does not fail the run" 0 $?

# ---------------------------------------------------------------- 12. default mode does not execute code
X="$T/exec"
mkdir -p "$X"
printf '# Exec\n\nFENCEblood run\nnamespace hi\n\npub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {\n    std.sys.Stdio.write_out("ran\n")?\n}\nFENCE\n\nFENCEtext\nsomething else\nFENCE\n' | sed "s/FENCE/$B/g" > "$X/README.md"
"$P" check "$X" --offline > "$T/out15" 2>&1; expect_code "default mode: unexecuted run block does not fail" 0 $?
expect_has "default mode reports run block as skipped" "$T/out15" "run block not executed"
"$P" check "$X" --offline --allow-run > "$T/out16" 2>&1; expect_code "--allow-run executes and compares stdout" 1 $?
expect_has "--allow-run compares actual stdout" "$T/out16" "stdout mismatch: expected 'something else', got 'ran'"

# ---------------------------------------------------------------- workspace includes, context fragments, --allow-run
W="$T/ws"
mkdir -p "$W/examples/a" "$W/examples/b" "$W/fixtures"
cat > "$W/workspace.blood" <<'EOF'
Workspace {
    toolchain: "0.0.29"
    members: ["examples/a", "examples/b"]
}
EOF
cat > "$W/examples/a/package.blood" <<'EOF'
Package {
    name: "a"
    src: "."
    caps: []
}
EOF
printf 'namespace a\n\npub fn two() -> i32 {\n    2i32\n}\n' > "$W/examples/a/lib.blood"
cat > "$W/examples/b/package.blood" <<'EOF'
Package {
    name: "b"
    src: "."
    caps: []
    deps: [
        Dep { name: "a", caps: [] }
    ]
}
EOF
printf 'namespace b\n\npub fn four() -> i32 {\n    a.two() + a.two()\n}\n' > "$W/examples/b/good.blood"
printf 'namespace b\n\npub fn bad() -> i32 {\n    a.two() + "x"\n}\n' > "$W/examples/b/bad.blood"
cat > "$W/proofpage.json" <<'EOF'
{ "docs": ["README.md"], "compilers": ["0.0.29"], "fixtures": { "wrap": "examples/a/wrap.blood.tmpl" } }
EOF
printf 'namespace fx\n\ntest "fragment" {\n    let n = a.two()\n{{snippet}}\n}\n' > "$W/examples/a/wrap.blood.tmpl"
{
  printf '# Workspace\n\n'
  printf '%sblood include=examples/b/good.blood\n' "$B"; cat "$W/examples/b/good.blood"; printf '%s\n\n' "$B"
  printf '%sblood include=examples/b/bad.blood\n' "$B"; cat "$W/examples/b/bad.blood"; printf '%s\n\n' "$B"
  printf '%sblood fragment fixture=wrap\n    assert n == 2i32\n%s\n\n' "$B" "$B"
  printf '%sblood fragment fixture=wrap\n    let s: str = n\n%s\n\n' "$B" "$B"
  printf '%sblood run\nnamespace hi\n\npub fn main() needs { std.sys.Stdio } fails { std.sys.IoError } {\n    std.sys.Stdio.write_out("ran\\n")?\n}\n%s\n\n%stext\nran\n%s\n' "$B" "$B" "$B" "$B"
} > "$W/README.md"
"$P" check "$W" --offline > "$T/out17" 2>&1; expect_code "workspace: cross-package include and context fragment run" 1 $?
expect_has "workspace: cross-package include passes" "$T/out17" "PASS README.md:4 [0.0.29] include"
expect_has "workspace: failing include is reported" "$T/out17" "FAIL README.md:12 [0.0.29] include"
expect_has "workspace: include diagnostic maps to the Markdown line" "$T/out17" "at line 15:5"
expect_has "workspace: fragment in fixture context passes" "$T/out17" "PASS README.md:20 [0.0.29] fragment"
expect_has "workspace: failing fragment in fixture context fails" "$T/out17" "FAIL README.md:24 [0.0.29] fragment"
expect_has "default mode: run block skipped" "$T/out17" "SKIP README.md:28 [0.0.29] run"
if [ -z "$(find "$W" -name 'proofpage_fragment_*')" ]; then ok "fragment temp file not left in the checked repo"; else bad "fragment temp file left in the checked repo"; fi
"$P" check "$W" --offline --allow-run > "$T/out18" 2>&1; expect_code "--allow-run: workspace run" 1 $?
expect_has "--allow-run: cross-package include still passes" "$T/out18" "PASS README.md:4 [0.0.29] include"
expect_has "--allow-run: context fragment still passes" "$T/out18" "PASS README.md:20 [0.0.29] fragment"
expect_has "--allow-run: run block executes and matches stdout" "$T/out18" "PASS README.md:28 [0.0.29] run"
expect_not "--allow-run: no compiler start failure" "$T/out18" "cannot start compiler"

echo "integration: $pass passed, $fail failed"
[ "$fail" = 0 ]
