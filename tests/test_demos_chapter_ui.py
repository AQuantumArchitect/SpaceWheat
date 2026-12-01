"""Check the illustrated campaign surfaces against the compiled Demos catalog."""
import json
import os
import shutil
import subprocess

import pytest

from conftest import ROOT


def _demos_cases():
    compiled = ROOT / "Core" / "Quests" / "data"
    runtime = json.loads((compiled / "campaign_runtime.json").read_text(encoding="utf-8"))
    flags = json.loads((compiled / "story_flags.json").read_text(encoding="utf-8"))
    demos = next(campaign for campaign in runtime["campaigns"] if campaign["id"] == "demos")
    for act in demos["acts"]:
        for chapter in act["chapters"]:
            chapter_id = chapter["id"]
            beats = [flag for flag in flags if flag["campaign"] == "demos"
                     and flag["chapter"] == chapter_id]
            if chapter_id == "tutorial":
                yield chapter_id, "fresh"
            elif chapter_id == "first_fruits":
                yield chapter_id, "loom_opens"
            elif chapter_id == "empire":
                yield chapter_id, demos["ending"]
            else:
                branch_beats = [flag for flag in beats if flag.get("branch_group")]
                representative = [next((flag for flag in beats if flag.get("arc_quest")), beats[0])]
                for flag in branch_beats or representative:
                    yield chapter_id, flag["id"]


@pytest.mark.skipif(shutil.which("godot") is None, reason="Godot not on PATH")
@pytest.mark.parametrize("chapter,beat", list(_demos_cases()))
def test_demos_chapter_ui_is_earned_and_illustrated(tmp_path, chapter, beat):
    if os.environ.get("SW_SKIP_LONG") == "1" and beat not in ("fresh", "island_free"):
        pytest.skip("The full Demos chapter fixture matrix is opt-in")
    env = {
        **os.environ,
        "APPDATA": str(tmp_path),
        "XDG_DATA_HOME": str(tmp_path),
        "RIG_UNLOCK_ALL": "0",
    }
    run = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--path", str(ROOT),
         "--script", "tests/demos_chapter_ui_smoke.gd", "--", chapter, beat],
        cwd=ROOT,
        env=env,
        capture_output=True,
        encoding="utf-8",
        errors="replace",
        timeout=35,
    )
    assert run.returncode == 0 and "DEMOS CHAPTER UI PASS " + beat in run.stdout, (
        run.stdout + run.stderr
    )
