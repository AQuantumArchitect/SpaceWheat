"""tools/mergeglyph: read a merge in the glyph language. Temp repos, no special history."""
import os
import subprocess
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
from tools.mergeglyph import run  # noqa: E402

def _git_can_merge_tree():
    p = subprocess.run(["git", "merge-tree", "-h"], capture_output=True, text=True, encoding="utf-8")
    return "write-tree" in (p.stdout + p.stderr)


pytestmark = pytest.mark.skipif(not _git_can_merge_tree(), reason="git too old for merge-tree --write-tree")

ENV = {**os.environ, "GIT_AUTHOR_NAME": "test", "GIT_COMMITTER_NAME": "test",
       "GIT_AUTHOR_EMAIL": "test@example.invalid", "GIT_COMMITTER_EMAIL": "test@example.invalid"}


def git(repo, *args):
    p = subprocess.run(["git", "-c", "commit.gpgsign=false", *args], cwd=repo, env=ENV,
                       capture_output=True, text=True, encoding="utf-8")
    assert p.returncode == 0, p.stderr
    return p.stdout.strip()


def commit(repo, files, msg):
    for name, text in files.items():
        p = Path(repo) / name
        p.parent.mkdir(parents=True, exist_ok=True)
        if text is None:
            p.unlink()
        else:
            p.write_text(text, encoding="utf-8", newline="\n")
    git(repo, "add", "--all", "--", *files)
    git(repo, "commit", "-q", "-m", msg)


@pytest.fixture
def repo(tmp_path):
    git(tmp_path, "init", "-q", "-b", "main")
    git(tmp_path, "config", "user.name", "test")
    git(tmp_path, "config", "user.email", "test@example.invalid")
    return tmp_path


def speak(repo, capsys, *args):
    rc = run(["--repo", str(repo), *args])
    return rc, capsys.readouterr().out


def test_squash_merged_branch_is_identical_to_main(repo, capsys):
    commit(repo, {"src/a.py": "x = 1\n", "tests/test_a.py": "def test_a():\n    assert True\n"}, "base")
    git(repo, "checkout", "-q", "-b", "feat")
    commit(repo, {"src/a.py": "x = 2\n"}, "feat work")
    git(repo, "checkout", "-q", "main")
    git(repo, "merge", "--squash", "feat")
    git(repo, "commit", "-q", "-m", "squash feat")
    commit(repo, {"docs/later.md": "later\n"}, "main moves on")
    rc, out = speak(repo, capsys, "feat", "main")
    assert rc == 0
    assert "🟰 main  tree identical, 0 files" in out.splitlines()[0]
    assert "adds history only" in out
    assert "⌢" not in out


def test_clean_disjoint_merge_has_no_knots(repo, capsys):
    commit(repo, {"base.txt": "b\n"}, "base")
    git(repo, "checkout", "-q", "-b", "left")
    commit(repo, {"left.txt": "l\n"}, "left")
    git(repo, "checkout", "-q", "main")
    commit(repo, {"right.txt": "r\n"}, "right")
    rc, out = speak(repo, capsys, "left", "main")
    assert rc == 0
    assert "⚠ neither parent" in out
    assert "⌢" not in out and "causes" not in out


def _conflicting(repo):
    commit(repo, {"x.txt": "1\n", "y.txt": "1\n", "z.txt": "1\n"}, "base")
    git(repo, "checkout", "-q", "-b", "left")
    commit(repo, {"x.txt": "L\n", "y.txt": "L\n"}, "#7 left touches x and y")
    commit(repo, {"z.txt": "L\n"}, "#9 left touches z")
    git(repo, "checkout", "-q", "main")
    commit(repo, {"x.txt": "R\n", "y.txt": "R\n"}, "#7 right touches x and y")
    commit(repo, {"z.txt": "R\n"}, "#11 right touches z")


def test_conflicts_citing_one_issue_tie_into_one_knot(repo, capsys):
    _conflicting(repo)
    rc, out = speak(repo, capsys, "left", "main")
    knots = [l for l in out.splitlines() if "⌢" in l or "|z⟩" in l]
    assert rc == 0
    assert len(knots) == 2
    xy = [l for l in knots if "|x⌢y⟩" in l]
    assert len(xy) == 1 and "#7" in xy[0]
    z = [l for l in knots if "|z⟩" in l]
    assert len(z) == 1 and "#7" not in z[0]


LOST = "def test_gone():\n    assert 'src/alpha.py'\n\n\ndef test_stay():\n    assert True\n"


def _lost_test(repo, replacement):
    commit(repo, {"src/alpha.py": "a = 1\n", "tests/test_one.py": LOST}, "base")
    git(repo, "checkout", "-q", "-b", "left")
    commit(repo, {"src/other.py": "o = 1\n"}, "left")
    git(repo, "checkout", "-q", "main")
    files = {"tests/test_one.py": "def test_stay():\n    assert True\n"}
    if replacement:
        files["tests/test_two.py"] = "def test_alpha_new():\n    assert 'src/alpha.py'\n"
    commit(repo, files, "main drops test_gone")


def test_removed_test_with_no_replacement_is_dark(repo, capsys):
    _lost_test(repo, replacement=False)
    rc, out = speak(repo, capsys, "left", "main")
    assert rc == 1
    assert "⟨test_gone|  ✅₁ ?₂ → ?  " in out
    assert "?~" not in out


def test_removed_test_replaced_by_one_naming_the_same_source_is_not_dark(repo, capsys):
    _lost_test(repo, replacement=True)
    rc, out = speak(repo, capsys, "left", "main")
    assert rc == 0
    assert "⟨test_gone|  ✅₁ ?₂ → ?~" in out
    assert "test_two.py::test_alpha_new" in out


def test_bad_ref_is_a_usage_error(repo, capsys):
    commit(repo, {"a.txt": "a\n"}, "base")
    rc, _ = speak(repo, capsys, "nope", "main")
    assert rc == 2


def test_pr231_join_is_a_no_op_when_the_history_is_here(capsys):
    shas = ["0cae856d", "d1facf57", "d7245e6d", "62ac524f"]
    for s in shas:
        if subprocess.run(["git", "cat-file", "-e", s], cwd=ROOT, capture_output=True).returncode != 0:
            pytest.skip("PR 231 commits not in this clone")
    rc = run(["--repo", str(ROOT), "d1facf57", "d7245e6d", "--merge", "62ac524f",
              "--names", "playtest", "main"])
    first = capsys.readouterr().out.splitlines()[0]
    assert "🟰 main  tree identical, 0 files" in first
