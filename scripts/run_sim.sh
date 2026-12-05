#!/usr/bin/env bash
# Analyse, elaborate and run the self-checking testbench with GHDL.
#
#   ./scripts/run_sim.sh            VHDL-2008
#   STD=93c ./scripts/run_sim.sh    VHDL-93
#   WAVE=1 ./scripts/run_sim.sh     also write build/tb_sram_controller.ghw
#
# Exits non-zero if GHDL fails or the testbench reports any failed check.
set -euo pipefail

cd "$(dirname "$0")/.."

GHDL="${GHDL:-ghdl}"
STD="${STD:-08}"
BUILD="build"
TOP="tb_sram_controller"

mkdir -p "$BUILD"

"$GHDL" -a --std="$STD" --workdir="$BUILD" rtl/sram_controller.vhd tb/tb_sram_controller.vhd

run_flags=(--assert-level=error)
if [[ "${WAVE:-0}" == "1" ]]; then
    run_flags+=(--wave="$BUILD/$TOP.ghw")
fi

"$GHDL" --elab-run --std="$STD" --workdir="$BUILD" "$TOP" "${run_flags[@]}" 2>&1 | tee "$BUILD/sim.log"

if ! grep -q "FAILED *= 0" "$BUILD/sim.log"; then
    echo "Testbench reported failures." >&2
    exit 1
fi
echo "All checks passed."
