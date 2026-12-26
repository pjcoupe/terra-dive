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
        ; Above water is solid light blue — no need to rebuild on pitch change!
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
        ; --- Underwater: clean 2-tone Snell's Window (aquamarine top / deep teal below) ---
        ld      a, (cam_pitch)
        add     a, a
        add     a, 72                   ; Critical angle cutoff slightly above horizon
        cp      190
        jr      c, .uw_line_ok
        ld      a, 190
.uw_line_ok:
        ld      e, a

        ; Line 0: luminous aquamarine overhead (Snell's window)
        nextreg NR_COPPER_DATA8, $80
        nextreg NR_COPPER_DATA8, $00
        nextreg NR_COPPER_DATA8, NR_FALLBACK_COL
        nextreg NR_COPPER_DATA8, (1 << 5) | (5 << 2) | 3

        ; Below critical angle: deep dark ocean teal (total internal reflection)
        nextreg NR_COPPER_DATA8, $80
        ld      a, e
        nextreg NR_COPPER_DATA8, a
        nextreg NR_COPPER_DATA8, NR_FALLBACK_COL
        nextreg NR_COPPER_DATA8, (0 << 5) | (2 << 2) | 2

        ; Wait until next VBlank reset
        nextreg NR_COPPER_DATA8, $FF
        nextreg NR_COPPER_DATA8, $FF
        nextreg NR_COPPER_CTRL, %11000000
        ret
