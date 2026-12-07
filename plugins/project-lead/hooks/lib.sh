#!/usr/bin/env bash
# Shared helpers for the project-lead hooks. Sourced, not executed.

# GNU first: on Linux `stat -f` succeeds with filesystem info, not an mtime.
file_mtime() {
  local m
  m=$(stat -c %Y "$1" 2>/dev/null || stat -f %m "$1" 2>/dev/null) || return 1
  [[ "$m" =~ ^[0-9]+$ ]] && printf '%s' "$m"
}

# The lock is a file created with noclobber, which bash opens with O_EXCL itself, so taking it does not
# depend on how a coreutils mkdir handles a race (some don't fail atomically). A lock older than 30s
# belongs to a killed writer (SIGKILL skips the trap); a directory left by an older version is stale too.
ledger_lock() {
  local lock="$1" tries=0 mtime
  until (set -o noclobber; : >"$lock") 2>/dev/null; do
    if [ $((tries % 50)) -eq 0 ]; then
      mtime=$(file_mtime "$lock")
      [ -n "$mtime" ] && [ $(( $(date +%s) - mtime )) -gt 30 ] && { rmdir "$lock" 2>/dev/null || rm -f "$lock"; }
    fi
    tries=$((tries + 1)); [ "$tries" -gt 450 ] && { echo "could not take $lock" >&2; return 1; }
    sleep 0.1
  done
  # A variable, not the path, goes into the trap text, so no path can break or inject into it.
  LEDGER_HELD_LOCK="$lock"
  trap 'rm -f "$LEDGER_HELD_LOCK" 2>/dev/null' EXIT
  trap 'rm -f "$LEDGER_HELD_LOCK" 2>/dev/null; exit 130' INT
  trap 'rm -f "$LEDGER_HELD_LOCK" 2>/dev/null; exit 143' TERM
}

ledger_unlock() { rm -f "$1" 2>/dev/null; trap - EXIT INT TERM; }
