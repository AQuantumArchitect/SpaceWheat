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
    r"\[[XCVBNM]\]|\([XCVBNM]\)|[XCVBNM] ?→|\[C\]ontracts|press [XCVBNM]\b|Open [XCVBNM]\b"
    r"|\b(?:Arc|Deals|Market|Commitments|Self|Guide|Story|Manifold)\s*\[[TYUIOP]\]")
# A string with its comment-free line; "#" inside a string is part of the string.
TOKEN = re.compile(r'''"(?:[^"\\\n]|\\.)*"|'(?:[^'\\\n]|\\.)*'|#.*''')
# Not menu keys: a planted-plot letter in a debug grid, and the math W(C).
NOT_A_MENU_KEY = {("GridPlotManager.gd", '"[M]"'), ("ToolConfig.gd", "W(C)"), ("LoopCard.gd", "W(C)")}
# The system menu keeps its own tabs.
OWN_TABS = {"EscapeMenu.gd"}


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


def test_the_code_guard_sees_the_old_spellings():
    for text in ("[C] opens the board", "quest rewards (C)", "M → Eigenstate", "[C]ontracts",
                 "press C to open", "Open N: apply", "Deals [Y] takes", "Commitments [U]"):
        assert TYPED_IN_CODE.search(text), text
    for text in ("crosses to Village [Y]", "[R] Accept", "4-0, `"):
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
                 "open the graph [[]"):
        assert _errors_for(hint), hint
    for hint in ("cross to Village [Y]", "On the Arc, [R] accept."):
        assert not _errors_for(hint), hint
