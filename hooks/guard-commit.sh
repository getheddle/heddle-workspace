#!/usr/bin/env bash
# Fail-closed PreToolUse hook for Bash: blocks an agent from committing files
# listed in the target repository's `.agents/guarded-paths` (Hooman Method proj.5).
#
# Multi-repo aware: resolves each `git commit` command's own repository root
# (tracking `cd` and `git -C`), reads `<repo>/.agents/guarded-paths` if present,
# dry-runs combined `git add`/`git rm`, and inspects staged files, `git commit -a`,
# and commit pathspecs. Repos without `.agents/guarded-paths` are unaffected.
#
# Adapted from capnproto-swift-workspace/.claude/hooks/guard-commit.sh.
# Accident-catcher, not a security boundary. Fail-closed (exit 2) on internal
# errors or unparseable commit commands.
set -uo pipefail

input="$(cat)"
# Fast path: anything that cannot be a commit passes untouched.
grep -q 'commit' <<<"$input" || exit 0
command -v python3 >/dev/null 2>&1 || exit 2

HOOK_INPUT="$input" python3 -I - <<'PY' || exit 2
import json
import os
import re
import shlex
import subprocess
import sys

OPTS_WITH_VALUE = {
    "-m", "--message", "-F", "--file", "-C", "--reuse-message", "-c",
    "--reedit-message", "--author", "--date", "-t", "--template", "--fixup",
    "--squash", "--cleanup", "--trailer", "--pathspec-from-file", "-u",
    "--untracked-files",
}

data = json.loads(os.environ["HOOK_INPUT"])
cmd = (data.get("tool_input") or {}).get("command") or ""
if not cmd:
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


def git(repo: str, *args: str) -> str:
    return subprocess.run(
        ["git", "-C", repo, *args], capture_output=True, text=True, check=False
    ).stdout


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
    """Translate a guarded-paths glob (including `**`) to an anchored regex."""
    i, n = 0, len(pattern)
    parts: list[str] = ["^"]
    while i < n:
        ch = pattern[i]
        if ch == "*":
            if i + 1 < n and pattern[i + 1] == "*":
                if i + 2 < n and pattern[i + 2] == "/":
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


# Strip heredoc bodies so commit text inside heredocs is data, not commands.
code = re.sub(
    r"<<-?\s*(['\"]?)(\w+)\1[^\n]*\n.*?\n\s*\2[ \t]*(?=\n|\Z)",
    "<<HEREDOC",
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

segments: list[list[str]] = []
seg: list[str] = []
for tok in tokens:
    if tok and set(tok) <= set(";&|()\n"):
        if seg:
            segments.append(seg)
        seg = []
    else:
        seg.append(tok)
if seg:
    segments.append(seg)

here = cwd
commits: list[tuple[str, list[str]]] = []
stages_by_repo: dict[str, list[tuple[str, list[str] | None, str]]] = {}

for s in segments:
    i = 0
    while i < len(s) and re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", s[i]):
        i += 1
    if i < len(s) and s[i] == "cd" and i + 1 < len(s):
        here = os.path.normpath(os.path.join(here, os.path.expanduser(s[i + 1])))
        continue
    if i >= len(s) or os.path.basename(s[i]) != "git":
        continue
    i += 1
    where = here
    while i < len(s) and s[i].startswith("-"):
        if s[i] == "-C" and i + 1 < len(s):
            where = os.path.normpath(os.path.join(where, os.path.expanduser(s[i + 1])))
            i += 2
        elif s[i] in ("-c", "--git-dir", "--work-tree", "--namespace") and i + 1 < len(s):
            i += 2
        else:
            i += 1
    if i >= len(s):
        continue
    repo_root = toplevel(where)
    if not repo_root:
        continue
    sub, args = s[i], s[i + 1:]
    if sub == "commit":
        commits.append((repo_root, args))
    elif sub in ("add", "rm", "stage"):
        stages_by_repo.setdefault(repo_root, []).append((sub, args, where))
    elif (
        sub in ("mv", "update-index")
        or (sub == "apply" and any(a in ("--index", "--cached") for a in args))
        or (sub == "restore" and any(a in ("--staged", "-S") for a in args))
    ):
        stages_by_repo.setdefault(repo_root, []).append((sub, None, where))

if not commits:
    sys.exit(0)

for repo_root, args in commits:
    guarded_file = os.path.join(repo_root, ".agents", "guarded-paths")
    if not os.path.isfile(guarded_file):
        continue
    with open(guarded_file, encoding="utf-8") as fh:
        globs = [line.split("#", 1)[0].strip() for line in fh]
    matchers = [(g, glob_to_regex(g)) for g in globs if g]
    if not matchers:
        continue

    to_stage: set[str] = set()
    for sub, sargs, where in stages_by_repo.get(repo_root, []):
        if sargs is None:
            deny(
                f"Commit guard: this command both stages ('git {sub}') and commits in '{repo_root}'. "
                "Stage in one command and commit in a separate one so the guard can inspect staged paths."
            )
        verb = "rm" if sub == "rm" else "add"
        dry = subprocess.run(
            ["git", "-C", where, verb, "--dry-run", *[a for a in sargs if a not in ("-q", "--quiet")]],
            capture_output=True,
            text=True,
            check=False,
        )
        if dry.returncode != 0:
            deny(
                f"Commit guard: could not dry-run 'git {sub}' to inspect staged paths. "
                "Stage in one command and commit in a separate one."
            )
        for line in dry.stdout.splitlines():
            m = re.match(r"^(?:add|remove|rm) '(.*)'$", line)
            if m:
                rel = os.path.relpath(
                    os.path.realpath(os.path.join(where, m.group(1))), repo_root
                ).replace(os.sep, "/")
                to_stage.add(rel)

    candidates = set(git(repo_root, "diff", "--cached", "--name-only").splitlines()) | to_stage
    pathspecs: list[str] = []
    all_flag = False
    j = 0
    while j < len(args):
        a = args[j]
        if a == "--":
            pathspecs.extend(args[j + 1:])
            break
        if a in ("-a", "--all") or (
            re.match(r"^-[A-Za-z]+$", a) and "a" in a[1:] and not a.startswith("-m")
        ):
            all_flag = True
        if a in OPTS_WITH_VALUE:
            j += 2
            continue
        if re.match(r"^-[A-Za-z]*[mFCcte]$", a) and len(a) > 2:
            j += 2
            continue
        if not a.startswith("-"):
            pathspecs.append(a)
        j += 1

    if all_flag:
        candidates |= set(git(repo_root, "diff", "--name-only").splitlines())
    if pathspecs:
        candidates |= set(git(repo_root, "diff", "--name-only", "HEAD", "--", *pathspecs).splitlines())
        candidates |= set(
            git(repo_root, "ls-files", "--others", "--exclude-standard", "--", *pathspecs).splitlines()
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
