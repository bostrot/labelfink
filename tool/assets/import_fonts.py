#!/usr/bin/env python3
"""Builds assets/fonts from the lists in tool/assets/fonts.

    tool/assets/setup.sh                 once
    tool/assets/import_fonts.py          all lists
    tool/assets/import_fonts.py clean    only this one
    tool/assets/import_fonts.py --check  only look at what is in assets/fonts

A list is tool/assets/fonts/<name>.json, an array of

    {"id": "oswald", "name": "Oswald", "group": "condensed",
     "path": "ofl/oswald/Oswald[wght].ttf", "weights": [500, 700],
     "scripts": ["Latn"], "author": "The Oswald Project Authors"}

`path` is a file in https://github.com/google/fonts. A family with one file per
weight has `"paths": {"500": "...", "700": "..."}` instead. `"thin": 2` takes
points out of rough outlines, see thin().

`scripts` is a promise: the font has every letter of our languages in that
script, or it is refused.

    Latn  English, German, Spanish, French, Portuguese
    Arab  Arabic, with its digits and marks
    Deva  Hindi
    Hans  the 3,755 most used Chinese characters (GB 2312, first level).
          The fallback font has all 6,763; the app takes the rest from there.
    Grek, Cyrl  only in the fallback

Fonts are cut down to the letters the app needs, which makes them "modified
versions": a font whose own name is a Reserved Font Name is refused, unless
`"whole": true` ships it untouched.
"""

import json
import math
import re
import sys
import urllib.parse
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

from fontTools import subset
from fontTools.pens.basePen import decomposeQuadraticSegment
from fontTools.pens.recordingPen import RecordingPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

from import_motifs import CACHE, HERE, ROOT, fetch

GOOGLE = "https://raw.githubusercontent.com/google/fonts/ba5b6e57f9ba58c967fbe54dafb5eaa12fcc77c9/"
OUT = ROOT / "assets" / "fonts"
TOTAL_LIMIT = 6_000_000

# Without these a language cannot be written.
LATIN = set(map(ord, "".join(map(chr, range(0x20, 0x7F))) + (
    "ÄÖÜäöüß" "ÁÉÍÓÚÑáéíóúñ¿¡" "ÀÂÆÇÈÊËÎÏÔŒÙÛŸàâæçèêëîïôœùûÿ" "ÃÕãõ"
    "«»‘’“”–—…€°×ºª"
)))
ARABIC = (
    {0x60C, 0x61B, 0x61F, 0x640}
    | set(range(0x621, 0x63B))
    | set(range(0x641, 0x653))
    | set(range(0x660, 0x66A))
    | {0x670}
)
HINDI = (
    {0x901, 0x902, 0x903, 0x93C, 0x943, 0x950, 0x964}
    | (set(range(0x905, 0x90C)) | {0x90F, 0x910, 0x911, 0x913, 0x914})
    | (set(range(0x915, 0x93A)) - {0x929, 0x931, 0x933, 0x934})
    | set(range(0x93E, 0x943))
    | {0x945, 0x947, 0x948, 0x949, 0x94B, 0x94C, 0x94D}
    | set(range(0x966, 0x970))
)


def gb2312(first, last):
    found = set()
    for high in range(first, last):
        for low in range(0xA1, 0xFF):
            try:
                found.add(ord(bytes([high, low]).decode("gb2312")))
            except UnicodeDecodeError:
                pass
    return found


REQUIRED = {
    "Latn": LATIN,
    "Arab": ARABIC,
    "Deva": HINDI,
    "Hans": gb2312(0xB0, 0xD8) | set(map(ord, "，。、！？：；（）")),
    "Grek": set(range(0x391, 0x3CF)) - {0x3A2},
    "Cyrl": set(range(0x410, 0x450)) | {0x401, 0x451},
}
# How the letters of these scripts join is in GSUB, under one of these names.
SHAPING = {"Arab": {"arab"}, "Deva": {"dev2", "dev3", "deva"}}


def letters(item):
    """All a font keeps, if it has it."""
    scripts = item["scripts"]
    wanted = set(range(0x20, 0x7F))
    if "Latn" in scripts:
        wanted |= set(range(0xA0, 0x100)) | {0x152, 0x153, 0x178, 0x1E9E}
        wanted |= {0x2BC, 0x2C6, 0x2DA, 0x2DC}
        if not {"Arab", "Deva"} & set(scripts):
            # Polish, Czech, Turkish and so on. The fonts for Arabic and Hindi
            # are big enough; there these letters come from the fallback.
            wanted |= set(range(0x100, 0x180))
    if "Latn" in scripts or not item.get("fallback"):
        wanted |= set(range(0x2010, 0x2027)) | set(range(0x2030, 0x203B))
        wanted |= set(range(0x20A0, 0x20C1)) | {0x2116, 0x2122, 0x2126}
        wanted |= set(range(0x2150, 0x215F)) | set(range(0x2190, 0x2199))
        wanted |= {0x2070, 0x2212, 0x2215, 0x2248, 0x2260, 0x2264, 0x2265}
        wanted |= set(range(0x2074, 0x208F))
    if "Arab" in scripts:
        wanted |= set(range(0x600, 0x700)) | set(range(0x200C, 0x2010))
    if "Deva" in scripts:
        wanted |= set(range(0x900, 0x980)) | {0x200C, 0x200D, 0x25CC}
    if "Grek" in scripts:
        wanted |= set(range(0x370, 0x400))
    if "Cyrl" in scripts:
        wanted |= set(range(0x400, 0x530))
    if "Hans" in scripts:
        # Punctuation, kana and everyday characters; the fallback also has the
        # rare ones. Greek and Cyrillic of GB 2312 are in Noto Sans.
        wanted |= gb2312(0xA1, 0xA6)
        wanted |= gb2312(0xB0, 0xF8 if item.get("fallback") else 0xD8)
        wanted |= set(range(0xFF01, 0xFF5F))
    return wanted


def reserved_names(licence):
    # The licence text itself explains the term, so look at the first lines.
    head = licence.split("This Font Software")[0]
    names = []
    for line in re.findall(r"Reserved Font Names?\b(.*)", head, re.I):
        quoted = re.findall(r"[\"'“‘]([^\"'”’]+)[\"'”’]", line)
        names += quoted or [line]
    return [name.strip(" .,:;").lower() for name in names if name.strip(" .,:;")]


def thin(font, tolerance):
    """Fewer points in rough outlines. `tolerance` is in thousandths of the
    font size: on a label 96 dots high, 3 is less than a third of a dot. A
    letter stays as it is when that does not make it smaller."""
    limit = tolerance * font["head"].unitsPerEm / 1000
    glyphs = font["glyf"]

    def off_line(point, a, b):
        dx, dy = b[0] - a[0], b[1] - a[1]
        length = math.hypot(dx, dy)
        if not length:
            return math.dist(point, a)
        along = ((point[0] - a[0]) * dx + (point[1] - a[1]) * dy) / length**2
        along = min(1, max(0, along))
        return math.dist(point, (a[0] + along * dx, a[1] + along * dy))

    def simple(points):
        keep = {0, len(points) - 1}
        todo = [(0, len(points) - 1)]
        while todo:
            first, last = todo.pop()
            worst, at = limit, None
            for i in range(first + 1, last):
                away = off_line(points[i], points[first], points[last])
                if away > worst:
                    worst, at = away, i
            if at is not None:
                keep.add(at)
                todo += [(first, at), (at, last)]
        return [points[i] for i in sorted(keep)]

    for name in glyphs.keys():
        glyph = glyphs[name]
        if glyph.numberOfContours <= 0:
            continue
        record = RecordingPen()
        glyph.draw(record, glyphs)
        outlines = []
        for step, points in record.value:
            if step == "moveTo":
                outlines.append([points[0]])
            elif step == "lineTo":
                outlines[-1].append(points[0])
            elif step == "qCurveTo":
                if points[-1] is None:
                    # Only curve points: start between the last and the first.
                    start = tuple((a + b) / 2 for a, b in zip(points[-2], points[0]))
                    points = (*points[:-1], start)
                    outlines.append([start])
                for control, end in decomposeQuadraticSegment(points):
                    begin = outlines[-1][-1]
                    for i in range(1, 7):
                        t = i / 6
                        outlines[-1].append(tuple(
                            (1 - t) ** 2 * a + 2 * t * (1 - t) * b + t * t * c
                            for a, b, c in zip(begin, control, end)
                        ))
        pen = TTGlyphPen(None)
        for outline in outlines:
            if outline[0] != outline[-1]:
                outline.append(outline[0])
            # Two halves, or a closed line would shrink to one point.
            far = max(range(len(outline)), key=lambda i: math.dist(outline[0], outline[i]))
            points = simple(outline[: far + 1])[:-1] + simple(outline[far:])[:-1]
            if len(points) < 3:
                continue
            pen.moveTo(points[0])
            for point in points[1:]:
                pen.lineTo(point)
            pen.closePath()
        new = pen.glyph()
        if new.numberOfContours and len(new.compile(glyphs)) < len(glyph.compile(glyphs)):
            glyphs[name] = new
            advance, _ = font["hmtx"][name]
            new.recalcBounds(glyphs)
            font["hmtx"][name] = (advance, new.xMin)


def ideograph(code):
    return 0x2E80 <= code <= 0x9FFF


def ranges(codes):
    """{0x20, 0x21, 0x41} -> "20-21 41"."""
    parts = []
    for code in sorted(codes):
        if parts and parts[-1][1] == code - 1:
            parts[-1][1] = code
        else:
            parts.append([code, code])
    return " ".join(f"{a:x}" if a == b else f"{a:x}-{b:x}" for a, b in parts)


def look_at(item, path):
    """What the file can write. Raises when it is less than promised."""
    font = TTFont(path)
    codes = set(font.getBestCmap())
    for script in item["scripts"]:
        needed = REQUIRED[script]
        if script == "Hans" and item.get("fallback"):
            needed = needed | gb2312(0xB0, 0xF8)
        missing = needed - codes
        if missing:
            shown = "".join(map(chr, sorted(missing)[:40]))
            raise ValueError(f"{script}: {len(missing)} letters missing: {shown}")
        if script in SHAPING:
            table = font["GSUB"].table.ScriptList.ScriptRecord
            if not SHAPING[script] & {record.ScriptTag for record in table}:
                raise ValueError(f"{script}: letters do not join")
    return codes


def build(item):
    paths = item.get("paths") or {
        weight: item["path"] for weight in item.get("weights", [None])
    }
    folder = next(iter(paths.values())).rsplit("/", 1)[0]
    name = "OFL.txt" if folder.startswith("ofl/") else "LICENSE.txt"
    licence = fetch(
        GOOGLE + f"{folder}/{name}", CACHE / "fonts" / folder / name
    ).read_text()
    whole = item.get("whole", False)
    reserved = reserved_names(licence) if name == "OFL.txt" else []
    if not whole and any(r in item["name"].lower() for r in reserved):
        raise ValueError(f'name is reserved: {reserved}; set "whole" or leave it out')
    files = []
    codes = None
    copyright_line = ""
    for weight, path in paths.items():
        raw = fetch(GOOGLE + urllib.parse.quote(path), CACHE / "fonts" / path)
        target = item["id"] + (f"-{weight}" if weight else "") + ".ttf"
        # Same input, same file: keep the date of the original.
        font = TTFont(raw, recalcTimestamp=False)
        copyright_line = str(font["name"].getDebugName(0) or "").strip()
        if whole:
            (OUT / "files" / target).write_bytes(raw.read_bytes())
        else:
            if "fvar" in font:
                axes = {axis.axisTag: axis.defaultValue for axis in font["fvar"].axes}
                if weight:
                    axes["wght"] = int(weight)
                font = instantiateVariableFont(font, axes, updateFontNames=False)
            if weight:
                font["OS/2"].usWeightClass = int(weight)
            # Joining, marks, kerning and ligatures stay. Small capitals and
            # other letter forms nobody can switch on go.
            options = subset.Options(hinting=False)
            options.name_IDs += [13, 14]
            # Chinese is set one square after the other and needs none.
            if "Hans" in item["scripts"]:
                options.layout_features = []
            cutter = subset.Subsetter(options)
            cutter.populate(unicodes=letters(item))
            cutter.subset(font)
            if "thin" in item:
                thin(font, item["thin"])
            font.save(OUT / "files" / target)
        found = look_at(item, OUT / "files" / target)
        codes = found if codes is None else codes & found
        files.append(target)
    entry = {
        key: item[key]
        for key in ("id", "name", "group", "scripts", "author", "fallback")
        if key in item
    }
    return entry | {
        "files": files,
        "license": "OFL-1.1" if name == "OFL.txt" else "Apache-2.0",
        "copyright": " ".join(copyright_line.split()),
        "url": f"https://github.com/google/fonts/tree/main/{folder}",
        # Chinese characters are left out here: too many to list.
        "covers": ranges(c for c in codes if not ideograph(c)),
    }


def attempt(item):
    try:
        return build(item), None
    except Exception as error:
        return None, str(error)


def check():
    problems = []
    seen = set()
    total = 0
    for listing in sorted(OUT.glob("*.json")):
        for item in json.loads(listing.read_text()):
            for file in item["files"]:
                path = OUT / "files" / file
                seen.add(file)
                try:
                    total += path.stat().st_size
                    codes = look_at(item, path)
                    listed = set()
                    for part in item["covers"].split():
                        first, _, last = part.partition("-")
                        listed |= set(range(int(first, 16), int(last or first, 16) + 1))
                    if listed - codes:
                        raise ValueError("covers more than the file has")
                except Exception as error:
                    problems.append(f"{listing.stem}: {file}: {error}")
    for path in (OUT / "files").iterdir():
        if path.name not in seen:
            problems.append(f"{path.name} is in no list")
    print(f"{len(seen)} files, {total / 1e6:.2f} MB")
    if total > TOTAL_LIMIT:
        problems.append(f"together more than {TOTAL_LIMIT / 1e6} MB")
    return problems


def main():
    names = [a for a in sys.argv[1:] if a != "--check"]
    problems = []
    if "--check" not in sys.argv:
        (OUT / "files").mkdir(parents=True, exist_ok=True)
        lists = {
            listing.stem: json.loads(listing.read_text())
            for listing in sorted((HERE / "fonts").glob("*.json"))
            if not names or listing.stem in names
        }
        with ProcessPoolExecutor(6) as pool:
            work = {
                name: [(item["id"], pool.submit(attempt, item)) for item in items]
                for name, items in lists.items()
            }
            for name, builds in work.items():
                done = []
                for font_id, build_result in builds:
                    entry, error = build_result.result()
                    if error:
                        problems.append(f"{name}: {font_id}: {error}")
                        continue
                    done.append(entry)
                    sizes = [
                        f"{(OUT / 'files' / f).stat().st_size // 1024} kB"
                        for f in entry["files"]
                    ]
                    print(f"{name}: {font_id}: {', '.join(sizes)}")
                text = ",\n".join(json.dumps(i, ensure_ascii=False) for i in done)
                (OUT / f"{name}.json").write_text(f"[\n{text}\n]\n")
    problems += check()
    for problem in problems:
        print("error:", problem, file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
