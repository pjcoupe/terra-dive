; ============================================================================
; copper.asm - Clean Solid Light Blue Sky (above water) & Underwater Backdrop
;
; Above Water (is_underwater == 0):
;   Solid, clean daylight light-blue sky via Fallback Colour ($4A) — NO stripes!
;
; Underwater (is_underwater == 1, cam_y < 0):
;   Clean 2-tone Snell's Window: luminous aquamarine overhead cutting off into
;   deep dark ocean teal below the horizon line.
; ============================================================================

copper_init:
        ld      a, $7F
        ld      (prev_copper_pitch), a
        ld      a, $FF
        ld      (prev_copper_uw), a
        jp      copper_update_horizon

copper_update_horizon:
        ld      a, (is_underwater)
        ld      hl, prev_copper_uw
        cp      (hl)
        jr      nz, .rebuild
        or      a
        ret     z
        ld      a, (cam_pitch)
        ld      hl, prev_copper_pitch
        cp      (hl)
        ret     z

.rebuild:
        ld      a, (is_underwater)
        ld      (prev_copper_uw), a
        ld      a, (cam_pitch)
        ld      (prev_copper_pitch), a

        ; Stop Copper and reset write address to 0
        nextreg NR_COPPER_CTRL, $00
        nextreg NR_COPPER_ADDR_LO, $00

        ld      a, (is_underwater)
        or      a
        jr      nz, .build_underwater

        ; --- Above water: solid clean light blue sky (RGB332: R=3, G=5, B=3) ---
        nextreg NR_FALLBACK_COL, (3 << 5) | (5 << 2) | 3
        ret                             ; Copper stays stopped -> pure solid light blue!

.build_underwater:
        ; --- Underwater: 3-band backdrop (Ocean Blue -> Deep Abyssal Blue -> Murky Seabed Brown) ---
        ; Line 0: unmistakable deep ocean blue overhead (clearly underwater!)
        nextreg NR_COPPER_DATA8, $80
        nextreg NR_COPPER_DATA8, $00
        nextreg NR_COPPER_DATA8, NR_FALLBACK_COL
        nextreg NR_COPPER_DATA8, (0 << 5) | (2 << 2) | 3

        ; Line 72: deeper abyssal ocean blue mid-water
        nextreg NR_COPPER_DATA8, $80
        nextreg NR_COPPER_DATA8, 72
        nextreg NR_COPPER_DATA8, NR_FALLBACK_COL
        nextreg NR_COPPER_DATA8, (0 << 5) | (1 << 2) | 2

        ; Line 128: murky dark seabed brown (lower screen blends with seabed!)
        nextreg NR_COPPER_DATA8, $80
        nextreg NR_COPPER_DATA8, 128
        nextreg NR_COPPER_DATA8, NR_FALLBACK_COL
        nextreg NR_COPPER_DATA8, (2 << 5) | (1 << 2) | 0

        ; Wait until next VBlank reset
        nextreg NR_COPPER_DATA8, $FF
        nextreg NR_COPPER_DATA8, $FF
        nextreg NR_COPPER_CTRL, %11000000
        ret
