# Terra-Dive (ZX Spectrum Next, 2 MB)

A 360-degree air-to-underwater 3D flight engine for the ZX Spectrum Next (Core 3.0.0+, 2 MB RAM) written in Z80N assembly (`sjasmplus`, `.NEX` V1.2).

Explore an infinite, deterministic 2D seeded world of craggy green valleys, towering stacked-pyramid brown mountains, sandy shores, and deep blue oceans — then pitch down and dive underwater beneath Snell's Window into sunken murky brown trenches.

## Project Structure

- [build.sh](build.sh) — Single build & verification script producing `terra-dive.nex` and `build/terra-dive.zip`
- [DESIGN.md](DESIGN.md) — Core mechanics & 7-archetype enemy architecture
- [Peters visual decisions.md](Peters%20visual%20decisions.md) — Living visual design log
- [tools/gen_assets.py](tools/gen_assets.py) — Python asset, RGB333 dual-palette, and LUT generator
- [src/constants.inc](src/constants.inc) — Hardware registers, NextRegs, and memory map
- [src/main.asm](src/main.asm) — Entry point, 28 MHz / contention setup, IM2 VBlank sync, main loop, and `SAVENEX`
- [src/math.asm](src/math.asm) — Z80N `MUL D,E` signed 16×8.8 3D rotation and perspective projection math
- [src/procedural.asm](src/procedural.asm) — Live on-the-fly Z80N 2D seeded heightfield + craggy Ring-0 micro-detail
- [src/engine.asm](src/engine.asm) — 3-Ring Nested LOD (`S=32/64/128`) streamer, 360° Yaw/Pitch/Roll transform, O(N) depth sort
- [src/sprites.asm](src/sprites.asm) — 4-bit pattern & dual above/underwater RGB333 palette upload, HUD (slots 120–127), VBlank burst upload
- [src/hud_bar.asm](src/hud_bar.asm) — 32-column ULA Row 0 telemetry bar (`SP`, `TH`, `HD`, `PW`, `AL`)
- [src/copper.asm](src/copper.asm) — Solid light-blue sky above water & 2-tone Snell's Window underwater backdrop
- [src/input.asm](src/input.asm) — Keyboard & Kempston joystick 360° flight controls, inertia, fuel, and terrain clearance

## Building

Requires `python3` and `sjasmplus` (v1.20+):

```bash
./build.sh
```

This generates all binary assets in `build/` and outputs `terra-dive.nex` + `build/terra-dive.zip`.

## Controls

| Action | Keyboard | Kempston Joystick |
|---|---|---|
| **Throttle Up** | `R` | Fire |
| **Throttle Down** | `F` | — |
| **Pitch Down** (nose down / dive) | `W` | Up |
| **Pitch Up** (nose up / climb) | `S` | Down |
| **Bank Left** (360° roll, holds angle) | `A` | Left |
| **Bank Right** (360° roll, holds angle) | `D` | Right |
| **Yaw Left** (full 360° turn-around) | `Q` | — |
| **Yaw Right** (full 360° turn-around) | `E` | — |
| **New Random World Seed** | `N` | — |
| **Level Wings & Pitch** (keeps heading) | `Space` | — |
| **Toggle Border Profiler** | `B` | — |

When the border-colour frame-time profiler (`B`) is enabled:
- **Blue**: VBlank 128-sprite burst upload (`$57`)
- **Red**: Input, banked canyon streaming, 360° roll transform, projection, and O(N) depth sort
- **Copper Sky (Black/0)**: Idle CPU headroom before next VBlank

## Running in JNext (macOS)

1. Build the assets, `.nex`, and JNext zip archive:
   ```bash
   ./build.sh
   ```
2. Launch directly in JNext:
   ```bash
   /Applications/jnext.app/Contents/MacOS/jnext build/terra-dive.zip
   ```
   *(You can also pass `build/terra-dive.nex` directly, or press **Alt+L** inside JNext to reload after rebuilding.)*

### Headless Verification / Screenshot in JNext
```bash
/Applications/jnext.app/Contents/MacOS/jnext --headless \
  --delayed-screenshot build/preview.png --delayed-screenshot-frames 20 \
  build/terra-dive.zip
```

### On Real 2 MB ZX Spectrum Next Hardware (Core 3.0.0+)
1. Copy `terra-dive.nex` to your Next SD card (e.g. `/games/terra-dive.nex`).
2. Browse to `terra-dive.nex` in NextZXOS and press **Enter** to launch directly.
