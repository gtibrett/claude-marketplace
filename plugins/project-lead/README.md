# project-lead

Run a whole project by talking to one lead session. A ledger on disk (`~/.claude/ledgers/<slug>/`)
holds every settled decision and the project state. The lead plans, decides and coordinates;
child sessions build. Hooks re-inject the ledger and the lead's standing rules after every
compaction, so the lead keeps its session id and never needs `/clear`.

It does not assume an issue tracker, docs tool or code host. Tickets, pages and PRs are read
through whatever connectors or CLIs your sessions already have (Linear, Jira, Notion, Confluence,
GitHub, GitLab and so on). The few built-in integrations are optional and named below.

## License and support

MIT licensed; see [LICENSE](LICENSE). Copyright CO:CREATE (Gesso Labs, Inc.). Written and
maintained by [gtibrett](https://github.com/gtibrett).

This plugin is provided as-is, without warranty. CO:CREATE does not offer support for it.
Report problems as issues on this repository.

## Requirements

- **The Claude desktop app.** Leads delegate through its sessions; the CLI alone is not supported.
- **`jq`.** Every hook silently does nothing without it: no guard, no re-injection.
- **Optional: `gh`, authenticated** (`gh auth login`), for GitHub repositories. `status` uses it
  to fill PR state, checks and review in `STATUS.md`. Without it, or for repositories on another
  code host, those columns stay empty and `STATUS.md` lists the repos under "Not checked";
  `lead-runner` can look them up with whatever tool reaches that host.
- **The plugin's mods enabled.** The `statusline` mod measures a lead and draws the status line;
  the `ledger-pane` mod docks the ledger beside the chat. Both need Claude Code 2.1.287 or later.
- **Optional: a connector for your publish target**, when `publishTarget` is not `disk` (the
  Notion connector for `notion`). Without it the publisher says so and asks you to enable it.
- **Not ZDR compatible.** Don't use it with an organization that has Zero Data Retention.

`ledger.sh doctor [slug]` checks all of this except the ledger pane. It prints a dependencies block (`jq`, `gh` as optional, desktop
app, statusline mod), each line marked ok, missing or unknown with a one-line
fix, then per ledger: guard on or off, `LEDGER.md` size against its injection share, standing
rules size, `children.tsv`, the newest context reading and the last
compaction attempt. It is read-only and never fails on a missing dependency.

## Permissions

The skills call the plugin's ledger CLI as `bash "${CLAUDE_PLUGIN_ROOT}/hooks/ledger.sh" …`. A `PreToolUse` hook
approves that call without a prompt only when it names the installed path exactly and the rest of the
command has no `$`, backtick, redirection, separator, backslash or line break. Anything else gets
the usual prompt, and your deny and ask rules still apply. Skills can't name the plugin's path in
`allowed-tools`, and a glob such as `bash *ledger.sh*` would also match
`bash -c '<anything>' ledger.sh`, so the skills pre-approve none of it.

## Install and update

```bash
claude plugin install project-lead@gtibrett
```

To update, run all of these. The marketplace refresh is the step people miss; without it the
update finds nothing new.

```bash
claude plugin marketplace update gtibrett
claude plugin update project-lead@gtibrett
```

Then restart Claude Code. A running session keeps the hooks and mods it started with.

## Modes

Each mode is a skill, run as `/project-lead:<mode>`. The CLI behind them is `hooks/ledger.sh`; it
identifies the session by `CLAUDE_CODE_SESSION_ID`, so run it from the session's own Bash tool.

### init (typed by the user)

`/project-lead:init <slug> <title>` creates the ledger, seeds it from decision logs and plans
you point it at, joins the session as lead, offers publishing if `publishTarget` is not
`disk`, and runs `project-planner` for the first plan. The model never invokes it. Afterward set
the lead's effort to low; `project-planner` carries the high-effort turns.

### join

`/project-lead:join <slug> [lead|child] [name] [--parent <lead session id>] [--force]` adds the current session to an existing
ledger, as `lead` by default; `child` records it in `children.tsv` without making it a lead, and you nest it under the lead with the sidebar's **Move under**. A lead gets the standing rules, the ledger re-injection and the
guard. It refuses a session listed in the ledger's `children.tsv`, since a child that became a
lead would write decisions and the guard would stop its build work; `--force` overrides. A session
leads one ledger at a time. In the desktop app it also grants the ledger root and opens
`LEDGER.md` in the Files pane.

### leave (typed by the user)

`/project-lead:leave` removes the session from its ledger, as a lead or as a child. A child (or any session another session started) is also detached to top level in the sidebar. When the last lead leaves, the guard
turns off. The ledger stays on disk.

### delegate

`/project-lead:delegate <slug> <what the child builds>` proposes a child session as a chip (change model, effort and permission mode there, then start it; a model named in the request is preselected) with the
[brief template](references/brief-template.md) filled from the ledger (stop point, model by
[model routing](references/model-routing.md), binding decisions, the lead's id) and records it in
`children.tsv`. The user or a lead can run it.

### status

`/project-lead:status [slug]` runs `ledger.sh status`, which writes `STATUS.md` from
`children.tsv` (PR state, checks, review, merged children to archive, unratified decisions, lead
context size, unpublished decisions). PR columns come from one `gh pr list` per GitHub repository
when `gh` is installed; other repositories are listed under "Not checked" for `lead-runner` to look
up. It then adds model, effort
and state from the session list, the model mix and relay gaps. `STATUS.md` is generated and never
injected.

### archive (lead only)

`/project-lead:archive [--dry-run]` archives children whose PRs are all merged or closed, skipping
running children, children waiting on the user, and children with a stacked PR based on their
branch. `--dry-run` lists what it would archive and skip. `ledger.sh archived` then updates the
roster and marks the `children.tsv` rows.

### ledger (typed by the user)

`/project-lead:ledger` opens or closes the ledger pane beside the chat. The pane shows
`STATUS.md`, unratified lead calls, the ten newest current decisions, the published-page link and
`LEDGER.md`, refreshed every two seconds. Without the mod, the skill opens `LEDGER.md` in the Files
pane instead.

## Ledger files

See [ledger-files.md](references/ledger-files.md). In short: `LEDGER.md` is living state (under
about 150 lines), `DECISIONS.md` is append-only (`ledger.sh decide` takes a lock so two leads
never reuse a number), `leads` and `children.tsv` are the
rosters. `PROJECT_LEDGER_ROOT` moves the ledger root.

`ledger.sh` commands: `init`, `join`, `leave`, `delegate`, `which`, `decide`, `ratify`,
`decisions [--current|--unratified|--all]`, `child`, `archived`, `publish`, `status`, `doctor`,
`context`, `path`, `config`, `list`. `decide` and `ratify` refuse sessions not listed as leads;
`ratify` appends a line and never edits the original row.

## Standing rules

For a bound lead, a SessionStart hook injects `hooks/lead-rules.md` on startup, resume and
compaction, as its own context so it never competes with the ledger for space (cap
`PROJECT_LEDGER_RULES_MAX`, default 3000 characters). The rules: stay pure and delegate building (a lead may bind, arm auto-fix on and track a PR, but its fixes go to a child);
send lookups to `lead-runner`; run `project-planner` for planning-heavy turns; delegates never
record decisions; every question to the user follows the
[relay template](references/relay-template.md); record settled decisions the same turn; never
suggest `/clear`; answer automated events with a silent ledger update, and post one line only when
the user must act.

## Guard and lead-runner

When a ledger has a `purity-guard` file (created when a lead joins, removed when the last lead
leaves), two `PreToolUse` checks apply:

- **Purity.** The lead and its subagents (which share its session id) may not Edit, MultiEdit,
  Write or NotebookEdit outside the ledger root, `.claude/plans/`, the session
  scratchpad and the memory directory, and may not run `git commit`, `git push` or
  open a PR from the command line (`gh pr create`, `glab mr create`).
- **Lead calls.** A bound lead's own calls are restricted to coordination: this plugin's
  `ledger.sh` (no chaining, substitution or redirects), session start, stop, archive, title and
  sidebar tools, PR `get_status`, `bind_pr`, `set_monitor` and `unbind_pr` (not `set_auto_merge`), `Agent`, messaging, `AskUserQuestion`, the task list, plan mode, `Skill`,
  `ToolSearch`, and reads inside the ledger root, `.claude/plans/`, the session
  scratchpad, the memory directory and its own session's shared notes folder. Everything else is denied with "send this to `lead-runner`". A call from a
  subagent (it carries an `agent_id`) keeps its lookups.

`lead-runner` (Haiku, no file-edit tools) does the lookups the guard denies a lead (grep, git,
the code host's CLI, and whatever tracker, docs or code-host connectors the session has, such as
Linear, Jira, Notion or GitHub) and returns a short answer. It makes a connector write (a comment, status or
label change) only when the lead asks for that exact write. This keeps the lead's context small.

The guard is a guard rail, not a sandbox: it reads commands lexically. It does not catch writes
through other Bash routes (`bash -c`, `eval`, `make`, scripts) or symlinks out of the allowed
directories, nor a commit, push or PR started through a wrapper or alias (`nice`, `xargs`,
`/usr/bin/env`, `git -c alias.…`) or an API call such as `gh api …/pulls`. Without `jq` it
allows everything. `ledger.sh leave`, or deleting
`purity-guard`, turns it off.

## Compaction

- **PreCompact** tells the summarizer the ledger holds settled facts, so the summary keeps only
  the live thread.
- **SessionStart (compact)** re-injects `LEDGER.md` and the newest current decisions, capped at
  `PROJECT_LEDGER_INJECT_MAX` characters (default 9000). `LEDGER.md` gets
  `PROJECT_LEDGER_SHARE_PCT` of that (default 50%).
- **The `statusline` mod** draws one row above the prompt (role and slug on the left, a metric on
  the right) and measures a bound lead's context after each turn, writing it to
  `<ledger>/CONTEXT.<session id>` (shown by `status` and `doctor`). It never calls
  `session.compact()`, which desktop sessions reject.
  - A lead shows `LEAD`, the slug and its token count. A **sub-lead** (a lead joined with
    `--parent`, which records the parent lead's session id in the fifth column of `leads`; older
    four-column rows are plain leads) shows `SUB`, the slug as a link (↗) to the parent lead's
    session, and its count. At or above `leadCompactTokens` the count turns red (`0` turns that off). A `Compact`
    button always follows the count. Pressing it runs `/compact` through `$.command.run` (if the
    app refuses that it leaves `/compact` in the prompt box to send). A `session.compact` hook shows `Compacting...` on the right
    for any compaction (button, typed or automatic) and, when it ends, redraws from the engine's post-compaction size.
  - A child (a `children.tsv` row that is not a lead) shows `CHILD`, the slug as a link (↗) to
    the ledger's first lead, and its state from `children.tsv`, dim.
  - Any other session draws nothing, and so does any session with a survey up.
- **The `ledger-pane` mod** refreshes when the session loads, when a turn ends and after a tool
  call that may write the ledger (Bash, Write, Edit); it does not poll.

## Publishing

`publishTarget` chooses where decisions go. `disk` is built in; every other target is an adapter
skill named `publish-ledger-to-<target>`, and `notion` is the one that ships. Adapters never change
who can see a page.

- **disk** (default). `ledger.sh publish <slug>` renders `PUBLISHED.md` next to the ledger (goal,
  open questions, decisions table, children). Copy or symlink it into a repository to keep it in
  git; the plugin never commits it.
- **notion.** With `ledgerPublishParent` set to a Notion page URL, the `publish-ledger-to-notion`
  skill creates a page with a Decisions database and writes one row per decision of every kind
  (product, architecture, process, untyped), so the page is the project's durable record; marks superseded rows and refreshes the page's Status
  section. Modes: `init`, `push`, and `backfill` (an existing ledger's decisions, once).
  **Auto-push:** when a lead records any decision, a hook tells it to
  dispatch the `ledger-publisher` agent (Haiku), which runs `push`, so no lead turn is spent on
  the call. It uses the Notion connector only, and needs `publishTarget` set to `notion`, `ledgerPublishParent` non-empty, and the user's yes for this ledger (`init` and `backfill` record it with `ledger.sh publish <slug> --enable`; a ledger that already has a page counts). `status` reports
  "N decisions unpublished" when anything is pending.

To add a target (Confluence, Google Docs, a wiki in a repository), write a
`publish-ledger-to-<target>` skill with the same `init`, `push` and `backfill` modes, built on
`ledger.sh publish --enabled`, `--pending`, `--stale`, `--mark`, `--mark-superseded`,
`--mark-ratified` and `--url`, and add the value to `publishTarget`'s options. The auto-push hook
and `ledger-publisher` pick it up by name.

## Options

Set under the `project-lead@gtibrett` key in plugin options:

| Option | Default | What it does |
|---|---|---|
| `publishTarget` | `disk` | `disk`, or an adapter such as `notion` |
| `ledgerPublishParent` | empty | Page or folder the published ledger goes under (a Notion page URL for `notion`); empty publishes nowhere but disk |
| `consultChannels` | empty | Comma-separated channels to consult people in, in order (for example `comment,#project,dm`) |
| `leadCompactTokens` | `300000` | Turn a lead's token count red at this context size; `0` turns it off (the `Compact` button is always shown) |

A SessionStart hook writes them to `~/.claude/ledgers/config`; `ledger.sh config [key]` prints them.

## Agents

| Agent | What it does |
|---|---|
| `project-planner` | Read-only Opus planner for a lead's planning-heavy turns |
| `lead-runner` | Haiku lookups for a bound lead |
| `ledger-publisher` | Haiku publisher for the configured `publishTarget` |

## Tests

```bash
claude plugin test plugins/project-lead
bash plugins/project-lead/hooks/tests/ledger.test.sh
bash plugins/project-lead/hooks/tests/lead-guard.test.sh
bash plugins/project-lead/hooks/tests/approve-cli.test.sh
```

## Changelog

- **1.18.0** — First public release.
