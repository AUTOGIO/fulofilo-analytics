#!/usr/bin/env bash
# FulôFiló — End-to-end Monte Carlo reorder pipeline.
# ============================================================================
# 1. Sync Excel master → Parquet/DuckDB views.
# 2. Extract live SKU cohort from sales + inventory.
# 3. Run native Apple Silicon simulation CLI.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE}")/.." && pwd)"
PY="${REPO_ROOT}/.venv/bin/python3"

if [ ! -x "$PY" ]; then
    echo "ERROR: venv missing. Run: cd $REPO_ROOT && uv sync"
    exit 1
fi

# Build the native CLI if it is missing.
if [ ! -f "${REPO_ROOT}/bin/fulofilo-sim" ]; then
    "${REPO_ROOT}/scripts/build_sim_cli.sh"
fi

INPUT_FILE="${REPO_ROOT}/data/sim_input_cohort.json"
OUTPUT_FILE="${REPO_ROOT}/data/sim_reorder_kpis.json"

echo "🔄 Synchronizing Excel master → Parquet..."
"${REPO_ROOT}/scripts/sync_excel.sh"

echo "📊 Extracting live simulation cohort..."
"$PY" "${REPO_ROOT}/scripts/extract_sim_inputs.py"

echo "🎲 Running Monte Carlo simulation..."
"${REPO_ROOT}/bin/fulofilo-sim" \
    --input "${INPUT_FILE}" \
    --output "${OUTPUT_FILE}" \
    --iterations 100000 \
    --seed 42

echo "📊 Output written to ${OUTPUT_FILE}"
