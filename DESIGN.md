# Core Mechanics & Enemy Architecture — Terra-Dive

## 1. World & Environment Mechanics
- **Infinite 2D Seeded Heightfield (`H(world_seed, gx, gz)`)**: Every world cell `(gx, gz)` (grid spacing `S = 64`) deterministically evaluates a base terrain elevation `H_base` (`-184..+72`) plus `0..4` stacked tapering pyramid peak tiers (`D = 128 → 92 → 64 → 42 → 24`, up to `+204`).
- **Dual-Domain Ocean Boundary (`Y = 0`)**:
  - **Above Water (`cam_y ≥ 0`)**: Cells with `H_base < 0` render as a solid blue ocean surface at `Y = 0` (`Sprite Palette 0`, twilight Copper sky).
  - **Underwater (`cam_y < 0`)**: Instantaneously swaps to `Sprite Palette 1` (dark murky brown seabed fading to deep aquamarine) and an underwater Copper Snell's Window gradient (luminous aquamarine overhead inside the critical angle, cutting off via total internal reflection into dark abyssal teal so the sky disappears).
- **Flight, Inertia & Power Economy**:
  - Full 360° yaw (`Q`/`E`), 360° banking roll (`A`/`D`), pitch (`W`/`S`), and inertia-smoothed speed tracking throttle (`R`/`F`).
  - 2-byte `ship_fuel` (`PWR`) drains proportionally to throttle; running out cuts throttle to `0`.
  - Top ULA Row 0 telemetry bar (`SP`, `TH`, `HD`, `PW`, `AL`) uses zero hardware sprites.

---

## 2. Enemy Taxonomy & Core Mechanics

All 7 enemy classes share the same 3D camera transform (`Yaw → Pitch → 360° Roll → Perspective → Depth Bucket`) and deterministic 2D terrain query `proc_sample_cell(gx, gz)`, so they integrate naturally with the seeded mountains, valleys, ocean surface, and submerged trenches.

| # | Enemy Archetype | Domain | Movement | Height / Surface Constraint | Visibility |
|---|---|---|---|---|---|
| **1** | **Airborne Flyers** | Air (`y > 0`) | Free 3D flight (fast patrol / intercept) | Always `y ≥ max(0, H(x,z)) + clearance`; never touches ground or water | Above water only |
| **2** | **Static Ground Emplacements** | Dry Land (`H ≥ 0`) | Static (`vx = vz = 0`) | Anchored at `y = H(x, z)` on dry ridges/plateaus | Above water only |
| **3** | **Slow Land Crawlers** | Dry Land (`H ≥ 0`) | Slow 2D ground patrol | Hugs `y = H(x, z)`; turns away from cells where `H < 0` (avoids water) | Above water only |
| **4** | **Water Surface Floaters** | Ocean Surface (`y = 0`) | Slow 2D surface drift/patrol | Locked to `y = 0`; turns away from cells where `H ≥ 0` (never touches land) | Above water (and silhouette from underwater) |
| **5** | **Underwater Swimmers** | Submerged (`y < 0`) | Free 3D swimming (like Flyers, slower) | Constrained to `H(x,z) + clearance ≤ y ≤ -clearance`; never breaches `Y = 0` | Underwater only |
| **6** | **Underwater Static Benthic / Wall** | Submerged Floor & Walls (`H < 0`) | Static (`vx = vz = 0`) | Anchored on submerged seabed/canyon walls at `y = H(x, z)` | Underwater only (hidden under blue ocean from above) |
| **7** | **Underwater Crawlers** | Submerged Floor & Walls (`H < 0`) | Slow 2D crawl along bottom/walls | Hugs `y = H(x, z)`; turns away from cells where `H ≥ 0` (stays submerged) | Underwater only |

---

## 3. Hardware Sprite & Memory Integration Plan (ZX Spectrum Next)
- **Sprite Budget**: Reserve `8–12` slots from the `120` world slots (e.g., `108` terrain spheres + `12` active enemy/projectile slots + `8` cockpit HUD slots = `128` total).
- **4-Bit Patterns**: Upload compact 4-bit enemy sprite patterns into free pattern half-slots `36..63` (all 1x/2x/4x/8x hardware-scaled by distance just like terrain spheres).
- **Domain Culling**:
  - When `is_underwater == 0`, skip underwater-only enemies (types 5, 6, 7) before transform (zero CPU/sprite cost while flying above water).
  - When `is_underwater == 1`, skip air/land-only enemies (types 1, 2, 3) and render underwater swimmers, benthic turrets, and wall crawlers in dark-teal depth fog.
- **Deterministic Spawning**: Seed enemy spawn positions per world chunk `(gx >> 3, gz >> 3)` from `world_seed` so returning to a valley or sunken trench remembers its local threats.
