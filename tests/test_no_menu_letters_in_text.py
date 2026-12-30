"""Text names pages. A menu letter or a tab key is never typed: the keys of a
route come from SurfaceGraph.path, rendered by Guide.page_walk."""
import copy
import re
import sys

from conftest import ROOT, read_source

sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import spec as S  # noqa: E402
import validate as V  # noqa: E402

TYPED_IN_CODE = re.compile(
    # bracketed, arrowed or pressed
    r"\[[XCVBNMTYUIOP]\]|\([XCVBNM]\)|[XCVBNM] ?→|\[C\]ontracts"
    r"|\b[Pp]ress [XCVBNM]\b|\b[Oo]pen [XCVBNM]\b|\bre-open [XCVBNM]\b"
    # the letter as the name of a place
    r"|\b[XCVBNM] (?:board|overlay|menu|page|surface|handoff|transfers|to choose)\b"
    r"|\b(?:in|seed|across) [XCVBNM](?![\w+#-])"
    # a tab key
    r"|\b(?:via|[Uu]se) [TYUIOPXCVBNM] ·")
# A string with its comment-free line; "#" inside a string is part of the string.
TOKEN = re.compile(r'''"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|#.*''')
# Not menu keys: a planted-plot letter in a debug grid, and the math W(C).
NOT_A_MENU_KEY = {("GridPlotManager.gd", '"[M]"'), ("ToolConfig.gd", "W(C)"), ("LoopCard.gd", "W(C)")}
# The system menu keeps its own tabs.
OWN_TABS = {"EscapeMenu.gd"}


# Prose the game loads, and the player's manuals.
PROSE = sorted((ROOT / "Core" / "Documentation").rglob("*.md")) + [
    ROOT / "docs" / "HOW_TO_PLAY.md", ROOT / "docs" / "FOR_PHYSICISTS.md"]


def _literals(line: str):
    return [t for t in TOKEN.findall(line) if not t.startswith("#")]


def test_no_menu_letter_is_typed_into_game_text():
    found = []
    for folder in ("Core", "UI"):
        for path in sorted((ROOT / folder).rglob("*.gd")):
            if path.name in OWN_TABS:
                continue
            for n, line in enumerate(read_source(path).splitlines(), 1):
                for literal in _literals(line):
                    if not TYPED_IN_CODE.search(literal):
                        continue
                    if any(path.name == name and part in literal for name, part in NOT_A_MENU_KEY):
                        continue
                    found.append(f"{path.relative_to(ROOT)}:{n}: {literal}")
    assert not found, "name the page; walk it with Guide.page_walk:\n" + "\n".join(found)


def test_no_menu_letter_is_typed_into_the_prose():
    found = [f"{path.relative_to(ROOT)}:{n}: {line.strip()}"
             for path in PROSE
             for n, line in enumerate(read_source(path).splitlines(), 1)
             if TYPED_IN_CODE.search(line) and "W(C)" not in line]
    assert len(PROSE) > 30, PROSE
    assert not found, "name the page:\n" + "\n".join(found)


def test_the_code_guard_sees_the_old_spellings():
    for text in ("[C] opens the board", "quest rewards (C)", "M → Eigenstate", "[C]ontracts",
                 "press C to open", "Open N: apply", "Deals [Y] takes", "Commitments [U]",
                 "▸ [Y] then [R] Claim", "contracts pay it (C board)", "pick B via Y · Eigenstate",
                 "use Y · Eigenstate to pick one.", "trade in C tugs the player", "C handoff", "N handoff",
                 "auto (N to choose)", "C transfers the selected relation", "use Network to seed C with",
                 "on the farm and re-open B.", "the N overlay shows", "nouns used across X.",
                 "quest rewards(C)", "the board(C)"):
        assert TYPED_IN_CODE.search(text), text
    for text in ("▸ [%s] crosses to %s", "[R] Accept", "4-0, `", "native C++ quantum core"):
        assert not TYPED_IN_CODE.search(text), text
    assert _literals('x = "a # b"  # "[C]" in a comment') == ['"a # b"']


def _errors_for(hint: str) -> list:
    spec = copy.deepcopy(S.load())
    _camp, _act, _chapter, beat = next(S.iter_beats(spec, resolved=False))
    beat["offer"] = {"hint": hint}
    report = V.Report()
    V.check_hat_keys(spec, report)
    return [e for e in report.errors if "name the page" in str(e)]


def test_the_validator_rejects_a_menu_key_in_campaign_text():
    for hint in ("board [C] takes it", "claim on Arc [Y]", "[C]ontracts first", "microscope [B]",
                 "open the graph [[]", "Then back to the Arc (Y): claim it", "the board (C) has it",
                 "the board(C)", "W(C) rides on the board(C)"):
        assert _errors_for(hint), hint
    for hint in ("cross to Village [Y]", "On the Arc, [R] accept.", "the loop product W(C)",
                 "swing area_axis(B) and see"):
        assert not _errors_for(hint), hint
