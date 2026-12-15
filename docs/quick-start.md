# First deployment on a Synology NAS

Start with one job. This walkthrough stamps completed backup directories in place. To copy, move or trim instead, use the matching row in [Choose a job](#choose-a-job) and follow the same installation steps. The framework manages backups created by other software.

## 1. Find the framework root

Extract the full ZIP. Open the directory containing both README.md and lib/. That directory is the framework root. Keep lib/config.sh, lib/core/ and lib/backup/ together. You do not need to edit any of them.

This guide uses /volume2/Scripts as the root. If extraction created another folder under Scripts, change the first line below to include it. Use the account that will run the scheduled task.

```bash
ROOT="/volume2/Scripts"
cd "$ROOT" || exit 1
pwd
ls -l lib/config.sh lib/core/bootstrap.sh examples/stamp_weekly_backups_example.sh
command -v bash
```

All three files should be readable. Save the absolute Bash path for Task Scheduler. If the files are missing, locate the folder containing lib/ before continuing. Keep shell files in LF format.

## 2. Test without using a backup share

```bash
bash tests/driver_smoke.sh
```

This copies the libraries into a temporary directory and runs the four drivers against disposable folders. Expect PASS lines. On small /tmp filesystems COPY and MOVE should reject the destination. The test prints a skip notice for those simulations after checking the rejection. Run the configured jobs against their actual destinations in DRY_RUN before relying on them.

The date helpers use find with -printf and -regextype posix-extended. A discovery error warrants investigation even if another log entry reports no folders. For LIVE operations, verify the required commands and options on the target NAS, including mv -T for STAMP and rsync for COPY and MOVE.

## Choose a job

| Goal | Template in examples/ | Operation settings |
| --- | --- | --- |
| Add today's NAS date to undated machine folders | [STAMP](../examples/stamp_weekly_backups_example.sh) | SRC, EXPECTED_COUNT |
| Copy a selected group or sync existing destination folders | [COPY](../examples/copy_weekly_backups_example.sh) | SRC, DST, COPY_MODE |
| Move the oldest dated group to another location | [MOVE](../examples/move_monthly_archives_example.sh) | SRC, DST |
| Retain the newest N distinct date prefixes | [TRIM](../examples/trim_retention_example.sh) | SRC, KEEP_DATES |

## 3. Create a private job

From the framework root, copy just the template you need. Use a new filename for each instance. The example below refuses to replace an existing job.

```bash
mkdir -p jobs || exit 1
job="$PWD/jobs/StampWeeklyBackups.sh"
if [[ -e "$job" ]]; then
    printf 'Already exists — inspect %s before editing\n' "$job"
else
    cp examples/stamp_weekly_backups_example.sh "$job"
fi
```

Keep private jobs and logs out of commits. The included .gitignore covers jobs/ and logs/ for new files. Back up job settings separately before upgrading. Keep examples/ unchanged so you can compare your settings against the next release.

### Where should the driver live?

| Driver location when lib is /volume2/Scripts/lib | FRAMEWORK_ROOT |
| --- | --- |
| /volume2/Scripts/jobs/StampWeeklyBackups.sh | Leave empty |
| /volume2/Scripts/StampWeeklyBackups.sh | "/volume2/Scripts" |
| /volume2/Scripts/jobs/weekly/StampWeeklyBackups.sh | "/volume2/Scripts" |
| /volume2/PrivateJobs/StampWeeklyBackups.sh | "/volume2/Scripts" |

With the field empty, the driver looks one level above its own directory. Its working directory does not matter. The explicit value points to the parent of lib/. If your job is in another directory, set this field once instead of changing the source lines.

## 4. Edit the settings at the top

For a NAS with four completed machine backups, change these lines in the private STAMP driver. Leave the remaining lines in place.

```bash
export NODE_NAME="BackupNAS01"
export SRC="/volume1/Server-Backups/WindowsImageBackup"
EXPECTED_COUNT=4
```

Choose the parent whose immediate children are the machine names. If SRC contains Server01, Server02, Server03 and Server04, a run on December 14, 2026 would propose 20261214_Server01 through 20261214_Server04. Pointing one level higher could rename WindowsImageBackup itself.

| Field | How to set it |
| --- | --- |
| EXECUTION_MODE | Keep DRY_RUN through the first scheduled test. |
| SYSTEM_NAME | Keep the label supplied by the template unless your reporting rules require another. |
| SERVICE_NAME | Use a distinct job name for reporting and default logs. |
| NODE_NAME | Identify the NAS running the job. |
| LOG_DIR | Empty selects logs/<service> under the root. For a read-only checkout choose a writable absolute directory outside all backup trees. |
| LOCK_FILE | Use a simple writable absolute path. Jobs that must exclude one another need the same lock. Choose separate paths for independent sources. |
| SRC | Existing, readable and traversable parent directory. Confirm the intended volume is mounted. Check write access for rename, move or delete. |
| DST | COPY and MOVE only. Use a separate, existing writable directory outside SRC. Confirm the mount and capacity. Preflight enforces 50 GiB free, even in DRY_RUN. It does not size the job. |

### Operation-specific decisions

- **STAMP** skips @eaDir and names beginning with eight digits and an underscore. Other direct subdirectories, including hidden folders, may qualify. EXPECTED_COUNT warns on a mismatch. It never limits the batch. Zero disables the comparison. A collision fails that rename and other folders may still be processed.
- **COPY** uses non_date for undated names, newest for the highest date prefix or oldest for the lowest. A previous live STAMP changes the selection. A dry-run STAMP leaves the original names in place. If the latest stamp skipped or failed, newest can pick a stale or partial batch. Verify the selected group before scheduling the jobs together.
- **MOVE** processes one oldest dated group. Verify the simulated move and cleanup lines. Check for active writers and verify the archive destination before a live run.
- **TRIM** with KEEP_DATES=5 retains five distinct date prefixes across the entire source. A group may contain multiple machines. Missing machines on recent dates can leave fewer than five backups per machine. Review every proposed deletion.

## 5. Run the private job

In Bash, use the absolute path to your saved job. Confirm the file still says DRY_RUN.

```bash
job="/volume2/Scripts/jobs/StampWeeklyBackups.sh"
bash -n "$job" || exit 1
rc=0
bash "$job" || rc=$?
printf 'Job exit status %s\n' "$rc"
```

The startup line prints the root, mode and log path. Open that file. With the default STAMP settings, use the following command.

```bash
tail -n 40 "/volume2/Scripts/logs/StampWeeklyBackups/$(date +%Y%m%d)_stamp_weekly_backup.log"
```

Check the latest run ID. Expect BOOT, DRY_RUN, validation and lock acquisition. Compare each SIMULATED action with the exact intended names. Look for RUN_COMPLETE and LOCK_RELEASE. Verify the original folders remain unchanged. A successful STAMP skip means no eligible folders were found. If you expected new folders, investigate before scheduling. See [sample runs](logging-format.md#sample-output-files) or [troubleshooting](troubleshooting.md).

## 6. Schedule the same file

Create a user-defined script task in DSM Task Scheduler. Select the tested account. Enter a command using the Bash path you found in step 1 and the absolute driver path. For example, if Bash is /bin/bash, enter just this line.

```bash
/bin/bash "/volume2/Scripts/jobs/StampWeeklyBackups.sh"
```

Run it manually from the scheduler in DRY_RUN and compare the new run ID and actions with the shell test. A lock prevents overlap but does not wait or enforce successful completion of another job.

Before switching a private job to LIVE, confirm the backup writer has finished, verify permissions and storage, and rehearse the operation and restore procedure on disposable data. DRY_RUN tests selection and logging. It cannot prove a real rename, transfer or deletion will succeed. Inspect the first live log and actual destination before leaving a schedule unattended.
