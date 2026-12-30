"""The hat table after stage 1b, as the owner ruled it.

The table below is the ruling, spelled out once. The game's table is read through
the rig's `hat_table` verb (🍄/🎛️/rig_listener.gd, from Core/GameState/ToolConfig.gd)
and must equal it, for the two hats this stage moves verbs between. The Captain is
the first-frame and default hat; a second press of the worn hat's key returns to
it; no verb sits on two hats.
"""
import json
import os
import sys
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "🍄" / "🧪"))
sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import spec as S  # noqa: E402

from hat_keys import Hats  # noqa: E402

# (hat, mode) -> key -> (plain verb, Shift verb, hold-Shift verb). "" = no verb on that chord.
RULED = {
    ("captain", "tending"): {
        "Q": ("pop", "pop", "reap"),
        "E": ("ascend", "", ""),
        "R": ("chart", "", ""),
        "F": ("attend", "attend", ""),
    },
    ("captain", "shaping"): {"Q": ("cull", "", ""), "E": ("ascend", "", ""), "R": ("inject_icon", "", ""),
                             "F": ("attend", "attend", "")},
    # The Icon hat's Trim and Add Icon rows are gone (Cull and Grow moved to the Captain's
    # shaping mode); its inject mode is Loops, Incorporate and Track.
    ("icon", "inject"): {
        "E": ("inspect_qubit", "inspect_qubit", ""),
        "R": ("incorporate_icon", "", ""),
        "F": ("toggle_berry_track", "toggle_berry_track", ""),
    },
    ("ace", "probe"): {
        "Q": ("play_back", "", ""),
        "E": ("pause", "", ""),
        "R": ("measure", "measure", ""),
        "F": ("play_forward", "", ""),
    },
}
LABELS = {
    ("captain", "tending"): {"Q": "Gather", "E": "Up", "R": "Chart", "F": "Attend"},
    ("captain", "shaping"): {"Q": "Cull", "E": "Up", "R": "Grow", "F": "Attend"},
    ("icon", "inject"): {"E": "Loops", "R": "Incorporate", "F": "Track"},
    ("ace", "probe"): {"Q": "Back", "E": "Pause", "R": "Strike", "F": "Play"},
}


@pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1", reason="SW_SKIP_LONG=1")
def test_the_game_table_is_the_ruled_table(rig_boot):
    rig, _proc = rig_boot(prefix="sw_hat_ruled_", scenario_id="demos_normal",
                          display_mode="headless", allow_resource_injection=False,
                          listener_stdout="null", rig_log_profile="quiet",
                          extra_env={"RIG_UNLOCK_ALL": "0"}, sentinel_timeout_s=240.0)
    n = [0]

    def run(action, **kw):
        n[0] += 1
        return rig.run_turn(n[0], action, timeout_s=60, **kw)

    hats = Hats(run)
    table = {h["hat"]: h for h in hats.table()}

    # 1. The table equals the ruling, hat by hat and mode by mode.
    assert list(table["captain"]["modes"][i]["mode"] for i in range(2)) == ["tending", "shaping"]
    assert len(table["captain"]["modes"]) == 2 and len(table["ace"]["modes"]) == 1
    for (hat, mode), keys in RULED.items():
        got = {m["mode"]: m for m in table[hat]["modes"]}[mode]
        assert {v["key"]: (v["verb"], v["shift_verb"], v["shift_hold_verb"]) for v in got["verbs"]} == keys, (hat, mode)
        assert {v["key"]: v["label"] for v in got["verbs"]} == LABELS[(hat, mode)], (hat, mode)
    # The mode keys: 1 tends, 2 shapes. Hat keys come from one table.
    assert [m["mode_key"] for m in table["captain"]["modes"]] == ["1", "2"]
    assert table["captain"]["hat_key"] == S.hat_keys()["captain"] == "0"
    assert table["ace"]["hat_key"] == S.hat_keys()["ace"] == "9"

    # 2. No verb id sits on two hats.
    seen = {}
    for hat, h in table.items():
        for m in h["modes"]:
            for v in m["verbs"]:
                for verb in (v["verb"], v["shift_verb"], v["shift_hold_verb"]):
                    if verb:
                        assert seen.setdefault(verb, hat) == hat, "%s is on %s and on %s" % (verb, seen[verb], hat)

    # 3. The Captain is worn on the first frame; a second press of the worn hat's key
    #    returns to it, from the Ace and from the Captain itself. (The Captain and the
    #    Ace are both wearable on the first frame; the other hats wait on the story.)
    assert hats.worn() == "captain"
    hats.press(hats.hat_key("ace"), settle=6, kind="nav")
    assert hats.worn() == "ace"
    hats.press(hats.hat_key("ace"), settle=6, kind="nav")
    assert hats.worn() == "captain"
    hats.press(hats.hat_key("captain"), settle=6, kind="nav")
    assert hats.worn() == "captain"

    # 4. campaign.json's hat_gates block names the hat that carries each gate's verb.
    #    A gate whose id is a verb id in the table must sit on the hat that carries it;
    #    a gate built through Build Gate (bell, cnot, swap) must name a hat that
    #    carries build_gate; every named hat must exist in the table.
    gates = json.loads((ROOT / "Core" / "Campaign" / "campaign.json").read_text(encoding="utf-8"))["hat_gates"]
    carried = {}
    for hat, h in table.items():
        for m in h["modes"]:
            for v in m["verbs"]:
                for verb in (v["verb"], v["shift_verb"], v["shift_hold_verb"]):
                    if verb:
                        carried.setdefault(verb, set()).add(hat)
    for gate, hat in gates["gate_hat"].items():
        assert hat in table, (gate, hat)
        if gate in carried:
            assert carried[gate] == {hat}, "gate %s: campaign.json says %s, the table says %s" % (gate, hat, carried[gate])
        elif gate in ("bell", "cnot", "swap"):
            assert hat in carried["build_gate"], (gate, hat)
    for hat in gates["start"] + list(gates["predicate_hat"].values()):
        assert hat in table, hat
