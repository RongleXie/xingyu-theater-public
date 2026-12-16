"""Create three original 24 s sample videos with music, using Pillow, NumPy and FFmpeg.
Set XINGYU_FONT to a CJK typeface if Microsoft YaHei is unavailable.
"""
from functools import lru_cache
from math import pi, sin, cos
from pathlib import Path
import os
import random
import subprocess
import tempfile
import wave

import numpy as np
from PIL import Image, ImageColor, ImageDraw, ImageFont

OUT = Path(__file__).resolve().parents[1] / 'assets' / 'media'
W, H, FPS, SECONDS = 960, 540, 24, 24
FONT = os.environ.get('XINGYU_FONT', 'C:/Windows/Fonts/msyh.ttc')
SCENES = [
    ('dawn', '潮 生', 'THE FIRST LIGHT', '#155376', '#ffcf8e', '#1d495e', [62, 69, 74, 76, 71, 69, 66, 62]),
    ('dusk', '归 途', 'THE LAST TRAIN', '#443861', '#fc9365', '#321e43', [60, 64, 67, 71, 72, 67, 62, 64]),
    ('stars', '星 落', 'THE QUIET SKY', '#101333', '#497e9b', '#120f2c', [57, 64, 69, 71, 76, 72, 69, 64]),
]


def score(path, notes):
    rate = 44100
    music = np.zeros(rate * SECONDS)
    for i in range(32):
        start = int(i * .75 * rate)
        length = min(rate * 3, music.size - start)
        t = np.arange(length) / rate
        midi = notes[i % 8] + [0, -5, 2, 0][i // 8]
        a = 880 * pi * 2 ** ((midi - 69) / 12) * t
        sound = np.sin(a) + .24 * np.sin(2 * a) + .08 * np.sin(3 * a)
        music[start:start + length] += sound * np.minimum(1, t * 40) * np.exp(-2.1 * t)
        if i % 4 == 0:
            music[start:start + length] += .85 * np.sin(.5 * a) * np.sin(pi * t / 3) ** 2
    lag = int(.36 * rate)
    music[lag:] += .23 * music[:-lag].copy()
    music[-rate * 2:] *= np.linspace(1, 0, rate * 2)
    with wave.open(str(path), 'wb') as audio:
        audio.setparams((1, 2, rate, 0, 'NONE', 'uncompressed'))
        audio.writeframes((music * (13000 / np.abs(music).max())).astype('<i2').tobytes())


def ridge(draw, base, phase, color, height=1):
    line = [(x, base + height * (36 * sin(x / 127 + phase) + 22 * cos(x / 79 - phase)
                                  + 7 * sin(x / 23 + phase) + 2 * cos(x / 6)))
            for x in range(-4, W + 6, 4)]
    draw.polygon([(0, H), *line, (W, H)], color)


def dawn(draw, t):
    x, y = 694, 308 - 5.3 * t
    for size, alpha in [(118, 16), (89, 22), (58, 240)]:
        draw.ellipse((x - size, y - size, x + size, y + size), (255, 244, 188, alpha))
    ridge(draw, 339, .4, '#7e9192', .6)
    ridge(draw, 360, 1.5, '#496e77', .95)
    draw.rectangle((0, 355, W, 540), '#387589')
    rng = random.Random(4)
    for j in range(185):
        y = 356 + j
        x = 694 + 14 * sin(j / 3 + 1.6 * t) + rng.uniform(-20, 20)
        width = rng.uniform(15, 110) * (.4 + j / 150)
        draw.line((x - width, y, x + width, y), (255, 220, 151, int(150 * (1 - j / 190))))
    for _ in range(110):
        x, y = rng.randint(0, W), rng.randint(355, H)
        x += 8 * sin(t + y / 14)
        draw.line((x, y, x + rng.randint(10, 85), y), (198, 249, 246, 63), 2)
    x, y = 90 + 14 * t, 431 + 2 * sin(t * 1.5)
    draw.polygon([(x - 41, y), (x + 39, y), (x + 23, y + 10), (x - 30, y + 10)], '#153340')
    draw.line((x, y, x, y - 87), '#153340', 3)
    draw.polygon([(x - 3, y - 83), (x - 32, y - 7), (x - 3, y - 7)], '#fff4d3')
    draw.polygon([(x + 4, y - 69), (x + 34, y - 7), (x + 4, y - 7)], '#fdad63')
    for i in range(6):
        bx, by = 1080 - 31 * t - 32 * i, 126 + 12 * sin(i * .9 + .4 * t)
        wing = 4 + 3 * sin(4 * t + i)
        draw.line([(bx - 8, by - wing), (bx, by), (bx + 8, by - wing)], '#203b49', 2)


def dusk(draw, t):
    draw.ellipse((633, 188, 801, 356), '#ffcf84')
    rng = random.Random(2)
    for depth, color in enumerate(('#a95159', '#613650', '#3d2749')):
        for x0 in range(-150, W + 220, 37):
            x = x0 - (depth + 1) * 2 * t
            roof = rng.randint(256, 366) + depth * 30
            draw.rectangle((x, roof, x + 42, H), color)
            draw.rectangle((x + 4, roof - 7, x + 20, roof), color)
            for row in range(roof + 7, 489, 16):
                for col in (6, 16, 26):
                    if rng.random() < .22:
                        draw.rectangle((x + col, row, x + col + 5, row + 6), (255, 182, 100, 150))
    for x in range(-40, W, 162):
        draw.polygon([(x, 430), (x + 80, 430), (x + 49, 465), (x + 49, H),
                      (x + 31, H), (x + 31, 465)], '#1f1d37')
    draw.rectangle((0, 418, W, 433), '#201c34')
    for i in range(4):
        x = 970 - 69 * t + i * 171
        draw.rounded_rectangle((x, 366, x + 166, 417), radius=10, fill='#241f3c')
        draw.rectangle((x + 1, 402, x + 165, 407), '#fe885e')
        for j in range(8):
            xx = x + 10 + 19 * j
            draw.rounded_rectangle((xx, 375, xx + 13, 394), radius=2, fill='#ffdc9b')
        draw.rectangle((x + 21, 362, x + 57, 366), '#241f3c')
    for x in (62, 370, 678, 986):
        draw.line((x, 220, x, H), '#211b35', 6)
        draw.line((x - 29, 232, x + 29, 232), '#211b35', 5)
        for h in (222, 247):
            draw.line([(x - 308 + i, h + 27 * sin(pi * i / 308)) for i in range(309)], '#211b35', 2)


def stars(draw, t):
    rng = random.Random(76)
    for i in range(204):
        x, y = rng.randrange(W), rng.randrange(352)
        r = 1 + (i % 23 == 0)
        draw.ellipse((x - r, y - r, x + r, y + r), (225, 251, 255, int(150 + 80 * sin(t + i))))
    for y0, phase, rgb in [(163, 2, (122, 255, 198)), (190, 4, (94, 219, 255))]:
        points = [(x, y0 + 32 * sin(x / 123 + phase + .3 * t) + 18 * cos(x / 73 + .4 * t))
                  for x in range(0, W + 5, 5)]
        for level in range(12):
            draw.line([(x, y - 5 * level) for x, y in points], (*rgb, 52 - level * 4), 6)
    for delay in (1, 7, 13, 19):
        a = t - delay
        if 0 < a < 1.9:
            x = 850 - 320 * a
            y = -62 + 143 * a
            for i in range(22):
                draw.line((x + i * 6, y - i * 2.68, x + (i + 1) * 6, y - (i + 1) * 2.68),
                          (211, 247, 255, 246 - i * 11), 2)
    for i, color in enumerate(('#385775', '#263759', '#151d3e', '#10162e')):
        ridge(draw, 343 + i * 47, i + 1.8 + t / 170, color, 1.1)
    for i in range(105):
        x = i * 10
        h = 51 + 42 * sin(x / 219 + 1.61) ** 4 + rng.random() * 40
        for j in range(3):
            draw.polygon([(x, H - h + j * 23), (x - 18, H - h + j * 23 + 54),
                          (x + 18, H - h + j * 23 + 54)], '#0c1026')


@lru_cache(maxsize=3)
def label(i):
    _, title, subtitle, *_ = SCENES[i]
    layer = Image.new('RGBA', (440, 156))
    ink = ImageDraw.Draw(layer)
    for text, height, size in [('星 屿 剧 场    /    0' + str(i + 1), 14, 16),
                               (title, 75, 62), ('  '.join(subtitle), 143, 14)]:
        ink.text((8, height), text, font=ImageFont.truetype(FONT, size),
                 anchor='lm', fill='#fffbed', stroke_width=1, stroke_fill=(18, 18, 34, 36))
    return layer


def render(i, target, wav):
    stops = np.array([ImageColor.getrgb(c) for c in SCENES[i][3:6]]).T
    rows = np.array([np.interp(np.arange(H), [0, 320, H], channel) for channel in stops]).T
    background = Image.fromarray(np.repeat(rows[:, None, :], W, axis=1).astype(np.uint8))
    paint = (dawn, dusk, stars)[i]
    cmd = ['ffmpeg', '-hide_banner', '-loglevel', 'error', '-y', '-f', 'rawvideo',
           '-pix_fmt', 'rgb24', '-s', f'{W}x{H}', '-r', str(FPS), '-i', '-', '-i', str(wav),
           '-c:v', 'libx264', '-preset', 'fast', '-crf', '21', '-pix_fmt', 'yuv420p',
           '-profile:v', 'main', '-g', str(FPS * 2), '-threads', '3', '-c:a', 'aac',
           '-b:a', '96k', '-movflags', '+faststart', str(target)]
    with subprocess.Popen(cmd, stdin=subprocess.PIPE) as proc:
        for f in range(FPS * SECONDS):
            im = background.copy()
            t = f / FPS
            paint(ImageDraw.Draw(im, 'RGBA'), t)
            overlay = label(i)
            alpha = min(1, t / 2, (SECONDS - t) / 2)
            im.paste(overlay, (68, 79 + int(16 * (1 - alpha))),
                     overlay.getchannel('A').point(lambda a: a * alpha))
            proc.stdin.write(im.tobytes())
    if proc.returncode:
        raise RuntimeError(f'FFmpeg exited with {proc.returncode}')


if __name__ == '__main__':
    OUT.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory() as temp:
        audio = Path(temp) / 'score.wav'
        for index, scene in enumerate(SCENES):
            score(audio, scene[-1])
            render(index, OUT / (scene[0] + '.mp4'), audio)
            print('Wrote', scene[0], flush=True)
