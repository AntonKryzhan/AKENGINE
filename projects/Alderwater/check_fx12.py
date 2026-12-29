"""Compare clustered vegetation with --no-meshlets or a stock FX11 Player on cooked Alderwater."""
import argparse
import json
from pathlib import Path
import statistics
import struct
import subprocess
import tempfile

VIEWS = ('Alderwater', 'Field', 'Grove', 'Oak')


def scene(game, view, work):
    source = game/'Scenes'/('Alderwater.akscene' if view == 'Grove' else view+'.akscene')
    if view in ('Alderwater', 'Oak'):
        return source
    lines = source.read_text(encoding='utf-8-sig').splitlines()
    if view == 'Field':
        index = next(i for i, line in enumerate(lines) if line.startswith('post '))
        values = lines[index].split()
        values[14] = '0'  # No FSR in either run.
        lines[index] = ' '.join(values)
    else:
        index = next(i for i, line in enumerate(lines) if line.startswith('entity 1 1 "View" '))
        lines[index] = 'entity 1 1 "View" -8 12 74 -6 0 0 1 1 1'
    path = work/(view+'.akscene')
    path.write_text('\n'.join(lines)+'\n', encoding='utf-8')
    return path


def capture(binary, game, path, view, work, frames, *flags):
    work.mkdir(parents=True)
    (work/'user').mkdir()
    cmd = [binary, path, '--headless', '--assets', game/'Assets', '--settings', game/'project.aksettings',
           '--user-dir', work/'user', '--renderer', 'vulkan-deferred', '--render', 'view.bmp',
           '--no-vt', '--profile', 'trace.json', '--profile-frames', str(frames), '--stream-stats', *flags]
    if view != 'Oak':
        cmd.append('--no-shadows')
    p = subprocess.run(cmd, cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=600)
    (work/'log').write_bytes(p.stdout)
    if p.returncode or any(flag in p.stdout for flag in
                           (b'DLM native error', b'Validation Error', b'VUID-', b'SYNC-HAZARD')):
        raise AssertionError((cmd, p.returncode, p.stdout[-1400:]))
    return counters(work, frames)


def counters(work, frames):
    trace = json.loads((work/'trace.json').read_bytes())['akProfile']
    samples = [sample for sample in trace['samples'] if sample['gpuInstances']]
    assert not trace['summary']['failures'] and len(samples) == frames, work
    # Vulkan reads visibility back only on the final headless frame.
    s = samples[-1]
    assert s['visibleTriangles'] > s['terrainTriangles'] and s['indirectCommands'] >= s['indirectCalls'] > 0, work
    assert s['meshletsRejected'] <= s['meshletsTested'] and s['nonemptyDraws'] <= s['indirectCommands'], work
    assert sum(s[k] for k in ('lod0','lod1','lod2','frustumRejected','occluded')) == s['gpuInstances'], work
    row = {key: samples[-1][key] for key in (
        'gpuInstances','visibleTriangles','terrainTriangles','lod0','lod1','lod2','frustumRejected','occluded',
        'meshletsTested','meshletsRejected','nonemptyDraws','indirectCommands','indirectCalls','qualityStep')}
    row['vkPeak'] = trace['summary']['vkPeak']
    row['firstShadowDraws'] = samples[0]['shadowDraws']
    warm = [s for s in samples[1:] if s['gpuStatus'] == 'measured']
    row['timedFrames'] = len(warm)
    if warm:
        row['medianGpuMs'] = round(statistics.median(s['gpuNs'] for s in warm)/1e6, 3)
        row['medianGBufferMs'] = round(statistics.median(s['gpu']['GBuffer'] for s in warm)/1e6, 3)
    return row


def luma(work):
    image = (work/'view.bmp').read_bytes()
    magic, offset, width, height, planes, bits, compression = struct.unpack_from('<2s8xI4xiiHHI', image)
    assert (magic, width, height, planes, bits, compression) == (b'BM',1280,-720,1,32,0), work
    assert len(image) == offset+1280*720*4, work
    return bytes((54*r+183*g+19*b+128)//256 for b, g, r, a in struct.iter_unpack('BBBB', image[offset:]))


def measure(before, after):
    for key in ('gpuInstances', 'terrainTriangles', 'qualityStep'):
        assert before[key] == after[key], (key, before, after)
    return round(100*(1-after['visibleTriangles']/before['visibleTriangles']), 2)


def check(game, player, baseline, views, frames, root):
    totals = [0,0]
    results = {}
    for view in views:
        path = scene(game, view, root)
        ref, test = root/'before'/view, root/'after'/view
        flags = [] if baseline else ['--no-meshlets']
        before = capture(baseline or player, game, path, view, ref, frames, *flags)
        after = capture(player, game, path, view, test, frames)
        saved = measure(before, after)
        assert after['meshletsTested'] > 0, (view, 'no vegetation clusters tested')
        if view == 'Oak':
            assert before['firstShadowDraws'] and after['firstShadowDraws']
        a, b = luma(ref), luma(test)
        error = sum(abs(x-y) for x, y in zip(a,b))/len(a)
        row = dict(before=before, after=after, triangleReductionPct=saved, meanAbsLuma8=round(error,3))
        results[view] = row
        print(view, json.dumps(row), flush=True)
        assert error < 12 and max(b)-min(b) > 32, (view, 'check image and coverage', error)
        totals[0] += before['visibleTriangles']
        totals[1] += after['visibleTriangles']
    (root/'report.json').write_text(json.dumps(results, indent=2)+'\n', encoding='utf-8')
    assert totals[1] < totals[0], ('No geometry reduction', totals)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('game', type=Path)
    parser.add_argument('player', type=Path)
    parser.add_argument('--baseline', type=Path, help='Use a separate FX11 executable without --no-meshlets')
    parser.add_argument('--views', nargs='+', choices=VIEWS, default=VIEWS)
    parser.add_argument('--frames', type=int, default=2, help='Use more frames for timing on hardware')
    parser.add_argument('--out', type=Path, help='Keep images, traces and report in a new directory')
    args = parser.parse_args()
    if not 2 <= args.frames <= 120 or len(set(args.views)) != len(args.views):
        parser.error('Choose 2 to 120 frames and distinct views')
    params = (args.game.resolve(), args.player.resolve(), args.baseline and args.baseline.resolve(), args.views, args.frames)
    if args.out:
        args.out.mkdir(parents=True)
        check(*params, args.out.resolve())
    else:
        with tempfile.TemporaryDirectory(prefix='AK FX12 ') as folder:
            check(*params, Path(folder).resolve())
