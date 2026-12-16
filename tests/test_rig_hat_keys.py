"""The rig presses by hat and verb name.

`hat_keys` and `hat_table` (🍄/🎛️/rig_listener.gd) report the hat key, verb key,
mode and chord straight from Core/GameState/ToolConfig.gd. The checks here
compare the rig's answer to ToolConfig.gd parsed as text, never to a key typed by
hand, and then drive the Hats helper (🍄/🧪/hat_keys.py) through a fake rig.
"""
import os
import re
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "🍄" / "🧪"))

from hat_keys import Hats  # noqa: E402

TOOLCONFIG = (ROOT / "Core" / "GameState" / "ToolConfig.gd").read_text(encoding="utf-8")


def _hat_keys_from_source():
    block = TOOLCONFIG.split("const HAT_KEY_TO_FRAME", 1)[1].split("}", 1)[0]
    names = dict(re.findall(r"const (FRAME_[A-Z]+) := \"([a-z]+)\"", TOOLCONFIG))
    return {names[f]: k for k, f in re.findall(r'"(\d)": (FRAME_[A-Z]+)', block)}


class FakeRig:
    """Answers the Hats reads from a canned table and records every press."""

    def __init__(self, worn="captain", mode=0):
        self.worn, self.mode, self.sent = worn, mode, []
        self.table = [
            {"hat": "ace", "hat_key": "H1", "modes": [{"mode": "probe"}]},
            {"hat": "druid", "hat_key": "H2", "modes": [{"mode": "a"}, {"mode": "b"}, {"mode": "c"}]},
        ]
        self.verbs = {
            ("ace", "go"): {"verb_key": "Q", "mode_index": 0, "mode_key": "1", "chord": "",
                            "presses": [{"mode_index": 0, "mode_key": "1", "key": "Q", "chord": ""},
                                        {"mode_index": 0, "mode_key": "1", "key": "Q", "chord": "shift"}]},
            ("druid", "spin"): {"verb_key": "E", "mode_index": 0, "mode_key": "1", "chord": "",
                                "presses": [{"mode_index": 0, "mode_key": "1", "key": "E", "chord": ""},
                                            {"mode_index": 2, "mode_key": "3", "key": "E", "chord": ""}]},
        }

    def run(self, action, **kw):
        if action == "hat_table":
            return {"hats": self.table}
        if action == "hat_keys":
            return dict(self.verbs[(kw["hat"], kw["verb"])], ok=True)
        if action == "confirm_state":
            return {"current_frame": self.worn}
        if action == "parity_state":
            return {"mode": self.mode}
        if action == "press_key":
            self.sent.append((kw["key"], kw.get("shift", False)))
            return {}
        raise AssertionError(action)


def test_wear_presses_the_hat_key_only_when_not_worn():
    rig = FakeRig(worn="captain")
    hats = Hats(rig.run)
    assert hats.wear("ace") is True
    assert rig.sent == [("H1", False)]
    rig.worn = "ace"
    assert hats.wear("ace") is False
    assert hats.wear("ace", force=True) is True


def test_verb_presses_in_the_live_mode_when_it_has_the_verb():
    rig = FakeRig(worn="druid", mode=2)
    Hats(rig.run).verb("druid", "spin")
    assert rig.sent == [("e", False)]          # no mode key: the live mode already has it


def test_verb_selects_its_mode_when_the_live_one_lacks_it():
    rig = FakeRig(worn="druid", mode=1)
    Hats(rig.run).verb("druid", "spin")
    assert rig.sent[0] == ("1", False) and rig.sent[1] == ("e", False)


def test_chord_picks_the_shift_press():
    rig = FakeRig(worn="ace")
    Hats(rig.run).verb("ace", "go", chord="shift")
    assert rig.sent == [("q", True)]


def test_unknown_verb_is_an_error_not_a_guess():
    class Bad(FakeRig):
        def run(self, action, **kw):
            if action == "hat_keys":
                return {"ok": False, "error": "unknown_verb"}
            return super().run(action, **kw)
    with pytest.raises(KeyError):
        Hats(Bad().run).keys("ace", "nope")


@pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1", reason="SW_SKIP_LONG=1")
def test_the_rig_reports_what_toolconfig_declares(rig_boot):
    rig, _proc = rig_boot(prefix="sw_hat_keys_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0"}, sentinel_timeout_s=240.0)
    n = [0]

    def run(action, **kw):
        n[0] += 1
        return rig.run_turn(n[0], action, timeout_s=60, **kw)

    hats = Hats(run)
    table = hats.table()
    want = _hat_keys_from_source()
    assert {h["hat"]: h["hat_key"] for h in table} == want
    checked = 0
    for h in table:
        for m in h["modes"]:
            for v in m["verbs"]:
                for verb, chord in ((v["verb"], ""), (v["shift_verb"], "shift"),
                                    (v["ctrl_shift_verb"], "ctrl+shift")):
                    if not verb:
                        continue
                    info = hats.keys(h["hat"], verb)
                    hit = [p for p in info["presses"] if p["mode"] == m["mode"]
                           and p["key"] == v["key"] and p["chord"] == chord]
                    assert hit, (h["hat"], verb, chord, info)
                    assert info["hat_key"] == h["hat_key"]
                    checked += 1
    assert checked > 20
    # The Python mirror used by SpineRecipe (spine_recipe.py) agrees with the rig on every key.
    sys.path.insert(0, str(ROOT / "🍄" / "🧪" / "hive"))
    import spine_recipe as sr
    for (frame, verb, chord), key in sr.VERB_KEYS.items():
        assert any(p["key"] == key and p["chord"] == chord for p in hats.keys(frame, verb)["presses"]), (frame, verb, chord, key)
    assert sr.HAT_FRAME_TO_KEY == want
    # The perturbed walk builds its deviations from the same table.
    import random
    import perturbed_walk as PW
    devs = PW.deviations(random.Random(1), hats)
    assert devs and all(isinstance(k, str) for _n, ks in devs for k, _s in ks)
    with pytest.raises(KeyError):
        hats.keys("ace", "no_such_verb")
    assert run("hat_keys", hat="no_such_hat", verb="x").get("ok") is False
