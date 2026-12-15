#!/bin/bash
# Offline policy simulator. No storage adapters, directory scans or live mode.
set -eu
export LC_ALL=C
die() { printf 'Invalid plan: %s\n' "$*" >&2; exit 2; }
[[ $# -ge 1 && $# -le 2 ]] || die 'usage: bash plan.sh FILE|- [scenario]'
scenario=${2:-success}
mismatch=0
case "$scenario" in
    mismatch) mismatch=1; scenario=success ;;
    mismatch+partial|mismatch+transfer-fail|mismatch+unverified|mismatch+trim-fail)
        mismatch=1; scenario=${scenario#mismatch+} ;;
esac
case "$scenario" in success|empty|partial|transfer-fail|unverified|unmounted|trim-fail) ;; *) die 'unknown scenario';; esac
if [[ $1 != - ]]; then
    [[ -f $1 && -r $1 ]] || die 'cannot read config'
    exec < "$1"
fi
policy=''
seen=' '
steps='' src='' dst='' count='' keep='' target='' select_mode='' service='' node='' system=''
line=0
while IFS= read -r row || [[ -n $row ]]; do
    line=$((line+1))
    row=${row%$'\r'}
    case "$row" in ''|'#'*) continue;; esac
    [[ $row == *=* ]] || die "line $line expected KEY=value"
    key=${row%%=*}
    value=${row#*=}
    [[ $key =~ ^[A-Z_]+$ ]] || die "line $line invalid key"
    [[ $seen != *" $key "* ]] || die "line $line duplicate $key"
    seen+="$key "
    [[ -n $value && $value != *'|'* && $value != *[[:cntrl:]]* ]] || die "line $line invalid value"
    case "$key" in
        STEPS) steps=$value ;;
        SRC) src=$value ;;
        DST) dst=$value ;;
        ON_COUNT_MISMATCH) policy=$value ;;
        EXPECTED_COUNT) count=$value ;;
        KEEP_DATES) keep=$value ;;
        TRIM_TARGET) target=$value ;;
        SELECT) select_mode=$value ;;
        SERVICE_NAME) service=$value ;;
        SYSTEM_NAME) system=$value ;;
        NODE_NAME) node=$value ;;
        EXECUTION_MODE) [[ $value == DRY_RUN ]] || die 'only DRY_RUN accepted' ;;
        *) die "line $line unknown key $key" ;;
    esac
done
case "$steps" in STAMP|COPY|MOVE|TRIM|STAMP,COPY|STAMP,MOVE|STAMP,COPY,TRIM) ;; *) die 'unsupported STEPS or order';; esac
valid_path() {
    [[ $1 == /* && $1 != */ && $1 != *//* && "$1/" != */../* && "$1/" != */./* ]]
}
valid_path "$src" || die 'SRC must be absolute, without trailing slash or dot components'
if [[ $steps == *COPY* || $steps == *MOVE* ]]; then
    valid_path "$dst" || die 'DST required for COPY or MOVE'
    [[ "$src/" != "$dst/"* && "$dst/" != "$src/"* ]] || die 'overlapping paths'
else
    [[ -z $dst ]] || die 'unexpected DST'
fi
if [[ $steps == STAMP* ]]; then
    [[ ${count:-0} =~ ^(0|[1-9][0-9]*)$ ]] || die 'invalid EXPECTED_COUNT'
else
    [[ -z $count ]] || die 'unexpected EXPECTED_COUNT'
fi
if [[ -n $policy ]]; then
    [[ $steps == STAMP,COPY,TRIM && ${count:-0} != 0 ]] || die 'ON_COUNT_MISMATCH requires STAMP,COPY,TRIM and positive EXPECTED_COUNT'
    case "$policy" in SKIP_TRIM|CONTINUE|ABORT) ;; *) die 'invalid ON_COUNT_MISMATCH';; esac
fi
if [[ $steps == STAMP,COPY,TRIM && ${count:-0} != 0 ]]; then
    policy=${policy:-SKIP_TRIM}
fi
if [[ $steps == COPY ]]; then
    case "$select_mode" in newest|oldest|non_date) ;; *) die 'COPY requires SELECT=newest, oldest or non_date';; esac
elif [[ $steps == MOVE ]]; then
    [[ $select_mode == oldest ]] || die 'standalone MOVE requires SELECT=oldest'
else
    [[ -z $select_mode ]] || die 'unexpected SELECT'
fi
if [[ $steps == *TRIM ]]; then
    [[ $keep =~ ^[1-9][0-9]*$ ]] || die 'KEEP_DATES must be positive'
    if [[ $steps == TRIM ]]; then
        [[ $target == SRC ]] || die 'standalone TRIM requires TRIM_TARGET=SRC'
    else
        [[ $target == SRC || $target == DST ]] || die 'choose TRIM_TARGET=SRC or DST'
    fi
else
    [[ -z $keep && -z $target ]] || die 'unexpected retention settings'
fi
if (( mismatch )); then
    [[ ${count:-0} != 0 ]] || die 'requires a positive expected count'
fi
case "$scenario" in
    empty|partial) [[ $steps == STAMP* ]] || die 'requires STAMP';;

    transfer-fail|unverified) [[ -n $dst ]] || die 'requires COPY or MOVE';;
    trim-fail) [[ -n $target ]] || die 'requires TRIM';;
esac
service=${service:-${steps//,/-}}
system=${system:-NAS-${steps%%,*}}
node=${node:-OfflineLab}
run_id="$(date -u +%Y%m%dT%H%M%SZ)-$$"
event() {
    printf '%s | %s | %s | %s | %s | %s | %s | %s | %s | %s | LAB %s\n' \
      "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$run_id" "$1" "$system" "$service" "$node" "$2" "$3" 0 "$4" "$5"
}
stop_failed() {
    event WARN "$1" workflow FAIL "$2"
    event ERROR RUN_COMPLETE script FAIL 'dependent steps blocked'
    exit 1
}
event INFO MODE script SIMULATED "scenario=${2:-success} steps=$steps no filesystem operations"
if [[ $scenario == unmounted ]]; then stop_failed VALIDATE 'required storage missing'; fi
batch=$select_mode
skip_trim=0
if [[ $scenario == empty && -n $policy ]]; then mismatch=1; fi
if (( mismatch )); then
    event WARN STAMP_VALIDATE "$src" MISMATCH "expected=$count policy=${policy:-ADVISORY}"
    case "$policy" in
        ABORT) stop_failed STAMP_VALIDATE 'count mismatch before stamping' ;;
        SKIP_TRIM) skip_trim=1 ;;
    esac
fi
if [[ $steps == STAMP* ]]; then
    case "$scenario" in
        empty) event INFO STAMP "$src" SKIP 'no candidates'
               event INFO RUN_COMPLETE script SKIP 'nothing to process'; exit 0 ;;
        partial) stop_failed STAMP 'partial rename, reconcile before retry' ;;

    esac
    batch=current-run
    event INFO STAMP "$src" SIMULATED "batch=$batch"
fi
if [[ -n $dst ]]; then
    action=COPY
    if [[ $steps == *MOVE* ]]; then action=MOVE; fi
    if [[ $scenario == transfer-fail ]]; then stop_failed "$action" 'transfer failed'; fi
    event INFO "$action" "$dst" SIMULATED "from=$src batch=$batch"
    if [[ $scenario == unverified ]]; then stop_failed VERIFY 'incomplete verification'; fi
    event INFO VERIFY "$dst" SIMULATED 'assume exact batch verified'
    if [[ $action == MOVE ]]; then event INFO CLEAN "$src" SIMULATED "batch=$batch"; fi
fi
if [[ -n $target ]]; then
    path=$src
    if [[ $target == DST ]]; then path=$dst; fi
    if (( skip_trim )); then
        event WARN TRIM "$path" SKIP 'count mismatch, retention suppressed'
        event WARN RUN_COMPLETE script SIMULATED 'count mismatch, verified copy assumed, TRIM skipped'
        exit 0
    fi
    if [[ $scenario == trim-fail ]]; then stop_failed TRIM 'retention failed'; fi
    event INFO TRIM "$path" SIMULATED "keep_dates=$keep"
fi
event INFO RUN_COMPLETE script SIMULATED 'end of hypothetical path'
