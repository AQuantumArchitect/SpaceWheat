#!/usr/bin/env python3
"""Shared lane-aware subprocess execution for 🍄 rig tooling."""
from __future__ import annotations

import subprocess
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional

from milk_hunt_paths import lane_env, xdg_root


HERE = Path(__file__).resolve().parent


@dataclass(frozen=True)
class RigLane:
    xdg_root: Path

    @property
    def env(self) -> Dict[str, str]:
        return lane_env(xdg=self.xdg_root)


def ensure_lane(xdg: Optional[Path] = None) -> RigLane:
    return RigLane(Path(xdg) if xdg is not None else xdg_root())


def run_cli(
    cmd: List[str],
    *,
    lane: Optional[RigLane] = None,
    timeout_s: int = 120,
    cwd: Optional[Path] = None,
    extra_env: Optional[Dict[str, str]] = None,
    capture_output: bool = True,
) -> subprocess.CompletedProcess[str]:
    active_lane = lane or ensure_lane()
    env = active_lane.env
    if extra_env:
        for key, value in extra_env.items():
            env[str(key)] = str(value)
    return subprocess.run(
        cmd,
        capture_output=capture_output,
        text=True,
        timeout=max(1, int(timeout_s)),
        cwd=str(cwd or HERE.parent.parent),
        env=env,
        check=False,
    )
