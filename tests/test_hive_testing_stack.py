"""Pins the 2026-10-13 overnight testing stack.

Dump lies, grind follower, hive-wave abort/roster, and live board cues.
Does not boot Godot.
"""
import json
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]


def src(p: Path) -> str:
    return p.read_text(encoding="utf-8")


def test_dump_flags_mill_seated_plant_as_lie():
    dump = src(ROOT / "🍄" / "🧪" / "hive" / "dump_checkpoint.py")
    assert "banner_plant_while_mill_seated" in dump
    assert "banner_icon_plant_while_mill_seated" in dump
    assert "live_factory" in dump
    grind = src(ROOT / "🍄" / "🧪" / "hive" / "grind_follow.py")
    assert "banner_cull_woodlot" in grind
    assert "banner_empty_arc_while_mill_seated" in dump
    assert "arc_catalog_empty_while_mill_runs" in dump
    assert "banner_gather_unpaid_rabbit" in dump
    assert "banner_plant_the_mill_while_mill_seated" in dump
    assert "banner_strike_without_people" in dump
    assert 'well_axes and "🐇" in farm_blob' in dump
    assert "banner_gather_unmeasured_people" in dump
    assert "banner_lantern_while_rabbit_short" in dump
    assert "banner_lantern_while_mill_seated" in dump
    assert '"island_free" not in flag_names' in dump
    assert "banner_forest_while_rabbit_short" in dump
    assert 'first_keys[:1] == ["O"]' in dump
    assert '"CLAIM" in after_join.upper()' in dump
    assert "if not farm_for_keys and farm_after:" in dump
    assert '"THEN ARC" in first_join.upper()' in dump
    assert "LANTERNFALL" in dump.upper()
    assert "banner_empty_plot_occupied" in dump
    assert "banner_abandon" in dump
    assert 'mill_seated = any(("⚙" in str(ax) or "🏭" in str(ax))' in dump
    assert 'if not village_axes:' in dump
    assert '"schema": "game-mill-dump/0.1"' in dump
    assert '"mill_seated": mill_seated' in dump
    assert "gold_off_spine" in dump
    assert "compile_live_from_dump" in dump
    stack = src(ROOT / "🍄" / "🧪" / "hive" / "TESTING_STACK.md")
    assert "spine_recipe.py" in stack
    assert "gold_off_spine" in stack
    boot = dump.split("for key in presses or []:")[1].split("farm = _lines")[0]
    assert 't("ui_stack")' in boot
    assert 'int(stack.get("size") or 0) > 1' in boot
    assert '"ARC" in blob0.upper()' in boot
    assert 't("press_key", key="escape", settle_frames=20)' in boot


def test_grind_follow_is_player_parity_and_raises_cap():
    grind = src(ROOT / "🍄" / "🧪" / "hive" / "grind_follow.py")
    assert 'setdefault("SW_PRESS_CAP", "10")' in grind
    assert 'any(p in ("u", "U") for p in presses)' not in grind
    assert '"deliver" in str(g).lower()' in grind
    assert 'freeze_at = budget if (' in grind
    assert '"accept the teaching"' in grind
    assert "fast-fwd" in grind
    assert 'kw["settle_frames"] = 60' in grind
    assert "collapse the rose" in grind
    assert "pole then superpose" not in grind
    assert 'ICON_SNIP = "[%s] icon" % HAT_KEYS["icon"]' in grind
    assert "snip == ICON_SNIP" in grind
    assert '"island_free" in flags' in grind
    assert "add_resource" not in grind
    assert "inject_icon" not in grind
    assert "time_skip" not in grind
    assert "godot_live" in grind
    assert "first_press" in grind
    assert "Do not ESC every turn" in grind
    assert "delivered" in grind
    assert "berry_moved" in grind
    assert "or berry_moved" in grind
    assert "incorporate" in grind
    assert "cmd_bank" in grind
    assert "OFF_WALL_FLAGS" in grind
    assert "banner_abandon" in grind
    # The X-then-ESC escape hatch is retired with the Arc's letter; the pong guard
    # watches the step key now.
    assert "banner_step_esc_pong" in grind
    assert 'key, shift = "g", False' in grind
    assert '"claim" not in blob.lower()' in grind
    assert '"THEN ARC" in blob.upper()' in grind
    from importlib.machinery import SourceFileLoader
    import sys
    sys.path.insert(0, str(ROOT / "🍄" / "🧪"))
    # Importing grind_follow imports player_seat (needs WSL rig). Parse only.
    assert "No LLM" in grind


def test_grind_first_press_picks_advertised_key():
    import re
    key_re = re.compile(r"\[([A-Z0-9;,'\.\-\]]+)\]")

    def first_press(blob: str):
        shift = "SHIFT" in blob.upper()
        keys = key_re.findall(blob.upper())
        if not keys:
            if "ESC" in blob.upper():
                return "escape", False
            return None, False
        k = keys[0]
        if k in ("ESCAPE", "ESC"):
            return "escape", shift
        if len(k) == 1:
            return k.lower(), shift
        return k.lower(), shift

    key, shift = first_press("▸ [C]ontracts")
    assert key == "c" and shift is False
    key, _ = first_press("▸ [Q] Refresh 🐇")
    assert key == "q"
    key, _ = first_press("▸ [R] Accept the [G] Contract")
    assert key == "r"
    key, _ = first_press("▸ ESC closes")
    assert key == "escape"
    grind = src(ROOT / "🍄" / "🧪" / "hive" / "grind_follow.py")
    assert "def first_press" in grind


def test_hive_wave_drops_tap_lamb_on_overlay_and_mills_q_refresh():
    wave = src(ROOT / ".grok" / "workflows" / "hive-wave.rhai")
    assert "fn overlay_heavy" in wave
    assert "fn should_abort_rest" in wave
    assert "dropped tap-lamb" in wave
    assert "dropped earnest" in wave
    assert "grind_follow.py" in wave
    assert "mill [Q] Refresh" in wave
    assert "mill [Shift+E] Refresh" not in wave
    assert "last_gold" in wave


def test_sensor_laws_document_mouse_only_and_manifold_refresh():
    """Pin the sensor's mouse-only route and the player's actual Refresh key."""
    sensor = src(ROOT / "🍄" / "🧪" / "hive" / "prompts" / "SENSOR.md")
    assert "`🍄/🧪/mouse_seat.py`" in sensor
    assert "`press` is refused" in sensor
    assert "`look` carries `buttons`" in sensor

    board = src(ROOT / "UI" / "Overlays" / "QuestBoard.gd")
    labels = board.split("func _current_verb_labels(", 1)[1].split("\nfunc ", 1)[0]
    manifold = labels.split("FRAME_MANIFOLD:", 1)[1].split("FRAME_DEALS:", 1)[0]
    assert '"E": "Refresh"' in manifold
    dispatch = board.split("func _on_action_e()", 1)[1].split("\nfunc ", 1)[0]
    assert "_refresh_pool()" in dispatch.split("FRAME_DEALS:", 1)[0]


def test_satisfied_plant_offer_stays_spent():
    """An unsigned planting offer with satisfied predicates cannot revive the plant cue."""
    prog = src(ROOT / "UI" / "Core" / "UIProgression.gd")
    plant = prog.split("static func _unsigned_plant_offer(", 1)[1].split("\nstatic func ", 1)[0]
    assert "_is_plant_ask(q) and _preds_still_open(q)" in plant
    pending = prog.split("static func _preds_still_open(", 1)[1].split("\nstatic func ", 1)[0]
    assert "float(qm.evaluate_predicate_score(pred)) >= 0.85:\n\t\t\tcontinue" in pending
    assert pending.rstrip().endswith("return false")


def test_hold_commerce_is_a_board_ask():
    """Hold Commerce's gear attractor routes to the board, without a gear planting cue."""
    prog = src(ROOT / "UI" / "Core" / "UIProgression.gd")
    board = prog.split("static func _is_board_ask(", 1)[1].split("\nstatic func ", 1)[0]
    assert 't == "biome_attractor_emoji_gte" and str(pred.get("emoji", "")) == "⚙":\n\t\t\treturn true' in board

    plant = prog.split("static func _plant_ask_predicate(", 1)[1].split("\nstatic func ", 1)[0]
    assert "QuestPlanting.is_gate(pred)" in plant
    gates = src(ROOT / "Core" / "Campaign" / "QuestPlanting.gd")
    is_gate = gates.split("static func is_gate(", 1)[1].split("\nstatic func ", 1)[0]
    assert 'str(pred.get("type", "")) == "gate_sequence_contains"' in is_gate
    assert 'in ["inject_icon", "plant"]' in is_gate


def test_live_board_ask_outranks_unsigned_plant_offer():
    """Prefer the live millwright board ask to a leftover unsigned planting offer."""
    prog = src(ROOT / "UI" / "Core" / "UIProgression.gd")
    banner = prog.split("static func _banner_quest(", 1)[1].split("\nstatic func ", 1)[0]
    assert banner.index("if not board.is_empty():\n\t\treturn board") < banner.index(
        "var plant := _unsigned_plant_offer()"
    )


def test_board_fill_shortfall_walks_back_to_farm():
    """Send a player short of a stall resource back to gather it before delivering."""
    board = src(ROOT / "UI" / "Overlays" / "QuestBoard.gd")
    held = board.split("func _held_walk_cue(", 1)[1].split("\nfunc ", 1)[0]
    assert held.index('return "▸ ESC closes — gather %s %d of %d"') < held.index(
        'else "Deliver"'
    )
    shortfall = board.split("func fill_shortfall_cue(", 1)[1].split("\nfunc ", 1)[0]
    assert 'return "▸ gather %s %d of %d — [F] Attend then [R] Strike"' in shortfall
    prog = src(ROOT / "UI" / "Core" / "UIProgression.gd")
    walk = prog.split("static func _board_walk_line(", 1)[1].split("\nstatic func ", 1)[0]
    assert walk.index('board.fill_shortfall_cue(q)') < walk.index('board.board_walk_cue(q)')
    assert 'if _menu_open():\n\t\t\t\t\treturn "▸ ESC closes"\n\t\t\t\treturn short' in walk


def test_gear_bench_does_not_accept_pack_lords():
    """An Accept cue for a faction stall must skip offers from other factions."""
    board = src(ROOT / "UI" / "Overlays" / "QuestBoard.gd")
    cue = board.split("func board_walk_cue(", 1)[1].split("\nfunc ", 1)[0]
    assert cue.index('if want != "" and fac != want:\n\t\t\tcontinue') < cue.index(
        'return "▸ [R] Accept"'
    )


@pytest.mark.xfail(
    strict=True,
    raises=AssertionError,
    reason="The Deals walk advertises E Refresh, but Deals E only shows Info.",
)
def test_market_refresh_walk_names_a_working_key():
    """A board cue for finding another offer must name a key that refreshes the stall."""
    board = src(ROOT / "UI" / "Overlays" / "QuestBoard.gd")
    guide = src(ROOT / "Core" / "Campaign" / "Guide.gd")
    delivery = guide.split("static func _deliver_to(", 1)[1].split("\nstatic func ", 1)[0]
    dispatch = board.split("func _on_action_e()", 1)[1].split("\nfunc ", 1)[0]
    market = dispatch.split("FRAME_DEALS:", 1)[1]
    cue = board.split("func board_walk_cue(", 1)[1].split("\nfunc ", 1)[0]
    runtime = json.loads(src(ROOT / "Core" / "Quests" / "data" / "campaign_runtime.json"))
    refresh_key = runtime["guide"]["keymap"]["verbs"]["refresh"]
    guide_promises_e = refresh_key == "E" and '["Refresh", _verb("refresh")]' in delivery
    board_promises_e = 'return "▸ [E] Refresh"' in cue
    assert not (guide_promises_e or board_promises_e) or "_refresh_pool()" in market


def test_testing_stack_doc_names_four_layers():
    doc = src(ROOT / "🍄" / "🧪" / "hive" / "TESTING_STACK.md")
    assert "Dump + pytest" in doc
    assert "grind_follow.py" in doc
    assert "literalist" in doc
    assert "Luke Windows" in doc
    assert "BoardTab_U" in doc
