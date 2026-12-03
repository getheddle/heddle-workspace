# hooks/ — Heddle-family Claude Code hooks

Claude Code hooks receive a JSON payload on **stdin** (`.tool_input.file_path`,
`.tool_input.command`, `.cwd`) and run shell scripts on tool events. This
directory holds the canonical hook scripts and a `settings.template.json` you
can install or merge into a workspace or repo's `.claude/settings.json`.

Hooks are opt-in: `install.sh --hooks` symlinks `hooks/*.sh` into
`<target>/.claude/hooks/` and copies `settings.template.json` only when no
`.claude/settings.json` exists.

## What's here

| Script | Event / Matcher | Behaviour |
|---|---|---|
| [`guard-readonly.sh`](guard-readonly.sh) | `PreToolUse` on `Edit\|Write\|MultiEdit\|NotebookEdit` | **Fail-closed** (`exit 2` on missing `jq`, empty/malformed JSON, or missing path). Normalizes relative paths and `..` segments, then hard-blocks (`permissionDecision: "deny"`) direct edits to vendored downstream schemas (`heddle-sdk/schemas/*` — Invariant C1). Emits a non-blocking stderr reminder on upstream wire-protocol sources (`heddle/schemas/v1/*`, `heddle/src/heddle/core/{envelope,messages,wire_json}.py`) and SDK `Wire.*` / `Models.*` codecs to run `/heddle-contract-sync` and consider `/cross-repo-pr`. |
| [`guard-commit.sh`](guard-commit.sh) | `PreToolUse` on `Bash` | **Fail-closed** (`exit 2` on missing `python3`, empty/malformed JSON, unparseable commit commands, or unresolvable commit targets). Multi-repo aware: resolves each `git commit` command's own repository root (`cd`, subshells, `git -C`), reads `<repo>/.agents/guarded-paths` if present (Hooman Method `proj.5`), dry-runs combined `git add`/`git rm`, checks staged files, `git commit -a`, and pathspecs, and denies commits touching guarded globs. Repos without `.agents/guarded-paths` pass through untouched. |
| [`post-edit-ruff.sh`](post-edit-ruff.sh) | `PostToolUse` on `Edit\|Write\|MultiEdit` | Non-blocking helper. On edits matching `heddle/src/*.py` or `heddle/tests/*.py`, runs `uv run ruff check --fix --quiet` inside that `heddle/` checkout (output capped at 20 lines; never hardcodes a clone path). |

`workspace doc-check` (M2) mechanically verifies that every repo-scoped `case`
pattern in `hooks/*.sh` and `hooks/*.json` matches at least one tracked file.

## Installing

### Option A — start fresh in a target without `.claude/settings.json`

```bash
./heddle-workspace/install.sh --hooks .
```

This symlinks `hooks/*.sh` into `.claude/hooks/` and copies
`settings.template.json` to `.claude/settings.json` **only if no settings file
exists yet**. It never overwrites an existing `settings.json`.

### Option B — merge into an existing `.claude/settings.json`

Run `./heddle-workspace/install.sh --hooks .` first so `.claude/hooks/*.sh`
symlinks are installed, then merge the `hooks:` block from
`heddle-workspace/hooks/settings.template.json` into your existing
`.claude/settings.json` by hand.

## Prerequisites

- `guard-readonly.sh` and `post-edit-ruff.sh` require `jq`. (`guard-readonly.sh`
  fails closed if `jq` is absent; `post-edit-ruff.sh` exits 0.)
- `guard-commit.sh` requires `python3`. (Fails closed if absent.)

## Rules for hooks

- Hooks are Claude-only accident-catchers, **not** a security boundary and not
  a substitute for CI or `/heddle-preflight`. Every rule a hook enforces must
  also live where every agent sees it (`AGENTS.md`, `.agents/guarded-paths`,
  CI, `/heddle-preflight`). Note that `guard-commit.sh` inspects repository
  state *before* a Bash command executes, so a single compound command that
  both edits a clean tracked file and commits it cannot be caught before it
  runs; the user-level push/merge guard (`~/.claude/hooks/guard-merge.sh`) and
  PR review back it.
- Never hardcode an absolute path to a clone. Scripts resolve paths from stdin
  JSON and `${CLAUDE_PROJECT_DIR}`.
- Never put secrets in `.claude/settings.json` or hook scripts.
