#!/usr/bin/env bash
# Non-blocking PostToolUse helper for Edit/Write/MultiEdit.
# Auto-fixes ruff issues on Python edits inside any `heddle/src/` or
# `heddle/tests/` tree, reading `.tool_input.file_path` from Claude Code's
# stdin JSON payload (never hardcodes a clone path).
set -euo pipefail

command -v jq >/dev/null 2>&1 || exit 0
command -v uv >/dev/null 2>&1 || exit 0

input="$(cat)"
path="$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null || true)"
[ -n "$path" ] || exit 0

case "$path" in
    *heddle/src/*.py|*heddle/tests/*.py)
        heddle_root="${path%%/src/*}"
        heddle_root="${heddle_root%%/tests/*}"
        if [ -d "$heddle_root" ] && [ -f "$heddle_root/pyproject.toml" ]; then
            (cd "$heddle_root" && uv run ruff check --fix --quiet "$path" 2>&1 | tail -20) || true
        fi
        ;;
esac

exit 0
