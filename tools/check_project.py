#!/usr/bin/env python3
"""Static project validation. This does not execute Godot or gameplay tests."""

import argparse
import binascii
import json
import re
import struct
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def check_png(path):
    data = path.read_bytes()
    assert data[:8] == b"\x89PNG\r\n\x1a\n", f"Invalid PNG: {path}"
    offset = 8
    size = None
    while offset < len(data):
        length = struct.unpack_from(">I", data, offset)[0]
        kind = data[offset + 4:offset + 8]
        chunk = data[offset + 8:offset + 8 + length]
        expected = struct.unpack_from(">I", data, offset + 8 + length)[0]
        assert binascii.crc32(kind + chunk) & 0xFFFFFFFF == expected, f"CRC: {path}"
        if kind == b"IHDR":
            size = struct.unpack_from(">II", chunk)
        offset += 12 + length
        if kind == b"IEND":
            assert offset == len(data), f"Trailing PNG data: {path}"
            return size
    raise AssertionError(f"Missing PNG end: {path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--gdscript", action="store_true", help="Require gdtoolkit grammar checks")
    parser.add_argument("--font", action="store_true", help="Require fonttools glyph coverage checks")
    args = parser.parse_args()
    scripts = sorted((ROOT / "scripts").rglob("*.gd")) + sorted((ROOT / "tests").rglob("*.gd"))
    scenes = sorted((ROOT / "scenes").rglob("*.tscn"))
    config = json.loads((ROOT / "data/demo_rules.json").read_text())
    source_paths = scripts + scenes + [ROOT / "project.godot", ROOT / "data/demo_rules.json"]
    for path in source_paths:
        for resource in re.findall(r'res://[^"\s)]+', path.read_text()):
            assert (ROOT / resource.removeprefix("res://")).is_file(), f"Missing {resource} in {path}"
    for scene in scenes:
        text = scene.read_text()
        for prefix, function in [("ext_resource", "ExtResource"), ("sub_resource", "SubResource")]:
            ids = re.findall(r'\[' + prefix + r'[^\n]* id="([^"]+)"', text)
            assert len(ids) == len(set(ids)), f"Duplicate IDs in {scene}"
            for used in re.findall(function + r'\("([^"]+)"\)', text):
                assert used in ids, f"Unknown {function} {used} in {scene}"
        declared = int(re.search(r'load_steps=(\d+)', text).group(1))
        actual = 1 + len(re.findall(r'^\[(?:ext_resource|sub_resource)\b', text, re.M))
        assert declared == actual, f"Wrong load_steps in {scene}: {declared} vs {actual}"
    expected_sizes = {
        "character/walk_spritesheet.png": (96, 96),
        "trees/tree_base.png": (128, 128), "trees/sapling.png": (128, 128),
        "terrain/grass_soil_tileset.png": (128, 128),
        "backgrounds/plains_background.png": (344, 192),
        "shop/brick_tile.png": (16, 16),
        "shop/brick_wall.png": (64, 64),
        "shop/wooden_shelf.png": (64, 64),
    }
    pngs = list((ROOT / "assets/sprites").rglob("*.png"))
    for path in pngs:
        size = check_png(path)
        relative = str(path.relative_to(ROOT / "assets/sprites"))
        expected = expected_sizes.get(relative, (16, 16) if relative.startswith("seeds/") else (32, 32))
        assert size == expected, f"Wrong sprite dimensions: {relative}"
    assert config["viewport"] == [960, 540]
    assert config["world"]["initial_unlocked"] < config["world"]["cells"]
    occupied = set()
    for item in config["obstacles"]:
        cells = set(range(item["start"], item["start"] + item["cells"]))
        assert not occupied & cells and max(cells) < config["world"]["cells"]
        occupied |= cells
    for crop in config["crops"].values():
        assert set(crop["genes"]) == set(config["traits"])
        for pair in crop["genes"].values():
            assert len(pair) == 2 and all(isinstance(a, int) and 0 <= a <= 5 for a in pair)
        assert all(crop[key] > 0 for key in ["cells", "sapling_time", "flower_time", "fruit_time", "seed_price", "fruit_price"])
    project = (ROOT / "project.godot").read_text()
    assert 'TimeManager=' not in project and 'DataManager=' not in project
    assert 'window/handheld/orientation=0' in project
    assert 'window/stretch/aspect="expand"' in project
    if args.gdscript:
        from gdtoolkit.parser import parser as gdparser
        gdparser._cache_dirpath = str(Path(tempfile.gettempdir()) / "milktea-gd-parser-cache")
        for path in scripts:
            gdparser.parse(path.read_text())
        print(f"PASS: GDScript grammar ({len(scripts)} files; not engine type checking)")
    if args.font:
        from fontTools.ttLib import TTFont
        font = TTFont(ROOT / "assets/fonts/GroveSans.otf")
        covered = font.getBestCmap()
        text = "".join(path.read_text() for path in scripts if path.parent.name != "tests")
        text += json.dumps(config, ensure_ascii=False)
        missing = sorted({c for c in text if ord(c) >= 0x3000 and ord(c) not in covered})
        assert not missing, f"UI font missing: {''.join(missing)}"
        print("PASS: bundled Chinese UI font coverage")
    print(f"PASS: references, {len(scenes)} scenes, {len(pngs)} PNGs, demo configuration")
    print("NOT RUN: Godot compilation, runtime tests, rendered UI and device input")


if __name__ == "__main__":
    main()
