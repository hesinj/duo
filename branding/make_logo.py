"""Duo logo, one 100-unit geometry for every format (Android vector, SVG, iOS PNG).
Back phone: outline. Front phone: violet->pink gradient, overlapping it: two phones working as one."""
import sys, os
from PIL import Image, ImageDraw

BG_TOP, BG_BOT = (0x23, 0x1A, 0x4F), (0x0C, 0x0A, 0x1C)
G_A, G_B = (0x8B, 0x6C, 0xFF), (0xFF, 0x6F, 0xA8)
OUTLINE = (0xC9, 0xBC, 0xFF)
BACK = (26, 18, 56, 70); FRONT = (44, 30, 74, 82); R = 9; STROKE = 6
SLIT = (54, 36, 64, 38.6)

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

def png(path, size=1024, bg=True, ss=4):
    S = size * ss; k = S / 100
    img = Image.new("RGBA", (S, S), (0, 0, 0, 0))
    if bg:
        grad = Image.new("RGBA", (1, S))
        for y in range(S): grad.putpixel((0, y), lerp(BG_TOP, BG_BOT, y / S) + (255,))
        img.paste(grad.resize((S, S)), (0, 0))
    d = ImageDraw.Draw(img)
    box = lambda r: tuple(v * k for v in r)
    d.rounded_rectangle(box(BACK), radius=R * k, outline=OUTLINE + (255,), width=int(STROKE * k))
    # front phone gradient (diagonal) through a mask
    x0, y0, x1, y1 = box(FRONT)
    small = Image.new("RGBA", (64, 64))
    for yy in range(64):
        for xx in range(64):
            small.putpixel((xx, yy), lerp(G_A, G_B, (xx + yy) / 126) + (255,))
    g = Image.new("RGBA", (S, S))
    g.paste(small.resize((int(x1 - x0), int(y1 - y0)), Image.BICUBIC), (int(x0), int(y0)))
    m = Image.new("L", (S, S), 0)
    ImageDraw.Draw(m).rounded_rectangle(box(FRONT), radius=R * k, fill=255)
    img.paste(g, (0, 0), m)
    d.rounded_rectangle(box(SLIT), radius=1.3 * k, fill=(255, 255, 255, 235))
    img.resize((size, size), Image.LANCZOS).save(path)

def rr(x0, y0, x1, y1, r):
    return (f"M{x0+r},{y0} H{x1-r} A{r},{r} 0 0 1 {x1},{y0+r} V{y1-r} A{r},{r} 0 0 1 {x1-r},{y1} "
            f"H{x0+r} A{r},{r} 0 0 1 {x0},{y1-r} V{y0+r} A{r},{r} 0 0 1 {x0+r},{y0} Z")

def hexc(c, a="FF"): return "#" + a + "".join(f"{v:02X}" for v in c)

def svg(path):
    h = lambda c: "#" + "".join(f"{v:02X}" for v in c)
    open(path, "w").write(f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100">
  <defs>
    <linearGradient id="bg" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{h(BG_TOP)}"/><stop offset="1" stop-color="{h(BG_BOT)}"/></linearGradient>
    <linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="{h(G_A)}"/><stop offset="1" stop-color="{h(G_B)}"/></linearGradient>
  </defs>
  <rect width="100" height="100" rx="22" fill="url(#bg)"/>
  <rect x="{BACK[0]}" y="{BACK[1]}" width="{BACK[2]-BACK[0]}" height="{BACK[3]-BACK[1]}" rx="{R}" fill="none" stroke="{h(OUTLINE)}" stroke-width="{STROKE}"/>
  <rect x="{FRONT[0]}" y="{FRONT[1]}" width="{FRONT[2]-FRONT[0]}" height="{FRONT[3]-FRONT[1]}" rx="{R}" fill="url(#g)"/>
  <rect x="{SLIT[0]}" y="{SLIT[1]}" width="{SLIT[2]-SLIT[0]}" height="{SLIT[3]-SLIT[1]:.1f}" rx="1.3" fill="#FFF" fill-opacity=".92"/>
</svg>
''')

def vectors(res):
    # stroke drawn as a path with strokeWidth; Android vectors support it
    back, front, slit = rr(*BACK, R), rr(*FRONT, R), rr(*SLIT, 1.3)
    grad = (f'<aapt:attr name="android:fillColor"><gradient android:type="linear" android:startX="{FRONT[0]}" '
            f'android:startY="{FRONT[1]}" android:endX="{FRONT[2]}" android:endY="{FRONT[3]}" '
            f'android:startColor="{hexc(G_A)}" android:endColor="{hexc(G_B)}" /></aapt:attr>')
    head = ('<vector xmlns:android="http://schemas.android.com/apk/res/android" xmlns:aapt="http://schemas.android.com/aapt"\n'
            '    android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">\n')
    fg = (f'<!-- Duo icon (branding/make_logo.py): two overlapping phones, scaled into the adaptive-icon safe zone. -->\n{head}'
          f'    <group android:translateX="21" android:translateY="21" android:scaleX="0.66" android:scaleY="0.66">\n'
          f'        <path android:pathData="{back}" android:strokeColor="{hexc(OUTLINE)}" android:strokeWidth="{STROKE}" />\n'
          f'        <path android:pathData="{front}">{grad}</path>\n'
          f'        <path android:pathData="{slit}" android:fillColor="#EBFFFFFF" />\n    </group>\n</vector>\n')
    bg = (f'{head}    <path android:pathData="M0,0 H108 V108 H0 Z">\n        <aapt:attr name="android:fillColor">\n'
          f'            <gradient android:type="linear" android:startX="54" android:startY="0" android:endX="54" android:endY="108"\n'
          f'                android:startColor="{hexc(BG_TOP)}" android:endColor="{hexc(BG_BOT)}" />\n        </aapt:attr>\n    </path>\n</vector>\n')
    # monochrome / notification: white, front phone solid, slit cut out by even-odd fill
    mono = ('<!-- Duo glyph: notifications and themed icons (white, the system tints it). -->\n'
            '<vector xmlns:android="http://schemas.android.com/apk/res/android"\n'
            '    android:width="24dp" android:height="24dp" android:viewportWidth="100" android:viewportHeight="100">\n'
            f'    <path android:pathData="{back}" android:strokeColor="#FFFFFFFF" android:strokeWidth="{STROKE+1}" />\n'
            f'    <path android:pathData="{rr(FRONT[0]-4, FRONT[1]-4, FRONT[2]+4, FRONT[3]+4, R+4)}" android:fillColor="#00000000" />\n'
            f'    <path android:fillType="evenOdd" android:fillColor="#FFFFFFFF" android:pathData="{front} {slit}" />\n</vector>\n')
    monofg = mono.replace('android:width="24dp" android:height="24dp" android:viewportWidth="100" android:viewportHeight="100">',
        'android:width="108dp" android:height="108dp" android:viewportWidth="108" android:viewportHeight="108">\n'
        '  <group android:translateX="21" android:translateY="21" android:scaleX="0.66" android:scaleY="0.66">').replace('</vector>', '  </group>\n</vector>')
    return fg, bg, mono, monofg

if __name__ == "__main__":
    out = sys.argv[1]
    png(os.path.join(out, "duo-logo-1024.png"))
    png(os.path.join(out, "duo-glyph-512.png"), 512, bg=False)
    svg(os.path.join(out, "duo-logo.svg"))
    for name, text in zip(["ic_launcher_fg.xml", "ic_launcher_bg.xml", "ic_duo.xml", "ic_launcher_mono.xml"], vectors(None)):
        open(os.path.join(out, name), "w").write(text)
    print("ok")
