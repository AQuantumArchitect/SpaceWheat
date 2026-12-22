"""Exercise the Windows CI boot gate independently of the manual export job."""
import os
import re
import subprocess
import textwrap

import pytest

from conftest import read_source


JOB = read_source(".github/workflows/ci.yml").split("\n  test:\n", 1)[1].split("\n  build:\n", 1)[0]


def test_ci_uses_local_windows_godot():
    assert "runs-on: [self-hosted, Windows, fenrir, godot]" in JOB
    assert "Godot_v${GODOT_VERSION}_win64_console.exe" in JOB
    assert "SW_GODOT_BIN GODOT_BIN GODOT4" in JOB
    assert '"$root/bin" >> "$GITHUB_PATH"' in JOB
    assert "curl " not in JOB


def test_python_setup_avoids_the_windows_machine_installer():
    assert "actions/setup-python@" not in JOB
    assert "uses: astral-sh/setup-uv@" in JOB
    assert 'uv venv --managed-python --python 3.12 "$venv"' in JOB
    assert 'uv pip install --python "$venv/Scripts/python.exe" pytest pytest-timeout psutil' in JOB
    assert 'cygpath -w "$venv/Scripts" >> "$GITHUB_PATH"' in JOB


def test_windows_test_suite_can_run_local_powershell_scripts():
    body = JOB.split("      - name: Test suite", 1)[1].split("\n      - ", 1)[0]
    env = re.split(r"\n        \S", body.split("        env:\n", 1)[1], maxsplit=1)[0]
    assert "          PSExecutionPolicyPreference: RemoteSigned" in env.splitlines()


def test_pytest_temp_is_private_to_each_attempt():
    suite = JOB.split("- name: Test suite", 1)[1]
    assert 'Join-Path $env:RUNNER_TEMP "pytest-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"' in suite
    assert 'python -m pytest' in suite and '--basetemp "$base"' in suite


@pytest.mark.parametrize("message,code", [
    ("booted", 0), ("SCRIPT ERROR", 0), ("Parse Error", 0), ("ERROR: Failed to load", 0), ("crash", 1),
])
def test_ci_boot_gate(tmp_path, message, code):
    step = JOB.split("- name: Boot without script errors", 1)[1].split("- name:", 1)[0]
    assert "timeout-minutes: 2" in step
    script = textwrap.dedent(step.split("run: |\n", 1)[1])
    stub = 'godot() { echo "$MESSAGE" >&2; return "$CODE"; }\n'
    result = subprocess.run(
        ["bash", "-eo", "pipefail", "-c", stub + script], cwd=tmp_path,
        env=dict(os.environ, SW_GODOT_BIN="godot", MESSAGE=message, CODE=str(code)),
        capture_output=True, text=True,
    )
    assert message in result.stdout
    assert (result.returncode == 0) == (message == "booted")
