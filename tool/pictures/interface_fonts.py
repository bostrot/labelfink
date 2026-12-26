#!/usr/bin/env python3
"""Makes Rubik with Chinese and Hindi letters, for pictures only.

    sh tool/assets/setup.sh
    tool/assets/.cache/venv/bin/python tool/pictures/interface_fonts.py

On a phone these letters come from the system; a picture taken by a test has
no system fonts. Rubik itself has the Arabic ones. The app itself never gets these files: they go to
build/picture_fonts/, one per script and weight.
"""

from pathlib import Path

from fontTools.merge import Merger
from fontTools.subset import Options, Subsetter
from fontTools.ttLib import TTFont
from fontTools.ttLib.scaleUpem import scale_upem
from fontTools.varLib.instancer import instantiateVariableFont

ROOT = Path(__file__).resolve().parent.parent.parent
OUT = ROOT / "build" / "picture_fonts"
FONTS = ROOT / "assets" / "fonts" / "files"
SCRIPTS = {
    "zh": "noto-sc-600.ttf",
    "hi": "noto-devanagari-600.ttf",
}


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for language, name in SCRIPTS.items():
        for weight in (400, 600, 700, 800):
            latin = instantiateVariableFont(
                TTFont(ROOT / "assets" / "brand" / "Rubik.ttf"), {"wght": weight}
            )
            other = TTFont(FONTS / name)
            # Each letter from one font only, or the two get mixed up.
            only = Subsetter(Options(layout_features=["*"], notdef_outline=True))
            only.populate(unicodes=set(other.getBestCmap()) - set(latin.getBestCmap()))
            only.subset(other)
            if other["head"].unitsPerEm != latin["head"].unitsPerEm:
                scale_upem(other, latin["head"].unitsPerEm)
            for font in (latin, other):
                # For vertical lines, which nobody needs here. Merging
                # stumbles over them.
                for table in ("BASE", "vhea", "vmtx"):
                    if table in font:
                        del font[table]
            parts = [OUT / "latin.ttf", OUT / "other.ttf"]
            latin.save(parts[0])
            other.save(parts[1])
            font = Merger().merge([str(part) for part in parts])
            font["OS/2"].usWeightClass = weight
            # The line height of Rubik, as on a phone.
            for table, keys in {
                "hhea": ("ascent", "descent", "lineGap"),
                "OS/2": ("sTypoAscender", "sTypoDescender", "sTypoLineGap"),
            }.items():
                for key in keys:
                    setattr(font[table], key, getattr(latin[table], key))
            font.save(OUT / f"{language}-{weight}.ttf")
            for part in parts:
                part.unlink()
        print(language)


if __name__ == "__main__":
    main()
