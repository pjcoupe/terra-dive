; ============================================================================
; input.asm - 360-degree flight controls (QWERTY + Kempston) & heading physics
;
; Controls:
;   R / Kempston Fire  : Throttle up   (cam_speed +)
;   F                  : Throttle down (cam_speed -)
;   W / Kempston Up    : Pitch down    (nose down, cam_pitch -, dive)
;   S / Kempston Down  : Pitch up      (nose up,   cam_pitch +, climb)
;   A / Kempston Left  : Bank left     (360-deg roll left,  holds angle)
;   D / Kempston Right : Bank right    (360-deg roll right, holds angle)
;   Q                  : Yaw left      (full 360-deg turn around!)
;   E                  : Yaw right     (full 360-deg turn around!)
;   N                  : Generate new random world seed on-the-fly
;   SPACE              : Level wings & pitch (keeps current heading/location)
;   B                  : Toggle border-colour frame-time profiler
; ============================================================================

input_update:
        ; Read Kempston joystick (port $1F):
        ; bit 0=Right, bit 1=Left, bit 2=Down, bit 3=Up, bit 4=Fire
        in      a, (PORT_KEMPSTON)
        cp      $FF
        jr      nz, .kemp_ok
        xor     a
.kemp_ok:
        ld      (kemp_state), a

        ; Read keyboard row $FB (Q=0, W=1, E=2, R=3, T=4)
        ld      a, $FB
        in      a, (PORT_ULA)
        ld      (key_row_qwert), a

        ; Read keyboard row $FD (A=0, S=1, D=2, F=3, G=4)
        ld      a, $FD
        in      a, (PORT_ULA)
        ld      (key_row_asdfg), a

        ; --- Bank (Roll) Left: A (row $FD, bit 0) or Kempston Left (bit 1) ---
        ld      a, (key_row_asdfg)
        bit     0, a
        jr      z, .do_bank_left
        ld      a, (kemp_state)
        bit     1, a
        jr      z, .check_bank_right
.do_bank_left:
        ld      a, (cam_roll)
        sub     3                       ; 360-deg wrap, holds angle on release
        ld      (cam_roll), a

.check_bank_right:
        ; --- Bank (Roll) Right: D (row $FD, bit 2) or Kempston Right (bit 0) ---
        ld      a, (key_row_asdfg)
        bit     2, a
        jr      z, .do_bank_right
        ld      a, (kemp_state)
        bit     0, a
        jr      z, .check_pitch_down
.do_bank_right:
        ld      a, (cam_roll)
        add     a, 3
        ld      (cam_roll), a

.check_pitch_down:
        ; --- Pitch Down (nose down): W (row $FB, bit 1) or Kempston Up (bit 3) ---
        ld      a, (key_row_qwert)
        bit     1, a
        jr      z, .do_pitch_down
        ld      a, (kemp_state)
        bit     3, a
        jr      z, .check_pitch_up
.do_pitch_down:
        ld      a, (cam_pitch)          ; Signed -28..+28
        cp      -28 & $FF
        jr      z, .check_pitch_up
        dec     a
        ld      (cam_pitch), a

.check_pitch_up:
        ; --- Pitch Up (nose up): S (row $FD, bit 1) or Kempston Down (bit 2) ---
        ld      a, (key_row_asdfg)
        bit     1, a
        jr      z, .do_pitch_up
        ld      a, (kemp_state)
        bit     2, a
        jr      z, .check_yaw_left
.do_pitch_up:
        ld      a, (cam_pitch)
        cp      28
        jr      z, .check_yaw_left
        inc     a
        ld      (cam_pitch), a

.check_yaw_left:
        ; --- Yaw Left: Q (row $FB, bit 0) -> full 360-deg wrap (0..255) ---
        ld      a, (key_row_qwert)
        bit     0, a
        jr      nz, .check_yaw_right
        ld      a, (cam_yaw)
        sub     2
        ld      (cam_yaw), a

.check_yaw_right:
        ; --- Yaw Right: E (row $FB, bit 2) -> full 360-deg wrap (0..255) ---
        ld      a, (key_row_qwert)
        bit     2, a
        jr      nz, .check_throttle_up
        ld      a, (cam_yaw)
        add     a, 2
        ld      (cam_yaw), a

.check_throttle_up:
        ; --- Throttle Up: R (row $FB, bit 3) or Kempston Fire (bit 4) ---
        ld      a, (key_row_qwert)
        bit     3, a
        jr      z, .do_thr_up
        ld      a, (kemp_state)
        bit     4, a
        jr      z, .check_throttle_dn
.do_thr_up:
        ld      a, (cam_throttle)
        cp      44
        jr      nc, .check_throttle_dn
        inc     a
        ld      (cam_throttle), a

.check_throttle_dn:
        ; --- Throttle Down: F (row $FD, bit 3) ---
        ld      a, (key_row_asdfg)
        bit     3, a
        jr      nz, .check_space
        ld      a, (cam_throttle)
        or      a
        jr      z, .check_space
        dec     a
        ld      (cam_throttle), a

.check_space:
        ; --- SPACE (row $7F, bit 0): level wings & pitch (keeps 360-deg heading) ---
        ld      a, $7F
        in      a, (PORT_ULA)
        bit     0, a
        jr      nz, .check_new_seed
        xor     a
        ld      (cam_roll), a
        ld      (cam_pitch), a

.check_new_seed:
        ; --- N (row $7F, bit 3): edge-triggered new random world_seed ---
        ld      a, $7F
        in      a, (PORT_ULA)
        bit     3, a
        jr      nz, .n_released
        ld      a, (key_n_prev)
        or      a
        jr      nz, .check_border_toggle
        ld      a, 1
        ld      (key_n_prev), a
        ; Mix world_seed with frame counter + cam_z for a fresh world
        ld      hl, (world_seed)
        ld      a, (vblank_flag)
        xor     l
        add     a, $37
        ld      l, a
        ld      a, (cam_z)
        xor     h
        add     a, $9D
        ld      h, a
        or      l
        jr      nz, .save_seed
        ld      hl, $5A3C
.save_seed:
        ld      (world_seed), hl
        ld      hl, 15984               ; Refill 2-byte power/fuel (999 displayed) on new world
        ld      (ship_fuel), hl
        jr      .check_border_toggle
.n_released:
        xor     a
        ld      (key_n_prev), a

.check_border_toggle:
        ; --- B (row $7F, bit 4): edge-triggered toggle for border timing profiler ---
        ld      a, $7F
        in      a, (PORT_ULA)
        bit     4, a
        jr      nz, .b_released
        ld      a, (key_b_prev)
        or      a
        jr      nz, .apply_motion
        ld      a, 1
        ld      (key_b_prev), a
        ld      a, (debug_border)
        xor     1
        ld      (debug_border), a
        or      a
        jr      nz, .apply_motion
        out     (PORT_ULA), a
        jr      .apply_motion
.b_released:
        xor     a
        ld      (key_b_prev), a

.apply_motion:
        ; 0. Update 2-byte power/fuel & ease cam_speed smoothly toward cam_throttle
        ld      hl, (ship_fuel)
        ld      a, h
        or      l
        jr      nz, .has_fuel
        xor     a
        ld      (cam_throttle), a
        jr      .update_speed
.has_fuel:
        ld      a, (cam_throttle)
        or      a
        jr      z, .update_speed
        add     a, 7
        srl     a : srl a : srl a       ; 1..6 fuel units/frame
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de
        jr      nc, .save_fuel
        ld      hl, 0
.save_fuel:
        ld      (ship_fuel), hl

.update_speed:
        ; Smooth inertia: adjust cam_speed toward cam_throttle every 2nd loop tick
        ; (Uses dedicated speed_tick instead of vblank_flag so 2-frame parity never stalls!)
        ld      hl, speed_tick
        inc     (hl)
        bit     0, (hl)
        jr      nz, .speed_ready
        ld      a, (cam_throttle)
        ld      hl, cam_speed
        cp      (hl)
        jr      z, .speed_ready
        jr      c, .decel
        inc     (hl)
        jr      .speed_ready
.decel:
        dec     (hl)
.speed_ready:
        ; 1. Move along true 360-degree heading (cam_yaw):
        ;    cam_z += (cam_speed * cos(cam_yaw)) >> 8
        ;    cam_x += (cam_speed * sin(cam_yaw)) >> 8
        ld      a, (cam_yaw)
        call    load_angle_trig         ; BC = sin(yaw), DE = cos(yaw)
        push    bc                      ; Save sin(yaw)

        ; Compute dz_step = (cam_speed * cos(yaw)) >> 8
        ld      c, e
        ld      b, d                    ; BC = cos(yaw)
        ld      a, (cam_speed)
        ld      l, a
        ld      h, 0
        call    mul_s16_trig            ; HL = dz_step (negative when facing -Z!)
        ex      de, hl
        ld      hl, (cam_z)
        add     hl, de
        ld      (cam_z), hl

        ; Compute dx_step = (cam_speed * sin(yaw)) >> 8
        pop     bc                      ; Restore BC = sin(yaw)
        ld      a, (cam_speed)
        ld      l, a
        ld      h, 0
        call    mul_s16_trig            ; HL = dx_step
        ex      de, hl
        ld      hl, (cam_x)
        add     hl, de
        ld      (cam_x), hl

        ; 2. Subtle banking yaw: rolling right gently turns heading right,
        ;    rolling left gently turns heading left (classic banking flight feel)
        ld      a, (cam_roll)
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)                 ; -256..+256
        ; Shift right 7 -> -2..+2 yaw/frame
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e
        ld      a, (cam_yaw)
        add     a, e
        ld      (cam_yaw), a

        ; 3. Vertical climb/dive along Y: driven by pitch * speed
        ld      a, (cam_pitch)
        or      a
        jr      z, .check_ground_clearance
        call    load_angle_trig         ; BC = sin(pitch)
        ld      a, (cam_speed)
        ld      l, a
        ld      h, 0
        call    mul_s16_trig
        sra     h : rr l
        ex      de, hl
        ld      hl, (cam_y)
        add     hl, de
        ld      (cam_y), hl

.check_ground_clearance:
        ; Keep ship safely above the 2D seeded ground at half-grid (cam_x >> 5, cam_z >> 5)
        ld      a, 1
        ld      (lod_ring), a           ; Query smooth base height (Ring 1)
        ld      hl, (cam_x)
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l                ; >> 5 (hx)
        ld      b, l
        ld      hl, (cam_z)
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l                ; >> 5 (hz)
        ld      c, l
        call    proc_sample_cell        ; HL = ground_y beneath ship
        ld      de, 74                  ; Minimum clearance above 128-diam sphere surface (R=64)
        add     hl, de                  ; HL = min_y
        ex      de, hl                  ; DE = min_y
        ld      hl, (cam_y)
        ; Signed 16-bit compare: if cam_y < min_y (DE), lift cam_y to min_y
        ld      hl, (cam_y)
        or      a
        sbc     hl, de
        jp      pe, .ovf_cmp
        jp      m, .clamp_to_ground
        jr      .check_max_alt
.ovf_cmp:
        jp      p, .clamp_to_ground
        jr      .check_max_alt
.clamp_to_ground:
        ld      (cam_y), de
        jr      .update_uw_flag

.check_max_alt:
        ; Cap max altitude at +420 ($01A4) so ship can soar over the tallest jagged peaks
        ld      hl, (cam_y)
        ld      a, h
        bit     7, a
        jr      nz, .update_uw_flag
        cp      $01
        jr      c, .update_uw_flag
        jr      nz, .clamp_cy_max
        ld      a, l
        cp      low 421
        jr      c, .update_uw_flag
.clamp_cy_max:
        ld      hl, 420
        ld      (cam_y), hl

.update_uw_flag:
        ; Underwater whenever cam_y < 0 (bit 7 of high byte set)
        ld      a, (cam_y + 1)
        rlca
        and     1
        ld      (is_underwater), a
        ret
