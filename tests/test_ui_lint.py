"""tools/ui_lint.py on a canned snapshot: no Godot needed (#250)."""
import json
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools"))
import ui_lint  # noqa: E402

pytest.importorskip("fontTools")  # the tofu rule reads bundled fonts

CANNED = ROOT / "tests" / "fixtures" / "ui_lint_canned.json"


@pytest.fixture(scope="module")
def cfg():
    return ui_lint.load_config()


@pytest.fixture(scope="module")
def findings(cfg):
    snap = json.loads(CANNED.read_text(encoding="utf-8"))
    return ui_lint.lint_snapshot(snap, cfg, ui_lint.bundled_codepoints(cfg))


def test_reports_the_known_overlap(findings):
    ov = [f for f in findings if f["rule"] == "overlap"]
    assert len(ov) == 1
    assert {ov[0]["path"], ov[0]["other"]} == {"/root/AppRoot/PlayerShell/ActionBarLayer/Bar/ChipA", "/root/AppRoot/PlayerShell/ActionBarLayer/Bar/ChipB"}


def test_reports_the_tofu_string(findings):
    tofu = [f for f in findings if f["rule"] == "tofu"]
    assert len(tofu) == 1 and tofu[0]["codepoints"] == ["U+2192"]
    assert tofu[0]["path"] == "/root/AppRoot/PlayerShell/ActionBarLayer/Toast/Msg"


def test_reports_tiny_text_and_nothing_spurious(findings):
    assert [f["rule"] for f in findings if f["rule"] == "tiny_text"] == ["tiny_text"]
    assert {f["rule"] for f in findings} == {"overlap", "tofu", "tiny_text"}


def test_baseline_suppresses_and_requires_reason(findings, cfg):
    c = dict(cfg, baseline=[{"rule": "tofu", "path": "/root/AppRoot/PlayerShell/ActionBarLayer/Toast/*", "reason": "x", "link": "#252"}])
    live, stale = ui_lint.apply_baseline(findings, c)
    assert "tofu" not in {f["rule"] for f in live} and stale == []
    with pytest.raises(ValueError):
        ui_lint.apply_baseline(findings, dict(cfg, baseline=[{"rule": "tofu"}]))


def test_exit_code_and_lint_json(tmp_path, cfg):
    (tmp_path / "canned.json").write_text(CANNED.read_text(encoding="utf-8"), encoding="utf-8")
    assert ui_lint.main(["lint", str(tmp_path)]) == 1
    out = json.loads((tmp_path / "lint.json").read_text(encoding="utf-8"))
    assert {"state", "rule", "path", "rect", "string", "severity"} <= set(out["findings"][0])


def test_golden_compare_flags_perturbation(tmp_path):
    from PIL import Image
    a = Image.new("RGB", (100, 100), (30, 30, 30)); a.save(tmp_path / "a.png")
    b = a.copy(); b.paste((255, 255, 255), (0, 0, 20, 20)); b.save(tmp_path / "b.png")
    assert ui_lint.compare_images(tmp_path / "a.png", tmp_path / "a.png", 8, 0.5)["ok"]
    r = ui_lint.compare_images(tmp_path / "a.png", tmp_path / "b.png", 8, 0.5, tmp_path / "d.png")
    assert not r["ok"] and (tmp_path / "d.png").exists()
