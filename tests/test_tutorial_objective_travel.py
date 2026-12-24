"""The Act-0 objective line must name a key, and must change when you obey it.

Found by running the literalist and the lost-lamb through a fresh Act 0 on the
same day: both walled at tutorial step 1, independently, for two halves of one
defect.

  - The step's mechanic happens in StarterForest, and the hint opened with
    "Cross to StarterForest." Once the player HAD crossed, the banner still
    said it — so the literalist read a standing order it had already obeyed,
    and the lost-lamb (which re-derives the objective every single turn and
    holds no memory of having crossed) reported LOOPING.
  - `objective_target()` already knew better: it pulses the biome tab before
    the verb chip. Only the TEXT was state-blind. Two halves of one guidance
    system, one of them lying.

The repair moves travel out of authored prose and onto the step's own `biome`
field, which both channels now read. These tests pin that the prose does not
grow the duplicate back.
"""
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import spec as campaign_spec  # noqa: E402

HK = campaign_spec.hat_keys()
ARC = ROOT / "Core/Quests/data/tutorial_arc.json"
PROGRESSION = ROOT / "UI/Core/UIProgression.gd"
QII = ROOT / "UI/Core/QuantumInstrumentInput.gd"

BIOME_NAMES = ("TheDemos", "StarterForest", "Village")


def steps() -> list:
    return json.loads(ARC.read_text(encoding="utf-8"))["steps"]


def max_chars() -> int:
    m = re.search(r"OBJECTIVE_MAX_CHARS\s*:=\s*(\d+)", PROGRESSION.read_text(encoding="utf-8"))
    assert m, "OBJECTIVE_MAX_CHARS moved — this test reads it rather than hardcoding"
    return int(m.group(1))


def test_travel_is_derived_from_the_step_biome_not_written_into_prose() -> None:
    src = PROGRESSION.read_text(encoding="utf-8")
    assert "func _travel_line(" in src, (
        "the banner must lead with 'cross to <biome>' when the step's mechanic "
        "is somewhere the player isn't"
    )
    body = src.split("static func _travel_line(")[1].split("\nstatic func ")[0]
    assert 'get("biome"' in body, "travel must read the step's own biome field"
    assert "get_active_biome()" in body, (
        "and compare it against where the player actually stands, or the line "
        "never changes — which is the LOOPING defect this fixes"
    )
    assert '"TUTORIAL"' in body, (
        "scoped to TUTORIAL: arc quests carry biomes per-predicate and already "
        "resolve targets through PredicateGloss. A second, coarser travel rule "
        "for them would be the parallel authority UIProgression exists to avoid."
    )
    assert "tap %s's orb" not in src, (
        "travel must name the key, not 'tap the orb' — keyboard players "
        "could not follow that (wave 4 mill-chip class)"
    )
    assert "[%s] crosses to %s" in src
    assert 'return "▸ ESC closes"' in src, (
        "while a menu is open name ONLY ESC — do not also print [U] "
        "(wave 7: 'ESC then [U]' still left [U] COMMITMENTS as a second job)"
    )
    assert "player_shell" in src, (
        "menu-open must find PlayerShell via its group — find_child(OverlayManager) "
        "misses the runtime instance (wave 5 literalist still saw dual-[U])"
    )


def test_superpose_and_bell_name_the_verb_key() -> None:
    """Wave 5: Superpose named no key. Wave 6: `[E] Superpose` while Ace
    still labels `[E] Pause` is the dual-key wall.

    Name the hat first (the Druid, the Operator). After they wear it,
    name the verb (`[E]` Superpose). Bell is a walk: mark two plots, then
    `[R] Gate` (the chip), then `[Q] Bell` (submenu Q, not R — R is CZ).
    Authored tutorial_hint stays English.
    """
    src = PROGRESSION.read_text(encoding="utf-8")
    assert "func _verb_line(" in src, (
        "after travel, the banner must name Superpose/Bell"
    )
    body = src.split("static func _verb_line(")[1].split("\nstatic func ")[0]
    assert "tutorial_step" in body
    assert "step != 3" in body and "step != 4" in body
    assert "step != 5" in body or "Shift+F" in body
    assert "get_current_frame" in body, (
        "must read the worn hat — naming [E] on Ace collides with Pause"
    )
    assert "HAT_KEY_TO_FRAME" in body
    assert "[%s] %s" in body
    assert "[Q] Bell" in body, "once Gate is open, Bell is on Q — not R"
    assert "[R] Gate" in body, "Operator R is Gate, never Weave"
    assert "Shift+G then Shift+H" in body, "name the mark before Gate"
    assert "[R] Weave" not in body
    hints = {int(s["tutorial_step"]): s.get("tutorial_hint", "") for s in steps()}
    superposition = hints[3].lower()
    assert superposition.index("attend") < superposition.index("druid hat") < superposition.index("superpose")
    assert "[E]" not in hints[3] and "[%s]" % HK["druid"] not in hints[3]
    assert "Bell pair" in hints[4]
    assert "[R]" not in hints[4]


def test_ace_never_does_druid_things() -> None:
    """No back doors: Ace E pauses. Superpose is Druid E. The banner names
    the hat, then the verb — the player walks it."""
    qii = (ROOT / "UI/Core/QuantumInstrumentInput.gd").read_text(encoding="utf-8")
    assert "_maybe_wear_live_hat" not in qii
    ace = ((ROOT / "Core/UI/AceChipResolvers.gd").read_text(encoding="utf-8")
           + (ROOT / "Core/UI/CaptainChipResolvers.gd").read_text(encoding="utf-8"))
    assert "func resolve_e" not in ace
    assert "reap_season" not in ace
    druid = (ROOT / "Core/GameState/ToolConfig.gd").read_text(encoding="utf-8")
    assert '"label": "Superpose"' in druid
    assert '"label": "H-Gate"' not in druid
    assert '"label": "Pause"' in druid
    # Operator R is Gate, always. Do not relabel it Weave (that would be a
    # lying advertisement — R opens a picker, Q applies Bell).
    assert '"label": "Gate"' in druid
    assert '"label": "Weave"' not in druid


def test_marking_a_plot_speaks() -> None:
    """Wave 7 lost-lamb looped Shift+G: check had no screen_text. Toast the
    mark. Refresh Gate if it is already open so Bell appears on Q."""
    qii = QII.read_text(encoding="utf-8")
    body = qii.split("func toggle_check(")[1].split("\nfunc ")[0]
    assert "_toast_player" in body
    assert "marked" in body
    assert "_refresh_gate_submenu_if_open" in body
    assert "_refresh_objective_chrome" in body
    assert "enter_submenu" in qii.split("func _refresh_gate_submenu_if_open")[1].split("\nfunc ")[0]
    chrome = qii.split("func _refresh_objective_chrome")[1].split("\nfunc ")[0]
    assert "objective_chrome" in chrome
    assert "force_refresh" in chrome
    filament = (ROOT / "UI/Widgets/ActFilament.gd").read_text(encoding="utf-8")
    assert "func force_refresh" in filament
    assert 'add_to_group("objective_chrome")' in filament


def test_gate_empty_chip_names_how_to_check_two_plots() -> None:
    """Wave 6: Gate UI Q said 'Select 2+ qubits' but Q is disabled.
    The mark is Shift-click / Shift+G H. Name that, not a fake Q verb.
    """
    gate = (ROOT / "UI/Core/Submenus/GateSelectionSubmenu.gd").read_text(
        encoding="utf-8"
    )
    assert "Select 2+ qubits" not in gate, (
        "Q must not look like the select verb"
    )
    assert "Shift+G H" in gate
    assert "Shift-click" in gate


def test_no_hint_hardcodes_a_journey() -> None:
    for s in steps():
        hint = str(s.get("tutorial_hint", ""))
        assert not re.search(r"\bCross to\b", hint, re.I), (
            "step %s still writes the journey into its prose; the banner "
            "derives it from `biome` now, and two copies drift: %r"
            % (s.get("tutorial_step"), hint)
        )


def test_a_hint_never_names_a_biome_other_than_its_own() -> None:
    """Step 5 declared biome=StarterForest while instructing the player to
    gather 'on TheDemos'. The spotlight reads `biome`, so the cue pointed at
    one country while the words named another."""
    for s in steps():
        own = str(s.get("biome", ""))
        hint = str(s.get("tutorial_hint", ""))
        for name in BIOME_NAMES:
            if name in hint:
                assert name == own, (
                    "step %s says %r in its hint but declares biome=%r — the "
                    "spotlight would pulse one tab while the text names another"
                    % (s.get("tutorial_step"), name, own)
                )


def test_every_hint_leads_with_a_sentence_the_banner_can_show_whole() -> None:
    """The banner truncates at OBJECTIVE_MAX_CHARS, cutting at a sentence
    boundary when one exists. So the FIRST sentence must fit and must stand on
    its own — otherwise the one line a player actually reads is a stump."""
    limit = max_chars()
    for s in steps():
        hint = str(s.get("tutorial_hint", "")).strip()
        if hint == "":
            continue
        first = re.split(r"(?<=[.!?])\s", hint)[0]
        assert len(first) <= limit, (
            "step %s's first sentence is %d chars, over the %d-char banner: "
            "it will be cut mid-clause and read as a broken instruction. %r"
            % (s.get("tutorial_step"), len(first), limit, first)
        )


def test_focusing_empty_ground_is_not_silent() -> None:
    """The other half of the same stall. Act 0 says "Pick a plot with G H J K L ;"
    while the starting biome has ONE register, so H..; move the cursor onto
    register-less ground. Under the 3D renderer that move is invisible: no orb
    exists there, and PlotGridDisplay — which would have drawn the selected tile
    — is hidden (visible == false), so set_selected_plot() paints nothing. The
    state really changed (F would attend the new plot), and the screen did not."""
    body = QII.read_text(encoding="utf-8").split("func _focus_plot(")[1].split("\nfunc ")[0]
    assert "_get_active_biome_register_count()" in body, (
        "_focus_plot must know whether the plot it just focused has a live "
        "register — that is what decides if anything is visible there"
    )
    assert "RefusalVoice" in body, (
        "a focus move onto empty ground must SPEAK. It lands with zero on-screen "
        "change otherwise, and a silent state change is what the anti-gating law "
        "exists to forbid."
    )


def test_act0_teaches_no_berry_ritual() -> None:
    """The 2026-08-17 reorder: berry phase is mid-game content ('we're not
    trying to teach a physics class' — owner). Act 0 must contain no track/
    incorporate step, and no tutorial gate may ask for signature growth —
    both walls the 2026-08-10 playtest personas hit in the first two minutes."""
    for s in steps():
        assert str(s.get("tutorial_teaches", "")) not in ("vocabulary", "vocab_escape"), (
            "the berry/vocabulary steps moved to the act-3 chapter "
            "(first_breath, story_flags.json) — they must not regrow here"
        )
        for p in s.get("state_predicates", []) or []:
            assert str(p.get("type", "")) not in (
                "signature_size_gte", "signature_growth_gte",
                "berry_consumed_count_gte", "berry_total_phase_gte",
            ), (
                "step %s gates on the berry/signature ritual — that is mid-game "
                "content now" % s.get("tutorial_step")
            )


def test_the_incorporation_teaching_survives_the_banner_and_names_the_wait() -> None:
    """Incorporating an icon is press-5 → F → WAIT → R. The wait is the part a
    player cannot guess, and the original hint omitted it entirely, so both
    personas fell back on the attend/strike verbs they already knew and got
    nowhere. The teaching lives on the Act-1 beat `first_breath`
    (story_flags.json) — same banner physics apply: the first sentence is what
    a player actually reads (arc hints sentence-cut at OBJECTIVE_MAX_CHARS),
    and it must name the hat, the tracking verb, and the honest wait."""
    flags = json.loads((ROOT / "Core/Quests/data/story_flags.json").read_text(encoding="utf-8"))
    fb = next((f for f in flags if f.get("id") == "first_breath"), None)
    assert fb is not None, "first_breath (the incorporation teaching) is missing"
    assert int(fb.get("act", -1)) == 1, (
        "first_breath teaches Incorporate in Act 1, right after the mill "
        "apprenticeship (owner decision 2026-10-17)"
    )
    prereqs = {p.get("id") for p in fb.get("predicates", []) if p.get("type") == "story_flag_set"}
    assert prereqs == {"village_stirs"}, prereqs
    hint = str((fb.get("arc_quest") or {}).get("hint", ""))
    first = re.split(r"(?<=[.!?])\s", hint)[0]
    assert len(first) <= max_chars(), (
        "first_breath's hint lead is %d chars, over the %d-char banner — the one "
        "line a player reads would be a stump" % (len(first), max_chars())
    )
    assert HK["icon"] in first, "the lead must name the Icon hat key"
    assert re.search(r"\bF\b", first), "the lead must name the tracking verb F"
    assert re.search(r"\bR\b", hint), "the hint must name R (incorporate)"
    assert re.search(r"wait|orbit|ripe|clock|⏩", hint, re.I), (
        "must name the TIME beat — the loop ripens in real time, and that is the "
        "only step of the ritual that isn't a key press."
    )
    assert "90" in hint, (
        "must carry the honest duration: two legs measured ~90s at ×1, and the "
        "old authored '~30s'/'half a minute' was simply wrong"
    )
