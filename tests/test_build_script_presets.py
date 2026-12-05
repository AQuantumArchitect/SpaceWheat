"""tools/build.ps1 must name real export presets and real, tracked native binaries."""
import re
import subprocess
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = (ROOT / "tools" / "build.ps1").read_text(encoding="utf-8")
CFG = (ROOT / "export_presets.cfg").read_text(encoding="utf-8")


def test_linux_preset_matches_export_presets():
    assert "'linux'" in SCRIPT.split("ValidateSet(")[1].split(")")[0]
    m = re.search(r"\$Presets\['linux'\] = @\{ Name='([^']+)'; File='([^']+)'", SCRIPT)
    assert m, "no linux preset in build.ps1"
    name, out = m.groups()
    block = re.search(r'name="%s"\nplatform="Linux/X11".*?export_path="([^"]+)"' % re.escape(name), CFG, re.S)
    assert block, f"export_presets.cfg has no Linux preset named {name!r}"
    assert Path(block.group(1)).name == out


def test_linux_native_binary_is_committed():
    m = re.search(r"\$Presets\['linux'\].*?Native=@\('([^']+)'\)", SCRIPT, re.S)
    assert m
    r = subprocess.run(["git", "ls-files", "--error-unmatch", m.group(1)], cwd=ROOT, capture_output=True)
    assert r.returncode == 0, f"{m.group(1)} is not tracked"


def test_no_workflow_builds_linux():
    for wf in (ROOT / ".github" / "workflows").glob("*.yml"):
        assert "-Preset linux" not in wf.read_text(encoding="utf-8"), wf.name
