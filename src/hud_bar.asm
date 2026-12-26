; ============================================================================
; hud_bar.asm - 32-column ULA Row 0 Telemetry Bar (uses ZERO hardware sprites!)
;
; Layout (exact 32 chars):
;   SP:14 TH:14 HD:000 PW:999 AL+120
;   01234567890123456789012345678901
;
; Uses ZX Spectrum ROM 8x8 font at $3D00 (MMU1 = $FF).
; ULA Layer Priority = U S L, with ULA Paper 0 = $E3 (transparent), so Row 0
; (Paper 1 = opaque dark navy) sits cleanly above all sprites and sky!
; ============================================================================

hud_bar_init:
        ; Set Row 0 attributes ($5800..$581F) to opaque dark navy Paper 1 + bright white Ink 7
        ld      hl, $5800
        ld      de, $5801
        ld      bc, 31
        ld      (hl), %01001111         ; Bright=1, Paper=1 (opaque), Ink=7 (white)
        ldir

        ; Print static template string across all 32 columns of Row 0
        ld      hl, hud_template
        ld      e, 0                    ; Column 0..31
.init_loop:
        ld      a, (hl)
        or      a
        ret     z
        push    hl
        push    de
        call    hud_draw_char           ; A = ASCII, E = col (0..31)
        pop     de
        pop     hl
        inc     hl
        inc     e
        jr      .init_loop

hud_template:
        db "SP:00 TH:00 HD:000 PW:999 AL+000", 0

; ----------------------------------------------------------------------------
; hud_bar_update
; Updates numeric fields on Row 0: SPD, THR, HDG (0..359), PWR (fuel), ALT.
; Also tints Row 0 ink bright cyan when underwater (cam_y < 0), white above water.
; ----------------------------------------------------------------------------
hud_bar_update:
        ; Tint Row 0 attribute (cyan ink when underwater, white when above water)
        ld      a, (is_underwater)
        or      a
        ld      a, %01001111            ; Bright white on dark blue (above water)
        jr      z, .set_attr
        ld      a, %01001101            ; Bright cyan on dark blue (underwater!)
.set_attr:
        ld      hl, $5800
        cp      (hl)
        jr      z, .attr_ok
        ld      de, $5801
        ld      bc, 31
        ld      (hl), a
        ldir
.attr_ok:

        ; 1. Speed (col 3..4, 2 digits: 00..44)
        ld      a, (cam_speed)
        ld      e, 3
        call    hud_draw_u8_2d

        ; 2. Throttle (col 9..10, 2 digits: 00..44)
        ld      a, (cam_throttle)
        ld      e, 9
        call    hud_draw_u8_2d

        ; 3. Heading in degrees 000..359 (col 15..17):
        ld      a, (cam_yaw)
        ld      d, a
        ld      e, 104
        mul     d, e
        ld      a, (cam_yaw)
        ld      l, a
        ld      h, 0
        ld      a, d
        add     hl, a
        ld      e, 15
        call    hud_draw_u16_3d

        ; 4. Power / Fuel (col 22..24, 2-byte ship_fuel >> 4 -> 000..999)
        ld      hl, (ship_fuel)
        srl     h : rr l
        srl     h : rr l
        srl     h : rr l
        srl     h : rr l
        ld      e, 22
        call    hud_draw_u16_3d

        ; 5. Signed Altitude cam_y (col 28 = '+'/'-', col 29..31 = 3 digits)
        ld      hl, (cam_y)
        bit     7, h
        jr      nz, .alt_neg
        ld      a, '+'
        jr      .alt_sign
.alt_neg:
        xor     a
        sub     l
        ld      l, a
        sbc     a, a
        sub     h
        ld      h, a
        ld      a, '-'
.alt_sign:
        push    hl
        ld      e, 28
        call    hud_draw_char
        pop     hl
        ld      e, 29
        call    hud_draw_u16_3d
        ret

; ----------------------------------------------------------------------------
; hud_draw_u8_2d: Draw unsigned A (0..99) as 2 decimal digits at column E
; ----------------------------------------------------------------------------
hud_draw_u8_2d:
        ld      b, 0
.tens:
        cp      10
        jr      c, .tens_done
        sub     10
        inc     b
        jr      .tens
.tens_done:
        push    af                      ; Save ones
        ld      a, b
        add     a, '0'
        push    de
        call    hud_draw_char
        pop     de
        inc     e
        pop     af
        add     a, '0'
        jp      hud_draw_char

; ----------------------------------------------------------------------------
; hud_draw_u16_3d: Draw unsigned HL (0..999) as 3 decimal digits at column E
; ----------------------------------------------------------------------------
hud_draw_u16_3d:
        ld      b, 0
        push    de
        ld      de, 100
.hund:
        or      a
        sbc     hl, de
        jr      c, .hund_done
        inc     b
        jr      .hund
.hund_done:
        add     hl, de
        pop     de                      ; E = col
        push    hl                      ; Save remainder (0..99)
        push    de
        ld      a, b
        add     a, '0'
        call    hud_draw_char
        pop     de
        inc     e
        pop     hl
        ld      a, l                    ; Remainder fits in 0..99
        jp      hud_draw_u8_2d

; ----------------------------------------------------------------------------
; hud_draw_char: Draw 8x8 ROM glyph for ASCII A at ULA Row 0, column E (0..31)
; ----------------------------------------------------------------------------
hud_draw_char:
        ; Glyph address = $3D00 + (A - 32) * 8
        sub     32
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      bc, $3D00
        add     hl, bc                  ; HL = glyph source in ROM

        ; ULA Row 0 destination: D = $40, E = column (0..31)
        ld      d, $40
        ld      b, 8
.glyph_row:
        ld      a, (hl)
        ld      (de), a
        inc     hl
        inc     d                       ; Next scanline in ULA character cell!
        djnz    .glyph_row
        ret
