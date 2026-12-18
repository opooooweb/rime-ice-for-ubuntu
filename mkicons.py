import sys
from PIL import Image, ImageDraw, ImageFont
FONT = '/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc'
S = 384  # supersample canvas
W = (242, 242, 242, 255)

def font(px): return ImageFont.truetype(FONT, px, index=2)  # index 2 = SC

def glyph(d, ch, px, fill, box=(0, 0, S, S)):
    f = font(px)
    l, t, r, b = d.textbbox((0, 0), ch, font=f)
    x0, y0, x1, y1 = box
    d.text(((x0 + x1 - (r - l)) / 2 - l, (y0 + y1 - (b - t)) / 2 - t), ch, font=f, fill=fill)

def style_a(ch):            # 纯文字
    im = Image.new('RGBA', (S, S)); d = ImageDraw.Draw(im)
    glyph(d, ch, int(S * 0.92), W); return im

def style_b(ch):            # 圆角描边框
    im = Image.new('RGBA', (S, S)); d = ImageDraw.Draw(im)
    m, lw = int(S * 0.04), int(S * 0.075)
    d.rounded_rectangle((m, m, S - m, S - m), radius=int(S * 0.2), outline=W, width=lw)
    glyph(d, ch, int(S * 0.62), W); return im

def style_c(ch):            # 实心圆角块，字镂空
    im = Image.new('RGBA', (S, S)); d = ImageDraw.Draw(im)
    m = int(S * 0.04)
    d.rounded_rectangle((m, m, S - m, S - m), radius=int(S * 0.2), fill=W)
    mask = Image.new('L', (S, S), 0); glyph(ImageDraw.Draw(mask), ch, int(S * 0.66), 255)
    im.putalpha(Image.eval(Image.composite(Image.new('L', (S, S), 0), im.getchannel('A'), mask), lambda v: v))
    return im

STYLES = {'a': style_a, 'b': style_b, 'c': style_c}
# state -> glyph
STATES = {'fcitx-rime': '中', 'fcitx-rime-im': '中', 'fcitx-rime-latin': '英', 'fcitx-rime-trad': '繁', 'fcitx-rime-disable': '…'}

if __name__ == '__main__':
    mode, out = sys.argv[1], sys.argv[2]
    if mode == 'preview':
        bar = (29, 29, 29, 255)
        rows = []
        for k in 'abc':
            for size in (24, 96):
                row = Image.new('RGBA', (3 * (size + 24) + 24, size + 24), bar)
                for i, ch in enumerate(['中', '英', '…']):
                    ic = STYLES[k](ch).resize((size, size), Image.LANCZOS)
                    row.paste(ic, (24 + i * (size + 24), 12), ic)
                rows.append(row)
        H = sum(r.height for r in rows) + 10 * len(rows)
        canvas = Image.new('RGBA', (max(r.width for r in rows) + 60, H), (60, 60, 60, 255))
        y = 0; d = ImageDraw.Draw(canvas)
        for idx, r in enumerate(rows):
            if idx % 2 == 0: d.text((4, y + 4), 'ABC'[idx // 2], fill=(255, 200, 0, 255), font=font(20))
            canvas.paste(r, (40, y)); y += r.height + 10
        canvas.save(out)
    else:  # install style into an icon dir
        import os
        for size in (16, 22, 24, 32, 48, 64, 128):
            dd = os.path.join(out, f'{size}x{size}', 'apps'); os.makedirs(dd, exist_ok=True)
            for name, ch in STATES.items():
                ic = STYLES[mode](ch).resize((size, size), Image.LANCZOS)
                for n in (name, 'org.fcitx.Fcitx5.' + name):
                    ic.save(os.path.join(dd, n + '.png'))
        print('ok')

def install_svg(style, out):
    import os, io, base64
    dd = os.path.join(out, 'scalable', 'apps'); os.makedirs(dd, exist_ok=True)
    for name, ch in STATES.items():
        buf = io.BytesIO(); STYLES[style](ch).resize((256, 256), Image.LANCZOS).save(buf, 'PNG')
        b64 = base64.b64encode(buf.getvalue()).decode()
        svg = ('<svg xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink" '
               'width="256" height="256" viewBox="0 0 256 256">'
               f'<image width="256" height="256" xlink:href="data:image/png;base64,{b64}"/></svg>')
        for n in (name, 'org.fcitx.Fcitx5.' + name):
            open(os.path.join(dd, n + '.svg'), 'w').write(svg)
    print('svg ok')
if __name__ == '__main__' and len(sys.argv) > 3 and sys.argv[3] == 'svg':
    install_svg(sys.argv[1], sys.argv[2])
