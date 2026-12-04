#!/usr/bin/env bash
# Non-blocking PostToolUse helper for Edit/Write/MultiEdit.
# Auto-fixes ruff issues on Python edits inside any `heddle/src/` or
# `heddle/tests/` tree, reading `.tool_input.file_path` (and `.cwd`) from
# Claude Code's stdin JSON payload (never hardcodes a clone path).
set -euo pipefail

command -v jq >/dev/null 2>&1 || exit 0
command -v uv >/dev/null 2>&1 || exit 0

input="$(cat)"
[ -n "$input" ] || exit 0

path="$(printf '%s' "$input" | jq -r '.tool_input.file_path // empty' 2>/dev/null || true)"
[ -n "$path" ] || exit 0
cwd="$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null || true)"

case "$path" in
    /*) full="$path" ;;
    *)  full="${cwd:-$PWD}/$path" ;;
esac

normalize_path() {
    local IFS='/'
    local -a raw parts=()
    local seg
    read -ra raw <<< "$1"
    for seg in "${raw[@]}"; do
        case "$seg" in
            ''|'.') continue ;;
            '..')
                if (( ${#parts[@]} > 0 )); then
                    unset 'parts[${#parts[@]}-1]'
                    parts=("${parts[@]+"${parts[@]}"}")
                fi
                ;;
            *) parts+=("$seg") ;;
        esac
    done
    local joined="${parts[*]+"${parts[*]}"}"
    printf '/%s' "$joined"
}

norm="$(normalize_path "$full")"

case "$norm" in
    */heddle/src/*.py)
        heddle_root="${norm%/heddle/src/*}/heddle"
        ;;
    */heddle/tests/*.py)
        heddle_root="${norm%/heddle/tests/*}/heddle"
        ;;
    *)
        exit 0
        ;;
esac

if [ -d "$heddle_root" ] && [ -f "$heddle_root/pyproject.toml" ]; then
    (cd "$heddle_root" && uv run ruff check --fix --quiet "$norm" 2>&1 | tail -20 >&2) || true
fi

exit 0
