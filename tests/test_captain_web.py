"""The Demos has one root. Test the data and then walk it with real keys."""
import json
from itertools import count
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WEB = json.loads((ROOT / "Core/Biomes/data/chart_routes.json").read_text(encoding="utf-8"))


def test_every_authored_address_has_one_parent_and_a_real_seat():
    from tools.campaign.validate import boot_pairs, load_world
    factions, biomes, _ = load_world()
    home = WEB["home"]
    seen = {row["target"] for row in home}
    assert len(seen) == len(home) == 5
    assert home[0]["target"] == "TheDemos"
    pending = list(seen)
    while pending:
        place = pending.pop()
        axes = boot_pairs(biomes, factions, place)
        assert 1 <= len(axes) <= 6, place
        for key, row in WEB["routes"].get(place, {}).items():
            seat = int(key)
            assert 0 <= seat < 6
            assert axes[seat] == (row["pole_0"], row["pole_1"]), (place, key)
            assert row["target"] not in seen
            seen.add(row["target"])
            pending.append(row["target"])
    assert seen == set(biomes) - {"_orphan_lindblads"}


def test_open_world_by_keyboard(rig_boot, tmp_path):
    rig, _ = rig_boot(scenario_id="demos_normal", allow_resource_injection=False,
                      listener_log_path=tmp_path / "web.log",
                      extra_env={"RIG_UNLOCK_ALL": "0", "RIG_MOUNT_FIELD": "1"})
    turns = count(1)

    def turn(action, **kwargs):
        answer = rig.run_turn(next(turns), action, timeout_s=45, **kwargs)
        assert answer["ok"], answer
        return answer

    def walk(keys):
        for key in keys:
            turn("press_key", key=key, settle_frames=8)
        state = turn("biome_slots")
        assert [r["biome"] for r in state["slots"]][:5] == [r["target"] for r in WEB["home"]]
        return state["active"]

    assert walk("t") == "TheDemos"
    assert walk("hr") == "Village"
    assert walk("gr") == "Woodlot"
    assert walk("gr") == "ShrineOfAshes"
    assert walk("ee") == "Village"
    assert walk("hr") == "FreshwaterSpring"
    assert walk("ohrhr") == "NullingChamber"
    assert walk("egr") == "ZenoLatch"
    # The shepherd's two bowls. Back out of the Apiary and take the other road.
    assert walk("igr") == "Apiary"
    assert walk("ejr") == "Reality Midwives"
    # The very same word Raptor has different destinations on the two levels.
    assert walk("tjr") == "StarterForest"
    assert walk("hr") == "Swift Herd"
    assert walk("e") == "StarterForest"
    # The Provost takes the same two turns in opposite orders from the mill.
    assert walk("ygrhr") == "Wildwood"
    assert walk("yhrgr") == "HearthKeepers"
    assert walk("u") == "StarterForest"
    child = walk("tgr")
    assert child.startswith("FX_")
    assert walk("e") == "TheDemos"
    assert walk("gr") == child
    assert walk("tp") == "TheDemos"
    log = (tmp_path / "web.log").read_text(encoding="utf-8", errors="replace")
    assert "Invalid metadata identifier" not in log
    assert "SCRIPT ERROR" not in log
    assert "zero Lindblad operators built" not in log

    # A quiet historical read may never arm a second live strike.
    turn("press_key", key="g")
    turn("press_key", key="f", settle_frames=20)
    turn("press_key", key="8")
    turn("press_key", key="e")
    assert turn("parity_state")["paused"]
    turn("press_key", key="f", settle_frames=8)
    assert not turn("parity_state")["paused"]
    turn("press_key", key="q", settle_frames=3)
    turn("press_key", key="e")
    assert turn("parity_state")["paused"]
    before = turn("terminal_state")["terminals"]
    turn("press_key", key="r")
    assert turn("terminal_state")["terminals"] == before
    turn("press_key", key="f", settle_frames=80)
    assert not turn("parity_state")["paused"]
