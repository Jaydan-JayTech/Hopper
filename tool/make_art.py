"""Draws Hopper's app icon, DMG background and installer artwork.

Run:  python3 tool/make_art.py   (needs Pillow)
Writes everything into assets/branding/.
"""
import os
from PIL import Image, ImageDraw, ImageFont, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "branding")
FONTS = os.path.join(ROOT, "assets", "fonts")
os.makedirs(OUT, exist_ok=True)

INK = (22, 19, 15)
INK_DARK = (21, 19, 15)
CREAM = (243, 239, 230)
PANEL = (255, 255, 255)
ORANGE = (255, 107, 44)
MUTED = (107, 99, 88)
LINE = (221, 213, 198)
GREEN = (31, 122, 77)


def font(name, size, weight):
    f = ImageFont.truetype(os.path.join(FONTS, name), size)
    try:
        f.set_variation_by_axes([weight])
    except Exception:
        pass
    return f


def grotesk(size, weight=700):
    return font("SpaceGrotesk.ttf", size, weight)


def mono(size, weight=500):
    return font("JetBrainsMono.ttf", size, weight)


def hopper_shape(cx, top, w, s):
    """Funnel outline (list of points) centred on cx, scaled by s."""
    hw = w / 2
    return [
        (cx - hw, top),
        (cx + hw, top),
        (cx + hw * 0.38, top + 270 * s),
        (cx + hw * 0.38, top + 360 * s),
        (cx - hw * 0.38, top + 360 * s),
        (cx - hw * 0.38, top + 270 * s),
    ]


def draw_mark(d, cx, top, w, s, outline, fill=ORANGE, shadow=INK, card=True, card_fill=CREAM):
    """The Hopper mark: an SD card dropping into an orange hopper, hard shadow."""
    lw = max(2, round(26 * s))
    if card:
        cw, ch = 150 * s, 190 * s
        cx0, cy0 = cx - cw / 2 + 30 * s, top - ch * 0.62
        notch = 40 * s
        pts = [(cx0 + notch, cy0), (cx0 + cw, cy0), (cx0 + cw, cy0 + ch), (cx0, cy0 + ch), (cx0, cy0 + notch)]
        sh = [(x + 16 * s, y + 16 * s) for x, y in pts]
        d.polygon(sh, fill=shadow)
        d.polygon(pts, fill=card_fill)
        d.line(pts + [pts[0], pts[1]], fill=outline, width=lw, joint="curve")
        for i in range(4):
            x = cx0 + 38 * s + i * 26 * s
            d.rectangle([x, cy0 + 22 * s, x + 12 * s, cy0 + 58 * s], fill=outline)
    pts = hopper_shape(cx, top, w, s)
    off = 24 * s
    d.polygon([(x + off, y + off) for x, y in pts], fill=shadow)
    d.polygon(pts, fill=fill)
    d.line(pts + [pts[0], pts[1]], fill=outline, width=lw, joint="curve")
    # little rim line
    d.line([(cx - w / 2 + 40 * s, top + 70 * s), (cx + w / 2 - 40 * s, top + 70 * s)], fill=outline, width=max(2, round(14 * s)))


def rounded(size, radius, fill, outline=None, width=0):
    img = Image.new("RGBA", size, (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle([0, 0, size[0] - 1, size[1] - 1], radius=radius, fill=fill, outline=outline, width=width)
    return img


# ---------------------------------------------------------------- App icon
def make_icon():
    S = 1024
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    # soft drop shadow like a real macOS icon
    sh = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    ImageDraw.Draw(sh).rounded_rectangle([100, 112, 924, 936], radius=185, fill=(0, 0, 0, 110))
    sh = sh.filter(ImageFilter.GaussianBlur(18))
    img.alpha_composite(sh)
    base = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    bd = ImageDraw.Draw(base)
    bd.rounded_rectangle([100, 100, 924, 924], radius=185, fill=CREAM, outline=INK, width=22)
    # subtle dotted grid
    dots = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    dd = ImageDraw.Draw(dots)
    for x in range(160, 900, 48):
        for y in range(160, 900, 48):
            dd.ellipse([x - 3, y - 3, x + 3, y + 3], fill=LINE + (255,))
    mask = Image.new("L", (S, S), 0)
    ImageDraw.Draw(mask).rounded_rectangle([140, 140, 884, 884], radius=150, fill=255)
    base.paste(dots, (0, 0), Image.composite(dots.getchannel("A"), Image.new("L", (S, S), 0), mask))
    draw_mark(bd, 512, 430, 520, 1.0, INK)
    img.alpha_composite(base)
    img.save(os.path.join(OUT, "icon_1024.png"))
    return img


def export_icons(icon):
    mac = os.path.join(OUT, "macos")
    os.makedirs(mac, exist_ok=True)
    for n in (16, 32, 64, 128, 256, 512, 1024):
        icon.resize((n, n), Image.LANCZOS).save(os.path.join(mac, f"app_icon_{n}.png"))
    # Windows icon: use a tighter crop so it fills the square
    win = icon.crop((90, 90, 934, 934)).resize((256, 256), Image.LANCZOS)
    win.save(os.path.join(OUT, "app_icon.ico"), sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])


# ---------------------------------------------------------------- DMG background
def make_dmg(scale):
    W, H = 660 * scale, 420 * scale
    s = scale
    img = Image.new("RGB", (W, H), CREAM)
    d = ImageDraw.Draw(img)
    for x in range(20 * s, W, 24 * s):
        for y in range(20 * s, H, 24 * s):
            d.ellipse([x - 1 * s, y - 1 * s, x + 1 * s, y + 1 * s], fill=LINE)
    # header bar
    d.rectangle([0, 0, W, 64 * s], fill=CREAM)
    d.line([(0, 64 * s), (W, 64 * s)], fill=INK, width=2 * s)
    # mini logo
    lx, ly = 28 * s, 18 * s
    d.rounded_rectangle([lx, ly, lx + 28 * s, ly + 28 * s], radius=9 * s, fill=ORANGE, outline=INK, width=2 * s)
    d.text((lx + 40 * s, ly - 3 * s), "Hopper", font=grotesk(26 * s), fill=INK)
    d.text((W - 28 * s, ly + 6 * s), "v1.0 · macOS", font=mono(12 * s), fill=MUTED, anchor="ra")

    # drop targets (icons sit on these; create-dmg places them at y=200)
    for cx in (165, 495):
        x0, y0 = (cx - 86) * s, (200 - 80) * s
        bw, bh = 172 * s, 186 * s
        d.rounded_rectangle([x0 + 6 * s, y0 + 6 * s, x0 + bw + 6 * s, y0 + bh + 6 * s], radius=26 * s, fill=INK)
        d.rounded_rectangle([x0, y0, x0 + bw, y0 + bh], radius=26 * s, fill=PANEL, outline=INK, width=2 * s)

    # chunky arrow
    ax0, ax1, ay = 276 * s, 384 * s, 213 * s
    d.rounded_rectangle([ax0 + 5 * s, ay - 9 * s, ax1 - 18 * s + 5 * s, ay + 9 * s + 5 * s], radius=9 * s, fill=INK)
    d.rounded_rectangle([ax0, ay - 9 * s, ax1 - 18 * s, ay + 9 * s], radius=9 * s, fill=ORANGE, outline=INK, width=2 * s)
    head = [(ax1 - 30 * s, ay - 28 * s), (ax1 + 6 * s, ay), (ax1 - 30 * s, ay + 28 * s)]
    d.polygon([(x + 5 * s, y + 5 * s) for x, y in head], fill=INK)
    d.polygon(head, fill=ORANGE, outline=INK, width=2 * s)

    # text
    d.text((W / 2, 336 * s), "Drag Hopper into Applications", font=grotesk(24 * s), fill=INK, anchor="mm")
    d.text((W / 2, 360 * s), "Then open it from Launchpad. Plug in a card and press the orange button.",
           font=font("Inter.ttf", 12 * s, 450), fill=MUTED, anchor="mm")
    # footer chips
    chips = ["ANY CAMERA", "COPY", "CHECK", "SAFE TO FORMAT"]
    f = mono(10 * s, 600)
    widths = [d.textlength(c, font=f) + 20 * s for c in chips]
    total = sum(widths) + 8 * s * (len(chips) - 1)
    x = (W - total) / 2
    for c, w in zip(chips, widths):
        fill = ORANGE if c == "SAFE TO FORMAT" else PANEL
        d.rounded_rectangle([x, 382 * s, x + w, 404 * s], radius=11 * s, fill=fill, outline=INK, width=max(1, int(1.5 * s)))
        d.text((x + w / 2, 393 * s), c, font=f, fill=INK, anchor="mm")
        x += w + 8 * s
    name = "dmg_background.png" if scale == 1 else "dmg_background@2x.png"
    img.save(os.path.join(OUT, name), dpi=(72 * scale, 72 * scale))


# ---------------------------------------------------------------- Inno Setup artwork
def make_wizard_large(w, h, name):
    s = w / 164
    img = Image.new("RGB", (w, h), INK_DARK)
    d = ImageDraw.Draw(img)
    for x in range(int(10 * s), w, int(14 * s)):
        for y in range(int(10 * s), h, int(14 * s)):
            d.ellipse([x - 0.8 * s, y - 0.8 * s, x + 0.8 * s, y + 0.8 * s], fill=(52, 46, 38))
    draw_mark(d, w / 2 - 5 * s, 122 * s, 104 * s, 0.2 * s, CREAM, shadow=(0, 0, 0), card_fill=INK_DARK)
    d.text((w / 2, 232 * s), "Hopper", font=grotesk(int(30 * s)), fill=CREAM, anchor="mm")
    d.text((w / 2, 256 * s), "CARD OFFLOAD", font=mono(int(8.5 * s), 600), fill=ORANGE, anchor="mm")
    d.rectangle([0, h - 6 * s, w, h], fill=ORANGE)
    img.save(os.path.join(OUT, name))


def make_wizard_small(n, name):
    img = Image.new("RGB", (n, n), PANEL)
    d = ImageDraw.Draw(img)
    s = n / 55
    d.rounded_rectangle([4 * s, 4 * s, n - 4 * s, n - 4 * s], radius=10 * s, fill=CREAM, outline=INK, width=max(1, round(2 * s)))
    draw_mark(d, n / 2 - 1 * s, 24 * s, 30 * s, 0.06 * s, INK, card=False)
    img.save(os.path.join(OUT, name))


if __name__ == "__main__":
    icon = make_icon()
    export_icons(icon)
    make_dmg(1)
    make_dmg(2)
    for w, h in ((164, 314), (246, 471), (328, 628)):
        make_wizard_large(w, h, f"wizard_{w}.bmp")
    for n in (55, 83, 110):
        make_wizard_small(n, f"wizard_small_{n}.bmp")
    print("Artwork written to", OUT)
