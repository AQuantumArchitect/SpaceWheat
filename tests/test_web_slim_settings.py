"""Web-Slim (the GitHub Pages touch demo) keeps the settings a small touchscreen needs (#157).

Pages sends no COOP/COEP headers, so the slim build only starts because it ships
Godot's NON-threaded engine plus libquantummatrix.nothreads.wasm. A later export
that quietly flipped threads back on would ship a page that cannot boot there.
The touch side matters too: taps must arrive as clicks and the canvas must
follow the window. These are text checks with no Godot needed, so they run on
every pytest floor.

What the shell does NOT need to do itself (checked against the 4.6 web runtime):
the engine gives the canvas tabIndex 0, focuses it on touchstart and on
mousedown (so a tap after an alt-tab gets keyboard focus back), and with
canvas_resize_policy=2 it re-sizes the canvas to innerWidth x innerHeight every
frame, which covers a mid-session resize or a browser bar that slides away.
The shell's job is to let that happen: no margins, a block canvas, no page
scroll, no browser touch gestures.
"""

import configparser
import re

from conftest import ROOT, read_source


def _slim_options():
    presets = configparser.ConfigParser(interpolation=None)
    presets.read(ROOT / "export_presets.cfg", encoding="utf-8")
    section = next(s for s in presets if presets[s].get("name") == '"Web-Slim"')
    return presets[section], presets[f"{section}.options"]


def _project_setting(key: str) -> str:
    m = re.search(rf"^{re.escape(key)}=(.+)$", read_source("project.godot"), re.M)
    assert m, f"{key} missing from project.godot"
    return m.group(1).strip()


def test_web_slim_ships_the_non_threaded_engine():
    preset, options = _slim_options()
    assert preset["platform"] == '"Web"'
    assert options["variant/thread_support"] == "false", (
        "Web-Slim must stay non-threaded: GitHub Pages cannot send COOP/COEP, so a "
        "threaded export needs SharedArrayBuffer and never starts there"
    )
    assert options["variant/extensions_support"] == "true", "the physics is a GDExtension"
    # The threaded physics build must not ride along; the nothreads one must.
    excluded = preset["exclude_filter"]
    assert "native/bin/web/libquantummatrix.wasm" in excluded
    assert "libquantummatrix.nothreads.wasm" not in excluded
    ext = read_source("quantum_matrix.gdextension")
    assert re.search(
        r'^web\.nothreads\.wasm32\s*=\s*"res://native/bin/web/libquantummatrix\.nothreads\.wasm"',
        ext, re.M,
    ), "the non-threaded engine needs its own explicit GDExtension entry"


def test_web_slim_canvas_follows_the_window_and_takes_focus():
    _, options = _slim_options()
    assert options["html/canvas_resize_policy"] == "2", "adaptive: canvas tracks the window"
    assert options["html/focus_canvas_on_start"] == "true"
    assert options["html/custom_html_shell"] == '"res://web/spacewheat_shell.html"'
    # The virtual keyboard pops over the farm on every tap; the game takes no text.
    assert options["html/experimental_virtual_keyboard"] == "false"


def test_taps_arrive_as_clicks_and_the_view_stretches():
    # project.godot stores these under [input_devices] as pointing/...
    assert "\n[input_devices]\n" in read_source("project.godot")
    assert _project_setting("pointing/emulate_mouse_from_touch") == "true", (
        "a tap on a touchscreen must reach Controls as a left click"
    )
    assert _project_setting("pointing/emulate_touch_from_mouse") == "false", (
        "mouse-to-touch emulation would double every desktop click"
    )
    assert _project_setting("window/stretch/mode") == '"canvas_items"'
    assert _project_setting("window/stretch/aspect") == '"expand"'


def test_shell_lets_the_canvas_fill_a_small_window():
    shell = read_source("web/spacewheat_shell.html")
    viewport = re.search(r'<meta name="viewport" content="([^"]+)"', shell)
    assert viewport, "the shell needs a viewport meta"
    assert "width=device-width" in viewport.group(1)
    assert "user-scalable=no" in viewport.group(1), "pinch-zoom would fight the farm's gestures"

    css = shell.split("</style>", 1)[0]
    assert re.search(r"html, body, #canvas \{[^}]*margin: 0;[^}]*padding: 0;[^}]*border: 0;", css)
    body = re.search(r"\nbody \{([^}]*)\}", css).group(1)
    assert "overflow: hidden" in body, "a scrollbar would steal width from the canvas"
    assert "touch-action: none" in body, "browser pan/zoom must not eat the taps"
    canvas = re.search(r"\n#canvas \{([^}]*)\}", css).group(1)
    assert "display: block" in canvas, "an inline canvas leaves a baseline gap"
    # The engine owns the canvas size (resize policy 2); a fixed CSS size would
    # pin it to one window and break the resize.
    assert not re.search(r"#canvas[^{]*\{[^}]*\b(width|height)\s*:", css)


def test_slim_export_script_refuses_a_threaded_or_incomplete_bundle():
    script = read_source("scripts/build-web-slim.sh")
    assert "GODOT_THREADS_ENABLED = false" in script, (
        "the export script must check the generated index.html is non-threaded"
    )
    for artifact in ("index.html", "index.pck", "index.wasm", "libquantummatrix.nothreads.wasm"):
        assert artifact in script
    assert 'touch "$OUT/.nojekyll"' in script
    workflow = read_source(".github/workflows/pages-slim.yml")
    assert "./scripts/build-web-slim.sh" in workflow, "Pages must build with the checked script"
