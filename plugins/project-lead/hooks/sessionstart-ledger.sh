#!/usr/bin/env bash
# SessionStart (compact): for a bound lead, re-inject the ledger.

set -uo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$here/lib.sh"
. "$here/ledger.sh"

input=$(cat)
session_id=$(jq -r '.session_id // empty' <<<"$input" 2>/dev/null) || exit 0
[ "$(jq -r '.source // "compact"' <<<"$input" 2>/dev/null)" = compact ] || exit 0
slug=$(ledger_slug_for_session "$session_id") || exit 0
# Only a lead is steered and told it leads; any other role in leads is not one.
ledger_is_lead "$(ledger_root)/$slug" "$session_id" || exit 0

context=$(ledger_context "$slug") || exit 0
[ -n "$context" ] || exit 0
jq -n --arg body "$context" '{hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $body}}'
exit 0
