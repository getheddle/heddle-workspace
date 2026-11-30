"""Tests for `workspace doctor` manifest and .gitignore verification."""

from __future__ import annotations

import argparse
from pathlib import Path

from heddle_workspace import doctor, manifest


def _init_manifest(root: Path) -> None:
    m = manifest.Manifest(name="ws", umbrella_remote=None, description=None, repos=[])
    manifest.save(root, m)
    (root / ".gitignore").write_text(manifest.render_gitignore(m))


def test_doctor_clean_when_gitignore_in_sync(tmp_path: Path, capsys) -> None:
    root = tmp_path / "workspace"
    root.mkdir()
    _init_manifest(root)

    exit_code = doctor.run(argparse.Namespace(cwd=root))

    out = capsys.readouterr().out
    assert exit_code == 0
    assert "doctor: clean." in out


def test_doctor_flags_gitignore_drift(tmp_path: Path, capsys) -> None:
    root = tmp_path / "workspace"
    root.mkdir()
    _init_manifest(root)
    (root / ".gitignore").write_text("# hand-edited\n")

    exit_code = doctor.run(argparse.Namespace(cwd=root))

    out = capsys.readouterr().out
    assert exit_code == 1
    assert ".gitignore drift" in out
