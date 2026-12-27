#!/usr/bin/env bash
# What to run after each change to bloodtest: its own tests, and a replay of known breaks. A few seconds.
#
#     nix develop -c test/fast.sh
set -euo pipefail
cd "$(dirname "$0")/.."
blood test
blood build bloodtest.main -o build/bloodtest
python3 test/breaks.py replay build/bloodtest
