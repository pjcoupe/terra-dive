# Peter's Visual Decisions — Terra-Dive

Living record of visual design choices, experiments, and locked-in visual rules for **Terra-Dive** (ZX Spectrum Next).

---

## Decided: Super-Close Foreground Detail Mode — **Craggy / Rocky** (Locked In)
- **Decision**: Tested Smooth Interpolated (`Int`) vs Craggy/Rocky (`Crg`) via live `P` toggle and **selected Craggy/Rocky permanently**; removed the runtime toggle variable and toolbar indicator.
- **Implementation** ([procedural.asm](src/procedural.asm)): Ring 0 super-close `5×5` high-LOD foreground cells (`S = 32`, `D = 64`) add a high-frequency sine octave (`±16` units) plus a deterministic rocky hash (`-8..+7`, total `±24` units) for craggy close-up detail. Even `(hx, hz)` cells in Ring 0 also emit stacked pyramid peaks identically to Ring 1 so peaks never vanish when yawing or flying across the Ring 0 / Ring 1 boundary.

---

## Core Visual Decisions Locked In

1. **Solid Light-Blue Sky Backdrop** ([copper.asm](src/copper.asm)):
   - Above water (`AL ≥ 0`): pure solid light blue (`NextReg $4A`) — no Copper stripes and no artificial horizon ground split, so 360° barrel rolls stay geometrically clean.
   - Underwater (`AL < 0`): clean 2-tone Snell's Window (luminous aquamarine overhead cutting off into deep dark ocean teal below the critical angle).
2. **Cohesive Natural Palette — No Snow or Lava Biomes** ([gen_assets.py](tools/gen_assets.py), [engine.asm](src/engine.asm)):
   - **Deep Ocean Blue** for sea (`Y = 0`).
   - **Small Yellow Sand Edge** only where gentle low land (`0 ≤ H < 10`, non-cliff) meets the sea; sheer cliffs rising straight from the sea stay brown rock.
   - **Light Green → Medium Green → Dark Green** across elevation bands (`10..144`).
   - **Warm Mountain Brown → Dark Mountain Brown → Light Rocky Brown** for steep cliffs, high ridges, and tapering stacked pyramid peaks.
   - All materials fade across 4 smooth depth-fog steps into the light-blue sky at the horizon.
3. **Dense Small-Circle Scenery (No Overhangs or Tunnels)** ([engine.asm](src/engine.asm), [procedural.asm](src/procedural.asm)):
   - Removed overhangs and rock-arch tunnels (too visually cluttered / hard to read).
   - **Ring 0 (`9×9` = 81 small `D = 64` circles, `S = 32`)**: maximizes small-circle count across close + mid-field, each with craggy micro-detail and subtle world-locked per-circle shade variation.
   - **Ring 1 (`9×9` minus `7×7` core, `S = 64`, `D = 128`)**: outer-mid terrain + crisp tapering peak tips.
   - **Ring 2 (`9×9` minus Ring-1 core, `S = 128`, `D = 256`)**: far horizon out to `Z_FAR = 2,040`.
