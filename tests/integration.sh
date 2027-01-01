#!/bin/sh
# Integration tests for the proofpage CLI. Uses installed Blood 0.0.28 and 0.0.29 only (offline).
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
P="$ROOT/proofpage"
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
  if grep -qF -- "$3" "$2"; then bad "$1 (unexpected: $3)"; else ok "$1"; fi
}
B='```'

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
sed "s/hello\\\\n/hello\\n/; s/bye\\\\n/bye\\n/" "$T/readme.tmpl" | sed "s/FENCE/$B/g" > "$R/README.md"
grep -n 'write_out' "$R/README.md"

"$P" check "$R" --offline > "$T/out1" 2>&1; expect_code "failing examples exit 1" 1 $?
cat "$T/out1"
expect_has "skip is skipped" "$T/out1" "SKIP README.md"
expect_has "run block skipped by default" "$T/out1" "run block not executed"

"$P" check "$R" --offline --allow-run > "$T/out2" 2>&1; expect_code "run mode exit 1" 1 $?
cat "$T/out2"

echo "integration: $pass passed, $fail failed"
[ "$fail" = 0 ]
