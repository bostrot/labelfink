#!/usr/bin/env python3
"""Builds assets/motifs from the lists in tool/assets/motifs.

    tool/assets/setup.sh                  once
    tool/assets/import_motifs.py          all categories
    tool/assets/import_motifs.py kitchen  only this one
    tool/assets/import_motifs.py --check  only look for mistakes

A list is tool/assets/motifs/<category>.json:

    {"motifs": [
      {"id": "kitchen-pot", "from": "mdi:pot-steam",
       "words": {"en": "pot, cooking", "de": "Topf, Kochen", ...}},
      {"id": "food-apple", "from": "noto:1f34e"}
    ]}

`from` is a source in sources.json and a name inside it; `noto` takes the code
point. Emoji get their words in all languages from Unicode CLDR; `words` adds
to them, and comes first. The first word is the name on screen. CLDR also has
names of people, characters and brands; names.json lists those to leave out.
"""

import json
import re
import sys
import urllib.parse
import urllib.request
import xml.etree.ElementTree as ET
from pathlib import Path

from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen
from fontTools.svgLib.path import SVGPath
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent.parent
CACHE = HERE / ".cache"
OUT = ROOT / "assets" / "motifs"
LANGUAGES = ["en", "de", "zh", "hi", "es", "ar", "fr", "pt"]
SOURCES = json.loads((HERE / "sources.json").read_text())
# People, characters and brands: nobody finds them in this app.
NAMES = set(json.loads((HERE / "names.json").read_text()))
SVG = "{http://www.w3.org/2000/svg}"


def fetch(url, target):
    if not target.exists():
        target.parent.mkdir(parents=True, exist_ok=True)
        with urllib.request.urlopen(url, timeout=60) as answer:
            data = answer.read()
        part = target.with_name(target.name + ".part")
        part.write_bytes(data)
        part.replace(target)
    return target


def source_file(source, name):
    info = SOURCES[source]
    path = info["file"].format(name=name)
    if source == "own":
        return ROOT / path
    repo = info["url"].removeprefix("https://github.com/")
    url = "https://raw.githubusercontent.com/{}/{}/{}".format(
        repo, info["ref"], urllib.parse.quote(path)
    )
    return fetch(url, CACHE / source / path)


def round_path(data):
    return re.sub(
        r"-?\d+\.\d+",
        lambda m: f"{float(m[0]):.2f}".rstrip("0").rstrip(".") or "0",
        data,
    )


def from_svg(path):
    """Every shape as (path data, stroke width or 0)."""
    root = ET.fromstring(path.read_bytes())
    box = [float(v) for v in root.get("viewBox", "0 0 24 24").split()]
    if box[0] or box[1]:
        raise ValueError("viewBox has to start at 0 0")
    shapes = []

    def walk(node, fill, stroke, width):
        fill = node.get("fill", fill)
        stroke = node.get("stroke", stroke)
        width = node.get("stroke-width", width)
        if node.get("transform"):
            raise ValueError("transform is not supported")
        for child in node:
            walk(child, fill, stroke, width)
        tag = node.tag.removeprefix(SVG)
        if tag in ("svg", "g", "title", "desc", "defs"):
            return
        # Tabler starts each file with an invisible square.
        if fill == "none" and stroke == "none":
            return
        svg = ET.Element(SVG + "svg")
        plain = {
            key: value
            for key, value in node.attrib.items()
            if key not in ("fill", "stroke", "stroke-width", "class", "opacity")
        }
        ET.SubElement(svg, node.tag, plain)
        pen = SVGPathPen(None)
        SVGPath.fromstring(ET.tostring(svg)).draw(pen)
        data = round_path(pen.getCommands())
        if fill != "none" and data:
            shapes.append((data, 0))
        if stroke != "none" and data:
            shapes.append((data, float(width)))

    walk(root, "currentColor", "none", "1")
    return box[2:], shapes


_noto = None


def from_noto(code):
    global _noto
    if _noto is None:
        font = TTFont(source_file("noto", ""))
        _noto = instantiateVariableFont(font, {"wght": 700})
    glyph = _noto.getBestCmap().get(int(code, 16))
    if glyph is None:
        raise ValueError(f"no drawing for {code}")
    glyphs = _noto.getGlyphSet()
    from fontTools.pens.boundsPen import BoundsPen

    bounds = BoundsPen(glyphs)
    glyphs[glyph].draw(bounds)
    left, bottom, right, top = bounds.bounds
    # To a box of 100 units, y downwards, nothing around it.
    scale = 100 / max(right - left, top - bottom)
    pen = SVGPathPen(glyphs, ntos=lambda v: f"{v:.1f}".rstrip("0").rstrip("."))
    glyphs[glyph].draw(
        TransformPen(pen, (scale, 0, 0, -scale, -left * scale, top * scale))
    )
    size = [round((right - left) * scale, 1), round((top - bottom) * scale, 1)]
    return size, [(pen.getCommands(), 0)]


_cldr = {}


def cldr_words(code, language):
    if language not in _cldr:
        file = source_file("cldr", language)
        _cldr[language] = json.loads(file.read_text())["annotations"]["annotations"]
    entry = _cldr[language].get(chr(int(code, 16)), {})
    words = entry.get("tts", []) + entry.get("default", [])
    return [word for word in words if word.lower() not in NAMES]


def words_for(item, language):
    source, name = item["from"].split(":", 1)
    words = [
        word.strip()
        for word in item.get("words", {}).get(language, "").split(",")
        if word.strip()
    ]
    if source == "noto":
        words += cldr_words(name, language)
    seen = set()
    return [w for w in words if not (w.lower() in seen or seen.add(w.lower()))]


def build(listing, check):
    category = listing.stem
    problems, motifs, used = [], [], set()
    words = {language: {} for language in LANGUAGES}
    for item in json.loads(listing.read_text())["motifs"]:
        try:
            source, name = item["from"].split(":", 1)
            if not re.fullmatch(category + r"-[a-z0-9-]+", item["id"]):
                raise ValueError(f"id has to start with {category}-")
            if source == "noto":
                size, shapes = from_noto(name)
            else:
                size, shapes = from_svg(source_file(source, name))
            if not shapes:
                raise ValueError("nothing to draw")
            for language in LANGUAGES:
                found = words_for(item, language)
                if not found:
                    raise ValueError(f"no words for {language}")
                words[language][item["id"]] = ", ".join(found)
        except Exception as error:
            problems.append(f"{category}: {item.get('id')}: {error}")
            continue
        used.add(source)
        if source == "noto":
            used.add("cldr")
        entry = {"id": item["id"], "s": source}
        if size != [24, 24]:
            entry["v"] = [int(v) if v == int(v) else v for v in size]
        entry["p"] = [
            data if not width else {"d": data, "w": width} for data, width in shapes
        ]
        motifs.append(entry)
    if not check and not problems:
        credit = {
            key: {k: SOURCES[key][k] for k in ("name", "author", "license", "url")}
            for key in sorted(used)
        }
        pack = {"category": category, "sources": credit, "motifs": motifs}
        write(OUT / f"{category}.json", pack)
        for language in LANGUAGES:
            write(OUT / "words" / f"{category}.{language}.json", words[language])
    print(f"{category}: {len(motifs)} motifs")
    return problems, [m["id"] for m in motifs]


def write(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    text = json.dumps(data, ensure_ascii=False, separators=(",", ":"))
    path.write_text(text.replace('{"id"', '\n{"id"') + "\n")


def main():
    arguments = [a for a in sys.argv[1:] if not a.startswith("-")]
    check = "--check" in sys.argv
    problems, ids = [], []
    for listing in sorted((HERE / "motifs").glob("*.json")):
        if arguments and listing.stem not in arguments:
            continue
        found, names = build(listing, check)
        problems += found
        ids += names
    problems += [f"{i}: used twice" for i in sorted({i for i in ids if ids.count(i) > 1})]
    print(f"{len(ids)} motifs in all")
    for problem in problems:
        print("error:", problem, file=sys.stderr)
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
