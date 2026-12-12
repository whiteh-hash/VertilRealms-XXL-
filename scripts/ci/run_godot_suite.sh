#!/usr/bin/env bash
set -euo pipefail

# Runs a Godot 4.8 headless test scene reliably with timeout, log capture,
# engine/script error detection, and GitHub Step Summary reporting.
#
# Usage:
#   run_godot_suite.sh <suite_name> <scene_res_path> <log_file> [report_marker] [summary_prefix]

SUITE_NAME="${1:?Missing suite_name}"
SCENE_PATH="${2:?Missing scene_res_path}"
LOG_FILE="${3:?Missing log_file}"
REPORT_MARKER="${4:-}"
SUMMARY_PREFIX="${5:-}"
TIMEOUT_SEC="${GODOT_SUITE_TIMEOUT:-120}"

GODOT_BIN="${GODOT_BIN:-${GODOT_DIR:-$HOME/.cache/godot-ci}/godot_editor}"
if [ ! -x "$GODOT_BIN" ]; then
  echo "::error::Godot binary not found or not executable at $GODOT_BIN"
  exit 2
fi

mkdir -p "$(dirname "$LOG_FILE")"

echo "=== Ejecutando suite: ${SUITE_NAME} (${SCENE_PATH}) ==="
set +e
timeout "${TIMEOUT_SEC}s" "$GODOT_BIN" --headless --path runtime-godot "$SCENE_PATH" 2>&1 | tee "$LOG_FILE"
GODOT_EXIT=${PIPESTATUS[0]}
set -e

STATUS="PASS"
REASON=""

if [ "$GODOT_EXIT" -eq 124 ]; then
  STATUS="FAIL"
  REASON="Timeout tras ${TIMEOUT_SEC}s"
elif [ "$GODOT_EXIT" -ne 0 ]; then
  STATUS="FAIL"
  REASON="Exit code ${GODOT_EXIT}"
fi

# Detect GDScript compile/load failures that might otherwise hide inside logs
if grep -qE "Failed to load script \"res://addons/|Failed to compile depended scripts|Variable .* already defined in the scope|Failed to instantiate autoload" "$LOG_FILE"; then
  STATUS="FAIL"
  if [ -z "$REASON" ]; then
    REASON="Error de compilación o carga de GDScript"
  fi
fi

if [ -n "$REPORT_MARKER" ] && ! grep -q "$REPORT_MARKER" "$LOG_FILE"; then
  STATUS="FAIL"
  REASON="${REASON:+$REASON; }Falta marcador ${REPORT_MARKER}"
fi

if [ -n "$SUMMARY_PREFIX" ]; then
  if grep -qE "${SUMMARY_PREFIX}: [0-9]+ pruebas, [1-9][0-9]* fallos|${SUMMARY_PREFIX}: [0-9]+ pasos, [1-9][0-9]* fallos" "$LOG_FILE"; then
    STATUS="FAIL"
    REASON="${REASON:+$REASON; }La suite reportó fallos"
  elif ! grep -qE "${SUMMARY_PREFIX}: [0-9]+ (pruebas|pasos), 0 fallos" "$LOG_FILE"; then
    STATUS="FAIL"
    REASON="${REASON:+$REASON; }Falta resumen verde de ${SUMMARY_PREFIX}"
  fi
fi

SUMMARY_LINE="$(grep -E "${SUMMARY_PREFIX:-SUITE_}:|BUILDER_RESULTADO:" "$LOG_FILE" | tail -n 1 || true)"

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    if [ "$STATUS" = "PASS" ]; then
      echo "- :white_check_mark: **${SUITE_NAME}**: \`${SUMMARY_LINE:-OK}\`"
    else
      echo "- :x: **${SUITE_NAME}** (${REASON}): \`${SUMMARY_LINE:-sin resumen}\`"
      ERRORS_EXTRACT="$(grep -E "SCRIPT ERROR:|Parse Error:|Failed to load script|  FALLO  " "$LOG_FILE" | head -n 12 || true)"
      if [ -n "$ERRORS_EXTRACT" ]; then
        echo '```text'
        echo "$ERRORS_EXTRACT"
        echo '```'
      fi
    fi
  } >> "$GITHUB_STEP_SUMMARY"
fi

if [ "$STATUS" != "PASS" ]; then
  echo "::error::${SUITE_NAME} falló (${REASON})"
  exit 1
fi

echo "=== Suite OK: ${SUITE_NAME} (${SUMMARY_LINE:-OK}) ==="
