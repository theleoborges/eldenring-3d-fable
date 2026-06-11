# ELDEN RING — Cave of Knowledge (Godot Tribute)

A fan-made, playable tribute to the Elden Ring tutorial: the Stranded
Graveyard / Cave of Knowledge, ending with the Soldier of Godrick and the doors
opening onto Limgrave.

This is a Godot 4 port of the original Three.js browser version (kept in
[`legacy-web/`](legacy-web/) for reference). Gameplay — movement, combat
timings, enemy AI, boss phases, runes, graces — is a 1:1 port; the rendering
is rebuilt on Godot's Forward+ renderer for a significant visual upgrade:

- real per-light shadows from every torch, the arena crevice and the vista sun
- volumetric fog with god rays in the light shaft and boss arena
- bloom/glow on graces, torches, the fog gate and the Erdtree
- GPU particles: torch flames, rising grace motes, drifting cave dust
- SSAO, ACES tonemapping, screen-space reflections on the arena water
- procedural noise floor textures with normal mapping

Everything (models, map, textures, audio) is still generated in code at
startup; the repository contains no binary assets.

## Run

Requires [Godot 4.4+](https://godotengine.org/download). No import step
beyond the first project open.

```sh
godot --path .          # or open the project in the Godot editor and press F5
```

## Controls

| Input | Action |
| --- | --- |
| W A S D | Move |
| Mouse | Camera |
| Shift (hold) | Sprint |
| Space | Dodge roll (i-frames) |
| Left click | Attack (click again to combo) |
| Right click (hold) | Guard with shield |
| Q | Lock on / cycle targets |
| F | Flask of Crimson Tears |
| E | Interact (messages, graces, mist, lift, doors) |
| Esc | Pause |

## Scope

- **Class:** Vagabond — longsword + heater shield
- **Area:** Cave of Knowledge (Stranded Graveyard), Limgrave
- **Enemies:** undead soldiers, Stormveil soldiers (sword/board + halberd)
- **Boss:** Soldier of Godrick (two phases)
- Sites of grace (checkpoint, heal, flask refill, enemies respawn), runes,
  bloodstain recovery on death, tutorial messages, boss fog gate, the lift,
  and the great doors revealing Limgrave + the Erdtree.

## Debug flags (CLI args after `--`)

```sh
godot --path . -- --autostart            # skip the title screen
godot --path . -- --pos=x,z,y            # teleport the player
godot --path . -- --open                 # boss defeated, lift up, doors open
godot --path . -- --boss                 # start at the boss fight
godot --path . -- --shot=out.png         # save a screenshot after ~30 frames and quit
```

## Tests

A deterministic smoke test of the core game loop (combat, aggro, boss fight,
unlock sequence, lift, doors, death/respawn) runs headlessly:

```sh
godot --headless --path . -- --test
```

It prints `T1`–`T9` with PASS/FAIL and exits.

Non-commercial homage — Elden Ring is © FromSoftware/Bandai Namco.
