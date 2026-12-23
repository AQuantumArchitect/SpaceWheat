"""A missing Godot fails a Godot-backed test; only SW_ALLOW_NO_GODOT=1 turns that into a skip."""
import shutil

import pytest

import conftest


def _outcome(call):
    """What `call` raised: a skip is caught too, so these tests cannot skip in its place."""
    try:
        call()
    except (pytest.fail.Exception, pytest.skip.Exception) as raised:
        return raised
    return None


def _without_godot(monkeypatch, allow: str = ""):
    monkeypatch.setattr(shutil, "which", lambda name: None)
    monkeypatch.setenv("SW_ALLOW_NO_GODOT", allow)


def test_a_missing_godot_fails(monkeypatch):
    _without_godot(monkeypatch)
    raised = _outcome(conftest.godot_or_fail)
    assert isinstance(raised, pytest.fail.Exception), repr(raised)
    assert "godot not on PATH" in raised.msg


def test_the_opt_out_skips_with_the_same_reason(monkeypatch):
    _without_godot(monkeypatch, allow="1")
    raised = _outcome(conftest.godot_or_fail)
    assert isinstance(raised, pytest.skip.Exception), repr(raised)
    assert "godot not on PATH" in raised.msg


def test_a_present_godot_passes_through(monkeypatch):
    monkeypatch.setattr(shutil, "which", lambda name: "godot")
    assert _outcome(conftest.godot_or_fail) is None


def test_the_rig_fixture_fails_without_godot(monkeypatch, rig_boot):
    _without_godot(monkeypatch)
    raised = _outcome(lambda: rig_boot(prefix="sw_no_godot_"))
    assert isinstance(raised, pytest.fail.Exception), repr(raised)
