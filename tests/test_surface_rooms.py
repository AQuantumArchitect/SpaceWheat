"""SurfaceRooms is the one grammar table for C and X.

C and X share T and Y: identity / offers. X adds I (Guide) and O (Story); U is unused.
C has two tabs: Manifold and Deals, one page of glyph lines where the deals you hold are
lit lines beside the offers. Arc holds offered and signed story work, one page.
The tabs and OverlayManager aliases use this grammar.
"""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def src(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8")


def test_surface_rooms_is_the_tyu_table() -> None:
    rooms = src("UI/Core/SurfaceRooms.gd")
    assert 'KEY_IDENTITY := "T"' in rooms
    assert 'KEY_OFFERS := "Y"' in rooms
    assert 'KEY_HELD := "U"' in rooms
    assert 'KEY_INFO := "I"' in rooms
    assert "NAME_DEALS" in rooms
    assert "NAME_MARKET" not in rooms and "NAME_COMMITMENTS" not in rooms
    assert "NAME_ARC" in rooms
    assert "NAME_CHARGE" not in rooms  # X has no Charge room; Arc holds the charges
    assert "NAME_GUIDE" in rooms
    assert "func c_tabs" in rooms
    assert "func x_tabs" in rooms
    assert 'return "▸ [X] then Arc [%s]" % KEY_OFFERS' in rooms
    assert 'NOUN_C := "Contract"' in rooms
    assert 'NOUN_X := "Teaching"' in rooms
    assert "func item_noun" in rooms
    assert "func row_item_cue" in rooms
    assert "the [%s] %s" in rooms


def test_c_and_x_tabs_read_surface_rooms() -> None:
    board = src("UI/Overlays/QuestBoard.gd")
    arc = src("UI/Overlays/ControlsOverlay.gd")
    for token in (
        "SurfaceRooms.KEY_IDENTITY",
        "SurfaceRooms.KEY_OFFERS",
        "SurfaceRooms.NAME_DEALS",
    ):
        assert token in board, token
    assert "SurfaceRooms.KEY_HELD" not in board   # held deals are lit lines on Deals, no tab
    for token in (
        "SurfaceRooms.KEY_IDENTITY",
        "SurfaceRooms.KEY_OFFERS",
        "SurfaceRooms.KEY_INFO",
    ):
        assert token in arc, token
    for gone in ("Tab.CHARGE", "FRAME_CHARGE", "SurfaceRooms.KEY_HELD"):
        assert gone not in arc, gone
    # Story (the world's chatter) keeps a tab, on O — after the shared TYUI.
    assert "SurfaceRooms.KEY_STORY" in arc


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
    assert '_go("X/arc")' in accept and '[["Accept", _verb("accept")]]' in accept
    assert '"X/arc" if signed' in claim and '[["Claim", _verb("claim")]]' in claim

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


def test_overlay_manager_xy_is_arc_xi_is_guide() -> None:
    om = src("UI/Managers/OverlayManager.gd")
    # One alias table serves both open_event_home and is_event_home_open.
    table = om.split("static func _x_tab_for")[1].split("\nfunc ")[0]
    assert 'ku == "ARC" or ku == "XY"' in table
    assert 'ku == "CHARGE" or ku == "XU"' not in table
    assert 'ku == "GUIDE" or ku == "XI"' in table
    assert 'ku == "STORY" or ku == "XO"' in table
    home = om.split("func open_event_home")[1].split("func is_event_home_open")[0]
    assert "_x_tab_for(ku)" in home and "show_tab_named(x_tab)" in home
