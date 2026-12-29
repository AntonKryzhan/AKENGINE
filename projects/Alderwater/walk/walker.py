def walker(x, height, z, pitch=4, yaw=0, fov=54, far=3000, camera=1, player=2):
    entities = [
        f'entity {camera} 1 "View" {x:.7f} {height+1.66:.7f} {z:.7f} {pitch} {yaw} 0 1 1 1',
        f'entity {player} 1 "Walker" {x:.7f} {height+.92:.7f} {z:.7f} 0 0 0 1 1 1',
    ]
    components = [
        f'camera {camera} 1 {fov} 0.045 {far} 1',
        'physics 0 -9.81 0',
        f'body {player} 1 1 1 1 0 1 0.55 0 0 0 0 0 0 0 0 0',
        f'collider {player} 1 3 1 1 4294967295 0 0 0 0 0 0 0 1 0.32 0.90 0.32 0.32 0.58 0.02 0 0.7 0.5 0 0 1000 1 0 0',
        f'character {player} 1 3 0.02 0.32 0.42 53 2.85 22 7 1 4.3 6 14 0 0 0',
    ]
    return entities, components
