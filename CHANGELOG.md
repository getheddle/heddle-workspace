# Changelog

All notable changes to the Heddle Agent Toolkit are documented here.
The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the
project adheres to [Semantic Versioning](https://semver.org/).

Changes to anchors, skills, or subagents in this repo are
**behavioural changes for agent consumers** of the toolkit and must
be recorded here. Documentation-only changes (typo fixes, README
clarifications) and CI/tooling adjustments are exempt. See `AGENTS.md`
"How this toolkit conflicts with a repo file" for guidance on
cross-repo coherence; see this `CHANGELOG.md` itself for the entry-
format model.

Entries that change the *shape* of a **generated or copied** installed
artifact — the workspace-root `AGENTS.md`, `<name>.code-workspace`,
`.mcp.json`, `.claude/settings.json`, or a `templates/` seed — carry a
**`Migration:`** sub-note stating the manual step a consumer takes to
adopt the change. These files are written only-if-absent and never
auto-refresh, so already-installed workspaces won't get the change
otherwise. Symlinked artifacts (skills, agents, anchors) propagate on
the next `install.sh` and need no note.

## [Unreleased]

### Removed

- **Hooman Method v0.8.1 `references/` projection and vendored
  `skills/hooman-assistant/` copy.** Hooman Method `v1.4.1` installs the
  `hooman-assistant` skill once per machine and replaces copied projections
  with a revision link in `AGENTS.md` (`proj.1`). Removed `references/`,
  `skills/hooman-assistant/`, `src/heddle_workspace/references.py`, the
  `workspace references` CLI subcommand, the `--references` flag on
  `workspace agent-adapters install`, and the references-pin check in
  `workspace doctor`.
  - **Migration:** In already-installed workspaces, re-run
    `./heddle-workspace/bin/install-agent-adapters --workspace .` to prune
    retired `references` and `hooman-assistant` symlinks across all managed
    adapter directories (`.agents/`, `.claude/`, `.cline/`, `.devin/`,
    `.qwen/`, `.windsurf/`, and `$CODEX_HOME/skills/heddle/`), or remove
    them manually (`workspace doctor` now flags leftover retired symlinks).
    Install `hooman-assistant` `v1.4.1` once per machine from
    `hooman/hooman-method` releases, update root `AGENTS.md` to declare
    `v1.4.1` (`proj.1`), and run `workspace scaffold` (or create
    `.agents/guarded-paths` manually per `proj.5`).

### Added

- **Fail-closed Claude Code hooks (`hooks/guard-readonly.sh`,
  `hooks/guard-commit.sh`, `hooks/post-edit-ruff.sh`):** ported from
  `capnproto-swift-workspace` and adapted for multi-repo Heddle workspaces.
  `guard-readonly.sh` blocks direct edits to vendored `heddle-sdk/schemas/`
  (Invariant C1) and warns on wire-protocol source/codec edits;
  `guard-commit.sh` enforces each target repo's `.agents/guarded-paths`
  (`proj.5`); `post-edit-ruff.sh` replaces the inert `$CLAUDE_FILE_PATHS`
  ruff command using Claude Code's stdin JSON payload. `install.sh --hooks`
  now symlinks `hooks/*.sh` into `.claude/hooks/`.
  - **Migration:** Existing workspaces that copied the old
    `hooks/settings.template.json` (which read `$CLAUDE_FILE_PATHS`) should
    re-run `./heddle-workspace/install.sh --hooks .` to install the
    `.claude/hooks/*.sh` symlinks and replace the old `hooks:` entries in
    `.claude/settings.json` with the updated `hooks/settings.template.json`.
- **`workspace doc-check` M2 support for `hooks/*.sh`:** repo-scoped `case`
  patterns in shell hook scripts are verified against tracked files alongside
  `hooks/*.json`.

- **Hooman Method `v1.4.1` governance in `heddle-workspace`** (`AGENTS.md`
  `proj.1` header, `@AGENTS.md` import in `CLAUDE.md`, and
  `.agents/guarded-paths` per `proj.5`), plus `.agents/guarded-paths`
  scaffolding in `workspace init` / `workspace scaffold`
  (`templates/workspace-init/guarded-paths`).
- **Retired v0.8.1 symlink cleanup and detection:** `workspace
  agent-adapters install` prunes retired `references` and
  `hooman-assistant` symlinks across all managed adapter dirs (never
  touching real files/dirs), and `workspace doctor` flags any leftover
  retired symlinks.
- **`/heddle-preflight` support for `heddle-workspace`:** added to the
  repo-detection table with its verification suite (`uv run pytest -q`,
  `shellcheck install.sh`, `uv run workspace doc-check --repo heddle-workspace`).
- **Writing convention: repo-qualified paths in agent-facing files**
  (`AGENTS.md`, "Writing paths in agent-facing files"), so `workspace
  doc-check` M1 covers them. Applied to the contract reviewer,
  `/heddle-contract-sync` and the invariant guard: 30 more paths are now
  checked, all resolving.
- **`workspace doc-check` M3: registered claims.** A repo's `doc-claims.yaml`
  lists exact written claims and their source: a regex in a file must equal a
  `value`, a `toml` key, a `json_count`, a `line_count`, or a repo's
  `latest_tag` (`v<major>.<minor>.<patch>`, read with `git ls-remote`). Files
  can be repo-qualified to read another checked-out repo; a source in a repo
  that isn't checked out counts as unchecked. A pattern that stops matching
  fails, so a claim can't rot silently.
- **`workspace doc-check`** — mechanical checks on written claims across the
  getheddle repos, the CI layer of repo dreaming (Heddle-Platform
  `roadmap/repo-dreaming.md`). **M1:** a path that starts with a repo name
  (`heddle-sdk/swift/Sources/HeddleActor/Wire.swift`) exists in that repo;
  `heddle/<package path>` also resolves under `heddle/src/heddle/`.
  **M2:** every path pattern in a hook template's `case` statement matches a
  tracked file, so a reminder hook can't go silently dead. **M4:** relative
  Markdown links resolve, except in a `docs/` tree that `mkdocs build
  --strict` already checks. Scope is the files agents and readers act on
  (`AGENTS.md`, `CLAUDE.md`, `README.md`, `skills/`, `agents/`, `hooks/`,
  `docs/`, `anchors/`); templates, release notes, changelogs, feedback files
  and audits are skipped, as are fenced code blocks and tokens with
  placeholders. Repos are found by their `origin` remote, in the root and its
  children, so the workspace layout and side-by-side CI checkouts both work; a
  reference into a repo that isn't checked out is counted as unchecked.
  `--repo NAME` fails only on that repo's files and reports other repos'
  broken references into it as warnings; `--format github` emits workflow
  annotations, with paths relative to the checkout root. On 2026-11-09 the getheddle repos check clean (308 claims);
  against heddle-workspace before #12 it flags the dead `Models/` paths in
  `/cross-repo-pr` and both dead hook patterns.

### Changed

- **Reconciled `anchors/INVARIANTS.md` and `anchors/CONTRACT_MAP.md` with
  `WireEnvelope`, Invariants #22–#24, I-JSON message-text rules, conformance
  fixtures, and JVM SDK parity (`#10`):** updated framework invariant count
  (`21` → `24`) and red-line count (`eight` → `nine`), added explicit
  `Enforcement` lines to C2–C7 (`proj.4`), documented two-step `WireEnvelope`
  parsing and Middleware Lane per-actor propagation, dropped removed
  `heddle.contrib.events` mentions, fixed the split `heddle.control.reload`
  table row, and updated the verification matrix.
- **`manifest.render_gitignore()`:** now emits `/.claude/settings.local.json`
  (agent-private per-machine settings), keeping `workspace doctor` in sync
  with umbrella `.gitignore` files that ignore local Claude Code settings.
  - **Migration:** Existing workspaces whose `.gitignore` does not yet list
    `/.claude/settings.local.json` can add it (or re-run `workspace add`/`rm`)
    so `workspace doctor` reports no `.gitignore` drift.
- **`/heddle-preflight` (`heddle-workspace` section) & `AGENTS.md` *Gates*:**
  aligned `shellcheck` to lint `install.sh hooks/*.sh` (matching CI), and
  updated `install.sh` header/usage comments to reflect `#19` symlinking
  `hooks/*.sh`.
- **`/cross-repo-pr`:** aligned Steps 3–5 with Hooman Method `v1.4.1`
  draft-PR checkpoints (`cp.1`, `cp.6`) and principal-only merging
  (`decisions.4`).
- **`/heddle-orient`:** added `entry.1`–`entry.3` re-entry cues (next
  action, binding constraints including exclusion zones, direction fit,
  and aging items waiting on the principal).
- **`agents/maintenance-implementer.md`:** replaced retired v0.8.1
  `C-M`/`contracts.md`/`sprint-feedback` outputs and `~/.claude/CLAUDE.md`
  citation with v1.4.1 draft-PR checkpoints (`cp.1`–`cp.2`, `cp.5`–`cp.6`,
  `cp.8`, `tranche.4`).
- **`skills/INDEX.md` and `templates/`:** replaced retired
  `chat-first-project-development.md` v0.4 and `references/UPSTREAM`
  pointers with Hooman Method `v1.4.1`.

### Fixed

- **`/heddle-preflight` (heddle):** aligned type-check command from
  `uv run pyright src/` to `uv run --with pyright pyright`, matching
  `heddle/.github/workflows/ci.yml`'s gated-dirs check.
- **`/heddle-orient` and `AGENTS.md`:** removed stale `*(stub)*` markers
  on `maintenance-planner`, `maintenance-implementer`, and
  `audit-cycle-coordinator` (validated 2026-05-19, matching
  `agents/INDEX.md`).

### Changed

- **Wire-protocol skills and agents follow the `WireEnvelope` era and the
  JVM SDK.** `heddle-contract-reviewer`, `/heddle-contract-sync`,
  `/cross-repo-pr` and `/heddle-orient` described the pre-2026-11 SDK
  layout: per-type `Models/` folders that don't exist, .NET and Swift only,
  and `heddle.core.messages` as the whole source of truth. They now name the
  frame (`heddle.core.envelope`), the bodies (`messages`), the strict decoder
  (`wire_json`, the two I-JSON rules), the vendored conformance fixtures, and
  each SDK's `Wire.*` / `Models.*` files in .NET, Swift and JVM. The contract
  reviewer adds a behavioral-conformance check (C1c) and notes that the frame
  schema is strict while body schemas stay open. **Migration:** the
  contract-sync reminder hook in `hooks/settings.template.json` matched only
  the nonexistent `Models/` paths, so it never fired for SDK edits; a
  workspace that installed it copies the new `PreToolUse` command into its
  `.claude/settings.json`.

### Added

- **Hooman Method references projection** — `heddle_workspace.references`
  (`workspace references update` / `workspace references check`)
  copy-syncs a pinned tag of the `hooman-method` global-tier repo into
  three targets from one manifest: `references/` (the method's general
  docs — contract, notes, design stances, coding conventions),
  `skills/hooman-assistant/` (the assistant skill, fanned out to every
  coding agent via the existing `agent-adapters install` symlink path),
  and the optional global `~/.claude/skills/hooman-assistant/` copy
  (used outside Heddle-family workspaces). The pinned tag is resolved
  via `git archive`, not the upstream checkout's current working tree,
  so a local clone that has moved past its own latest tag still yields
  the exact tagged content. `references/UPSTREAM` records the source
  repository, pinned tag, refresh date, and a sha256 per file across
  all three targets — the single source `workspace doctor`'s new drift
  check reads. Currently pinned to `v0.8.1`.
  - `agent-adapters install` gains a `references` kind: unlike
    `skills/`/`agents/` (installed per-item), `references/` installs as
    one whole-directory symlink from `heddle-workspace/references/` to
    the consuming workspace root, toggled with `--references`/
    `--no-references`.
  - `workspace doctor` gains a references-pin drift check across all
    three sync targets; the global copy is skipped (not a failure)
    when absent on a given machine, since D7 keeps it per-machine
    optional.
  - Root `AGENTS.md` and `templates/workspace-init/AGENTS.md` gain a
    one-line Governance pointer naming the Hooman Method and
    `references/UPSTREAM`. `workspace init`/`scaffold` do **not** write
    a `references/UPSTREAM` stub — the existing `agent_adapters._link()`
    never overwrites a non-symlink destination, so a stub would
    permanently block the real symlink from ever landing. The AGENTS.md
    pointer alone satisfies the recognition-marker requirement until
    `references/` is installed for real.
  - Tests: `tests/test_references.py` (update/check round-trip
    including the pinned-tag-vs-working-tree case, drift detection per
    target, missing-manifest and absent-global-copy handling);
    `tests/test_doctor.py` (new file: clean pass and drift-flagged
    pass); `tests/test_agent_adapters.py` extended for the new
    `references` symlink.
  - **Migration:** existing consuming workspaces don't get the new
    `AGENTS.md` Governance line automatically (`init`/`install.sh`
    write it only if `AGENTS.md` is absent) — add the line by hand, or
    delete the root `AGENTS.md` and re-run
    `./heddle-workspace/install.sh --workspace .`. The `references/`
    symlink itself needs no migration note: it's new, so
    `agent-adapters install --references` creates it fresh on the next
    run.

### Changed

- Formalized the **Middleware Lane** pattern in `anchors/CONTRACT_MAP.md` and added it as the 9th Red Line in `anchors/INVARIANTS.md`. This change centralizes the policy for underscore-prefixed envelope keys and provides a cross-reference to the framework invariant in the `heddle` repository.
- **Workspace-root `AGENTS.md` is now generated from a single template.** `install.sh` copies `templates/workspace-init/AGENTS.md` (substituting the workspace name) instead of maintaining a divergent heredoc — the two had already drifted. The template absorbed the heredoc-only "Further tuning" (plugin + MCP) section, so drift between the two sources is now structurally impossible.
  - **Migration:** existing workspaces keep the root `AGENTS.md` produced by the previous `install.sh` (it predates this merge — no feature/maintenance split, no `repo-init` pointer), because `install.sh` only writes that file when absent. To adopt the canonical template: port any local edits, delete the root `AGENTS.md`, and re-run `./heddle-workspace/install.sh --workspace .` — or merge the differences by hand.
- **`/heddle-preflight` now checks installed-workspace impact.** A new step flags toolkit changes that touch `templates/`, `install.sh`, `hooks/`, or `mcp/` — generated/copied artifacts that don't auto-refresh in installed workspaces — and asks for a `Migration:` note or upgrade guidance. The `CHANGELOG.md` preamble now documents the migration-note convention.
- **Project state stays agent-neutral.** New rule — *Agents don't own the work*: project discipline and facts live in shared, committed places (`AGENTS.md`, `roadmap/`, `session-starters/`, repo docs, CI); an agent's private memory, hooks, settings, and permissions hold only agent-specific state; a check the project relies on lives in CI or a repo script, and a hook may only call it; per-agent instruction files are pointers/symlinks, not copies. Added to `templates/workspace-init/AGENTS.md`, `docs/AGENT_ADAPTERS.md` (*What an adapter may hold*), this repo's `AGENTS.md`, and `hooks/README.md` (*Rules for hooks*: no absolute clone paths).
  - **Migration:** existing workspaces keep the root `AGENTS.md` they were generated with. Add the *Agents don't own the work* section from `templates/workspace-init/AGENTS.md` by hand; replace any divergent real `GEMINI.md`/`QWEN.md` with a symlink to `AGENTS.md` (the installer skips existing real files).
- **`/heddle-preflight` now runs checks it was missing.** `heddle`: the wire-contract checks CI runs — `tools/export_schemas.py --check` and `tools/check_envelope_convention.py` (previously preflight passed while CI would fail on schema or envelope-convention drift). `heddle-sdk`: the JVM test (`./jvm/gradlew -p jvm test`, Java 17+), absent since the JVM SDK landed.

### Fixed

- `maintenance-implementer` no longer points at a non-existent `sprint-feedback` skill; it now names the C-M contract skeleton plus the workspace's *Feedback files* convention.
- `workspace init` and `workspace status` no longer treat symlinked
  directories as separate repos. A backward-compat alias (e.g. a
  `heddle-agent-toolkit → heddle-workspace` symlink during a rename
  window) used to produce a duplicate manifest entry on `init` and an
  "orphan" line on `status`. Both now skip symlinks. Three new tests
  in `tests/test_init.py` pin the detection behavior (symlink-skip,
  ordinary-repo passthrough, carve-out + hidden-dir filtering).

### Added

- **Methodology bindings (B2 + B5)** from `chat-first-project-development.md` v0.4:
  - `templates/repo-init/AGENTS.md` — a repo-level `AGENTS.md` template
    demonstrating the nested-AGENTS.md *extend, don't restate* pattern, with
    the context-file precedence rule.
  - A **Repo-level discovery** column in `docs/AGENT_ADAPTERS.md`, classifying
    each of the 12 adapters as hierarchical / repo-scoped / launch-dir
    (verified against current vendor docs 2026-05-27).
  - A `friction` audit type in `docs/AUDITS.md` — the retrospective form of the
    anti-bureaucracy guardrail — targeting the workspace artifact set with
    `runtime: audit-mcp (pending)`.
  - The `methodology-<name>` skill-naming convention, recorded in `skills/INDEX.md`.
  - `templates/workspace-init/findings-from-chat.md` — a findings-inbox seed for
    the session-close ritual.

- **`anchors/AGENTIC-DEV.md`** — the clean-slate principle (development
  under bounded vigilance with AI assistance) lands at its canonical home
  as a PHILOSOPHY/advisory-weight anchor. Names the durable-consumer
  inversion trigger, the N≥2-sites foreclosure test, and the Guardrail-1
  written-justification discipline. Worked example: the wire-envelope
  base/specialization redesign.

- **Agent adapters for non-Claude discovery** — canonical skills and
  subagent definitions now remain in `heddle-workspace/skills/` and
  `heddle-workspace/agents/`, with thin adapters installed by
  `workspace agent-adapters install` or
  `bin/install-agent-adapters --workspace <path>`. The installer now
  covers Claude Code, Codex, Cursor, Windsurf, Cline, Devin for
  Terminal, Qwen Code, Gemini CLI, GitHub Copilot, Zed, Aider, and the
  shared `.agents/skills` location used by newer tools such as Amp and
  Devin. Added `docs/AGENT_ADAPTERS.md`, `skills/INDEX.md`, and
  `agents/INDEX.md` as vendor-neutral discovery pointers for agents
  without native skill support.
- **Overlay mechanism** — share files that conceptually belong inside a
  child repo but that the child repo doesn't want to track (work-in-
  progress notes, session-starter queues, draft architecture docs).
  Each overlay lives at `overlays/<repo>/<path>` in the umbrella; the
  child repo's working tree gets a symlink pointing back into the
  overlay, and the child's `.git/info/exclude` keeps the symlink
  invisible to its own `git status`.
  - `workspace overlay add <repo>/<path>` — promote an untracked file
    or directory into the overlay; replaces the original with a
    symlink; updates `.git/info/exclude`.
  - `workspace overlay rm <repo>/<path>` — demote: move the overlay
    back to a normal (untracked) file in the child repo.
  - `workspace sync` now walks `overlays/` after cloning/fetching and
    recreates symlinks idempotently. **Never** auto-promotes new
    untracked files — promotion is always explicit.
  - `workspace status` surfaces overlay candidates: per child repo,
    untracked files that aren't already overlay symlinks. Lists up to
    five per repo with a "Run `workspace overlay add` to share" hint.
  - `workspace init` creates `overlays/` with a `.gitkeep` so the
    tree is present from the first commit.
  - Full design rationale (the gap it closes, why symlinks vs copies,
    why no manifest enumeration) added to
    `docs/WORKSPACE_SYNC_DESIGN.md` "The overlay mechanism".
  - Round-trip and edge-case tests in `tests/test_overlay.py`
    (promote/demote symmetry, idempotent sync, real-file collision
    warning, stale-symlink replacement, candidate exclusion of
    already-promoted paths).

### Changed

- **Repository renamed: `heddle-agent-toolkit` → `heddle-workspace`.**
  GitHub auto-redirects the old clone URLs. The rename reflects the
  repo's widened mission: in addition to the agent-tooling pillar
  (anchors, skills, subagents), it now also owns the workspace
  lifecycle pillar (umbrella-repo design, `.heddle-workspace.yaml`
  manifest, `bin/workspace` CLI). README, `AGENTS.md`, and
  `anchors/WORKSPACE.md` updated; historical CHANGELOG entries left
  verbatim. Consumer repos (`heddle/`, `heddle-sdk/`, `warp-design/`,
  `getheddle-dotgithub/`) updated separately so each repo's diff
  stays focused.

### Added

- `bin/workspace` CLI + `src/heddle_workspace/` Python package
  implementing the workspace lifecycle subcommands designed in
  `docs/WORKSPACE_SYNC_DESIGN.md`: `init` (interactive wizard via
  `questionary`, plus `--non-interactive` for scripting), `link`
  (fetch + `merge --allow-unrelated-histories` for joining a
  divergent second machine), `sync` (clone missing manifest entries;
  fetch, never auto-pull, the rest), `status` (read-only report),
  `add` / `rm` (manifest edits), `doctor` (remote reachability +
  `.gitignore` drift check). Uses `uv run` so deps (`pyyaml`,
  `questionary`) stay isolated; `bin/workspace` is the shim. Smoke
  tests for the manifest round-trip live in `tests/test_manifest.py`.
- `docs/WORKSPACE_SYNC_DESIGN.md` — full design rationale for the
  workspace-sync facility: the umbrella git repo on the project's own
  org, the `.heddle-workspace.yaml` manifest format with remote URLs,
  the `(local-only)/` carve-out, the `bin/workspace init / link /
  sync / status / add / rm / doctor` CLI, the bootstrap flow for two
  already-divergent workspaces, and explicit non-goals (no
  submodules, no SHA-pinning by default, no subtree embedding).
  Supersedes the unimplemented manifest sketch previously in
  `anchors/WORKSPACE.md`.
- `mcp/` — project-scoped `.mcp.json` template for Heddle-family
  workspaces, pre-configured with `context7` (live docs lookup, no
  auth) and `github` (cross-repo PR/issue/CI access; token resolved
  from `gh auth token` at MCP startup, so nothing sensitive is
  checked in). Mirrors the `hooks/` pattern: opt-in template, not
  auto-installed. `install.sh --mcp <target>` drops the template
  into `<target>/.mcp.json` when absent; see `mcp/README.md` for
  manual merge steps and prerequisites (`npx`, authenticated `gh`).
  Replaces the by-hand `claude mcp add github` / `claude mcp add
  context7` recommendation previously embedded in `install.sh`'s
  workspace `AGENTS.md` template.
- `agents/pyproject-deps-reviewer.md` — read-only reviewer for Python
  dependency changes (extras coverage, version drift, MPL-2.0 license
  compatibility, orphan deps, uv.lock hygiene). Spawn when a diff
  touches `pyproject.toml` or `uv.lock`.
- `agents/mkdocs-doc-reviewer.md` — read-only reviewer for MkDocs
  docs changes in `heddle/` and `heddle-sdk/` (nav coherence,
  cross-refs, code-block tags, cross-repo doc consistency).
- `skills/cross-repo-pr/` — coordinates paired PRs across `heddle`
  (upstream) and `heddle-sdk` (downstream). Wraps
  `/heddle-contract-sync`, sets matching branch names, drafts
  cross-linked PR bodies, and enforces upstream-first merge order.
- `hooks/settings.template.json` + `hooks/README.md` — opt-in Claude
  Code hooks template. PostToolUse auto-ruff on Python edits in
  `heddle/`; PreToolUse reminder when editing schemas or vendored SDK
  models.
- `install.sh --hooks` — copies the hooks template to
  `<target>/.claude/settings.json` only when no settings file exists
  (never merges; that's manual by design).
- README and workspace-extras `AGENTS.md` now document the optional
  `claude-code-setup` plugin and the recommended MCP servers
  (`github`, `context7`) for further Claude Code tuning.

### Removed

- `audits/` directory and its four files (`audit-heddle.md`,
  `audit-heddle-sdk.md`, `audit-warp-design.md`, `README.md`). These
  were point-in-time documentation audits from 2026-05-15 — every
  CRITICAL finding spot-checked has been addressed in the underlying
  repos (heddle's CLAUDE.md split landed, `pip install heddle-ai`
  is in README, NATS.md's Swift `package:` snippet uses
  `swift-nats`, all five warp-design research stubs exist). The
  files were marketed as "historical snapshots" in their own
  README, but agents reading them risk acting on stale findings as
  if still open. Removed to avoid that confusion. The files remain
  recoverable from git history if anyone needs to reference the
  audit decisions.

### Added

- `anchors/CONTRACT_MAP.md` "Control subjects" section — documents
  the `heddle.control.*` subject family as deliberately separate
  from the actor envelope family (`TaskMessage` / `TaskResult` /
  `OrchestratorGoal`). Reserved-subjects table lists today's only
  control subject (`heddle.control.reload` with raw-dict payload
  `{"action": "reload"}`), explains why no typed envelope today
  (one subject, one payload, typed envelope's cost exceeds its
  value), and lists the steps to promote to a typed
  `ControlMessage` if the control plane grows. Resolves
  Invariant-audit W2 — previously the raw-dict shape was implicit;
  now it's a documented convention with a clear promotion path.
- `anchors/CONTRACT_MAP.md` "Reserved middleware lane" section —
  formalizes the **underscore-prefix wire-key convention** that
  separates the typed application contract (Pydantic models +
  `schemas/v1/`) from the middleware lane (`_`-prefixed keys
  injected by tagged middleware modules like `heddle.tracing.otel`).
  Replaces the previous one-paragraph "Trace context" note. Defines:
  reserved keys table (today: `_trace_context`); rules for Pydantic
  models, JSON schemas, middleware modules, and SDKs; enforcement
  layers (lint, tests, doc). Resolves the audit-question of how to
  handle wire fields that live on the envelope today but aren't in
  the typed contract (Invariant audit M2 / Q1 in
  `INVARIANT_AUDIT_2026-05-15.md`) via approach (A) — convention +
  enforcement rather than hoisting individual fields into the
  schema. Pattern matches modern messaging stacks (HTTP body vs
  traceparent header; Kafka body vs headers; gRPC message vs
  metadata; CloudEvents typed vs extensions map). Companion lint
  script and tests live in
  [`heddle/tools/check_envelope_convention.py`](https://github.com/getheddle/heddle/blob/main/tools/check_envelope_convention.py)
  and
  [`heddle/tests/test_envelope_convention.py`](https://github.com/getheddle/heddle/blob/main/tests/test_envelope_convention.py)
  (heddle commit `52ade19`).

### Changed

- `agents/heddle-contract-reviewer.md` — sharpened after first
  field-use exposed three gaps:
  - **C1 split into C1a (vendoring drift) and C1b (wire ≡ source of
    truth).** A field that exists on the wire today (SDK models,
    middleware-injected, etc.) but is not declared in
    `core/messages.py` or `schemas/v1/*` is a **VIOLATION** under
    C1b. The previous rubric only caught hand-edited schema files
    and missed live-but-undeclared fields like `_trace_context`,
    which appears in both SDK models but in no upstream schema.
  - **Verification transparency required.** When schema sync is
    checked, the agent must run `python tools/sync_schemas.py
    --check` from `heddle-sdk/` and quote the output. "Schema
    manifest is in sync" without naming the verification method is
    no longer acceptable — a future reader needs to know whether the
    claim came from the canonical tool or from manual file
    comparison.
  - **Envelope-coverage check** added as a systematic step: for each
    envelope in upstream `core/messages.py`, confirm a corresponding
    model exists in both `.NET` and Swift directories. Missing a
    downstream model is a C6 violation even when no diff touched the
    envelope. This is the rule that catches "we added X upstream a
    month ago and forgot to mirror it" (the gap that surfaced
    Swift's missing `CheckpointState`).
- `agents/heddle-invariant-guard.md` — added a "When not to use this
  agent" section: this agent is a *diff reviewer*, not a codebase
  auditor. A bare "audit the codebase" prompt returns shallow grep
  output dressed as a review. The recommended substitute for
  snapshot audits is `Explore` → triage → optionally this agent
  per-file on surviving candidates. The section documents the
  workflow so future callers don't misuse the tool.

### Added

- `install.sh --workspace <path>` mode — same symlink install as
  single-repo mode, plus drops a starter workspace-level `AGENTS.md`
  and a starter `<workspace-name>.code-workspace` if neither exists.
  The `.code-workspace` `folders` list auto-discovers immediate-child
  git repositories. Files are only created when absent; re-running is
  safe. Single-repo mode (`./install.sh <repo>`) is unchanged.
- `README.md` — new "Getting started" section documenting the three
  user journeys (greenfield, adopt-existing, join-existing) for
  Heddle-based projects. Each path is three plain commands
  (`git clone heddle`, `git clone heddle-agent-toolkit`,
  `install.sh --workspace .`) rather than a bootstrap wrapper —
  fewer abstractions to learn or trust. Includes VSCode multi-root
  notes based on the existing user pattern and a status disclaimer
  framing the workspace convention as the *recommended* pattern that
  the toolkit is moving toward (CLI subcommands and manifest tooling
  intentionally deferred).
- `anchors/WORKSPACE.md` — new shared anchor defining the **Heddle
  workspace** convention: a parent directory holding `getheddle/*`
  repos and consuming apps as flat siblings, with optional
  `.heddle-workspace.yaml` manifest, workspace-level `.claude/`, and
  workspace-level `AGENTS.md`. Documents the detection heuristic
  (manifest → marker repos → single-repo fallback), the cross-repo
  git convention (walk siblings, union diffs), and the path
  convention (workspace-relative `<repo>/<path>` for cross-repo
  output, repo-relative otherwise). All other agents and skills point
  here rather than duplicating the convention.
- `skills/heddle-orient/SKILL.md` "rules to keep in mind" list grew
  from three to four items; progressive disclosure is now a top-level
  orientation rule alongside upstream-source-of-truth, statelessness,
  and solo/SMB orientation.
- `skills/heddle-new-worker/SKILL.md` adds an explicit step on
  scaffolding sensible, inspectable defaults in the worker YAML —
  every optional field should have a default the user can read,
  preferably with a one-line comment explaining *why* that default.

### Changed

- `anchors/PHILOSOPHY.md` §3 broadened from "Zero-config UX is the
  headline" to "Progressive disclosure with sensible, inspectable
  defaults" — the principle now spans UI, API, and architecture
  rather than just first-run UX, and explicitly names *inspectability*
  as the load-bearing second half (every default the system picks
  must be visible somewhere the user can read; no magic).
- `anchors/PHILOSOPHY.md` Anti-patterns list adds the
  inspectability-failure anti-pattern ("hide the decision in code and
  document it in the docstring") and re-frames the zero-config
  anti-pattern in the new vocabulary.
- `AGENTS.md` and `README.md` — `anchors/WORKSPACE.md` added to the
  "Read first" list as item 1; detection of workspace vs. single-repo
  is now a precondition for the rest of the toolkit's behavior.
- `agents/heddle-architect.md` — workspace-aware. Reads `WORKSPACE.md`
  in step 0 of context; the plan template gains an *App-level impact*
  section (framework changes that strand a consuming app's configs
  are half-landed); explicit workspace-relative path convention in
  output; spawn pattern handles workspace-root spawns with no specific
  starting repo named.
- `agents/heddle-invariant-guard.md` — workspace-aware. *Workspace
  context* preamble; review step 1 walks every git-controlled sibling
  in workspace mode and unions the diffs; new direction rule
  *Framework → app coherence* catches half-landed framework changes
  that don't update consuming-app configs in the same change set;
  output format gains per-repo grouping (`Repo: <name>` blocks) when
  reporting on cross-repo diffs.
- `agents/heddle-contract-reviewer.md` — workspace-aware. *Workspace
  context* preamble: looks in both `heddle/` and `heddle-sdk/`
  siblings without being asked when both are checked out; degrades
  gracefully to single-repo with a noted limitation when only one is
  available; explicit workspace-relative path convention; app-level
  siblings (e.g., `baft`) declared out of scope.
- `skills/heddle-orient/SKILL.md` — first step is now workspace
  detection; summary template has separate single-repo and workspace
  variants; `WORKSPACE.md` added to the "read deeper" table.
- `skills/heddle-preflight/SKILL.md` — workspace-aware. Workspace mode
  preflights only changed siblings by default (no wasted work on
  unchanged repos); app-level siblings handled per their own
  `AGENTS.md` (typically `<app> preflight` CLI subcommand) rather than
  guessed; output format gains per-repo blocks plus a workspace
  verdict.
- `skills/heddle-contract-sync/SKILL.md` — short preamble noting the
  skill assumes the workspace sibling layout, with the failure mode
  if `heddle-sdk/` is not checked out.

## [0.1.0] — 2026-05-15

Initial release.

### Added

- **Anchor docs** (`anchors/`):
  - `ECOSYSTEM.md` — repo map and ownership table for the `getheddle/*` family.
  - `PHILOSOPHY.md` — design opinions (solo/SMB orientation,
    privacy by default, local-first, typed contracts everywhere) and
    anti-patterns.
  - `INVARIANTS.md` — pointer to `heddle/docs/DESIGN_INVARIANTS.md` plus
    seven cross-repo invariants (C1–C7) governing the seam between
    repos: schema source of truth, byte-identical subject names,
    statelessness across languages, processor-not-LLM SDK scope,
    transport abstraction, language parity, and
    warp-design-proposes-only.
  - `CONTRACT_MAP.md` — wire-protocol schemas, NATS subjects, queue
    groups, and the workflow for evolving the contract across repos.
- **Skills** (`skills/<name>/SKILL.md`):
  - `/heddle-orient` — fast cross-repo orientation at session start.
  - `/heddle-invariants` — mid-session refresher on non-negotiable rules.
  - `/heddle-new-worker` — scaffold a worker that respects contracts.
  - `/heddle-contract-sync` — verify and update schema sync between
    `heddle` and `heddle-sdk`.
  - `/heddle-preflight` — repo-aware pre-commit verification.
  - `/warp-adr` — write or format an ADR for `warp-design`.
- **Subagents** (`agents/<name>.md`):
  - `heddle-architect` — read-only design consultant; returns
    implementation plans, not code.
  - `heddle-invariant-guard` — reviews diffs for violations of the
    eight framework red lines plus contrib→core import direction.
  - `heddle-contract-reviewer` — cross-repo wire-protocol coherence
    review (Python ↔ JSON Schema ↔ .NET ↔ Swift).
- **`install.sh`** — symlinks `skills/` and `agents/` into a target
  repo's `.claude/` using relative paths so both checkouts can move
  together. Idempotent; leaves repo-local skill/agent files alone.
- **`audits/`** — historical fresh-eyes documentation audits captured
  during the initial buildout (heddle, heddle-sdk, warp-design).

[Unreleased]: https://github.com/getheddle/heddle-workspace/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/getheddle/heddle-workspace/releases/tag/v0.1.0
