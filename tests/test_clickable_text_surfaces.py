"""The page pager and reference-surface rows/pagers use ClickableText (#294).

Source contract in the style of test_click_wire_touch.py: the pager every
panel carries (the pointer door to the page host) and the V, M and Inspector
row/pager sites attach through ClickableText (the page pager as LINK, row
select and card page arrows as ACTION), keep their callbacks, and none of the
surface files wires a bare ClickWire.attach. The runtime half (group, cursor,
style tag, one release = one step) lives in
tests/click_ladder_smoke.gd::_check_v_surface_clickable_text.
"""
import re

import pytest

from conftest import read_source

SURFACE = "UI/Core/Surface.gd"
CHROME = "UI/Core/OverlayChrome.gd"
BASE = "UI/Core/OverlayBase.gd"
ATLAS = "UI/Overlays/QubitAtlasOverlay.gd"
INSPECTOR = "UI/Overlays/InspectorOverlay.gd"
MAP_META = "UI/Overlays/MapMetaOverlay.gd"

MIGRATED = [SURFACE, ATLAS, INSPECTOR, MAP_META]

# (file, target variable, kind, callback) for every migrated attach site.
SITES = [
    (ATLAS, "prev_lbl", "ACTION", "_step_page"),
    (ATLAS, "next_lbl", "ACTION", "_step_page"),
    (ATLAS, "card", "ACTION", "_select_card"),
    (INSPECTOR, "net_row", "ACTION", "_select_network_edge"),
    (MAP_META, "eig_row", "ACTION", "_select_eigen_row"),
]


def _func_body(src: str, name: str) -> str:
    start = src.index(f"func {name}(")
    nxt = re.search(r"^(?:static )?func ", src[start + 1:], re.M)
    return src[start:start + 1 + nxt.start()] if nxt else src[start:]


def _attach_call(src: str, target: str) -> str:
    """The full ClickableText.attach(...) call on `target`, across line breaks."""
    m = re.search(r"ClickableText\.attach\(\s*" + re.escape(target) + r"\s*,", src)
    assert m, f"no ClickableText.attach({target}, ...)"
    depth, i = 0, src.index("(", m.start())
    for j in range(i, len(src)):
        if src[j] == "(":
            depth += 1
        elif src[j] == ")":
            depth -= 1
            if depth == 0:
                return src[m.start():j + 1]
    raise AssertionError(f"unbalanced attach call on {target}")


def _top_level_arg_count(call: str) -> int:
    inner = call[call.index("(") + 1:-1]
    depth, count = 0, 1
    for ch in inner:
        if ch in "([{":
            depth += 1
        elif ch in ")]}":
            depth -= 1
        elif ch == "," and depth == 0:
            count += 1
    return count


@pytest.mark.parametrize("path", MIGRATED)
def test_no_bare_clickwire_attach(path: str) -> None:
    assert "ClickWire.attach" not in read_source(path), path


@pytest.mark.parametrize("path,target,kind,callback", SITES)
def test_site_attaches_through_clickable_text(path, target, kind, callback) -> None:
    call = _attach_call(read_source(path), target)
    assert f"ClickableText.Kind.{kind}" in call, call
    assert f"{callback}.bind(" in call, call
    # ClickableText passes the release position; the old no-arg callbacks drop it.
    assert ".unbind(1)" in call, call
    # Exactly three arguments: the release edge is ClickableText's default, and
    # any fourth (on_press) argument would change it.
    assert _top_level_arg_count(call) == 3, call


def test_page_pager_is_a_link_to_the_page_host() -> None:
    body = _func_body(read_source(CHROME), "page_button")
    call = _attach_call(body, "chip")
    assert "ClickableText.Kind.LINK" in call, call
    assert "action.unbind(1)" in call, call
    assert _top_level_arg_count(call) == 3, call
    assert "ClickWire.attach" not in body
    base = read_source(BASE)
    nav = _func_body(base, "install_menu_navigation")
    for button in ('"‹", "Previous page", step.bind(-1)', '"Farm", "Return to Farm", go_home',
                   '"›", "Next page", step.bind(1)'):
        assert f"OverlayChrome.page_button({button})" in nav, button


def test_no_surface_grows_a_tab_row_again() -> None:
    # Pages open through the page host only; no frame tab row or tab key returns.
    for path in (SURFACE, ATLAS, INSPECTOR, MAP_META):
        src = read_source(path)
        assert "_build_frame_tab_row" not in src and "TAB_ROW" not in src, path


def test_row_and_pager_sites_live_in_their_builders() -> None:
    atlas = read_source(ATLAS)
    pager = _func_body(atlas, "_make_nav_pager")
    assert "_step_page.bind(-1)" in _attach_call(pager, "prev_lbl")
    assert "_step_page.bind(1)" in _attach_call(pager, "next_lbl")
    assert '"NavPagerPrev"' in pager and '"NavPagerNext"' in pager
    assert "_select_card.bind(i - start)" in _attach_call(
        _func_body(atlas, "_build_lexicon_body"), "card")
    assert "_select_network_edge.bind(i)" in _attach_call(
        _func_body(read_source(INSPECTOR), "_build_network_view"), "net_row")
    assert "_select_eigen_row.bind(abs_i)" in _attach_call(
        _func_body(read_source(MAP_META), "_render_eigen_rows"), "eig_row")


def test_clickable_text_keeps_release_edge_and_shared_dedupe() -> None:
    src = read_source("UI/Core/ClickableText.gd")
    sig = src.split("static func attach(")[1].split(")")[0]
    assert "on_press := false" in sig
    assert "ClickWire.is_release(event)" in src and "ClickWire.is_press(event)" in src


def test_design_doc_marks_these_done_and_keeps_the_rest_open() -> None:
    doc = read_source("docs/design/CLICKABLE_TEXT.md")
    done = [ln for ln in doc.split("\n- ") if ln.startswith("[x]")]
    assert any("page_button" in d and "QubitAtlasOverlay" in d
               and "InspectorOverlay" in d and "MapMetaOverlay" in d for d in done)
    open_menus = [ln for ln in doc.split("\n- ") if ln.startswith("[ ] Menus and panels")]
    assert open_menus, "menus and panels item stays open for the rest"
    for name in ("EscapeMenu", "ControlsOverlay", "QuestBoard"):
        assert name in open_menus[0], name
