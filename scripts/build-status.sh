#!/usr/bin/env bash
# Builds the status Worker wasm (Blood 0.0.29) and copies the blood-web adapter next to it.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p site/dist/worker
cp vendor/blood-web/js/blood-worker.js site/dist/worker/blood-worker.js
(cd status && blood build --emit cdylib --target wasm32-unknown-unknown --opt z -o ../site/dist/worker/status.wasm)
