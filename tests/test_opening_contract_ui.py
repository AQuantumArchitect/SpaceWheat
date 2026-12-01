"""The sealed Millwright lesson follows the same trade through the native UI."""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "🍄" / "🧪"))
from honest_opening import HonestDrive  # noqa: E402


def test_sealed_millwright_contract_keeps_its_story_and_terms_after_reload(rig_boot):
    rig, _proc = rig_boot(
        prefix="sw_contract_ui_",
        scenario_id="demos_normal",
        allow_resource_injection=False,
        listener_stdout="null",
        rig_log_profile="quiet",
        extra_env={"RIG_UNLOCK_ALL": "0", "RIG_QUEUE_POLL_MS": "60", "SW_DISABLE_LOOKAHEAD": "1"},
    )
    drive = HonestDrive(rig)

    def keys(*names):
        for name in names:
            drive.press(name, settle=12)

    def see(text):
        assert any(text in line for line in drive.lines()), drive.lines()

    assert drive.follow_objective(lambda: drive.past("core_loop"), timeout=60) is None
    keys("x", "y", "g")
    see("Sign lesson [R] · 🌾×2 → 🍞×3")
    keys("r")
    see("A Kept Contract · Lesson signed")
    keys("escape", "c", "y")
    market = drive.screen_rows()["G"]
    assert "A Kept Contract" in market
    assert "🌾 × 2" in market
    assert any("🍞×3" in line for line in market)
    banner = drive.lines(under="BannerLines")
    assert any("🌾×2" in line for line in banner), banner
    keys("g", "r", "u", "g")
    see("Contract held · Deliver [R]")
    fixed = next(q for q in drive.actives() if q.get("lesson_offer") is True)
    contract_id = fixed["id"]

    # Use the native save/load path so the exact held quest, its fee and its
    # story marker must come from the persisted ledger on the second screen.
    save = rig.xdg_root / "held_millwright.tres"
    assert rig.run_turn(4001, "save_game_path", path=str(save))["saved"]
    assert rig.run_turn(4002, "load_game_path", path=str(save))["loaded"]
    drive.n = 4002
    keys("c", "u", "g")
    see("A Kept Contract")
    see("Contract held · Deliver [R]")
    assert [q["id"] for q in drive.actives() if q.get("lesson_offer") is True] == [contract_id]

    before = drive.wallet()
    keys("r")
    after = drive.wallet()
    assert after["🌾"] == before["🌾"] - 2
    assert after["🍞"] == before["🍞"] + 3
    assert all(q["id"] != contract_id for q in drive.actives())
    keys("escape", "x", "u", "g")
    see("Lesson ready · Claim [R]")
    keys("r")
    assert drive.past("contracts")
    completed = rig.run_turn(drive.n + 1, "quest_ledger")["completed"]
    assert sum(q["id"] == contract_id for q in completed) == 1
