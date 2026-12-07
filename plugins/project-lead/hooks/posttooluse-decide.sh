#!/usr/bin/env bash
# PostToolUse (Bash): after a lead records any decision and publishTarget is not
# disk (for example notion), tell the lead to dispatch the Haiku ledger-publisher so the push
# needs no lead turn.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/ledger.sh"

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
cmd=$(jq -r '.tool_input.command // empty' <<<"$input" 2>/dev/null)
# Most Bash calls are not a decide; leave before any parsing.
[[ "$cmd" == *ledger.sh*decide* ]] || exit 0

# Split like the shell (quotes and backslashes), so flags-first calls and quoted text are read
# the way the CLI reads them. Pure bash: hooks stay dependency-free beyond jq.
words=() word="" have=0 q=""
for ((i = 0; i < ${#cmd}; i++)); do
  ch="${cmd:i:1}"
  if [ "$q" = "'" ]; then
    [ "$ch" = "'" ] && q="" || word+="$ch"
  elif [ "$ch" = "\\" ] && [ "$q" != "'" ]; then
    i=$((i + 1)); [ "${cmd:i:1}" = $'\n' ] || { word+="${cmd:i:1}"; have=1; }
  elif [ "$q" = '"' ]; then
    [ "$ch" = '"' ] && q="" || word+="$ch"
  else
    case "$ch" in
      "'" | '"') q="$ch"; have=1 ;;
      ' ' | $'\t' | $'\n' | ';' | '&' | '|') [ "$have" = 0 ] || words+=("$word"); word="" have=0 ;;
      *) word+="$ch"; have=1 ;;
    esac
  fi
done
[ "$have" = 0 ] || words+=("$word")

slug="" n=${#words[@]} start=-1
for ((i = 0; i + 1 < n; i++)); do
  [[ "${words[$i]}" == *ledger.sh && "${words[$((i + 1))]}" == decide ]] && { start=$((i + 2)); break; }
done
[ "$start" -ge 0 ] || exit 0
for ((i = start; i < n; i++)); do
  case "${words[$i]}" in
    --by | --kind | --supersedes | --from | --consulted) i=$((i + 1)) ;;
    -*) ;;
    *) slug="${words[$i]}"; break ;;
  esac
done
[ -n "$slug" ] || exit 0

# A recorded decision prints only its D-number on stdout. A rejected one prints an error, which
# can itself end in a D-number ("e.g. D7"), so nothing but a bare D-number line counts.
response=$(jq -r '.tool_response | if type == "object" then (.stdout // "") elif type == "string" then . else "" end' <<<"$input" 2>/dev/null)
grep -qxE '[[:space:]]*D[0-9]+[[:space:]]*' <<<"$response" || exit 0

ledger_valid_slug "$slug" || exit 0
dir="$(ledger_root)/$slug"
ledger_is_lead "$dir" "$session_id" || exit 0
target=$(ledger_config_value publishTarget 2>/dev/null)
[ -n "$target" ] && [ "$target" != disk ] || exit 0
[ -n "$(ledger_config_value ledgerPublishParent 2>/dev/null)" ] || exit 0
# Only a ledger the user agreed to publish: a "keep it on disk" answer is itself a recorded decision.
ledger_publish_enabled "$dir" || exit 0

msg="A decision was recorded in $slug and publishTarget is $target. Now dispatch Agent with subagent_type project-lead:ledger-publisher, model haiku and prompt \"push $slug\" (it runs init first when the ledger has no page). Relay nothing unless it reports an error."
jq -n --arg m "$msg" '{hookSpecificOutput: {hookEventName: "PostToolUse", additionalContext: $m}}'
exit 0
