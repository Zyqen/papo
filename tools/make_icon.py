"""Desenha o ícone do Papo (original): balão de conversa com ondas de voz sobre gradiente violeta→ciano."""
import sys
from PIL import Image, ImageDraw, ImageFilter

S = 1024
out_dir = sys.argv[1]


def gradient(size, c1, c2):
    g = Image.new('RGB', (size, size))
    px = g.load()
    for y in range(size):
        for x in range(size):
            t = (x + y) / (2 * (size - 1))
            px[x, y] = tuple(int(c1[i] + (c2[i] - c1[i]) * t) for i in range(3))
    return g


def bubble(draw, scale, off=(0, 0), fill=(255, 255, 255, 255)):
    ox, oy = off
    # balão
    draw.rounded_rectangle([ox + 210 * scale, oy + 250 * scale, ox + 814 * scale, oy + 700 * scale], radius=190 * scale, fill=fill)
    # rabicho
    draw.polygon([(ox + 300 * scale, oy + 640 * scale), (ox + 250 * scale, oy + 820 * scale), (ox + 460 * scale, oy + 690 * scale)], fill=fill)


def waves(draw, scale, color, off=(0, 0)):
    ox, oy = off
    cx, cy = 512, 475
    bars = [(-150, 70), (-75, 140), (0, 200), (75, 140), (150, 70)]
    w = 46
    for dx, h in bars:
        x = cx + dx
        draw.rounded_rectangle([ox + (x - w / 2) * scale, oy + (cy - h / 2) * scale, ox + (x + w / 2) * scale, oy + (cy + h / 2) * scale], radius=w / 2 * scale, fill=color)


def full_icon(rounded=True):
    base = gradient(S, (139, 92, 246), (6, 182, 212)).convert('RGBA')
    mask = Image.new('L', (S, S), 0 if rounded else 255)
    if rounded:
        ImageDraw.Draw(mask).rounded_rectangle([0, 0, S - 1, S - 1], radius=230, fill=255)
    icon = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    icon.paste(base, (0, 0), mask)
    # sombra suave do balão
    shadow = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    bubble(ImageDraw.Draw(shadow), 1, off=(0, 18), fill=(30, 10, 80, 90))
    shadow = shadow.filter(ImageFilter.GaussianBlur(22))
    icon = Image.alpha_composite(icon, shadow)
    d = ImageDraw.Draw(icon)
    bubble(d, 1)
    waves(d, 1, (124, 77, 240, 255))
    return icon


def foreground():
    # Android adaptive: conteúdo dentro da zona segura (66% central)
    fg = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(fg)
    sc = 0.62
    off = (S * (1 - sc) / 2, S * (1 - sc) / 2)
    bubble(d, sc, off=off)
    waves(d, sc, (124, 77, 240, 255), off=off)
    return fg


full_icon().save(f'{out_dir}/icon.png')
full_icon(rounded=False).convert('RGB').save(f'{out_dir}/icon_ios.png')  # iOS aplica a própria máscara e não aceita transparência
foreground().save(f'{out_dir}/icon_foreground.png')
print('ok')
gradient(S, (139, 92, 246), (6, 182, 212)).save(f'{out_dir}/icon_background.png')
