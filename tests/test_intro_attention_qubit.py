"""Variation battery for the first-minute attention qubit.

A proxy, not a player. Each archetype is a different walk through the
intro surfaces. The NEW intro (story face, tap-for-more, Arc postcard)
must dominate the OLD intro (keymap wall, accept-toast, Arc formula)
on story fidelity and machine-leak, for every walk.
"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from intro_attention_qubit import (  # noqa: E402
    ARCHETYPES,
    NEW,
    OLD,
    compare_all,
    experience,
    spine_tokens,
)

ROOT = Path(__file__).resolve().parents[1]


def test_every_archetype_is_more_story_and_less_machine_on_the_new_intro():
    rows = compare_all()
    # Print a scorecard so a human can read the proxy, not just the asserts.
    print("\n=== intro attention qubit (old → new) ===")
    for row in rows:
        o, n = row["old"], row["new"]
        print(
            "%-12s  story %.2f→%.2f  leak %.2f→%.2f  ready %.2f→%.2f  mix %.2f→%.2f"
            % (
                row["archetype"],
                o["story_fidelity"],
                n["story_fidelity"],
                o["machine_leak"],
                n["machine_leak"],
                o["readiness"],
                n["readiness"],
                o["confusion"],
                n["confusion"],
            )
        )
        print("             %s" % row["note"])
    for row in rows:
        assert row["delta_story"] > 0.05, (
            "%s did not gain story fidelity on the new intro (Δ=%.3f)"
            % (row["archetype"], row["delta_story"])
        )
        assert row["delta_leak"] < -0.05, (
            "%s did not drop machine leak on the new intro (Δ=%.3f)"
            % (row["archetype"], row["delta_leak"])
        )


def test_lost_lamb_is_held_by_the_banner():
    """No first toast. The auto-accepted gold ask has to hold them."""
    old = experience("lost_lamb", OLD)
    new = experience("lost_lamb", NEW)
    assert new["story_fidelity"] > 0.55, (
        "lost_lamb still isn't reading story from the banner (%.3f)"
        % new["story_fidelity"]
    )
    assert new["story_fidelity"] > old["story_fidelity"]
    assert new["machine_leak"] < old["machine_leak"]


def test_arc_first_is_held_by_the_postcard():
    """Opens Arc before doing anything. If Arc still speaks formula, they
    stay in |01⟩. The postcard has to pull them toward story."""
    old = experience("arc_first", OLD)
    new = experience("arc_first", NEW)
    assert new["story_fidelity"] > 0.55, (
        "arc_first still isn't reading story after the Arc postcard (%.3f)"
        % new["story_fidelity"]
    )
    assert new["story_fidelity"] > old["story_fidelity"]
    assert new["machine_leak"] < old["machine_leak"]


def test_masher_becomes_ready_once_the_field_is_visible():
    """Masher skips toast and Arc. The welcome glass + visible field have to
    be enough to put some amplitude on |10⟩ (act with a story)."""
    new = experience("masher", NEW)
    old = experience("masher", OLD)
    assert new["readiness"] > old["readiness"], (
        "masher readiness did not rise when the field became visible"
    )
    assert new["story_fidelity"] > old["story_fidelity"]


def test_reader_ends_coherent_not_confused():
    """A reader who takes every door then acts is mixed listen/do — both
    story. Confusion stays low; they got one story, not a machine."""
    new = experience("reader", NEW)
    assert new["purity"] > 0.48, "reader ended mixed (purity %.3f)" % new["purity"]
    assert new["story_fidelity"] > 0.80
    assert new["machine_leak"] < 0.20
    assert new["confusion"] < 0.52


def test_skip_welcome_still_has_a_spine():
    """Rig / returning player: no splash. Banner must still agree
    and not dump them into engine dialect."""
    new = experience("skip_welcome", NEW)
    assert new["story_fidelity"] > 0.70
    assert new["machine_leak"] < 0.35


def test_all_seven_walks_are_named():
    assert set(ARCHETYPES) == {
        "reader",
        "masher",
        "lost_lamb",
        "mouse",
        "keyboard",
        "skip_welcome",
        "arc_first",
    }


def test_spine_tokens_agree_on_strike_as_the_first_ask():
    """The proxy's live-ask and the shipping copy have to name the same
    first verb. Source lint — IntroVoice + tutorial_arc + UIProgression
    — is the compiler for this claim; the qubit only records the intent."""
    tokens = spine_tokens()
    assert tokens["toast_live_ask"] == tokens["banner_live_ask"] == tokens["arc_featured"]
    assert tokens["toast_live_ask"] == "strike"
    assert tokens["first_harvest_role"] == "capstone"

    intro = (ROOT / "Core" / "Story" / "IntroVoice.gd").read_text(encoding="utf-8")
    assert '"core_loop"' in intro and 'return "strike"' in intro
    assert "The Demos sleeps" in intro

    overlay = (ROOT / "UI" / "Overlays" / "ControlsOverlay.gd").read_text(encoding="utf-8")
    # The Arc page puts the Act 0 lessons first (the live tutorial is the NOW door).
    page = (ROOT / "Core" / "Story" / "ArcPage.gd").read_text(encoding="utf-8")
    structure = page.split("static func structure(")[1].split("static func ")[0]
    ranking = structure.split("var rank := {}")[1].split("ids.sort_custom(")[0]
    assert '"TUTORIAL"' in ranking and '"held"' in ranking, "Arc must feature the live lesson first"
    assert "rank[a] < rank[b]" in structure
    assert "ArcPage.build(" in overlay
    assert "soft_gate" not in overlay.split("func _fill_arc_detail")[1].split("func _arc_inspect_text")[0], (
        "Arc face (_fill_arc_detail) leaked a formula onto the postcard"
    )
