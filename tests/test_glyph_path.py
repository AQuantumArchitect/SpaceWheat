"""A place is written as a path of icon pairs (docs/GLYPH_LANGUAGE.md section 4).

The game writes it (GlyphLanguage.path) and resolves it (WorldTree.node_for_path);
the reference parser in test_glyph_language.py reads it back.
"""
import json
import subprocess
import sys

from conftest import ROOT, godot_or_fail, read_source
from test_glyph_language import check_path, render_path

sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import spec as S  # noqa: E402

SMOKE = "tests/glyph_path_smoke.gd"


def _rows() -> list:
    return json.loads(read_source("Core/Campaign/campaign.json"))["world_tree"]["nodes"]


def test_the_game_resolves_and_writes_every_authored_place():
    godot_or_fail()
    result = subprocess.run(["godot", "--headless", "--script", SMOKE], cwd=ROOT,
                            capture_output=True, text=True, encoding="utf-8", timeout=300)
    out = result.stdout + result.stderr
    assert result.returncode == 0, out[-3000:]
    assert "Glyph path smoke:" in out and " 0 failed" in out, out[-3000:]
    assert "SCRIPT ERROR" not in out, out[-3000:]
    written = dict(line.split(" ")[1:3] for line in result.stdout.splitlines()
                   if line.startswith("GLYPH_PATH "))
    assert set(written) == {row["name"] for row in _rows()}
    for row in _rows():
        line = written[row["name"]]
        check_path(line)
        assert line == render_path(row["path"]), row["name"]


def test_the_spec_resolves_a_path_to_its_row():
    spec = S.load()
    for row in _rows():
        assert S.node_for_path(spec, row["path"])["name"] == row["name"]
        assert S.place_name(spec, row["path"]) == row["name"]
    assert S.node_for_path(spec, ["🦅/🐇"]) is None
    assert S.place_name(spec, ["🦅/🐇"]) == ""
