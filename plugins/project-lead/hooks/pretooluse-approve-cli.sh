#!/usr/bin/env bash
# PreToolUse (Bash): approve this plugin's own CLI, called by its installed path the way the skills write it,
# when the rest of the command holds no shell syntax that could run anything else. Skills can't name
# ${CLAUDE_PLUGIN_ROOT} in allowed-tools, and a glob such as `bash *ledger.sh*` also matched
# `bash -c '<anything>' ledger.sh`. Anything else gets the usual permission prompt, and deny rules still apply.

set -uo pipefail

input=$(cat)
root="${CLAUDE_PLUGIN_ROOT:-}"
[ -n "$root" ] || exit 0
cmd=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null) || exit 0
cli="$root/hooks/ledger.sh"
case "$cmd" in
  "bash \"$cli\"") rest="" ;;
  "bash \"$cli\" "*) rest="${cmd#"bash \"$cli\" "}" ;;
  *) exit 0 ;;
esac
# No expansion, substitution, redirection, separator, escape or line break: the rest is only words for the CLI.
case "$rest" in *[\$\`\<\>\;\&\|\(\)\\]* | *$'\n'* | *$'\r'*) exit 0 ;; esac
jq -n '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "allow", permissionDecisionReason: "the project-lead ledger CLI"}}'
