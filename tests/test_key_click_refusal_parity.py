"""Key vs click: a player hears the same words either way (#241).

For every gameplay action key in UI/PlayerShell.gd `_GAMEPLAY_ACTION_KEYS`,
at the Act 0 opening and at the Act 4 hub (`village_identity`), fire the
action once by key (`press_key`) and once by a real click on its on-screen
twin (`tap`: a genuine InputEventMouseButton through viewport.push_input,
aimed at a point resolved fresh from the live widgets by `parity_targets`;
never `dev_tap_register`). Compare what each path said through
PlayerShell.show_hint, the channel RefusalVoice, redirect_locked and every
QII toast speak through. Only what is drawn counts (importance >= 2), with
BBCode stripped.

Between the two triggers `parity_reset` puts the UI back (hat, mode, biome,
picked plot, pause), clears toasts and rate limits, and the farm is reloaded
from a save taken at the checkpoint whenever a trigger acted (a dispatch, a
fired flag, a tutorial step, a descend).

A key with nothing on screen to click (a hat not yet shown, an empty biome
slot, a mode row on a one-mode hat) is logged as `no chip` and not compared.
The verb's own lines must match exactly and in order. A story or quest card
relayed from the event log is the world speaking: the live-beat card ("signed
— it's on Arc") is read off a one-second wall-clock poll that restarts with
each reloaded farm, so it lands before or after the press's answer by chance.
Those cards are compared as a multiset.

Intentional differences live in INTENTIONAL below and in
docs/design/MOUSE_PARITY_AUDIT.md ("Key/click words"). Anything else fails.

The comparison table prints for every checkpoint; run with -s to see it, or
set SW_PARITY_REPORT=<path> to also write it as JSON.
"""
import json
import os
import re
from itertools import count
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parents[1]
SHELL = ROOT / "UI" / "PlayerShell.gd"

KEY_NAMES = {"SEMICOLON": ";", "QUOTELEFT": "`"}

# Where each key's click twin lives (parity_targets resolves the point).
FAMILIES = {
    "QERF": "action chip (ActionPreviewRow)",
    "4567890`": "hat chip (ToolSelectionRow)",
    "123": "mode chip (ModeSelectionRow)",
    "TYUIOP": "biome rail orb (QuantumField3D portal)",
    "GHJKL;": "plot orb / empty slot (QuantumField3D)",
}

# Lines only the click says, on purpose. Each needs a row in
# docs/design/MOUSE_PARITY_AUDIT.md ("Key/click words").
INTENTIONAL = {
    # The two-step tap teaches itself: the first tap on a plot only selects,
    # and says so a few times per run (QII._note_tap_selected). A key pick has
    # no second step to teach.
    "GHJKL;": [re.compile(r"^selected — tap again to (Attend|Strike) \(hold or right-click to Gather\)$"),
               re.compile(r"^empty ground — tap again to mark$")],
}

MISS = "Nothing there — the field keeps moving, aim again"
ATTEMPTS = 3  # a story beat can toast in the middle of a pair; re-run before calling it

BBCODE = re.compile(r"\[/?(?:b|i|u|s|code|center|right|color|bgcolor|fgcolor|font_size|font|url|wave|"
                    r"shake|pulse|rainbow|tornado|fade|outline_size|outline_color|img|hint)(?:=[^\]]*)?\]")


def gameplay_action_keys() -> list:
    """The key labels in `_GAMEPLAY_ACTION_KEYS`, in source order."""
    src = SHELL.read_text(encoding="utf-8")
    block = src.split("const _GAMEPLAY_ACTION_KEYS: Array = [")[1].split("]\n")[0]
    block = "\n".join(line.split("#")[0] for line in block.splitlines())
    names = re.findall(r"KEY_([A-Z0-9]+)", block)
    return [KEY_NAMES.get(n, n) for n in names]


def family(key: str) -> str:
    return next(f for f in FAMILIES if key in f)


# Event-log categories the world announces on its own clock.
WORLD = ("quest", "story")


def shown(entries: list, world=None) -> list:
    """What the player saw: drawn toasts only, markup stripped. `world` picks
    the event log's story and quest cards (True), the rest (False) or all."""
    out = []
    for e in entries:
        if int(e.get("importance", 0)) < 2:
            continue
        if world is not None and (e.get("category") in WORLD) != world:
            continue
        out.append(BBCODE.sub("", str(e.get("text", ""))).strip())
    return out


def verdict(key: str, by_key: list, by_click: list, world_key=(), world_click=()) -> str:
    if sorted(world_key) != sorted(world_click):
        return "MISMATCH"
    allowed = INTENTIONAL.get(family(key), [])
    extra = [t for t in by_click if not any(p.match(t) for p in allowed)]
    if extra == by_key:
        return "same" if by_click == by_key else "same (intentional click-only line)"
    return "MISMATCH"


def test_only_the_worlds_cards_may_change_places():
    refusal = {"text": "✗ no plot selected", "importance": 2}
    second = {"text": "✗ nothing banked", "importance": 2}
    card = {"text": "📜 A Character\nsigned — it's on Arc", "importance": 2, "category": "quest"}

    def judge(by_key, by_click):
        return verdict("Q", shown(by_key, False), shown(by_click, False),
                       shown(by_key, True), shown(by_click, True))

    assert judge([refusal, card], [card, refusal]) == "same"
    assert judge([refusal, second], [second, refusal]) == "MISMATCH"
    assert judge([refusal, card], [refusal]) == "MISMATCH"
    assert judge([refusal, card], [refusal, card, card]) == "MISMATCH"
    assert judge([refusal], [second]) == "MISMATCH"
    economy = dict(refusal, category="economy")  # a verb's answer through the log keeps its place
    assert judge([economy, second], [second, economy]) == "MISMATCH"
    relay = SHELL.read_text(encoding="utf-8").split("func _on_player_event_added")[1].split("\nfunc ")[0]
    assert 'hint_ledger.back()["category"]' in relay


def test_every_gameplay_key_has_a_click_family():
    """Engine-free guard: a key added to _GAMEPLAY_ACTION_KEYS needs a click
    twin named here (and in rig `parity_targets`) before the live check can
    cover it."""
    keys = gameplay_action_keys()
    assert len(keys) == len(set(keys)) and keys, keys
    missing = [k for k in keys if not any(k in f for f in FAMILIES)]
    assert not missing, "no click family for %s" % missing
    assert set("".join(FAMILIES)) == set(keys), (
        "FAMILIES names keys the shell no longer treats as gameplay: %s"
        % sorted(set("".join(FAMILIES)) - set(keys)))


def test_bbcode_strip_keeps_key_names():
    assert shown([{"text": "[color=#ff9966]✗ press [b]F[/b] to confirm[/color]", "importance": 2},
                  {"text": "[F] opens the board", "importance": 3},
                  {"text": "never drawn", "importance": 1}]) == [
        "✗ press F to confirm", "[F] opens the board"]


CHECKPOINTS = {
    # Fresh boot, progressive disclosure on: the Act 0 opening.
    "act0": None,
    # The Act 4 hub, built by the campaign fixture (see test_campaign_checkpoints).
    "act4": "village_identity",
}


@pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1",
                    reason="SW_SKIP_LONG=1 — headless parity drive skipped")
@pytest.mark.parametrize("checkpoint", sorted(CHECKPOINTS))
def test_key_and_click_say_the_same(rig_boot, tmp_path, checkpoint):
    rig, _ = rig_boot(
        prefix="sw_pytest_parity_%s_" % checkpoint,
        scenario_id="demos_normal",
        allow_resource_injection=False,
        listener_log_path=tmp_path / "rig.log",
        extra_env={"RIG_UNLOCK_ALL": "0", "RIG_MOUNT_FIELD": "1"},
        sentinel_timeout_s=240.0,
    )
    turns = count(1)

    def turn(action, timeout_s=60, **kwargs):
        result = rig.run_turn(next(turns), action, timeout_s=timeout_s, **kwargs)
        assert result.get("ok"), result
        return result

    beat = CHECKPOINTS[checkpoint]
    if beat:
        opened = turn("start_at_beat", id=beat, timeout_s=240)
        assert opened.get("fired"), "fixture did not open %s: %r" % (beat, opened)

    base = turn("parity_state")
    assert not base["menu_open"], "a menu is open at the %s checkpoint: %r" % (checkpoint, base)
    save = tmp_path / ("parity_%s.tres" % checkpoint)
    assert turn("save_game_path", path=str(save), timeout_s=120).get("saved"), "baseline save failed"
    progress = (base["tutorial_step"], base["flags_fired"])

    def start_state(key, mode_frame):
        s = {k: base[k] for k in ("frame", "mode", "biome", "plot_idx", "paused")}
        if key in "GHJKL;":
            s["plot_idx"] = -1  # a fresh pick on both paths, not a re-press that marks
        if key in "123" and mode_frame:
            s["frame"], s["mode"] = mode_frame, 0
        return s

    def reset(state):
        turn("parity_reset", **state)

    def heard():
        entries = turn("hint_ledger")["entries"]
        said = shown(entries, world=False), shown(entries, world=True)
        acted = turn("dispatch_ledger")["count"] > 0
        now = turn("parity_state")
        return said, acted or (now["tutorial_step"], now["flags_fired"]) != progress

    def reload():
        loaded = turn("load_game_path", path=str(save), timeout_s=240)
        assert loaded.get("loaded"), "baseline reload failed: %r" % loaded

    # A hat with a mode row, for 1/2/3: the first visible one whose chips show.
    mode_frame = ""
    reset(start_state("Q", ""))
    for hat, spec in sorted(turn("parity_targets")["targets"].items()):
        if hat in "4567890`":
            reset(dict(start_state("Q", ""), frame=spec["label"], mode=0))
            if "1" in turn("parity_targets")["targets"]:
                mode_frame = spec["label"]
                break

    rows = []
    for key in gameplay_action_keys():
        state = start_state(key, mode_frame)
        row = {"key": key, "family": FAMILIES[family(key)], "start": state}
        for attempt in range(ATTEMPTS):
            reset(state)
            turn("press_key", key=key, settle_frames=8)
            (by_key, world_key), acted = heard()
            if acted:
                reload()
            reset(state)
            target = turn("parity_targets")["targets"].get(key)
            if target is None:
                row.update(chip=None, by_key=by_key, world_key=world_key, by_click=None,
                           verdict="no chip")
                break
            where = {"screen": target["screen"]} if "screen" in target else {"pos": target["pos"]}
            turn("tap", settle_frames=8, **where)
            (by_click, world_click), acted = heard()
            if acted:
                reload()
            assert MISS not in [t.lstrip("• ") for t in by_click], (
                "%s: the click at %r hit nothing — the harness aimed wrong" % (key, where))
            row.update(chip=target.get("label", ""), by_key=by_key, by_click=by_click,
                       world_key=world_key, world_click=world_click, attempts=attempt + 1,
                       verdict=verdict(key, by_key, by_click, world_key, world_click))
            if row["verdict"] != "MISMATCH":
                break
        rows.append(row)

    print("\nkey/click parity at %s (start: %s)" % (checkpoint, json.dumps(
        {k: base[k] for k in ("frame", "mode", "biome", "plot_idx", "tutorial_step")}, ensure_ascii=False)))
    for r in rows:
        print("  [%s] %-22s %-34s key=%s click=%s world=%s/%s" % (
            r["key"], r["verdict"], (r["chip"] or "-")[:34],
            json.dumps(r["by_key"], ensure_ascii=False),
            json.dumps(r["by_click"], ensure_ascii=False),
            json.dumps(r["world_key"], ensure_ascii=False),
            json.dumps(r.get("world_click"), ensure_ascii=False)))
    compared = [r for r in rows if r["verdict"] != "no chip"]
    print("  compared %d of %d keys; %d with no chip on screen" % (
        len(compared), len(rows), len(rows) - len(compared)))
    out = os.environ.get("SW_PARITY_REPORT")
    if out:
        path = Path(out)
        report = json.loads(path.read_text(encoding="utf-8")) if path.is_file() else {}
        report[checkpoint] = rows
        path.write_text(json.dumps(report, ensure_ascii=False, indent=1), encoding="utf-8")

    # Not vacuous: the four verb chips are always on screen on the farm.
    assert {r["key"] for r in compared} >= set("QERF"), "QERF chips not compared: %r" % rows
    bad = [r for r in rows if r["verdict"] == "MISMATCH"]
    assert not bad, "key and click said different things at %s:\n%s" % (
        checkpoint, "\n".join("  [%s] key=%r click=%r world key=%r click=%r" % (
            r["key"], r["by_key"], r["by_click"], r["world_key"], r["world_click"]) for r in bad))
