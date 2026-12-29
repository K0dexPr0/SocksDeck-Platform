#!/usr/bin/env bash
set -Eeuo pipefail
ROOT="$(cd -- "$(dirname -- "$0")/../.." && pwd)"
LIB="$ROOT/deploy/installer/linux/lib/socksdeck-task-runner.sh"
bash -n "$LIB"
# The runner advertises Bash 4.3 support; wait -n with PID arguments requires newer Bash.
grep -Fq 'wait -n 2>/dev/null || true' "$LIB"
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
source "$LIB"
if sd_task_init "$TMP/invalid-jobs" 33; then echo "worker cap was not enforced" >&2; exit 1; fi
sd_task_init "$TMP/valid-init" 2
sd_task_init "$TMP/parallel" 2
cat >"$TMP/prepare.sh" <<'SH'
#!/usr/bin/env bash
printf prepared >"$1"
SH
chmod 0700 "$TMP/prepare.sh"
sd_task_add prepare 2 - - "$TMP/prepare.sh" "$TMP/parallel/input"
sd_task_add configure 3 prepare - bash -c 'test "$(cat "$1")" = prepared' _ "$TMP/parallel/input"
sd_task_add independent 1 - - bash -c 'printf independent > "$1"' _ "$TMP/parallel/independent"
sd_task_run_all
[[ "${SD_TASK_STATE[prepare]}" == succeeded && "${SD_TASK_STATE[configure]}" == succeeded && "${SD_TASK_STATE[independent]}" == succeeded ]]
sd_task_init "$TMP/resource" 3
cat >"$TMP/resource-check.sh" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
lock="$1"
if ! mkdir "$lock" 2>/dev/null; then echo "resource overlap" >&2; exit 91; fi
sleep 0.1; rmdir "$lock"
SH
chmod 0700 "$TMP/resource-check.sh"
sd_task_add apt_a 1 - apt "$TMP/resource-check.sh" "$TMP/resource/apt.lock"
sd_task_add apt_b 1 - apt "$TMP/resource-check.sh" "$TMP/resource/apt.lock"
sd_task_run_all
[[ "${SD_TASK_STATE[apt_a]}" == succeeded && "${SD_TASK_STATE[apt_b]}" == succeeded ]]
sd_task_init "$TMP/failure" 2
sd_task_add bad 1 - - bash -c 'exit 23'
sd_task_add blocked 1 bad - bash -c 'touch "$1"' _ "$TMP/should-not-exist"
if sd_task_run_all; then echo "failed task graph unexpectedly succeeded" >&2; exit 1; fi
[[ "${SD_TASK_STATE[bad]}" == failed && "${SD_TASK_STATE[blocked]}" == skipped && ! -e "$TMP/should-not-exist" ]]
sd_task_init "$TMP/argv" 1
sd_task_add argv 1 - - bash -c 'printf "%s" "$1" >"$2"' _ 'value with spaces;$(false)' "$TMP/argv/value"
sd_task_run_all
[[ "$(cat "$TMP/argv/value")" == 'value with spaces;$(false)' ]]
sd_task_init "$TMP/invalid" 1
sd_task_add orphan 1 missing - true
if sd_task_run_all; then exit 1; fi
sd_task_init "$TMP/invalid-weight" 1
if sd_task_add too_heavy 1000001 - - true; then echo "task weight cap was not enforced" >&2; exit 1; fi
sd_task_init "$TMP/invalid-dependency" 1
sd_task_add malformed 1 bad-dependency - true
if sd_task_run_all; then echo "malformed dependency was accepted" >&2; exit 1; fi
sd_task_init "$TMP/duplicate" 1
sd_task_add same 1 - - true
if sd_task_add same 1 - - true; then exit 1; fi
sd_task_init "$TMP/cycle" 1
sd_task_add cycle_a 1 cycle_b - true
sd_task_add cycle_b 1 cycle_a - true
if sd_task_run_all; then echo "cyclic task graph unexpectedly succeeded" >&2; exit 1; fi
[[ "${SD_TASK_STATE[cycle_a]}" == skipped && "${SD_TASK_STATE[cycle_b]}" == skipped ]]
sd_task_init "$TMP/killed" 1
sd_task_add killed 1 - - bash -c 'kill -KILL "$PPID"'
if sd_task_run_all; then echo "SIGKILLed task unexpectedly succeeded" >&2; exit 1; fi
[[ "${SD_TASK_STATE[killed]}" == failed ]]
# A worker interrupted by TERM must not be reported as successful by its EXIT trap.
sd_task_init "$TMP/terminated" 1
sd_task_add terminated 1 - - bash -c 'kill -TERM "$PPID"'
if sd_task_run_all; then echo "TERM-interrupted task unexpectedly succeeded" >&2; exit 1; fi
[[ "${SD_TASK_STATE[terminated]}" == failed ]]
# Independent workers must be collected even when another task fails.
sd_task_init "$TMP/partial-failure" 2
[[ "$(stat -c '%a' "$TMP/partial-failure")" == "700" ]]
sd_task_add failing_worker 1 - - bash -c 'exit 17'
sd_task_add independent_worker 1 - - bash -c 'sleep 0.1; printf completed >"$1"' _ "$TMP/independent-completed"
if sd_task_run_all; then echo "partially failed task graph unexpectedly succeeded" >&2; exit 1; fi
[[ "${SD_TASK_STATE[failing_worker]}" == failed ]]
[[ "${SD_TASK_STATE[independent_worker]}" == succeeded ]]
[[ "$(cat "$TMP/independent-completed")" == completed ]]
[[ "$SD_TASK_COMPLETED_WEIGHT" -eq "$SD_TASK_TOTAL_WEIGHT" ]]
echo "SocksDeck task orchestrator tests passed."
