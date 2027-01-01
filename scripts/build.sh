#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
blood build proofpage.main -o proofpage
./proofpage --help >/dev/null
sh tests/integration.sh
