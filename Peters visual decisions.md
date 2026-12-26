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
3. **3-Ring Nested LOD (`S = 32` / `64` / `128`) with High-Res Craggy Mid-Field** ([engine.asm](src/engine.asm)):
   - **Ring 0 (`7×7`, `S = 32`, `D = 64`, craggy)**: expanded high-res close + mid-field using crisp smaller circles with craggy Perlin/noise micro-detail (2× the area of the earlier `5×5` ring).
   - **Ring 1 (`7×7`, `S = 64`, `D = 128`, craggy)**: outer-mid rolling hills, beaches, and stacked pyramid peaks, also using the craggy micro-detail octave.
   - **Ring 2 (`9×9`, `S = 128`, `D = 256`)**: far horizon out to `Z_FAR = 2,040`.
   - All 3 rings align their top surfaces flush at `H + 64`.
