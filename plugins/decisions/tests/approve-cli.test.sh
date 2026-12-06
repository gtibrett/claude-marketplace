#!/usr/bin/env bash
# The CLI approval hook: only the plugin's own CLI by its installed path, with no shell syntax, is approved.
# Run: bash plugins/decisions/tests/approve-cli.test.sh

set -uo pipefail

hook="$(cd "$(dirname "${BASH_SOURCE[0]}")/../hooks" && pwd)/pretooluse-approve-cli.sh"
fails=0
pass() { echo "ok   $*"; }
fail() { echo "FAIL $*"; fails=$((fails + 1)); }
export CLAUDE_PLUGIN_ROOT="/plugins/cache/m/p/abc123"
cli="$CLAUDE_PLUGIN_ROOT/bin/decisions.sh"

# Prints "allow" or "prompt" for one Bash command.
decide() {
  local out
  out=$(jq -n --arg c "$1" '{tool_name: "Bash", tool_input: {command: $c}}' | bash "$hook")
  [ "$(jq -r '.hookSpecificOutput.permissionDecision // empty' <<<"$out" 2>/dev/null)" = allow ] && echo allow || echo prompt
}
expect() { local got; got=$(decide "$2"); [ "$got" = "$1" ] && pass "$1: $2" || fail "$2: want $1, got $got"; }

expect allow "bash \"$cli\""
expect allow "bash \"$cli\" list demo"
expect allow "bash \"$cli\" record demo --by Robin \"Ship weekly.\" 'Smaller batches, fewer surprises.'"
expect prompt "bash -c 'touch /tmp/x' decisions.sh"
expect prompt "bash -c 'touch /tmp/x' \"$cli\""
expect prompt "bash \"/elsewhere/bin/decisions.sh\" list"
expect prompt "bash \"$cli\" list; touch /tmp/x"
expect prompt "bash \"$cli\" list && touch /tmp/x"
expect prompt "bash \"$cli\" list | sh"
expect prompt "bash \"$cli\" list \"\$(touch /tmp/x)\""
expect prompt "bash \"$cli\" list \`touch /tmp/x\`"
expect prompt "bash \"$cli\" list >/tmp/x"
expect prompt "bash \"$cli\" list <<<x"
expect prompt "bash \"$cli\" list"$'\n'"touch /tmp/x"
expect prompt "bash \"$cli\" list \\"
expect prompt "env X=1 bash \"$cli\" list"
[ "$(CLAUDE_PLUGIN_ROOT= decide "bash \"/bin/decisions.sh\" list")" = prompt ] && pass "no plugin root: prompt" || fail "no plugin root approved"

[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
