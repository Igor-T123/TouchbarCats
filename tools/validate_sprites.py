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
    for cname, cat in cats.items():
        where = f"{cname}"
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
    return errors, len(cats), frames_total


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
