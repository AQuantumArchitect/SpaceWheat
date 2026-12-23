"""Inventory direct global RNG calls in Core for the timeline replay audit."""

import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

# Classify by what the random value controls. Even cosmetic draws advance the
# shared global RNG until simulation draws move to their own source.
RNG_CALL_SITES = {
    "Core/Actions/ProbeActions.gd": (
        "sim", "Strike and Reap sample collapses that determine payouts.",
    ),
    "Core/Farm.gd": (
        "cosmetic", "Stamps the run id once; it names a run's saves and feeds no simulation draw.",
    ),
    "Core/Gallery/ReelRunner.gd": (
        "sim", "Decides bridge-fusion parity in the gallery reel simulation.",
    ),
    "Core/GameMechanics/BasePlot.gd": (
        "sim", "Creates plot IDs used by entanglement links and picks fallback pole labels.",
    ),
    "Core/GameMechanics/Terminal.gd": (
        "sim", "Creates fallback terminal IDs used by terminal pool lookup.",
    ),
    "Core/Instrumentation/QuantumInstrument.gd": (
        "cosmetic", "Scrambles gauge conventions while preserving Wilson loops and evolution.",
    ),
    "Core/Markets/MarketLattice.gd": (
        "sim", "Chooses issuers for market contracts.",
    ),
    "Core/QuantumSubstrate/QuantumComputer.gd": (
        "sim", "Chooses the outcome used to project the density matrix.",
    ),
    "Core/Quests/IconPairing.gd": (
        "sim", "Chooses weighted icon poles for pairing.",
    ),
    "Core/Quests/QuestRewards.gd": (
        "sim", "Chooses reward contents, quantities, and quest effects.",
    ),
    "Core/Story/BiomeMeasurementSampler.gd": (
        "cosmetic", "Samples emoji for speech without projecting the biome state.",
    ),
    "Core/Story/FactionChatter.gd": (
        "sim", "Generates Story lines whose emoji can be used to change faction alignment.",
    ),
    "Core/Story/Socialite.gd": (
        "cosmetic", "Chooses ambient speech topics and cadence.",
    ),
    "Core/Story/SocialiteCluster.gd": (
        "cosmetic", "Picks ambient speakers' biomes and glyph details.",
    ),
    "Core/Visualization/QuantumEffectsRenderer.gd": (
        "cosmetic", "Varies lightning paths and particle timing and placement.",
    ),
    "Core/Visualization/QuantumNodeManager.gd": (
        "cosmetic", "Picks initial positions for visual nodes.",
    ),
}

COMMENTS_AND_STRINGS = re.compile(
    r"""#[^\n]*|(?P<quote>\"\"\"|'''|"|')(?:\\.|(?!(?P=quote))[^\\])*(?P=quote)""",
    re.DOTALL,
)
RNG_CALL = re.compile(
    r"(?P<prefix>\.\s*|\bfunc\s+)?\b(?P<name>randf|randi|randf_range|randi_range)\s*\("
)


def _global_rng_calls(source):
    # Mask text so quoted examples and comments do not count, preserving line
    # numbers and any code on either side of a string.
    code = COMMENTS_AND_STRINGS.sub(lambda match: re.sub(r"[^\n]", " ", match[0]), source)
    return [
        (code.count("\n", 0, match.start("name")) + 1, match["name"])
        for match in RNG_CALL.finditer(code)
        if match["prefix"] is None
    ]


def test_every_global_rng_caller_is_classified():
    unlisted = []
    seen = set()
    for path in sorted((ROOT / "Core").rglob("*.gd")):
        relative = path.relative_to(ROOT).as_posix()
        calls = _global_rng_calls(path.read_text(encoding="utf-8"))
        if not calls:
            continue
        seen.add(relative)
        if relative not in RNG_CALL_SITES:
            unlisted.extend(f"{relative}:{line}: {name}()" for line, name in calls)

    stale = sorted(RNG_CALL_SITES.keys() - seen)
    problems = []
    if unlisted:
        problems.append(
            "Unlisted global RNG calls. Classify each file as sim or cosmetic in "
            "RNG_CALL_SITES and give a reason:\n" + "\n".join(unlisted)
        )
    if stale:
        problems.append(
            "Stale RNG_CALL_SITES entries with no remaining global RNG calls:\n"
            + "\n".join(stale)
        )
    assert not problems, "\n\n".join(problems)


def test_global_rng_scan_ignores_comments_strings_and_member_calls():
    source = r'''
        # randf()
        var label = "escaped \" randi() # still in string"
        var sample = """randi_range(1, 5)
        randf_range(1.0, 5.0)"""
        func randf():
            return rng.randf() + rng . randi_range(1, 5)
        var other = custom_randf() + randf() # randi()
        var count = randi ()
        var weight = randf_range(1.0, 5.0)
        var index = randi_range(1, 5)
    '''
    assert _global_rng_calls(source) == [
        (8, "randf"),
        (9, "randi"),
        (10, "randf_range"),
        (11, "randi_range"),
    ]
