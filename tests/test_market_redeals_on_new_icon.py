"""Exercise the live Village Contracts pool against the HearthKeepers prior."""

import sys

import pytest

from conftest import ROOT

sys.path.insert(0, str(ROOT / "🍄" / "🧪"))

from hat_keys import Hats  # noqa: E402


@pytest.fixture
def village_market(rig_boot):
    rig, _ = rig_boot(scenario_id="demos_normal", allow_resource_injection=True)
    turn = 10_000

    def step(action, **kwargs):
        nonlocal turn
        turn += 1
        result = rig.run_turn(turn, action, timeout_s=90, **kwargs)
        assert result.get("ok"), result
        return result

    def press(key):
        step("press_key", key=key, settle_frames=3)

    def open_deals():
        step("show_page", page="quests/deals", settle_frames=3)

    def market():
        board = step("board_state")
        assert board["visible"] and board["current_biome"] == "Village", board
        assert board["nb_name"] == "HearthKeepers", board
        return {row["resource"] for row in board["offers"] if not row["supply_trade"]}

    step("start_at_beat", id="first_breath", wait_frames=0)
    from honest_opening import HonestDrive
    walker = HonestDrive(rig, log=lambda *_a, **_k: None)
    walker.n = 5000  # the fixture's own turn ids stay distinct from the walk's
    walker.to_biome("Village")
    return step, press, open_deals, market


@pytest.mark.parametrize("board_open", [True, False], ids=["open", "closed"])
def test_planting_refreshes_village_offers(village_market, board_open):
    step, press, open_deals, market = village_market
    open_deals()
    apiary = {"🍯", "🐝"}  # Both poles occur in the HearthKeepers prior.
    before = market()
    assert before and before.isdisjoint(apiary), before
    assert step("add_resource", emoji="🐝", amount=20)["added"]
    if not board_open:
        press("ESCAPE")
        assert not step("board_state")["visible"]

    planted = step("inject_icon", biome="Village", north="🍯", south="🐝")["inject_result"]
    assert planted["success"], planted
    if board_open:
        # The next UI frame updates the visible pool. A modifier leaves the board in place.
        press("SHIFT")
    else:
        open_deals()

    after = market()
    assert apiary <= after, (before, after)


def test_berry_incorporation_preserves_village_ask_vocabulary(village_market):
    step, press, open_deals, market = village_market
    plots = "GHJ"
    hats = Hats(step)
    hats.wear("druid", settle=3)
    for key in plots:
        press(key)
        hats.verb("druid", "hadamard", settle=3, wear=False)
    hats.wear("icon", settle=3)
    for key in plots:
        press(key)
        hats.verb("icon", "toggle_berry_track", settle=3, wear=False)

    # The Demos is seated with the Forest's and the Village's words from the start, and the
    # Village's merchant register leaves the beat fixture further from the pole than it did
    # (its berry phase grows about 0.5 a step, ripe at 2 pi). Farm.discover_icon refuses a word
    # whose north is already in the signature as a north or a south, and incorporating such a
    # register adds no icon. Which registers are ripe at a look depends on how much simulated
    # time passed between looks (load), so wait, in bounded steps, for a ripe register whose
    # word the game would learn, and incorporate that one.
    signature = step("known_icons")["icons"]
    held = {i["north"] for i in signature} | {i["south"] for i in signature}
    ripe = []
    for _ in range(40):
        step("time_skip", phrames=1200)
        berry = step("berry_state", biome="Village")
        ripe = [q["qubit"] for q in berry["qubits"] if q["ripe"] and q["north"] not in held]
        if ripe:
            break
    assert ripe, berry
    known_count = len(step("known_icons")["icons"])
    before_layout = step("nb_probe")["num_qubits"]
    before_balance = step("balance_snapshot")["balance"]
    open_deals()
    before = market()
    assert before

    press("ESCAPE")
    press(plots[ripe[0]])
    hats.verb("icon", "incorporate_icon", settle=3, wear=False)
    assert step("berry_state", biome="Village")["consumed_count"] == berry["consumed_count"] + 1
    assert len(step("known_icons")["icons"]) == known_count + 1
    assert step("nb_probe")["num_qubits"] == before_layout
    assert step("balance_snapshot")["balance"] == before_balance
    open_deals()
    # Live prices and rerolled rewards can move independently of eligibility.
    assert market() == before
