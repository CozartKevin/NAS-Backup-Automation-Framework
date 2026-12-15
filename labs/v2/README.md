# NAS workflows • v2 design lab

**Decision to review** — Give DSM one job per schedule. An administrator chooses an ordered recipe and fills in paths. The framework owns validation, locking, logging and failure policy. Keep v1.2.0 installed and unchanged.

This isolated teaching project simulates decisions. It never reads the configured backup directories or calls storage operations. Even the success case assumes a verified batch. This is neither a backup nor a real DRY_RUN. Never replace a scheduled backup with this lab.

## Decision 001 • Count mismatch before STAMP

In STAMP,COPY,TRIM jobs with a positive EXPECTED_COUNT, compare the number of eligible folders with that expectation before changing anything. This simulation injects a mismatch. It does not inspect folders or validate backup contents.

| ON_COUNT_MISMATCH | Nonempty batch with too few or too many folders |
| --- | --- |
| SKIP_TRIM (default) | Warn, stamp the available batch, copy and verify it, then log TRIM as SKIP. |
| CONTINUE | Warn and permit retention only after all earlier steps succeed. |
| ABORT | Fail before any rename. |

Try `bash plan.sh examples/weekly.conf mismatch`. To compare policies, append `ON_COUNT_MISMATCH=ABORT` or `ON_COUNT_MISMATCH=CONTINUE` to a copy of weekly.conf and repeat. Try `mismatch+unverified` to see the failure override. SKIP and SIMULATED both appear under the TRIM action, so inspect the result column.

Scope is limited to this recipe. Other STAMP jobs keep advisory behavior. Missing or zero EXPECTED_COUNT disables the check. An explicit policy without a positive count or on another recipe is invalid. Empty discovery never selects an old batch. It warns and skips for a positive count on this recipe, or fails under ABORT. A partial rename, failed transfer or failed verification always stops the chain. A separate TRIM task cannot see this in-memory decision.

Simulator convention pending production review: a clean warning returns 0, an aborted or failed run returns 1. Check WARN events independently of the exit status. A count cannot establish machine identity or freshness.

## First five minutes

From the repository root in Git Bash or WSL, run `cd labs/v2`. Run these commands from that directory.

```bash
bash plan.sh examples/weekly.conf
bash plan.sh examples/weekly.conf unverified
echo "$?"
bash tests/run.sh
bash tests/examples.sh
```

Look at column 7. The first run reaches TRIM. The second ends with VERIFY and RUN_COMPLETE, returns 1 and excludes TRIM. Try empty, partial, unmounted, transfer-fail or trim-fail in place of unverified. Use mismatch with a positive EXPECTED_COUNT. Read the verification test in tests/run.sh. It specifies input, scenario, expected exit status and the exact action order. Add another test for failed transfer during STAMP,MOVE. Predict which actions must be absent, then run the tests.

## Test an inline job locally

To simulate a scheduled job without a NAS, paste this entire block into Bash. Keep JOB on a line by itself. The quoted delimiter prevents the shell from evaluating the configuration.

```bash
bash plan.sh - unverified <<'JOB'
STEPS=STAMP,COPY,TRIM
SRC=/volume1/Backups/WindowsImageBackup
DST=/volume2/Archive/WindowsImageBackup
EXPECTED_COUNT=4
TRIM_TARGET=DST
KEEP_DATES=5
JOB
```

Expect a simulated failure. The local planner never opens the configured backup paths.

## Proposed config contract

One KEY=value per line. Use literal paths with spaces, without Bash quotes. Blank lines and lines starting with # are allowed. No variable expansion, shell commands, arbitrary conditions or include files. The parser rejects unknown fields and duplicates. It checks paths lexically. Real mount identity, aliases, permissions, available space and any configured log directory must be checked separately by production code.

| STEPS | Required beyond SRC | Meaning |
| --- | --- | --- |
| STAMP | None | Date undated folders in place |
| COPY | DST, SELECT | newest, oldest or non_date |
| MOVE | DST, SELECT=oldest | Preserve the existing oldest-group behavior |
| TRIM | TRIM_TARGET=SRC, KEEP_DATES | Keep a positive number of distinct date groups |
| STAMP,COPY | DST | Copy exactly the newly stamped batch |
| STAMP,MOVE | DST | Move that batch, not the oldest archive |
| STAMP,COPY,TRIM | DST, TRIM_TARGET, KEEP_DATES | Explicitly choose SRC or DST for retention |

For STAMP recipes, EXPECTED_COUNT is optional. Zero disables the advisory check. SYSTEM_NAME, SERVICE_NAME and NODE_NAME can preserve reporting identities. The lab defaults to NAS plus the first operation, the joined step names and OfflineLab. EXECUTION_MODE defaults to DRY_RUN. LIVE is rejected. The lab writes the same 11 pipe-separated fields as v1 to standard output with LAB messages and placeholder metrics. Keep these results outside production reporting.

## Production design and acceptance criteria

1. DSM chooses the account and schedule. The runner loads data, validates every step and logs configuration errors to standard error if logging is unavailable. Preserve the v1 run ID, field order, timestamps and service identity. Keep one run ID for the chain.
2. Preflight every storage endpoint before the first modification. Confirm expected mounts, canonical path separation, permissions, tools, free space and completed backup writers. Existing backup folders and completed VM exports are in scope. VM orchestration and backup creation remain external.
3. Lock all affected resources in stable order for the full workflow. Coordinate with v1 lock paths. Discover under lock and build a list of original and planned paths. Use the list for downstream work, including DRY_RUN. Never rediscover newest as a substitute. Persist the exact batch and per-item outcomes before live mutations. Block fresh runs on unresolved partial work.
4. A clean empty discovery stops dependent work successfully. Discovery errors, partial changes and collisions fail. A count mismatch remains advisory for v1 parity. Apply Decision 001 to chained retention.
5. Verify every intended destination before permitting dependent cleanup. A successful command or nonempty directory alone is insufficient. Design and test a content verification policy and failure recovery before LIVE. A move must stage, verify and only then remove originals. The v1 move helper uses rsync --remove-source-files, so it cannot directly implement that sequence.
6. Retention is an independent policy over all date groups on the explicit target. Preview deletion candidates. Protect the current batch and reject ambiguous selections. Global retention does not guarantee a restore point for each machine.
7. Report the failed step, blocked actions and recovery information. Release locks on exit. The simulator uses 0 for success or clean skip, 1 for operational failure, and 2 for invalid input. Normalize v1 STAMP return 2 to a skip only after confirmed empty discovery. Preserve original operation codes in real logs.

## Migration checkpoints

- Install v2 alongside v1 with a separate path and separate preview logs. Leave the scheduled v1 task intact. Preserve custom service names, log directory, filename pattern, lock path and timing. These storage and compatibility options are future work.
- Compare the v1 and v2 plans on the same disposable input. Verify exact selections, skips, log parsing, error outcomes and restore behavior. Include a failed-copy retry after successful stamping. Never advance to a different batch on retry.
- Switch one job at a time only after validation. Disable its old schedule before enabling the new one. Never run two LIVE writers. To roll back, stop the new schedule and reconcile any partial changes before restoring the old task. Reverting the scheduler cannot undo filesystem changes.

## CI in small steps

Run the two local test commands first. The first suite depends only on plan.sh. The second validates shipped examples. [GitHub Actions](../../.github/workflows/v2-lab.yml) runs both commands on Ubuntu for pushes to feature/refactor-v2.0 and pull requests affecting this lab or its workflow. It has no NAS connection or deployment step. Keep client settings in the ignored jobs/ directory inside labs/v2. Use synthetic data for tests.
