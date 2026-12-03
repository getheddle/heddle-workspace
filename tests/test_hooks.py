"""Tests for Heddle-family Claude Code hooks (`hooks/*.sh` and `install.sh --hooks`)."""

from __future__ import annotations

import json
import subprocess
from pathlib import Path

TOOLKIT = Path(__file__).resolve().parents[1]
HOOKS_DIR = TOOLKIT / "hooks"


def _run_hook(script: str, payload: str | dict, cwd: Path | None = None) -> subprocess.CompletedProcess[str]:
    text = payload if isinstance(payload, str) else json.dumps(payload)
    return subprocess.run(
        ["bash", str(HOOKS_DIR / script)],
        input=text,
        capture_output=True,
        text=True,
        cwd=cwd,
        check=False,
    )


def _git(repo: Path, *args: str) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        ["git", "-C", str(repo), *args],
        capture_output=True,
        text=True,
        check=True,
    )


def _init_repo(repo: Path, files: dict[str, str]) -> None:
    repo.mkdir(parents=True, exist_ok=True)
    _git(repo, "init", "-q", "-b", "main")
    _git(repo, "config", "user.email", "test@example.com")
    _git(repo, "config", "user.name", "Test")
    for rel, content in files.items():
        p = repo / rel
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(content)
    _git(repo, "add", "-A")
    _git(repo, "commit", "-q", "-m", "init")


# --- guard-readonly.sh ---


def test_guard_readonly_blocks_vendored_sdk_schemas() -> None:
    for path in (
        "/ws/heddle-sdk/schemas/v1/task_message.schema.json",
        "/ws/heddle-sdk/schemas/v1/fixtures/valid_task.json",
        "/ws/heddle-sdk/schemas/manifest.json",
    ):
        res = _run_hook("guard-readonly.sh", {"tool_input": {"file_path": path}})
        assert res.returncode == 0
        out = json.loads(res.stdout)
        assert out["hookSpecificOutput"]["permissionDecision"] == "deny"
        assert "sync_schemas.py" in out["hookSpecificOutput"]["permissionDecisionReason"]


def test_guard_readonly_warns_nonblocking_on_wire_sources() -> None:
    for path in (
        "/ws/heddle/schemas/v1/task_message.schema.json",
        "/ws/heddle/src/heddle/core/envelope.py",
        "/ws/heddle-sdk/swift/Sources/HeddleActor/Wire.swift",
    ):
        res = _run_hook("guard-readonly.sh", {"tool_input": {"file_path": path}})
        assert res.returncode == 0
        assert res.stdout == ""
        assert "/heddle-contract-sync" in res.stderr


def test_guard_readonly_allows_ordinary_files_silently() -> None:
    res = _run_hook(
        "guard-readonly.sh",
        {"tool_input": {"file_path": "/ws/heddle/README.md"}},
    )
    assert res.returncode == 0
    assert res.stdout == ""
    assert res.stderr == ""


def test_guard_readonly_fails_closed_on_malformed_json() -> None:
    res = _run_hook("guard-readonly.sh", "{not valid json")
    assert res.returncode == 2


# --- guard-commit.sh ---


def test_guard_commit_blocks_staged_guarded_path(tmp_path: Path) -> None:
    repo = tmp_path / "repo"
    _init_repo(
        repo,
        {
            ".agents/guarded-paths": "AGENTS.md\nanchors/*\n",
            "AGENTS.md": "v1\n",
            "notes.md": "v1\n",
        },
    )
    (repo / "AGENTS.md").write_text("v2\n")
    _git(repo, "add", "AGENTS.md")

    res = _run_hook(
        "guard-commit.sh",
        {"cwd": str(repo), "tool_input": {"command": 'git commit -m "update"'}},
    )
    assert res.returncode == 0
    out = json.loads(res.stdout)
    assert out["hookSpecificOutput"]["permissionDecision"] == "deny"
    assert "AGENTS.md" in out["hookSpecificOutput"]["permissionDecisionReason"]


def test_guard_commit_blocks_combined_add_and_commit(tmp_path: Path) -> None:
    repo = tmp_path / "repo"
    _init_repo(
        repo,
        {
            ".agents/guarded-paths": "AGENTS.md\nanchors/*\n",
            "anchors/INVARIANTS.md": "v1\n",
        },
    )
    (repo / "anchors/INVARIANTS.md").write_text("v2\n")

    res = _run_hook(
        "guard-commit.sh",
        {
            "cwd": str(repo),
            "tool_input": {
                "command": 'git add anchors/INVARIANTS.md && git commit -m "edit anchor"'
            },
        },
    )
    assert res.returncode == 0
    out = json.loads(res.stdout)
    assert out["hookSpecificOutput"]["permissionDecision"] == "deny"
    assert "anchors/INVARIANTS.md" in out["hookSpecificOutput"]["permissionDecisionReason"]


def test_guard_commit_blocks_commit_all_flag(tmp_path: Path) -> None:
    repo = tmp_path / "repo"
    _init_repo(
        repo,
        {
            ".agents/guarded-paths": "AGENTS.md\n",
            "AGENTS.md": "v1\n",
        },
    )
    (repo / "AGENTS.md").write_text("v2\n")

    res = _run_hook(
        "guard-commit.sh",
        {"cwd": str(repo), "tool_input": {"command": 'git commit -am "edit"'}},
    )
    assert res.returncode == 0
    out = json.loads(res.stdout)
    assert out["hookSpecificOutput"]["permissionDecision"] == "deny"


def test_guard_commit_respects_target_repo_via_git_C(tmp_path: Path) -> None:
    outer = tmp_path / "workspace"
    inner = outer / "heddle-workspace"
    _init_repo(outer, {"README.md": "outer\n"})
    _init_repo(
        inner,
        {
            ".agents/guarded-paths": "AGENTS.md\n",
            "AGENTS.md": "v1\n",
        },
    )
    (inner / "AGENTS.md").write_text("v2\n")
    _git(inner, "add", "AGENTS.md")

    res = _run_hook(
        "guard-commit.sh",
        {
            "cwd": str(outer),
            "tool_input": {"command": 'git -C heddle-workspace commit -m "edit"'},
        },
    )
    assert res.returncode == 0
    out = json.loads(res.stdout)
    assert out["hookSpecificOutput"]["permissionDecision"] == "deny"
    assert "AGENTS.md" in out["hookSpecificOutput"]["permissionDecisionReason"]


def test_guard_commit_allows_unguarded_file_and_unguarded_repo(tmp_path: Path) -> None:
    repo = tmp_path / "repo"
    _init_repo(
        repo,
        {
            ".agents/guarded-paths": "AGENTS.md\n",
            "AGENTS.md": "v1\n",
            "src.py": "v1\n",
        },
    )
    (repo / "src.py").write_text("v2\n")
    _git(repo, "add", "src.py")

    res = _run_hook(
        "guard-commit.sh",
        {"cwd": str(repo), "tool_input": {"command": 'git commit -m "code"'}},
    )
    assert res.returncode == 0
    assert res.stdout == ""

    plain = tmp_path / "plain"
    _init_repo(plain, {"AGENTS.md": "v1\n"})
    (plain / "AGENTS.md").write_text("v2\n")
    _git(plain, "add", "AGENTS.md")
    res2 = _run_hook(
        "guard-commit.sh",
        {"cwd": str(plain), "tool_input": {"command": 'git commit -m "ok"'}},
    )
    assert res2.returncode == 0
    assert res2.stdout == ""


def test_guard_commit_ignores_heredoc_body_text(tmp_path: Path) -> None:
    repo = tmp_path / "repo"
    _init_repo(repo, {".agents/guarded-paths": "AGENTS.md\n", "AGENTS.md": "v1\n"})
    (repo / "AGENTS.md").write_text("v2\n")
    _git(repo, "add", "AGENTS.md")

    cmd = "cat <<'EOF'\ngit commit -m 'not actually committing'\nEOF"
    res = _run_hook("guard-commit.sh", {"cwd": str(repo), "tool_input": {"command": cmd}})
    assert res.returncode == 0
    assert res.stdout == ""


def test_guard_commit_fails_closed_on_unbalanced_quotes(tmp_path: Path) -> None:
    res = _run_hook(
        "guard-commit.sh",
        {"cwd": str(tmp_path), "tool_input": {"command": 'git commit -m "unterminated'}},
    )
    assert res.returncode == 2


# --- post-edit-ruff.sh ---


def test_post_edit_ruff_ignores_non_heddle_paths() -> None:
    res = _run_hook(
        "post-edit-ruff.sh",
        {"tool_input": {"file_path": "/ws/other-repo/foo.py"}},
    )
    assert res.returncode == 0
    assert res.stdout == ""


# --- install.sh --hooks ---


def test_install_sh_hooks_symlinks_scripts_and_copies_settings(tmp_path: Path) -> None:
    target = tmp_path / "target"
    target.mkdir()

    subprocess.run(
        ["bash", str(TOOLKIT / "install.sh"), "--hooks", str(target)],
        check=True,
        capture_output=True,
        text=True,
    )

    for script in ("guard-readonly.sh", "guard-commit.sh", "post-edit-ruff.sh"):
        dst = target / ".claude" / "hooks" / script
        assert dst.is_symlink()
        assert dst.resolve() == (HOOKS_DIR / script).resolve()
    settings = target / ".claude" / "settings.json"
    assert settings.is_file()
    parsed = json.loads(settings.read_text())
    assert "hooks" in parsed
