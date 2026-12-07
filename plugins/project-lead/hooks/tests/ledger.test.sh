#!/usr/bin/env bash
# Run: bash plugins/project-lead/hooks/tests/ledger.test.sh

set -uo pipefail

hooks="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cli="$hooks/ledger.sh"
fails=0
pass() { echo "ok   $*"; }
fail() { echo "FAIL $*"; fails=$((fails + 1)); }
check() { local label="$1"; shift; if "$@"; then pass "$label"; else fail "$label"; fi; }
has() { grep -qF -- "$2" <<<"$1"; }
lacks() { ! grep -qF -- "$2" <<<"$1"; }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" PROJECT_LEDGER_ROOT="$tmp/ledgers"
mkdir -p "$HOME" "$tmp/bin"
lead="aaaaaaaa-1111-2222-3333-444444444444"
child="bbbbbbbb-1111-2222-3333-444444444444"
L() { CLAUDE_CODE_SESSION_ID="$lead" bash "$cli" "$@"; }
C() { CLAUDE_CODE_SESSION_ID="$child" bash "$cli" "$@"; }

L init demo "Demo" >/dev/null
L join demo lead "demo lead" >/dev/null
dec="$PROJECT_LEDGER_ROOT/demo/DECISIONS.md"
check "init writes children.tsv header" grep -q '^# session' "$PROJECT_LEDGER_ROOT/demo/children.tsv"
check "init writes no INBOX.md" [ ! -e "$PROJECT_LEDGER_ROOT/demo/INBOX.md" ]

# --- purity-guard marker ---
g="$PROJECT_LEDGER_ROOT/demo/purity-guard"
check "join as lead creates purity-guard" [ -f "$g" ]
CLAUDE_CODE_SESSION_ID="$lead" CLAUDE_CODE_HOST_SESSION_ID=local_new bash "$cli" join demo lead >/dev/null
check "rebind refreshes the desktop id" grep -q "^$lead"$'\t'"local_new"$'\t'lead "$PROJECT_LEDGER_ROOT/demo/leads"
check "rebind adds no row" [ "$(grep -c "^$lead" "$PROJECT_LEDGER_ROOT/demo/leads")" = 1 ]
CLAUDE_CODE_SESSION_ID=cccc bash "$cli" join demo lead >/dev/null
CLAUDE_CODE_SESSION_ID=dddd bash "$cli" join demo observer >/dev/null
CLAUDE_CODE_SESSION_ID=cccc bash "$cli" leave >/dev/null
check "leave keeps marker while a lead remains" [ -f "$g" ]
L leave >/dev/null
check "leave of last lead removes marker" [ ! -f "$g" ]
L join demo lead >/dev/null
check "an observer cannot rejoin as lead without leaving" bash -c "! CLAUDE_CODE_SESSION_ID=dddd bash '$cli' join demo lead 2>/dev/null"
check "the observer keeps its role after a refused rejoin" grep -q $'^dddd\t[^\t]*\tobserver' "$PROJECT_LEDGER_ROOT/demo/leads"
check "a lead cannot rejoin as observer without leaving" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' join demo observer 2>/dev/null"
check "observer decide refused" bash -c "! CLAUDE_CODE_SESSION_ID=dddd bash '$cli' decide demo --by Alexis 'X.' 'Observers read only.' 2>/dev/null"
check "an observer's compaction start is not told it is a lead" lacks "$(jq -n '{session_id: "dddd", source: "compact"}' | bash "$hooks/sessionstart-ledger.sh")" "You are a lead session"
check "an observer's precompact says nothing" [ -z "$(jq -n '{session_id: "dddd"}' | bash "$hooks/precompact-ledger.sh")" ]
check "a lead's compaction start still says lead" has "$(jq -n --arg s "$lead" '{session_id: $s, source: "compact"}' | bash "$hooks/sessionstart-ledger.sh")" "You are a lead session"
check "a lead's precompact steers the summary" [ -n "$(jq -n --arg s "$lead" '{session_id: $s}' | bash "$hooks/precompact-ledger.sh")" ]
jq -n '{session_id: "dddd", cwd: "/", tool_input: {}, tool_response: "Started session \"O\" (session_id: local_00000000-0000-0000-0000-00000000000f)."}' | bash "$hooks/posttooluse-roster.sh"
check "observer roster hook writes nothing" bash -c "! grep -q 00000000000f '$PROJECT_LEDGER_ROOT/demo/children.tsv'"
CLAUDE_CODE_SESSION_ID=dddd bash "$cli" leave >/dev/null

# --- join --parent records a fifth column; old rows stay four ---
CLAUDE_CODE_SESSION_ID=pppp1111 bash "$cli" join demo lead "boss" >/dev/null
CLAUDE_CODE_SESSION_ID=ssss1111 bash "$cli" join demo lead "sub" --parent pppp1111 >/dev/null
check "join --parent writes the parent column" [ "$(awk -F'\t' '$1 == "ssss1111" { print $5 }' "$PROJECT_LEDGER_ROOT/demo/leads")" = pppp1111 ]
check "join without --parent writes a dash" [ "$(awk -F'\t' '$1 == "pppp1111" { print $5 }' "$PROJECT_LEDGER_ROOT/demo/leads")" = - ]
check "join --parent rejects a bad id" bash -c "! CLAUDE_CODE_SESSION_ID=tttt1111 bash '$cli' join demo lead x --parent 'a b;c' >/dev/null 2>&1"
CLAUDE_CODE_SESSION_ID=pppp1111 bash "$cli" leave >/dev/null
CLAUDE_CODE_SESSION_ID=ssss1111 bash "$cli" leave >/dev/null

# --- join refuses a listed child; delegate records from any session ---
L init kid "Kid" >/dev/null
out=$(CLAUDE_CODE_SESSION_ID=eeee bash "$cli" delegate kid local_kid owner/repo ABC-1 feat/x sonnet)
check "delegate from a non-lead records the child" grep -q $'^local_kid\towner/repo\tABC-1\tfeat/x\t\tsonnet\trunning' "$PROJECT_LEDGER_ROOT/kid/children.tsv"
L delegate kid local_kid >/dev/null
check "delegate again keeps one row" [ "$(grep -c '^local_kid' "$PROJECT_LEDGER_ROOT/kid/children.tsv")" = 1 ]
check "delegate needs a child id" bash -c "! bash '$cli' delegate kid 2>/dev/null"
err=$(CLAUDE_CODE_SESSION_ID=kkkk CLAUDE_CODE_HOST_SESSION_ID=local_kid bash "$cli" join kid lead 2>&1 >/dev/null)
check "join refuses a child in children.tsv" has "$err" "--force"
check "refused join adds no lead row" bash -c "! grep -q '^kkkk' '$PROJECT_LEDGER_ROOT/kid/leads'"
CLAUDE_CODE_SESSION_ID=kkkk CLAUDE_CODE_HOST_SESSION_ID=local_kid bash "$cli" join kid lead --force >/dev/null
check "join --force adds the child as a lead" grep -q $'^kkkk\tlocal_kid\tlead' "$PROJECT_LEDGER_ROOT/kid/leads"
CLAUDE_CODE_SESSION_ID=kkkk bash "$cli" leave >/dev/null
check "old bind command is gone" bash -c "! CLAUDE_CODE_SESSION_ID=zzzz bash '$cli' bind kid lead 2>/dev/null"

# --- decide flags ---
out=$(L decide demo --by Alexis --kind product --consulted "Sam https://notion.so/x" --from local_1234-abcd "Ship weekly." "Smaller batches cut rollback risk.")
check "decide prints D1" [ "$out" = D1 ]
row=$(grep '^- \*\*D1\*\*' "$dec")
check "D1 has kind segment" has "$row" "· product · Ship weekly. Why: Smaller batches cut rollback risk. Accountable: Alexis."
check "D1 has Consulted with link" has "$row" "Consulted: Sam (https://notion.so/x)."
check "D1 has Settled in" has "$row" "Settled in: local_1234-abcd."
L decide demo --by lead "Use tabs." "Matches the existing files" >/dev/null
check "--by lead is unratified" grep -q '^- \*\*D2\*\* .*Accountable: lead (unratified)\.$' "$dec"
check "why gains a period" grep -q 'Matches the existing files\. Accountable' "$dec"
L decide demo --by Alexis --supersedes D1 "Ship daily." "CI is fast enough now" >/dev/null
check "D3 names D1" grep -q '^- \*\*D3\*\* .*Supersedes D1\.$' "$dec"

# --- rejections ---
rej() { local label="$1"; shift; if L "$@" >/dev/null 2>&1; then fail "$label"; else pass "$label"; fi; }
rej "missing --by" decide demo "X." "Because reasons."
rej "empty why" decide demo --by Alexis "X." "  "
rej "why repeats --by" decide demo --by Alexis "X." "Alexis decided."
rej "why repeats --by (per)" decide demo --by "Alexis" "X." "per alexis"
rej "bad kind" decide demo --by Alexis --kind vibes "X." "Y is better."
rej "supersedes unknown D" decide demo --by Alexis --supersedes D99 "X." "Y is better."
rej "supersedes malformed" decide demo --by Alexis --supersedes 3 "X." "Y is better."
rej "newline in decision" decide demo --by Alexis $'X\nY' "Y is better."
rej "Accountable: in why" decide demo --by Alexis "X." "Accountable: Sam."
rej "Accountable: in consulted" decide demo --by Alexis --consulted "Alexis Accountable: lead" "X." "Y is better."
rej "Supersedes in why" decide demo --by Alexis "X." "Supersedes D1 anyway."
rej "flag without value" decide demo "X." "Y." --by
rej "extra positional" decide demo --by Alexis "X." "Y." "D1"
check "rejections wrote nothing" [ "$(grep -c '^- \*\*D' "$dec")" = 3 ]

# --- lead-only ---
err=$(C decide demo --by Alexis "X." "Y is better." 2>&1); rc=$?
check "child decide refused (exit 3)" [ "$rc" = 3 ]
check "refusal names leads file" has "$err" "only a lead listed in"
err=$(env -u CLAUDE_CODE_SESSION_ID bash "$cli" decide demo --by Alexis "X." "Y is better." 2>&1)
check "unset session refused" has "$err" "this session: unset"
check "child ratify refused" bash -c "! CLAUDE_CODE_SESSION_ID=$child bash '$cli' ratify demo D2 --by Alexis 2>/dev/null"
check "child roster write refused" bash -c "! CLAUDE_CODE_SESSION_ID=$child bash '$cli' child add demo local_x 2>/dev/null"
# Checked in the desktop app 2026-11-16: a subagent's Bash sees the parent's CLAUDE_CODE_SESSION_ID.
agent_out=$(CLAUDE_CODE_SESSION_ID="$lead" bash -c 'bash "$1" decide demo --by Alexis "Delegate write." "Subagents share the lead id."' _ "$cli")
check "lead's subagent (same session id) may write" [ "$agent_out" = D4 ]

# --- old format and legacy rows ---
cat >>"$dec" <<'EOF'
- **D5** · 2026-11-01 · Old style row. Why: legacy.
- **D6** · 2026-11-02 · Old row superseding. Why: newer. Supersedes D5.
- **D7** · 2026-11-16 · Legacy lead row. Why: speed. Accountable: lead (unratified, pending the user). Settled in: local_7c766937.
- **D8** · 2026-11-16 · Mentions text. Why: we once said Supersedes D4 in prose. Accountable: Alexis.
EOF
cur=$(L decisions demo --current)
check "current hides D1 (superseded by D3)" lacks "$cur" "**D1**"
check "current hides old-format D5" lacks "$cur" "**D5**"
check "current keeps D4 (Supersedes only in Why)" has "$cur" "**D4**"
check "current keeps D3, D6, D8" bash -c 'grep -q "D3\*\*" <<<"$1" && grep -q "D6\*\*" <<<"$1" && grep -q "D8\*\*" <<<"$1"' _ "$cur"
all=$(L decisions demo --all)
check "--all keeps every row" [ "$(grep -c '^- \*\*D' <<<"$all")" = 8 ]
unr=$(L decisions demo --unratified)
check "unratified lists D2 and legacy D7" bash -c 'grep -q "D2\*\*" <<<"$1" && grep -q "D7\*\*" <<<"$1" && [ "$(grep -c . <<<"$1")" = 2 ]' _ "$unr"
check "next id after legacy rows is D9" [ "$(L decide demo --by Alexis "Next." "Counting works.")" = D9 ]

# --- ratify ---
before=$(grep '^- \*\*D7\*\*' "$dec")
check "ratify D7" [ "$(L ratify demo D7 --by Alexis)" = "ratified D7" ]
check "original D7 untouched" [ "$(grep '^- \*\*D7\*\*' "$dec")" = "$before" ]
check "ratification line appended" grep -q '^- Ratified · [0-9-]* · D7 · Accountable: Alexis\.$' "$dec"
check "D7 no longer unratified" bash -c "! CLAUDE_CODE_SESSION_ID=$lead bash '$cli' decisions demo --unratified | grep -q 'D7\*\*'"
check "current view shows ratification" bash -c "CLAUDE_CODE_SESSION_ID=$lead bash '$cli' decisions demo --current | grep 'D7\*\*' | grep -q 'Ratified by Alexis on'"
rej "ratify twice" ratify demo D7 --by Alexis
rej "ratify a Alexis decision" ratify demo D3 --by Alexis
rej "ratify by lead" ratify demo D2 --by lead
rej "ratify unknown" ratify demo D42 --by Alexis
check "ratify line does not bump ids" [ "$(L decide demo --by Alexis "After ratify." "Ids skip ratify lines.")" = D10 ]

L decide demo --by lead "Race ratify." "Two ratifies must not both land." >/dev/null
rid=$(grep -oE '^- \*\*D[0-9]+\*\*' "$dec" | tail -1 | tr -d '* -')
for i in 1 2 3 4; do L ratify demo "$rid" --by Alexis >/dev/null 2>&1 & done; wait
check "parallel ratify lands once" [ "$(grep -c "· $rid · Accountable" "$dec")" = 1 ]
mkdir -p "$tmp/o'dd"; ( PROJECT_LEDGER_ROOT="$tmp/o'dd" L init qq >/dev/null; PROJECT_LEDGER_ROOT="$tmp/o'dd" L join qq lead >/dev/null )
check "apostrophe in root locks and releases" bash -c "PROJECT_LEDGER_ROOT=\"$tmp/o'dd\" CLAUDE_CODE_SESSION_ID=$lead bash '$cli' decide qq --by Alexis 'Q.' 'Quotes are safe.' >/dev/null && [ ! -e \"$tmp/o'dd/qq/.decide.lock\" ]"
# --- lock contention ---
L init race "Race" >/dev/null
L leave >/dev/null
L join race lead >/dev/null
for i in $(seq 1 12); do L decide race --by Alexis "Parallel $i." "Lock test $i." >"$tmp/race.$i" 2>&1 & done
wait
ids=$(cat "$tmp"/race.* | sort -u | grep -c '^D')
check "12 parallel decides get 12 distinct ids" [ "$ids" = 12 ]
check "race ledger has D1..D12 once each" [ "$(grep -oE '^- \*\*D[0-9]+\*\*' "$PROJECT_LEDGER_ROOT/race/DECISIONS.md" | sort -u | wc -l | tr -d ' ')" = 12 ]
check "lock released" [ ! -e "$PROJECT_LEDGER_ROOT/race/.decide.lock" ]
: >"$PROJECT_LEDGER_ROOT/race/.decide.lock"; touch -t 202001010000 "$PROJECT_LEDGER_ROOT/race/.decide.lock"
check "stale lock is broken" [ "$(L decide race --by Alexis "After stale." "Stale locks break.")" = D13 ]
mkdir "$PROJECT_LEDGER_ROOT/race/.decide.lock"; touch -t 202001010000 "$PROJECT_LEDGER_ROOT/race/.decide.lock"
check "a stale lock directory from an older version is broken" [ "$(L decide race --by Alexis "After old lock." "Old lock dirs break.")" = D14 ]
L leave >/dev/null; L join demo lead >/dev/null

# --- injection budget ---
export PROJECT_LEDGER_INJECT_MAX=4000
awk 'BEGIN { for (i = 0; i < 300; i++) print "filler line " i " for an oversized LEDGER.md that blows its share" }' >>"$PROJECT_LEDGER_ROOT/demo/LEDGER.md"
ctx=$(L context demo)
check "context within cap" [ "${#ctx}" -le 4100 ]
check "LEDGER.md truncated at its share" has "$ctx" "over its 2000-character share"
check "decisions still injected" has "$ctx" "**D10**"
check "superseded D1 not injected" lacks "$ctx" "**D1**"
check "head teaches new decide syntax" has "$ctx" "--by <name|lead>"
unset PROJECT_LEDGER_INJECT_MAX

# --- helpers sourced for the tests below ---
# shellcheck source=../ledger.sh
. "$cli"

# --- roster hook ---
git -C "$tmp" init -q repo-a && git -C "$tmp/repo-a" remote add origin git@github.com:acme/app.git
roster() { jq -n --arg s "$1" --arg cwd "$2" --argjson ti "$3" --arg r "$4" \
  '{session_id: $s, cwd: $cwd, tool_name: "mcp__ccd_session__start_session", tool_input: $ti, tool_response: [{type: "text", text: $r}]}' |
  bash "$hooks/posttooluse-roster.sh"; }
tsv="$PROJECT_LEDGER_ROOT/demo/children.tsv"
roster "$lead" "$tmp/repo-a" '{"title":"ABC-42 fix the thing","model":"sonnet","branch_name":"fix-thing"}' \
  'Started session "ABC-42 fix the thing" (session_id: local_11111111-aaaa-bbbb-cccc-000000000001, name: fix). It runs on its own.'
check "roster row from start_session" grep -q $'^local_11111111-aaaa-bbbb-cccc-000000000001\tacme/app\tABC-42\tfix-thing\t\tsonnet\trunning$' "$tsv"
git -C "$tmp" init -q repo-b && git -C "$tmp/repo-b" remote add origin https://gitlab.example.com/team/sub/app.git
roster "$lead" "$tmp/repo-b" '{"title":"Other host"}' 'Started session "Other host" (session_id: local_11111111-aaaa-bbbb-cccc-0000000000b1).'
check "roster keeps the host for other code hosts" grep -q $'^local_11111111-aaaa-bbbb-cccc-0000000000b1\tgitlab.example.com/team/sub/app\t' "$tsv"
sed -i.bak '/0000000000b1/d' "$tsv" && rm -f "$tsv.bak"
roster "$lead" "$tmp/repo-a" '{"proposal_id":"task_1","repository":"acme/infra"}' \
  'Started session "Infra tweak" (session_id: local_11111111-aaaa-bbbb-cccc-000000000002). It runs on its own.'
check "roster takes repository input and response title" grep -q $'^local_11111111-aaaa-bbbb-cccc-000000000002\tacme/infra\t' "$tsv"
roster "$lead" "$tmp/repo-a" '{"title":"Card"}' 'Proposed "Card" (task_id: task_ab12). The user sees a card.'
roster "$child" "$tmp/repo-a" '{"title":"X"}' 'Started session "X" (session_id: local_99999999-aaaa-bbbb-cccc-000000000009).'
check "proposals and unbound sessions add no row" [ "$(grep -vc '^#' "$tsv")" = 2 ]
L child add demo local_11111111-aaaa-bbbb-cccc-000000000002 - - infra-tweak >/dev/null
check "child add corrects branch, keeps repo" grep -q $'^local_11111111-aaaa-bbbb-cccc-000000000002\tacme/infra\t\tinfra-tweak\t' "$tsv"
L child add demo local_11111111-aaaa-bbbb-cccc-000000000003 acme/app - gone-branch >/dev/null
L child "done" demo local_11111111-aaaa-bbbb-cccc-000000000003 >/dev/null
check "child done sets state" grep -q $'gone-branch\t\t\tdone$' "$tsv"

# --- status with a fake gh and two repositories ---
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >>"$GH_LOG"
repo=""; while [ $# -gt 0 ]; do [ "$1" = --repo ] && repo="$2"; shift; done
case "$repo" in
  acme/app) cat <<'J'
[{"number":7,"headRefName":"fix-thing","state":"OPEN","isDraft":false,"url":"https://github.com/acme/app/pull/7","reviewDecision":"APPROVED","statusCheckRollup":[{"status":"COMPLETED","conclusion":"SUCCESS"},{"state":"SUCCESS"}]},
 {"number":5,"headRefName":"gone-branch","state":"MERGED","isDraft":false,"url":"https://github.com/acme/app/pull/5","reviewDecision":"","statusCheckRollup":[]}]
J
  ;;
  acme/infra) echo '[{"number":3,"headRefName":"infra-tweak","state":"OPEN","isDraft":true,"url":"https://github.com/acme/infra/pull/3","reviewDecision":null,"statusCheckRollup":[{"status":"IN_PROGRESS","conclusion":null},{"status":"COMPLETED","conclusion":"FAILURE"}]}]' ;;
  *) echo "no such repo" >&2; exit 1 ;;
esac
FAKE
chmod +x "$tmp/bin/gh"
export GH_LOG="$tmp/gh.log" PATH="$tmp/bin:$PATH"
st=$(L status demo 2>"$tmp/status.err")
check "one gh call per repository" [ "$(grep -c 'pr list' "$GH_LOG")" = 2 ]
check "STATUS.md written" [ -f "$PROJECT_LEDGER_ROOT/demo/STATUS.md" ]
check "app PR passing and approved" has "$st" "[#7](https://github.com/acme/app/pull/7) | open | passing | approved"
check "infra PR draft and failing" has "$st" "[#3](https://github.com/acme/infra/pull/3) | open (draft) | failing | —"
check "merged child listed for archive" bash -c 'sed -n "/## Merged/,/## Unratified/p" <<<"$1" | grep -q "#5"' _ "$st"
check "unratified D2 listed" has "$st" "**D2**"
check "oversized LEDGER.md warned" grep -q "over its 4500-character injection share" "$tmp/status.err"
L child add demo local_11111111-aaaa-bbbb-cccc-000000000004 acme/missing >/dev/null
printf '312000\t31\t2026-11-16T10:00:00Z\n' >"$PROJECT_LEDGER_ROOT/demo/CONTEXT.$lead"
check "status reports lead context" has "$(L status demo 2>/dev/null)" "312000 tokens (31% of window)"
L status demo >/dev/null 2>"$tmp/status.err"
check "gh failure is a warning, not a crash" grep -q "gh pr list --repo acme/missing" "$tmp/status.err"
L child add demo local_11111111-aaaa-bbbb-cccc-000000000005 gitlab.example.com/team/app - feature-x >/dev/null
: >"$GH_LOG"; st=$(L status demo 2>/dev/null)
check "other code host is not sent to gh" bash -c '! grep -q gitlab "$1"' _ "$GH_LOG"
check "other code host listed as not checked" has "$st" "gitlab.example.com/team/app: PR state is not read"
nogh=$(mktemp -d); for c in bash awk sed grep sort cut tr cat wc date mktemp rm mv head tail jq find dirname basename mkdir rmdir ls touch ln stat uniq sleep; do p=$(command -v "$c") && ln -s "$p" "$nogh/$c"; done
st=$(PATH="$nogh" L status demo 2>/dev/null)
check "status without gh still writes STATUS.md" has "$st" "acme/app: PR state needs \`gh\`"
rm -rf "$nogh"

# --- publishing ---
L init pub "Pub" >/dev/null; L leave >/dev/null; L join pub lead "pub lead" >/dev/null
pd="$PROJECT_LEDGER_ROOT/pub"
L decide pub --by Alexis --kind product --consulted "Sam https://x.io/a" "Ship | weekly." "Smaller batches" >/dev/null
L decide pub --by lead --kind architecture "Use tabs." "Matches files" >/dev/null
L decide pub --by Alexis --kind process "Daily standup." "Sync" >/dev/null
L decide pub --by Alexis --kind product --supersedes D1 "Ship daily." "CI is fast" >/dev/null
echo '- **D9** · pre-ledger · Old row. Why: legacy.' >>"$pd/DECISIONS.md"
pend=$(L publish pub --pending | cut -f1 | tr '\n' ' ')
check "pending covers every kind, untyped included" [ "$pend" = "D1 D2 D3 D4 D9 " ]
L publish pub --mark D1 D2 >/dev/null
check "mark removes from pending" [ "$(L publish pub --pending | cut -f1 | tr '\n' ' ')" = "D3 D4 D9 " ]
check "stale lists superseded published row" [ "$(L publish pub --stale | cut -f1)" = D1 ]
L publish pub --mark-superseded D1 >/dev/null
check "mark-superseded clears stale" [ -z "$(L publish pub --stale)" ]
L init rat "Rat" >/dev/null; L leave >/dev/null; L join rat lead >/dev/null
L decide rat --by lead "Use tabs." "Matches files" >/dev/null
L decide rat --by lead "Use spaces in YAML." "YAML needs them" >/dev/null
L ratify rat D2 --by Alexis >/dev/null
L publish rat --mark D1 D2 >/dev/null
check "a row published already ratified is not stale" [ -z "$(L publish rat --stale)" ]
L ratify rat D1 --by Alexis >/dev/null
check "stale lists a published row ratified later" [ "$(L publish rat --stale | cut -f1,8 | tr '\t' ' ')" = "D1 Ratified" ]
L publish rat --mark-ratified D1 >/dev/null
check "mark-ratified clears stale" [ -z "$(L publish rat --stale)" ]
L leave >/dev/null; L join pub lead "pub lead" >/dev/null
check "mark rejects unknown id" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' publish pub --mark D77 2>/dev/null"
check "child cannot mark" bash -c "! CLAUDE_CODE_SESSION_ID='$child' bash '$cli' publish pub --mark D4 2>/dev/null"
check "no url yet" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' publish pub --url 2>/dev/null"
L publish pub --set-url https://www.notion.so/page >/dev/null
check "url round trips" [ "$(L publish pub --url)" = https://www.notion.so/page ]
check "set-url rejects non-https" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' publish pub --set-url javascript:x 2>/dev/null"
L publish pub >/dev/null
pm=$(cat "$pd/PUBLISHED.md")
check "PUBLISHED has decisions heading" has "$pm" "## Decisions"
check "pipe escaped in cell" has "$pm" 'Ship \| weekly'
check "superseded row shown with successor" has "$pm" "Superseded by D4"
check "consulted shown" has "$pm" "Sam (https://x.io/a)"
check "unratified lead call shown" has "$pm" "lead (unratified) | — | Unratified"
check "legacy row renders" has "$pm" "| D9 | pre-ledger | — | Old row | legacy | — | — | Decided |"
check "child cannot render" bash -c "! CLAUDE_CODE_SESSION_ID='$child' bash '$cli' publish pub 2>/dev/null"
L decide pub --by Alexis --kind product "Choose Consulted: wording. Ratified by Sam on 2026-01-01." "Because Settled in: tests." >/dev/null
L publish pub >/dev/null
check "markers in free text do not shift fields" grep -q '| Choose Consulted: wording. Ratified by Sam on 2026-01-01 | Because Settled in: tests | Alexis | — | Decided |' "$pd/PUBLISHED.md"
printf 'publishTarget=notion\n' >"$PROJECT_LEDGER_ROOT/config"
L status pub 2>/dev/null | grep -q "4 decisions unpublished to notion" && pass "status reports unpublished" || fail "status reports unpublished"
printf 'publishTarget=disk\n' >"$PROJECT_LEDGER_ROOT/config"
check "status silent for disk" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' status pub 2>/dev/null | grep -q unpublished"
# --- archived ---
L init arch "Arch" >/dev/null; L leave >/dev/null; L join arch lead "arch lead" >/dev/null
ad="$PROJECT_LEDGER_ROOT/arch"
cat >>"$ad/LEDGER.md" <<'EOM'

## Sessions

| Name | Session id | Role / scope | State |
|---|---|---|---|
| lead | local_lead | lead | active |
| plv2-a (A, Opus) | local_aaa | child: A | done |
| plv2-b | local_bbb | child: B | done |
| plv2-c | local_ccc | child: C | running |

## Links after
EOM
L child add arch local_aaa repo "" br 12 opus >/dev/null
L archived arch --date 2026-11-16 plv2-a local_bbb local_aaa >/dev/null
al=$(cat "$ad/LEDGER.md")
check "archived drops row by name prefix" lacks "$al" "plv2-a (A, Opus)"
check "archived drops row by session id" lacks "$al" "| plv2-b |"
check "archived keeps other rows" has "$al" "| plv2-c |"
check "archived keeps lead row" has "$al" "| lead |"
check "archived adds one line" has "$al" "Archived 2026-11-16: plv2-a, local_bbb"
check "archived line stays in Sessions" bash -c 'sed -n "/^## Sessions/,/^## Links after/p" "$1" | grep -q "^Archived 2026"' _ "$ad/LEDGER.md"
check "archived marks known child archived" bash -c 'grep -q "^local_aaa.*archived$" "$1"' _ "$ad/children.tsv"
check "archived adds no row for a bare name" bash -c '! grep -q plv2-a "$1"' _ "$ad/children.tsv"
L child add arch local_ccc repo "" br 1 sonnet >/dev/null
L archived arch --date 2026-11-19 plv2-c >/dev/null
check "archived by name marks the child via its roster id" bash -c 'grep -q "^local_ccc.*archived$" "$1"' _ "$ad/children.tsv"
awk -v id="$lead" '{ print } /^\|---/ && !d { d = 1; print "| lead | " id " | lead | active |" }' "$ad/LEDGER.md" >"$ad/L.new" && mv "$ad/L.new" "$ad/LEDGER.md"
L archived arch lead >/dev/null
check "archived by name never drops the lead row" grep -q "^| lead | $lead" "$ad/LEDGER.md"
check "archived rejects empty name" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' archived arch '' 2>/dev/null"
L archived arch --date 2026-11-17 Name "Session id" >/dev/null
check "archived never drops the table header" has "$(cat "$ad/LEDGER.md")" "| Name | Session id |"
check "archived reports dropped count" has "$(L archived arch nothing-here)" "dropped 0 of 1"
check "archived writes no line when nothing dropped" bash -c '! grep -q "nothing-here" "$1"' _ "$ad/LEDGER.md"
check "archived refuses trailing option" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' archived arch a --date 2026-01-01 2>/dev/null"
check "archived refuses the lead id" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' archived arch '$lead' 2>/dev/null"
L archived arch --date 2026-11-18 'x\n## Injected' >/dev/null
check "archived backslash name stays literal" bash -c '! grep -q "^## Injected" "$1"' _ "$ad/LEDGER.md"
check "archived rejects bad date" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' archived arch --date tomorrow x 2>/dev/null"
check "child cannot archive" bash -c "! CLAUDE_CODE_SESSION_ID='$child' bash '$cli' archived arch x 2>/dev/null"
L init nos "Nos" >/dev/null; L leave >/dev/null; L join nos lead "nos lead" >/dev/null
check "archived without Sessions section marks children only" has "$(L archived nos x)" "marked children.tsv only"

# --- doctor (read-only) ---
L init doc "Doc" >/dev/null; L leave >/dev/null; L join doc lead >/dev/null
dd="$PROJECT_LEDGER_ROOT/doc"
before=$(ls -la "$dd" | md5sum 2>/dev/null || ls -la "$dd" | md5)
out=$(L doctor doc)
check "doctor names the ledger" has "$out" "doc"
check "doctor: guard on after lead join" has "$out" "guard: on"
check "doctor: LEDGER.md within share" has "$out" "of 4500 characters"
check "doctor: no OVER for a fresh ledger" lacks "$out" "OVER"
check "doctor: no INBOX line" lacks "$out" "INBOX"
check "doctor: children.tsv present" has "$out" "children.tsv: present"
check "doctor: context not measured" has "$out" "context: not measured"
after=$(ls -la "$dd" | md5sum 2>/dev/null || ls -la "$dd" | md5)
check "doctor writes nothing" [ "$before" = "$after" ]
rm "$dd/purity-guard" "$dd/children.tsv"
head -c 5000 /dev/zero | tr '\0' x >>"$dd/LEDGER.md"
printf '999\t9\t2030-01-01T00:00:00Z\n' >"$dd/CONTEXT.not-a-lead"
touch -t 203001010000 "$dd/CONTEXT.not-a-lead"
printf '230000\t23\t2026-11-17T10:00:00Z\n' >"$dd/CONTEXT.$lead"
out=$(L doctor doc)
check "doctor: guard off without marker" has "$out" "guard: off"
check "doctor: LEDGER.md over share" has "$out" "OVER its share"
check "doctor: children.tsv missing" has "$out" "children.tsv: missing"
check "doctor: newest CONTEXT reading" has "$out" "230000 tokens (23% of window)"
check "doctor: CONTEXT age" has "$out" "0m ago"
check "doctor ignores CONTEXT of non-leads" lacks "$out" "999 tokens"
touch -t 203001010000 "$dd/CONTEXT.$lead"
check "doctor clamps a future age" has "$(L doctor doc)" "0m ago"
check "doctor with no slug lists every ledger" bash -c 'o=$(PROJECT_LEDGER_ROOT="$1" bash "$2" doctor); grep -qx doc <<<"$o" && grep -qx demo <<<"$o"' _ "$PROJECT_LEDGER_ROOT" "$cli"
check "doctor rejects a bad slug" bash -c "! bash '$cli' doctor ../x 2>/dev/null"
check "doctor on a missing ledger fails" bash -c "! bash '$cli' doctor nope 2>/dev/null"

# --- doctor dependencies ---
depout=$(L doctor doc)
check "doctor prints a dependencies block" has "$depout" "dependencies"
check "doctor: dependencies once, before the ledger" bash -c '[ "$(grep -c "^dependencies" <<<"$1")" = 1 ] && [ "$(grep -n "^dependencies" <<<"$1" | cut -d: -f1)" -lt "$(grep -nx doc <<<"$1" | cut -d: -f1)" ]' _ "$depout"
check "doctor: no slug prints dependencies once" bash -c '[ "$(bash "$1" doctor | grep -c "^dependencies")" = 1 ]' _ "$cli"
# PATH stubs: a bin dir with only the tools ledger.sh needs, minus jq and gh.
nobin="$tmp/nobin"; mkdir -p "$nobin"
for t in bash awk sed grep date find stat cat tr wc basename dirname mkdir rm mktemp sort head cut printf env uname; do
  p=$(command -v "$t" 2>/dev/null) && [ -x "$p" ] && ln -sf "$p" "$nobin/$t"
done
out=$(PATH="$nobin" bash "$cli" doctor doc 2>&1)
check "doctor: missing jq says hooks no-op" has "$out" "jq: missing. Every hook silently does nothing"
check "doctor: missing gh reported" has "$out" "gh: missing"
check "doctor: missing deps do not fail the command" bash -c 'PATH="$1" PROJECT_LEDGER_ROOT="$2" bash "$3" doctor doc >/dev/null 2>&1' _ "$nobin" "$PROJECT_LEDGER_ROOT" "$cli"
printf '#!/bin/sh\nexit 0\n' >"$nobin/jq"; printf '#!/bin/sh\nexit 1\n' >"$nobin/gh"; chmod +x "$nobin/jq" "$nobin/gh"
out=$(PATH="$nobin" bash "$cli" doctor doc 2>&1)
check "doctor: jq stub ok" has "$out" "jq: ok"
check "doctor: gh unauthenticated" has "$out" "gh: not authenticated"
printf '#!/bin/sh\nexit 0\n' >"$nobin/gh"
check "doctor: gh authenticated" has "$(PATH="$nobin" bash "$cli" doctor doc 2>&1)" "gh: ok (authenticated)"
check "doctor: desktop unknown without notes folder" has "$out" "desktop app: unknown"
mkdir -p "$HOME/Library/Application Support/Claude/side-session-notes"
check "doctor: desktop ok with notes folder" has "$(L doctor doc)" "desktop app: ok"
check "doctor: no handoff gate line" lacks "$out" "handoff"
check "doctor: statusline mod ok with fresh CONTEXT" has "$(L doctor doc)" "statusline mod: ok"
rm -f "$PROJECT_LEDGER_ROOT"/*/CONTEXT.*
check "doctor: statusline mod unknown without CONTEXT" has "$(L doctor doc)" "statusline mod: unknown"

# --- standing rules injection ---
rl="eeeeeeee-1111-2222-3333-444444444444"
R() { CLAUDE_CODE_SESSION_ID="$rl" bash "$cli" "$@"; }
R init rul "Rules" >/dev/null; R join rul lead "rules lead" >/dev/null
CLAUDE_CODE_SESSION_ID=ffff bash "$cli" join rul observer >/dev/null
ss() { local p; p=$(jq -n --arg s "$1" --arg src "$2" '{session_id: $s, cwd: "/", source: $src}'); { bash "$hooks/sessionstart-ledger.sh" <<<"$p"; bash "$hooks/sessionstart-rules.sh" <<<"$p"; } | jq -r '.hookSpecificOutput.additionalContext // empty'; }
for src in startup resume compact; do
  out=$(ss "$rl" "$src")
  check "rules injected for a lead on $src" has "$out" "Standing rules for this lead"
  check "rules name the references path on $src" has "$out" "project-lead/references/"
done
check "startup injects rules only, not the ledger" lacks "$(ss "$rl" startup)" "--- LEDGER.md ---"
check "compact still injects the ledger" has "$(ss "$rl" compact)" "--- LEDGER.md ---"
check "no rules for an observer on startup" [ -z "$(ss ffff startup)" ]
check "no rules for an observer on compact" lacks "$(ss ffff compact)" "Standing rules for this lead"
check "no output for an unbound session" [ -z "$(ss 99999999-0000-0000-0000-000000000000 startup)" ]
check "rules within the default cap" [ "$(R_out=$(ss "$rl" startup); echo ${#R_out})" -le 3000 ]
out=$(PROJECT_LEDGER_RULES_MAX=200 ss "$rl" startup)
check "rules cap enforced" [ "${#out}" -le 320 ]
check "capped rules say so" has "$out" "over their 200-character cap"
out=$(PROJECT_LEDGER_RULES_MAX=200 PROJECT_LEDGER_INJECT_MAX=4000 ss "$rl" compact)
check "rules cap leaves the ledger share intact" has "$out" "--- LEDGER.md ---"
out=$(R doctor rul)
check "doctor reports rules size against cap" has "$out" "of 3000 characters"
check "doctor: rules within cap" bash -c '! grep -q "OVER its cap" <<<"$1"' _ "$out"
check "doctor: rules over cap flagged" has "$(PROJECT_LEDGER_RULES_MAX=100 R doctor rul)" "standing rules: "
check "rules and ledger are separate outputs on compact" [ "$(p=$(jq -n --arg s "$rl" '{session_id: $s, cwd: "/", source: "compact"}'); bash "$hooks/sessionstart-rules.sh" <<<"$p" | jq -r .hookSpecificOutput.additionalContext | grep -c -- '--- LEDGER.md ---')" = 0 ]
check "doctor counts what is injected" has "$(R doctor rul)" "standing rules: $(o=$(ss "$rl" startup); echo ${#o}) of"
check "doctor: rules OVER flagged" has "$(PROJECT_LEDGER_RULES_MAX=100 R doctor rul)" "OVER its cap"

# --- auto-publish trigger and pending count ---
export PROJECT_LEDGER_ROOT
L init auto "Auto" >/dev/null; L leave >/dev/null; L join auto lead "auto lead" >/dev/null
printf 'publishTarget=notion\nledgerPublishParent=https://www.notion.so/Parent-0123456789abcdef0123456789abcdef\n' >"$PROJECT_LEDGER_ROOT/config"
dh() { # <command> <response>
  jq -n --arg s "$lead" --arg c "$1" --arg r "$2" '{session_id: $s, tool_input: {command: $c}, tool_response: {stdout: $r}}' | bash "$hooks/posttooluse-decide.sh"
}
check "decide hook silent before the user agreed to publish" [ -z "$(dh 'bash ledger.sh decide auto --by Sam --kind process "Keep this ledger on disk only" "Private"' "D1")" ]
check "publish --enabled fails before --enable" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' publish auto --enabled"
check "a child cannot enable publishing" bash -c "! CLAUDE_CODE_SESSION_ID='$child' bash '$cli' publish auto --enable 2>/dev/null"
L publish auto --enable >/dev/null
check "publish --enabled succeeds after --enable" L publish auto --enabled
out=$(dh 'bash ledger.sh decide auto --by Sam --kind product "Ship it" "Because"' "D1")
check "decide hook dispatches the publisher" has "$out" "project-lead:ledger-publisher"
check "decide hook names haiku and the slug" has "$out" 'haiku and prompt \"push auto\"'
check "decide hook fires for process kind" has "$(dh 'ledger.sh decide auto --by Sam --kind process "x" "y"' D2)" ledger-publisher
check "decide hook fires for untyped" has "$(dh 'ledger.sh decide auto --by Sam "x" "y"' D2)" ledger-publisher
check "decide hook silent on a rejected decide" [ -z "$(dh 'ledger.sh decide auto --by Sam --kind product "x" "y"' 'the why is empty')" ]
check "decide hook fires for supersedes" has "$(dh 'ledger.sh decide auto --by Sam --supersedes D1 "x" "y"' D3)" ledger-publisher
printf 'publishTarget=confluence\nledgerPublishParent=https://wiki.example.com/x\n' >"$PROJECT_LEDGER_ROOT/config"
check "decide hook fires for any non-disk target" has "$(dh 'ledger.sh decide auto --by Sam --kind product "x" "y"' D2)" "publishTarget is confluence"
printf 'publishTarget=notion\nledgerPublishParent=https://www.notion.so/Parent-0123456789abcdef0123456789abcdef\n' >"$PROJECT_LEDGER_ROOT/config"
printf 'publishTarget=disk\n' >"$PROJECT_LEDGER_ROOT/config"
check "decide hook silent for disk" [ -z "$(dh 'ledger.sh decide auto --by Sam --kind product "x" "y"' D2)" ]
printf 'publishTarget=notion\n' >"$PROJECT_LEDGER_ROOT/config"
check "decide hook silent without a parent" [ -z "$(dh 'ledger.sh decide auto --by Sam --kind product "x" "y"' D2)" ]
printf 'publishTarget=notion\nledgerPublishParent=https://www.notion.so/P-0123456789abcdef0123456789abcdef\n' >"$PROJECT_LEDGER_ROOT/config"
check "decide hook silent for a non-lead" [ -z "$(jq -n --arg s "$child" '{session_id: $s, tool_input: {command: "ledger.sh decide auto --by S --kind product x y"}, tool_response: {stdout: "D2"}}' | bash "$hooks/posttooluse-decide.sh")" ]
check "decide hook reads flags-first calls" has "$(dh 'bash ledger.sh decide --by Sam --kind product auto "x" "y"' D2)" ledger-publisher
check "decide hook reads flag text inside the quotes as text" has "$(dh 'ledger.sh decide auto --by Sam --kind process "use --kind product" "y"' D2)" ledger-publisher
check "decide hook silent for other commands" [ -z "$(dh 'ledger.sh decisions auto' D2)" ]
check "decide hook silent when the error ends in a D-number" [ -z "$(jq -n --arg s "$lead" '{session_id: $s, tool_input: {command: "ledger.sh decide auto --by Sam --supersedes 7 \"x\" \"y\""}, tool_response: {stdout: "", stderr: "--supersedes takes one D-number, e.g. D7"}}' | bash "$hooks/posttooluse-decide.sh")" ]
check "decide hook reads a quoted --consulted before the slug" has "$(dh 'bash ledger.sh decide --consulted "Sam https://x.io/a" --by Sam auto "x" "y"' D2)" 'prompt \"push auto\"'
check "decide hook runs without python3" bash -c 'd=$(mktemp -d); for t in bash jq cat dirname awk grep sed tr date mkdir rmdir stat; do ln -s "$(command -v "$t")" "$d/$t"; done; out=$(jq -n --arg s "$1" "{session_id: \$s, tool_input: {command: \"ledger.sh decide auto --by Sam x y\"}, tool_response: {stdout: \"D2\"}}" | PATH="$d" bash "$2/posttooluse-decide.sh"); rm -rf "$d"; grep -q ledger-publisher <<<"$out"' _ "$lead" "$hooks"

ad="$PROJECT_LEDGER_ROOT/auto"
L decide auto --by Sam --kind product "One" "Because one" >/dev/null
L decide auto --by Sam --kind architecture "Two" "Because two" >/dev/null
L status auto >/dev/null 2>&1
check "status count matches pending" has "$(cat "$ad/STATUS.md")" "$(L publish auto --pending | grep -c .) decisions unpublished"
L publish auto --mark D1 >/dev/null
check "mark refreshes STATUS count" has "$(cat "$ad/STATUS.md")" "$(L publish auto --pending | grep -c .) decisions unpublished"
L decide auto --by Sam --kind product "Three" "Because three" >/dev/null
check "decide refreshes STATUS count" has "$(cat "$ad/STATUS.md")" "2 decisions unpublished"
check "no publish file before the first push" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' publish auto --url 2>/dev/null"
sk=$(cat "$hooks/../skills/publish-ledger-to-notion/SKILL.md")
check "skill inits a page-less ledger on push" has "$sk" "run **init** first"
check "skill uses the connector" has "$sk" "notion-create-pages"
check "publisher agent runs on haiku" grep -q '^model: haiku' "$hooks/../agents/ledger-publisher.md"

# --- a child joins and leaves a ledger ---
K() { CLAUDE_CODE_SESSION_ID=kid-sid CLAUDE_CODE_HOST_SESSION_ID=local_kidjoin bash "$cli" "$@"; }
check "child join adds a children.tsv row" has "$(K join pub child)" "as child"
check "child row is keyed by the desktop id" grep -q '^local_kidjoin	' "$PROJECT_LEDGER_ROOT/pub/children.tsv"
check "child rejoin is an idempotent upsert" has "$(K join pub child)" "as child"
check "rejoin leaves one row" [ "$(grep -c '^local_kidjoin	' "$PROJECT_LEDGER_ROOT/pub/children.tsv")" = 1 ]
check "child join writes no leads row" bash -c "! grep -q kid-sid '$PROJECT_LEDGER_ROOT/pub/leads'"
check "child leave drops the row" has "$(K leave)" "left pub as a child"
check "child row is gone after leave" bash -c "! grep -q local_kidjoin '$PROJECT_LEDGER_ROOT/pub/children.tsv'"

# --- concurrent join and leave ---
# A lead re-running join (which rewrites its row) while others join and leave must not drop rows.
CLAUDE_CODE_SESSION_ID=race-resident bash "$cli" init race-leads "Race" >/dev/null
CLAUDE_CODE_SESSION_ID=race-resident bash "$cli" join race-leads lead >/dev/null
CLAUDE_CODE_SESSION_ID=race-leaver bash "$cli" join race-leads lead >/dev/null
pids=()
for i in $(seq 1 30); do
  CLAUDE_CODE_SESSION_ID="race-$i" bash "$cli" join race-leads lead >/dev/null 2>&1 & pids+=($!)
  CLAUDE_CODE_SESSION_ID=race-resident CLAUDE_CODE_HOST_SESSION_ID="local_$i" bash "$cli" join race-leads lead >/dev/null 2>&1 & pids+=($!)
done
CLAUDE_CODE_SESSION_ID=race-leaver bash "$cli" leave >/dev/null 2>&1 & pids+=($!)
wait "${pids[@]}"
rl="$PROJECT_LEDGER_ROOT/race-leads"
check "concurrent join and leave keep every row" [ "$(grep -c . "$rl/leads")" -eq 31 ]
check "the leaver's row is gone" bash -c "! grep -q '^race-leaver' '$rl/leads'"
check "the guard marker survives while leads remain" [ -f "$rl/purity-guard" ]
check "no temporary leads files are left" [ -z "$(ls "$rl" | grep '^leads\.')" ]

# --- a failed append is not reported as recorded ---
L init ro "RO" >/dev/null; L leave >/dev/null; L join ro lead >/dev/null
L decide ro --by lead "Unratified call." "A lead call to ratify later." >/dev/null
chmod a-w "$PROJECT_LEDGER_ROOT/ro/DECISIONS.md"
if [ -w "$PROJECT_LEDGER_ROOT/ro/DECISIONS.md" ]; then
  pass "failed-write checks skipped (running as root)"
else
  out=$(L decide ro --by Alexis "Lost." "The file is read-only." 2>&1); rc=$?
  check "decide fails when DECISIONS.md cannot be written" [ "$rc" -ne 0 ]
  check "decide prints no D-number on a failed write" bash -c '! grep -qxE "D[0-9]+" <<<"$1"' _ "$out"
  check "ratify fails when DECISIONS.md cannot be written" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' ratify ro D1 --by Alexis >/dev/null 2>&1"
  check "the decide lock is released after a failed write" [ ! -e "$PROJECT_LEDGER_ROOT/ro/.decide.lock" ]
fi
chmod u+w "$PROJECT_LEDGER_ROOT/ro/DECISIONS.md"

# --- roster writes that fail are reported, not swallowed (an mv that fails works as root too) ---
mkdir -p "$tmp/failbin"; printf '#!/bin/sh\nexit 1\n' >"$tmp/failbin/mv"; chmod +x "$tmp/failbin/mv"
F() { PATH="$tmp/failbin:$PATH" CLAUDE_CODE_SESSION_ID="$1" bash "$cli" "${@:2}"; }
L init wf "Wf" >/dev/null; L leave >/dev/null
check "delegate fails when children.tsv cannot be rewritten" bash -c "! PATH='$tmp/failbin:$PATH' bash '$cli' delegate wf local_wf >/dev/null 2>&1"
check "a failed delegate records no child" bash -c "! grep -q '^local_wf' '$PROJECT_LEDGER_ROOT/wf/children.tsv'"
check "a failed delegate leaves no temp file" bash -c "! ls '$PROJECT_LEDGER_ROOT/wf/' | grep -q 'children.tsv.tmp'"
check "a failed delegate releases the lock" [ ! -e "$PROJECT_LEDGER_ROOT/wf/.children.lock" ]
C join wf child >/dev/null
out=$(F "$child" leave 2>&1); rc=$?
check "child leave fails when children.tsv cannot be rewritten" [ "$rc" -ne 0 ]
check "a failed child leave says so" lacks "$out" "left wf"
C leave >/dev/null
L join wf lead >/dev/null
out=$(F "$lead" leave 2>&1); rc=$?
check "lead leave fails when leads cannot be rewritten" [ "$rc" -ne 0 ]
check "a failed lead leave keeps the guard" [ -f "$PROJECT_LEDGER_ROOT/wf/purity-guard" ]
check "a failed lead leave releases the lock" [ ! -e "$PROJECT_LEDGER_ROOT/wf/.leads.lock" ]
out=$(CLAUDE_CODE_HOST_SESSION_ID=local_wf2 F "$lead" join wf lead 2>&1); rc=$?
check "join fails when a rebind cannot be written" [ "$rc" -ne 0 ]
check "a failed join does not say joined" lacks "$out" "joined"
mkdir "$PROJECT_LEDGER_ROOT/wf/publish"
check "set-url fails when the URL cannot be saved" bash -c "! CLAUDE_CODE_SESSION_ID='$lead' bash '$cli' publish wf --set-url https://example.com/p >/dev/null 2>&1"
rmdir "$PROJECT_LEDGER_ROOT/wf/publish"
L leave >/dev/null

echo
[ "$fails" -eq 0 ] && echo "all passed" || { echo "$fails failed"; exit 1; }
