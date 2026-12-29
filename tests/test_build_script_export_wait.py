"""tools/build.ps1 waits for the export, windowless Godot or not, and exits with its code.

The stand-in Godot is a real windowless (GUI subsystem) exe: PowerShell starts one and
moves on unless the script makes it wait. It runs in a throwaway repo, so nothing in
this checkout is built or emptied.
"""
import os
import shutil
import subprocess
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
PWSH = shutil.which("pwsh")
GCC = shutil.which("gcc")

pytestmark = pytest.mark.skipif(
    os.name != "nt" or not PWSH or not GCC,
    reason="needs Windows, pwsh and gcc (a windowless exe is a Windows thing)",
)

# Answers --version and --import. On --export-release it takes 3 s, writes the Windows
# preset's two outputs beside the path it was given, and exits with FAKE_EXPORT_EXIT.
FAKE_GODOT_C = r"""
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <windows.h>
int main(int argc, char **argv) {
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "--version")) { puts("4.6.2.stable.fake"); return 0; }
        if (!strcmp(argv[i], "--export-release")) {
            char path[2048];
            const char *code = getenv("FAKE_EXPORT_EXIT");
            Sleep(3000);
            strcpy(path, argv[argc - 1]);
            FILE *f = fopen(path, "wb"); if (!f) return 90; fclose(f);
            char *slash = strrchr(path, '\\');
            strcpy(slash + 1, "libquantummatrix.windows.template_release.x86_64.dll");
            f = fopen(path, "wb"); if (!f) return 91; fclose(f);
            return code ? atoi(code) : 0;
        }
    }
    return 0;
}
"""

NATIVE = [
    "native/bin/windows/libquantummatrix.windows.template_release.x86_64.dll",
    "native/bin/windows/libquantummatrix.windows.template_debug.x86_64.dll",
]


@pytest.fixture(scope="module")
def fake_godot(tmp_path_factory):
    d = tmp_path_factory.mktemp("fake_godot")
    (d / "fake.c").write_text(FAKE_GODOT_C)
    exe = d / "godot_windowless.exe"
    subprocess.run([GCC, "-static", "-mwindows", "-o", str(exe), str(d / "fake.c")], check=True)
    return exe


@pytest.fixture
def repo(tmp_path):
    r = tmp_path / "repo"
    (r / "tools").mkdir(parents=True)
    for name in ("build.ps1", "release.ps1"):
        shutil.copy(ROOT / "tools" / name, r / "tools" / name)
    (r / "project.godot").write_text('config/version="0.0.0"\n')
    for n in NATIVE:
        (r / n).parent.mkdir(parents=True, exist_ok=True)
        (r / n).write_bytes(b"stand-in")
    git = ["git", "-c", "user.name=t", "-c", "user.email=t@t.invalid", "-c", "core.autocrlf=false"]
    for args in (["init", "-q"], ["add", "."], ["commit", "-qm", "stand-in"]):
        subprocess.run(git + args, cwd=r, check=True)
    return r


def _run(repo, script, args, exit_code, **env):
    return subprocess.run(
        [PWSH, "-NoProfile", "-File", str(repo / "tools" / script), *args],
        cwd=repo, capture_output=True, text=True, timeout=120,
        env={**os.environ, "FAKE_EXPORT_EXIT": str(exit_code), **env},
    )


def test_build_waits_for_a_windowless_godot(repo, fake_godot):
    out = repo / "out"
    r = _run(repo, "build.ps1", ["-Preset", "windows", "-Godot", str(fake_godot), "-Out", str(out)], 0)
    assert r.returncode == 0, r.stdout + r.stderr
    assert (out / "SpaceWheat.exe").exists()


def test_build_exits_with_the_exports_code(repo, fake_godot):
    out = repo / "out"
    r = _run(repo, "build.ps1", ["-Preset", "windows", "-Godot", str(fake_godot), "-Out", str(out)], 7)
    assert r.returncode == 7, r.stdout + r.stderr


def test_release_stops_on_a_failed_export(repo, fake_godot):
    r = _run(repo, "release.ps1", ["-Channel", "windows", "-DryRun", "-AllowUntagged"], 7,
             GODOT4=str(fake_godot))
    assert r.returncode != 0, r.stdout + r.stderr
    assert "build.ps1 exited 7" in r.stdout + r.stderr
    assert not (repo / "build" / "release" / "windows" / "VERSION.txt").exists()
