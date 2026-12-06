"""World-space farm labels follow the typography scale (#256).

Label3D is not a Control, so UILayoutManager.apply_text_scale never reached the
portal / faction captions; at 1280x720 they rendered ~7 px tall. They now use one
readable base and multiply by get_text_scale() (2.2 on touch / phone viewports).
Drives the real QuantumField3D headless; skips when godot is not on PATH.
"""
import json
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
PROBE = ROOT / "tests" / "field_label_scale_probe.gd"
# Em height in screen px at 1280x720. The pre-change label measured ~7 px;
# slot letters ~21 px. Floor chosen between them, well clear of the old size.
MIN_DESKTOP_PX = 14.0


@pytest.fixture(scope="module")
def probe():
    if shutil.which("godot") is None:
        pytest.skip("godot not on PATH")
    proc = subprocess.run(["godot", "--headless", "--script", str(PROBE)],
                          cwd=ROOT, capture_output=True, text=True, timeout=300)
    line = next((l for l in proc.stdout.splitlines() if l.startswith('{"desktop_')), None)
    assert line, f"probe emitted no JSON.\n{proc.stdout}\n{proc.stderr}"
    return json.loads(line)


def test_desktop_label_is_readable(probe):
    assert probe["desktop_scale"] == 1.0
    assert probe["desktop_px"] >= MIN_DESKTOP_PX
    assert probe["desktop_px"] <= probe["slot_px"] * 1.1  # same neighbourhood as slot letters


def test_touch_scale_multiplies_desktop_base(probe):
    assert probe["touch_scale"] == 2.2
    assert probe["touch_px"] == pytest.approx(probe["desktop_px"] * 2.2, rel=1e-3)
    # a label already on the field is restyled when the scale changes
    # the caption drops further with the larger text so it stays clear of its orb
    assert probe["touch_drop"] < probe["desktop_drop"] < 0


def test_source_uses_one_base_and_no_stale_sizes():
    src = (ROOT / "Core/Visualization/QuantumField3D.gd").read_text(encoding="utf-8")
    fc = (ROOT / "Core/Visualization/CognifoldForecastField.gd").read_text(encoding="utf-8")
    assert "lbl.font_size = 34" not in src
    assert "label.font_size = 44" not in fc
    assert "set_text_scale" in (ROOT / "UI/PlayerShell.gd").read_text(encoding="utf-8")
