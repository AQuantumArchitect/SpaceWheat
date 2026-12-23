"""The story shelf: one full save per story beat of a run, outside the autosave ring, listed
on the Save page; the time bar's marks come from the story log.

The first group reads the source. The second runs tests/story_shelf_probe.gd under Godot
(real UI and keys) with its own user directory. The last is a rig lane for the read verb,
skipped with SW_SKIP_LONG=1. Both fail, not skip, when Godot is missing.
"""
import os
import subprocess
import sys

import pytest

from conftest import ROOT, godot_or_fail, read_source

sys.path.insert(0, str(ROOT / "🍄" / "🧪"))


def test_the_shelf_has_one_writer_and_the_rig_reads_it():
    coordinator = read_source("Core/GameState/SaveLoadCoordinator.gd")
    assert coordinator.count("SaveStore.save_story(") == 1
    rig = read_source("🍄/🎛️/rig_listener.gd")
    past_ok = rig.split("const PAST_OK := [", 1)[1].split("\n]", 1)[0]
    assert '"story_shelf"' in past_ok
    assert rig.count("SaveStore.list_story_shelf(") == 1
    assert "SaveStore.save_story" not in rig


@pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1", reason="SW_SKIP_LONG=1: rig lane skipped")
def test_the_rig_reads_this_runs_shelf_in_the_past_too(rig_boot):
    godot_or_fail("story shelf rig lane")
    from hat_keys import Hats
    rig, _proc = rig_boot(prefix="sw_story_shelf_rig_", scenario_id="demos_normal",
                          display_mode="headless", listener_stdout="null",
                          rig_log_profile="quiet", extra_env={"RIG_UNLOCK_ALL": "1"},
                          sentinel_timeout_s=240.0)
    assert rig.run_turn(1, "story_shelf", timeout_s=90)["rows"] == []
    assert rig.run_turn(2, "fire_flag", id="first_harvest", timeout_s=90)["fired"]
    got = rig.run_turn(3, "story_shelf", timeout_s=90)
    rows = {row["beat_id"]: row for row in got["rows"]}
    assert "first_harvest" in rows, got
    assert got["run_id"] and ("/" + got["run_id"] + "/") in rows["first_harvest"]["path"], got
    assert rows["first_harvest"]["title"] and rows["first_harvest"]["clock_s"] >= 0.0, got
    rig.run_turn(4, "time_skip", phrames=100, timeout_s=90)
    turns = [4]

    def run(action, **kw):
        turns[0] += 1
        return rig.run_turn(turns[0], action, timeout_s=90, **kw)

    hats = Hats(run)
    hats.verb(hats.carrier("play_back"), "play_back")
    assert hats.clock()["past"]
    assert run("story_shelf")["rows"] == run("story_shelf")["rows"] != []


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    godot_or_fail("story shelf probe")
    tmp = str(tmp_path_factory.mktemp("sw_story_shelf"))
    env = dict(os.environ, APPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
               SW_PROBE_USER_DIR_PREFIX=tmp, RIG_UNLOCK_ALL="1")
    return subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script",
         "tests/story_shelf_probe.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=400)


def test_each_beat_is_shelved_listed_and_loaded(probe):
    out = probe.stdout
    assert probe.returncode == 0, out[-8000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-8000:]
    assert "Story shelf probe:" in out and ", 0 failed" in out, out[-8000:]
