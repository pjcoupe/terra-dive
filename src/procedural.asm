; ============================================================================
; procedural.asm - Seamless 3-Ring Half-Grid Seeded Heightfield (Z80N)
;
; Coordinates: B = hx (x >> 5), C = hz (z >> 5), where 1 unit = 32 world units.
;   - Ring 0 (S=32,  step=1): evaluates at every (hx, hz) + optional micro-detail
;                             controlled by smoothInterpOrCraggy (P key toggle!)
;   - Ring 1 (S=64,  step=2): evaluates at even (hx, hz)
;   - Ring 2 (S=128, step=4): evaluates at multiples of 4 (hx, hz)
;
; Because all 3 rings evaluate the exact same continuous trigonometric heightfield
; on (hx, hz), Ring 0 smoothly interpolates between Ring 1 cells with ZERO seams!
; ============================================================================

; ----------------------------------------------------------------------------
; proc_sample_cell
; Input:  B = hx (low 8 bits of x >> 5)
;         C = hz (low 8 bits of z >> 5)
;         (lod_ring) = 0 (super-close), 1 (mid), or 2 (far)
; Output: HL = signed 16-bit base ground height H_base
;         A  = number of stacked pyramid peak tiers above base (0..4)
; Clobbers: AF, DE, HL (preserves BC)
; ----------------------------------------------------------------------------
proc_sample_cell:
        ; --- Wave 1: Broad rolling hills (hx * 5 + hz * 3 + seed_lo) ---
        ld      d, b
        ld      e, 5
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 3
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

        ; --- Wave 2: Cross-axis rolling hills (hx * 3 - hz * 6 + seed_hi) ---
        ld      d, b
        ld      e, 3
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 6
        mul     d, e
        sub     e
        ld      hl, world_seed + 1
        add     a, (hl)
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)                 ; DE = -256..+256
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e                ; DE = h2 (-32..+32)
        ld      (proc_h2), de

        ; --- Wave 3: Deep Winding Valley Carver (hx * 6 + h1>>2 + seed) ---
        ld      d, b
        ld      e, 6
        mul     d, e
        ld      a, (proc_h1)
        sra     a
        sra     a
        add     a, e
        ld      hl, world_seed
        xor     (hl)
        inc     hl
        add     a, (hl)
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)
        bit     7, d
        jr      z, .t1_pos
        xor     a
        sub     e
        ld      e, a
        sbc     a, a
        sub     d
        ld      d, a
.t1_pos:
        srl     d : rr e
        srl     d : rr e                ; DE = 0..64 (0 = deep valley floor!)
        ld      (proc_t1), de

        ; --- Peak Envelope: Determines 0..4 stacked pyramid tiers ---
        ld      d, b
        ld      e, 9
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 5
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
        jr      nz, .zero_tiers
        ld      a, d
        or      a
        ld      a, 255
        jr      nz, .p1_ok
        ld      a, e
.p1_ok:
        push    af

        ld      d, b
        ld      e, 5
        mul     d, e
        ld      a, e
        ld      d, c
        ld      e, 10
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
        jr      nz, .zero_tiers_pop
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
        cp      80
        jr      c, .zero_tiers
        cp      128
        jr      c, .one_tier
        cp      168
        jr      c, .two_tiers
        cp      208
        jr      c, .three_tiers
        ld      a, 4
        jr      .save_tiers
.three_tiers:
        ld      a, 3
        jr      .save_tiers
.two_tiers:
        ld      a, 2
        jr      .save_tiers
.one_tier:
        ld      a, 1
        jr      .save_tiers
.zero_tiers_pop:
        pop     af
.zero_tiers:
        xor     a
.save_tiers:
        ld      (proc_peak_val), a

        ; Combine base ground height:
        ;   H_base = +16 + h1 (-64..+64) + h2 (-32..+32) + t1 (0..64)
        ld      hl, 16
        ld      de, (proc_t1)
        add     hl, de
        ld      de, (proc_h1)
        add     hl, de
        ld      de, (proc_h2)
        add     hl, de

        ; --- Ring 0 High-LOD Craggy Micro-Detail ---
        ;   Only applied on Ring 0 (super-close S=32) above sea level so water stays flat.
        ld      a, (lod_ring)
        or      a
        jr      nz, .done_detail        ; Ring 1 & 2 use pure smooth base height
        bit     7, h
        jr      nz, .done_detail        ; Submerged seabed stays smooth

        ; Craggy / Rocky detail:
        ;   High-frequency sine (hx * 53 - hz * 47) >> 4 (-16..+16)
        ;   + deterministic rock hash (-8..+7) -> (-24..+23 craggy rock bumps!)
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

        ; Add deterministic craggy hash (-8..+7)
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
        ld      a, (proc_peak_val)      ; Return A = peak tiers (0..4)
        ret
