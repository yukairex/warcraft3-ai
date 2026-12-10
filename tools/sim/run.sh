#!/bin/sh
# Smoke-test the AI against the fake engine.
#   tools/sim/run.sh [seconds] [seed]      env: SIM_PERSONA, SIM_DIFF, SIM_QUIET
set -e
ROOT=$(cd "$(dirname "$0")/../.." && pwd)
TMP=${TMPDIR:-/tmp}/wai-sim; mkdir -p "$TMP"
export SIM_OUT=${SIM_OUT:-$TMP}
python3 "$ROOT/tools/sim/gen_defaults.py" "$TMP/api_defaults.lua"
exec lua5.3 "$ROOT/tools/sim/run_sim.lua" "$TMP/api_defaults.lua" "${1:-900}" "${2:-1}" "$ROOT"/src/*.lua
