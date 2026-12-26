; ============================================================================
; sprites.asm - Sprite pattern/palette init, RADIUS_TO_SPRITE expansion,
;               cockpit HUD builder (slots 120..127), and VBlank burst upload
; ============================================================================

; ----------------------------------------------------------------------------
; sprites_init
; Uploads spheres_4bit.bin (2 KB) + hud_4bit.bin (512 B) to sprite pattern RAM,
; uploads 256-entry RGB333 palette.bin to Sprites First Palette,
; builds derived RAD_ATTR3/ATTR4/OFFSET tables from RADIUS_TO_SPRITE,
; and enables hardware sprites.
; ----------------------------------------------------------------------------
sprites_init:
        ; 1a. Upload patterns 0..63 (8,192 B = 32 x 256 B) from Startup Page A (Page 16)
        nextreg NR_MMU4, PAGE_STARTUP_ASSETS

        ld      bc, PORT_SPRITE_SLOT
        xor     a
        out     (c), a

        ld      hl, $8000
        ld      e, 32                   ; 32 x 256 = 8,192 bytes (slots 0..63)
        ld      c, PORT_SPRITE_PAT
.pat_block_a:
        ld      b, 0
        otir
        dec     e
        jr      nz, .pat_block_a

        ; 1b. Upload patterns 64..101 (4,864 B = 19 x 256 B) + palettes from Startup Page B (Page 17)
        nextreg NR_MMU4, PAGE_STARTUP_B

        ld      hl, $8000
        ld      e, 19                   ; 19 x 256 = 4,864 bytes (slots 64..101)
        ld      c, PORT_SPRITE_PAT
.pat_block_b:
        ld      b, 0
        otir
        dec     e
        jr      nz, .pat_block_b

        ; 2. Upload Above-Water RGB333 sprite palette (512 bytes) -> Sprite Palette 0
        ;    Select Sprites First Palette (%00100000 = $20), auto-increment on (bit 7 = 0)
        nextreg NR_PAL_CTRL, %00100000
        nextreg NR_PAL_INDEX, 0

        ld      hl, ASSET_PALETTE
        ld      bc, 512
.pal_loop:
        ld      a, (hl)
        nextreg NR_PAL_VAL9, a
        inc     hl
        dec     bc
        ld      a, b
        or      c
        jr      nz, .pal_loop

        ; 2b. Upload Underwater RGB333 sprite palette (512 bytes) -> Sprite Palette 1
        ;     Select Sprites Second Palette (%01100000 = $60), auto-increment on
        nextreg NR_PAL_CTRL, %01100000
        nextreg NR_PAL_INDEX, 0

        ld      hl, ASSET_PALETTE_UW
        ld      bc, 512
.pal_uw_loop:
        ld      a, (hl)
        nextreg NR_PAL_VAL9, a
        inc     hl
        dec     bc
        ld      a, b
        or      c
        jr      nz, .pal_uw_loop

        ; 2c. Set ULA Palette 0 entry 16 (Paper 0 / Border 0) = $E3 (transparent!)
        ;     so transparent ULA reveals Sprites + Copper Fallback Colour ($4A),
        ;     while Row 0 (Paper 1 = opaque dark navy) sits cleanly ABOVE sprites!
        nextreg NR_PAL_CTRL, %00000000  ; ULA First Palette, active Sprite Palette 0
        nextreg NR_PAL_INDEX, 16        ; Paper 0 / Border 0
        nextreg NR_PAL_VAL9, $E3
        nextreg NR_PAL_VAL9, $01        ; Full 9-bit $E3 transparency match
        ; Make Paper 1 (index 17) a crisp dark navy for the Row 0 HUD bar
        nextreg NR_PAL_INDEX, 17
        nextreg NR_PAL_VAL9, (0 << 5) | (0 << 2) | 1
        nextreg NR_PAL_VAL9, 0

        ; 3. Configure sprite transparency & layers
        ;    4-bit sprites use lower nibble of NextReg $4B -> 0 = transparent
        nextreg NR_SPRITE_TRANSP, $00

        ;    Enable sprites (bit 0=1), visible over border (bit 1=1),
        ;    layer priority U S L (bits 4-2 = 100 -> ULA Row 0 bar over Sprites!),
        ;    sprite 127 on top (bit 6 = 0)
        nextreg NR_SPRITE_LAYERS, %00010011

        ; 4. Build fast derived lookup tables from RADIUS_TO_SPRITE[0..128]
        ;    RADIUS_TO_SPRITE entry: [pattern, x_scale, y_scale, center_offset_px]
        ld      ix, RADIUS_TO_SPRITE
        ld      hl, RAD_ATTR3_LUT
        ld      de, RAD_ATTR4_LUT
        ld      bc, 129                 ; 0..128 inclusive
        ld      a, 0
        ld      (tmp_rad_idx), a
.rad_loop:
        ; Attr 3 = $C0 | (pattern >> 1)   (V=1, E=1, N5..N0 = pat>>1)
        ld      a, (ix+0)               ; pattern (0..15)
        srl     a
        or      $C0
        ld      (hl), a
        inc     hl

        ; Attr 4 base = $80 | ((pattern & 1) << 6) | (sx << 3) | (sy << 1)
        ld      a, (ix+0)
        and     1
        rrca
        rrca                            ; bit 0 -> bit 6 (N6)
        or      $80                     ; H = 1 (4-bit mode)
        push    bc
        ld      b, a
        ld      a, (ix+1)               ; x_scale (0..3)
        and     3
        rlca
        rlca
        rlca                            ; bits 4-3
        or      b
        ld      b, a
        ld      a, (ix+2)               ; y_scale (0..3)
        and     3
        rlca                            ; bits 2-1
        or      b
        ld      (de), a
        inc     de

        ; Copy center_offset_px into RAD_OFFSET_LUT
        push    hl
        ld      a, (tmp_rad_idx)
        ld      l, a
        ld      h, high RAD_OFFSET_LUT
        ld      a, (ix+3)
        ld      (hl), a
        ld      a, (tmp_rad_idx)
        inc     a
        ld      (tmp_rad_idx), a
        pop     hl
        pop     bc

        ; Advance IX by 4 bytes
        inc     ix
        inc     ix
        inc     ix
        inc     ix
        dec     bc
        ld      a, b
        or      c
        jr      nz, .rad_loop

        ; 5. Clear SPRITE_BUF to all hidden 5-byte sprites (Attr3 = $40)
        ld      hl, SPRITE_BUF
        ld      b, 128
.clr_loop:
        xor     a
        ld      (hl), a                 ; Attr 0
        inc     hl
        ld      (hl), a                 ; Attr 1
        inc     hl
        ld      (hl), a                 ; Attr 2
        inc     hl
        ld      (hl), $40               ; Attr 3: V=0 (hidden), E=1 (5-byte slot)
        inc     hl
        ld      (hl), a                 ; Attr 4
        inc     hl
        djnz    .clr_loop

        ; Upload blank sprite table immediately
        call    sprites_upload_all
        ret

; ----------------------------------------------------------------------------
; sprites_build_hud
; Populates hardware sprite slots 120..127 (8 slots) in SPRITE_BUF:
;   Slot 120: Center cockpit reticle (2x scale)
;   Slot 121: Artificial horizon left wing (rotates with cam_roll)
;   Slot 122: Artificial horizon right wing (rotates with cam_roll)
;   Slot 123: Outer horizon left pip (rotates with cam_roll)
;   Slot 124: Outer horizon right pip (rotates with cam_roll)
;   Slot 125: Altitude indicator (left HUD rail)
;   Slot 126: Throttle / speed indicator (right HUD rail)
;   Slot 127: Pitch / nose chevron above center reticle
; ----------------------------------------------------------------------------
sprites_build_hud:
        ld      ix, SPRITE_BUF + (120 * 5)

        ; --- Slot 120: Center reticle (2x scale = 32x32, centered at 160,128 -> 144,112) ---
        ld      (ix+0), SCREEN_CX - 16
        ld      (ix+1), SCREEN_CY - 16
        ld      (ix+2), $00             ; palette row 0, X_msb = 0
        ld      (ix+3), $C0 | (PAT_HUD_RETICLE >> 1)
        ld      (ix+4), $80 | ((PAT_HUD_RETICLE & 1) << 6) | %00001010  ; 2x X, 2x Y, Y_msb=0

        ; Compute rotated horizon offsets from (cos(roll), sin(roll))
        ; Inner wings at radius 40 px: dx = (cos * 40) >> 8, dy = (sin * 40) >> 8
        ld      hl, 40
        ld      a, (roll_cos_lo)
        ld      c, a
        ld      a, (roll_cos_flags)
        ld      b, a
        call    mul_s16_trig            ; HL = inner_dx
        ld      (hud_dx), hl

        ld      hl, 40
        ld      a, (roll_sin_lo)
        ld      c, a
        ld      a, (roll_sin_flags)
        ld      b, a
        call    mul_s16_trig            ; HL = inner_dy
        ld      (hud_dy), hl

        ; Compute artificial horizon center Y = SCREEN_CY - 8 + (cam_pitch * 2)
        ld      a, (cam_pitch)
        add     a, a
        ld      l, a
        rla
        sbc     a, a
        ld      h, a
        ld      de, SCREEN_CY - 8
        add     hl, de
        ld      (hud_hy), hl

        ; --- Slot 121: Left horizon wing at (160 - dx - 8, hud_hy + dy) ---
        ld      hl, SCREEN_CX - 8
        ld      de, (hud_dx)
        or      a
        sbc     hl, de
        ld      (ix+5), l
        ld      a, h
        and     1
        ld      (ix+7), a

        ld      hl, (hud_hy)
        ld      de, (hud_dy)
        add     hl, de
        ld      (ix+6), l
        ld      a, h
        and     1
        or      $80 | ((PAT_HUD_HORIZON & 1) << 6)
        ld      (ix+9), a
        ld      (ix+8), $C0 | (PAT_HUD_HORIZON >> 1)

        ; --- Slot 122: Right horizon wing at (160 + dx - 8, hud_hy - dy) ---
        ld      hl, SCREEN_CX - 8
        ld      de, (hud_dx)
        add     hl, de
        ld      (ix+10), l
        ld      a, h
        and     1
        ld      (ix+12), a

        ld      hl, (hud_hy)
        ld      de, (hud_dy)
        or      a
        sbc     hl, de
        ld      (ix+11), l
        ld      a, h
        and     1
        or      $80 | ((PAT_HUD_HORIZON & 1) << 6)
        ld      (ix+14), a
        ld      (ix+13), $C0 | (PAT_HUD_HORIZON >> 1)

        ; Outer horizon ticks at 2x offset (radius 80 px)
        ld      hl, (hud_dx)
        add     hl, hl
        ld      (hud_dx), hl
        ld      hl, (hud_dy)
        add     hl, hl
        ld      (hud_dy), hl

        ; --- Slot 123: Outer left horizon pip ---
        ld      hl, SCREEN_CX - 8
        ld      de, (hud_dx)
        or      a
        sbc     hl, de
        ld      (ix+15), l
        ld      a, h
        and     1
        ld      (ix+17), a

        ld      hl, (hud_hy)
        ld      de, (hud_dy)
        add     hl, de
        ld      (ix+16), l
        ld      a, h
        and     1
        or      $80 | ((PAT_HUD_SPEED & 1) << 6)
        ld      (ix+19), a
        ld      (ix+18), $C0 | (PAT_HUD_SPEED >> 1)

        ; --- Slot 124: Outer right horizon pip ---
        ld      hl, SCREEN_CX - 8
        ld      de, (hud_dx)
        add     hl, de
        ld      (ix+20), l
        ld      a, h
        and     1
        ld      (ix+22), a

        ld      hl, (hud_hy)
        ld      de, (hud_dy)
        or      a
        sbc     hl, de
        ld      (ix+21), l
        ld      a, h
        and     1
        or      $80 | ((PAT_HUD_SPEED & 1) << 6)
        ld      (ix+24), a
        ld      (ix+23), $C0 | (PAT_HUD_SPEED >> 1)

        ; --- Slot 125: Altitude pip (left rail X = 40, Y = 156 - (cam_y >> 3)) ---
        ld      (ix+25), 40
        ld      hl, (cam_y)
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        ld      a, 156
        sub     l
        ld      (ix+26), a
        ld      (ix+27), $00
        ld      (ix+28), $C0 | (PAT_HUD_SPEED >> 1)
        ld      (ix+29), $80 | ((PAT_HUD_SPEED & 1) << 6)

        ; --- Slot 126: Speed / throttle pip (right rail X = 264, Y = 200 - cam_speed*3) ---
        ld      (ix+30), low 264
        ld      a, (cam_speed)
        ld      b, a
        add     a, a
        add     a, b            ; cam_speed * 3
        ld      b, a
        ld      a, 200
        sub     b
        ld      (ix+31), a
        ld      (ix+32), high 264       ; X_msb = 1 (264 > 255)
        ld      (ix+33), $C0 | (PAT_HUD_SPEED >> 1)
        ld      (ix+34), $80 | ((PAT_HUD_SPEED & 1) << 6)

        ; --- Slot 127: Nose chevron above center reticle ---
        ld      (ix+35), SCREEN_CX - 8
        ld      (ix+36), SCREEN_CY - 28
        ld      (ix+37), $00
        ld      (ix+38), $C0 | (PAT_HUD_CHEVRON >> 1)
        ld      (ix+39), $80 | ((PAT_HUD_CHEVRON & 1) << 6)
        ret

; ----------------------------------------------------------------------------
; sprites_upload_all
; Streams all 128 sprites (640 bytes) from SPRITE_BUF to port $57 via Next DMA
; ($6B) at 2 T-states/byte (~10x faster than OTIR!).
; ----------------------------------------------------------------------------
sprites_upload_all:
        ld      bc, PORT_SPRITE_SLOT
        xor     a
        out     (c), a                  ; Select sprite slot 0

        ld      hl, spr_dma_prog
        ld      b, spr_dma_prog_end - spr_dma_prog
        ld      c, PORT_DMA
        otir
        ret

spr_dma_prog:
        db      %10000011               ; WR6: Disable DMA
        db      %01111101               ; WR0: A->B, Port A start + length
        dw      SPRITE_BUF              ; Source: 640-byte staged sprite buffer
        dw      640                     ; Length: 128 sprites x 5 bytes
        db      %00010100               ; WR1: Port A = memory, INCREMENT
        db      %00101000               ; WR2: Port B = I/O, FIXED address
        db      %10101101               ; WR4: Continuous, Port B start
        dw      PORT_SPRITE_ATTR        ; Dest: I/O port $0057
        db      %10000010               ; WR5: Stop on end of block
        db      %11001111               ; WR6: Load
        db      %10000111               ; WR6: Enable DMA
spr_dma_prog_end:
