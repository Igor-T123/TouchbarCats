#!/usr/bin/env python3
"""Validate Sprites/cats.json. Usage: python3 -I tools/validate_sprites.py Sprites/cats.json"""
import json
import re
import sys

REQUIRED = {"sit": 1, "walk": 4, "run": 4, "groom": 3, "sleep": 2}
MAX_HEIGHT = 28
HEX = re.compile(r"^#[0-9A-Fa-f]{6}$")


def validate(doc):
    errors = []
    frames_total = 0
    cats = doc.get("cats") if isinstance(doc, dict) else None
    if not isinstance(cats, dict) or not cats:
        return ["top level must be {\"cats\": {...}}"], 0, 0
    for need in ("ginger", "calico"):
        if need not in cats:
            errors.append(f"missing cat {need!r}")
    for cname, cat in cats.items():
        where = f"{cname}"
        if not isinstance(cat, dict):
            errors.append(f"{where}: cat must be an object")
            continue
        palette = cat.get("palette")
        if not isinstance(palette, dict) or not palette:
            errors.append(f"{where}: missing or empty palette")
            palette = {}
        for key, colour in palette.items():
            if len(key) != 1 or key == ".":
                errors.append(f"{where}: bad palette key {key!r} (must be one char, not '.')")
            if not isinstance(colour, str) or not HEX.match(colour):
                errors.append(f"{where}: palette {key!r} has bad hex colour {colour!r}")
        anims = cat.get("animations")
        if not isinstance(anims, dict):
            errors.append(f"{where}: missing animations")
            continue
        for name, need in REQUIRED.items():
            if name not in anims:
                errors.append(f"{where}: missing animation {name!r}")
        size = None
        for aname, anim in anims.items():
            awhere = f"{where}/{aname}"
            if not isinstance(anim, dict):
                errors.append(f"{awhere}: animation must be an object")
                continue
            fps = anim.get("fps")
            if not isinstance(fps, (int, float)) or isinstance(fps, bool) or fps <= 0:
                errors.append(f"{awhere}: fps must be a positive number")
            frames = anim.get("frames")
            if not isinstance(frames, list) or not frames:
                errors.append(f"{awhere}: no frames")
                continue
            if aname in REQUIRED and len(frames) < REQUIRED[aname]:
                errors.append(f"{awhere}: needs >= {REQUIRED[aname]} frames, has {len(frames)}")
            for i, frame in enumerate(frames):
                frames_total += 1
                fwhere = f"{awhere}[{i}]"
                if not isinstance(frame, list) or not frame or not all(isinstance(r, str) for r in frame):
                    errors.append(f"{fwhere}: frame must be a non-empty array of strings")
                    continue
                widths = {len(r) for r in frame}
                if len(widths) != 1:
                    errors.append(f"{fwhere}: ragged rows (widths {sorted(widths)})")
                for y, row in enumerate(frame):
                    for x, ch in enumerate(row):
                        if ch != "." and ch not in palette:
                            errors.append(f"{fwhere}: unknown char {ch!r} at row {y} col {x}")
                h = len(frame)
                if h > MAX_HEIGHT:
                    errors.append(f"{fwhere}: height {h} > {MAX_HEIGHT}")
                w = max(widths)
                if size is None:
                    size = (w, h, fwhere)
                elif (w, h) != size[:2]:
                    errors.append(f"{fwhere}: size {w}x{h} differs from {size[2]} {size[0]}x{size[1]}")
    frames_total += validate_effects(doc, errors)
    return errors, len(cats), frames_total


def validate_effects(doc, errors):
    fx = doc.get("effects")
    cloud = fx.get("fightCloud") if isinstance(fx, dict) else None
    if not isinstance(cloud, dict):
        errors.append("effects.fightCloud: missing")
        return 0
    where = "effects.fightCloud"
    palette = cloud.get("palette")
    if not isinstance(palette, dict) or not palette:
        errors.append(f"{where}: missing or empty palette")
        palette = {}
    for key, colour in palette.items():
        if len(key) != 1 or key == ".":
            errors.append(f"{where}: bad palette key {key!r}")
        if not isinstance(colour, str) or not HEX.match(colour):
            errors.append(f"{where}: palette {key!r} has bad hex colour {colour!r}")
    fps = cloud.get("fps")
    if not isinstance(fps, (int, float)) or isinstance(fps, bool) or fps <= 0:
        errors.append(f"{where}: fps must be a positive number")
    frames = cloud.get("frames")
    if not isinstance(frames, list) or not frames:
        errors.append(f"{where}: no frames")
        return 0
    if len(frames) < 4:
        errors.append(f"{where}: needs >= 4 frames, has {len(frames)}")
    size = None
    for i, frame in enumerate(frames):
        fw = f"{where}[{i}]"
        if not isinstance(frame, list) or not frame or not all(isinstance(r, str) for r in frame):
            errors.append(f"{fw}: frame must be a non-empty array of strings")
            continue
        widths = {len(r) for r in frame}
        if len(widths) != 1:
            errors.append(f"{fw}: ragged rows (widths {sorted(widths)})")
        for y, row in enumerate(frame):
            for x, ch in enumerate(row):
                if ch != "." and ch not in palette:
                    errors.append(f"{fw}: unknown char {ch!r} at row {y} col {x}")
        w, h = max(widths), len(frame)
        if not 44 <= w <= 56:
            errors.append(f"{fw}: width {w} not in 44..56")
        if h > MAX_HEIGHT:
            errors.append(f"{fw}: height {h} > {MAX_HEIGHT}")
        if size is None:
            size = (w, h, fw)
        elif (w, h) != size[:2]:
            errors.append(f"{fw}: size {w}x{h} differs from {size[2]} {size[0]}x{size[1]}")
    return len(frames)


def main():
    if len(sys.argv) != 2:
        print("usage: validate_sprites.py cats.json", file=sys.stderr)
        return 2
    try:
        with open(sys.argv[1], encoding="utf-8") as f:
            doc = json.load(f)
    except (OSError, ValueError) as e:
        print(f"ERROR: cannot read {sys.argv[1]}: {e}")
        return 1
    errors, ncats, nframes = validate(doc)
    if errors:
        for e in errors:
            print("ERROR:", e)
        print(f"FAILED: {len(errors)} problem(s)")
        return 1
    print(f"OK: {ncats} cats, {nframes} frames")
    return 0


if __name__ == "__main__":
    sys.exit(main())
