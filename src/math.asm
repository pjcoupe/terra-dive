; ============================================================================
; math.asm - Fixed-point math helpers using Z80N MUL D,E
; ============================================================================

; ----------------------------------------------------------------------------
; math_load_camera_trig
; Precomputes sin/cos magnitude + sign flags for cam_roll, cam_yaw, and cam_pitch
; once per frame so the inner sphere loop avoids repeated trig table lookups.
; ----------------------------------------------------------------------------
math_load_camera_trig:
        ; --- Roll (0..255 full 360-deg) ---
        ld      a, (cam_roll)
        call    load_angle_trig
        ld      a, c
        ld      (roll_sin_lo), a
        ld      a, b
        ld      (roll_sin_flags), a
        ld      a, e
        ld      (roll_cos_lo), a
        ld      a, d
        ld      (roll_cos_flags), a

        ; --- Yaw (signed byte -40..+40) ---
        ld      a, (cam_yaw)
        call    load_angle_trig
        ld      a, c
        ld      (yaw_sin_lo), a
        ld      a, b
        ld      (yaw_sin_flags), a
        ld      a, e
        ld      (yaw_cos_lo), a
        ld      a, d
        ld      (yaw_cos_flags), a

        ; --- Pitch (signed byte -32..+32) ---
        ld      a, (cam_pitch)
        call    load_angle_trig
        ld      a, c
        ld      (pitch_sin_lo), a
        ld      a, b
        ld      (pitch_sin_flags), a
        ld      a, e
        ld      (pitch_cos_lo), a
        ld      a, d
        ld      (pitch_cos_flags), a
        ret

; ----------------------------------------------------------------------------
; load_angle_trig
; Input:  A = angle (0..255, two's complement signed works seamlessly)
; Output: C = sin_mag_lo, B = sin_flags
;         E = cos_mag_lo, D = cos_flags
; ----------------------------------------------------------------------------
load_angle_trig:
        push    af
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)
        call    split_signed_88         ; A = sin_lo, B = sin_flags
        ld      c, a
        pop     af

        push    bc                      ; Save sin (B=flags, C=lo)
        add     a, 64                   ; cos(a) = sin((a + 64) & $FF)
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)
        call    split_signed_88         ; A = cos_lo, B = cos_flags
        ld      e, a
        ld      d, b                    ; DE = cos (D=flags, E=lo)
        pop     bc                      ; BC = sin (B=flags, C=lo)
        ret

; ----------------------------------------------------------------------------
; split_signed_88
; Input:  DE = signed 8.8 value in [-256, +256]
; Output: A  = magnitude low byte (0..255)
;         B  = flags: bit 7 = 1 if negative, bit 0 = 1 if |DE| == 256 (unity)
; ----------------------------------------------------------------------------
split_signed_88:
        ld      b, 0
        bit     7, d
        jr      z, .pos
        ; Negate DE
        ld      b, $80
        xor     a
        sub     e
        ld      e, a
        sbc     a, a
        sub     d
        ld      d, a
.pos:
        ; Check if |DE| == 256 (D == 1, E == 0)
        ld      a, d
        or      a
        jr      z, .frac
        set     0, b            ; Exact unity (1.0)
        xor     a
        ret
.frac:
        ld      a, e            ; Magnitude 0..255
        ret

; ----------------------------------------------------------------------------
; mul_s16_trig
; Multiplies signed 16-bit HL by signed 8.8 trig factor (C = mag_lo, B = flags).
;   flags bit 7 = trig negative
;   flags bit 0 = trig is exact 1.0 (256)
; Output: HL = signed 16-bit floor((HL * trig) / 256)
; Clobbers: AF, BC, DE, HL
; ----------------------------------------------------------------------------
mul_s16_trig:
        ; Determine result sign in A bit 7, and take |HL|
        ld      a, h
        xor     b
        and     $80             ; A = result sign ($00 or $80)
        push    af              ; Save result sign

        bit     7, h
        jr      z, .hl_pos
        ; HL = -HL
        xor     a
        sub     l
        ld      l, a
        sbc     a, a
        sub     h
        ld      h, a
.hl_pos:
        ; Check unity flag (B bit 0)
        bit     0, b
        jr      nz, .apply_sign ; |HL| * 1.0 = |HL|

        ; Check zero trig (C == 0)
        ld      a, c
        or      a
        jr      nz, .do_mul
        ld      hl, 0
        pop     af
        ret

.do_mul:
        ; Compute (HL * C) >> 8 = (H * C) + ((L * C) >> 8)
        ld      d, l
        ld      e, c
        mul     d, e            ; D = (L * C) >> 8
        ld      a, d            ; Save carry-in byte in A

        ld      d, h
        ld      e, c
        mul     d, e            ; DE = H * C
        add     de, a           ; Z80N: DE += A (unsigned 8-bit)
        ex      de, hl          ; HL = |result|

.apply_sign:
        pop     af              ; Restore result sign ($00 or $80)
        or      a
        ret     z               ; Positive -> done
        ; Negate HL
        xor     a
        sub     l
        ld      l, a
        sbc     a, a
        sub     h
        ld      h, a
        ret

; ----------------------------------------------------------------------------
; mul_s16_u88
; Multiplies signed 16-bit HL by unsigned 8.8 fixed-point BC (B = int, C = frac).
; Used for perspective projection: (rx * inv_z) >> 8 and (ry * inv_z) >> 8.
; Output: HL = signed 16-bit (HL * BC) >> 8
; Clobbers: AF, DE, HL (preserves BC)
; ----------------------------------------------------------------------------
mul_s16_u88:
        ld      a, h
        and     $80
        push    af              ; Save sign of HL

        bit     7, h
        jr      z, .pos
        xor     a
        sub     l
        ld      l, a
        sbc     a, a
        sub     h
        ld      h, a
.pos:
        ; (HL * C) >> 8 = (H * C) + ((L * C) >> 8)
        ld      d, l
        ld      e, c
        mul     d, e            ; D = (L * C) >> 8
        ld      a, d

        ld      d, h
        ld      e, c
        mul     d, e            ; DE = H * C
        add     de, a           ; DE = (HL * C) >> 8

        ; If B != 0 (near depth where inv_z >= 1.0), add |HL| * B via Z80N MUL D,E!
        ld      a, b
        or      a
        jr      z, .no_int
        push    de                      ; Save fractional result (HL * C) >> 8
        ; Compute |HL| * B = ((H * B) << 8) + (L * B)
        ld      d, l
        ld      e, b
        mul     d, e                    ; DE = L * B
        ld      a, d                    ; Save high byte of L * B
        ld      d, h
        ld      h, e                    ; H_tmp = low byte of L * B
        ld      e, b
        mul     d, e                    ; E = low byte of H * B
        add     a, e                    ; A = high byte of |HL| * B
        ld      l, h                    ; L = low byte of |HL| * B
        ld      h, a                    ; HL = |HL| * B
        pop     de                      ; DE = (HL * C) >> 8
        add     hl, de                  ; HL = total |result|
        jr      .done_mag
.no_int:
        ex      de, hl                  ; HL = |result|
.done_mag:
        pop     af
        or      a
        ret     z
        ; Negate HL
        xor     a
        sub     l
        ld      l, a
        sbc     a, a
        sub     h
        ld      h, a
        ret

; ----------------------------------------------------------------------------
; mul_u8_u88_clamp128
; Multiplies unsigned 8-bit A (world_radius) by unsigned 8.8 BC (inv_z).
; Output: A = clamp((A * BC) >> 8, 1, 128)
; Clobbers: DE, HL (preserves BC)
; ----------------------------------------------------------------------------
mul_u8_u88_clamp128:
        ld      h, a            ; Save world_radius in H
        ld      d, a
        ld      e, c
        mul     d, e            ; D = (radius * inv_z_lo) >> 8
        ld      l, d            ; L = fractional contribution

        ld      a, b
        or      a
        jr      z, .check_clamp
        ld      d, h
        ld      e, b
        mul     d, e            ; DE = radius * inv_z_hi
        ld      a, d
        or      a
        jr      nz, .clamp_max  ; >= 256 -> clamp to 128
        ld      a, e
        add     a, l
        jr      c, .clamp_max
        jr      .check_range

.check_clamp:
        ld      a, l
.check_range:
        or      a
        jr      nz, .not_zero
        ld      a, 1            ; Clamp minimum to 1 px
        ret
.not_zero:
        cp      129
        ret     c               ; 1..128 -> ok
.clamp_max:
        ld      a, 128
        ret
