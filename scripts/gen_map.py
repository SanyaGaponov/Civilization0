#!/usr/bin/env python3
"""Convert an ASCII map into a memory file (.mem) and a preview .png.

Usage: gen_map.py <map.txt> <output prefix>
"""
import os
import sys

from pngio import write_png

MAP_W, MAP_H = 32, 32          # stored map size (as in game_pkg.sv)
VISIBLE_W, VISIBLE_H = 20, 12  # playable tiles (red frame in the preview)

# char -> (terrain code, 12-bit colour), as in game_pkg.sv
LEGEND = {
    "~": (0x0, 0x15A),  # ocean
    ".": (0x1, 0x4A3),  # grass
    ",": (0x2, 0xBB5),  # plains
    "f": (0x3, 0x262),  # forest
    "h": (0x4, 0x864),  # hills
    "^": (0x5, 0xAAA),  # mountain
}
COLOR = {code: rgb for code, rgb in LEGEND.values()}


def load(path):
    rows = [line.rstrip("\n") for line in open(path, encoding="utf-8")]
    rows = [r for r in rows if r and not r.startswith("#")]
    if len(rows) > MAP_H:
        sys.exit(f"{path}: {len(rows)} rows, max is {MAP_H}")
    grid = [[0] * MAP_W for _ in range(MAP_H)]
    for y, row in enumerate(rows):
        if len(row) > MAP_W:
            sys.exit(f"{path}:{y + 1}: {len(row)} columns, max is {MAP_W}")
        for x, ch in enumerate(row):
            if ch not in LEGEND:
                sys.exit(f"{path}:{y + 1}:{x + 1}: unknown terrain '{ch}' (use one of {''.join(LEGEND)})")
            grid[y][x] = LEGEND[ch][0]
    return grid, len(rows[0]) if rows else 0, len(rows)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    src, out = sys.argv[1], sys.argv[2]
    os.makedirs(os.path.dirname(out) or ".", exist_ok=True)
    grid, w, h = load(src)
    flat = [grid[y][x] for y in range(MAP_H) for x in range(MAP_W)]

    with open(out + ".mem", "w") as f:
        f.write("\n".join(f"{v:x}" for v in flat) + "\n")

    # Preview: the playable part only; the rest of the stored map is never drawn
    if w > VISIBLE_W or h > VISIBLE_H:
        print(f"{src}: warning: {w}x{h} tiles, only the first {VISIBLE_W}x{VISIBLE_H} are played")
    s = 8  # preview pixels per tile
    img = bytearray()
    for py in range(VISIBLE_H * s):
        for px in range(VISIBLE_W * s):
            c = COLOR[grid[py // s][px // s]]
            img += bytes((((c >> 8) & 0xF) * 17, ((c >> 4) & 0xF) * 17, (c & 0xF) * 17))
    write_png(out + "_preview.png", VISIBLE_W * s, VISIBLE_H * s, img)

    print(f"{src}: {w}x{h} tiles drawn -> {out}.mem / _preview.png ({MAP_W}x{MAP_H} stored)")


if __name__ == "__main__":
    main()
