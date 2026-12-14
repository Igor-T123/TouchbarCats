#!/usr/bin/env python3
"""Validate Sprites/cats.json. Usage: python3 -I tools/validate_sprites.py Sprites/cats.json"""
import json
import re
import sys

REQUIRED_ANIMS = {"sit": 1, "walk": 4, "run": 4, "groom": 3, "sleep": 2}
REQUIRED_PETS = ("ginger", "calico", "koralinka", "haczi")
REQUIRED_EFFECTS = ("fightCloud", "fightCloudHaczi")
MAX_HEIGHT = 28
HEX = re.compile(r"^#[0-9A-Fa-f]{6}$")


def validate_palette(where, palette, errors):
    if not isinstance(palette, dict) or not palette:
        errors.append(f"{where}: missing or empty palette")
        return {}
    for key, colour in palette.items():
        if len(key) != 1 or key == ".":
            errors.append(f"{where}: bad palette key {key!r} (must be one char, not '.')")
        if not isinstance(colour, str) or not HEX.match(colour):
            errors.append(f"{where}: palette {key!r} has bad hex colour {colour!r}")
    return palette


def validate(doc):
    errors = []
    warnings = []
    frames_total = 0

    if not isinstance(doc, dict):
        return ["top level must be a JSON object"], warnings, 0, 0

    pets = {}
    for group_key in ("cats", "dogs", "pets"):
        group = doc.get(group_key)
        if group is None:
            continue
        if not isinstance(group, dict):
            errors.append(f"{group_key!r} must be an object")
            continue
        for name, obj in group.items():
            if name in pets:
                errors.append(f"duplicate pet {name!r}")
            pets[name] = (f"{group_key}.{name}", obj)

    if not pets:
        return ["top level must contain \"cats\" (and optional \"dogs\"/\"pets\")"], warnings, 0, 0

    for need in REQUIRED_PETS:
        if need not in pets:
            errors.append(f"missing pet {need!r}")

    for _, (where, pet) in pets.items():
        if not isinstance(pet, dict):
            errors.append(f"{where}: pet must be an object")
            continue
        palette = validate_palette(where, pet.get("palette"), errors)
        used_keys = set()
        anims = pet.get("animations")
        if not isinstance(anims, dict):
            errors.append(f"{where}: missing animations")
            continue
        for name in REQUIRED_ANIMS:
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
            if aname in REQUIRED_ANIMS and len(frames) < REQUIRED_ANIMS[aname]:
                errors.append(f"{awhere}: needs >= {REQUIRED_ANIMS[aname]} frames, has {len(frames)}")
            for i, frame in enumerate(frames):
                frames_total += 1
                fwhere = f"{awhere}[{i}]"
                if not isinstance(frame, list) or not frame or not all(isinstance(r, str) for r in frame):
                    errors.append(f"{fwhere}: frame must be a non-empty array of strings")
                    continue
                widths = {len(r) for r in frame}
                if 0 in widths:
                    errors.append(f"{fwhere}: empty row (width 0)")
                    continue
                if len(widths) != 1:
                    errors.append(f"{fwhere}: ragged rows (widths {sorted(widths)})")
                for y, row in enumerate(frame):
                    for x, ch in enumerate(row):
                        if ch != ".":
                            used_keys.add(ch)
                            if ch not in palette:
                                errors.append(f"{fwhere}: unknown char {ch!r} at row {y} col {x}")
                h = len(frame)
                if h > MAX_HEIGHT:
                    errors.append(f"{fwhere}: height {h} > {MAX_HEIGHT}")
                w = max(widths)
                if size is None:
                    size = (w, h, fwhere)
                elif (w, h) != size[:2]:
                    errors.append(f"{fwhere}: size {w}x{h} differs from {size[2]} {size[0]}x{size[1]}")
        unused = sorted(set(palette.keys()) - used_keys)
        if unused:
            warnings.append(f"{where}: unused palette keys {unused}")

    frames_total += validate_effects(doc, errors, warnings)
    return errors, warnings, len(pets), frames_total


def validate_effects(doc, errors, warnings):
    fx = doc.get("effects")
    if not isinstance(fx, dict):
        errors.append("effects: missing object")
        return 0
    total = 0
    for ename in REQUIRED_EFFECTS:
        if ename not in fx:
            errors.append(f"effects.{ename}: missing")
    for ename, cloud in fx.items():
        where = f"effects.{ename}"
        if not isinstance(cloud, dict):
            errors.append(f"{where}: must be an object")
            continue
        palette = validate_palette(where, cloud.get("palette"), errors)
        used_keys = set()
        fps = cloud.get("fps")
        if not isinstance(fps, (int, float)) or isinstance(fps, bool) or fps <= 0:
            errors.append(f"{where}: fps must be a positive number")
        frames = cloud.get("frames")
        if not isinstance(frames, list) or not frames:
            errors.append(f"{where}: no frames")
            continue
        if len(frames) < 4:
            errors.append(f"{where}: needs >= 4 frames, has {len(frames)}")
        size = None
        for i, frame in enumerate(frames):
            fw = f"{where}[{i}]"
            if not isinstance(frame, list) or not frame or not all(isinstance(r, str) for r in frame):
                errors.append(f"{fw}: frame must be a non-empty array of strings")
                continue
            widths = {len(r) for r in frame}
            if 0 in widths:
                errors.append(f"{fw}: empty row (width 0)")
                continue
            if len(widths) != 1:
                errors.append(f"{fw}: ragged rows (widths {sorted(widths)})")
            for y, row in enumerate(frame):
                for x, ch in enumerate(row):
                    if ch != ".":
                        used_keys.add(ch)
                        if ch not in palette:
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
        unused = sorted(set(palette.keys()) - used_keys)
        if unused:
            warnings.append(f"{where}: unused palette keys {unused}")
        total += len(frames)
    return total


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
    errors, warnings, npets, nframes = validate(doc)
    for w in warnings:
        print("WARN:", w)
    if errors:
        for e in errors:
            print("ERROR:", e)
        print(f"FAILED: {len(errors)} problem(s)")
        return 1
    print(f"OK: {npets} pets, {nframes} frames")
    return 0


if __name__ == "__main__":
    sys.exit(main())
