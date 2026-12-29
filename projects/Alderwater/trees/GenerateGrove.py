"""Re-export the five tree assets from the original TreeGen Studio build with Playwright."""
import argparse
from pathlib import Path
import json
import struct

from playwright.sync_api import sync_playwright


SPECS = {
    "Oak": {
        "species": "English Oak",
        "setup": {
            "seed": 834,
            "height": 10,
            "radius": 0.37,
            "branches": 39,
            "forks": 10,
            "start": 0.215,
            "spread": 0.55,
            "lift": 0.56,
            "density": 1.8,
            "leafSize": 0.158,
            "leaf": "#466725",
            "tips": "#a7b959",
            "resolution": 512,
            "barkResolution": 512,
            "curveRes": 0.79,
            "ringRes": 0.79,
            "branchCards": "crossed",
            "cardLeaves": 41,
            "cardFan": 0.75,
            "cardVariation": 0.22,
            "cardAlignment": 0.32,
            "cardSplits": 2,
            "cardThickness": 1.0,
            "variation": 0.44,
            "irregularity": 0.38,
            "leafFold": 0.14,
            "leafCurl": 0.09,
            "leafTwist": 0.09,
            "trunkNoise": 0.15,
            "twigSmooth": 0.42,
            "lichen": 0.26,
            "grooveDepth": 1.22,
            "cardRelief": 0.95,
            "cardDistribution": 0.11,
            "bend": 0.49,
            "lean": 0.03,
            "flare": 0.78,
            "droop": 0.13
        },
        "lod": {
            "profile": "game",
            "count": 4,
            "details": [
                100,
                39,
                17,
                8
            ],
            "collision": "trunk"
        }
    },
    "BurOak": {
        "species": "Bur Oak",
        "setup": {
            "seed": 9318,
            "height": 9,
            "radius": 0.43,
            "branches": 41,
            "forks": 10,
            "start": 0.197,
            "spread": 0.603,
            "lift": 0.54,
            "density": 1.8,
            "leafSize": 0.142,
            "leaf": "#4f7027",
            "tips": "#adbb4f",
            "resolution": 512,
            "barkResolution": 512,
            "curveRes": 0.79,
            "ringRes": 0.79,
            "branchCards": "crossed",
            "cardLeaves": 37,
            "cardFan": 0.74,
            "cardVariation": 0.17,
            "cardAlignment": 0.15,
            "cardSplits": 2,
            "cardThickness": 1,
            "variation": 0.44,
            "bend": 0.54,
            "irregularity": 0.41,
            "droop": 0.11,
            "leafFold": 0.14,
            "leafCurl": 0.09,
            "leafTwist": 0.09,
            "trunkNoise": 0.15,
            "twigSmooth": 0.42,
            "lichen": 0.26,
            "grooveDepth": 1.22,
            "cardRelief": 0.95,
            "cardDistribution": 0.29,
            "flare": 0.84,
            "cardDroop": 0.06
        },
        "lod": {
            "profile": "game",
            "count": 4,
            "details": [
                100,
                39,
                17,
                8
            ],
            "collision": "trunk"
        }
    },
    "Beech": {
        "species": "European Beech",
        "setup": {
            "seed": 782,
            "height": 11,
            "radius": 0.33,
            "branches": 42,
            "forks": 10,
            "start": 0.153,
            "spread": 0.557,
            "lift": 0.68,
            "density": 1.8,
            "leafSize": 0.148,
            "leaf": "#436429",
            "tips": "#8faa45",
            "resolution": 512,
            "barkResolution": 512,
            "curveRes": 0.79,
            "ringRes": 0.79,
            "branchCards": "crossed",
            "cardLeaves": 37,
            "cardFan": 0.71,
            "cardVariation": 0.21,
            "cardAlignment": 0.2,
            "cardSplits": 3,
            "cardThickness": 1.07,
            "variation": 0.44,
            "bend": 0.52,
            "irregularity": 0.38,
            "leafFold": 0.14,
            "leafCurl": 0.09,
            "leafTwist": 0.09,
            "trunkNoise": 0.15,
            "twigSmooth": 0.42,
            "lichen": 0.26,
            "grooveDepth": 1.22,
            "cardRelief": 0.95,
            "cardDistribution": 0.2,
            "cardDroop": 0.14
        },
        "lod": {
            "profile": "game",
            "count": 4,
            "details": [
                100,
                42,
                17,
                8
            ],
            "collision": "trunk"
        }
    },
    "Maple": {
        "species": "Field Maple",
        "setup": {
            "seed": 6605,
            "height": 8,
            "radius": 0.27,
            "branches": 42,
            "forks": 10,
            "start": 0.154,
            "spread": 0.561,
            "lift": 0.6,
            "density": 1.8,
            "leafSize": 0.121,
            "leaf": "#4f7032",
            "tips": "#aab958",
            "resolution": 512,
            "barkResolution": 512,
            "curveRes": 0.79,
            "ringRes": 0.79,
            "branchCards": "crossed",
            "cardLeaves": 33,
            "cardFan": 0.74,
            "cardVariation": 0.23,
            "cardAlignment": 0.22,
            "cardSplits": 2,
            "cardThickness": 1.16,
            "variation": 0.44,
            "irregularity": 0.53,
            "twist": 0.83,
            "leafFold": 0.14,
            "leafCurl": 0.09,
            "leafTwist": 0.09,
            "trunkNoise": 0.15,
            "twigSmooth": 0.42,
            "lichen": 0.26,
            "grooveDepth": 1.22,
            "cardRelief": 0.95,
            "cardDistribution": 0.21,
            "bend": 0.61,
            "droop": 0.12
        },
        "lod": {
            "profile": "game",
            "count": 4,
            "details": [
                100,
                42,
                17,
                8
            ],
            "collision": "trunk"
        }
    },
    "Birch": {
        "species": "Silver Birch",
        "setup": {
            "seed": 2087,
            "height": 12,
            "radius": 0.213,
            "branches": 42,
            "forks": 10,
            "start": 0.227,
            "spread": 0.435,
            "lift": 0.675,
            "density": 1.72,
            "leafSize": 0.136,
            "leaf": "#5c7935",
            "tips": "#b4c963",
            "resolution": 512,
            "barkResolution": 512,
            "curveRes": 0.79,
            "ringRes": 0.79,
            "branchCards": "crossed",
            "cardLeaves": 34,
            "cardFan": 0.71,
            "cardVariation": 0.17,
            "cardAlignment": 0.44,
            "cardSplits": 2,
            "cardThickness": 0.92,
            "variation": 0.44,
            "bend": 0.45,
            "irregularity": 0.4,
            "lean": 0.12,
            "droop": 0.37,
            "leafFold": 0.14,
            "leafCurl": 0.09,
            "leafTwist": 0.09,
            "trunkNoise": 0.15,
            "twigSmooth": 0.42,
            "lichen": 0.26,
            "grooveDepth": 1.22,
            "cardRelief": 0.95,
            "cardDistribution": 0.225,
            "cardDroop": 0.32
        },
        "lod": {
            "profile": "game",
            "count": 4,
            "details": [
                100,
                42,
                17,
                8
            ],
            "collision": "trunk"
        }
    }
}


# TreeGen 2.28 caches the first decimation plans for each branch topology.
# Preserve the export order used to produce the medium and far forest meshes.
PROFILE_START = {
    "Oak": {
        "branches": 38,
        "leafSize": 0.152,
        "cardLeaves": 40,
        "cardSplits": 2,
        "cardThickness": 1.0,
        "cardFan": 0.738,
        "cardDistribution": 0.14,
        "cardAlignment": 0.24,
        "spread": 0.618,
        "bend": 0.66,
        "lift": 0.62,
        "irregularity": 0.47,
        "lean": 0.03,
        "flare": 0.78,
        "start": 0.196,
        "seed": 1563,
        "droop": 0.17,
        "cardVariation": 0.19,
        "leaf": "#466725",
        "tips": "#a7b959"
    },
    "BurOak": {
        "seed": 906,
        "branches": 39,
        "leafSize": 0.138,
        "cardLeaves": 37,
        "cardSplits": 2,
        "cardThickness": 1,
        "cardFan": 0.72,
        "cardDistribution": 0.29,
        "cardAlignment": 0.15,
        "spread": 0.654,
        "bend": 0.72,
        "lift": 0.57,
        "irregularity": 0.5,
        "droop": 0.11,
        "flare": 0.84,
        "start": 0.186,
        "cardVariation": 0.18,
        "cardDroop": 0.09,
        "leaf": "#4f7027",
        "tips": "#adbb4f"
    }
}


def call(page, command, **kw):
    return page.evaluate('([method,x])=>treeGenStudio.call(method,x)', ['treegen_'+command, kw])


def export(page, name, spec, dest):
    species = spec['species']
    choices = call(page, 'search', search=species, limit=10)
    asset = next(item for item in choices['assets'] if item['name'] == species)
    call(page, 'select', id=asset['id'], seed=spec['setup']['seed'])
    call(page, 'edit', **spec['setup'])
    call(page, 'lod', **spec['lod'])
    if dest is None:
        page.evaluate('async () => (await window.akPack()).length')
        return
    with page.expect_download(timeout=90000) as d:
        page.evaluate("""async () => {
            const bytes = await window.akPack();
            const link = document.createElement('a');
            link.href = URL.createObjectURL(new Blob([bytes]));
            link.download = 'tree.treegen';
            link.click();
        }""")
    model = dest / (name+'.treegen')
    d.value.save_as(model)
    with model.open('rb') as f:
        magic, count = struct.unpack('<4sI', f.read(8))
        if magic != b'TGE1':
            raise ValueError('Unexpected TreeGen export format')
        header = json.loads(f.read(count))
    settings = header['akProject']
    if settings['species'] != species or len(header['levels']) != 4 or len(header['capsules']) != 6:
        raise ValueError('Unexpected tree, LOD or collision recipe: '+name)
    recipe = dest / (name+'.treegen.json')
    recipe.write_text(json.dumps(settings, indent=2)+'\n', encoding='utf-8')
    print(model.name, model.stat().st_size, 'bytes', flush=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('studio', type=Path, help='TreeGen.html from Vegetation/')
    parser.add_argument('--output', type=Path, default=Path('RegeneratedGrove'))
    parser.add_argument('--chromium', type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=False)
    options = dict(headless=True, args=['--enable-unsafe-swiftshader','--use-angle=swiftshader', '--disable-dev-shm-usage'])
    if args.chromium:
        options['executable_path'] = str(args.chromium.resolve(strict=True))
    with sync_playwright() as pw:
        browser = pw.chromium.launch(**options)
        try:
            page = browser.new_page(viewport=dict(width=530, height=328))
            page.goto(args.studio.resolve(strict=True).as_uri(), timeout=90000)
            page.wait_for_function("() => typeof window.akPack === 'function' && window.treeGenStudio", timeout=90000)
            for name, spec in SPECS.items():
                if name == "Beech":
                    # Start a fresh export context for the second LOD profile.
                    page.reload(timeout=90000)
                    page.wait_for_function("() => typeof window.akPack === 'function' && window.treeGenStudio", timeout=90000)
                    for key, settings in PROFILE_START.items():
                        first = {**SPECS[key], 'setup':{**SPECS[key]['setup'], **settings}, 'lod':spec['lod']}
                        export(page, key, first, None)
                export(page, name, spec, args.output)
        finally:
            browser.close()


if __name__ == '__main__':
    main()
