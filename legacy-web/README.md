# ELDEN RING — Cave of Knowledge (Browser Tribute)

A fan-made, playable browser tribute to the Elden Ring tutorial: the Stranded
Graveyard / Cave of Knowledge, ending with the Soldier of Godrick and the doors
opening onto Limgrave.

## Run

No build step. Serve the folder with any static server:

```sh
python3 -m http.server 8765
# then open http://localhost:8765
```

(Three.js is vendored in `lib/`, so it works offline.)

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

## Scope

- **Class:** Vagabond — longsword + heater shield
- **Area:** Cave of Knowledge (Stranded Graveyard), Limgrave
- **Enemies:** undead soldiers, Stormveil soldiers (sword/board + halberd)
- **Boss:** Soldier of Godrick (two phases)
- Sites of grace (checkpoint, heal, flask refill, enemies respawn), runes,
  bloodstain recovery on death, tutorial messages, boss fog gate, the lift,
  and the great doors revealing Limgrave + the Erdtree.

## Debug flags (URL params)

- `?autostart=1` — skip the title screen (no pointer lock)
- `&pos=x,z,y` — teleport the player
- `&open=1` — boss defeated, lift up, doors open
- `&boss=1` — start at the boss fight

Everything (models, map, audio) is generated procedurally in code; no game
assets are used. Non-commercial homage — Elden Ring is © FromSoftware/Bandai Namco.
