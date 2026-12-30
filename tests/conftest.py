"""tests/conftest.py — repo-wide pytest hooks.

Currently carries ONE thing: an opt-in hearth adapter (see d1-10, ring-6
residual) that posts the suite's real pass/fail counts to the shared belief
field. Default OFF — zero behavior change for a normal `pytest tests/` run.

    SEMANTICA_POST=1 pytest tests/

posts a single spacewheat_referee event to project-membrane (eta_tiers.sh
referee tier, 0.92-magnitude) once the session finishes, with value sign
carrying pass/fail (+0.92 clean, -0.92 any failures) and meta = the REAL
counts pytest collected — never a hand-authored claim. If the hearth is
unreachable the adapter prints a warning and does NOT fail the test run;
a dark membrane is not a test failure.
"""
import os
import shutil
import tempfile
import time
from pathlib import Path

import pytest

ROOT = Path(__file__).resolve().parent.parent
RUNNER_ROOT = ROOT / "🍄" / "🎛️"


def read_source(rel_path: str) -> str:
    """Read a repo-relative source file as text (shared by surface lint tests)."""
    return (ROOT / rel_path).read_text(encoding="utf-8")


def godot_or_fail(reason: str = "") -> None:
    """Godot-backed tests fail, not skip, when `godot` is not on PATH.

    SW_ALLOW_NO_GODOT=1 is the one way to turn that failure into a skip.
    """
    if shutil.which("godot") is not None:
        return
    message = ("godot not on PATH (put the folder holding the godot binary on PATH, "
               "or set SW_ALLOW_NO_GODOT=1 to skip)")
    if reason:
        message = f"{reason}: {message}"
    if os.environ.get("SW_ALLOW_NO_GODOT") == "1":
        pytest.skip(message)
    pytest.fail(message)


def _rig_client_class():
    """Lazy import of RigClient from the 🍄/🎛️ runner tree (sys.path side effect
    contained here instead of copy-pasted per test module)."""
    import sys

    if str(RUNNER_ROOT) not in sys.path:
        sys.path.insert(0, str(RUNNER_ROOT))
    from rig_client import RigClient  # noqa: E402

    return RigClient


def _log_tail(log_path, lines: int = 60) -> str:
    try:
        text = Path(log_path).read_text(encoding="utf-8", errors="replace")
    except OSError as exc:
        return f"(listener log {log_path} unreadable: {exc})"
    return f"--- last {lines} lines of {log_path} ---\n" + "\n".join(text.splitlines()[-lines:])


@pytest.fixture
def rig_boot():
    """Boot a real Godot rig listener and guarantee teardown.

    Replaces the hand-rolled tempdir + start_listener + sentinel-wait +
    finally: terminate/rmtree block that was copy-pasted across 7 rig
    integration tests (slop-patrol 2026-07-29, Tier 6 knot #29).

    Yields a factory:

        rig, proc = rig_boot(prefix="sw_pytest_myname_",
                             scenario_id="new_game_easy", ...)

    All keyword args except ``prefix`` and ``sentinel_timeout_s`` are passed
    straight to ``RigClient.start_listener``. Fails when godot is not on PATH
    (``godot_or_fail``). Every booted listener is terminated and its XDG tempdir
    removed at test teardown, pass or fail — a leaked listener runs full
    physics forever (real incident: leaked pytest listeners saturating the
    disk until reboot).
    """
    booted = []  # (RigClient class, proc, xdg_root)

    def boot(prefix="sw_pytest_rig_", *, sentinel_timeout_s=None, **listener_kwargs):
        godot_or_fail()
        RigClient = _rig_client_class()
        xdg_root = Path(tempfile.mkdtemp(prefix=prefix))
        rig = RigClient(xdg=xdg_root, root_from_file=RUNNER_ROOT / "milk_hunt_runner.py")
        rig.clear_rig_files()
        proc = rig.start_listener(**listener_kwargs)
        booted.append((RigClient, proc, xdg_root))
        if sentinel_timeout_s is None:
            sentinel_timeout_s = float(os.environ.get("SW_RIG_SENTINEL_TIMEOUT_S", "180"))
        log_path = listener_kwargs.get("listener_log_path") or (
            rig.runner_root / "logs" / "rig_listener.log"
        )
        # Poll the sentinel AND the process: a crashed listener fails at once
        # with its log, a slow boot under load gets the full timeout.
        deadline = time.monotonic() + sentinel_timeout_s
        while True:
            if RigClient.wait_for_bridge_sentinel(timeout_s=1.0, xdg=rig.xdg_root):
                break
            code = proc.poll()
            if code is not None:
                pytest.fail(
                    f"rig listener exited with code {code} before the bridge "
                    f"sentinel appeared\n{_log_tail(log_path)}"
                )
            if time.monotonic() >= deadline:
                pytest.fail(
                    f"rig listener not ready after {sentinel_timeout_s:.0f}s "
                    f"(process still running)\n{_log_tail(log_path)}"
                )
        return rig, proc

    yield boot

    for RigClient, proc, xdg_root in booted:
        RigClient.terminate_listener(proc, timeout_s=5.0)
        shutil.rmtree(xdg_root, ignore_errors=True)


def pytest_sessionfinish(session, exitstatus):
    if os.environ.get("SEMANTICA_POST") != "1":
        return
    _post_suite_result(session, exitstatus)


def _post_suite_result(session, exitstatus) -> None:
    import sys
    from pathlib import Path

    sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "🍄" / "🧪"))
    try:
        from semantica_post import post, HearthDark
    except ImportError as exc:
        print(f"[semantica] adapter unavailable: {exc}", file=sys.stderr)
        return

    stats = session.config.pluginmanager.get_plugin("terminalreporter").stats
    passed = len(stats.get("passed", []))
    failed = len(stats.get("failed", [])) + len(stats.get("error", []))
    skipped = len(stats.get("skipped", []))
    value = 0.92 if (exitstatus == 0 and failed == 0) else -0.92
    meta = {"suite": "pytest tests/", "passed": passed, "failed": failed,
            "skipped": skipped, "exitstatus": exitstatus}
    try:
        n = post("spacewheat_referee", value, meta, world="project-membrane")
        print(f"[semantica] spacewheat_referee={value} appended={n} "
              f"passed={passed} failed={failed}")
    except HearthDark as exc:
        print(f"[semantica] hearth dark, suite result NOT posted: {exc}", file=sys.stderr)


# ---------------------------------------------------------------------------
# Known failures: a ratchet, not a mute button.
#
# tests/known_failures.txt lists the node ids that already failed before the
# guidance work landed (tests pinned to code that was never written, to old
# wording, or to a Windows-only path). They run as non-strict xfail: still
# executed and reported, but they no longer turn CI red. Anything NOT on the
# list that fails is a new break and fails the run. When a listed test starts
# passing it shows up as XPASS: delete its line. Never add a line for a test
# that passed before.
# ---------------------------------------------------------------------------
KNOWN_FAILURES = ROOT / "tests" / "known_failures.txt"


def _known_failure_ids() -> set:
    if not KNOWN_FAILURES.is_file():
        return set()
    out = set()
    for line in KNOWN_FAILURES.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if line and not line.startswith("#"):
            out.add(line)
    return out


def pytest_collection_modifyitems(config, items):
    known = _known_failure_ids()
    if not known:
        return
    for item in items:
        if item.nodeid in known:
            item.add_marker(pytest.mark.xfail(
                reason="known failure (tests/known_failures.txt)", strict=False))
