#!/usr/bin/env python3
"""
Asset, Lookup Table, and Banked Canyon Generator
for Sphere-Canyon Flight Engine (ZX Spectrum Next, 2 MB).

Generates:
  build/spheres_4bit.bin  - 16 solid land circle patterns (2,048 B)
  build/hud_4bit.bin      - 4 cockpit reticle / HUD 4-bit patterns (512 B)
  build/water_4bit.bin    - 16 solid water circle patterns (2,048 B)
  build/palette.bin       - 256-entry RGB333 Above-Water sprite palette (512 B)
  build/palette_uw.bin    - 256-entry RGB333 Underwater sprite palette (512 B)
  build/radius_lut.bin    - RADIUS_TO_SPRITE[0..128] (516 B, 4 bytes/entry)
  build/sin_lut.bin       - 256-entry signed 8.8 sine table, split Lo/Hi (512 B)
  build/inv_z_lut.bin     - 256-entry unsigned 8.8 fov/z table, split Lo/Hi (512 B)
  build/fog_lut.bin       - 256-entry depth-to-fog-row<<4 table (256 B)
  build/canyon_pages.bin  - 16 x 8 KB banked canyon pages (pages 32..47, 131,072 B)
"""

import math
import os
import struct

OUT_DIR = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "build")

# Projection & canyon constants (must match src/constants.inc)
FOV = 160.0
Z_SHIFT = 3          # dz >> 3 -> 0..255
Z_NEAR = 16          # idx 2 (spheres stay visible right up to point-blank 0 collision!)
Z_FAR = 2040         # idx 255 (full horizon draw distance!)
SLICE_DEPTH = 32     # world Z units per slice
SPHERES_PER_SLICE = 8
BYTES_PER_SPHERE = 8
SLICES_PER_PAGE = 8192 // (SPHERES_PER_SLICE * BYTES_PER_SPHERE)  # 128 slices/page
CANYON_NUM_PAGES = 16  # 16 pages = 2048 slices = 65536 Z-units (exact 16-bit loop)
TOTAL_SLICES = CANYON_NUM_PAGES * SLICES_PER_PAGE  # 2048


def rgb888_to_rgb333_bytes(r: float, g: float, b: float) -> bytes:
    """Convert 0..1 RGB floats to 2-byte ZX Spectrum Next NextReg $44 RGB333 format."""
    r3 = max(0, min(7, int(round(r * 7.0))))
    g3 = max(0, min(7, int(round(g * 7.0))))
    b3 = max(0, min(7, int(round(b * 7.0))))
    b0 = (r3 << 5) | (g3 << 2) | (b3 >> 1)
    b1 = b3 & 1
    return bytes((b0, b1))


def pack_4bit_pattern(grid: list[list[int]]) -> bytes:
    """Pack a 16x16 list of 4-bit color indices (0..15) into 128 bytes."""
    out = bytearray(128)
    idx = 0
    for y in range(16):
        row = grid[y]
        for x in range(0, 16, 2):
            hi = row[x] & 0x0F
            lo = row[x + 1] & 0x0F
            out[idx] = (hi << 4) | lo
            idx += 1
    return bytes(out)


def generate_spheres_4bit(color_idx: int = 7, shadow_idx: int = 6, angle_deg: float = 0.0) -> bytes:
    """
    Generate 16 pre-rendered 4-bit jagged 2-tone rocky terrain patterns (16x16, 128 B each = 2,048 B).
    Consistent organic rocky silhouette + sunlit/shadowed rock edge across all 16 sizes,
    rotated CCW by angle_deg (0, 30, 60 deg) so combined with Next hardware 90-deg Attr2
    rotation bits we get 12 smooth world-locked banking orientations (every 30 deg!).
    """
    data = bytearray()
    cx, cy = 7.5, 7.5
    rad_ang = math.radians(angle_deg)
    ca = math.cos(rad_ang)
    sa = math.sin(rad_ang)

    # Consistent normalized jagged rock profile (min ~0.75, max ~1.00 so always watertight!)
    def rock_mod(theta: float) -> float:
        raw = (
            1.0
            + 0.13 * math.sin(3.0 * theta + 0.4)
            + 0.09 * math.cos(5.0 * theta - 0.7)
            + 0.05 * math.sin(7.0 * theta + 1.1)
        )
        return raw / 1.24

    for k in range(16):
        size = k + 1
        rad = max(0.85, size * 0.5)
        grid = [[0] * 16 for _ in range(16)]
        for y in range(16):
            dy = y - cy
            for x in range(16):
                dx = x - cx
                dist = math.hypot(dx, dy)
                if dist > rad:
                    continue
                # Rotate screen (dx, dy) back into unrotated world space (CCW by angle_deg)
                lx = dx * ca - dy * sa
                ly = dx * sa + dy * ca
                if size >= 5:
                    theta = math.atan2(ly, lx)
                    eff_r = rad * rock_mod(theta)
                else:
                    eff_r = rad
                if dist <= eff_r:
                    # 2-tone sunlit (top-left) vs shadowed crag edge (bottom-right + strata)
                    if size >= 5 and (
                        (lx * 0.50 + ly * 0.86 > eff_r * 0.28)
                        or (abs(ly - eff_r * 0.10) < max(0.6, eff_r * 0.13) and lx > -eff_r * 0.15)
                    ):
                        grid[y][x] = shadow_idx
                    else:
                        grid[y][x] = color_idx
        data.extend(pack_4bit_pattern(grid))

    assert len(data) == 2048
    return bytes(data)


def generate_roll_rot_lut() -> bytes:
    """
    Generate 512-byte split LUT for 12-angle (30-deg) hardware+baked sprite roll rotation:
      Bytes   0..255: ROLL_ROT_PAT[roll]   -> Attr3 offset (0, 8, or 16 for 0/30/60 deg)
      Bytes 256..511: ROLL_ROT_ATTR2[roll] -> Attr2 rot bits ($00=0, $0E=90CCW, $0C=180, $02=270CCW)
    """
    pat_off = bytearray(256)
    a2_bits = bytearray(256)
    quad_a2 = [0x00, 0x0E, 0x0C, 0x02]
    for roll in range(256):
        idx = int(round((roll * 12.0) / 256.0)) % 12
        quad = idx // 3
        sub = idx % 3
        pat_off[roll] = sub * 8          # 0, 8, or 16 (since Attr3 stores pattern >> 1)
        a2_bits[roll] = quad_a2[quad]
    return bytes(pat_off) + bytes(a2_bits)


def generate_hud_4bit() -> bytes:
    """
    Generate 4 cockpit HUD 4-bit patterns (16x16 each = 512 bytes):
      Pattern 16: Center crosshair reticle
      Pattern 17: Artificial horizon / roll wing tick
      Pattern 18: Throttle / speed bar pip
      Pattern 19: Canyon lock / heading diamond
    Uses bright indices (12..15) from palette row 0 so HUD stands out clearly.
    """
    patterns = []

    # Pattern 16: Center cockpit reticle (open center crosshair)
    g = [[0] * 16 for _ in range(16)]
    for i in range(16):
        if i <= 4 or i >= 11:
            g[7][i] = 15
            g[8][i] = 13
            g[i][7] = 15
            g[i][8] = 13
    # Corner brackets
    for (y, x) in [(5, 5), (5, 10), (10, 5), (10, 10)]:
        g[y][x] = 14
    patterns.append(pack_4bit_pattern(g))

    # Pattern 17: Artificial horizon wing bar
    g = [[0] * 16 for _ in range(16)]
    for x in range(2, 14):
        g[7][x] = 14
        g[8][x] = 12
    g[6][7] = g[6][8] = 15
    g[9][7] = g[9][8] = 15
    patterns.append(pack_4bit_pattern(g))

    # Pattern 18: Throttle / altitude indicator block
    g = [[0] * 16 for _ in range(16)]
    for y in range(5, 11):
        for x in range(4, 12):
            if y in (5, 10) or x in (4, 11):
                g[y][x] = 13
            else:
                g[y][x] = 15
    patterns.append(pack_4bit_pattern(g))

    # Pattern 19: Horizon pitch chevron
    g = [[0] * 16 for _ in range(16)]
    for d in range(5):
        g[5 + d][7 - d] = 15
        g[5 + d][8 + d] = 15
        g[6 + d][7 - d] = 12
        g[6 + d][8 + d] = 12
    patterns.append(pack_4bit_pattern(g))

    out = b"".join(patterns)
    assert len(out) == 512
    return out


def generate_fx_4bit() -> bytes:
    """
    Generate 2 water-transition FX 4-bit patterns (16x16 each = 256 bytes):
      Pattern 100 (PAT_FX_BUBBLE): Cluster of 3 small delicate rising bubbles
      Pattern 101 (PAT_FX_FOAM)  : Fine spray of ~18 tiny 1-2px pure white splash droplets
    Uses index 15 (pure white) and 14 (bright highlight).
    """
    patterns = []

    # Pattern 100: 3 small delicate bubbles (diameters 5px, 4px, 3px) inside 16x16
    g = [[0] * 16 for _ in range(16)]
    small_bubbles = [
        (4.5, 5.5, 2.3),   # 5px bubble
        (11.5, 3.5, 1.7),  # 4px bubble
        (10.0, 12.0, 1.3), # 3px tiny bubble
    ]
    for (bcx, bcy, br) in small_bubbles:
        for y in range(16):
            for x in range(16):
                d = math.hypot(x - bcx, y - bcy)
                if br - 1.0 <= d <= br:
                    g[y][x] = 14
        # Tiny pure-white top-left specular glint
        gx = max(0, min(15, int(round(bcx - br * 0.45))))
        gy = max(0, min(15, int(round(bcy - br * 0.45))))
        g[gy][gx] = 15
    patterns.append(pack_4bit_pattern(g))

    # Pattern 101: Fine pure-white splash spray (~20 tiny 1x1 & 2x2 droplets!)
    g = [[0] * 16 for _ in range(16)]
    # 2x2 white droplets
    for (x, y) in [(7, 7), (3, 10), (12, 9), (6, 3), (10, 13)]:
        g[y][x] = 15
        g[y][x + 1] = 15
        g[y + 1][x] = 15
        g[y + 1][x + 1] = 14
    # Fine 1x1 pure-white spray mist particles
    for (x, y) in [
        (1, 5), (4, 1), (9, 2), (14, 4), (11, 6),
        (2, 13), (5, 12), (8, 11), (13, 12), (15, 8),
        (0, 9), (5, 6), (9, 5), (12, 2), (7, 15),
    ]:
        g[y][x] = 15
    patterns.append(pack_4bit_pattern(g))

    out = b"".join(patterns)
    assert len(out) == 256
    return out


def generate_palette() -> bytes:
    """
    Generate a 16-row sprite palette (256 entries of RGB333 = 512 bytes):
      row 0     = flat matte canyon brown + dark pits/grooves + contrasting mineral flecks
      rows 1-14 = progressive blend toward horizon sky colour
      row 15    = pure sky haze
    Index 0 of every row is transparent (NextReg $4B = 0).
    Indices 12-15 also provide crisp bright HUD colours in row 0.
    """
    # Explicit flat-rock material palette (RGB in 0..1)
    rock_ramp = [
        (0.00, 0.00, 0.00),  #  0: transparent
        (0.14, 0.06, 0.03),  #  1: deep dark pit (almost espresso-black)
        (0.24, 0.11, 0.05),  #  2: dark groove core
        (0.30, 0.14, 0.07),  #  3: rock fissure
        (0.38, 0.19, 0.09),  #  4: shallow crevice
        (0.46, 0.25, 0.12),  #  5: muted dark brown
        (0.54, 0.24, 0.14),  #  6: muted reddish-brown
        (0.80, 0.22, 0.10),  #  7: rich reddish-brown (closest & biggest circles)
        (0.62, 0.28, 0.16),  #  8: warm terracotta brown
        (0.66, 0.39, 0.20),  #  9: warm earthy brown
        (0.76, 0.44, 0.18),  # 10: contrasting rusty-ochre fleck
        (0.80, 0.62, 0.38),  # 11: contrasting tan-sandstone fleck
        (0.72, 0.68, 0.56),  # 12: contrasting grey-quartz fleck / HUD accent
        (0.88, 0.78, 0.46),  # 13: HUD warm gold
        (0.95, 0.96, 1.00),  # 14: crisp icy-white spray / HUD highlight
        (1.00, 1.00, 1.00),  # 15: pure white sea-foam & bubble glint
    ]

    # 8 Cohesive Natural Materials x 4 Depth-Fog Steps (fading into light blue sky (3,5,7)):
    # Column 7 (spheres_4bit.bin, patterns 0..15):
    #   Rows  0..3 : Light Green (sunlit lowlands)
    #   Rows  4..7 : Medium Green (rolling hills)
    #   Rows  8..11: Dark Green (highlands & forests)
    #   Rows 12..15: Warm Mountain Brown (mountain flanks)
    col7_rgb333_rows = [
        # Rows 0..3: Light Green -> light sky blue mist
        (2, 6, 1), (2, 6, 3), (3, 6, 5), (3, 5, 7),
        # Rows 4..7: Medium Green -> light sky blue mist
        (1, 5, 1), (2, 5, 3), (3, 5, 5), (3, 5, 7),
        # Rows 8..11: Dark Green -> light sky blue mist
        (0, 3, 1), (1, 4, 3), (2, 5, 5), (3, 5, 7),
        # Rows 12..15: Warm Mountain Brown -> light sky blue mist
        (4, 2, 1), (4, 3, 3), (3, 4, 5), (3, 5, 7),
    ]

    # Column 9 (water_4bit.bin, patterns 20..35):
    #   Rows  0..3 : Deep Ocean Blue (sea at Y = 0)
    #   Rows  4..7 : Yellow Sand (gentle beaches touching sea)
    #   Rows  8..11: Dark Steep Mountain Brown (shear cliffs & peaks)
    #   Rows 12..15: Light Rocky Brown / Summit Tip
    col9_rgb333_rows = [
        # Rows 0..3: Deep Ocean Blue -> light sky blue horizon
        (0, 1, 5), (1, 2, 5), (2, 4, 6), (3, 5, 7),
        # Rows 4..7: Yellow Sand Beach -> light sky blue mist
        (6, 6, 2), (5, 6, 4), (4, 5, 5), (3, 5, 7),
        # Rows 8..11: Dark Steep Mountain Brown -> light sky blue mist
        (3, 1, 0), (3, 2, 2), (3, 4, 5), (3, 5, 7),
        # Rows 12..15: Light Rocky Brown (high peak tips) -> light sky blue mist
        (5, 4, 2), (4, 4, 4), (4, 5, 5), (3, 5, 7),
    ]

    fade_r, fade_g, fade_b = 3.0 / 7.0, 5.0 / 7.0, 7.0 / 7.0

    data = bytearray()
    for row in range(16):
        fog = ((row % 4) / 3.0) ** 0.85
        for col in range(16):
            if col == 0:
                data.extend(rgb888_to_rgb333_bytes(0.0, 0.0, 0.0))
            elif col == 7:
                r3, g3, b3 = col7_rgb333_rows[row]
                data.extend(bytes(((r3 << 5) | (g3 << 2) | (b3 >> 1), b3 & 1)))
            elif col == 6:
                # Subtle shadowed rock edge for col 7 (fades cleanly to sky at step 3)
                r3, g3, b3 = col7_rgb333_rows[row]
                if (row % 4) < 3:
                    r3, g3, b3 = max(0, r3 - 1), max(0, g3 - 1), max(0, b3 - 1)
                data.extend(bytes(((r3 << 5) | (g3 << 2) | (b3 >> 1), b3 & 1)))
            elif col == 9:
                r3, g3, b3 = col9_rgb333_rows[row]
                data.extend(bytes(((r3 << 5) | (g3 << 2) | (b3 >> 1), b3 & 1)))
            elif col == 8:
                # Subtle shadowed rock / wave-trough edge for col 9 (fades cleanly to sky at step 3)
                r3, g3, b3 = col9_rgb333_rows[row]
                if (row % 4) < 3:
                    r3, g3, b3 = max(0, r3 - 1), max(0, g3 - 1), max(0, b3 - 1)
                data.extend(bytes(((r3 << 5) | (g3 << 2) | (b3 >> 1), b3 & 1)))
            else:
                rr, rg, rb = rock_ramp[col]
                r = rr * (1.0 - fog) + fade_r * fog
                g = rg * (1.0 - fog) + fade_g * fog
                b = rb * (1.0 - fog) + fade_b * fog
                data.extend(rgb888_to_rgb333_bytes(r, g, b))

    assert len(data) == 512
    return bytes(data)


def generate_palette_underwater() -> bytes:
    """
    Generate Sprite Palette 1 (Underwater mode, cam_y < 0):
      Every 4-row material block fades over 4 steps from dark murky brown/slate
      into deep aquamarine-teal water haze (matches Snell's Window Copper).
      Indices 12-15 (HUD): crisp bright cyan-white.
    """
    uw_4step = [
        (3, 1, 0),  # step 0: closest dark murky brown seabed
        (2, 2, 1),  # step 1: mid murky olive-brown
        (0, 2, 3),  # step 2: deep ocean teal
        (0, 3, 4),  # step 3: far aquamarine murk
    ]

    hud_uw = {
        12: (2, 6, 6),
        13: (3, 7, 7),
        14: (5, 7, 7),
        15: (7, 7, 7),
    }

    data = bytearray()
    for row in range(16):
        r3, g3, b3 = uw_4step[row % 4]
        for col in range(16):
            if col == 0:
                data.extend(bytes((0, 0)))
            elif col in (7, 9):
                data.extend(bytes(((r3 << 5) | (g3 << 2) | (b3 >> 1), b3 & 1)))
            elif col in (6, 8):
                sr3, sg3, sb3 = max(0, r3 - 1), max(0, g3 - 1), max(0, b3 - 1)
                data.extend(bytes(((sr3 << 5) | (sg3 << 2) | (sb3 >> 1), sb3 & 1)))
            elif col in hud_uw:
                hr, hg, hb = hud_uw[col]
                data.extend(bytes(((hr << 5) | (hg << 2) | (hb >> 1), hb & 1)))
            else:
                data.extend(bytes(((0 << 5) | (3 << 2) | (4 >> 1), 4 & 1)))

    assert len(data) == 512
    return bytes(data)


def generate_radius_lut() -> bytes:
    """
    Generate RADIUS_TO_SPRITE[0..128] (129 entries x 4 bytes = 516 bytes):
      byte 0: pattern_index_0_to_15
      byte 1: x_scale_bits (0..3 -> 1x, 2x, 4x, 8x)
      byte 2: y_scale_bits (0..3 -> 1x, 2x, 4x, 8x)
      byte 3: center_offset_px (8, 16, 32, or 64)

    Mapping:
      r = 0       -> clamped to r = 1
      r = 1..16   -> pattern (r - 1),       scale 00 (1x), offset 8
      r = 17..32  -> pattern (r//2 - 1),    scale 01 (2x), offset 16
      r = 33..64  -> pattern (r//4 - 1),    scale 10 (4x), offset 32
      r = 65..128 -> pattern (r//8 - 1),    scale 11 (8x), offset 64
    """
    data = bytearray()
    for r in range(129):
        rr = max(1, min(128, r))
        if rr <= 16:
            pat = rr - 1
            scale = 0
            offset = 8
        elif rr <= 32:
            pat = max(0, min(15, (rr + 1) // 2 - 1))
            scale = 1
            offset = 16
        elif rr <= 64:
            pat = max(0, min(15, (rr + 3) // 4 - 1))
            scale = 2
            offset = 32
        else:
            pat = max(0, min(15, (rr + 7) // 8 - 1))
            scale = 3
            offset = 64
        data.extend(bytes((pat, scale, scale, offset)))
    assert len(data) == 129 * 4
    return bytes(data)


def generate_sin_lut() -> bytes:
    """
    256-entry signed 8.8 sine table, stored as:
      bytes 0..255   = low bytes  (SIN_LO)
      bytes 256..511 = high bytes (SIN_HI)
    Cosine is derived at runtime via (angle + 64) & 0xFF.
    """
    lo = bytearray(256)
    hi = bytearray(256)
    for a in range(256):
        val = int(round(math.sin(2.0 * math.pi * a / 256.0) * 256.0))
        # Clamp to [-256, +256] (fits cleanly in signed 16-bit)
        val = max(-256, min(256, val))
        u16 = val & 0xFFFF
        lo[a] = u16 & 0xFF
        hi[a] = (u16 >> 8) & 0xFF
    return bytes(lo) + bytes(hi)


def generate_inv_z_lut() -> bytes:
    """
    256-entry unsigned 8.8 reciprocal table: INV_Z_LUT[idx] = round((FOV / z) * 256)
    where z = idx << Z_SHIFT.
    Stored as split Lo (bytes 0..255) and Hi (bytes 256..511).
    """
    lo = bytearray(256)
    hi = bytearray(256)
    for idx in range(256):
        z = max(Z_NEAR, idx << Z_SHIFT)
        val = int(round((FOV / float(z)) * 256.0))
        val = max(1, min(65535, val))
        lo[idx] = val & 0xFF
        hi[idx] = (val >> 8) & 0xFF
    return bytes(lo) + bytes(hi)


def generate_fog_lut() -> bytes:
    """
    256-entry table mapping quantized depth (dz >> Z_SHIFT) to 4-step fog nibble:
      $00 (step 0 = near) .. $30 (step 3 = horizon mist).
    OR'd with material base row ($00, $40, $80, $C0) at runtime!
    """
    out = bytearray(256)
    near_idx = Z_NEAR >> Z_SHIFT
    far_idx = Z_FAR >> Z_SHIFT
    for idx in range(256):
        if idx <= near_idx:
            step = 0
        elif idx >= far_idx:
            step = 3
        else:
            t = (idx - near_idx) / float(far_idx - near_idx)
            step = int(round((t ** 0.72) * 3.0))
            step = max(0, min(3, step))
        out[idx] = (step << 4) & 0x30
    return bytes(out)


def canyon_centerline(slice_idx: int) -> tuple[float, float, float]:
    """
    Periodic winding canyon centerline over TOTAL_SLICES (exact 65536 Z-unit loop).
    Returns (center_x, floor_y, step_x).
    All harmonics are integer multiples of 2*pi/TOTAL_SLICES so the loop is seamless.
    """
    u = 2.0 * math.pi * slice_idx / float(TOTAL_SLICES)
    # Gentle winding S-curves so 6-wide floor + 4-high walls stay solidly overlapped along Z
    cx = (
        160.0 * math.sin(u * 3.0)
        + 75.0 * math.sin(u * 7.0 + 0.8)
        + 35.0 * math.cos(u * 13.0 + 1.9)
    )
    # Undulating canyon floor elevation
    floor_y = (
        -72.0
        + 14.0 * math.sin(u * 5.0 + 0.4)
        + 8.0 * math.cos(u * 11.0)
    )
    # Horizontal spacing between the 6 bottom spheres (58..66 -> >=1/3 overlap at D=100)
    step_x = 62.0 + 4.0 * math.sin(u * 4.0 + 1.2)
    return cx, floor_y, step_x


def generate_canyon_pages() -> bytes:
    """
    Generate 16 x 8 KB banked canyon pages (pages 32..47, 131,072 bytes).
    2,048 fixed-Z slices, 8 sphere slots per slice, 8 bytes per sphere:
      struct Sphere {
        int16_t  x;          // signed 16-bit world X
        int16_t  y;          // signed 16-bit world Y (up is positive)
        uint16_t z;          // unsigned 16-bit world Z
        uint8_t  world_diam; // unsigned 8-bit world diameter
        uint8_t  flags;      // bit 0 = active (1), bits 1..3 = type
      }

    Cross-section layout (14 spheres every 2 slices = 64 Z-units, 1,024 seamless sections):
      - Even slice (s % 2 == 0): 6 bottom floor spheres wide across the canyon floor.
        D = 98..105 at step_x ~ 62 -> joined by >1/3 overlap across all 6 bottom circles.
      - Odd slice  (s % 2 == 1, placed at the SAME section Z = (s - 1) * 32):
        4 left canyon wall spheres + 4 right canyon wall spheres = 8 spheres.
        Tier 1 starts directly at the leftmost/rightmost floor sphere (step ~ 54..62)
        so the sides COMPLETELY JOIN to the bottom with >1/3 overlap.
        Tiers 1..4 stack upward with random partially-diagonal canyon slope variation
        (dy = 48..56, dx_out = 16..36, hypot ~ 54..64 <= 2/3 * D) so every tier
        overlaps the next by >= 1/3.
    """
    buf = bytearray()

    for s in range(TOTAL_SLICES):
        sec = s // 2
        z_sec = (sec * 2 * SLICE_DEPTH) & 0xFFFF
        cx, floor_y, step_x = canyon_centerline(sec * 2)

        # Deterministic per-section PRNG for organic diagonal wall variation
        seed = (sec + 1) * 2246822519 & 0xFFFFFFFF

        def sec_rand() -> float:
            nonlocal seed
            seed = (seed * 1664525 + 1013904223) & 0xFFFFFFFF
            return ((seed >> 16) & 0xFFFF) / 65535.0  # [0.0, 1.0]

        spheres = []

        # Base X of the 6 bottom spheres: i = 0..5 -> (i - 2.5) * step_x
        left_base_x = cx - 2.5 * step_x
        right_base_x = cx + 2.5 * step_x

        if s % 2 == 0:
            # --- Even slice: 6 bottom floor spheres wide ---
            for i in range(6):
                fx = left_base_x + i * step_x
                fy = floor_y + (sec_rand() - 0.5) * 10.0
                fd = int(98 + sec_rand() * 8)  # 98..105
                spheres.append((fx, fy, z_sec, fd, 0x01))
        else:
            # Advance PRNG past the 6 floor spheres so wall randomness is independent
            for _ in range(12):
                sec_rand()

            # --- Odd slice: 4 left wall spheres + 4 right wall spheres ---
            # Left wall: starts at (left_base_x, floor_y), stacking 4 tiers upward/outward
            wx = left_base_x
            wy = floor_y
            for _tier in range(4):
                dx_out = 16.0 + sec_rand() * 20.0   # 16..36 outward (left)
                dy_up = 48.0 + sec_rand() * 8.0     # 48..56 upward
                wx -= dx_out
                wy += dy_up
                wd = int(102 + sec_rand() * 8)      # 102..109
                spheres.append((wx, wy, z_sec, wd, 0x03))

            # Right wall: starts at (right_base_x, floor_y), stacking 4 tiers upward/outward
            wx = right_base_x
            wy = floor_y
            for _tier in range(4):
                dx_out = 16.0 + sec_rand() * 20.0   # 16..36 outward (right)
                dy_up = 48.0 + sec_rand() * 8.0     # 48..56 upward
                wx += dx_out
                wy += dy_up
                wd = int(102 + sec_rand() * 8)      # 102..109
                spheres.append((wx, wy, z_sec, wd, 0x03))

        # Pad slice to exactly SPHERES_PER_SLICE (8) records
        while len(spheres) < SPHERES_PER_SLICE:
            spheres.append((0, 0, z_sec, 0, 0x00))

        for (x, y, sz, diam, flags) in spheres[:SPHERES_PER_SLICE]:
            xi = max(-32768, min(32767, int(round(x))))
            yi = max(-32768, min(32767, int(round(y))))
            zi = int(sz) & 0xFFFF
            di = max(0, min(255, int(diam)))
            fi = flags & 0xFF
            buf.extend(struct.pack("<hhHBB", xi, yi, zi, di, fi))

    expected = CANYON_NUM_PAGES * 8192
    assert len(buf) == expected, f"Expected {expected}, got {len(buf)}"
    return bytes(buf)


def generate_l2_palette() -> bytes:
    """
    Generate Layer 2 First Palette (Above Water, 256 x RGB333 = 512 bytes):
      Indices  0..31: 8 natural materials x 4 depth-fog steps (no $E3 collision!)
        0..3  : Light Green (sunlit lowlands -> light sky blue mist)
        4..7  : Medium Green (rolling hills -> mist)
        8..11 : Dark Green (highlands -> mist)
        12..15: Warm Mountain Brown (mountain flanks -> mist)
        16..19: Deep Ocean / River Blue (sea at Y=0 -> horizon)
        20..23: Yellow Sand Beach (gentle shore -> mist)
        24..27: Dark Steep Mountain Brown (steep cliffs & pillars -> mist)
        28..31: Light Rocky Brown (high summit tips -> mist)
    """
    mat_rgb333 = [
        # 0..3: Light Green -> light sky blue mist
        (2, 6, 1), (2, 6, 3), (3, 6, 5), (3, 5, 7),
        # 4..7: Medium Green -> light sky blue mist
        (1, 5, 1), (2, 5, 3), (3, 5, 5), (3, 5, 7),
        # 8..11: Dark Green -> light sky blue mist
        (0, 3, 1), (1, 4, 3), (2, 5, 5), (3, 5, 7),
        # 12..15: Warm Mountain Brown -> light sky blue mist
        (4, 2, 1), (4, 3, 3), (3, 4, 5), (3, 5, 7),
        # 16..19: Deep Ocean Blue -> light sky blue horizon
        (0, 1, 5), (1, 2, 5), (2, 4, 6), (3, 5, 7),
        # 20..23: Yellow Sand Beach -> light sky blue mist
        (6, 6, 2), (5, 6, 4), (4, 5, 5), (3, 5, 7),
        # 24..27: Dark Steep Mountain Brown -> light sky blue mist
        (3, 1, 0), (3, 2, 2), (3, 4, 5), (3, 5, 7),
        # 28..31: Light Rocky Brown (summit tips) -> light sky blue mist
        (5, 4, 2), (4, 4, 4), (4, 5, 5), (3, 5, 7),
    ]
    data = bytearray()
    for i in range(256):
        if i == 0xE3:
            # Global transparency colour ($E3 -> RGB333 7,0,7) so unpainted L2 reveals Copper sky!
            data.extend(bytes((0xE3, 0x01)))
        elif i < len(mat_rgb333):
            r3, g3, b3 = mat_rgb333[i]
            data.extend(bytes(((r3 << 5) | (g3 << 2) | (b3 >> 1), b3 & 1)))
        else:
            data.extend(bytes((0, 0)))
    assert len(data) == 512
    return bytes(data)


def generate_l2_palette_underwater() -> bytes:
    """
    Generate Layer 2 Second Palette (Underwater, cam_y < 0, 256 x RGB333 = 512 bytes):
      Indices 0..31: 4-step murky brown -> deep aquamarine-teal ramp repeated across all 8 materials.
    """
    uw_4step = [
        (3, 1, 0),  # step 0: closest dark murky brown seabed
        (2, 2, 1),  # step 1: mid murky olive-brown
        (0, 2, 3),  # step 2: deep ocean teal
        (0, 3, 4),  # step 3: far aquamarine murk
    ]
    data = bytearray()
    for i in range(256):
        if i == 0xE3:
            # Global transparency colour ($E3 -> RGB333 7,0,7) so unpainted L2 reveals Snell's Window!
            data.extend(bytes((0xE3, 0x01)))
        elif i < 32:
            r3, g3, b3 = uw_4step[i & 3]
            data.extend(bytes(((r3 << 5) | (g3 << 2) | (b3 >> 1), b3 & 1)))
        else:
            data.extend(bytes((0, 0)))
    assert len(data) == 512
    return bytes(data)


def generate_unit_chord() -> bytes:
    """256-entry quarter-circle profile: UNIT_CHORD[t] = round(255 * sqrt(1 - (t/256)^2))."""
    out = bytearray(256)
    for t in range(256):
        u = t / 256.0
        out[t] = min(255, int(round(255.0 * math.sqrt(max(0.0, 1.0 - u * u)))))
    return bytes(out)


def generate_inv_r16() -> bytes:
    """512-byte split Lo/Hi table: INV_R16[r] = min(65535, 65536 // r) for r = 0..255."""
    lo = bytearray(256)
    hi = bytearray(256)
    lo[0], hi[0] = 0xFF, 0xFF
    for r in range(1, 256):
        val = min(65535, 65536 // r)
        lo[r] = val & 0xFF
        hi[r] = (val >> 8) & 0xFF
    return bytes(lo) + bytes(hi)


def generate_voxel_slices() -> bytes:
    """
    Generate 32 front-to-back exponential depth slices for 64-column Voxel Space
    on 256x96 Copper-doubled Layer 2 (6 bytes/slice = 192 bytes):
      [z_lo, z_hi, scale_lo, scale_hi, fog_step, pad]
    where:
      z        = world depth (24 .. 1600)
      scale_y  = unsigned 8.8 (FOV_Y / z), FOV_Y = 80 (for 96-row Layer 2)
      fog_step = 0..3 depth haze step
    """
    out = bytearray()
    num_slices = 32
    z_min, z_max = 24.0, 1600.0
    fov_y_u8 = 320.0  # FOV_Y (80 for 96-row L2) * 4 (world units per H_u8 step)
    for s in range(num_slices):
        t = s / float(num_slices - 1)
        z = int(round(z_min * ((z_max / z_min) ** t)))
        scale_88 = min(65535, int(round((fov_y_u8 * 256.0) / z)))
        if s < 10:
            fog = 0
        elif s < 18:
            fog = 1
        elif s < 25:
            fog = 2
        else:
            fog = 3
        out.extend(struct.pack("<HHBB", z, scale_88, fog, 0))
    assert len(out) == 192
    return bytes(out)


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)

    outputs = {
        "spheres_a0.bin": generate_spheres_4bit(7, 6, 0.0),
        "spheres_a30.bin": generate_spheres_4bit(7, 6, 30.0),
        "spheres_a60.bin": generate_spheres_4bit(7, 6, 60.0),
        "water_a0.bin": generate_spheres_4bit(9, 8, 0.0),
        "water_a30.bin": generate_spheres_4bit(9, 8, 30.0),
        "water_a60.bin": generate_spheres_4bit(9, 8, 60.0),
        "hud_4bit.bin": generate_hud_4bit(),
        "fx_4bit.bin": generate_fx_4bit(),
        "roll_rot_lut.bin": generate_roll_rot_lut(),
        "palette.bin": generate_palette(),
        "palette_uw.bin": generate_palette_underwater(),
        "l2_palette.bin": generate_l2_palette(),
        "l2_palette_uw.bin": generate_l2_palette_underwater(),
        "unit_chord.bin": generate_unit_chord(),
        "inv_r16.bin": generate_inv_r16(),
        "voxel_slices.bin": generate_voxel_slices(),
        "radius_lut.bin": generate_radius_lut(),
        "sin_lut.bin": generate_sin_lut(),
        "inv_z_lut.bin": generate_inv_z_lut(),
        "fog_lut.bin": generate_fog_lut(),
        "canyon_pages.bin": generate_canyon_pages(),
    }

    for name, payload in outputs.items():
        path = os.path.join(OUT_DIR, name)
        with open(path, "wb") as f:
            f.write(payload)
        print(f"Wrote {name:18s} ({len(payload):7d} bytes) -> {path}")

    # Quick sanity check on active sphere count
    canyon = outputs["canyon_pages.bin"]
    active = sum(1 for i in range(0, len(canyon), 8) if canyon[i + 7] & 1)
    print(f"Canyon stats: {TOTAL_SLICES} slices across {CANYON_NUM_PAGES} x 8KB pages "
          f"(pages 32..{32 + CANYON_NUM_PAGES - 1}), {active} active spheres "
          f"(avg {active / TOTAL_SLICES:.2f}/slice).")


if __name__ == "__main__":
    main()
