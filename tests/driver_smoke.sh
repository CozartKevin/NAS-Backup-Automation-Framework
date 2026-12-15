#!/bin/bash
# Run against a trusted checkout. Only temporary fixtures are passed to the drivers.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp=$(mktemp -d /tmp/nas-smoke.XXXXXXXX)
trap 'rm -rf -- "$tmp"' EXIT
unset DST BACKUP_DATES_LOADED
mkdir -p "$tmp/jobs" "$tmp/src/Server One" "$tmp/src/20200101_Archive" "$tmp/src/@eaDir" "$tmp/dst"
cp -R "$root/lib" "$tmp/lib"
cd "$tmp"
mkdir "src/20210101_Archive"
for op in stamp copy move trim; do
    sed -e 's/^EXPECTED_COUNT=.*/EXPECTED_COUNT=1/' -e 's/^KEEP_DATES=.*/KEEP_DATES=1/' \
        -e 's/^FRAMEWORK_ROOT=.*/FRAMEWORK_ROOT=""/' \
        -e 's|^export EXECUTION_MODE=.*|export EXECUTION_MODE="DRY_RUN"|' \
        -e 's|^export SRC=.*|export SRC="'"$tmp"'/src"|' \
        -e 's|^export DST=.*|export DST="'"$tmp"'/dst"|' \
        -e 's|^LOG_DIR=.*|LOG_DIR="'"$tmp"'/logs/'"$op"'"|' \
        -e 's|^LOCK_FILE=.*|LOCK_FILE="'"$tmp"'/job.lock"|' \
        "$root/examples/$op"_*_example.sh > "jobs/$op.sh"
    grep -Fxq 'export EXECUTION_MODE="DRY_RUN"' "jobs/$op.sh"
    grep -Fxq "export SRC=\"$tmp/src\"" "jobs/$op.sh"
    bash -n "jobs/$op.sh"
done
run_case() {
    local op=$1 expected=$2 marker=$3 rc=0
    if [[ -d logs/$op ]]; then mv "logs/$op" "$(mktemp -d "$tmp/previous.XXXXXX")/old"; fi
    bash "jobs/$op.sh" || rc=$?
    if [[ $rc != "$expected" ]] || ! grep -Fq "$marker" logs/"$op"/*.log; then
        cat logs/"$op"/*.log >&2
        exit 1
    fi
    printf 'PASS %s %s\n' "$op" "$marker"
}
mkdir -p wrong/jobs
cp jobs/stamp.sh wrong/jobs/misplaced.sh
if bash wrong/jobs/misplaced.sh 2>startup.txt; then exit 1; fi
grep -q FRAMEWORK_ROOT startup.txt
echo 'PASS misplaced driver diagnostic'
sed 's|^FRAMEWORK_ROOT=.*|FRAMEWORK_ROOT="'"$tmp"'"|' wrong/jobs/misplaced.sh > wrong/jobs/external.sh
bash wrong/jobs/external.sh
grep -q 'SIMULATED' logs/stamp/*.log
echo 'PASS external driver with explicit root'
run_case stamp 0 SIMULATED
grep -Fq 'Server One' logs/stamp/*.log
[[ -d 'src/Server One' && ! -e job.lock ]]
# A failed operation must not be reported as a lock failure.
collision="src/$(date +%Y%m%d)_Server One"
mkdir "$collision"
run_case stamp 1 'destination exists'
grep -q 'RUN_COMPLETE.*FAIL' logs/stamp/*.log
if grep -q 'LOCK_DENY' logs/stamp/*.log; then exit 1; fi
[[ ! -e job.lock ]]
rmdir "$collision"
touch job.lock
run_case stamp 1 LOCK_DENY
[[ -f job.lock ]]
rm job.lock
mv 'src/Server One' parked
run_case stamp 0 STAMP=SKIPPED
mv parked 'src/Server One'
mv src hidden
run_case stamp 1 'directory missing'
mv hidden src
run_case trim 0 'would delete'
grep -q '20200101_Archive.*would delete' logs/trim/*.log
[[ -d src/20200101_Archive ]]
if (( $(df -k dst | awk 'NR==2 {print $4}') >= 52428800 )); then
    run_case copy 0 SIMULATED
    run_case move 0 'would move'
    [[ -d src/20200101_Archive ]]
    [[ ! -e 'dst/Server One' ]]
else
    run_case copy 3 'Insufficient disk space'
    run_case move 3 'Insufficient disk space'
    echo 'COPY and MOVE simulation skipped due to framework free space threshold'
fi
