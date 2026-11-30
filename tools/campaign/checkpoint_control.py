"""Capture or play the fixed Millwright contract through an isolated Godot keyboard rig."""

import argparse
import json
from pathlib import Path
import shutil
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[2]
RIG = ROOT / "🍄" / "🎛️"
sys.path[:0] = [str(RIG), str(ROOT / "🍄" / "🧪")]
from honest_opening import HonestDrive
from rig_client import RigClient

OFFER_ID = 900085403


def save_with_keys(drive, slot, destination):
    for key in ("z", "t", "r"):
        drive.press(key)
    shutil.copyfile(slot, destination)


def accept_fixed_offer(drive):
    drive.press("escape")
    problem = drive.follow_objective(lambda: drive.past("core_loop"))
    if problem:
        raise RuntimeError(problem)
    for key in ("x", "y", "g", "r", "escape", "c", "y"):
        drive.press(key)
    for _ in range(15):
        for row, lines in drive.screen_rows().items():
            if "Millwright's Union" in lines and "🌾 × 2" in lines and any("🍞×3" in line for line in lines):
                drive.press(row.lower())
                drive.press("r")
                if any(q.get("id") == OFFER_ID for q in drive.actives()):
                    drive.press("escape")
                    return
                raise RuntimeError("visible fixed offer did not become a held contract")
        drive.press("d")
    raise RuntimeError("fixed Millwright offer was absent from the Market")


def settle(drive):
    before = drive.wallet()
    if sum(q.get("id") == OFFER_ID for q in drive.actives()) != 1:
        raise RuntimeError("expected exactly one held Millwright contract")
    if not drive.claim_on_commitments(OFFER_ID):
        raise RuntimeError("could not deliver the held contract")
    after = drive.wallet()
    if after["🌾"] != before["🌾"] - 2 or after["🍞"] != before["🍞"] + 3:
        raise RuntimeError("delivery changed the wrong wallet amounts")
    if not drive.sign_or_claim_story("A Kept Contract", "u"):
        raise RuntimeError("could not claim the explained lesson")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    parser.add_argument("--resume", type=Path, help="scratch save produced by the checkpoint importer")
    parser.add_argument("--packet", type=Path, help="checkpoint paired with the scratch save")
    args = parser.parse_args(argv)
    if bool(args.resume) != bool(args.packet):
        parser.error("--resume and --packet must be supplied together")
    args.output.mkdir(parents=True, exist_ok=True)
    packet = json.loads(args.packet.read_bytes()) if args.packet else None

    with TemporaryDirectory(prefix="sw_millwright_", ignore_cleanup_errors=True) as work:
        lane = Path(work)
        godot = "Godot" if sys.platform == "win32" else "godot"
        slot = lane / godot / "app_userdata/SpaceWheat - Quantum Farm/saves/save_slot_0.tres"
        slot.parent.mkdir(parents=True)
        if args.resume:
            shutil.copyfile(args.resume, slot)
        rig = RigClient(xdg=lane, root_from_file=RIG / "milk_hunt_runner.py")
        proc = rig.start_listener(load_slot=0 if args.resume else None,
                                  scenario_id="demos_normal", display_mode="headless",
                                  allow_resource_injection=False, listener_stdout="null",
                                  rig_log_profile="quiet", extra_env={"RIG_UNLOCK_ALL":"0","RIG_QUEUE_POLL_MS":"60"})
        try:
            rig.wait_for_ready(proc, timeout_s=240)
            drive = HonestDrive(rig)
            if packet is None:
                accept_fixed_offer(drive)
                save_with_keys(drive, slot, args.output / "millwright-held.tres")
                settle(drive)
            else:
                wallet = drive.wallet()
                if any(wallet.get(atom, 0) != amount for atom, amount in packet["wallet"].items()):
                    raise RuntimeError("live wallet differed from the imported checkpoint")
                if packet["lesson"] == "contracts":
                    settle(drive)
            if drive.claim_on_commitments(OFFER_ID) or not drive.past("contracts"):
                raise RuntimeError("contract could repeat or lesson did not advance")
            stages = [q.get("tutorial_teaches") for q in drive.offers() + drive.actives()]
            if "wayfinding" not in stages:
                raise RuntimeError("Wayfinding was not available after the settlement")
            save_with_keys(drive, slot, args.output / "millwright-settled.tres")
            print("MILLWRIGHT GODOT PASS: one settlement and Wayfinding")
        finally:
            rig.terminate_listener(proc, timeout_s=5)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
