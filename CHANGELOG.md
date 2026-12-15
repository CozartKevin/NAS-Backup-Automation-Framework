# Changelog

## v1.2.0 — Deployment and usability

This release makes it easier to deploy a new job from the repository alone. Each example runs one operation and defaults to `DRY_RUN`. The shared libraries and structured log format are unchanged from v1.1.0.

**Upgrade impact** — The COPY example no longer stamps folders. If a scheduled task runs that example directly, review it before replacing the file. Private drivers keep their existing behavior.

### Added

- A [standalone STAMP example](examples/stamp_weekly_backups_example.sh) for renaming completed backup folders in place. It needs only a source path and an advisory expected count. It checks access and discovery, reports an empty batch as a successful skip, and reports name collisions as failures.
- A [first-deployment guide](docs/quick-start.md) covering installation, private job placement, configuration, dry-run verification and DSM Task Scheduler setup.
- A [troubleshooting guide](docs/troubleshooting.md) for startup failures, missing logs, preflight arguments, discovery, locks and scheduler permissions.
- A [smoke test](tests/driver_smoke.sh) that runs the examples with the bundled libraries against temporary folders. It checks startup diagnostics, explicit framework paths, lock contention, rename collisions, empty batches, missing sources and retention selection. COPY and MOVE test either simulated transfers or low-space rejection according to available space.
- Matching [sample logs](docs/logging-format.md#sample-output-files) for each operation. The previous weekly VM and monthly retention logs remain available.

### Changed

- The README opens with a job selection table and setup instructions. All four templates group site settings at the top.
- Drivers directly under `jobs/` discover the framework automatically. Drivers elsewhere can set `FRAMEWORK_ROOT` to the absolute directory containing `lib/`. An empty `LOG_DIR` selects `logs/<service>/` under that root.
- Drivers print the resolved root, execution mode and log path to standard error before loading the framework. An unreadable bootstrap file now produces a placement hint even when no log exists.
- STAMP and COPY share a default lock for their example source. MOVE and TRIM share another. A shared lock prevents overlap and does not enforce ordering.
- Git ignores new private drivers under `/jobs/`. Existing tracked files remain tracked.

### Fixed

- The former combined example renamed folders and then searched for undated names. A dry run left those names intact, so the mismatch could surface only during a live run. The new [COPY example](examples/copy_weekly_backups_example.sh) selects folders independently.
- STAMP and TRIM use the single-path preflight. COPY and MOVE use both paths and preserve the existing 50 GiB free-space check. The updated examples allow preflight to record its own failure under Bash strict mode.
- A failed operation inside `with_lock` no longer produces a misleading second error claiming that the lock could not be acquired. Drivers preserve the returned status and record the outcome after the lock wrapper returns.

### Upgrading from v1.1.0

1. Preserve private drivers, scheduler commands and any local edits under `examples/`. No shared library migration is required. Copy a new template into `jobs/` to adopt the new behavior.
2. Choose COPY mode deliberately. `non_date` selects undated folders. `newest` and `oldest` select one date group. The newest group may be stale or incomplete after a skipped or failed STAMP. Check the actual batch before copying.
3. Review source and destination paths, lock names and log locations. Preserve the previous lock path when coordinating with existing jobs. Check any reporting rules tied to the previous service name or log directory.
4. Run `bash tests/driver_smoke.sh` from the framework root. Then run each private job in `DRY_RUN` under its scheduled identity. Verify the selected folders, simulated actions, exit status and log before enabling live execution.

### Operational limits

- STAMP's expected count is advisory. A mismatch does not prevent renames. TRIM counts distinct date groups across the source, so it cannot guarantee a minimum number of backups per machine.
- Dry runs create logs and temporary locks. They do not verify live storage changes or restore capability.
- The release retains the Bash driver model. Existing jobs do not need a new launcher or configuration file.
