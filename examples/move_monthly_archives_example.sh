#!/bin/bash
set -euo pipefail

# Copy this file directly into jobs/ alongside examples/. See docs/quick-start.md.
# Leave FRAMEWORK_ROOT empty for jobs/. For an external driver, set the
# absolute directory containing lib/ (omit the trailing /lib).
FRAMEWORK_ROOT=""
# Site settings. Keep logs outside the backup tree.
export EXECUTION_MODE="DRY_RUN"
export SYSTEM_NAME="NAS-MOVE"
export SERVICE_NAME="MoveMonthlyArchives"
export NODE_NAME="ExampleNAS"
export SRC="/mnt/archive_storage/monthly_backups"
export DST="/mnt/long_term_storage/monthly_backups"
LOG_DIR=""  # Default is <framework>/logs/<service>.
# Use the same lock for jobs that must never access this source concurrently.
LOCK_FILE="/tmp/monthly_archives.lock"
# End site settings. No library edits required.

SCRIPT_ROOT="$FRAMEWORK_ROOT"
if [[ -z "$SCRIPT_ROOT" ]]; then
    SCRIPT_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fi
LOG_DIR="${LOG_DIR:-$SCRIPT_ROOT/logs/$SERVICE_NAME}"

LOG_FILE="$LOG_DIR/$(date +%Y%m%d)_move_monthly_archive.log"
export LOG_FILE
printf 'Starting %s mode=%s root=%s log=%s\n' "$SERVICE_NAME" "$EXECUTION_MODE" "$SCRIPT_ROOT" "$LOG_FILE" >&2
if [[ "$SCRIPT_ROOT" != /* || ! -r "$SCRIPT_ROOT/lib/core/bootstrap.sh" ]]; then
    printf 'Cannot read %s/lib/core/bootstrap.sh. Put the driver in jobs/ or set FRAMEWORK_ROOT to the absolute folder containing lib/.\n' "$SCRIPT_ROOT" >&2
    exit 1
fi
source "$SCRIPT_ROOT/lib/core/bootstrap.sh"
bootstrap_init
log_event INFO MODE script 0 SUCCESS "EXECUTION_MODE=$EXECUTION_MODE"
source "$BACKUP_LIB_DIR/move_backups.sh"

# Conditional invocation lets preflight_validate handle failed checks under set -e.
preflight_validate "$SRC" "$DST" || exit "$?"

run_job() {
    local rc=0
    move_backups "$SRC" "$DST" || rc=$?
    if (( rc != 0 )); then
        log_event ERROR SUMMARY workflow "MOVE=FAIL" FAIL "move failed rc=$rc"
    fi
    return "$rc"
}

# with_lock returns the callback status too. The lock library logs LOCK_DENY.
status=0
with_lock "$LOCK_FILE" run_job || status=$?
duration=$(get_elapsed_duration "$SCRIPT_START_TIME")
if (( status == 0 )); then
    log_event INFO RUN_COMPLETE script "$duration" SUCCESS "finished mode=$EXECUTION_MODE"
else
    log_event ERROR RUN_COMPLETE script "$duration" FAIL "workflow failed rc=$status"
fi
exit "$status"
