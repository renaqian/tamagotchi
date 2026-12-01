"""
png_to_mif.py - turns the character PNGs into the MIF files the FPGA loads

run it from the project folder (the one with tamagotchi.qpf):

    python tools/png_to_mif.py

needs Python 3 and Pillow  (pip install pillow)

reads
    PNG/character1/  PNG/character2/  PNG/character3/
        each with the same 26 files: 00_egg.png ... 25_elder_sick_sleeping.png
        every picture is 80x60
    PNG/select.png   (optional, 160x120) your own selection screen.
                     if it's missing, one is made from 02_baby_happy.png of each character

writes
    MIF/pet_index.mif         5-bit colour number for every pet pixel (78 pictures)
    MIF/pet_palette.mif       32 colours (9-bit) for every pet picture
    MIF/select_160_9.mif      selection screen, 160x120, 9-bit colour
    MIF/background_320_9.mif  selection screen at 320x240 (VGA adapter start-up image)
    PNG/select_preview.png    what the selection screen will look like

if a character folder is missing a picture, character1's picture is used instead
(and a warning is printed) so the project still builds while you're drawing.

after running this, recompile in Quartus so the new MIFs get loaded.
"""

import os
import sys

try:
    from PIL import Image, ImageDraw, ImageFont
except ImportError:
    sys.exit("Pillow is not installed. Run:  pip install pillow")

# ---------------------------------------------------------------- settings

NAMES = [
    "00_egg", "01_dead",
    "02_baby_happy", "03_baby_sad", "04_baby_mad",
    "05_baby_sleeping", "06_baby_sick", "07_baby_sick_sleeping",
    "08_kid_happy", "09_kid_sad", "10_kid_mad",
    "11_kid_sleeping", "12_kid_sick", "13_kid_sick_sleeping",
    "14_adult_happy", "15_adult_sad", "16_adult_mad",
    "17_adult_sleeping", "18_adult_sick", "19_adult_sick_sleeping",
    "20_elder_happy", "21_elder_sad", "22_elder_mad",
    "23_elder_sleeping", "24_elder_sick", "25_elder_sick_sleeping",
]
CHARACTERS = ["character1", "character2", "character3"]

PET_W, PET_H = 80, 60
PAL_SIZE = 32            # colours per picture (5-bit index) - must match pet_display.v
SEL_W, SEL_H = 160, 120

# selection screen layout - MUST match SLOT_X0/1/2 and SLOT_Y in pet_display.v
SLOT_X = [10, 60, 110]
SLOT_Y = 40
THUMB_W, THUMB_H = 40, 30
THUMB_PICTURE = "02_baby_happy"   # picture used for each character's thumbnail

BG = (0x24, 0x24, 0x49)          # dark navy
TEXT = (0xFF, 0xFF, 0xFF)
DIM = (0x92, 0x92, 0x92)         # grey slot frame

ROOT = os.getcwd()
PNG_DIR = os.path.join(ROOT, "PNG")
MIF_DIR = os.path.join(ROOT, "MIF")

# ---------------------------------------------------------------- helpers


def to9(rgb):
    """24-bit colour -> 9-bit RRRGGGBBB (keep the top 3 bits of each channel)."""
    r, g, b = rgb[:3]
    return (r >> 5) << 6 | (g >> 5) << 3 | (b >> 5)


def from9(c):
    """9-bit colour -> 24-bit, for previews."""
    return tuple(((c >> s) & 7) * 255 // 7 for s in (6, 3, 0))


def load_rgb(path, size):
    im = Image.open(path).convert("RGBA")
    if im.size != size:
        sys.exit(f"ERROR: {path} is {im.size[0]}x{im.size[1]}, it must be {size[0]}x{size[1]}")
    # anything transparent is drawn on white
    flat = Image.new("RGBA", im.size, (255, 255, 255, 255))
    flat.alpha_composite(im)
    return flat.convert("RGB")


def pixels(im):
    if hasattr(im, "get_flattened_data"):
        return list(im.get_flattened_data())
    return list(im.getdata())


def write_mif(path, width, values):
    """MIF file, runs of the same value written as [a..b] : v; to keep it small."""
    digits = (width + 3) // 4
    with open(path, "w") as f:
        f.write(f"WIDTH={width};\nDEPTH={len(values)};\n\n")
        f.write("ADDRESS_RADIX=UNS;\nDATA_RADIX=HEX;\n\nCONTENT BEGIN\n")
        i = 0
        while i < len(values):
            j = i
            while j + 1 < len(values) and values[j + 1] == values[i]:
                j += 1
            v = format(values[i], "X").zfill(digits)
            if j == i:
                f.write(f"    {i} : {v};\n")
            else:
                f.write(f"    [{i}..{j}] : {v};\n")
            i = j + 1
        f.write("END;\n")
    print(f"  wrote {os.path.relpath(path, ROOT)}  ({len(values)} x {width} bits)")


def palettize(im):
    """80x60 picture -> (32 9-bit colours, 4800 colour numbers, colours reduced?)."""
    px9 = [to9(p) for p in pixels(im)]
    colours = sorted(set(px9))
    if len(colours) <= PAL_SIZE:
        palette = colours
        lookup = {c: i for i, c in enumerate(palette)}
        index = [lookup[c] for c in px9]
        reduced = False
    else:
        # too many colours: reduce to 32 (fast octree keeps small details best)
        im9 = Image.new("RGB", im.size)
        im9.putdata([from9(c) for c in px9])
        q = im9.quantize(colors=PAL_SIZE, method=Image.Quantize.FASTOCTREE,
                         dither=Image.Dither.NONE)
        raw = q.getpalette()[: PAL_SIZE * 3]
        palette = [to9(raw[i:i + 3]) for i in range(0, len(raw), 3)]
        index = pixels(q)
        reduced = True
    palette += [0] * (PAL_SIZE - len(palette))
    return palette, index, reduced


# ---------------------------------------------------------------- pets


def build_pets():
    index_all, palette_all = [], []
    previews = {}
    for c, char in enumerate(CHARACTERS):
        folder = os.path.join(PNG_DIR, char)
        missing = []
        reduced = 0
        for name in NAMES:
            path = os.path.join(folder, name + ".png")
            if not os.path.exists(path):
                if c == 0:
                    sys.exit(f"ERROR: {os.path.relpath(path, ROOT)} is missing")
                missing.append(name)
                path = os.path.join(PNG_DIR, CHARACTERS[0], name + ".png")
            im = load_rgb(path, (PET_W, PET_H))
            palette, index, was_reduced = palettize(im)
            reduced += was_reduced
            palette_all += palette
            index_all += index
            if name == THUMB_PICTURE:
                previews[c] = im
        print(f"  {char}: {reduced} of {len(NAMES)} pictures had more than "
              f"{PAL_SIZE} colours and were reduced to {PAL_SIZE}")
        if missing:
            print(f"  WARNING: {char} is missing {len(missing)} picture(s), "
                  f"using {CHARACTERS[0]}'s instead")
    write_mif(os.path.join(MIF_DIR, "pet_index.mif"), 5, index_all)
    write_mif(os.path.join(MIF_DIR, "pet_palette.mif"), 9, palette_all)
    return previews


# ---------------------------------------------------------------- selection screen


def centred_text(draw, font, y, text, colour):
    left, _, right, _ = draw.textbbox((0, 0), text, font=font)
    draw.text(((SEL_W - (right - left)) // 2, y), text, font=font, fill=colour)


def build_select(thumbs):
    custom = os.path.join(PNG_DIR, "select.png")
    if os.path.exists(custom):
        print("  using PNG/select.png for the selection screen")
        screen = load_rgb(custom, (SEL_W, SEL_H))
    else:
        screen = Image.new("RGB", (SEL_W, SEL_H), BG)
        draw = ImageDraw.Draw(screen)
        draw.fontmode = "1"                    # no anti-aliasing
        font = ImageFont.load_default()
        centred_text(draw, font, 12, "CHOOSE YOUR PET", TEXT)
        for c, x in enumerate(SLOT_X):
            thumb = thumbs[c].resize((THUMB_W, THUMB_H), Image.Resampling.BOX)
            screen.paste(thumb, (x, SLOT_Y))
            # 1-pixel grey frame; the yellow highlight goes just outside it
            draw.rectangle([x - 1, SLOT_Y - 1, x + THUMB_W, SLOT_Y + THUMB_H], outline=DIM)
            label = f"SW{6 + c}"
            left, _, right, _ = draw.textbbox((0, 0), label, font=font)
            draw.text((x + (THUMB_W - (right - left)) // 2, SLOT_Y + THUMB_H + 6),
                      label, font=font, fill=TEXT)
        centred_text(draw, font, 100, "then flip SW9 up", DIM)

    sel9 = [to9(p) for p in pixels(screen)]
    write_mif(os.path.join(MIF_DIR, "select_160_9.mif"), 9, sel9)

    # same picture at 320x240 for the VGA adapter's start-up memory
    big = [sel9[(y // 2) * SEL_W + (x // 2)] for y in range(240) for x in range(320)]
    write_mif(os.path.join(MIF_DIR, "background_320_9.mif"), 9, big)

    # preview (what the board shows, with SW6 highlighted)
    prev = Image.new("RGB", (SEL_W, SEL_H))
    prev.putdata([from9(c) for c in sel9])
    d = ImageDraw.Draw(prev)
    x = SLOT_X[0]
    d.rectangle([x - 3, SLOT_Y - 3, x + 42, SLOT_Y + 32], outline=(255, 255, 0), width=2)
    prev = prev.resize((SEL_W * 4, SEL_H * 4), Image.Resampling.NEAREST)
    prev.save(os.path.join(PNG_DIR, "select_preview.png"))
    print("  wrote PNG/select_preview.png")


def main():
    if not os.path.isdir(PNG_DIR):
        sys.exit("ERROR: run this from the project folder (the one with the PNG folder)")
    os.makedirs(MIF_DIR, exist_ok=True)
    print("pets:")
    thumbs = build_pets()
    print("selection screen:")
    build_select(thumbs)
    print("done - recompile in Quartus to load the new pictures")


if __name__ == "__main__":
    main()
