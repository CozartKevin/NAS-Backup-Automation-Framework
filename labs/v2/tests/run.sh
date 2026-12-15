#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
passed=0
check() {
    local label=$1 config=$2 scenario=$3 expected=$4 sequence=$5 rc=0 out actual
    out=$(bash plan.sh - "$scenario" <<< "$config" 2>&1) || rc=$?
    actual=$(printf '%s\n' "$out" | awk -F ' [|] ' 'NF==11 {printf "%s%s",sep,$7;sep=","} NF!=11 {print "INVALID"}')
    if [[ $rc != "$expected" || ( $expected != 2 && $actual != "$sequence" ) || ( $expected == 2 && $out != "Invalid plan:"* ) ]]; then
        printf 'FAIL %s rc=%s\n%s\n' "$label" "$rc" "$out" >&2
        exit 1
    fi
    if [[ -n ${6:-} && $out != *"$6"* ]]; then
        printf 'FAIL %s missing %s\n%s\n' "$label" "$6" "$out" >&2
        exit 1
    fi
    printf 'PASS %s\n' "$label"
    passed=$((passed+1))
}
# Independent inputs. No shipped example files required.
stamp=$'STEPS=STAMP\nSRC=/a\nEXPECTED_COUNT=4'
weekly=$'STEPS=STAMP,COPY,TRIM\nSRC=/a\nDST=/b\nKEEP_DATES=5\nTRIM_TARGET=DST'
move=$'STEPS=STAMP,MOVE\nSRC=/a\nDST=/b'
check stamp "$stamp" success 0 MODE,STAMP,RUN_COMPLETE
check success "$weekly" success 0 MODE,STAMP,COPY,VERIFY,TRIM,RUN_COMPLETE
check empty "$weekly" empty 0 MODE,STAMP,RUN_COMPLETE
check partial "$weekly" partial 1 MODE,STAMP,RUN_COMPLETE
check mismatch "$stamp" mismatch 0 MODE,STAMP_VALIDATE,STAMP,RUN_COMPLETE
check offline "$weekly" unmounted 1 MODE,VALIDATE,RUN_COMPLETE
check transfer "$weekly" transfer-fail 1 MODE,STAMP,COPY,RUN_COMPLETE
check verification "$weekly" unverified 1 MODE,STAMP,COPY,VERIFY,RUN_COMPLETE
check retention "$weekly" trim-fail 1 MODE,STAMP,COPY,VERIFY,TRIM,RUN_COMPLETE
check archive "$move" success 0 MODE,STAMP,MOVE,VERIFY,CLEAN,RUN_COMPLETE
check cleanup-blocked "$move" unverified 1 MODE,STAMP,MOVE,VERIFY,RUN_COMPLETE
check standalone-move $'STEPS=MOVE\nSRC=/a\nDST=/b\nSELECT=oldest' success 0 MODE,MOVE,VERIFY,CLEAN,RUN_COMPLETE
check standalone-copy $'STEPS=COPY\nSRC=/a\nDST=/b\nSELECT=newest' success 0 MODE,COPY,VERIFY,RUN_COMPLETE
check standalone-trim $'STEPS=TRIM\nSRC=/a\nTRIM_TARGET=SRC\nKEEP_DATES=1' success 0 MODE,TRIM,RUN_COMPLETE
check stamp-copy $'STEPS=STAMP,COPY\nSRC=/a\nDST=/b' success 0 MODE,STAMP,COPY,VERIFY,RUN_COMPLETE
check crlf $'STEPS=STAMP\r\nSRC=/path with spaces\r' success 0 MODE,STAMP,RUN_COMPLETE
check live "$stamp"$'\nEXECUTION_MODE=LIVE' success 2 ''
check duplicate "$stamp"$'\nSRC=/b' success 2 ''
check typo "$stamp"$'\nSRCC=/b' success 2 ''
check stray-dst "$stamp"$'\nDST=/b' success 2 ''
check order $'STEPS=TRIM,COPY\nSRC=/a' success 2 ''
check overlap "${weekly/DST=\/b/DST=\/a\/b}" success 2 ''
check target "${weekly%TRIM_TARGET=*}" success 2 ''
check zero "${weekly/KEEP_DATES=5/KEEP_DATES=0}" success 2 ''
check count "${stamp/COUNT=4/COUNT=-1}" success 2 ''
check missing-dst $'STEPS=STAMP,COPY\nSRC=/a' success 2 ''
check stale-selection "$move"$'\nSELECT=newest' success 2 ''
counted=$weekly$'\nEXPECTED_COUNT=4'
full=MODE,STAMP_VALIDATE,STAMP,COPY,VERIFY,TRIM,RUN_COMPLETE
blocked=MODE,STAMP_VALIDATE,STAMP,COPY,VERIFY,RUN_COMPLETE
check default "$counted" mismatch 0 "$full" 'TRIM | /b | 0 | SKIP'
check source-target "${counted/TRIM_TARGET=DST/TRIM_TARGET=SRC}" mismatch 0 "$full" 'TRIM | /a | 0 | SKIP'
check explicit "$counted"$'\nON_COUNT_MISMATCH=SKIP_TRIM' mismatch 0 "$full" 'TRIM | /b | 0 | SKIP'
check proceed "$counted"$'\nON_COUNT_MISMATCH=CONTINUE' mismatch 0 "$full" 'TRIM | /b | 0 | SIMULATED'
check abort "$counted"$'\nON_COUNT_MISMATCH=ABORT' mismatch 1 MODE,STAMP_VALIDATE,STAMP_VALIDATE,RUN_COMPLETE
check none "$counted" empty 0 MODE,STAMP_VALIDATE,STAMP,RUN_COMPLETE
check normal "$counted" success 0 MODE,STAMP,COPY,VERIFY,TRIM,RUN_COMPLETE 'TRIM | /b | 0 | SIMULATED'
check verify-failure "$counted"$'\nON_COUNT_MISMATCH=CONTINUE' mismatch+unverified 1 "$blocked"
check failed-copy "$counted" mismatch+transfer-fail 1 MODE,STAMP_VALIDATE,STAMP,COPY,RUN_COMPLETE
check failed-rename "$counted" mismatch+partial 1 MODE,STAMP_VALIDATE,STAMP,RUN_COMPLETE
check bad-policy "$counted"$'\nON_COUNT_MISMATCH=SKIP' success 2 ''
check no-threshold "$weekly"$'\nON_COUNT_MISMATCH=CONTINUE' success 2 ''
check wrong-job "$stamp"$'\nON_COUNT_MISMATCH=SKIP_TRIM' success 2 ''
echo "$passed policy and config checks passed"
