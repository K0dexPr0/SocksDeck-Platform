#!/usr/bin/env bash
# Bounded DAG scheduler: explicit argv, weighted progress, isolated logs and resource locks.
[[ -n "${SOCKSDECK_TASK_RUNNER_LOADED:-}" ]] && return 0
SOCKSDECK_TASK_RUNNER_LOADED=1
declare -ag SD_TASK_IDS=()
declare -Ag SD_TASK_WEIGHT=() SD_TASK_DEPS=() SD_TASK_RESOURCE=() SD_TASK_STATE=() SD_TASK_PID=() SD_TASK_RC=() SD_TASK_LOG=() SD_TASK_RCFILE=()
SD_TASK_TOTAL_WEIGHT=0 SD_TASK_COMPLETED_WEIGHT=0 SD_TASK_LOG_DIR="" SD_TASK_MAX_JOBS=2

sd_task_init() {
  local log_dir="${1:-}" max_jobs="${2:-2}"
  if (( BASH_VERSINFO[0] < 4 || (BASH_VERSINFO[0] == 4 && BASH_VERSINFO[1] < 3) )); then
    printf 'bash_version_4_3_or_newer_required\n' >&2
    return 69
  fi
  [[ "$max_jobs" =~ ^[1-9][0-9]*$ ]] && (( max_jobs <= 32 )) || { printf 'invalid_max_jobs=%s\n' "$max_jobs" >&2; return 64; }
  [[ -n "$log_dir" ]] || log_dir="${TMPDIR:-/tmp}/socksdeck-tasks.$$"
  install -d -m 0700 -- "$log_dir" || return
  chmod 0700 -- "$log_dir" || return
  SD_TASK_IDS=(); SD_TASK_WEIGHT=(); SD_TASK_DEPS=(); SD_TASK_RESOURCE=()
  SD_TASK_STATE=(); SD_TASK_PID=(); SD_TASK_RC=(); SD_TASK_LOG=(); SD_TASK_RCFILE=()
  SD_TASK_TOTAL_WEIGHT=0; SD_TASK_COMPLETED_WEIGHT=0
  SD_TASK_LOG_DIR="$log_dir"; SD_TASK_MAX_JOBS="$max_jobs"
}
sd_task_add() {
  local id="${1:-}" weight="${2:-}" deps="${3:--}" resource="${4:--}"
  shift 4 2>/dev/null || { printf 'usage=sd_task_add_ID_WEIGHT_DEPS_RESOURCE_COMMAND_ARGS\n' >&2; return 64; }
  [[ "$id" =~ ^[a-zA-Z][a-zA-Z0-9_]{0,63}$ ]] || { printf 'invalid_task_id=%s\n' "$id" >&2; return 64; }
  [[ "$weight" =~ ^[1-9][0-9]*$ ]] && (( weight <= 1000000 )) || { printf 'invalid_task_weight=%s\n' "$weight" >&2; return 64; }
  (( ${#SD_TASK_IDS[@]} < 128 )) || { printf 'task_limit_exceeded\n' >&2; return 64; }
  [[ "$resource" == "-" || "$resource" =~ ^[a-zA-Z][a-zA-Z0-9_.-]{0,63}$ ]] || { printf 'invalid_task_resource=%s\n' "$resource" >&2; return 64; }
  (( $# > 0 )) || { printf 'task_command_missing=%s\n' "$id" >&2; return 64; }
  [[ -z "${SD_TASK_STATE[$id]+x}" ]] || { printf 'duplicate_task_id=%s\n' "$id" >&2; return 64; }
  SD_TASK_IDS+=("$id"); SD_TASK_WEIGHT["$id"]="$weight"; SD_TASK_DEPS["$id"]="$deps"; SD_TASK_RESOURCE["$id"]="$resource"
  SD_TASK_STATE["$id"]="pending"; SD_TASK_LOG["$id"]="$SD_TASK_LOG_DIR/$id.log"; SD_TASK_RCFILE["$id"]="$SD_TASK_LOG_DIR/$id.rc"
  SD_TASK_TOTAL_WEIGHT=$((SD_TASK_TOTAL_WEIGHT + weight))
  local var="SD_TASK_ARGV_$id"; declare -g -a "$var"; local -n argv="$var"; argv=("$@")
}
sd_task_validate() {
  local id dep
  for id in "${SD_TASK_IDS[@]}"; do
    [[ "${SD_TASK_DEPS[$id]}" != "-" && -n "${SD_TASK_DEPS[$id]}" ]] || continue
    local -A seen=()
    IFS=',' read -r -a _sd_deps <<<"${SD_TASK_DEPS[$id]}"
    for dep in "${_sd_deps[@]}"; do
      [[ "$dep" =~ ^[a-zA-Z][a-zA-Z0-9_]{0,63}$ && "$dep" != "$id" ]] || { printf 'invalid_dependency=%s:%s\n' "$id" "$dep" >&2; return 64; }
      [[ -n "${SD_TASK_STATE[$dep]+x}" ]] || { printf 'unknown_dependency=%s:%s\n' "$id" "$dep" >&2; return 64; }
      [[ -z "${seen[$dep]+x}" ]] || { printf 'duplicate_dependency=%s:%s\n' "$id" "$dep" >&2; return 64; }
      seen["$dep"]=1
    done
  done
}
sd_task_resource_busy() {
  local wanted="$1" id
  [[ "$wanted" != "-" ]] || return 1
  for id in "${SD_TASK_IDS[@]}"; do
    [[ "${SD_TASK_STATE[$id]}" == running && "${SD_TASK_RESOURCE[$id]}" == "$wanted" ]] && return 0
  done
  return 1
}
sd_task_dependencies_state() {
  local id="$1" dep state
  SD_TASK_DEPS_READY=1; SD_TASK_DEPS_FAILED=0
  [[ "${SD_TASK_DEPS[$id]}" != "-" && -n "${SD_TASK_DEPS[$id]}" ]] || return 0
  IFS=',' read -r -a _sd_deps <<<"${SD_TASK_DEPS[$id]}"
  for dep in "${_sd_deps[@]}"; do
    state="${SD_TASK_STATE[$dep]}"
    case "$state" in succeeded) ;; failed|skipped) SD_TASK_DEPS_FAILED=1 ;; *) SD_TASK_DEPS_READY=0 ;; esac
  done
}
sd_task_emit_progress() {
  local id="$1" state="$2" percent=0
  (( SD_TASK_TOTAL_WEIGHT > 0 )) && percent=$((SD_TASK_COMPLETED_WEIGHT * 100 / SD_TASK_TOTAL_WEIGHT))
  printf 'event=task_%s id=%s progress=%s/%s percent=%s log=%s\n' "$state" "$id" "$SD_TASK_COMPLETED_WEIGHT" "$SD_TASK_TOTAL_WEIGHT" "$percent" "${SD_TASK_LOG[$id]}"
}
sd_task_start() {
  local id="$1" var="SD_TASK_ARGV_$1" logfile="${SD_TASK_LOG[$1]}" rcfile="${SD_TASK_RCFILE[$1]}"
  local -n argv="$var"
  (
    _sd_task_rc=0
    # Persist the actual subshell exit status. An EXIT trap that writes the
    # initially-zero variable can incorrectly mark a SIGTERM interruption
    # as successful before the command updates that variable.
    trap 'rc=$?; printf "%s\n" "$rc" >"$rcfile"' EXIT
    trap 'exit 129' HUP
    trap 'exit 130' INT
    trap 'exit 143' TERM
    if "${argv[@]}" >"$logfile" 2>&1; then _sd_task_rc=0; else _sd_task_rc=$?; fi
    exit "$_sd_task_rc"
  ) &
  SD_TASK_PID["$id"]=$!; SD_TASK_STATE["$id"]="running"
  printf 'event=task_started id=%s pid=%s resource=%s\n' "$id" "${SD_TASK_PID[$id]}" "${SD_TASK_RESOURCE[$id]}"
}
sd_task_finish_ready() {
  local id pid rc
  local -a running_pids=()
  SD_TASK_FINISHED=0

  # First collect workers that have already published their exit status.
  for id in "${SD_TASK_IDS[@]}"; do
    [[ "${SD_TASK_STATE[$id]}" == running ]] || continue
    [[ -r "${SD_TASK_RCFILE[$id]}" ]] || continue
    pid="${SD_TASK_PID[$id]}"
    wait "$pid" 2>/dev/null || true
    IFS= read -r rc <"${SD_TASK_RCFILE[$id]}" || rc=1
    if [[ "$rc" =~ ^[0-9]+$ ]] && (( rc == 0 )); then
      SD_TASK_STATE["$id"]="succeeded"
      printf 'event=task_succeeded id=%s log=%s\n' "$id" "${SD_TASK_LOG[$id]}"
    else
      [[ "$rc" =~ ^[0-9]+$ ]] || rc=1
      SD_TASK_STATE["$id"]="failed"; SD_TASK_RC["$id"]="$rc"
      printf 'event=task_failed id=%s rc=%s log=%s\n' "$id" "$rc" "${SD_TASK_LOG[$id]}" >&2
    fi
    SD_TASK_COMPLETED_WEIGHT=$((SD_TASK_COMPLETED_WEIGHT + SD_TASK_WEIGHT[$id]))
    sd_task_emit_progress "$id" "${SD_TASK_STATE[$id]}"
    SD_TASK_FINISHED=1
  done

  # If no worker reported completion, wait for any child. This also reaps
  # children killed before their EXIT trap could write the status file.
  if (( SD_TASK_FINISHED == 0 )); then
    running_pids=()
    for id in "${SD_TASK_IDS[@]}"; do
      [[ "${SD_TASK_STATE[$id]}" == running ]] && running_pids+=("${SD_TASK_PID[$id]}")
    done
    # Bash 4.3 supports wait -n without an explicit PID list. Keep the\n    # advertised minimum version compatible; reap any child, then inspect\n    # every worker PID to identify which task actually finished.\n    wait -n 2>/dev/null || true
    for id in "${SD_TASK_IDS[@]}"; do
      [[ "${SD_TASK_STATE[$id]}" == running ]] || continue
      pid="${SD_TASK_PID[$id]}"
      if ! kill -0 "$pid" 2>/dev/null; then
        rc=1
        if [[ -r "${SD_TASK_RCFILE[$id]}" ]]; then
          IFS= read -r rc <"${SD_TASK_RCFILE[$id]}" || rc=1
        fi
        [[ "$rc" =~ ^[0-9]+$ ]] || rc=1
        if (( rc == 0 )); then
          SD_TASK_STATE["$id"]="succeeded"
          printf 'event=task_succeeded id=%s log=%s\n' "$id" "${SD_TASK_LOG[$id]}"
        else
          SD_TASK_STATE["$id"]="failed"; SD_TASK_RC["$id"]="$rc"
          printf 'event=task_failed id=%s rc=%s log=%s\n' "$id" "$rc" "${SD_TASK_LOG[$id]}" >&2
        fi
        wait "$pid" 2>/dev/null || true
        SD_TASK_COMPLETED_WEIGHT=$((SD_TASK_COMPLETED_WEIGHT + SD_TASK_WEIGHT[$id]))
        sd_task_emit_progress "$id" "${SD_TASK_STATE[$id]}"
        SD_TASK_FINISHED=1
      fi
    done
  fi
}

sd_task_run_all() {
  local id active pending changed failed=0
  sd_task_validate || return
  while :; do
    active=0
    for id in "${SD_TASK_IDS[@]}"; do [[ "${SD_TASK_STATE[$id]}" == running ]] && active=$((active + 1)); done
    changed=0
    for id in "${SD_TASK_IDS[@]}"; do
      [[ "${SD_TASK_STATE[$id]}" == pending ]] || continue
      sd_task_dependencies_state "$id"
      if (( SD_TASK_DEPS_FAILED )); then
        SD_TASK_STATE["$id"]="skipped"; SD_TASK_COMPLETED_WEIGHT=$((SD_TASK_COMPLETED_WEIGHT + SD_TASK_WEIGHT[$id]))
        printf 'event=task_skipped id=%s reason=dependency_failed\n' "$id" >&2; sd_task_emit_progress "$id" skipped; changed=1; continue
      fi
      (( SD_TASK_DEPS_READY && active < SD_TASK_MAX_JOBS )) || continue
      sd_task_resource_busy "${SD_TASK_RESOURCE[$id]}" && continue
      sd_task_start "$id"; active=$((active + 1)); changed=1
    done
    pending=0; active=0
    for id in "${SD_TASK_IDS[@]}"; do
      [[ "${SD_TASK_STATE[$id]}" == pending ]] && pending=$((pending + 1))
      [[ "${SD_TASK_STATE[$id]}" == running ]] && active=$((active + 1))
    done
    (( pending == 0 && active == 0 )) && break
    if (( active == 0 && pending > 0 && changed == 0 )); then
      for id in "${SD_TASK_IDS[@]}"; do
        [[ "${SD_TASK_STATE[$id]}" == pending ]] || continue
        SD_TASK_STATE["$id"]="skipped"; SD_TASK_COMPLETED_WEIGHT=$((SD_TASK_COMPLETED_WEIGHT + SD_TASK_WEIGHT[$id]))
        printf 'event=task_skipped id=%s reason=dependency_cycle_or_unsatisfied_resource\n' "$id" >&2; sd_task_emit_progress "$id" skipped
      done
      failed=1; break
    fi
    if (( active > 0 )); then sd_task_finish_ready; (( SD_TASK_FINISHED )) || sleep 0.05; fi
  done
  for id in "${SD_TASK_IDS[@]}"; do [[ "${SD_TASK_STATE[$id]}" == failed || "${SD_TASK_STATE[$id]}" == skipped ]] && failed=1; done
  printf 'event=run_finished result=%s progress=%s/%s\n' "$([[ "$failed" == 0 ]] && printf success || printf failed)" "$SD_TASK_COMPLETED_WEIGHT" "$SD_TASK_TOTAL_WEIGHT"
  (( failed == 0 ))
}
sd_task_print_summary() {
  local id
  for id in "${SD_TASK_IDS[@]}"; do printf '%-24s %-10s %s\n' "$id" "${SD_TASK_STATE[$id]}" "${SD_TASK_LOG[$id]}"; done
}
