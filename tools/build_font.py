#!/usr/bin/env python3
"""Subset an OFL Noto Sans CJK collection to the game's current UI characters.

Requires fonttools; the source font is not downloaded by this script.
Run from any directory, then commit the generated OTF alongside its license.
"""

import argparse
import json
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTCollection

ROOT = Path(__file__).resolve().parents[1]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    args = parser.parse_args()
    collection = TTCollection(args.source)
    font = next(
        font for font in collection.fonts
        if font["name"].getDebugName(1) == "Noto Sans CJK SC"
    )
    text = "".join(chr(code) for code in range(32, 127))
    text += "".join(p.read_text() for p in (ROOT / "scripts").rglob("*.gd"))
    text += (ROOT / "data/demo_rules.json").read_text()
    # Include labels in JSON as decoded text as well as punctuation used by controls.
    text += json.dumps(json.loads((ROOT / "data/demo_rules.json").read_text()), ensure_ascii=False)
    text += "…×·•—–−←→↑↓≥≤、。！？：；（）【】％￥"
    options = subset.Options()
    options.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]
    options.name_legacy = True
    options.name_languages = [0x409]
    subsetter = subset.Subsetter(options=options)
    subsetter.populate(text=text)
    subsetter.subset(font)
    # Distinguish this modified font from its upstream family.
    for name_id, value in {1: "Grove Sans", 3: "GroveSans-Regular-1", 4: "Grove Sans Regular", 6: "GroveSans-Regular"}.items():
        font["name"].setName(value, name_id, 3, 1, 0x409)
    font["CFF "].cff.fontNames = ["GroveSans-Regular"]
    top = font["CFF "].cff.topDictIndex[0]
    top.FamilyName = "Grove Sans"
    top.FullName = "Grove Sans Regular"
    output = ROOT / "assets/fonts/GroveSans.otf"
    output.parent.mkdir(parents=True, exist_ok=True)
    font.save(output)
    print(f"Generated {output.relative_to(ROOT)} ({output.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
