#!/usr/bin/env python3
"""Builds the app's icon assets from tools/icons.tsv.

The icons Cadence shipped with were exported one at a time from the Figma
design system, which draws Feather. That makes Feather — and Lucide, its
maintained fork on the same grid — drop-in sources for everything Figma was
going to be asked for next, so the set can grow without a round trip through
the design file.

Each source icon is 24x24 with a 2px round-capped stroke; each Figma export is
16x16 with a 1.6px one. Same ratio, so the only normalising needed is the
stroke width — the art is left on its own 24-unit grid. Shapes and arcs are
flattened to plain cubic paths, which is all the Figma exports ever contained
and so all the asset catalog is known to take.

Usage:
    python3 tools/icons.py            # fetch what's missing, write assets
    python3 tools/icons.py --refresh  # ignore the cache and re-fetch
    python3 tools/icons.py --check    # fail if any asset is out of date
"""

import argparse
import json
import pathlib
import re
import sys
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from svgpath import flatten_path, shape_to_path  # noqa: E402

ROOT = pathlib.Path(__file__).resolve().parent.parent
MANIFEST = ROOT / "tools" / "icons.tsv"
CACHE = ROOT / "tools" / ".icon-cache"
ASSETS = ROOT / "Cadence" / "Resources" / "Assets.xcassets"
CATALOG = ROOT / "Cadence" / "Utilities" / "IconCatalog.swift"

# Pinned: an icon that quietly redraws itself between builds is a design
# change nobody asked for.
PACKS = {
    "feather": (
        "https://raw.githubusercontent.com/feathericons/feather/v4.29.2/icons/{name}.svg",
        "Feather 4.29.2 (MIT)",
    ),
    "lucide": (
        "https://raw.githubusercontent.com/lucide-icons/lucide/0.454.0/icons/{name}.svg",
        "Lucide 0.454.0 (ISC)",
    ),
}

# 1.6/16 in the Figma exports; the art here is on the 24-unit grid instead.
STROKE_WIDTH = "2.4"

CONTENTS_JSON = {
    "images": [{"filename": "icon.svg", "idiom": "universal"}],
    "info": {"author": "xcode", "version": 1},
    "properties": {
        "preserves-vector-representation": True,
        "template-rendering-intent": "template",
    },
}

SVG_NS = "http://www.w3.org/2000/svg"


class Icon:
    def __init__(self, asset, source, group, label):
        self.asset = asset
        self.source = source
        self.group = group
        self.label = label

    @property
    def is_figma(self):
        return self.source == "figma"

    @property
    def pack_and_name(self):
        pack, _, name = self.source.partition(":")
        return pack, name


def read_manifest():
    icons, seen = [], {}
    for number, line in enumerate(MANIFEST.read_text().splitlines(), start=1):
        line = line.rstrip()
        if not line or line.lstrip().startswith("#"):
            continue
        fields = line.split("\t")
        if len(fields) != 4:
            sys.exit(f"{MANIFEST}:{number}: expected 4 tab-separated fields, got {len(fields)}")
        asset, source, group, label = (f.strip() for f in fields)
        if asset in seen:
            sys.exit(f"{MANIFEST}:{number}: duplicate asset {asset} (also line {seen[asset]})")
        if not source == "figma":
            pack = source.partition(":")[0]
            if pack not in PACKS:
                sys.exit(f"{MANIFEST}:{number}: unknown pack {pack!r}")
        seen[asset] = number
        icons.append(Icon(asset, source, group, label))
    return icons


def fetch(icon, refresh):
    pack, name = icon.pack_and_name
    cached = CACHE / pack / f"{name}.svg"
    if cached.exists() and not refresh:
        return cached.read_text()
    url = PACKS[pack][0].format(name=name)
    try:
        with urllib.request.urlopen(url, timeout=30) as response:
            body = response.read().decode("utf-8")
    except urllib.error.HTTPError as error:
        if error.code == 404:
            sys.exit(f"{icon.asset}: {pack} has no icon named {name!r} ({url})")
        raise
    cached.parent.mkdir(parents=True, exist_ok=True)
    cached.write_text(body)
    return body


def local_name(tag):
    return tag.split("}", 1)[-1]


def normalize(svg_text, asset):
    """Source SVG -> the one-line, cubic-paths-only shape the app ships."""
    root = ET.fromstring(svg_text)
    view_box = root.get("viewBox", "0 0 24 24")

    paths = []
    for element in root.iter():
        tag = local_name(element.tag)
        if tag in ("svg", "g", "defs", "title", "desc", "clipPath"):
            continue
        data = shape_to_path(tag, element.attrib)
        if data is None:
            sys.exit(f"{asset}: unsupported element <{tag}>")
        if not data.strip():
            continue
        # A shape carrying its own fill is solid art, not stroked line work
        # (Lucide uses this for pupils and the like); keep that distinction.
        filled = element.get("fill") not in (None, "none")
        paths.append((flatten_path(data), filled))

    if not paths:
        sys.exit(f"{asset}: source SVG has no drawable content")

    lines = [
        f'<svg width="24" height="24" viewBox="{view_box}" fill="none" '
        f'xmlns="{SVG_NS}">'
    ]
    for data, filled in paths:
        if filled:
            lines.append(f'<path d="{data}" fill="black"/>')
        else:
            lines.append(
                f'<path d="{data}" stroke="black" stroke-width="{STROKE_WIDTH}" '
                f'stroke-linecap="round" stroke-linejoin="round"/>'
            )
    lines.append("</svg>")
    return "\n".join(lines) + "\n"


def swift_string(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"') + '"'


def render_catalog(icons):
    groups = []
    for icon in icons:
        if icon.group not in groups:
            groups.append(icon.group)

    lines = [
        "// Generated by tools/icons.py from tools/icons.tsv. Do not edit by hand.",
        "//",
        "// Art: " + ", ".join(sorted({PACKS[p][1] for p in PACKS})) + ",",
        "// plus the icons exported from the Cadence Figma design system.",
        "",
        "import Foundation",
        "",
        "/// Every icon in the asset catalog, in the order the picker offers them.",
        "enum IconCatalog {",
        "    struct Entry {",
        "        /// The asset name, which is also how a habit or session type",
        "        /// stores its choice.",
        "        let asset: String",
        "        let group: String",
        "        /// What the picker's search field matches on.",
        "        let keywords: String",
        "    }",
        "",
        "    static let groups: [String] = [",
    ]
    lines += [f"        {swift_string(group)}," for group in groups]
    lines += [
        "    ]",
        "",
        "    static let all: [Entry] = [",
    ]
    for icon in icons:
        lines.append(
            f"        Entry(asset: {swift_string(icon.asset)}, "
            f"group: {swift_string(icon.group)}, "
            f"keywords: {swift_string(icon.label)}),"
        )
    lines += [
        "    ]",
        "",
        "    /// Asset names, for the membership test that tells a stored icon",
        "    /// choice apart from a bare SF Symbol name.",
        "    static let assetNames: Set<String> = Set(all.map(\\.asset))",
        "",
        "    static func entries(in group: String) -> [Entry] {",
        "        all.filter { $0.group == group }",
        "    }",
        "",
        "    /// The icons matching a picker search, across every group. An empty",
        "    /// query matches nothing here — the picker shows its groups instead.",
        "    static func search(_ query: String) -> [Entry] {",
        "        let needle = query.trimmingCharacters(in: .whitespaces).lowercased()",
        "        guard !needle.isEmpty else { return [] }",
        "        return all.filter { $0.keywords.contains(needle) }",
        "    }",
        "}",
        "",
    ]
    return "\n".join(lines)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--refresh", action="store_true",
                        help="re-download every icon instead of using the cache")
    parser.add_argument("--check", action="store_true",
                        help="exit non-zero if anything would change")
    args = parser.parse_args()

    icons = read_manifest()
    stale = []

    for icon in icons:
        imageset = ASSETS / f"{icon.asset}.imageset"
        if icon.is_figma:
            if not (imageset / "icon.svg").exists():
                sys.exit(f"{icon.asset}: marked figma but {imageset}/icon.svg is missing")
            continue
        svg = normalize(fetch(icon, args.refresh), icon.asset)
        targets = {
            imageset / "icon.svg": svg,
            imageset / "Contents.json": json.dumps(CONTENTS_JSON, indent=2) + "\n",
        }
        for path, body in targets.items():
            if path.exists() and path.read_text() == body:
                continue
            stale.append(path)
            if not args.check:
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_text(body)

    catalog = render_catalog(icons)
    if not CATALOG.exists() or CATALOG.read_text() != catalog:
        stale.append(CATALOG)
        if not args.check:
            CATALOG.write_text(catalog)

    # An imageset the manifest no longer lists is dead weight in the bundle.
    wanted = {icon.asset for icon in icons}
    orphans = sorted(
        path.name[: -len(".imageset")]
        for path in ASSETS.glob("Icon*.imageset")
        if path.name[: -len(".imageset")] not in wanted
    )
    if orphans:
        print("orphaned imagesets (not in icons.tsv): " + ", ".join(orphans), file=sys.stderr)

    if args.check:
        if stale:
            print("out of date:\n  " + "\n  ".join(str(p) for p in stale), file=sys.stderr)
            return 1
        print(f"{len(icons)} icons up to date")
        return 0

    print(f"{len(icons)} icons; {len(stale)} file(s) written")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
