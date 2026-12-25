"""Drive title and welcome, then share the signed Act 0 keyboard sequence.

Core Loop starts active. Sign the remaining lessons on the Arc, do their
work, and claim them on Charge through Reap the Season and the Arc handover.
Headless boot starts Core Loop directly. Set RIG_DISPLAY_MODE=headed to
exercise the title card and welcome before the same lesson sequence.
"""
import os
import sys

from conftest import ROOT

sys.path.insert(0, str(ROOT / "🍄" / "🧪"))

from honest_opening import HonestDrive


def test_title_menu_restart_path_reaches_arc_handover(rig_boot) -> None:
    display_mode = os.environ.get("RIG_DISPLAY_MODE", "headless")
    rig, _proc = rig_boot(
        prefix="sw_pytest_title_path_",
        load_slot=None,
        scenario_id="demos_normal",  # the shipped default — what a real player boots
        display_mode=display_mode,
        allow_resource_injection=False,
        listener_stdout="null",
        rig_log_profile="quiet",
        extra_env={
            "RIG_QUEUE_POLL_MS": "80",
            "RIG_UNLOCK_ALL": "0",
            "RIG_DRIVE_TITLE": "1" if display_mode == "headed" else "0",
            "RIG_SKIP_WELCOME": "0",
        },
    )

    driver = HonestDrive(rig)
    if display_mode == "headed":
        title = driver.t("overlay_text", under="TitleLayer")
        assert any("to play" in line["text"] for line in title.get("lines", [])), title
        driver.press("f")
        for _ in range(20):
            welcome = driver.t("overlay_text", under="WelcomeOverlay")
            if welcome.get("lines"):
                break
            driver.wait(0.5)
        assert welcome.get("lines"), welcome
        driver.hats.wear("captain", force=True)  # a hat key dismisses the welcome
        welcome = driver.t("overlay_text", under="WelcomeOverlay")
        assert not welcome.get("lines"), welcome
    assert driver.step_live("wayfinding")[0] == "active", "the first lesson signs itself"
    campaign_fired = set(driver.flags()) - {"tutorial_seen"}
    assert not campaign_fired, f"campaign flags fired before field work: {campaign_fired}"

    why = driver.act0()
    assert why is None, why
    assert driver.wait_flag("arc_handover"), driver.flags()
    assert {"loom_opens", "first_harvest"} <= driver.flags().keys()
    assert driver.wait_done("arc_handover"), "the handover signs and pays itself"
