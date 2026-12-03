#!/usr/bin/env bash
# Fail-closed PreToolUse hook for Edit/Write/MultiEdit/NotebookEdit.
#
# 1. Hard-blocks direct edits to vendored downstream schemas/fixtures in
#    `heddle-sdk/schemas/` (Cross-Repo Invariant C1: `heddle/` is upstream;
#    sync downstream via `python tools/sync_schemas.py --update --upstream ../heddle`).
# 2. Emits a non-blocking stderr reminder when editing upstream wire-protocol
#    sources or SDK codecs to run `/heddle-contract-sync` and consider `/cross-repo-pr`.
#
# Fail-closed: any internal error (jq absent, malformed JSON stdin) exits 2
# (Claude Code treats hook exit 2 as block). Accident-catcher, not a security
# boundary (raw Bash writes bypass Edit/Write hooks).
set -euo pipefail
trap 'exit 2' ERR

command -v jq >/dev/null 2>&1 || exit 2

input="$(cat)"
if ! path="$(printf '%s' "$input" | jq -r '.tool_input.file_path // .tool_input.notebook_path // empty')"; then
    exit 2
fi
[ -n "$path" ] || exit 0

deny() {
    jq -nc --arg reason "$1" \
        '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$reason}}'
    exit 0
}

case "$path" in
    *heddle-sdk/schemas/v1/*|*heddle-sdk/schemas/manifest.json)
        deny "Read-only vendored contract (Invariant C1): '$path' must not be edited directly. Edit upstream in heddle/ and sync via 'python tools/sync_schemas.py --update --upstream ../heddle' (/heddle-contract-sync)."
        ;;
esac

case "$path" in
    *heddle/schemas/v1/*|*heddle/src/heddle/core/envelope.py|*heddle/src/heddle/core/messages.py|*heddle/src/heddle/core/wire_json.py|*heddle-sdk/dotnet/src/Heddle.Sdk/Wire.cs|*heddle-sdk/dotnet/src/Heddle.Sdk/Models.cs|*heddle-sdk/swift/Sources/HeddleActor/Wire.swift|*heddle-sdk/swift/Sources/HeddleActor/Models.swift|*heddle-sdk/jvm/core/src/main/kotlin/heddle/sdk/Wire.kt|*heddle-sdk/jvm/core/src/main/kotlin/heddle/sdk/Models.kt)
        printf 'NOTE: editing a wire-protocol artifact (%s). heddle/ is upstream; heddle-sdk/ vendors. Run /heddle-contract-sync after this edit, and consider /cross-repo-pr.\n' "$path" >&2
        ;;
esac

exit 0
