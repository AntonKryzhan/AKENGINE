"""Run with Python 3 and the path to ak_player on a Vulkan ray-query device."""
import argparse
from pathlib import Path
import re
import struct
import subprocess
import tempfile
import zlib


def cutout():
    # White 32 x 32 alpha card with a transparent vertical slot.
    def chunk(kind, data):
        return struct.pack(">I", len(data)) + kind + data + struct.pack(">I", zlib.crc32(kind + data))

    header = struct.pack(">IIBBBBB", 32, 32, 8, 6, 0, 0, 0)
    row = b"\0" + b"\xff" * 40 + b"\xff\xff\xff\0" * 12 + b"\xff" * 40
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", header) +
            chunk(b"IDAT", zlib.compress(row * 32)) + chunk(b"IEND", b""))


def scene(ssr, dry=False):
    entities = ['AKSCENE 36', 'name "Reflections"', f'environment {int(not dry)} 14.3 0 0.52 0.01 0 0.00022 0.0012 0 0 0 2.4',
                f'post -0.41 1 0 1.1 0.35 1 1 0 0 1.2 0 {int(ssr)} 32 0 8 0',
                'entity 1 1 "View" 0 4 -10 25 0 0 1 1 1']
    components = ['camera 1 1 64 0.045 250 1']

    def cube(i, name, transform, surface):
        entities.append(f'entity {i} 1 "{name}" {transform}')
        components.append(f'mesh {i} 1 "builtin:cube" "builtin:default"')
        components.append(f'surface {i} 1 {surface}')

    # All red emitters are above the frustum. The green one is visible to SSR.
    for i, x in enumerate((-9, -3, 3, 9, 15, -15), 2):
        cube(i, f'Red{i}', f'{x} 8 8 0 0 0 3.5 3 0.25', '0.5 0.05 0.05 0.8 0 6 0 0 1')
    for i, (name, params) in enumerate([('Metal', '0.08 1'), ('Plastic', '0.16 0'), ('Chalk', '0.95 0')]):
        cube(8 + i, name, f'{2*i - 1} -0.05 -4 0 0 0 1.93 0.2 3', f'0.24 0.24 0.24 {params} 0 0 0 1')
    cube(11, 'Translucent', '5 -0.05 -4 0 0 0 1.93 0.2 3', '0.25 0.25 0.25 0.08 0.72 0 0 0 0.75')
    cube(12, 'Green', '-7 1.6 15 0 0 0 4 2 0.2', '0.05 0.5 0.05 0.8 0 0 6 0 1')
    cube(13, 'Cutout', '-11.25 5 3.5 0 0 0 3 3 0.01', '0.02 0.02 0.02 0.9 0 0 0 0 1')
    components.append('maps 13 1 1 1 "mask.png" "" "" "" ""')
    if dry:
        # Place a mirror on the former water plane at the green reflection.
        # With no lake, SSR settings must leave the weather water bit clear.
        cube(14, 'DryMirror', '-5 -0.05 7.86 0 0 0 5 0.1 4', '0.72 0.72 0.72 0.08 1 0 0 0 1')
        # A thin foreground panel must win over the bright green plane
        # even when an SSR step skips across its projected footprint.
        cube(15, 'NearBlue', '-6.75 0.53 10.5 0 0 0 0.56 0.48 0.01', '0.02 0.02 0.35 0.8 0 0 0 6 1')
    return '\n'.join(entities + components) + '\n'


def require(ok, message):
    if not ok:
        raise RuntimeError(message)


def sample(image):
    # ak_player --render outputs top-down, uncompressed BGRA pixels.
    bmp = image.read_bytes()
    offset, _, width, height, planes, bits, compression = struct.unpack_from('<IIiiHHI', bmp, 10)
    require(bmp[:2] == b'BM' and (width, height, planes, bits, compression) == (1280, -720, 1, 32, 0)
            and len(bmp) >= offset + width * 720 * 4, f'Unexpected frame layout in {image}')

    def mean(x, y, channel=2):
        return sum(bmp[offset + (j * width + i) * 4 + channel]
                   for j in range(y-4, y+5) for i in range(x-4, x+5)) / 81

    result = dict(zip(('mask', 'slot', 'water', 'metal', 'plastic', 'chalk', 'translucent'),
                      (mean(x, 446) for x in (200, 238, 396, 558, 720, 882, 1043))))
    result['green'] = mean(474, 231, 1)
    if image.stem.startswith('dry_'):
        result['blocker'] = mean(450, 231, 0)
        result['behind'] = mean(450, 231, 1)
    return result


def run(player, folder):
    (folder / 'mask.png').write_bytes(cutout())
    frames = {}
    for name in ('off', 'rt', 'ssr', 'both', 'short', 'dry_rt', 'dry_both'):
        rt = name in ('rt', 'both', 'short', 'dry_rt', 'dry_both')
        path = folder / f'{name}.akscene'
        path.write_text(scene(name in ('ssr', 'both', 'dry_both'), name.startswith('dry_')), encoding='ascii')
        output = path.with_suffix('.bmp')
        cmd = [player, path.name, '--headless', '--assets', folder, '--user-dir', 'user',
               '--renderer', 'vulkan-deferred', '--render', output.name, '--stream-stats',
               '--no-vt', '--no-shadows', '--no-volumetrics', '--no-contact-shadows']
        if rt:
            cmd += ['--rt-reflections', '--rt-distance', '2' if name == 'short' else '128']
        proc = subprocess.run(cmd, cwd=folder, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              encoding='utf-8', errors='replace', timeout=300)
        path.with_suffix('.log').write_text(proc.stdout, encoding='utf-8')
        require(not proc.returncode and 'Validation Error' not in proc.stdout,
                f'Player or Vulkan error in {name}\n{proc.stdout}')
        stats = dict(re.findall(r'\b(rtMode|rtTlas|rtInstances)=(\d+)', proc.stdout))
        require(stats.get('rtMode') == ('2' if rt else '0') and
                (not rt or (int(stats.get('rtTlas', 0)) > 0 and int(stats.get('rtInstances', 0)) > 0)),
                f'Expected RT reflections={rt} in {name}, got {stats}. Vulkan ray queries are required.')
        frames[name] = sample(output)
        print(name, *(f'{k}={v:.1f}' for k, v in frames[name].items()), flush=True)

    base = frames['off']
    for name in ('rt', 'both'):
        frame = frames[name]
        for key in ('water', 'metal', 'plastic', 'translucent', 'slot'):
            require(frame[key] > base[key] + 20, f'{name}: missing offscreen reflection on {key}')
        require(frame['mask'] + 50 < frame['slot'], f'{name}: alpha card leaked reflection')
        require(abs(frame['chalk'] - base['chalk']) < 5, f'{name}: rough surface became a mirror')
    for key in base:
        require(abs(frames['both'][key] - frames['rt'][key]) < 6, f'SSR and RT overlap on {key}')
    for name in ('rt', 'ssr', 'both'):
        require(frames[name]['green'] > base['green'] + 20, f'{name}: visible water reflection missing')
    for name in ('dry_rt', 'dry_both'):
        require(frames[name]['green'] > base['green'] + 20, f'{name}: missing glossy reflection')
        require(frames[name]['blocker'] > frames[name]['behind'] + 50, f'{name}: foreground occluder missed')
    for key in ('water', 'green', 'metal', 'blocker', 'behind'):
        require(abs(frames['dry_both'][key] - frames['dry_rt'][key]) < 6,
                f'SSR changed the dry RT result on {key}')
    require(abs(frames['ssr']['water'] - base['water']) < 6, 'SSR unexpectedly found offscreen source')
    for key in base:
        require(abs(frames['short'][key] - base[key]) < 6, f'Exceeded 2 m reflection range on {key}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('player', type=Path)
    parser.add_argument('--out', type=Path, help='Keep frames and logs in a new directory')
    args = parser.parse_args()
    if args.out:
        args.out.mkdir(parents=True)
        run(args.player.resolve(), args.out.resolve())
    else:
        with tempfile.TemporaryDirectory() as tmp:
            run(args.player.resolve(), Path(tmp).resolve())
