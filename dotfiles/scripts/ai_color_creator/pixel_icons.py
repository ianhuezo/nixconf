#!/usr/bin/env python3
import json
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from PIL import Image, ImageOps

HERE = Path(__file__).resolve().parent
SIZE = 16
VERSIONS = 3
EXAMPLES = {
    'gem': '''......####......
....##hhhh##....
..##hhllllll##..
.#hhlllmmmmmmm#.
#hllllmmmmmmmms#
################
.#ll#mmmmmm#ss#.
..#ll#mmmm#ss#..
...#l#mmmm#s#...
....#l#mm#s#....
.....##mm##.....
......#mm#......
.......##.......
................
................
................'''.splitlines(),
    'mug': '''................
....#...#.......
...#...#........
....#...#.......
................
.###########....
.#hhhhhhhhh###..
.#hllllllls#mm#.
.#hlmmmmmms#..#.
.#hlmmmmmms#..#.
.#hlmmmmmms#mm#.
.#lmmmmmmsm###..
..#sssssss#.....
...#######......
................
................'''.splitlines(),
}


def answer(backend, image, prompt, reply, *options, **env):
    return subprocess.check_output([HERE / 'ask_image.sh', backend, image,
        f'You design tiny, legible pixel art. {reply}', prompt, *options], text=True, env=os.environ | env)


def ask(backend, image, prompt, *options):
    for retry in (True, False):
        try:
            return json.loads(answer(backend, image, prompt, 'Respond only with valid JSON.', *options))
        except subprocess.CalledProcessError as error:
            if error.returncode != 5 or not retry:
                raise


def sketch(backend, image, prompt):
    text = answer(backend, image, prompt, 'Respond only with valid JSON.', RAW='1')
    blocks = [[]]
    for line in re.split(r'[\n,]', text):
        row = re.search(r'(?<![.#smlh\w])[.#smlh]{14,18}(?![.#smlh\w])', line)
        if row:
            blocks[-1].append(row[0][:SIZE].ljust(SIZE, '.'))
        elif blocks[-1] and line.strip() != '"':
            blocks.append([])
    print(text, file=sys.stderr)
    best = next((b for b in reversed(blocks) if len(b) == SIZE), max(blocks, key=len))
    return best + ['.' * SIZE] if len(best) == SIZE - 1 else best


def render(rows, colors, palette):
    rgba = {k: bytes.fromhex(palette[v].lstrip('#')) + b'\xff' for k, v in colors.items()}
    width = max(map(len, rows))
    data = b''.join(rgba.get(c, bytes(4)) for row in rows for c in row.ljust(width, '.'))
    return Image.frombytes('RGBA', (width, len(rows)), data)


def draw(backend, image, subject):
    prompt = f'''Draw only this subject: {subject}. Two unrelated style examples: {json.dumps(EXAMPLES)}.
Return {{"rows":[...]}} with exactly 16 strings of 16 ASCII characters. Use . transparent, # outline, s shadow, m main fill, l light, h highlight. Fill at least two thirds of the inside with m; use l, h and s only as thin accents along the edges. No other characters or spaces. Draw one bold, solid, recognizable silhouette that fills most of the canvas, flat with no perspective. Leave out thin parts that stick out unless they are the object itself. If the real object has a notch, gap or hole, such as the bite of a crescent, leave it transparent; never add one it does not have. No background. Plan the shape briefly, draw it once and answer straight away. Do not count characters or recheck rows; small width errors are corrected automatically.'''
    for attempt in range(3):
        rows = sketch(backend, image, prompt)
        if len(rows) == SIZE and any(set(r) & set('mlh') for r in rows):
            return rows
        print(f'{subject}: attempt {attempt + 1} had {len(rows)} usable rows', file=sys.stderr)


def one_shot(backend, wallpaper, palette):
    colors = json.dumps({k: v for k, v in palette.items() if k < 'base10'})
    spec = (HERE / 'animation.txt').read_text()
    return ask(backend, wallpaper, f'''Draw 2 pixel-art workspace icons of something from this wallpaper (an object, symbol or chibi face), each exactly 15 strings of 15 characters. Each is {{"name": "...", "colors": {{"a": "base09", ...}}, "on": [...], "off": [...]}}: '.' is transparent and every other character maps to one of these theme palette keys: {colors}. 'on' is the active workspace (bright, lit), 'off' an idle one (dim, unlit) with the same silhouette. Give each icon {spec} Fill most of the canvas; bold, readable shapes with a 1-pixel darker outline and 4-6 colours including a highlight and a shadow tone. Return ONLY a JSON array of the 2 icons.''', '--model', 'opus', '--effort', 'medium')


def generate(backend, wallpaper, palette, work):
    with Image.open(wallpaper) as source:
        wall = ImageOps.exif_transpose(source).convert('RGB')
        wall.thumbnail((960, 640))
    image = work / 'wall.png'
    wall.save(image)
    accents = {k: palette[k] for k in ('base05', 'base08', 'base09', 'base0A', 'base0B', 'base0C', 'base0D', 'base0E', 'base0F')}
    picks = ask(backend, image, 'Choose two visually distinct, simple objects or symbols visible in this wallpaper for 16px icons. Prefer distinctive silhouettes, no people, faces, scenery or text. Each must be one single object, never a combination or one thing inside another. Name each with its plain everyday name in one to three words, such as "crescent moon", without colours or position, and give the flat view that makes it most recognizable. For each, pick the palette key closest to its natural or wallpaper colour from ' + json.dumps(accents) + '. Return {"subjects":[{"name":"...","view":"side view","color":"base08"},{"name":"...","view":"front view","color":"base0D"}]}.')['subjects']
    subjects = [pick['name'] for pick in picks]
    spec = (HERE / 'animation.txt').read_text()
    motions = ask(backend, image, f'For each subject {json.dumps(subjects)} in order, provide {spec} Return a JSON array of two objects each containing an animation key.')
    jobs = [(pick, motion['animation']) for pick, motion in zip(picks, motions, strict=True) for _ in range(VERSIONS)]
    with ThreadPoolExecutor(4) as pool:
        grids = list(pool.map(lambda job: draw(backend, image, f"{job[0]['name']}, {job[0].get('view', 'front view')}"), jobs))
    icons = []
    for (pick, animation), rows in zip(jobs, grids):
        if rows:
            main = pick['color'] if pick.get('color') in accents else 'base0D'
            colors = dict(zip('#smlh', ['base03', 'base04', main, 'base06', 'base07']))
            icons.append({'name': pick['name'], 'colors': colors, 'on': rows, 'animation': animation})
    if not icons:
        raise ValueError('No usable drawings')
    return icons


def main():
    backend, wallpaper, raw_variants, cached = sys.argv[1:]
    variants = json.loads(raw_variants)
    root = Path('/tmp/theme-wizard/pixel')
    root.mkdir(parents=True, exist_ok=True)
    if cached:
        icons = json.loads(cached)
    elif backend == 'claude':
        icons = one_shot(backend, wallpaper.removeprefix('file://'), variants[0]['palette'])
    else:
        with tempfile.TemporaryDirectory() as tmp:
            icons = generate(backend, wallpaper.removeprefix('file://'), variants[0]['palette'], Path(tmp))
    out = Path(tempfile.mkdtemp(dir=root))
    for i, icon in enumerate(icons):
        icon['files'] = []
        for v, variant in enumerate(variants):
            palette = variant['palette']
            active = render(icon['on'], icon['colors'], palette)
            if 'off' in icon:
                idle = render(icon['off'], icon['colors'], palette)
            else:
                idle = Image.blend(active, Image.new('RGBA', active.size, palette['base00']), 0.55)
                idle.putalpha(active.getchannel('A'))
            files = {}
            for state, image in [('on', active), ('off', idle)]:
                path = out / f'{i}-{v}-{state}.png'
                image.save(path)
                files[state] = str(path)
            icon['files'].append(files)
    print(json.dumps(icons))


if __name__ == '__main__':
    main()
