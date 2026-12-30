"""Pins the grammar of SpaceWheat's glyph language (docs/GLYPH_LANGUAGE.md).

Three layers:
  1. tests/glyph_language_smoke.gd drives Core/Story/GlyphLanguage.gd and
     Core/Story/FactionChatter.gd headless. The composed sentences are pinned here
     verbatim; scope tags are recomputed with hashlib; asks are recomputed from
     the draws and the binary entropy; every faction and between line FactionChatter
     emitted over mock biomes is parsed.
  2. An independent reference parser (written here, not shared with the module)
     reads every sentence back and checks the invariants the doc states.
  3. The block forms (docs/GLYPH_LANGUAGE.md 12 to 16): counts, corners, operators,
     thresholds, the ledger scope. parse_form below is the second half of the
     reference parser; the old `parse` refuses every one of those forms, so the two
     grammars never read the same line two ways.
  4. A headless boot of the real game (tests/glyph_chatter_ingame_probe.gd) reads the
     chatter and faction lines it produced and checks they parse and agree with
     their own events.
"""
import hashlib
import json
import math
import os
import re
import shutil
import subprocess
import unicodedata

import pytest

from conftest import ROOT, read_source

SMOKE = "tests/glyph_language_smoke.gd"
PROBE = "tests/glyph_chatter_ingame_probe.gd"

# --- reference grammar --------------------------------------------------------
#   line      := scope { "  " clause }                    (inside a scope)
#              | dark { " " dark }                         (no scope: undefined)
#   clause    := ket "  " pops | darks | asks              (in that order, each once)
#   scope     := ("spacewheat" | "faction") "/" Name { "⊗" Name } "@" hex4
#                                          Name is the bare name, never the quoted one (17)
#   ket       := "|" glyph { ["⌢"] glyph } "⟩"             (⌢: these two are tied)
#   pops      := "[" num "]" glyph { " " … }               (spell the ket, in order)
#   darks     := glyphs "?" { " " … }                      (a pole, or a pole pair)
#   asks      := "⟨" glyph "|" { " " … }                   (each a ket glyph)
#   num       := "0" | "1" | "." digit [digit]             (no trailing zero)
#   between   := scope "  " verb " " pop sub " " pop sub   (product scope only)
NUM = r"(?:0|1|\.\d?[1-9])"
POP_RE = re.compile(r"^\[(" + NUM + r")\](.+)$")
DARK_RE = re.compile(r"^(.+)\?$")
KET_RE = re.compile(r"^\|(.+)⟩$")
BRA_RE = re.compile(r"^⟨(.+)\|$")
GL = r"[^\x00-\x7f⟨⟩⊗⌢›≥≤×▲▼](?:[\ufe0f\ufe0e\u20e3\U0001F3FB-\U0001F3FF])*(?:\u200d[^\x00-\x7f][\ufe0f\ufe0e]*)*"
# A scope names a thing by its stored name: a quoted pair never stands inside one.
SCOPE_NAME = rf"(?:(?!'(?:{GL})+')[^@])+"
SCOPE_RE = re.compile(rf"^(spacewheat|faction)/({SCOPE_NAME})@([0-9a-f]{{4}})$")
SUB_RE = re.compile(r"^\[(" + NUM + r")\](.+?)([₀-₉]+)$")
NOT_CANONICAL = re.compile("[️︎\U0001F3FB-\U0001F3FF]")
VERBS_BETWEEN = {"⚠", "🟰"}


def num_value(n: str) -> float:
    return float("0" + n) if n.startswith(".") else float(n)


def parse(sentence: str) -> dict:
    """Parse one line. Raises ValueError on anything off-grammar."""
    empty = {"scope": "", "ket": [], "ties": [], "pops": [], "darks": [], "asks": []}
    if sentence == "":
        return empty
    if NOT_CANONICAL.search(sentence):
        raise ValueError("non-canonical glyph (variation selector or skin tone)")
    clauses = sentence.split("  ")
    if len(clauses) == 1 and not SCOPE_RE.match(clauses[0]):
        darks = []
        for tok in clauses[0].split(" "):
            m = DARK_RE.match(tok)
            if not m:
                raise ValueError(f"unscoped line may only be dark: {tok!r}")
            darks.append(m.group(1))
        return {**empty, "darks": darks}
    scope = clauses[0]
    if not SCOPE_RE.match(scope):
        raise ValueError(f"bad scope {scope!r}")
    out = {**empty, "scope": scope}
    rest = clauses[1:]
    if not rest:
        raise ValueError("a scope with nothing said")
    if rest[0].startswith("|"):
        km = KET_RE.match(rest[0])
        if not km or len(rest) < 2:
            raise ValueError(f"bad ket {rest[0]!r}")
        for tok in rest[1].split(" "):
            m = POP_RE.match(tok)
            if not m:
                raise ValueError(f"bad population {tok!r}")
            out["pops"].append((m.group(2), m.group(1)))
        out["ket"] = [g for g, _ in out["pops"]]
        out["ties"] = parse_ket_body(km.group(1), out["ket"])
        rest = rest[2:]
    if rest and rest[0].endswith("?"):
        for tok in rest[0].split(" "):
            m = DARK_RE.match(tok)
            if not m:
                raise ValueError(f"bad dark {tok!r}")
            out["darks"].append(m.group(1))
        rest = rest[1:]
    if rest and rest[0].startswith("⟨"):
        for tok in rest[0].split(" "):
            m = BRA_RE.match(tok)
            if not m:
                raise ValueError(f"bad ask {tok!r}")
            if m.group(1) not in out["ket"]:
                raise ValueError(f"asks about {m.group(1)!r}, which the line did not bring up")
            out["asks"].append(m.group(1))
        rest = rest[1:]
    if rest:
        raise ValueError(f"unexpected clauses {rest!r}")
    return out


def parse_ket_body(body: str, glyphs: list) -> list:
    """The ket must spell the populations' glyphs in order, with ⌢ allowed only
    between two of them. Returns ties[i] = glyph i is tied to glyph i+1."""
    pos, ties = 0, []
    for i, g in enumerate(glyphs):
        if not body.startswith(g, pos):
            raise ValueError("populations do not spell the ket, glyph for glyph")
        pos += len(g)
        if i < len(glyphs) - 1:
            tied = body.startswith("⌢", pos)
            ties.append(tied)
            pos += 1 if tied else 0
    if pos != len(body):
        raise ValueError("populations do not spell the ket, glyph for glyph")
    return ties


def render(p: dict) -> str:
    """Inverse of parse: the round trip must reproduce the line exactly."""
    darks = " ".join(f"{d}?" for d in p["darks"])
    if not p["scope"]:
        return darks
    clauses = [p["scope"]]
    if p["ket"]:
        body = p["ket"][0] + "".join(("⌢" if t else "") + g for t, g in zip(p["ties"], p["ket"][1:]))
        clauses += ["|" + body + "⟩", " ".join(f"[{n}]{g}" for g, n in p["pops"])]
    if p["darks"]:
        clauses.append(darks)
    if p["asks"]:
        clauses.append(" ".join(f"⟨{a}|" for a in p["asks"]))
    return "  ".join(clauses)


def parse_between(sentence: str) -> dict:
    scope, _, body = sentence.partition("  ")
    m = SCOPE_RE.match(scope)
    if not m or m.group(1) != "spacewheat" or "⊗" not in m.group(2):
        raise ValueError(f"between lines live in a product scope: {scope!r}")
    verb, *ops = body.split(" ")
    if verb not in VERBS_BETWEEN or len(ops) < 2:
        raise ValueError(f"bad between body {body!r}")
    readings = []
    for i, tok in enumerate(ops, start=1):
        sm = SUB_RE.match(tok)
        if not sm or sm.group(3) != "".join("₀₁₂₃₄₅₆₇₈₉"[int(c)] for c in str(i)):
            raise ValueError(f"bad reading {tok!r}")
        readings.append((sm.group(2), num_value(sm.group(1))))
    if len({g for g, _ in readings}) != 1:
        raise ValueError("a between line compares one register")
    a, b = readings[0][1] - 0.5, readings[1][1] - 0.5
    want = "🟰" if a * b > 0 else "⚠"
    # Rounded numbers can sit exactly on the pole: accept either verb there.
    if a * b != 0 and verb != want:
        raise ValueError(f"{verb} but the readings lean {'same' if a * b > 0 else 'apart'}")
    return {"scope": scope, "verb": verb, "readings": readings}


def check_line(sentence: str) -> dict:
    p = parse(sentence)
    assert render(p) == sentence, "round trip changed the line"
    return p


# --- reference grammar, the block forms (docs sections 12 to 16) ---------------------
#   scope3    := scope | "ledger/" Name "@" hex4
#   form line := scope3 { "  " bclause }  |  oclause { "  " counts }  |  counts
#   glyph     := one emoji (ZWJ sequence whole); never ⟨ ⟩ ⊗ ⌢ › ≥ ≤ × ▲ ▼ or ASCII (so a digit never begins a unit)
#   count     := ( digits ["~"] | "?" ) glyph          number then unit: `4🍞`, `4~🍞`, `?🍞`
#   counts    := count [" " trend] { " " count [" " trend] }          trend := "▲" | "▼"
#   item      := glyph | count                       (a side is all glyphs or all counts)
#   operator  := "|" item { " " item } "⟩⟨" item { " " item } "|"     result left, ask right
#   corner    := "[" num ["~"] "]" "|" glyph{1,3} "⟩"                   joint population first
#   dark      := (glyph{1,2} "?") { " " … }                             a block: pairs joined
#   gate      := "⟨" glyph "|" (" ≥ " | " ≤ ") "[" num ["~"] "]"        a charge's threshold
#   now       := "now " ( "[" num ["~"] "]" | glyph "?" )               follows its gate
#   compare   := count (" ≥ " | " ≤ ") count                            ledger scope only
#   light     := "🚦" [ "✅" | "❌" ]                                   last, at most once
#   path := pair { "›" pair }     pair := glyph glyph   (a register, pole_0 first; no "/", no spaces)
CNT = rf"(?:[0-9]+~?|\?)(?:{GL})"
TREND = r"[▲▼]"
COUNTS_RE = re.compile(rf"^{CNT}(?: {TREND})?(?: {CNT}(?: {TREND})?)*$")
COUNT_RE = re.compile(rf"^([0-9]+~?|\?)({GL})$")
ITEMS_GLYPH = rf"(?:{GL})(?: (?:{GL}))*"
ITEMS_COUNT = rf"{CNT}(?: {CNT})*"
OPERATOR_RE = re.compile(rf"^\|({ITEMS_GLYPH}|{ITEMS_COUNT})⟩⟨({ITEMS_GLYPH}|{ITEMS_COUNT})\|$")
CORNER_RE = re.compile(rf"^\[({NUM})(~?)\]\|((?:{GL}){{1,3}})⟩$")
DARKTOK_RE = re.compile(rf"^((?:{GL}){{1,2}})\?$")
GATE_RE = re.compile(rf"^⟨({GL})\| ([≥≤]) \[({NUM})(~?)\]$")
NOW_RE = re.compile(rf"^now (?:\[({NUM})(~?)\]|({GL})\?)$")
COMPARE_RE = re.compile(rf"^({CNT}) ([≥≤]) ({CNT})$")
LIGHT_RE = re.compile(r"^🚦(✅|❌)?$")
SCOPE3_RE = re.compile(rf"^(spacewheat|faction|ledger)/({SCOPE_NAME})@([0-9a-f]{{4}})$")
GLYPH_ONE = re.compile(GL)
PATH_RE = re.compile(rf"^(?:{GL}){{2}}(?:›(?:{GL}){{2}})*$")


def glyphs_of(s: str) -> list:
    """Split a run of glyphs into glyphs (ZWJ sequences whole)."""
    out, pos = [], 0
    while pos < len(s):
        m = GLYPH_ONE.match(s, pos)
        if not m:
            raise ValueError(f"not a glyph run: {s!r}")
        out.append(m.group(0))
        pos = m.end()
    return out


def parse_path(s: str) -> list:
    """A written place back to its "N/S" pairs, root first."""
    if NOT_CANONICAL.search(s):
        raise ValueError("non-canonical glyph (variation selector or skin tone)")
    if not PATH_RE.match(s):
        raise ValueError(f"not a path: {s!r}")
    pairs = []
    for part in s.split("›"):
        poles = glyphs_of(part)
        if len(poles) != 2:
            raise ValueError(f"a path step is one pair of poles: {part!r}")
        pairs.append(f"{poles[0]}/{poles[1]}")
    return pairs


def render_path(pairs: list) -> str:
    return "›".join("".join(NOT_CANONICAL.sub("", pole) for pole in pair.split("/")) for pair in pairs)


def check_path(s: str) -> list:
    pairs = parse_path(s)
    assert render_path(pairs) == s, "round trip changed the path"
    return pairs


def _items(text: str):
    toks = text.split(" ")
    counted = [bool(re.match(r"[0-9?]", t)) for t in toks]
    if any(counted) and not all(counted):
        raise ValueError("an operator side is all glyphs or all counts")
    return toks


def parse_clause(c: str) -> tuple:
    """One clause of a block-form line. Returns a tagged tuple; render_clause inverts it."""
    if NOT_CANONICAL.search(c):
        raise ValueError("non-canonical glyph (variation selector or skin tone)")
    m = OPERATOR_RE.match(c)
    if m:
        return ("operator", _items(m.group(1)), _items(m.group(2)))
    m = CORNER_RE.match(c)
    if m:
        poles = glyphs_of(m.group(3))
        return ("corner", m.group(1), bool(m.group(2)), poles)
    m = GATE_RE.match(c)
    if m:
        return ("gate", m.group(1), m.group(2), m.group(3), bool(m.group(4)))
    m = NOW_RE.match(c)
    if m:
        if m.group(3):
            return ("now_dark", m.group(3))
        return ("now", m.group(1), bool(m.group(2)))
    m = COMPARE_RE.match(c)
    if m:
        return ("compare", m.group(1), m.group(2), m.group(3))
    if LIGHT_RE.match(c):
        return ("light", c)
    if COUNTS_RE.match(c):
        return ("counts", c)
    toks = c.split(" ")
    if all(DARKTOK_RE.match(t) for t in toks):
        return ("darks", [DARKTOK_RE.match(t).group(1) for t in toks])
    raise ValueError(f"not a block clause: {c!r}")


def render_clause(t: tuple) -> str:
    tag = t[0]
    if tag == "operator":
        return "|" + " ".join(t[1]) + "⟩⟨" + " ".join(t[2]) + "|"
    if tag == "corner":
        return f"[{t[1]}{'~' if t[2] else ''}]|" + "".join(t[3]) + "⟩"
    if tag == "gate":
        return f"⟨{t[1]}| {t[2]} [{t[3]}{'~' if t[4] else ''}]"
    if tag == "now":
        return f"now [{t[1]}{'~' if t[2] else ''}]"
    if tag == "now_dark":
        return f"now {t[1]}?"
    if tag == "compare":
        return f"{t[1]} {t[2]} {t[3]}"
    if tag in ("light", "counts"):
        return t[1]
    if tag == "darks":
        return " ".join(d + "?" for d in t[1])
    raise ValueError(tag)


def count_value(c: str):
    """(glyph, n or None, forecast) of one count; None is dark."""
    m = COUNT_RE.match(c)
    if not m:
        raise ValueError(f"not a count: {c!r}")
    n = m.group(1)
    if n == "?":
        return m.group(2), None, False
    return m.group(2), int(n.rstrip("~")), n.endswith("~")


def parse_form(sentence: str) -> dict:
    """Parse one line of the block forms. Raises ValueError on anything off-grammar."""
    clauses = sentence.split("  ")
    scope = ""
    if SCOPE3_RE.match(clauses[0]):
        scope, clauses = clauses[0], clauses[1:]
    if not clauses:
        raise ValueError("a scope with nothing said")
    parsed = [parse_clause(c) for c in clauses]
    kind = SCOPE3_RE.match(scope).group(1) if scope else ""
    tags = [p[0] for p in parsed]
    if kind == "ledger":
        if not set(tags) <= {"compare", "counts", "light"}:
            raise ValueError("a ledger scope holds counts, not readings")
    else:
        if "compare" in tags:
            raise ValueError("a comparison of counts is ledger business")
        # a counts clause is a verb's cost: it follows an operator, directly
        for i, t in enumerate(tags):
            if t == "counts" and (i == 0 or tags[i - 1] != "operator") and not (not scope and i == 0):
                raise ValueError("counts follow an operator (a cost) or stand in the ledger")
    if not scope and not set(tags) <= {"operator", "counts"}:
        raise ValueError("outside any scope the language is undefined: only deals and costs, no readings")
    # corners: one block, so one length, none repeated
    corners = [p for p in parsed if p[0] == "corner"]
    if corners:
        if len({len(p[3]) for p in corners}) != 1 or len({tuple(p[3]) for p in corners}) != len(corners):
            raise ValueError("corners of one block share a length and are distinct")
        if len(corners) > 8:
            raise ValueError("a cube has eight corners")
    # a gate is followed by its reading; a reading belongs to a gate; a light closes the line
    for i, t in enumerate(tags):
        if t == "gate" and (i + 1 >= len(tags) or tags[i + 1] not in ("now", "now_dark")):
            raise ValueError("a threshold needs its reading")
        if t in ("now", "now_dark") and (i == 0 or tags[i - 1] != "gate"):
            raise ValueError("a reading with no threshold")
        if t == "light" and i != len(tags) - 1:
            raise ValueError("the light closes the line")
    for p in parsed:
        if p[0] == "compare":
            count_value(p[1])
            count_value(p[3])
    return {"scope": scope, "clauses": parsed}


def render_form(p: dict) -> str:
    out = ([p["scope"]] if p["scope"] else []) + [render_clause(t) for t in p["clauses"]]
    return "  ".join(out)


def check_form(sentence: str) -> dict:
    p = parse_form(sentence)
    assert render_form(p) == sentence, "round trip changed the line"
    return p


def classify(sentence: str) -> str:
    """Which grammar reads this line: 'line' (the six forms), 'between', or 'form' (the block)."""
    try:
        check_line(sentence)
        return "line"
    except ValueError:
        pass
    try:
        parse_between(sentence)
        return "between"
    except ValueError:
        pass
    check_form(sentence)
    return "form"


def scope_tag(pairs_text: str) -> str:
    return hashlib.sha256(pairs_text.encode("utf-8")).hexdigest()[:4]


def entropy_bits(p: float) -> float:
    if p <= 0 or p >= 1:
        return 0.0
    return -(p * math.log(p) + (1 - p) * math.log(1 - p)) / math.log(2)


# --- 1. the module, headless --------------------------------------------------
GOLDEN = {
    "village": "spacewheat/Village@4ed9  |🔥👥⚙⟩  [.82]🔥 [.61]👥 [.97]⚙  ⟨👥| ⟨⚙|",
    "village_no_draws": "spacewheat/Village@4ed9  |🔥👥⚙⟩  [.82]🔥 [.61]👥 [.97]⚙",
    "village_tied": "spacewheat/Village@4ed9  |🔥⌢👥⚙⟩  [.82]🔥 [.61]👥 [.97]⚙",
    "partly_dark": "spacewheat/BioticFlux@0000  |☀⟩  [.9]☀  🌾? 🍄?  ⟨☀|",
    "no_scope": "🌾? 👥?",
    "selector": "spacewheat/StellarForges@0000  |⚙🔧⟩  [1]⚙ [.25]🔧  ⟨🔧|",
    "empty": "",
    "faction": "faction/Swift Herd@9985  |🦌⌢🌿⟩  [.71]🦌 [.88]🌿  🐇🦌?  ⟨🦌|",
    "faction_all_dark": "faction/The Demos@c9ec  👥🌾?",
    "between": "spacewheat/BioticFlux⊗StarterForest@408a  ⚠ [.82]☀₁ [.31]☀₂",
    "sampler": "spacewheat/TheDemos@0000  |🌾👥⟩  [.9]🌾 [.65]👥  ⟨👥|",
}


def _godot(script, env=None, timeout=300):
    if shutil.which("godot") is None:
        pytest.skip("godot not available on PATH")
    return subprocess.run(["godot", "--headless", "--script", script], cwd=ROOT,
                          capture_output=True, text=True, encoding="utf-8", timeout=timeout, env=env)


def _rows(stdout: str, prefix: str):
    return [json.loads(l[len(prefix) + 1:]) for l in stdout.splitlines() if l.startswith(prefix + " ")]


@pytest.fixture(scope="module")
def smoke():
    result = _godot(SMOKE)
    tail = (result.stdout + result.stderr)[-3000:]
    assert result.returncode == 0, f"glyph smoke failed:\n{tail}"
    assert "Glyph language smoke:" in result.stdout and " 0 failed" in result.stdout, tail
    assert "SCRIPT ERROR" not in result.stdout + result.stderr, tail
    return {
        "cases": {r["name"]: r for r in _rows(result.stdout, "GLYPH_CASE")},
        "tags": _rows(result.stdout, "GLYPH_TAG"),
        "voices": _rows(result.stdout, "GLYPH_VOICE"),
        "lifts": _rows(result.stdout, "GLYPH_LIFT"),
    }


def test_every_pinned_case_is_composed_verbatim(smoke):
    assert set(smoke["cases"]) == set(GOLDEN)
    for name, sentence in GOLDEN.items():
        assert smoke["cases"][name]["out"]["sentence"] == sentence, name


def test_scope_tags_are_sha256_of_the_pole_pairs(smoke):
    assert smoke["tags"]
    for row in smoke["tags"]:
        assert row["tag"] == scope_tag(row["text"]), row
    # Normalisation reaches the tag: ⚙️ and ⚙ declare the same scope.
    assert any(r["text"] == "⚙/🔧" for r in smoke["tags"])
    assert GOLDEN["village"].split("  ")[0].endswith("@" + scope_tag("🔥/❄,👥/🍞,⚙/💨"))


def test_lifts_and_bell_pair_reported_by_the_smoke(smoke):
    lifts = {r["label"]: r["counts"] for r in smoke["lifts"]}
    assert lifts["open"]["asks"] > lifts["plain"]["asks"]
    assert lifts["open"]["darks"] > lifts["plain"]["darks"]


def test_asks_follow_the_draws_and_the_binary_entropy(smoke):
    case = smoke["cases"]["village"]
    glyphs = ["🔥", "👥", "⚙"]
    want = [g for g, p, d in zip(glyphs, case["in"]["marginals"], case["in"]["draws"]) if d < entropy_bits(p)]
    assert check_line(case["out"]["sentence"])["asks"] == want


def test_every_composed_line_parses_and_round_trips(smoke):
    for name, row in smoke["cases"].items():
        sentence = row["out"]["sentence"]
        if name == "between":
            parse_between(sentence)
        else:
            check_line(sentence)


def test_every_faction_voice_line_parses(smoke):
    voices = smoke["voices"]
    assert any(v["kind"] == "faction_line" for v in voices)
    assert any(v["kind"] == "between" for v in voices)
    for v in voices:
        if v["kind"] == "between":
            parse_between(v["glyph"]["sentence"])
            continue
        p = check_line(v["glyph"]["sentence"])
        m = SCOPE_RE.match(p["scope"])
        assert m and m.group(1) == "faction" and m.group(2) == v["faction"], v
        assert p["ket"] == v["emojis"], v
        assert p["darks"] == v["darks"], v
        for (_g, n), marg in zip(p["pops"], v["marginals"]):
            assert abs(num_value(n) - marg) <= 0.005 + 1e-9, v


def test_reference_parser_refuses_off_grammar_lines():
    bad = [
        "spacewheat/Village@4ed9  |🔥👥⟩  [0.82]🔥 [.61]👥",      # leading zero
        "spacewheat/Village@4ed9  |🔥👥⟩  [.80]🔥 [.61]👥",       # trailing zero
        "spacewheat/Village@4ed9  |🔥👥⟩  [.8]🔥",                # pops don't spell the ket
        "spacewheat/Village@4ed9  |⚙️🔧⟩  [1]⚙️ [.25]🔧",         # variation selector
        "spacewheat/Village  |🔥⟩  [.8]🔥",                        # scope without a tag
        "spacewheat/Village@4ed9  |🔥⟩  [.8]🔥  ⟨👥|",             # asks about the unsaid
        "spacewheat/Village@4ed9  |🔥⟩  [.8]🔥  ⟨🔥|  🌾?",       # clauses out of order
        "|🔥👥⟩ ⟨🔥|",                                              # a ket with no scope
        "spacewheat/Village@4ed9  |⌢🔥👥⟩  [.8]🔥 [.6]👥",         # a tie with nothing before it
        "spacewheat/Village@4ed9  |🔥👥⌢⟩  [.8]🔥 [.6]👥",         # a tie with nothing after it
    ]
    for s in bad:
        with pytest.raises(ValueError):
            parse(s)
    for s in [
        "faction/X@0000  ⚠ [.8]☀₁ [.3]☀₂",                         # not a product scope
        "spacewheat/A⊗B@0000  🟰 [.8]☀₁ [.3]☀₂",                    # lean apart, says agree
        "spacewheat/A⊗B@0000  ⚠ [.8]☀₁ [.3]🌙₂",                    # two registers
    ]:
        with pytest.raises(ValueError):
            parse_between(s)


# --- 1b. the block forms ---------------------------------------------------------------
BLOCK_FORMS = {
    "count": "3🍓",
    "count_forecast": "3~🍓",
    "count_dark": "?🍓",
    "counts": "3🌾 1🧺",
    "corner3": "|🌾🐺☀⟩",
    "corner2": "|🌾🐺⟩",
    "corner1": "|🌾⟩",
    "corner4": "",
    "corner_pop": "[.41]|🌾🐺☀⟩",
    "corner_pop_forecast": "[.41~]|🌾🐺☀⟩",
    "edge": "|🍞⟩⟨🌾|",
    "deal": "|4🍞⟩⟨3🌾 1🧺|",
    "verb": "|👥⟩⟨👥|  1👥",
    "threshold": "⟨💨| ≥ [.12]  now [.08]",
    "threshold_forecast": "⟨⚙| ≥ [.4~]  now [.1~]",
    "threshold_dark": "⟨📯| ≤ [.25]  now 📯?",
    "threshold_ascii": "⟨💨| ≥ [.12]  now [.08]",
    "threshold_bad_op": "",
    "light_none": "🚦",
    "light_green": "🚦✅",
    "light_red": "🚦❌",
    "compare": "3🍓 ≥ 8🍓",
    "ledger_scope": "ledger/StarterForest@" + scope_tag("🍓"),
    "ledger_line": "ledger/StarterForest@" + scope_tag("🍓") + "  3🍓 ≥ 8🍓  🚦",
}


@pytest.fixture(scope="module")
def forms():
    result = _godot(SMOKE)
    assert result.returncode == 0, (result.stdout + result.stderr)[-2000:]
    return {r["name"]: r["out"] for r in _rows(result.stdout, "GLYPH_FORM")}


def test_every_block_form_is_written_verbatim(forms):
    assert forms == BLOCK_FORMS


def test_the_ledger_tag_hashes_its_declared_fields(forms):
    assert forms["ledger_scope"].endswith("@" + scope_tag("🍓"))
    assert scope_tag("🍓,🌾") != scope_tag("🍓")        # a field added changes the tag


def test_block_forms_parse_and_round_trip(forms):
    one_per_clause = [
        "spacewheat/Village@4ed9  [.41]|🌾🐺☀⟩  [.2]|🌾🐺🌙⟩  [.1]|🌾🦌☀⟩",
        "spacewheat/Village@4ed9  [.41~]|🌾🐺⟩  [.59~]|🌾🦌⟩",
        "spacewheat/Village@4ed9  [.76]|🌾⟩  [.24]|🍄⟩",
        "spacewheat/Village@4ed9  🌾🍄? 🐺🦌?",
        "spacewheat/Village@4ed9  🌾🍄?",
        "spacewheat/Village@4ed9  |🍞⟩⟨🌾|",
        "spacewheat/Village@4ed9  " + forms["verb"],
        "spacewheat/Village@4ed9  " + forms["threshold"] + "  " + forms["light_red"],
        "spacewheat/Village@4ed9  " + forms["threshold_forecast"] + "  " + forms["light_none"],
        "spacewheat/Village@4ed9  " + forms["threshold_dark"] + "  " + forms["light_none"],
        "spacewheat/Village@4ed9  " + forms["threshold"] + "  " + forms["light_green"],
        forms["ledger_line"],
        "ledger/Forest@0000  3~🍓 ≥ 8🍓  🚦❌",
        "ledger/Forest@0000  ?🍓 ≥ 8🍓  🚦",
        "ledger/Forest@0000  3🌾 ▲ 4🍞 ▼",
        forms["edge"],
        "|4🍞⟩⟨🌾|",                         # a bare glyph on the other side is one of it
        forms["deal"],
        forms["verb"],
        forms["counts"],
        "|2🧑‍🌾⟩⟨1🌾|",                     # a ZWJ glyph stays whole
    ]
    for line in one_per_clause:
        check_form(line)
    p = check_form("spacewheat/Village@4ed9  [.41]|🌾🐺☀⟩")
    assert p["clauses"][0] == ("corner", ".41", False, ["🌾", "🐺", "☀"])
    deal = parse_clause(forms["deal"])
    assert deal == ("operator", ["4🍞"], ["3🌾", "1🧺"])
    assert count_value("3~🍓") == ("🍓", 3, True) and count_value("?🍓") == ("🍓", None, False)
    assert glyphs_of("🧑‍🌾🐺") == ["🧑‍🌾", "🐺"]


def test_the_old_grammar_refuses_every_block_form_and_the_new_refuses_the_old():
    block_lines = [
        "spacewheat/Village@4ed9  [.41]|🌾🐺☀⟩",
        "spacewheat/Village@4ed9  |🍞⟩⟨🌾|",
        "spacewheat/Village@4ed9  ⟨💨| ≥ [.12]  now [.08]",
        "ledger/Forest@0000  3🍓 ≥ 8🍓",
        "spacewheat/Village@4ed9  3🍓",
    ]
    for s in block_lines:
        with pytest.raises(ValueError):
            parse(s)
    for s in [GOLDEN["village"], GOLDEN["partly_dark"], GOLDEN["faction"]]:
        assert classify(s) == "line"
        with pytest.raises(ValueError):       # a ket with its populations is not a block clause
            parse_form(s)
    for s in [GOLDEN["no_scope"], GOLDEN["faction_all_dark"]]:
        assert classify(s) == "line"          # dark-only lines belong to the old grammar first
    assert classify(GOLDEN["between"]) == "between"
    assert classify("spacewheat/Village@4ed9  [.41]|🌾🐺☀⟩") == "form"


def test_the_reference_parser_refuses_off_grammar_block_lines():
    bad = [
        "spacewheat/Village@4ed9  [.41]|🌾🐺☀💧⟩",                  # four poles: not a block
        "spacewheat/Village@4ed9  [.41]|🌾🐺⟩  [.2]|🌾🐺☀⟩",        # corners of two lengths
        "spacewheat/Village@4ed9  [.41]|🌾🐺⟩  [.2]|🌾🐺⟩",         # a corner twice
        "spacewheat/Village@4ed9  [0.41]|🌾🐺⟩",                    # leading zero
        "spacewheat/Village@4ed9  [.40]|🌾🐺⟩",                     # trailing zero
        "spacewheat/Village@4ed9  |4🍞 🐑⟩⟨🌾|",                    # a side is all glyphs or all counts
        "spacewheat/Village@4ed9  |🍞⟩⟨|",                          # an empty side
        "spacewheat/Village@4ed9  ⟨💨| ≥ [.12]",                    # a threshold needs its reading
        "spacewheat/Village@4ed9  now [.08]",                       # a reading needs a threshold
        "spacewheat/Village@4ed9  ⟨💨| >= [.12]  now [.08]",        # the symbol is ≥
        "spacewheat/Village@4ed9  ⟨💨| ≥ [.12]  now [.08]  🚦  1🍓", # nothing after the light
        "spacewheat/Village@4ed9  3🍓 ≥ 8🍓",                     # counts compare in the ledger only
        "ledger/Forest@0000  [.41]|🌾🐺⟩",                          # the ledger holds no readings
        "ledger/Forest@0000  |🍞⟩⟨🌾|",                             # nor operators
        "ledger/Forest  3🍓 ≥ 8🍓",                               # scope without a tag
        "3🍓 ≥ 8🍓",                                              # no scope, no ledger
        "[.41]|🌾🐺☀⟩",                                             # a reading with no scope: undefined
        "spacewheat/Village@4ed9  -3🍓",                            # counts are whole numbers
        "spacewheat/Village@4ed9  3.5🍓",
        "spacewheat/Village@4ed9  3",                              # a number with no unit
        "spacewheat/Village@4ed9  |🍞️⟩⟨🌾|",                        # variation selector
        "spacewheat/Village@4ed9  |🍞⟩⟨🌾|  1🍓  1🍓",           # counts only as a cost
    ]
    for s in bad:
        with pytest.raises(ValueError):
            parse_form(s)


def test_the_old_count_form_emoji_times_n_is_refused_everywhere():
    # Owner's ruling 12 Dec 2026: the number goes in front of its unit. No dual grammar:
    # the old spelling (unit, U+00D7, number) is read by nothing.
    t = "×"
    old = [
        f"ledger/Forest@0000  🍓{t}3 ≥ 🍓{t}8  🚦",
        f"ledger/Forest@0000  🍓{t}3~ ≥ 8🍓",
        f"ledger/Forest@0000  🍓{t}? ≥ 8🍓",
        f"|🍞{t}4⟩⟨🌾{t}3 🧺{t}1|",
        f"|🍞⟩⟨🌾|  👥{t}1",
        f"spacewheat/Village@4ed9  |4🍞⟩⟨🌾{t}3|",
        f"3🍓{t}",
    ]
    for line in old:
        with pytest.raises(ValueError):
            parse_form(line)
    for line in ["3🍓 ≥ 8🍓", "|4🍞⟩⟨3🌾 1🧺|", "|👥⟩⟨👥|  1👥", "3~🍓", "?🍓"]:
        parse_form(line) if line.startswith("|") else parse_clause(line)


# --- 2. the wiring --------------------------------------------------------------
def test_verbs_null_is_the_antimatter_pole_and_the_others_left_the_atoms():
    src = read_source("Core/Story/GlyphLanguage.gd")
    verbs = dict(re.findall(r'"(\w+)": "([^"]+)"', src.split("const VERBS := {")[1].split("}")[0]))
    assert verbs["null"] == "⚫" and verbs["creation"] == "✨"
    icons = json.loads((ROOT / "Core/Factions/data/icons.json").read_text(encoding="utf-8-sig"))
    antimatter = next(i for i in icons if i["name"] == "Antimatter")
    assert {antimatter["pole_0"], antimatter["pole_1"]} == {"⚫", "✨"}
    # The non-Strand verbs are not atoms (creation/null are, on purpose).
    atoms = set()
    for i in icons:
        atoms.update(NOT_CANONICAL.sub("", i.get(k, "")) for k in ("pole_0", "pole_1"))
    for b in json.loads((ROOT / "Core/Biomes/data/biomes.json").read_text(encoding="utf-8-sig")):
        atoms.update(NOT_CANONICAL.sub("", e) for e in b.get("emojis", []))
    for name in ("observe", "attend", "verify", "commit", "possibility", "resonance",
                 "tension", "reflect", "trace", "strand", "braid"):
        assert verbs[name] not in atoms, (name, verbs[name])


def test_surfaces_read_their_own_speakers():
    engine = read_source("Core/Story/StoryEngine.gd")
    assert "func story_chatter(" in engine and "func faction_lines_for_biome(" in engine
    assert "func between_chatter(" in engine
    # B uses the market's connection rule.
    b_query = engine.split("func faction_lines_for_biome(")[1].split("\nfunc ")[0]
    assert "FactionBiomeMap.factions_for_biome_by_signature(biome)" in b_query
    assert "FactionBiomeMap.factions_for_biome_by_signature" in read_source("Core/Markets/MarketLattice.gd")
    b = read_source("UI/Overlays/BiomeInspectorOverlay.gd")
    assert "engine.faction_lines_for_biome(_active_biome" in b
    n = read_source("UI/Overlays/InspectorOverlay.gd")
    assert "se.between_chatter(" in n and 'entry["glyph_sentence"]' in n
    x = read_source("UI/Overlays/ControlsOverlay.gd")
    assert "engine.story_chatter(6)" in x
    assert "engine.recent_chatter(6)" not in x.replace("return engine.recent_chatter(6)", "")


def test_the_language_module_is_pure():
    src = read_source("Core/Story/GlyphLanguage.gd")
    assert src.startswith("extends RefCounted")
    for forbidden in ("get_node", "/root/", "randf", "randi", "Engine.", "signal "):
        assert forbidden not in src, forbidden
    assert "\nvar " not in src, "no module state"


# --- 3. in game -------------------------------------------------------------------
@pytest.mark.skipif(os.environ.get("SW_SKIP_LONG") == "1",
                    reason="SW_SKIP_LONG=1 — in-game chatter boot skipped")
def test_in_game_chatter_speaks_the_glyph_language(tmp_path):
    """Boot the real game headless (the rig's AppRoot path), let the StoryEngine tick,
    and read back what it said. user:// is redirected into tmp_path and the probe
    refuses to boot if the redirect did not take."""
    env = dict(os.environ)
    env["APPDATA"] = str(tmp_path)          # Windows: user:// lives under %APPDATA%
    env["XDG_DATA_HOME"] = str(tmp_path)    # Linux / macOS
    env["SW_PROBE_USER_DIR_PREFIX"] = str(tmp_path)
    result = _godot(PROBE, env=env)
    tail = (result.stdout + result.stderr)[-3000:]
    assert result.returncode == 0, f"probe failed:\n{tail}"
    assert "SCRIPT ERROR" not in result.stdout + result.stderr, tail
    chatter = _rows(result.stdout, "GLYPH_CHATTER")
    lines = _rows(result.stdout, "GLYPH_LINE")
    assert chatter, f"no biome chatter in a minute of play:\n{tail}"
    assert lines, f"no faction spoke in a minute of play:\n{tail}"
    for ev in chatter:
        p = check_line(ev["glyph"]["sentence"])
        if ev.get("biome"):
            m = SCOPE_RE.match(p["scope"])
            assert m and m.group(1) == "spacewheat" and m.group(2) == ev["biome"], ev
    speakers = set()
    for ev in lines:
        if ev["kind"] == "between":
            parse_between(ev["glyph"]["sentence"])
            continue
        p = check_line(ev["glyph"]["sentence"])
        assert p["ket"] == ev["emojis"] and p["darks"] == ev["darks"], ev
        speakers.add(ev["faction"])
    assert "orphaned_icons" not in speakers
    assert any(ev.get("story") for ev in lines), "the Story room heard nobody"
    assert re.search(r"^GLYPH_B \S+ [1-9]", result.stdout, re.M), "B found no connected faction's line"


# --- the quoted faction name -------------------------------------------------
#   fname  := [ Name " " ] fshort          without the Name it is the short form
#   fshort := "'" glyph [WJ] glyph "'"     south pole first, then north pole,
#                                          both canonical (no variation selector)
#   Name  := letters, with ' and - and single spaces; it begins with a letter
#   WJ    := U+2060, layout only: it holds the pair on one line, and only there
# Inside the quotes the order is south then north; every bare pole pair elsewhere
# stays north first. Name is the faction's stored English name.
LETTER = r"[^\W\d_]"
FNAME_RE = re.compile(rf"(?:({LETTER}(?:{LETTER}|['\-]| (?={LETTER}))*) )?'([^' ]+)'")
WORD_JOINER = "\u2060"
FACTION_NAME_PROBE = "tests/faction_name_probe.gd"


def parse_faction_name(text: str) -> dict:
    m = FNAME_RE.fullmatch(text)
    if not m:
        raise ValueError(f"not a quoted faction name: {text!r}")
    if NOT_CANONICAL.search(m.group(2)):
        raise ValueError(f"non-canonical glyph in a naming pair: {text!r}")
    body = m.group(2)
    if WORD_JOINER in body:
        halves = [glyphs_of(h) for h in body.split(WORD_JOINER)]
        if [len(h) for h in halves] != [1, 1]:
            raise ValueError(f"a word joiner stands only between the two poles: {text!r}")
        pair = halves[0] + halves[1]
    else:
        pair = glyphs_of(body)
    if len(pair) != 2:
        raise ValueError(f"a faction's naming pair is two glyphs, got {len(pair)}: {text!r}")
    if any(unicodedata.category(g[0]) != "So" for g in pair):
        raise ValueError(f"a pole is an emoji: {text!r}")
    return {"name": m.group(1) or "", "south": pair[0], "north": pair[1]}


def render_faction_name(p: dict) -> str:
    pair = f"'{p['south']}{p['north']}'"
    return f"{p['name']} {pair}" if p["name"] else pair


def test_the_reference_parser_reads_the_quoted_faction_name():
    p = parse_faction_name("Debt Wardens '\u26d3\U0001F4B8'")
    assert p == {"name": "Debt Wardens", "south": "\u26d3", "north": "\U0001F4B8"}
    assert render_faction_name(p) == "Debt Wardens '\u26d3\U0001F4B8'"
    apostrophe = "Millwright's Union '\U0001F35E\U0001F465'"
    assert parse_faction_name(apostrophe) == {
        "name": "Millwright's Union", "south": "\U0001F35E", "north": "\U0001F465"}
    assert render_faction_name(parse_faction_name(apostrophe)) == apostrophe
    joined = "Debt Wardens '\u26d3\u2060\U0001F4B8'"
    assert parse_faction_name(joined) == p
    for bad in ["faction/Debt Wardens@0a1f '\u26d3\U0001F4B8'", "Debt Wardens  '\u26d3\U0001F4B8'",
                "  '\u26d3\U0001F4B8'", "\u26d3 '\u26d3\U0001F4B8'", "Debt Wardens '\u26d3\U0001F4B8'\n",
                "Debt Wardens '\u00e9\u00fc'", "Debt Wardens '\u2014\u2014'", "Debt Wardens '\u2019\u2018'",
                "Debt Wardens '\u2060\u26d3\U0001F4B8'", "Debt Wardens '\u26d3\U0001F4B8\u2060'",
                "Debt Wardens '\u26d3\u2060\u2060\U0001F4B8'", "Debt Wardens '\u26d3\u2060'",
                "Debt\u2060 Wardens '\u26d3\U0001F4B8'",
                "Debt Wardens", "Debt Wardens ''", "Debt Wardens '\u26d3'",
                "Debt Wardens '\u26d3\U0001F4B8\U0001F4B8'", "Debt Wardens \u26d3\U0001F4B8",
                "Debt Wardens 'ab'", "Debt Wardens '\u26d3\ufe0f\U0001F4B8'"]:
        with pytest.raises(ValueError):
            parse_faction_name(bad)


def test_the_reference_parser_reads_the_quoted_pair_alone():
    p = parse_faction_name("'\u26d3\U0001F4B8'")
    assert p == {"name": "", "south": "\u26d3", "north": "\U0001F4B8"}
    assert render_faction_name(p) == "'\u26d3\U0001F4B8'"
    assert parse_faction_name("'\u26d3\u2060\U0001F4B8'") == p
    for bad in ["''", "'\u26d3'", "'\u26d3\U0001F4B8\U0001F4B8'", "'ab'", "\u26d3\U0001F4B8",
                "'\u26d3\U0001F4B8", "\u26d3\U0001F4B8'", "'\u26d3 \U0001F4B8'", "'\u26d3\ufe0f\U0001F4B8'",
                "'\u2060\u26d3\U0001F4B8'", "'\u26d3\U0001F4B8\u2060'", "'\u26d3\u2060\u2060\U0001F4B8'",
                "'\u26d3\u2060'", "\u2060'\u26d3\U0001F4B8'",
                " '\u26d3\U0001F4B8'", "'\u26d3\U0001F4B8' ", "x'\u26d3\U0001F4B8'", "'\u26d3\U0001F4B8'x",
                "'\u26d3\U0001F4B8'\n", "\u26d3 '\u26d3\U0001F4B8'"]:
        with pytest.raises(ValueError):
            parse_faction_name(bad)


@pytest.mark.parametrize("name", ["Debt Wardens '\u26d3\U0001F4B8'", "Debt Wardens '\u26d3\u2060\U0001F4B8'",
                                  "'\u26d3\U0001F4B8'"])
def test_a_scope_refuses_a_dressed_name(name):
    said = "  |\u26d3\u27e9  [1]\u26d3"
    check_line("faction/Debt Wardens@0a1f" + said)
    check_line("faction/Millwright's Union@0a1f" + said)
    with pytest.raises(ValueError):
        parse("faction/" + name + "@0a1f" + said)
    for kind in ("faction", "ledger", "spacewheat"):
        with pytest.raises(ValueError):
            parse_form(kind + "/" + name + "@0a1f  \U0001F6A6")


def test_every_faction_is_written_with_its_naming_pair_south_then_north():
    result = _godot(FACTION_NAME_PROBE)
    tail = (result.stdout + result.stderr)[-3000:]
    assert result.returncode == 0, f"faction name probe failed:\n{tail}"
    assert "SCRIPT ERROR" not in result.stdout + result.stderr, tail
    rows = _rows(result.stdout, "FACTION_NAME")
    data = json.loads((ROOT / "Core/Factions/data/factions.json").read_text(encoding="utf-8"))
    real = [f for f in data if f["name"] != "orphaned_icons"]
    by_name = {r["name"]: r["written"] for r in rows}
    joined = {r["name"]: r["joined"] for r in rows}
    for f in real:
        written = by_name[f["name"]]
        p = parse_faction_name(written)
        assert render_faction_name(p) == written
        assert p["name"] == f["name"]
        assert p["south"] == NOT_CANONICAL.sub("", f["name_icon"]["pole_1"]), f["name"]
        assert p["north"] == NOT_CANONICAL.sub("", f["name_icon"]["pole_0"]), f["name"]
        # the form a wrapping label prints: the same name, one joiner between the poles
        held = joined[f["name"]]
        assert parse_faction_name(held) == p, f["name"]
        assert held == written.replace(p["south"] + p["north"], p["south"] + WORD_JOINER + p["north"]), f["name"]
        assert held.count(WORD_JOINER) == 1, f["name"]
    assert by_name["orphaned_icons"] == "orphaned_icons"


def _authored_rows() -> list:
    return json.loads(read_source("Core/Campaign/campaign.json"))["world_tree"]["nodes"]


def test_every_authored_place_writes_a_path_that_round_trips():
    rows = _authored_rows()
    assert rows
    for row in rows:
        canonical = [NOT_CANONICAL.sub("", pair) for pair in row["path"]]
        assert parse_path(render_path(row["path"])) == canonical, row["name"]
        assert check_path(render_path(row["path"])) == canonical, row["name"]


@pytest.mark.parametrize("bad", ["👥", "👥/🌾", "👥🌾 › 💰⚙", "👥🌾›"])
def test_a_path_refuses_a_lone_pole_a_slash_and_a_space(bad):
    with pytest.raises(ValueError):
        parse_path(bad)
