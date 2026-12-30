"""FieldWaterfall: the model and the geometry, on scripted histories.

Runs tests/field_waterfall_probe.gd under Godot; it fails, not skips, when Godot is missing.
The pixels are not proved here: a headless run reads arrays, counts, colours and uniforms.
"""
import json
import os
import subprocess

from conftest import ROOT, godot_or_fail


def test_the_waterfall_builds_the_record(tmp_path):
    godot_or_fail()
    tmp = str(tmp_path)
    env = dict(os.environ, APPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
               SW_PROBE_USER_DIR_PREFIX=tmp)
    run = subprocess.run(
        ["godot", "--headless", "--path", str(ROOT), "--audio-driver", "Dummy",
         "--script", "tests/field_waterfall_probe.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=300)
    out = run.stdout
    assert run.returncode == 0, out
    assert "PASS" in out.splitlines(), out
    assert "SCRIPT ERROR" not in out and "SHADER ERROR" not in out, out
    line = next(l for l in out.splitlines() if l.startswith('{"build_us_'))
    times = json.loads(line)
    print(times)
    assert times["build_us_2h"] > 0 and times["build_us_cap"] > 0
