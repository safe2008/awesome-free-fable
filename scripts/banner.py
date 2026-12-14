#!/usr/bin/env python3
"""Draw assets/awesome-free-fable-banner-{light,dark}.png and assets/social-preview.png.   pip install cairocffi"""
import math, pathlib, tempfile
import cairocffi as cairo

ROOT = pathlib.Path(__file__).resolve().parent.parent
ACCENT = (0.85, 0.47, 0.34)          # warm clay
GREEN = (0.38, 0.78, 0.45)
THEMES = {
    "light": dict(bg=(0.965, 0.957, 0.937), ink=(0.12, 0.11, 0.10), sub=(0.40, 0.38, 0.36), card=(1, 1, 1),
                  line=(0.86, 0.84, 0.81), term=(0.10, 0.10, 0.11), termtxt=(0.92, 0.92, 0.90), dot=(0.82, 0.80, 0.77)),
    "dark": dict(bg=(0.085, 0.082, 0.08), ink=(0.96, 0.95, 0.93), sub=(0.68, 0.66, 0.63), card=(0.14, 0.135, 0.13),
                 line=(0.26, 0.25, 0.24), term=(0.04, 0.04, 0.045), termtxt=(0.92, 0.92, 0.90), dot=(0.18, 0.175, 0.17)),
}

def rrect(c, x, y, w, h, r):
    c.new_sub_path()
    c.arc(x + w - r, y + r, r, -math.pi / 2, 0); c.arc(x + w - r, y + h - r, r, 0, math.pi / 2)
    c.arc(x + r, y + h - r, r, math.pi / 2, math.pi); c.arc(x + r, y + r, r, math.pi, 3 * math.pi / 2); c.close_path()

def text(c, s, x, y, size, color, family="Inter", weight=cairo.FONT_WEIGHT_NORMAL):
    c.select_font_face(family, cairo.FONT_SLANT_NORMAL, weight); c.set_font_size(size); c.set_source_rgb(*color)
    c.move_to(x, y); c.show_text(s); return c.text_extents(s)[4]

def house(c, x, y, s, color):
    """Simple house mark."""
    c.set_source_rgb(*color); c.set_line_width(s * 0.09); c.set_line_join(cairo.LINE_JOIN_ROUND); c.set_line_cap(cairo.LINE_CAP_ROUND)
    c.move_to(x + s * 0.08, y + s * 0.48); c.line_to(x + s * 0.5, y + s * 0.1); c.line_to(x + s * 0.92, y + s * 0.48); c.stroke()
    rrect(c, x + s * 0.2, y + s * 0.42, s * 0.6, s * 0.5, s * 0.06); c.stroke()
    c.select_font_face("DejaVu Sans Mono", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD); c.set_font_size(s * 0.26)
    c.move_to(x + s * 0.3, y + s * 0.78); c.show_text("</>")

def draw(path, W, H, t):
    th = THEMES[t]; k = H / 560
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H); c = cairo.Context(s)
    c.set_source_rgb(*th["bg"]); c.paint(); c.set_source_rgb(*th["dot"])
    for gx in range(20, W, 28):
        for gy in range(20, H, 28):
            c.arc(gx, gy, 1.2, 0, 2 * math.pi); c.fill()
    L = 80 * k
    house(c, L, 62 * k, 52 * k, ACCENT)
    pill = "LOCAL  ·  FREE  ·  OPEN SOURCE"
    c.select_font_face("Inter", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD); c.set_font_size(15 * k)
    pw = c.text_extents(pill)[4] + 36 * k
    rrect(c, L + 68 * k, 70 * k, pw, 36 * k, 18 * k); c.set_source_rgba(*ACCENT, 0.14); c.fill()
    text(c, pill, L + 86 * k, 93 * k, 15 * k, ACCENT, weight=cairo.FONT_WEIGHT_BOLD)
    x = L + text(c, "awesome-free-", L, 200 * k, 74 * k, th["ink"], "Inter Display", cairo.FONT_WEIGHT_BOLD)
    text(c, "fable", x, 200 * k, 74 * k, ACCENT, "Inter Display", cairo.FONT_WEIGHT_BOLD)
    text(c, "A free coding AI distilled from Fable 5's coding traces,", L, 262 * k, 25 * k, th["sub"])
    text(c, "running on your own machine. No API key, no limits.", L, 296 * k, 25 * k, th["sub"])
    x = L
    for big, small in [("35B", "total params"), ("3B", "active per token"), ("7", "GGUF sizes"), ("$0", "per month")]:
        c.select_font_face("Inter Display", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD); c.set_font_size(30 * k); bw = c.text_extents(big)[4]
        c.select_font_face("Inter", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_NORMAL); c.set_font_size(15 * k); sw = c.text_extents(small)[4]
        w = max(bw, sw) + 36 * k
        rrect(c, x, 340 * k, w, 82 * k, 14 * k); c.set_source_rgb(*th["card"]); c.fill_preserve()
        c.set_source_rgb(*th["line"]); c.set_line_width(1.2); c.stroke()
        text(c, big, x + 18 * k, 380 * k, 30 * k, ACCENT, "Inter Display", cairo.FONT_WEIGHT_BOLD)
        text(c, small, x + 18 * k, 406 * k, 15 * k, th["sub"]); x += w + 14 * k
    text(c, "github.com/RitOnchain/awesome-free-fable   ·   @RitOnchain", L, 500 * k, 15 * k, th["sub"])
    # terminal
    tw, thh = 600 * k, 340 * k; tx, ty = W - 80 * k - tw, 110 * k
    rrect(c, tx, ty, tw, thh, 18 * k); c.set_source_rgb(*th["term"]); c.fill()
    for i, col in enumerate([(0.93, 0.42, 0.37), (0.96, 0.75, 0.31), GREEN]):
        c.arc(tx + (28 + i * 22) * k, ty + 26 * k, 6.5 * k, 0, 2 * math.pi); c.set_source_rgb(*col); c.fill()
    mono = "DejaVu Sans Mono"; fs = 15.5 * k; lx = tx + 28 * k; yy = ty + 72 * k
    grey = (0.58, 0.58, 0.56); tt = th["termtxt"]
    lines = [[("$ ", grey), ("llama-server \\", tt)], [("    -m ", tt), ("...Fable-5-...-Q4_K_M.gguf", (0.95, 0.75, 0.55))],
             [("    --ple ", tt), ("Qwen4-35B-A3B-PLE-Q8_0.gguf", (0.95, 0.75, 0.55))], [("    --jinja -c 65536 --port 8091", tt)], [("", tt)],
             [("✓ ", GREEN), ("server is listening on", tt)], [("  http://127.0.0.1:8091", (0.55, 0.75, 0.98))],
             [("✓ ", GREEN), ("VS Code · OpenCode · Python", tt)]]
    for ln in lines:
        x = lx
        for seg, col in ln:
            x += text(c, seg, x, yy, fs, col, mono)
        yy += 31 * k
    s.write_to_png(str(path))

def social(path, t="light"):
    tmp = pathlib.Path(tempfile.mkdtemp()) / "b.png"; draw(tmp, 1600, 560, t)
    W, H = 1280, 640; src = cairo.ImageSurface.create_from_png(str(tmp))
    s = cairo.ImageSurface(cairo.FORMAT_ARGB32, W, H); c = cairo.Context(s)
    c.set_source_rgb(*THEMES[t]["bg"]); c.paint(); k = W / 1600; top = (H - 560 * k) / 2
    c.set_source_rgb(*THEMES[t]["dot"])
    for gx in range(20, 1600, 28):
        for gy in range(-560, 1120, 28):
            y = top + (20 + gy) * k
            if (y < top or y > top + 560 * k) and 0 <= y <= H:
                c.arc(gx * k, y, 1.2 * k, 0, 2 * math.pi); c.fill()
    c.translate(0, top); c.scale(k, k); c.set_source_surface(src, 0, 0); c.paint(); s.write_to_png(str(path))

if __name__ == "__main__":
    out = ROOT / "assets"; out.mkdir(exist_ok=True)
    draw(out / "awesome-free-fable-banner-light.png", 1600, 560, "light"); draw(out / "awesome-free-fable-banner-dark.png", 1600, 560, "dark"); social(out / "social-preview.png")
    print("wrote banners and social preview")
