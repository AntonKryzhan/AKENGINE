"""Bake TreeGen trunk capsules into static AKSCENE bodies and enclose the playable meadow."""
import json
import math
from pathlib import Path
import re
import struct

_MODEL = re.compile(r'^mesh (\d+) (\d+) "asset:([^"]+\.treegen)" ', re.I)


def _trunks(path):
    with path.open('rb') as f:
        magic, size = struct.unpack('<4sI', f.read(8))
        if magic != b'TGE1' or size < 2 or size > 16777216:
            raise ValueError(f'Invalid TreeGen header in {path.name}')
        model = json.loads(f.read(size))
    return [c for c in model.get('capsules', ()) if c.get('part') == 'trunk']


def _vec(values):
    if not all(math.isfinite(x) for x in values):
        raise ValueError('Non-finite collision shape')
    return ' '.join(f'{v:.8f}'.rstrip('0').rstrip('.') for v in values)


def _static(i, gen=1):
    return f'body {i} {gen} 0 1 0 0 0 0.6 0 0 0 0 0 0 0 0 0'


def _trunk(i, gen, scale, c):
    # AK physics rotates local shapes with the actor. Shape lengths are in
    # meters, so bake the signed instance scale into endpoints exactly once.
    a = [s * x for s, x in zip(scale, c['start'], strict=True)]
    b = [s * x for s, x in zip(scale, c['end'], strict=True)]
    dx, dy, dz = (end - start for start, end in zip(a, b))
    length = math.hypot(dx, dy, dz)
    radius = c['radius'] * max(abs(scale[0]), abs(scale[2]))
    if radius <= 0 or length <= 0:
        raise ValueError(f'Empty trunk capsule on entity {i}')
    center = [(start + end) / 2 for start, end in zip(a, b)]
    # Rotate the local +Y capsule axis onto TreeGen's exact centerline.
    d = math.hypot(dz, dx, length + dy)
    quat = (dz / d, 0, -dx / d, (length + dy) / d) if d > 1e-10 else (1, 0, 0, 0)
    dims = (radius, length / 2 + radius, radius, radius, length / 2)
    return (f'collider {i} {gen} 3 1 1 4294967295 0 {_vec(center)} {_vec(quat)} {_vec(dims)} '
            '0.015 0 0.72 0.55 0 0 760 1 0 0')


def apply_barriers(ents, rec, limit=150, assets=None):
    """Call once after the model instances are placed and before writing."""
    assets = Path(assets) if assets is not None else Path(__file__).resolve().parent / 'Assets'
    if not math.isfinite(limit) or limit <= 0:
        raise ValueError('Invalid walk limit')
    scales = {int(e.split()[1]): tuple(map(float, e.split()[-3:])) for e in ents if e.startswith('entity ')}
    bodies = {int(r.split()[1]) for r in rec if r.startswith('body ')}
    templates = {}
    physics = []
    trees = capsules = 0
    for line in rec:
        m = _MODEL.match(line)
        if not m:
            continue
        actor, generation, filename = m.groups()
        i = int(actor)
        if i in bodies:
            continue
        if filename not in templates:
            templates[filename] = _trunks(assets / filename)
        parts = templates[filename]
        if not parts:
            continue
        physics.append(_static(i, generation))
        physics.extend(_trunk(i, generation, scales[i], part) for part in parts)
        bodies.add(i)
        trees += 1
        capsules += len(parts)

    # Overlapping corners close the perimeter even on diagonal sprints.
    # No mesh or render component is attached to these four entities.
    outer = limit + 1
    next_id = max(scales) + 1
    sides = [('West', -outer, 0, 1, outer + 1), ('East', outer, 0, 1, outer + 1),
             ('South', 0, -outer, outer + 1, 1), ('North', 0, outer, outer + 1, 1)]
    for i, (side, x, z, ex, ez) in enumerate(sides, next_id):
        ents.append(f'entity {i} 1 "Walk limit - {side}" {x} 24 {z} 0 0 0 1 1 1')
        physics.append(_static(i))
        physics.append(f'collider {i} 1 1 1 1 4294967295 0 0 0 0 0 0 0 1 {ex} 96 {ez} 0 0 0.015 0 0.6 0.4 0 0 1000 1 0 0')
    rec.extend(physics)
    return trees, capsules
