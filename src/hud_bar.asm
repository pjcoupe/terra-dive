; ============================================================================
; hud_bar.asm - Clean 2-Row Bottom ULA HUD (Rows 22 & 23, ZERO hardware sprites)
;
; Layout (32 chars per row):
;   Row 22 ($50C0/$5AC0):   X:+0000   Y:+000    Z:+0000
;   Row 23 ($50E0/$5AE0):   YAW:+000  PIT:+000  ROL:+000
;
; YAW, PIT, and ROL are all displayed in signed -180..+180 degrees.
; Uses ZX Spectrum ROM 8x8 font at $3D00 (MMU1 = $FF) and U S L priority.
; ============================================================================

hud_bar_init:
        ; Set Rows 22-23 attributes ($5AC0..$5AFF) to opaque dark navy Paper 1 + white Ink 7
        ld      hl, $5AC0
        ld      de, $5AC1
        ld      bc, 63
        ld      (hl), %01001111
        ldir

        ; Print static template strings across Row 22 (E=0..31) and Row 23 (E=32..63)
        ld      hl, hud_template
        ld      e, 0
.init_loop:
        ld      a, (hl)
        or      a
        ret     z
        push    hl
        push    de
        call    hud_draw_char
        pop     de
        pop     hl
        inc     hl
        inc     e
        jr      .init_loop

hud_template:
        db " X:+0000 Y:+000 Z:+0000  FPS:00 "
        db "  YAW:+000  SPD:+00   ROL:+000  ", 0

; ----------------------------------------------------------------------------
; hud_bar_update
; Updates only X, Y, Z coordinates (Row 22) and YAW, PIT, ROL -180..+180 (Row 23)
; ----------------------------------------------------------------------------
hud_bar_update:
        ; Tint Rows 22-23 ink bright cyan when underwater, bright white above water
        ld      a, (is_underwater)
        or      a
        ld      a, %01001111
        jr      z, .set_attr
        ld      a, %01001101
.set_attr:
        ld      hl, $5AC0
        cp      (hl)
        jr      z, .attr_ok
        ld      de, $5AC1
        ld      bc, 63
        ld      (hl), a
        ldir
.attr_ok:

        ; === ROW 22:  X:+0000 Y:+000 Z:+0000  FPS:00  ===
        ; X (cols 3..7)
        ld      hl, (cam_x)
        ld      e, 3
        call    hud_draw_s16_4d

        ; Y / Altitude (cols 11..14)
        ld      hl, (cam_y)
        ld      e, 11
        call    hud_draw_s16_3d

        ; Z (cols 18..22)
        ld      hl, (cam_z)
        ld      e, 18
        call    hud_draw_s16_4d

        ; Live FPS (cols 29..30)
        ld      a, (cur_fps)
        cp      99
        jr      c, .fps_ok
        ld      a, 99
.fps_ok:
        ld      e, 29
        call    hud_draw_u8_2d

        ; === ROW 23:   YAW:+000  SPD:+00   ROL:+000   ===
        ; YAW -180..+180 (cols 6..9 -> E = 38..41)
        ld      a, (cam_yaw)
        ld      e, 32 + 6
        call    hud_draw_angle_s180

        ; Signed Speed -04..+40 (cols 16..18 -> E = 48..50)
        ld      a, (cam_speed)
        ld      e, 32 + 16
        call    hud_draw_s8_2d

        ; ROL -45..+45 (cols 26..29 -> E = 58..61)
        ld      a, (cam_roll)
        ld      e, 32 + 26
        call    hud_draw_angle_s180
        ret

; ----------------------------------------------------------------------------
; hud_draw_s8_2d: Draw signed 8-bit A (-99..+99) as sign + 2 digits at E
; ----------------------------------------------------------------------------
hud_draw_s8_2d:
        bit     7, a
        jr      nz, .s8_neg
        ld      c, '+'
        jr      .s8_emit
.s8_neg:
        ld      c, '-'
        neg
.s8_emit:
        push    af
        push    de
        ld      a, c
        call    hud_draw_char
        pop     de
        inc     e
        pop     af
        jp      hud_draw_u8_2d

; ----------------------------------------------------------------------------
; hud_draw_angle_s180
; Converts 8-bit angle A (0..255) to signed -180..+180 degrees and draws
; sign + 3 digits at offset E.
; ----------------------------------------------------------------------------
hud_draw_angle_s180:
        bit     7, a
        jr      nz, .ang_neg
        ld      c, '+'
        call    .u7_to_deg
        jr      .ang_emit
.ang_neg:
        ld      c, '-'
        neg
        cp      128
        jr      nz, .neg_scale
        ld      hl, 180
        jr      .ang_emit
.neg_scale:
        call    .u7_to_deg
.ang_emit:
        push    hl
        push    de
        ld      a, c
        call    hud_draw_char
        pop     de
        inc     e
        pop     hl
        jp      hud_draw_u16_3d

.u7_to_deg:
        push    de                      ; Preserve HUD column offset E!
        ld      d, a
        ld      e, 104
        mul     d, e
        ld      l, a
        ld      h, 0
        ld      a, d
        add     hl, a
        pop     de
        ret

; ----------------------------------------------------------------------------
; hud_draw_s16_3d: Draw signed 16-bit HL as sign + 3 digits (-999..+999) at E
; ----------------------------------------------------------------------------
hud_draw_s16_3d:
        bit     7, h
        jr      nz, .s3_neg
        ld      a, '+'
        jr      .s3_emit
.s3_neg:
        xor     a
        sub     l
        ld      l, a
        sbc     a, a
        sub     h
        ld      h, a
        ld      a, '-'
.s3_emit:
        push    hl
        push    de
        call    hud_draw_char
        pop     de
        inc     e
        pop     hl
        jp      hud_draw_u16_3d

; ----------------------------------------------------------------------------
; hud_draw_s16_4d: Draw signed 16-bit HL as sign + 4 digits (mod 10000) at E
; ----------------------------------------------------------------------------
hud_draw_s16_4d:
        bit     7, h
        jr      nz, .s4_neg
        ld      a, '+'
        jr      .s4_sign
.s4_neg:
        xor     a
        sub     l
        ld      l, a
        sbc     a, a
        sub     h
        ld      h, a
        ld      a, '-'
.s4_sign:
        push    hl
        push    de
        call    hud_draw_char
        pop     de
        inc     e
        pop     hl

        push    de
        ld      de, 10000
.mod10k:
        or      a
        sbc     hl, de
        jr      nc, .mod10k
        add     hl, de

        ld      b, 0
        ld      de, 1000
.thou:
        or      a
        sbc     hl, de
        jr      c, .thou_done
        inc     b
        jr      .thou
.thou_done:
        add     hl, de
        pop     de
        push    hl
        push    de
        ld      a, b
        add     a, '0'
        call    hud_draw_char
        pop     de
        inc     e
        pop     hl
        jp      hud_draw_u16_3d

; ----------------------------------------------------------------------------
; hud_draw_u8_2d: Draw unsigned A (0..99) as 2 decimal digits at offset E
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
        push    af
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
; hud_draw_u16_3d: Draw unsigned HL (0..999) as 3 decimal digits at offset E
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
        pop     de
        push    hl
        push    de
        ld      a, b
        add     a, '0'
        call    hud_draw_char
        pop     de
        inc     e
        pop     hl
        ld      a, l
        jp      hud_draw_u8_2d

; ----------------------------------------------------------------------------
; hud_draw_char: Draw 8x8 ROM glyph for ASCII A at ULA Rows 22-23
;   E = 0..31  -> Row 22 ($50C0 + E .. $57C0 + E)
;   E = 32..63 -> Row 23 ($50E0 + (E-32) .. $57E0 + (E-32))
; ----------------------------------------------------------------------------
hud_draw_char:
        sub     32
        ld      l, a
        ld      h, 0
        add     hl, hl
        add     hl, hl
        add     hl, hl
        ld      bc, $3D00
        add     hl, bc

        ld      a, e
        add     a, $C0
        ld      e, a
        ld      d, $50
        ld      b, 8
.glyph_row:
        ld      a, (hl)
        ld      (de), a
        inc     hl
        inc     d
        djnz    .glyph_row
        ret
