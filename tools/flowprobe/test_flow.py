"""Exercise the actual scheduler, player, packaged levels and editor Play session."""
import argparse
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys
import tempfile
import wave

ROOT = Path(__file__).resolve().parents[2]
GATE = """module game.logic
import ak.script_api

native {
    fn Gate_start(c: &mut AkScriptContext) -> Unit {
        ak_time_scale(c,0.5);
        ak_preload_level(c,utf8_bytes("Scenes/World.akscene"));
    }

    fn Gate_event(c: &mut AkScriptContext) -> Unit {
        if c.event.kind != 7 { return; }
        if c.event.code == 1 { ak_activate_level(c); }
        if c.event.code == 2 { ak_finish_game(c,false); }
    }

    fn Exit_fixed(c: &mut AkScriptContext) -> Unit {
        if c.tick == 2 { ak_finish_game(c,true); }
    }
}
"""


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def verify(args, work):
    editor, player = args.editor.resolve(), args.player.resolve()
    project, profile, build = work / 'Play Loop', work / 'User', work / 'Export'
    first, world, last = 'Scenes/Main.akscene', 'Scenes/World.akscene', 'Scenes/End.akscene'
    image, loaded = work / 'menu.bmp', work / 'loading.bmp'
    env = dict(os.environ, XDG_DATA_HOME=str(profile), LOCALAPPDATA=str(profile), PYTHONDONTWRITEBYTECODE='1')

    def run(*cmd, expect=0, contains=()):
        result = subprocess.run(cmd, env=env, cwd=work, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
        output = result.stdout.decode('utf-8', 'replace')
        require(result.returncode == expect and all(part in output for part in contains),
                f"{cmd} returned {result.returncode} (expected {expect}, {contains})\n{output}")
        return output

    def edits(*commands, scripts=(), expect=0, contains=()):
        return run(editor, '--project', project, '--headless', *scripts,
                   *(s for cmd in commands for s in ('--edit', cmd)), expect=expect, contains=contains)

    def simulate(exe, *cmd, ticks=10, orders=(), expect=0, contains=()):
        return run(exe, *cmd, '--headless', '--flow-stats', '--ticks', str(ticks), '--user-dir', profile,
                   *(s for at, op in orders for s in ('--at', str(at), op)), expect=expect, contains=contains)

    run(editor, '--new-project', project, '--headless')
    root = ['--project', project]
    tile = project / 'Assets/tile.bmp'
    tile.write_bytes(struct.pack('<2sIHHI IiiHHIIiiII', b'BM', 58, 0, 0, 54, 40, 1, 1, 1, 24, 0, 4, 0, 0, 0, 0)
                     + bytes([40, 100, 220, 0]))
    audio = project / 'Assets/bell.wav'
    with wave.open(str(audio), 'wb') as sound:
        sound.setparams((1, 2, 48000, 0, 'NONE', ''))
        sound.writeframes(bytes([0, 32]) * 16000)
    edits(f'project.new3d {world}', f'project.scene {world}', 'select DirectionalLight', 'audio.add bell.wav',
          'scene.new_mesh builtin:cube', 'set name Box', 'project.save', f'project.new2d {last}',
          f'project.scene {last}', 'ui.image Logo', 'ui.set image tile.bmp', 'ui.set rect 0 0 120 80', 'project.save')
    original = (project / first).read_bytes()
    simulate(player, *root, "--loading-frame", loaded, ticks=0, contains=[f'playing level="{first}" ticks=0 loads=1 activated=1'])
    require(loaded.read_bytes()[:2] == b"BM", "Cold start did not paint")
    loaded.unlink()
    simulate(player, *root, '--loading-frame', loaded, '--render', image, '--renderer', 'software',
             orders=[(0, f'load {world}'), (1, 'pause'), (4, 'resume'), (5, 'restart'), (6, 'next')],
             contains=[f'playing level="{last}" ticks=7 loads=3 activated=3', 'failed=0'])
    require(loaded.read_bytes()[:2] == b'BM' and loaded.stat().st_size > 1000000, 'Loading frame')
    direct = work / 'direct.bmp'
    simulate(player, *root, '--level', last, '--render', direct, '--renderer', 'software', ticks=4)
    require(image.read_bytes() == direct.read_bytes() != loaded.read_bytes(), 'Transition lost the UI texture')
    if args.vulkan:
        for renderer in ('vulkan-deferred', 'vulkan-hybrid'):
            simulate(player, *root, '--render', image, '--renderer', renderer,
                     orders=[(0, 'next'), (1, 'win')], contains=['state=won', 'ticks=1 loads=1 activated=1'])
            require(image.read_bytes()[:2] == b'BM', renderer)
    simulate(player, *root, orders=[(0, f'preload {world}'), (2, 'cancel'), (3, 'lose'), (5, 'startup'), (7, 'quit')],
             contains=[f'quit level="{first}" ticks=5 loads=2 activated=1 cancelled=1'])
    simulate(player, *root, orders=[(1, 'load Scenes/Unlisted.akscene'), (2, 'retry'), (4, 'cancel')],
             contains=[f'playing level="{first}" ticks=7', 'activated=0 cancelled=0 failed=2'])
    simulate(player, *root, orders=[(1, 'activate')], expect=1, contains=['no preload', 'state=error'])
    simulate(player, *root, orders=[(2, 'load ../outside.akscene')], expect=2)
    simulate(player, *root, orders=[(2, 'win'), (1, 'restart')], expect=2)
    simulate(player, *root, orders=[(11, 'win')], expect=2)
    simulate(player, *root, '--save-slot', '3', orders=[(0, 'next')], contains=['activated=1'])
    simulate(player, *root, '--level', world, '--load-slot', '3', ticks=1, contains=[f'level="{world}"'])
    simulate(player, *root, '--load-slot', '3', expect=1, contains=['Game load'])
    recorded = work / 'mix.wav'
    simulate(player, *root, '--audio-out', recorded, orders=[(1, 'next'), (3, 'pause'), (6, 'resume'), (9, 'next')],
             contains=['ticks=7 loads=2 activated=2'])
    with wave.open(str(recorded), 'rb') as mix:
        require(mix.getnframes() == 8000, 'Fixed-step mix length')
    edits(f'play.preload {world}', 'script.run 2', 'play.activate', 'script.run 3', 'play.next', 'play.status',
          'script.stop', 'select DirectionalLight', contains=[f'playing level="{last}" ticks=5 loads=2 activated=2'])
    edits('play.next', 'script.run 1', 'script.apply', expect=1, contains=['Cannot apply'])
    require((project / first).read_bytes() == original, 'Play overwrote source')
    # Failed parsing, missing media and streaming errors must leave the previous scene usable.
    for path, broken, target in [(project / world, b'broken', world), (audio, b'bad RIFF', world), (tile, b'bad BMP', last),
                                 (project / world, (project / world).read_bytes().replace(b'builtin:cube', b'missing.obj'), world)]:
        before = path.read_bytes()
        require(before != broken, 'Invalid fault fixture')
        try:
            path.write_bytes(broken)
            simulate(player, *root, orders=[(0, f'load {target}'), (1, 'cancel'), (2, 'restart')],
                     contains=[f'playing level="{first}" ticks=9', 'activated=1 cancelled=0 failed=1'])
        finally:
            path.write_bytes(before)
    # Real script ABI and a shipped game moved outside its project.
    (project / 'game/logic.dlm').write_text(GATE, encoding='utf-8')
    edits('select DirectionalLight', 'script.add Gate', 'project.save', f'project.scene {world}',
          'select DirectionalLight', 'script.add Exit', 'project.save')
    module = work / 'logic.akdlm'
    run(sys.executable, ROOT / 'scripts/build_scripts.py', project, '-o', module, '--dlm', args.dlm, '--lib', args.lib.resolve())
    scripts = ['--scripts', module]
    simulate(player, *root, *scripts, contains=[f'won level="{world}" ticks=5 loads=1 activated=1'])
    edits('script.run 10', 'play.status', 'script.stop', scripts=scripts, contains=[f'won level="{world}" ticks=5'])
    before = audio.read_bytes()
    audio.unlink()
    simulate(player, *root, *scripts, contains=[f'lost level="{first}" ticks=2', 'failed=1'])
    audio.write_bytes(before)
    run(editor, *root, *scripts, '--publish', build, '--runtime', player)
    shutil.rmtree(project)
    game = build / ('Play Loop.exe' if os.name == 'nt' else 'Play Loop')
    simulate(game, contains=[f'won level="{world}" ticks=5 loads=1 activated=1'])
    simulate(game, '--level', last, orders=[(0, 'startup')], contains=[f'won level="{world}" ticks=5 loads=2 activated=2'])
    simulate(game, '--level', world, '--render', image, '--renderer', 'software',
             orders=[(0, 'next')], contains=[f'playing level="{last}" ticks=10'])
    require(image.read_bytes() == direct.read_bytes(), 'AKPAK image mismatch')
    pack = build / 'game.akpak'
    data = pack.read_bytes()
    index = data.rfind(b'RIFF')
    require(index > 0, 'Missing wave in package')
    pack.write_bytes(data[:index] + b'X' + data[index+1:])
    simulate(player, '--pak', pack, last, orders=[(0, f'load {world}')], expect=1,
             contains=['status=-9', f'error level="{last}"', 'activated=0'])
    print('Game loop, async preload, scenes, rollback, Play, slots, audio, HUD, scripts and relocated AKPAK passed')


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('editor', type=Path)
    parser.add_argument('player', type=Path)
    parser.add_argument('--dlm', required=True)
    parser.add_argument('--lib', type=Path, required=True)
    parser.add_argument('--vulkan', action='store_true')
    with tempfile.TemporaryDirectory(prefix='ak-flow-') as folder:
        verify(parser.parse_args(), Path(folder))
