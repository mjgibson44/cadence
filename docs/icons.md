# Icons

Cadence's icons were exported one at a time from the Figma design system. That
design system draws **Feather** — which is checkable rather than a guess: the
shipped `IconZap` is Feather's `zap` scaled from a 24-unit grid to a 16-unit
one (13,2 → 8.667,1.333), `IconSun` carries Feather's distinctive 4.22/5.64 ray
endpoints, and so on for the rest. The only exception is `IconPause`, which is
a filled shape rather than Feather's two stroked rectangles.

So the icon pack that matches the design system is one Cadence was already
using. `tools/icons.py` pulls from it directly:

- **[Feather](https://feathericons.com) 4.29.2** (MIT) — 287 icons. Preferred
  for anything it has, because an icon taken from here is pixel-identical to
  what a Figma export would have produced.
- **[Lucide](https://lucide.dev) 0.454.0** (ISC) — Feather's maintained fork,
  ~1,600 icons on the same 24px grid with the same 2px round-capped stroke.
  Supplies everything Feather never drew: `dumbbell`, `bed`, `utensils`,
  `footprints`, `sparkles`, `brain`, and so on.

Both versions are pinned. An icon that quietly redraws itself between builds is
a design change nobody asked for — Lucide in particular has redesigned some of
the icons it inherited (`zap` is the clearest case), which is exactly why
Feather comes first.

Licence texts: [icon-licenses.md](icon-licenses.md).

## Adding an icon

1. Add a row to `tools/icons.tsv`:

   ```
   IconSomething	lucide:something	Move	something keywords people will search
   ```

   Columns are tab-separated: asset name, source, picker group, search
   keywords. `source` is `feather:<name>`, `lucide:<name>`, or `figma` for the
   originals, which the script leaves alone.

2. Run the generator, then regenerate the project:

   ```
   python3 tools/icons.py
   xcodegen
   ```

3. `IconCatalogTests` checks that every catalog entry actually loads from the
   bundle, and `testRenderIconSheet` draws the whole set to
   `/tmp/.../cadence-snapshots/9b-icon-sheet.png` for a look.

`python3 tools/icons.py --check` fails if the assets are out of date, and
`--refresh` re-downloads instead of using `tools/.icon-cache/`.

## What the generator does

The source icons are 24×24 with a 2px stroke; the Figma exports are 16×16 with
a 1.6px one. Same ratio (0.1 of the viewBox), so the art needs no rescaling —
only the stroke width is normalised, to 2.4 on the 24-unit grid.

Everything else is about staying inside what Xcode's asset catalog will take.
The Figma exports contain nothing but absolute cubic paths, so the generator
reduces each source icon to the same thing: `<line>`, `<polygon>`, `<circle>`
and `<rect>` become path data, and arcs, quadratics and the `S`/`T` shorthands
are flattened to cubics (`tools/svgpath.py`).

## How an icon choice is stored

A habit or session type stores whatever the picker gave it, which is now the
**asset name** (`IconDumbbell`). Choices made before the catalog existed stored
an **SF Symbol** name instead; `Theme.symbolAssets` maps those fourteen onto
the assets that replaced them. `TypeIcon.asset(for:)` is the one place that
resolves either form, and the menu bar goes through it too — most of the
catalog has no SF Symbol standing behind it, so `Image(systemName:)` alone
would have drawn nothing there.
