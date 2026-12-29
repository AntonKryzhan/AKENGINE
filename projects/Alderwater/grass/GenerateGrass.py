"""Generate the meadow's plants and the grass tile via AK's unmodified TreeGen Studio.

python -m pip install playwright
python -m playwright install chromium
python GenerateGrass.py path/to/Vegetation/TreeGen.html --output Regenerated
"""
import argparse
import base64
import json
from pathlib import Path
import struct

from playwright.sync_api import sync_playwright

# Output label, built-in species ID, seed, height (m), leaf tint, tip tint, density.
PLANTS = [
    ('Fescue', 253, 49790, .40, '#707e40', '#b5bb72', 1.18),
    ('Timothy', 248, 81430, .58, '#6f823b', '#dbb976', 1.05),
    ('Daisy', 121, 7133, .54, '#729044', '#fffdf7', .56),
    ('Poppy', 122, 5443, .59, '#5b742e', '#f42a12', .54),
    ('Reed', 142, 6984, 1.52, '#82944a', '#b48a5c', 1.34),
    ('Hairgrass', 243, 87514, .52, '#7c873f', '#bfab6e', 1.16),
    ('Hay', 114, 63970, .71, '#a69b58', '#e1c98a', 1.30),
    ('Meadow', 143, 71636, .46, '#506c32', '#98a968', 1.5),
    ('Rye', 297, 71160, .80, '#8e9250', '#deb375', .67),
    ('Straw', 233, 7735, .74, '#b3a559', '#e7d48e', .94),
]

TURF = dict(preset='meadow', soil='loam', quality='high', seed=420, size=2,
            density=290, height=.39, width=.008, bend=.38, patchiness=.32,
            dryness=.22, variation=.50, wind=.37, green='#546633', tips='#a5ac61')


def export_plant(page, dest, name):
    size = page.evaluate('''async () => {
        window.plantBytes = await window.akPack();
        return window.plantBytes.length;
    }''')
    data = bytearray()
    for start in range(0, size, 524288):
        fragment = page.evaluate('''start => {
            const chunk = window.plantBytes.subarray(start, start + 524288);
            let result = '';
            for (let j = 0; j < chunk.length; j += 8192)
                result += String.fromCharCode(...chunk.subarray(j, j + 8192));
            return btoa(result);
        }''', start)
        data += base64.b64decode(fragment)
    if len(data) != size or data[:4] != b'TGE1':
        raise ValueError(f'Invalid TreeGen export for {name}')
    header_size = struct.unpack_from('<I', data, 4)[0]
    header = json.loads(data[8:8 + header_size])
    print(name, header['recipe']['species'], len(data), 'bytes', flush=True)
    (dest / f'{name}.treegen').write_bytes(data)
    (dest / f'{name}.json').write_text(json.dumps(header['akProject'], indent=2), encoding='utf-8')


def generate(page, out):
    def call(tool, **params):
        return page.evaluate('([method, args]) => window.treeGenStudio.call(method, args)',
                             ['treegen_' + tool, params])

    plants = out / 'plants'
    plants.mkdir(parents=True, exist_ok=True)
    for name, species, seed, height, leaf, tips, density in PLANTS:
        call('select', id=species, seed=seed)
        call('edit', height=height, leaf=leaf, tips=tips, variation=.67,
             detail='closeup', density=density, resolution=256)
        call('lod', profile='full', count=4, collision='none', details=[100, 40, 12, 4])
        call('wind', enabled=True, strength=.34, direction=40, speed=.7, flutter=.46, flutterHz=1.1)
        export_plant(page, plants, name)

    turf = out / 'turf'
    turf.mkdir(parents=True, exist_ok=True)
    report = call('grass', **TURF)
    print('Grass tile:', report['blades'], 'blades', flush=True)
    page.wait_for_function("() => document.querySelector('.grassModel:enabled')", timeout=90000)
    with page.expect_download(timeout=120000) as download:
        page.evaluate("document.querySelector('.grassModel').click()")
    download.value.save_as(turf / 'meadow.glb')
    (turf / 'meadow.json').write_text(json.dumps(TURF, indent=2), encoding='utf-8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('studio', type=Path, help='AK TreeGen.html supplied with the editor')
    parser.add_argument('--output', type=Path, default=Path('Regenerated'))
    parser.add_argument('--chromium', type=Path, help='Optional path to Chromium executable')
    args = parser.parse_args()
    studio = args.studio.resolve(strict=True)
    if args.output.exists() and any((args.output / name).exists() for name in ('plants', 'turf')):
        parser.error('Choose an output directory without existing plants or turf subdirectories')
    options = dict(headless=True, args=['--enable-unsafe-swiftshader', '--use-angle=swiftshader',
                                        '--disable-dev-shm-usage'])
    if args.chromium:
        options['executable_path'] = str(args.chromium.resolve(strict=True))
    with sync_playwright() as pw:
        browser = pw.chromium.launch(**options)
        try:
            page = browser.new_page(viewport={'width': 960, 'height': 480})
            page.goto(studio.as_uri(), timeout=90000)
            page.wait_for_function('window.treeGenStudio && typeof window.akPack==="function"',
                                   timeout=90000)
            generate(page, args.output)
        finally:
            browser.close()


if __name__ == '__main__':
    main()
