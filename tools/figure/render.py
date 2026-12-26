#!/usr/bin/env python3
"""Preview pictures of the point diagram and the session screen, drawn with the same numbers
as the app (geom.py for the figure, the same label math as DiagramLayout.swift). Not a real
screenshot: fonts and anti-aliasing differ. Needs Pillow.

  python3 tools/figure/render.py OUT_DIR        # session screen at two iPhone sizes
  python3 tools/figure/render.py --check        # the label overlap check, like the unit test
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from geom import *

GAP, MARGIN, CHAR_W, LINE_H = 18.0, 4.0, 0.6, 1.3
MIN_FONT = 9.0
DOT, ACTIVE = 5.0, 9.0
BALL = 13.0  # the ball core and glow the label must clear

def bez(p0, p1, p2, p3, n=24, include_start=False):
    out = []
    rng = range(0, n) if include_start else range(1, n + 1)
    for i in rng:
        t = i / n; mt = 1 - t
        out.append((mt**3*p0[0]+3*mt*mt*t*p1[0]+3*mt*t*t*p2[0]+t**3*p3[0],
                    mt**3*p0[1]+3*mt*mt*t*p1[1]+3*mt*t*t*p2[1]+t**3*p3[1]))
    return out

def flatten(cmds):
    pts = []; cur = None
    for k, a in cmds:
        if k in ("M", "L"): cur = a; pts.append(a)
        else: pts += bez(cur, a[0:2], a[2:4], a[4:6]); cur = a[4:6]
    return pts

def _place(width, height, font, naming, P):
    lh = font * LINE_H
    labels = {}
    for k, side in LABEL_SIDE.items():
        cx, cy = P(*POINTS[k]); text = NAMES[k][1 if naming == 1 else 0]
        want = len(text) * font * CHAR_W
        if side == "left":
            w = max(0, min(want, cx - GAP - MARGIN)); x = cx - GAP - w; y = cy - lh / 2
        elif side == "right":
            w = max(0, min(want, width - (cx + GAP) - MARGIN)); x = cx + GAP; y = cy - lh / 2
        elif side == "aboveRight":
            w = max(0, min(want, width - (cx + GAP) - MARGIN)); x = cx + GAP; y = cy - lh * 0.6
        elif side == "farLeft":
            edge = P(FIG_X0, 0)[0] - 6
            w = max(0, min(want, edge - MARGIN)); x = edge - w; y = cy - lh / 2
        else:
            w = max(0, min(want, width - (cx + GAP) - MARGIN)); x = cx + GAP; y = cy + lh * 0.15
        y = max(0, min(y, height - lh))
        labels[k] = ((x, y, w, lh), text, side)
    return labels

def _clear(labels, dots, samples):
    keys = list(labels)
    for i, a in enumerate(keys):
        r = labels[a][0]
        for b in keys[i+1:]:
            if overlaps(r, labels[b][0]): return False
        for (cx, cy) in dots:
            d = BALL
            if overlaps(r, (cx - d, cy - d, 2 * d, 2 * d)): return False
        for (x, y) in samples:
            if r[0] - 1 < x < r[0] + r[2] + 1 and r[1] - 1 < y < r[1] + r[3] + 1: return False
    return True

def layout(width, height, font, naming=0):
    figw = FIG_X1 - FIG_X0
    room = font * CHAR_W * 9 + GAP
    s = max(0.1, min(height / UNIT_H, max(0.1, (width - 2 * room) / figw)))
    ox = width / 2 - (FIG_X0 + FIG_X1) / 2 * s
    oy = (height - UNIT_H * s) / 2
    P = lambda x, y: (ox + x * s, oy + y * s)
    loop_pts = [P(*POINTS[k]) for k in ORBIT]
    samples = []
    n = len(loop_pts)
    for i in range(n):
        p0, p1, p2, p3 = loop_pts[(i-1) % n], loop_pts[i], loop_pts[(i+1) % n], loop_pts[(i+2) % n]
        c1 = (p1[0]+(p2[0]-p0[0])/6, p1[1]+(p2[1]-p0[1])/6); c2 = (p2[0]-(p3[0]-p1[0])/6, p2[1]-(p3[1]-p1[1])/6)
        samples += bez(p1, c1, c2, p2, include_start=True)
    dots = [P(*POINTS[k]) for k in POINTS]
    f = font
    labels = _place(width, height, f, naming, P)
    while f > MIN_FONT and not _clear(labels, dots, samples):
        f -= 0.5
        labels = _place(width, height, f, naming, P)
    return s, ox, oy, P, labels, samples, f

def overlaps(a, b):
    return a[0] < b[0] + b[2] and b[0] < a[0] + a[2] and a[1] < b[1] + b[3] and b[1] < a[1] + a[3]

def problems(width, height, font, naming):
    s, ox, oy, P, labels, samples, f = layout(width, height, font, naming)
    out = []
    keys = list(labels)
    for i, a in enumerate(keys):
        r = labels[a][0]
        if r[0] < 0 or r[1] < 0 or r[0] + r[2] > width + 0.01 or r[1] + r[3] > height + 0.01:
            out.append("%s label leaves the view" % a)
        for b in keys[i+1:]:
            if overlaps(r, labels[b][0]): out.append("%s and %s labels overlap" % (a, b))
        for k in POINTS:
            cx, cy = P(*POINTS[k]); d = BALL
            if overlaps(r, (cx - d, cy - d, 2 * d, 2 * d)): out.append("%s label covers the %s dot" % (a, k))
        for (x, y) in samples:
            if r[0] - 1 < x < r[0] + r[2] + 1 and r[1] - 1 < y < r[1] + r[3] + 1:
                out.append("%s label crosses the loop" % a); break
    return out

def check():
    bad = 0
    for w in (320, 375, 393, 430):
        for h in (280, 360, 440, 540):
            for f in (11, 12, 14, 16, 18):
                for n in (0, 1):
                    p = problems(w, h, f, n)
                    used = layout(w, h, f, n)[6]
                    if used < f and h >= 360: print("note: font", f, "shrinks to", used, "at", w, "x", h)
                    if p: bad += 1; print(w, h, f, n, p[:3])
    print("cases with problems:", bad)
    return bad

def draw_diagram(img, d, x0, y0, width, height, font_pt, k, naming=0, focus=None, dark=False, font_path=None):
    from PIL import ImageFont
    s, ox, oy, P, labels, samples, font_pt = layout(width, height, font_pt, naming)
    T = lambda p: ((x0 + ox + p[0] * s) * k, (y0 + oy + p[1] * s) * k)
    fill = (255, 255, 255, 34) if dark else (0, 0, 0, 20)
    edge = (255, 255, 255, 80) if dark else (0, 0, 0, 60)
    from PIL import Image, ImageDraw
    body = [T(p) for p in flatten(BODY)]
    arm = [T(p) for p in flatten(ARM)]
    lw = max(1, int(1.0 * k))
    d.polygon(body, fill=fill)
    # Arm: same tone as the body at the shoulder, a little darker lower down, so it grows out of it.
    shade = Image.new("RGBA", img.size, (0, 0, 0, 0)); sd = ImageDraw.Draw(shade)
    top, bottom = T((0, 106))[1], T((0, 146))[1]
    for yy in range(int(top), int(max(p[1] for p in arm)) + 2):
        t = min(1, max(0, (yy - top) / max(1, bottom - top)))
        sd.line([(0, yy), (img.size[0], yy)], fill=(255, 255, 255, int(22 * t)) if dark else (0, 0, 0, int(16 * t)))
    mask = Image.new("L", img.size, 0); ImageDraw.Draw(mask).polygon(arm, fill=255)
    from PIL import ImageChops
    img.paste((255, 255, 255) if dark else (0, 0, 0), mask=ImageChops.multiply(shade.split()[3], mask))
    # Body edge everywhere except under the arm.
    em = Image.new("L", img.size, 0); ed = ImageDraw.Draw(em); ed.line(body + [body[0]], fill=255, width=lw); ed.polygon(arm, fill=0)
    img.paste(edge[:3], mask=em.point(lambda v: v * edge[3] // 255))
    d.line([T(p) for p in flatten(ARM_EDGE)], fill=edge, width=lw, joint="curve")
    d.line([T(p) for p in flatten(THUMB)], fill=(edge[0], edge[1], edge[2], edge[3] // 2), width=lw, joint="curve")
    loop = [((x0 + x) * k, (y0 + y) * k) for x, y in samples]
    d.line(loop + [loop[0]], fill=(219, 158, 77, 110), width=int(3 * k), joint="curve")
    for name, (x, y) in POINTS.items():
        X, Y = T((x, y)); r = (ACTIVE if name == focus else DOT) * k
        col = (219, 158, 77, 255) if name in ORBIT else (255, 159, 10, 255)
        d.ellipse([X - r, Y - r, X + r, Y + r], fill=col)
    if focus:
        X, Y = T(POINTS[focus])
        for rr, al in ((15, 70), (11, 140), (8, 255)):
            d.ellipse([X - rr * k, Y - rr * k, X + rr * k, Y + rr * k], fill=(255, 250, 235, al) if rr == 12 else (219, 158, 77, al))
    f = ImageFont.truetype(font_path, int(font_pt * k * 0.95))
    for name, (r, text, side) in labels.items():
        x, y, w, h = r
        size = font_pt * k * 0.95
        tw = d.textlength(text, font=f)
        ff = f
        if tw > w * k and w > 0:
            ff = ImageFont.truetype(font_path, max(1, int(size * (w * k) / tw))); tw = d.textlength(text, font=ff)
        tx = (x0 + x + w) * k - tw if side in ("left", "farLeft") else (x0 + x) * k
        col = ((255, 255, 255) if dark else (0, 0, 0)) if name == focus else ((174, 174, 178) if dark else (99, 99, 102))
        d.text((tx, (y0 + y + h / 2) * k), text, fill=col, font=ff, anchor="lm")

def screen(path, width, height, k, safe_top, safe_bottom, font_path, bold_path, focus="mingmen", dark=False):
    from PIL import Image, ImageDraw, ImageFont
    W, H = int(width * k), int(height * k)
    img = Image.new("RGB", (W, H), (0, 0, 0) if dark else (255, 255, 255))
    d = ImageDraw.Draw(img, "RGBA")
    fg = (255, 255, 255) if dark else (0, 0, 0)
    sec = (174, 174, 178) if dark else (99, 99, 102)
    accent = (186, 133, 60)
    F = lambda p, s: ImageFont.truetype(p, int(s * k))
    y = safe_top + 8
    # header: close button, time, progress bar
    d.rounded_rectangle([16 * k, y * k, 60 * k, (y + 44) * k], radius=22 * k, fill=(118, 118, 128, 40))
    d.text((38 * k, (y + 22) * k), "\u2715", fill=accent, font=F(font_path, 20), anchor="mm")
    d.text((width / 2 * k, (y + 22) * k), "11:48", fill=sec, font=F(font_path, 15), anchor="mm")
    y += 54
    d.rounded_rectangle([16 * k, y * k, (width - 16) * k, (y + 4) * k], radius=2 * k, fill=(118, 118, 128, 50))
    d.rounded_rectangle([16 * k, y * k, (16 + (width - 32) * 0.22) * k, (y + 4) * k], radius=2 * k, fill=accent)
    y += 12
    controls_h = 64 + 16
    strip_h = 44
    text_h = 30 + 6 + 66
    diag_h = height - safe_bottom - controls_h - strip_h - text_h - y - 8
    draw_diagram(img, d, 0, y, width, diag_h, 12, k, focus=focus, dark=dark, font_path=font_path)
    y += diag_h + 4
    d.text((width / 2 * k, (y + 14) * k), "Mingmen", fill=fg, font=F(bold_path, 22), anchor="mm")
    y += 36
    for line in ("Lower back. The spine, directly", "behind the navel."):
        d.text((width / 2 * k, (y + 10) * k), line, fill=sec, font=F(font_path, 16), anchor="mm"); y += 21
    y = height - safe_bottom - controls_h - strip_h
    d.text((width / 2 * k, (y + 14) * k), "Still 92%     Heart 66     Head 3\u00b0", fill=sec, font=F(font_path, 12), anchor="mm")
    y = height - safe_bottom - controls_h
    cy = y + 40
    d.ellipse([(width / 2 - 32) * k, (cy - 32) * k, (width / 2 + 32) * k, (cy + 32) * k], fill=accent)
    for dx in (-7, 3):
        d.rounded_rectangle([(width / 2 + dx) * k, (cy - 12) * k, (width / 2 + dx + 5) * k, (cy + 12) * k], radius=1 * k, fill=(255, 255, 255))
    for side in (-1, 1):
        x = width / 2 + side * 90
        d.polygon([((x - side * 7) * k, (cy - 9) * k), ((x + side * 7) * k, cy * k), ((x - side * 7) * k, (cy + 9) * k)], fill=accent)
        d.rectangle([((x + side * 9) - 1.5) * k, (cy - 9) * k, ((x + side * 9) + 1.5) * k, (cy + 9) * k], fill=accent)
    img.save(path)

if __name__ == "__main__":
    if "--check" in sys.argv:
        sys.exit(1 if check() else 0)
    out = sys.argv[1] if len(sys.argv) > 1 else "."
    font = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
    bold = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"
    screen(os.path.join(out, "orbit-session-iphone-se.png"), 375, 667, 2, 20, 0, font, bold)
    screen(os.path.join(out, "orbit-session-iphone-15-pro-max.png"), 430, 932, 3, 59, 34, font, bold)
    print("written to", out)
