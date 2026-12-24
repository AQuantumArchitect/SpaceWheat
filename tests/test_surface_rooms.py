"""SurfaceRooms names the frames and items of the board and the playthrough surface.

The board has two frames: Manifold and Deals, one page of glyph lines where the deals you
hold are lit lines beside the offers. Arc holds offered and signed story work, one page.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def src(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def test_surface_rooms_names_the_frames_and_the_items() -> None:
    rooms = src("UI/Core/SurfaceRooms.gd")
    assert "KEY_" not in rooms  # no frame has a letter: pages are stepped
    assert "NAME_DEALS" in rooms
    assert "NAME_MARKET" not in rooms and "NAME_COMMITMENTS" not in rooms
    assert "NAME_ARC" in rooms
    assert "NAME_CHARGE" not in rooms  # the playthrough surface has no Charge room; Arc holds the charges
    assert "NAME_GUIDE" in rooms
    assert "[X]" not in rooms and "walk_open" not in rooms  # walks come from SurfaceGraph
    assert 'NOUN_C := "Contract"' in rooms
    assert 'NOUN_X := "Teaching"' in rooms
    assert "func item_noun" in rooms
    assert "func row_item_cue" in rooms
    assert "the [%s] %s" in rooms


def test_board_and_playthrough_frames_read_surface_rooms() -> None:
    board = src("UI/Overlays/QuestBoard.gd")
    arc = src("UI/Overlays/ControlsOverlay.gd")
    for token in ("SurfaceRooms.NAME_MANIFOLD", "SurfaceRooms.NAME_DEALS"):
        assert token in board, token
    for token in ("SurfaceRooms.NAME_SELF", "SurfaceRooms.NAME_ARC",
                  "SurfaceRooms.NAME_GUIDE", "SurfaceRooms.NAME_STORY"):
        assert token in arc, token
    for gone in ("Tab.CHARGE", "FRAME_CHARGE", "SurfaceRooms.KEY_"):
        assert gone not in arc + board, gone


def test_commitments_are_market_holds_arc_holds_the_story() -> None:
    qm = src("Core/Quests/QuestManager.gd")
    assert "func is_market_hold" in qm
    assert "func is_charge_hold" in qm
    commit = qm.split("func commitment_quests")[1].split("func ")[0]
    assert "is_market_hold" in commit
    charge = qm.split("func charge_quests")[1].split("func ")[0]
    assert "is_charge_hold" in charge
    assert "_furthest_fired_story_act" in charge
    arc = src("UI/Overlays/ControlsOverlay.gd")
    claim = arc.split("func _claim_selected_charge")[1].split("func ")[0]
    assert "claim_quest" in claim


def test_arc_and_charge_walk_cues_match_action_bar() -> None:
    guide = src("Core/Campaign/Guide.gd")
    accept = guide.split("static func _door_accept")[1].split("static func ")[0]
    claim = guide.split("static func _door_claim")[1].split("static func ")[0]
    assert '_go(MenuRegistry.PAGE_ARC)' in accept and '[["Accept", _verb("accept")]]' in accept
    assert 'MenuRegistry.PAGE_ARC if signed' in claim and '[["Claim", _verb("claim")]]' in claim

    arc = src("UI/Overlays/ControlsOverlay.gd")
    actions = arc.split("func _declare_tab_actions")[1].split("\nfunc ")[0]
    assert 'if arc_kind == "offered":' in actions
    verbs = json.loads(src("Core/Quests/data/campaign_runtime.json"))["guide"]["keymap"]["verbs"]
    assert '"%s": {"label": "Accept"}' % verbs["accept"] in actions
    assert 'elif arc_kind == "ready":' in actions
    assert '"%s": {"label": "Claim"}' % verbs["claim"] in actions
    assert "push_action_infos(infos)" in actions
    context = src("UI/Managers/UIContextController.gd")
    assert "overlay.get_action_info(action_key)" in context
