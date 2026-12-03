#!/usr/bin/env bash
# Fail-closed PreToolUse hook for Bash: blocks an agent from committing files
# listed in the target repository's `.agents/guarded-paths` (Hooman Method proj.5).
#
# Multi-repo aware: resolves each `git commit` command's own repository root
# (tracking `cd`, subshells, and `git -C`), reads `<repo>/.agents/guarded-paths`
# if present, dry-runs combined `git add`/`git rm`, and inspects staged files,
# `git commit -a`, and commit pathspecs. Repos without `.agents/guarded-paths`
# pass through untouched.
#
# Adapted from capnproto-swift-workspace/.claude/hooks/guard-commit.sh.
# Accident-catcher, not a security boundary. Fail-closed (exit 2) on missing
# python3, malformed JSON, unparseable commit commands, or unresolvable commit
# targets.
set -uo pipefail

command -v python3 >/dev/null 2>&1 || exit 2

input="$(cat)"
[ -n "$input" ] || exit 2

python3 -I - 3<<<"$input" <<'PY' || exit 2
import json
import os
import re
import shlex
import subprocess
import sys

LONG_OPTS_WITH_VALUE = {
    "--message", "--file", "--reuse-message", "--reedit-message", "--author",
    "--date", "--template", "--fixup", "--squash", "--cleanup", "--trailer",
}
SHORT_OPTS_WITH_VALUE = {"m", "F", "C", "c", "t"}
SHELL_PREFIXES = {"if", "then", "elif", "else", "do", "!", "command", "exec", "time", "builtin"}
GIT_DIR_ENVS = {"GIT_DIR", "GIT_WORK_TREE"}

with os.fdopen(3, "r", encoding="utf-8") as fd_in:
    raw = fd_in.read()

data = json.loads(raw)
if not isinstance(data, dict):
    sys.exit(2)
cmd = (data.get("tool_input") or {}).get("command") or ""
if not cmd or "commit" not in cmd:
    sys.exit(0)
cwd = data.get("cwd") or os.getcwd()


def deny(reason: str) -> None:
    print(json.dumps({
        "hookSpecificOutput": {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": reason,
        }
    }))
    sys.exit(0)


def git(repo: str, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", "-c", "core.quotePath=false", "-C", repo, *args],
        capture_output=True,
        text=True,
        check=False,
    )


def toplevel(path: str) -> str | None:
    if not os.path.isdir(path):
        return None
    out = subprocess.run(
        ["git", "-C", path, "rev-parse", "--show-toplevel"],
        capture_output=True,
        text=True,
        check=False,
    )
    return os.path.realpath(out.stdout.strip()) if out.returncode == 0 else None


def glob_to_regex(pattern: str) -> re.Pattern[str]:
    """Translate a guarded-paths glob (including `**` and trailing `/`) to a regex."""
    pat = pattern.lstrip("/")
    while pat.startswith("./"):
        pat = pat[2:]
    if pat.endswith("/"):
        pat += "**"
    i, n = 0, len(pat)
    parts: list[str] = ["^"]
    while i < n:
        ch = pat[i]
        if ch == "*":
            if i + 1 < n and pat[i + 1] == "*":
                if i + 2 < n and pat[i + 2] == "/":
                    parts.append("(?:.*/)?")
                    i += 3
                else:
                    parts.append(".*")
                    i += 2
            else:
                parts.append("[^/]*")
                i += 1
        elif ch == "?":
            parts.append("[^/]")
            i += 1
        else:
            parts.append(re.escape(ch))
            i += 1
    parts.append("$")
    return re.compile("".join(parts))


# Strip heredoc bodies while preserving any trailing commands on the header line.
code = re.sub(
    r"<<-?\s*(['\"]?)(\w+)\1([^\n]*)\n(?:.*?\n)?\s*\2[ \t]*(?=\n|\Z)",
    r"<<HEREDOC\3",
    cmd,
    flags=re.S,
)
lex = shlex.shlex(code, posix=True, punctuation_chars=";&|()\n")
lex.whitespace_split = True
lex.commenters = ""
try:
    tokens = list(lex)
except ValueError:
    sys.exit(2)  # unparseable commit-ish command: fail closed

# Tokenize into commands while preserving `(` / `)` markers for subshell scoping.
events: list[tuple[str, list[str]]] = []
seg: list[str] = []
for tok in tokens:
    if tok in ("(", ")"):
        if seg:
            events.append(("cmd", seg))
            seg = []
        events.append((tok, []))
    elif tok and set(tok) <= set(";&|\n"):
        if seg:
            events.append(("cmd", seg))
            seg = []
    else:
        seg.append(tok)
if seg:
    events.append(("cmd", seg))

here = cwd
dir_stack: list[str] = []
commits: list[tuple[str | None, str, list[str], bool]] = []
stages_by_repo: dict[str, list[tuple[str, list[str] | None, str]]] = {}

for kind, s in events:
    if kind == "(":
        dir_stack.append(here)
        continue
    if kind == ")":
        if dir_stack:
            here = dir_stack.pop()
        continue

    i = 0
    has_git_dir_override = False
    while i < len(s):
        tok = s[i]
        if tok in SHELL_PREFIXES:
            i += 1
            continue
        if tok == "env":
            i += 1
            while i < len(s) and s[i].startswith("-"):
                i += 1
            continue
        m_env = re.match(r"^([A-Za-z_][A-Za-z0-9_]*)=", tok)
        if m_env:
            if m_env.group(1) in GIT_DIR_ENVS:
                has_git_dir_override = True
            i += 1
            continue
        break

    if i >= len(s):
        continue

    if s[i] == "cd":
        j = i + 1
        while j < len(s) and s[j] in ("-P", "-L", "--"):
            if s[j] == "--":
                j += 1
                break
            j += 1
        if j < len(s):
            here = os.path.normpath(os.path.join(here, os.path.expanduser(s[j])))
        continue

    if os.path.basename(s[i]) != "git":
        continue

    i += 1
    where = here
    while i < len(s) and s[i].startswith("-"):
        flag = s[i]
        if flag == "-C" and i + 1 < len(s):
            where = os.path.normpath(os.path.join(where, os.path.expanduser(s[i + 1])))
            i += 2
        elif flag.startswith("-C") and len(flag) > 2:
            where = os.path.normpath(os.path.join(where, os.path.expanduser(flag[2:])))
            i += 1
        elif flag in ("--git-dir", "--work-tree") and i + 1 < len(s):
            has_git_dir_override = True
            i += 2
        elif flag.startswith(("--git-dir=", "--work-tree=")):
            has_git_dir_override = True
            i += 1
        elif flag in ("-c", "--namespace") and i + 1 < len(s):
            i += 2
        else:
            i += 1

    if i >= len(s):
        continue
    sub, args = s[i], s[i + 1:]
    repo_root = toplevel(where)

    if sub == "commit":
        if any(a in ("-h", "--help") for a in args):
            continue
        commits.append((repo_root, where, args, has_git_dir_override))
    elif repo_root and sub in ("add", "rm", "stage"):
        stages_by_repo.setdefault(repo_root, []).append((sub, args, where))
    elif repo_root and (
        sub in ("mv", "update-index")
        or (sub == "apply" and any(a in ("--index", "--cached") for a in args))
        or (sub == "restore" and any(a in ("--staged", "-S") for a in args))
    ):
        stages_by_repo.setdefault(repo_root, []).append((sub, None, where))

if not commits:
    sys.exit(0)

for repo_root, where, args, has_git_dir_override in commits:
    if has_git_dir_override:
        deny(
            "Commit guard: '--git-dir' / '--work-tree' (or GIT_DIR/GIT_WORK_TREE) cannot be "
            "inspected safely by the guard. Run 'git -C <repo> commit' instead."
        )
    if not repo_root:
        sys.exit(2)  # unresolvable target repository on a commit command: fail closed

    guarded_file = os.path.join(repo_root, ".agents", "guarded-paths")
    if not os.path.isfile(guarded_file):
        continue
    with open(guarded_file, encoding="utf-8") as fh:
        globs = [line.split("#", 1)[0].strip() for line in fh]
    matchers = [(g, glob_to_regex(g)) for g in globs if g]
    if not matchers:
        continue

    to_stage: set[str] = set()
    for sub, sargs, swhere in stages_by_repo.get(repo_root, []):
        if sargs is None:
            deny(
                f"Commit guard: this command both stages ('git {sub}') and commits in '{repo_root}'. "
                "Stage in one command and commit in a separate one so the guard can inspect staged paths."
            )
        verb = "rm" if sub == "rm" else "add"
        dry = git(
            swhere, verb, "--dry-run", *[a for a in sargs if a not in ("-q", "--quiet")]
        )
        if dry.returncode != 0:
            deny(
                f"Commit guard: could not dry-run 'git {sub}' to inspect staged paths. "
                "Stage in one command and commit in a separate one."
            )
        for line in dry.stdout.splitlines():
            m = re.match(r"^(?:add|remove|rm) '(.*)'$", line)
            if m:
                # Git outputs repo-root-relative paths for add/rm --dry-run.
                rel = os.path.normpath(m.group(1)).replace(os.sep, "/")
                to_stage.add(rel)

    candidates = set(git(repo_root, "diff", "--cached", "--name-only").stdout.splitlines()) | to_stage
    pathspecs: list[str] = []
    all_flag = False
    j = 0
    while j < len(args):
        a = args[j]
        if a == "--":
            pathspecs.extend(args[j + 1:])
            break
        if a == "--pathspec-from-file" or a.startswith("--pathspec-from-file="):
            deny(
                "Commit guard: '--pathspec-from-file' cannot be verified statically by the guard. "
                "Stage paths explicitly and commit without '--pathspec-from-file'."
            )
        if a in ("-a", "--all"):
            all_flag = True
            j += 1
            continue
        if a in LONG_OPTS_WITH_VALUE:
            j += 2
            continue
        if a.startswith("--"):
            j += 1
            continue
        if a.startswith("-") and len(a) > 1:
            # Walk short-option cluster character by character.
            k = 1
            consumed_next = False
            while k < len(a):
                ch = a[k]
                if ch == "a":
                    all_flag = True
                    k += 1
                elif ch in SHORT_OPTS_WITH_VALUE:
                    if k + 1 < len(a):
                        # Remaining chars are the attached option value (e.g. -am"fix bug").
                        break
                    consumed_next = True
                    break
                elif ch == "u":
                    # -u takes an optional attached mode only, never the next argv.
                    break
                else:
                    k += 1
            j += 2 if consumed_next else 1
            continue
        pathspecs.append(a)
        j += 1

    if all_flag:
        candidates |= set(git(repo_root, "diff", "--name-only").stdout.splitlines())
    if pathspecs:
        has_head = git(repo_root, "rev-parse", "--verify", "HEAD").returncode == 0
        if has_head:
            candidates |= set(git(where, "diff", "--name-only", "HEAD", "--", *pathspecs).stdout.splitlines())
        else:
            candidates |= set(git(where, "diff", "--name-only", "--", *pathspecs).stdout.splitlines())
        candidates |= set(
            git(where, "ls-files", "--full-name", "--others", "--exclude-standard", "--", *pathspecs).stdout.splitlines()
        )
    candidates.discard("")

    for rel in sorted(candidates):
        for raw_glob, regex in matchers:
            if regex.match(rel):
                deny(
                    f"Guarded path (.agents/guarded-paths, pattern '{raw_glob}'): '{rel}' is "
                    "canonical/human-committed only. Draft the change, leave it unstaged "
                    f"(git restore --staged '{rel}'), and hand the patch to the principal (proj.5)."
                )

sys.exit(0)
PY
exit 0
