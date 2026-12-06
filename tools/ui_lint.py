#!/usr/bin/env python3
"""Deterministic UI lint over rendered state, plus tolerant golden compare (#250).

Input is a directory of per-state snapshots (what the rig's `ui_lint_dump` verb
returns, wrapped with the state name and profile; see tools/ui_lint_capture.py).
No Godot is needed to lint; only capture needs it.

Rules (thresholds and severities: tools/ui_lint.config.json):
  tiny_text         drawn font size below the profile minimum
  overlap           two text/interactive controls whose rects intersect (neither
                    contains the other as an ancestor)
  offscreen_partial / offscreen_full   rect leaves the viewport
  touch_target      interactive control under the touch minimum (phone profile)
  empty_chip        chip with an empty or dash-only label
  tofu              on-screen string with a codepoint no bundled font draws

Usage:
  python3 tools/ui_lint.py lint   <snapshot_dir> [--out DIR]
  python3 tools/ui_lint.py golden <snapshot_dir> [--update]
Exit code 1 if any non-baselined `error` finding (or a failed golden compare).
"""
from __future__ import annotations

import argparse
import fnmatch
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DEFAULT_CONFIG = Path(__file__).resolve().parent / "ui_lint.config.json"
SKIP_FILES = {"manifest.json", "lint.json"}


def load_config(path: Path = DEFAULT_CONFIG) -> dict:
    return json.loads(Path(path).read_text(encoding="utf-8"))


# --------------------------------------------------------------------- fonts
_font_cache: dict[str, set[int]] = {}


def bundled_codepoints(cfg: dict, root: Path = ROOT) -> set[int]:
    cps: set[int] = set()
    for lo, hi in cfg["fonts"]["builtin_ranges"]:
        cps.update(range(int(lo, 0), int(hi, 0) + 1))
    for rel in cfg["fonts"]["bundled_files"]:
        key = str(root / rel)
        if key not in _font_cache:
            try:
                from fontTools.ttLib import TTFont  # lazy: only the tofu rule needs it
            except ImportError:
                raise SystemExit("ui_lint: the glyph-tofu rule needs fontTools (pip install fonttools)")
            _font_cache[key] = set(TTFont(key, lazy=True).getBestCmap().keys())
        cps |= _font_cache[key]
    return cps


def missing_codepoints(text: str, cps: set[int], cfg: dict) -> list[int]:
    ignore = {int(x, 0) for x in cfg["fonts"]["ignore_codepoints"]}
    out = []
    for ch in text:
        o = ord(ch)
        if o in ignore or o in cps or o in out:
            continue
        out.append(o)
    return out


# --------------------------------------------------------------------- rules
def _finding(state, rule, ctl, severity, string="", **extra) -> dict:
    d = {"state": state, "rule": rule, "path": ctl.get("path", ""), "rect": ctl.get("rect"),
         "string": string, "severity": severity}
    d.update(extra)
    return d


def _inter(a, b):
    x0, y0 = max(a[0], b[0]), max(a[1], b[1])
    x1, y1 = min(a[0] + a[2], b[0] + b[2]), min(a[1] + a[3], b[1] + b[3])
    return (x1 - x0, y1 - y0)


def _is_ancestor(a: str, b: str) -> bool:
    return b.startswith(a + "/")


def profile_of(snap: dict, cfg: dict) -> str:
    if snap.get("profile") in cfg["profiles"]:
        return snap["profile"]
    w, h = snap["viewport"]
    return "phone" if min(w, h) <= cfg["phone_max_short_side_px"] else "desktop"


def lint_snapshot(snap: dict, cfg: dict, cps: set[int] | None = None) -> list[dict]:
    state = snap.get("state", "?")
    prof = cfg["profiles"][profile_of(snap, cfg)]
    sev = cfg["severity"]
    vw, vh = snap["viewport"]
    tol = cfg["offscreen_tolerance_px"]
    # Controls fully clipped away (scrolled out of a ScrollContainer) are not on screen.
    ctls = [c for c in snap.get("controls", []) if not c.get("clipped_out")]
    out: list[dict] = []
    chip_re = re.compile(cfg["chip_name_regex"])
    empties = set(cfg["empty_label_values"])

    for c in ctls:
        x, y, w, h = c.get("vis_rect") or c["rect"]  # visible part, after ancestor clipping
        text = c.get("text", "") or ""
        shown = text.strip()
        if shown and c.get("font_size", 0) and c["font_size"] < prof["min_font_px"]:
            out.append(_finding(state, "tiny_text", c, sev["tiny_text"], text,
                                detail=f"{c['font_size']}px < {prof['min_font_px']}px"))
        # off-screen
        if x + w <= tol or y + h <= tol or x >= vw - tol or y >= vh - tol:
            out.append(_finding(state, "offscreen_full", c, sev["offscreen_full"], text))
        elif x < -tol or y < -tol or x + w > vw + tol or y + h > vh + tol:
            out.append(_finding(state, "offscreen_partial", c, sev["offscreen_partial"], text,
                                detail=f"viewport {vw:g}x{vh:g}"))
        if c.get("interactive") and not c.get("disabled") and prof["min_touch_px"] \
                and min(w, h) < prof["min_touch_px"]:
            out.append(_finding(state, "touch_target", c, sev["touch_target"], text,
                                detail=f"{min(w, h):g}px < {prof['min_touch_px']}px"))
        name = c["path"].rsplit("/", 1)[-1]
        if c.get("interactive") and chip_re.search(name) and not c.get("disabled"):
            kids = [k.get("text", "") for k in ctls if _is_ancestor(c["path"], k["path"])]
            if all(t.strip() in empties for t in [text] + kids):
                out.append(_finding(state, "empty_chip", c, sev["empty_chip"], text))
        if cps is not None and text:
            miss = missing_codepoints(text, cps, cfg)
            if miss:
                out.append(_finding(state, "tofu", c, sev["tofu"], text,
                                    codepoints=["U+%04X" % m for m in miss]))

    # Overlaps: text-bearing or interactive controls, compared only within one UI layer
    # (a modal covering the action bar is layering, not a collision). A wrapper without
    # text of its own defers to its labelled descendants so one collision is one finding.
    def layer(c):
        return "/".join(c["path"].split("/")[:5])

    cand = [c for c in ctls if (c.get("text", "").strip() or c.get("interactive"))
            and (c.get("vis_rect") or c["rect"])[2] > 0 and (c.get("vis_rect") or c["rect"])[3] > 0]
    cand = [a for a in cand if a.get("text", "").strip()
            or not any(_is_ancestor(a["path"], b["path"]) for b in cand)]
    mn = cfg["overlap_min_px"]
    for i, a in enumerate(cand):
        for b in cand[i + 1:]:
            if layer(a) != layer(b):
                continue
            if _is_ancestor(a["path"], b["path"]) or _is_ancestor(b["path"], a["path"]):
                continue
            iw, ih = _inter(a.get("vis_rect") or a["rect"], b.get("vis_rect") or b["rect"])
            if iw >= mn and ih >= mn:
                out.append(_finding(state, "overlap", a, sev["overlap"], a.get("text", ""),
                                    other=b["path"], other_rect=b["rect"],
                                    other_string=b.get("text", ""),
                                    detail=f"{iw:g}x{ih:g}px intersection"))
    return out


# ------------------------------------------------------------------ baseline
def apply_baseline(findings: list[dict], cfg: dict) -> tuple[list[dict], list[dict]]:
    """Return (live findings, stale baseline entries). Entries need reason + link."""
    entries = cfg.get("baseline", [])
    for e in entries:
        if not e.get("reason") or not e.get("link"):
            raise ValueError(f"baseline entry needs a reason and a link: {e}")
    used = [False] * len(entries)
    live = []
    for f in findings:
        hit = False
        for i, e in enumerate(entries):
            if e["rule"] != f["rule"]:
                continue
            if "state" in e and e["state"] != f["state"]:
                continue
            if "path" in e and not fnmatch.fnmatchcase(f["path"], e["path"]):
                continue
            if "string" in e and e["string"] != f["string"]:
                continue
            used[i] = hit = True
            break
        if not hit:
            live.append(f)
    return live, [e for e, u in zip(entries, used) if not u]


# ------------------------------------------------------------------- driver
def load_snapshots(d: Path) -> list[dict]:
    d = Path(d)
    man = d / "manifest.json"
    if man.exists():
        names = [s["snapshot"] for s in json.loads(man.read_text())["states"]]
        files = [d / n for n in names]
    else:
        files = sorted(p for p in d.glob("*.json") if p.name not in SKIP_FILES)
    snaps = []
    for p in files:
        s = json.loads(p.read_text(encoding="utf-8"))
        s.setdefault("state", p.stem)
        snaps.append(s)
    return snaps


def summary(live: list[dict], suppressed: int, stale: list[dict]) -> str:
    by: dict[str, int] = {}
    for f in live:
        by[(f["rule"], f["severity"])] = by.get((f["rule"], f["severity"]), 0) + 1
    lines = [f"ui_lint: {len(live)} finding(s), {suppressed} baselined, {len(stale)} stale baseline entr(ies)"]
    for (rule, sev), n in sorted(by.items()):
        lines.append(f"  {sev:7} {rule:18} x{n}")
    for f in live[:40]:
        s = f["string"].replace("\n", " ")[:50]
        lines.append(f"  [{f['state']}] {f['rule']} {f['path']} {f['rect']} {s!r} {f.get('detail', '')}")
    if len(live) > 40:
        lines.append(f"  ... {len(live) - 40} more in lint.json")
    for e in stale:
        lines.append(f"  stale baseline: {e['rule']} {e.get('path', '')} ({e['link']})")
    return "\n".join(lines)


def run_lint(snap_dir: Path, out_dir: Path, cfg: dict, with_fonts: bool = True) -> int:
    cps = bundled_codepoints(cfg) if with_fonts else None
    allf: list[dict] = []
    snaps = load_snapshots(snap_dir)
    for s in snaps:
        allf += lint_snapshot(s, cfg, cps)
    live, stale = apply_baseline(allf, cfg)
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "lint.json").write_text(json.dumps(
        {"states": [s["state"] for s in snaps], "findings": live,
         "baselined": len(allf) - len(live), "stale_baseline": stale}, indent=1, ensure_ascii=False),
        encoding="utf-8")
    text = summary(live, len(allf) - len(live), stale)
    (out_dir / "lint.txt").write_text(text + "\n", encoding="utf-8")
    print(text)
    return 1 if any(f["severity"] == "error" for f in live) else 0


# -------------------------------------------------------------------- golden
def compare_images(ref: Path, got: Path, fuzz: int, max_pct: float, diff_out: Path | None = None) -> dict:
    from PIL import Image, ImageChops
    a, b = Image.open(ref).convert("RGB"), Image.open(got).convert("RGB")
    if a.size != b.size:
        return {"ok": False, "reason": f"size {a.size} vs {b.size}", "diff_percent": 100.0}
    d = ImageChops.difference(a, b).convert("L")
    mask = d.point(lambda v: 255 if v > fuzz else 0)
    n = mask.histogram()[255]
    pct = 100.0 * n / (a.size[0] * a.size[1])
    ok = pct <= max_pct
    if not ok and diff_out is not None:
        red = Image.new("RGB", a.size, (255, 0, 0))
        dim = Image.blend(a, Image.new("RGB", a.size, (0, 0, 0)), 0.6)
        Image.composite(red, dim, mask).save(diff_out)
    return {"ok": ok, "diff_percent": round(pct, 4), "diff_pixels": n}


def run_golden(snap_dir: Path, cfg: dict, update: bool, out_dir: Path) -> int:
    g = cfg["golden"]
    gdir = ROOT / g["dir"]
    rc = 0
    for state in g["states"] + g.get("local_states", []):
        got = Path(snap_dir) / f"{state}.png"
        ref = gdir / f"{state}.png"
        if state in g.get("local_states", []) and not ref.exists() and not update:
            print(f"golden {state}: skipped (local-only, no reference here; see config golden.local_note)")
            continue
        if not got.exists():
            print(f"golden {state}: MISSING capture {got}")
            rc = 1
            continue
        if update:
            if got.stat().st_size > g["max_file_bytes"]:
                print(f"golden {state}: {got.stat().st_size} B exceeds {g['max_file_bytes']} B; "
                      f"not stored in the repo; kept as a local reference only.")
                if state not in g.get("local_states", []):
                    continue
            gdir.mkdir(parents=True, exist_ok=True)
            ref.write_bytes(got.read_bytes())
            print(f"golden {state}: stored {ref}")
            continue
        if not ref.exists():
            print(f"golden {state}: no reference (run with --update on this renderer)")
            rc = 1
            continue
        out_dir.mkdir(parents=True, exist_ok=True)
        r = compare_images(ref, got, g["pixel_fuzz"], g["max_diff_percent"], out_dir / f"{state}.diff.png")
        print(f"golden {state}: {'ok' if r['ok'] else 'MISMATCH'} {r}")
        rc |= 0 if r["ok"] else 1
    return rc


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    pl = sub.add_parser("lint"); pl.add_argument("snapshots", type=Path); pl.add_argument("--out", type=Path)
    pl.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    pg = sub.add_parser("golden"); pg.add_argument("snapshots", type=Path)
    pg.add_argument("--update", action="store_true"); pg.add_argument("--out", type=Path)
    pg.add_argument("--config", type=Path, default=DEFAULT_CONFIG)
    a = ap.parse_args(argv)
    cfg = load_config(a.config)
    out = a.out or a.snapshots
    if a.cmd == "lint":
        return run_lint(a.snapshots, out, cfg)
    return run_golden(a.snapshots, cfg, a.update, out)


if __name__ == "__main__":
    sys.exit(main())
