"""Every beat and lesson names the hat that moves it on (`hat`, a ToolConfig
frame id), and the validator holds it to what the objective needs."""
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools" / "campaign"))
import spec as S  # noqa: E402
import validate  # noqa: E402

FRAMES = {"captain", "ace", "icon", "druid", "operator", "spark", "merchant", "demos"}


def _beat(sp, bid):
    return next(b for *_, b in S.iter_beats(sp, resolved=False) if b["id"] == bid)


def _lesson(sp, teaches):
    return next(st for st in S.tutorial_chapter(sp)["steps"] if st["tutorial_teaches"] == teaches)


def _hat_errors(sp):
    report = validate.Report()
    validate.check_hats(sp, report)
    return report.errors


def test_the_frame_ids_are_the_hat_table():
    assert S.frame_ids() == set(S.hat_keys()) == FRAMES


def test_every_beat_and_lesson_names_a_hat():
    sp = S.load()
    beats = [b for *_, b in S.iter_beats(sp)]
    lessons = S.tutorial_steps(sp)
    assert len(beats) == 71 and len(lessons) == 6
    for row in beats + lessons:
        assert row.get("hat") in FRAMES, row.get("id", row.get("tutorial_teaches"))
    assert _hat_errors(sp) == []


def test_a_hat_that_is_no_frame_is_an_error():
    for hat in ("farmer", None):
        sp = S.load()
        _beat(sp, "first_breath")["hat"] = hat
        errs = _hat_errors(sp)
        assert len(errs) == 1 and errs[0].startswith("first_breath:"), errs
    sp = S.load()
    del _lesson(sp, "core_loop")["hat"]
    errs = _hat_errors(sp)
    assert len(errs) == 1 and errs[0].startswith("core_loop:"), errs
    assert any("core_loop" in e and "no hat" in e for e in validate.validate(sp).errors)


def test_the_hat_is_one_the_objective_needs():
    sp = S.load()
    _beat(sp, "first_breath")["hat"] = "druid"
    errs = _hat_errors(sp)
    assert errs == ["first_breath: first_breath names hat druid; its objective is done by icon"], errs
    sp = S.load()
    _lesson(sp, "entanglement")["hat"] = "druid"
    assert any("done by operator" in e for e in _hat_errors(sp))


def test_the_demos_carries_no_verb():
    sp = S.load()
    _beat(sp, "first_breath")["hat"] = "demos"
    assert any("names The Demos, which carries no verb" in e for e in _hat_errors(sp))
    sp = S.load()
    _beat(sp, "two_tables")["hat"] = "demos"
    assert _hat_errors(sp) == []


def _open_errors(sp):
    report = validate.Report()
    validate.check_hats_open(sp, report)
    return report.errors


def test_no_row_names_a_hat_the_player_cannot_wear():
    assert _open_errors(S.load()) == []
    sp = S.load()
    _beat(sp, "pond_depths")["hat"] = "spark"
    assert _hat_errors(sp) == [], "the objective needs no hat, so only the unlock table can refuse"
    errs = _open_errors(sp)
    assert len(errs) == 1 and errs[0].startswith("pond_depths:") and "spark" in errs[0], errs
    assert any("pond_depths names hat spark" in e for e in validate.validate(sp).errors)


def test_a_lesson_hat_opens_by_the_lessons_before_it():
    """The contracts lesson named the Merchant, which opens one beat after it."""
    sp = S.load()
    _lesson(sp, "contracts")["hat"] = "merchant"
    errs = _open_errors(sp)
    assert len(errs) == 1 and errs[0].startswith("contracts:"), errs
    # The Druid is handed off by wayfinding: open for superposition, not for wayfinding.
    sp = S.load()
    _lesson(sp, "wayfinding")["hat"] = "druid"
    assert [e.split(":")[0] for e in _open_errors(sp)] == ["wayfinding"]
