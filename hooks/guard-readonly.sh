#!/usr/bin/env bash
# Fail-closed PreToolUse hook for Edit/Write/MultiEdit/NotebookEdit.
#
# 1. Hard-blocks direct edits to vendored downstream schemas/fixtures under
#    `heddle-sdk/schemas/` (Cross-Repo Invariant C1: `heddle/` is upstream;
#    sync downstream via `python tools/sync_schemas.py --update --upstream ../heddle`).
# 2. Emits a non-blocking stderr reminder when editing upstream wire-protocol
#    sources or SDK codecs to run `/heddle-contract-sync` and consider `/cross-repo-pr`.
#
# Fail-closed: any internal error (jq absent, empty/malformed JSON stdin,
# missing path field) exits 2 (Claude Code treats hook exit 2 as block).
# Accident-catcher, not a security boundary (raw Bash writes bypass Edit/Write hooks).
set -euo pipefail
trap 'exit 2' ERR

command -v jq >/dev/null 2>&1 || exit 2

input="$(cat)"
[ -n "$input" ] || exit 2

# Validate JSON and extract file/notebook path + optional cwd in one jq pass.
if ! path="$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')"; then
    exit 2
fi
[ -n "$path" ] || exit 2
cwd="$(printf '%s' "$input" | jq -r '.cwd // empty')"

# Resolve relative paths against cwd (or PWD) and normalize `.` / `..` / `//`.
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

deny() {
    jq -nc --arg reason "$1" \
        '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$reason}}'
    exit 0
}

case "$norm" in
    */heddle-sdk/schemas/*)
        deny "Read-only vendored contract (Invariant C1): '$norm' must not be edited directly. Edit upstream in heddle/ and sync via 'python tools/sync_schemas.py --update --upstream ../heddle' (/heddle-contract-sync)."
        ;;
    */heddle/schemas/v1/*|*/heddle/src/heddle/core/envelope.py|*/heddle/src/heddle/core/messages.py|*/heddle/src/heddle/core/wire_json.py|*/heddle-sdk/dotnet/src/Heddle.Sdk/Wire.cs|*/heddle-sdk/dotnet/src/Heddle.Sdk/Models.cs|*/heddle-sdk/swift/Sources/HeddleActor/Wire.swift|*/heddle-sdk/swift/Sources/HeddleActor/Models.swift|*/heddle-sdk/jvm/core/src/main/kotlin/heddle/sdk/Wire.kt|*/heddle-sdk/jvm/core/src/main/kotlin/heddle/sdk/Models.kt)
        printf 'NOTE: editing a wire-protocol artifact (%s). heddle/ is upstream; heddle-sdk/ vendors. Run /heddle-contract-sync after this edit, and consider /cross-repo-pr.\n' "$norm" >&2
        ;;
esac

exit 0
