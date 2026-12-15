# Troubleshoot a new job

Start with the last output you can see. The driver prints its selected root and log path to standard error before bootstrap. After setup_logging redirects both output streams, look in the daily log.

| Symptom | Check first |
| --- | --- |
| No startup line | Check task output, Bash executable, job path, read permissions and LF line endings. Run the file through Bash. |
| Cannot read bootstrap.sh | Compare the printed root with the directory containing lib/. Put the driver directly in jobs/ or set FRAMEWORK_ROOT. |
| Startup line but no log directory | Check lib/config.sh and the sourced core files. Verify the task account can traverse the path and create the log directory. Check exact spelling, capitalization and mount status. |
| BOOT then DST unbound | A source-only driver still expands a destination variable. Start from STAMP or TRIM. |
| BOOT then $2 unbound in preflight | A two-argument function received one argument. Use the correct template below. |
| No candidates or unexpected skip | Inspect immediate child names, permissions, find compatibility and COPY_MODE. Check whether the previous job actually renamed anything. |
| LOCK_DENY | Verify the lock directory is writable and check for another running job. Investigate ownership before treating an existing lock as stale. |
| COPY or MOVE fails preflight | Confirm both directories exist and run df -k on the destination. The threshold is 52,428,800 KiB available. |
| Works interactively only | Compare task identity, absolute paths, selected Bash executable and access to mounted folders. Check task output for errors before BOOT. |

## Preflight reference for driver authors

| Job | Call | Why |
| --- | --- | --- |
| STAMP, TRIM | `preflight_validate_path "$SRC"` | Check one existing directory. |
| COPY, MOVE | `preflight_validate "$SRC" "$DST" || exit "$?"` | Check both paths and destination free space. The conditional allows the library to log its own failure under strict mode. |

Removing DST from a two-argument call still leaves the function reading its second argument. An empty destination also fails the two-path check. No changes to lib/config.sh are needed.

## Capture startup failures

Confirm DRY_RUN first. This executes the job. The trace can contain private paths and job settings. Keep it private and remove it when finished.

```bash
job="/volume2/Scripts/jobs/StampWeeklyBackups.sh"
trace=$(mktemp /tmp/nas-startup.XXXXXX) || exit 1
rc=0
bash -x "$job" >"$trace" 2>&1 || rc=$?
printf 'Exit %s, trace %s\n' "$rc" "$trace"
tail -n 25 "$trace"
```

If the trace stops at exec, continue in the configured log. A normal run in DRY_RUN creates a log and takes a temporary lock.

[Return to setup](quick-start.md)
