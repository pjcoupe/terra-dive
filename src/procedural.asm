; ============================================================================
; procedural.asm - Terra-Dive Seeded 2D Heightfield + 3D Arches/Caves (Z80N)
;
; Features:
;   - Massive Alpine Mountain Massifs (16-bit sweeping massif rise up to +510
;     + 6 stacked pyramid summit tiers -> towering ~+750..+850 peaks!)
;   - Star Wars Podracing Canyons (deep narrow gorges, sheer +240 cliff walls,
;     meandering blue rivers at Y=0, occasional wall overhangs, rock pillars,
;     and fly-through natural rock arches / cave ceilings!)
;   - Deep Underwater Abyss (submerged trenches plunging down to ~-260m!)
;   - Craggy Perlin/noise micro-detail on Ring 0 & Ring 1
; ============================================================================

; ----------------------------------------------------------------------------
; proc_sample_cell
; Input:  B = hx (low 8 bits of x >> 5)
;         C = hz (low 8 bits of z >> 5)
;         (lod_ring) = 0 (close S=32), 1 (mid S=64), 2 (far S=128)
; Output: HL = signed 16-bit base ground height H_base (-260..+580)
;         A  = number of stacked pyramid peak tiers above base (0..6)
;         (proc_feat) = 0 (normal), 1 (wall overhang), 2 (rock pillar),
;                       3 (fly-through rock arch / cave ceiling overhead!)
; Clobbers: AF, DE, HL (preserves BC)
; ----------------------------------------------------------------------------
proc_sample_cell:
        xor     a
        ld      (proc_feat), a
        ld      (proc_peak_val), a
        ld      (proc_massif_lo), a
        ld      (proc_massif_hi), a

        ; --- Wave 1: Broad regional elevation (hx * 3 + hz * 2 + seed_lo) ---
        ;     -64..+64: shifts some canyons into deep ocean trenches and others into dry gorges
        ld      d, b
        ld      e, 3
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 2
        mul     d, e
        add     a, e
        ld      hl, world_seed
        add     a, (hl)
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)                 ; DE = -256..+256
        sra     d : rr e
        sra     d : rr e                ; DE = h1 (-64..+64)
        ld      (proc_h1), de

        ; --- Wave 2: Meandering Podracing Canyon & Deep River/Abyss Carver ---
        ;     meander = sin(hz * 3 + seed_lo) >> 2  (-64..+64 smooth S-bends!)
        ld      d, c
        ld      e, 3
        mul     d, e
        ld      a, e
        ld      hl, world_seed
        add     a, (hl)
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)
        sra     d : rr e
        sra     d : rr e                ; E = meander (-64..+64)

        ;     river_ang = (hx * 5 + meander + seed_hi) & $FF
        ld      a, e
        ld      d, b
        ld      e, 5
        mul     d, e
        add     a, e
        ld      hl, world_seed + 1
        add     a, (hl)
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)                 ; DE = -256..+256
        bit     7, d
        jr      z, .riv_pos
        xor     a
        sub     e
        ld      e, a
        sbc     a, a
        sub     d
        ld      d, a
.riv_pos:
        ld      a, d
        or      a
        ld      a, 255
        jr      nz, .riv_a_ok
        ld      a, e
.riv_a_ok:
        ld      (proc_river_abs), a

        ; Piece-wise steep Podracing canyon & deep abyss profile:
        ;   0..35   (narrow gorge / deep underwater trench): plunges to -180..-20!
        ;   36..115 (sheer canyon cliffs): shoots up x3 from 0 to +240!
        ;   116..255(highlands & alpine plateau): +200..+245
        cp      36
        jr      c, .in_river_bed
        cp      116
        jr      c, .on_canyon_wall
        ; Highland plateau: 204 + ((river_abs - 116) >> 2)  (204..238)
        sub     116
        srl     a
        srl     a
        add     a, 204
        ld      l, a
        ld      h, 0
        jr      .canyon_h_done

.in_river_bed:
        ; Deep canyon floor / underwater abyss:
        ;   (river_abs - 36) * 4 = -144..-4 (with h1=-64 -> plunges down to -240m abyss!!)
        sub     36                      ; negative (-36..-1)
        ld      l, a
        rla
        sbc     a, a
        ld      h, a                    ; sign-extend HL
        add     hl, hl                  ; * 2
        add     hl, hl                  ; * 4 (-144..-4)
        jr      .canyon_h_done

.on_canyon_wall:
        ; Sheer narrow canyon cliff wall: (river_abs - 36) * 3 -> 0..+237!
        sub     36
        ld      l, a
        ld      h, 0
        ld      e, l
        ld      d, h
        add     hl, hl                  ; * 2
        add     hl, de                  ; * 3 (sheer podracing canyon cliffs!)

.canyon_h_done:
        ld      (proc_t1), hl

        ; --- Wave 3: Cross-valley undulations (hx * 4 - hz * 7 + seed_hi) ---
        ld      d, b
        ld      e, 4
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 7
        mul     d, e
        sub     e
        ld      hl, world_seed + 1
        add     a, (hl)
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e                ; -32..+32
        ld      (proc_h2), de

        ; --- Branch: Inside narrow canyon/river (< 52) vs Highlands (>= 52) ---
        ld      a, (proc_river_abs)
        cp      52
        jp      c, .canyon_floor_features

        ; --- Massive Alpine Mountain Massif + 0..6 Stacked Summit Tiers ---
        ;     Broad crossed waves (wavelength ~40 cells) so entire mountain massifs
        ;     sweep smoothly up by +0..+380 in 16-bit, crowned by 6 stacked summit tiers!
        ld      d, b
        ld      e, 6
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 4
        mul     d, e
        add     a, e
        ld      hl, world_seed
        xor     (hl)
        add     a, $5A
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)
        bit     7, d
        jr      nz, .no_massif
        ld      a, d
        or      a
        ld      a, 255
        jr      nz, .p1_ok
        ld      a, e
.p1_ok:
        push    af

        ld      d, b
        ld      e, 4
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 7
        mul     d, e
        sub     e
        ld      hl, world_seed + 1
        xor     (hl)
        add     a, $A5
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)
        bit     7, d
        jr      nz, .no_massif_pop
        ld      a, d
        or      a
        ld      a, 255
        jr      nz, .p2_ok
        ld      a, e
.p2_ok:
        ld      e, a
        pop     af
        ld      d, a
        mul     d, e                    ; D = peak_val (0..255)
        ld      a, d

        ; Sweeping 16-bit massif rise = peak_val + (peak_val >> 1)  (0..+382!)
        ld      l, a
        ld      h, 0
        ld      e, a
        srl     e
        ld      d, 0
        add     hl, de
        ld      (proc_massif_lo), hl

        ; Map peak_val (0..255) -> 0..6 stacked pyramid summit tiers:
        cp      48
        jr      c, .check_overhang_feat
        cp      84
        jr      c, .t_1
        cp      120
        jr      c, .t_2
        cp      156
        jr      c, .t_3
        cp      192
        jr      c, .t_4
        cp      224
        jr      c, .t_5
        ld      a, 6                    ; Gigantic 6-tier alpine summit (~+800!)
        jr      .save_tiers
.t_5:   ld      a, 5 : jr .save_tiers
.t_4:   ld      a, 4 : jr .save_tiers
.t_3:   ld      a, 3 : jr .save_tiers
.t_2:   ld      a, 2 : jr .save_tiers
.t_1:   ld      a, 1
.save_tiers:
        ld      (proc_peak_val), a
        jr      .check_overhang_feat

.no_massif_pop:
        pop     af
.no_massif:

.check_overhang_feat:
        ; Occasional canyon-wall OVERHANG (proc_feat = 1) on steep walls (52..116)
        ld      a, (proc_river_abs)
        cp      116
        jr      nc, .combine_base
        ld      d, b
        ld      e, 29
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 53
        mul     d, e
        xor     e
        ld      hl, world_seed
        xor     (hl)
        and     7
        jr      nz, .combine_base
        ld      a, 1                    ; Feature 1 = canyon wall overhang!
        ld      (proc_feat), a
        jr      .combine_base

.canyon_floor_features:
        ; Inside narrow canyon / river / underwater trench (river_abs < 52):
        ; 1. Check for occasional FLY-THROUGH NATURAL ROCK ARCH / CAVE CEILING (proc_feat = 3)!
        ;    Spawns along periodic stretches of the canyon/trench ((hz + seed_lo) & 31 in 12..17)
        ld      a, (world_seed)
        add     a, c
        and     31
        cp      12
        jr      c, .try_pillar
        cp      18
        jr      nc, .try_pillar
        ld      a, 3                    ; Feature 3 = fly-through rock arch / cave ceiling!
        ld      (proc_feat), a
        jr      .combine_base

.try_pillar:
        ; 2. Check for occasional PROTRUDING ROCK PILLAR / SEA STACK (proc_feat = 2)!
        ld      a, b
        or      c
        and     1
        jr      nz, .combine_base
        ld      d, b
        ld      e, 43
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 67
        mul     d, e
        xor     e
        ld      hl, world_seed + 1
        xor     (hl)
        and     15
        jr      nz, .combine_base
        ld      a, 2                    ; Feature 2 = protruding rock pillar!
        ld      (proc_feat), a

.combine_base:
        ; H_base = proc_t1 (-144..+238) + h1 (-64..+64) + h2 (-32..+32) + massif (0..+382)
        ;   Deep underwater abyss:   down to ~ -240m!
        ;   Meandering river canyon: floor -60..0 (blue river), sheer walls +200..+240!
        ;   Alpine mountain massifs: sweeping up to ~ +580 (+254 stacked tiers -> ~ +830!)
        ld      hl, (proc_t1)
        ld      de, (proc_h1)
        add     hl, de
        ld      de, (proc_h2)
        add     hl, de
        ld      de, (proc_massif_lo)
        add     hl, de

        ; --- Ring 0 & Ring 1 High-LOD Craggy Perlin/Noise Micro-Detail ---
        ld      a, (lod_ring)
        cp      2
        jr      nc, .done_detail
        bit     7, h
        jr      nz, .done_detail

        push    hl
        ld      d, b
        ld      e, 53
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 47
        mul     d, e
        sub     e
        ld      hl, world_seed + 1
        add     a, (hl)
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e                ; -16..+16
        pop     hl
        add     hl, de

        ld      d, b
        ld      e, 37
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 73
        mul     d, e
        xor     e
        ld      de, (world_seed)
        xor     e
        and     15
        sub     8
        ld      e, a
        rla
        sbc     a, a
        ld      d, a
        add     hl, de

.done_detail:
        ld      a, (proc_peak_val)      ; Return A = peak tiers (0..6)
        ret
