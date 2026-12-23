"""The save store's fixes: saves newer than this build are refused, the density-matrix codec
owns its buffers, and the version peek reads a large file's header line by line.

The first group reads the source. The second runs tests/save_store_fixes_probe.gd under
Godot with its own user directory; it fails, not skips, when Godot is missing.
"""
import os
import subprocess

import pytest

from conftest import ROOT, godot_or_fail, read_source


def _func_body(rel_path: str, name: str) -> str:
    return read_source(rel_path).split(f"func {name}(", 1)[1].split("\nfunc ", 1)[0].split("\nstatic func ", 1)[0]


def test_a_save_newer_than_this_build_is_not_compatible():
    body = _func_body("Core/GameState/SaveStore.gd", "is_save_compatible")
    assert "version >= MIN_COMPATIBLE_SAVE_VERSION" in body
    assert "version <= GameState.CURRENT_SAVE_VERSION" in body


# The whole buffer expression: the functions also copy the Dictionary that holds it, so a
# bare ".duplicate()" would be found with the buffer copy gone.
@pytest.mark.parametrize("name, buffer_copy", [
    ("_encode_complex_matrix", 'encoded.data = encoded.data.duplicate()'),
    ("_decode_complex_matrix", 'PackedFloat64Array(encoded.get("data", [])).duplicate()'),
])
def test_both_codec_functions_copy_their_buffers(name, buffer_copy):
    assert buffer_copy in _func_body("Core/GameState/GameStateSerializer.gd", name)


@pytest.fixture(scope="module")
def probe(tmp_path_factory):
    godot_or_fail("save store probe")
    tmp = str(tmp_path_factory.mktemp("sw_save_store_fixes"))
    env = dict(os.environ, APPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
               SW_PROBE_USER_DIR_PREFIX=tmp)
    result = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script",
         "tests/save_store_fixes_probe.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=120)
    return result


def test_the_probe_passes_and_decodes_no_half_character(probe):
    out = probe.stdout
    assert probe.returncode == 0, out
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out
    assert "Unicode" not in out, out
    assert "Save store fixes probe:" in out and ", 0 failed" in out, out
