# SocksDeck Linux installer task orchestration

## Purpose

`lib/socksdeck-task-runner.sh` provides a bounded dependency-graph runner for
installer work that is safe to execute as independent tasks. The standalone
installer uses it for independent, read-only host preflight checks. Mutating
installation phases remain sequential until their side effects and dependency
graph have been mapped and validated.

## Task declaration

Source the library and initialize a private log directory and worker limit:

```bash
source "$SCRIPT_DIR/lib/socksdeck-task-runner.sh"
sd_task_init /var/log/socksdeck/install-operation-123 2
```

Register each task as:

```bash
sd_task_add ID WEIGHT DEPENDENCIES RESOURCE COMMAND ARG...
```

- IDs are shell-safe identifiers; dependency references are validated against the same identifier grammar.
- The scheduler caps a run at 128 tasks, 32 workers and a per-task weight of 1,000,000.
- Weight is a positive integer used for completed-work progress.
- Dependencies are comma-separated task IDs, or `-` when there are none.
- Resource is a named mutual-exclusion group, or `-` when unrestricted.
- Command and arguments are executed as an argv array; command strings are not
  evaluated and shell interpolation is not performed by the runner.

Example:

```bash
sd_task_add apt_refresh 2 - apt apt-get update
sd_task_add install_caddy 3 apt_refresh apt apt-get install -y caddy
sd_task_add install_curl 1 apt_refresh apt apt-get install -y curl
sd_task_add prepare_assets 2 - - /usr/local/libexec/socksdeck-prepare-assets
sd_task_run_all
sd_task_print_summary
```

The `apt` resource serializes tasks in that resource group within this
operation. It does not replace APT/dpkg's own system-wide locking. Do not
declare tasks parallel merely because they have different names: callers must
declare true dependencies and shared-resource constraints.

## Failure semantics

- A task starts only after all dependencies succeed.
- A failed task is recorded with its exit code and a dedicated log.
- Tasks depending on a failed or skipped task are skipped.
- Independent tasks may finish, but the overall run returns failure if any
  task fails or is skipped.
- A dependency cycle or unsatisfied graph is reported as skipped work and a
  failed operation.
- Log directory permissions are restricted to owner access (0700).
- No automatic rollback is implied. Destructive operations must supply their
  own backup and recovery strategy before they are registered.

## Integration boundary

The installer first runs `check-resources.sh` and `check-ports.sh`
concurrently because both are read-only and independent. Their original
failure semantics are preserved: insufficient host resources still stop the
install or request confirmation according to mode, and port conflicts still
follow the existing non-interactive/interactive policy.

The initial package provisioning is now a declarative chain:

- `deps_core`: base network, security and administration tools;
- `deps_build`: compiler and native build dependencies, gated by `deps_core`;
- `deps_postgresql`: database server/client, gated by `deps_build`.

All three tasks share the `apt` resource lock. This deliberately serializes
APT/dpkg mutations while providing per-phase logs, weighted progress, explicit
failure propagation and a single task summary. If a phase fails, downstream
phases are skipped; independent package mutations are not allowed to continue
against a partially prepared host.

Caddy repository setup and installation, 3proxy acquisition/build, database
configuration and migrations, API deployment, protocol-engine setup and
systemd activation remain separate sequential phases. They must not be
parallelized until their side effects, rollback boundaries and shared resource
locks have dedicated tests. No production VPS has been modified by this code
change.
