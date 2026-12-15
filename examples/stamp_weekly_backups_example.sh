#!/bin/bash
set -euo pipefail

# Copy this file directly into jobs/ alongside examples/. See docs/quick-start.md.
# Leave FRAMEWORK_ROOT empty for jobs/. For an external driver, set the
# absolute directory containing lib/ (omit the trailing /lib).
FRAMEWORK_ROOT=""
# Site settings. Keep logs outside the backup tree.
export EXECUTION_MODE="DRY_RUN"
export SYSTEM_NAME="NAS-STAMP"
export SERVICE_NAME="StampWeeklyBackups"
export NODE_NAME="ExampleNAS"
export SRC="/mnt/primary_storage/windows_image_backups"
EXPECTED_COUNT=3  # Advisory only. Zero disables the comparison.
LOG_DIR=""  # Default is <framework>/logs/<service>.
# Use the same lock for jobs that must never access this source concurrently.
LOCK_FILE="/tmp/windows_image_weekly.lock"
# End site settings. No library edits required.

SCRIPT_ROOT="$FRAMEWORK_ROOT"
if [[ -z "$SCRIPT_ROOT" ]]; then
    SCRIPT_ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
fi
LOG_DIR="${LOG_DIR:-$SCRIPT_ROOT/logs/$SERVICE_NAME}"

LOG_FILE="$LOG_DIR/$(date +%Y%m%d)_stamp_weekly_backup.log"
export LOG_FILE
printf 'Starting %s mode=%s root=%s log=%s\n' "$SERVICE_NAME" "$EXECUTION_MODE" "$SCRIPT_ROOT" "$LOG_FILE" >&2
if [[ "$SCRIPT_ROOT" != /* || ! -r "$SCRIPT_ROOT/lib/core/bootstrap.sh" ]]; then
    printf 'Cannot read %s/lib/core/bootstrap.sh. Put the driver in jobs/ or set FRAMEWORK_ROOT to the absolute folder containing lib/.\n' "$SCRIPT_ROOT" >&2
    exit 1
fi
source "$SCRIPT_ROOT/lib/core/bootstrap.sh"
bootstrap_init
log_event INFO MODE script 0 SUCCESS "EXECUTION_MODE=$EXECUTION_MODE"
source "$BACKUP_LIB_DIR/stamp_backups.sh"

preflight_validate_path "$SRC"
if [[ ! -r "$SRC" || ! -x "$SRC" || ( "$EXECUTION_MODE" == LIVE && ! -w "$SRC" ) ]]; then
    log_event ERROR VALIDATE "$SRC" 0 FAIL "insufficient source permissions"
    exit 1
fi
if [[ ! "$EXPECTED_COUNT" =~ ^[0-9]+$ ]]; then
    log_event ERROR VALIDATE "$SRC" 0 FAIL "expected count must be a nonnegative integer"
    exit 1
fi

run_job() {
    local rc=0
    # Surface find errors that process substitution inside stamp_backups can hide.
    if ! list_non_date_folders "$SRC" >/dev/null; then
        log_event ERROR DISCOVER "$SRC" 0 FAIL "cannot enumerate source folders"
        return 1
    fi
    stamp_backups "$SRC" "$EXPECTED_COUNT" || rc=$?
    case "$rc" in
        0) return 0 ;;
        2) log_event INFO SUMMARY workflow "STAMP=SKIPPED" SUCCESS "no new folders"
           return 0 ;;
        *) log_event ERROR SUMMARY workflow "STAMP=FAIL" FAIL "stamp failed rc=$rc"
           return "$rc" ;;
    esac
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
