#!/usr/bin/env bash
#
# Nightly backup run built on fuelrod-backup (https://github.com/masgeek/fuelrod-backup).
#
# Copy to the repo root and point cron at it:
#   cp scripts/autobackup.sample.sh autobackup.sh && chmod +x autobackup.sh
#   0 2 * * *  /path/to/proxy/autobackup.sh >> /var/log/autobackup.log 2>&1
#
# Alternative: skip this wrapper and let the tool install one monitored cron
# entry per engine:  fuelrod-backup schedule --interactive
#
# Steps, in order. A failing step never stops the later ones; the script exits 1
# at the end if any step failed, so cron mail or a monitor sees it.
#   1. doctor        pre-flight checks (warning only)
#   2. n8n-backup    n8n volume snapshots              (skip: SKIP_N8N=1)
#   3. backup        every configured engine, in parallel; incremental, retention
#                    and WAL pruning come from the tool's configuration
#   4. push          off-site upload; files already uploaded are skipped, so
#                    nothing is sent twice                (skip: SKIP_PUSH=1)
#   5. quota         report remote usage                  (enable: RUN_QUOTA=1)
#
# This script passes no --config: fuelrod-backup finds its own configuration
# (see .backup-example for the settings).
#
# Environment overrides:
#   FUELROD_BACKUP  executable (default: fuelrod-backup, then fr-bkp)
#   SKIP_N8N=1  SKIP_PUSH=1  SKIP_DOCTOR=1  RUN_QUOTA=1

set -Euo pipefail

export PATH="$HOME/.local/bin:$PATH"

dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$dir"

log() { printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*"; }

if [[ -n "${FUELROD_BACKUP:-}" ]]; then
  fr="$FUELROD_BACKUP"
elif command -v fuelrod-backup >/dev/null 2>&1; then
  fr="fuelrod-backup"
elif command -v fr-bkp >/dev/null 2>&1; then
  fr="fr-bkp"
else
  log "ERROR: fuelrod-backup is not installed (pipx install fuelrod-backup)" >&2
  exit 2
fi

# One run at a time. The tool also locks per engine, but a slow push from the
# previous night must not overlap the next backup.
if command -v flock >/dev/null 2>&1; then
  exec 9>"$dir/.autobackup.lock"
  if ! flock -n 9; then
    log "Another autobackup run is still in progress; exiting."
    exit 0
  fi
fi

failed=()
ran=0

# step <label> <fatal|warn> <args...>   runs: $fr <args...>
step() {
  local label="$1" severity="$2"
  shift 2
  log "▶ $label"
  ran=$((ran + 1))
  local started=$SECONDS
  if "$fr" "$@"; then
    log "✔ $label ($((SECONDS - started))s)"
  else
    local code=$?
    log "✖ $label failed with exit code $code ($((SECONDS - started))s)" >&2
    if [[ "$severity" == "fatal" ]]; then
      failed+=("$label")
    fi
  fi
}

if [[ "${SKIP_DOCTOR:-0}" != "1" ]]; then
  # Connection checks stay on: an expired rclone token or a stopped database
  # container shows up here before the backup even starts.
  step "doctor" warn doctor
fi

if [[ "${SKIP_N8N:-0}" != "1" ]]; then
  step "n8n volume backup" fatal n8n-backup --no-interactive
fi

step "database backup (all engines)" fatal backup --all-engines --no-interactive

if [[ "${SKIP_PUSH:-0}" != "1" ]]; then
  step "off-site push" fatal push --no-interactive
  if [[ "${RUN_QUOTA:-0}" == "1" ]]; then
    step "remote quota" warn quota
  fi
fi

if ((${#failed[@]} > 0)); then
  log "FAILED steps: ${failed[*]}" >&2
  exit 1
fi

log "All $ran steps finished."
