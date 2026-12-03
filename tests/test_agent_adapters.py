"""Tests for agent discovery adapter installation."""

from __future__ import annotations

import os
import subprocess
from pathlib import Path

from heddle_workspace import agent_adapters


def test_install_links_claude_and_codex_adapters(tmp_path: Path) -> None:
    workspace = tmp_path / "workspace"
    codex_home = tmp_path / "codex"
    workspace.mkdir()
    (workspace / "AGENTS.md").write_text("# Agent instructions\n")

    results = agent_adapters.install(workspace, codex_home=codex_home)

    assert any(r.action == "linked" for r in results)
    assert (workspace / ".claude" / "skills" / "heddle-orient").is_symlink()
    assert (workspace / ".claude" / "agents" / "heddle-architect.md").is_symlink()
    assert (codex_home / "skills" / "heddle" / "heddle-orient").is_symlink()
    assert (workspace / ".agents" / "skills" / "heddle-orient").is_symlink()
    assert (workspace / ".cline" / "skills" / "heddle-orient").is_symlink()
    assert (workspace / ".cline" / "agents" / "heddle-architect.md").is_symlink()
    assert (workspace / ".devin" / "skills" / "heddle-orient").is_symlink()
    assert (workspace / ".qwen" / "skills" / "heddle-orient").is_symlink()
    assert (workspace / ".windsurf" / "skills" / "heddle-orient").is_symlink()
    assert not (workspace / "references").exists()
    assert not (workspace / ".claude" / "skills" / "hooman-assistant").exists()
    assert (workspace / "GEMINI.md").is_symlink()
    assert (workspace / "QWEN.md").is_symlink()
    assert (workspace / ".rules").is_symlink()
    assert (workspace / ".github" / "copilot-instructions.md").is_symlink()
    assert (workspace / ".cursor" / "rules" / "heddle-workspace.mdc").is_file()
    assert (workspace / ".windsurf" / "rules" / "heddle-workspace.md").is_file()
    assert (workspace / ".cline" / "rules" / "heddle-workspace.md").is_file()
    assert (workspace / ".aider.conf.yml").is_file()

    toolkit = agent_adapters.toolkit_root()
    assert (
        workspace / ".claude" / "skills" / "heddle-orient"
    ).resolve() == (toolkit / "skills" / "heddle-orient").resolve()
    assert (
        codex_home / "skills" / "heddle" / "heddle-preflight"
    ).resolve() == (toolkit / "skills" / "heddle-preflight").resolve()
    assert (workspace / "GEMINI.md").resolve() == (workspace / "AGENTS.md").resolve()
    assert (
        "Use `AGENTS.md` as the canonical workspace instructions"
        in (workspace / ".cursor" / "rules" / "heddle-workspace.mdc").read_text()
    )
    assert "read:\n  - AGENTS.md\n" in (workspace / ".aider.conf.yml").read_text()


def test_install_is_idempotent(tmp_path: Path) -> None:
    workspace = tmp_path / "workspace"
    codex_home = tmp_path / "codex"
    workspace.mkdir()
    (workspace / "AGENTS.md").write_text("# Agent instructions\n")

    agent_adapters.install(workspace, codex_home=codex_home)
    second = agent_adapters.install(workspace, codex_home=codex_home)

    assert second
    assert {r.action for r in second} == {"ok"}


def test_install_skips_non_symlink_user_files(tmp_path: Path) -> None:
    workspace = tmp_path / "workspace"
    codex_home = tmp_path / "codex"
    local_skill = workspace / ".claude" / "skills" / "heddle-orient"
    local_skill.mkdir(parents=True)
    (workspace / "AGENTS.md").write_text("# Agent instructions\n")
    (local_skill / "SKILL.md").write_text("local copy\n")

    results = agent_adapters.install(workspace, codex_home=codex_home)

    skipped = [r for r in results if r.path == local_skill]
    assert skipped
    assert skipped[0].action == "skipped"
    assert not local_skill.is_symlink()
    assert (local_skill / "SKILL.md").read_text() == "local copy\n"


def test_index_docs_are_not_installed_as_claude_agents(tmp_path: Path) -> None:
    workspace = tmp_path / "workspace"
    codex_home = tmp_path / "codex"
    workspace.mkdir()
    (workspace / "AGENTS.md").write_text("# Agent instructions\n")

    agent_adapters.install(workspace, codex_home=codex_home)

    assert not (workspace / ".claude" / "agents" / "INDEX.md").exists()


def test_install_agent_adapters_shim_accepts_no_extra_args(tmp_path: Path) -> None:
    workspace = tmp_path / "workspace"
    codex_home = tmp_path / "codex"
    workspace.mkdir()
    (workspace / "AGENTS.md").write_text("# Agent instructions\n")

    env = os.environ.copy()
    env["CODEX_HOME"] = str(codex_home)
    script = agent_adapters.toolkit_root() / "bin" / "install-agent-adapters"

    subprocess.run(
        [str(script), "--workspace", str(workspace)],
        capture_output=True,
        env=env,
        text=True,
        check=True,
    )

    assert (workspace / ".agents" / "skills" / "heddle-orient").is_symlink()
    assert (codex_home / "skills" / "heddle" / "heddle-orient").is_symlink()


def test_install_prunes_retired_v08_symlinks_but_keeps_real_dirs(tmp_path: Path) -> None:
    workspace = tmp_path / "workspace"
    codex_home = tmp_path / "codex"
    workspace.mkdir()
    (workspace / "AGENTS.md").write_text("# Agent instructions\n")

    # Simulate retired v0.8.1 symlinks pointing into the now-deleted toolkit paths.
    (workspace / "references").symlink_to("heddle-workspace/references")
    for rel in (
        ".claude/skills/hooman-assistant",
        ".windsurf/skills/hooman-assistant",
    ):
        link = workspace / rel
        link.parent.mkdir(parents=True, exist_ok=True)
        link.symlink_to("../../heddle-workspace/skills/hooman-assistant")
    codex_link = codex_home / "skills" / "heddle" / "hooman-assistant"
    codex_link.parent.mkdir(parents=True, exist_ok=True)
    codex_link.symlink_to("/nonexistent/heddle-workspace/skills/hooman-assistant")

    # A real (non-symlink) user-owned directory must never be deleted.
    real_dir = workspace / ".agents" / "skills" / "hooman-assistant"
    real_dir.mkdir(parents=True)
    (real_dir / "SKILL.md").write_text("user-owned\n")

    results = agent_adapters.install(workspace, codex_home=codex_home)

    removed_paths = {r.path for r in results if r.action == "removed"}
    assert (workspace / "references") in removed_paths
    assert (workspace / ".claude" / "skills" / "hooman-assistant") in removed_paths
    assert (workspace / ".windsurf" / "skills" / "hooman-assistant") in removed_paths
    assert codex_link in removed_paths
    assert not (workspace / "references").is_symlink()
    assert not (workspace / ".claude" / "skills" / "hooman-assistant").is_symlink()
    assert not (workspace / ".windsurf" / "skills" / "hooman-assistant").is_symlink()
    assert not codex_link.is_symlink()
    assert (real_dir / "SKILL.md").read_text() == "user-owned\n"
