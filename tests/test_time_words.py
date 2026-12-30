"""The words about time (guide page, banner) follow the hat table. Fails, not skips, without Godot."""
import os
import re
import subprocess

from conftest import ROOT, godot_or_fail, read_source


def test_the_guide_page_and_the_banner_tell_time_as_built(tmp_path):
    godot_or_fail("time words probe")
    tmp = str(tmp_path)
    env = dict(os.environ, APPDATA=tmp, XDG_DATA_HOME=tmp, XDG_CONFIG_HOME=tmp,
               SW_PROBE_USER_DIR_PREFIX=tmp)
    probe = subprocess.run(
        ["godot", "--headless", "--audio-driver", "Dummy", "--script", "tests/time_words_probe.gd"],
        cwd=ROOT, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        text=True, encoding="utf-8", errors="replace", timeout=300)
    out = probe.stdout
    assert probe.returncode == 0, out[-8000:]
    assert "SCRIPT ERROR" not in out and "Parse Error" not in out, out[-8000:]
    assert "Time words probe:" in out and ", 0 failed" in out, out[-8000:]


def test_no_resume_step_names_a_key_of_its_own():
    """A resume step wears the hat that carries Pause and reads its key from the table."""
    guide = read_source("Core/Campaign/Guide.gd")
    assert not re.search(r'\["resume",\s*"', guide)
    assert guide.count('["resume", _verb_key_of("pause")]') == guide.count('"resume")')
