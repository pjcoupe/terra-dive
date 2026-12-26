; ============================================================================
; input.asm - Amphibious Hover / Submersible Controls (QWERTY + Kempston)
;
; Controls:
;   W / Kempston Up    : Throttle forward (up to +40)
;   S / Kempston Down  : Brake & reverse  (down to -4 = 1/10 max forward speed)
;   A / Kempston Left  : Bank left  (max -45 deg = -32) & steer left
;   D / Kempston Right : Bank right (max +45 deg = +32) & steer right
;                        (auto-levels smoothly toward 0 when released)
;   R                  : Raise altitude (climb / breach from underwater)
;   F                  : Lower altitude (descend / dive underwater!)
;   SPACE              : Full hover stop & level wings
;   N                  : Generate new random world seed & re-bake 256x256 map
;   B                  : Toggle border-colour frame-time profiler
; ============================================================================

MAX_FWD_SPEED       EQU 40
MAX_REV_SPEED       EQU -4 & $FF        ; Signed -4 (1/10 of max forward speed 40)
MAX_UW_FWD_SPEED    EQU 5               ; Max underwater forward speed (+5)
MAX_UW_REV_SPEED    EQU -1 & $FF        ; Max underwater reverse speed (-1)
MAX_BANK_ANGLE      EQU 32              ; 32 / 256 * 360 = exact 45.0 degrees!
HOVER_ALT_STEP      EQU 6               ; Smooth vertical rise/dive speed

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

        ; Pitch is locked to 0 in hover mode (skips all 4 pitch trig multiplies/sphere!)
        xor     a
        ld      (cam_pitch), a

        ; --- Underwater Submarine Mode: ZERO banking, A/D directly rudder-yaw! ---
        ld      a, (is_underwater)
        or      a
        jr      z, .air_bank_controls

        xor     a
        ld      (cam_roll), a           ; Prohibit all banking underwater!

        ; Submarine rudder left: A (row $FD, bit 0) or Kempston Left (bit 1)
        ; Rate-limited to max 30 deg/sec (~21/25 yaw units per 25 FPS frame = 29.5 deg/s)
        ld      a, (key_row_asdfg)
        bit     0, a
        jr      z, .sub_yaw_l
        ld      a, (kemp_state)
        bit     1, a
        jr      z, .sub_check_r
.sub_yaw_l:
        ld      a, (sub_yaw_acc)
        add     a, 21
        cp      25
        jr      c, .sub_l_save
        sub     25
        ld      hl, cam_yaw
        dec     (hl)
.sub_l_save:
        ld      (sub_yaw_acc), a
        jp      .check_throttle_fwd
.sub_check_r:
        ; Submarine rudder right: D (row $FD, bit 2) or Kempston Right (bit 0)
        ld      a, (key_row_asdfg)
        bit     2, a
        jr      z, .sub_yaw_r
        ld      a, (kemp_state)
        bit     0, a
        jp      z, .check_throttle_fwd
.sub_yaw_r:
        ld      a, (sub_yaw_acc)
        add     a, 21
        cp      25
        jr      c, .sub_r_save
        sub     25
        ld      hl, cam_yaw
        inc     (hl)
.sub_r_save:
        ld      (sub_yaw_acc), a
        jp      .check_throttle_fwd

.air_bank_controls:
        ; --- Bank Left: A (row $FD, bit 0) or Kempston Left (bit 1) ---
        ;     Clamped to -32 (-45 deg)
        ld      c, 0                    ; C = 1 if banking input active
        ld      a, (key_row_asdfg)
        bit     0, a
        jr      z, .do_bank_left
        ld      a, (kemp_state)
        bit     1, a
        jr      z, .check_bank_right
.do_bank_left:
        ld      c, 1
        ld      a, (cam_roll)
        sub     3
        ; Clamp signed >= -32 ($E0): if negative (bit 7 set) and A < $E0 -> clamp $E0
        bit     7, a
        jr      z, .save_roll_l
        cp      (-MAX_BANK_ANGLE) & $FF
        jr      nc, .save_roll_l
        ld      a, (-MAX_BANK_ANGLE) & $FF
.save_roll_l:
        ld      (cam_roll), a

.check_bank_right:
        ; --- Bank Right: D (row $FD, bit 2) or Kempston Right (bit 0) ---
        ;     Clamped to +32 (+45 deg)
        ld      a, (key_row_asdfg)
        bit     2, a
        jr      z, .do_bank_right
        ld      a, (kemp_state)
        bit     0, a
        jr      z, .check_auto_level
.do_bank_right:
        ld      c, 1
        ld      a, (cam_roll)
        add     a, 3
        ; Clamp signed <= +32 ($20): if positive (bit 7 clear) and A > 32 -> clamp 32
        bit     7, a
        jr      nz, .save_roll_r
        cp      MAX_BANK_ANGLE + 1
        jr      c, .save_roll_r
        ld      a, MAX_BANK_ANGLE
.save_roll_r:
        ld      (cam_roll), a

.check_auto_level:
        ; Smoothly auto-level wings toward 0 when neither A nor D is held
        ld      a, c
        or      a
        jr      nz, .check_throttle_fwd
        ld      a, (cam_roll)
        or      a
        jr      z, .check_throttle_fwd
        bit     7, a
        jr      nz, .level_from_neg
        ; Positive roll -> decrease by 2 (clamp 0)
        sub     2
        bit     7, a
        jr      z, .save_level
        xor     a
        jr      .save_level
.level_from_neg:
        ; Negative roll -> increase by 2 (clamp 0)
        add     a, 2
        bit     7, a
        jr      nz, .save_level
        xor     a
.save_level:
        ld      (cam_roll), a

.check_throttle_fwd:
        ; --- Throttle Forward: W (row $FB, bit 1) or Kempston Up (bit 3) ---
        ld      a, (key_row_qwert)
        bit     1, a
        jr      z, .do_thr_fwd
        ld      a, (kemp_state)
        bit     3, a
        jr      z, .check_throttle_rev
.do_thr_fwd:
        ld      a, (is_underwater)
        or      a
        ld      b, MAX_FWD_SPEED
        jr      z, .chk_max_fwd
        ld      b, MAX_UW_FWD_SPEED
.chk_max_fwd:
        ld      a, (cam_throttle)
        cp      b
        jr      z, .check_throttle_rev
        inc     a
        ld      (cam_throttle), a

.check_throttle_rev:
        ; --- Brake / Reverse: S (row $FD, bit 1) or Kempston Down (bit 2) ---
        ld      a, (key_row_asdfg)
        bit     1, a
        jr      z, .do_thr_rev
        ld      a, (kemp_state)
        bit     2, a
        jr      z, .clamp_uw_throttle
.do_thr_rev:
        ld      a, (is_underwater)
        or      a
        ld      b, MAX_REV_SPEED
        jr      z, .chk_max_rev
        ld      b, MAX_UW_REV_SPEED
.chk_max_rev:
        ld      a, (cam_throttle)
        cp      b
        jr      z, .clamp_uw_throttle
        dec     a
        ld      (cam_throttle), a

.clamp_uw_throttle:
        ; Enforce underwater drag limits (-1..+5) whenever submerged!
        ld      a, (is_underwater)
        or      a
        jr      z, .check_alt_up
        ; Clamp cam_throttle to [-1..+5]
        ld      a, (cam_throttle)
        bit     7, a
        jr      nz, .cl_uthr_neg
        cp      MAX_UW_FWD_SPEED + 1
        jr      c, .cl_uspd
        ld      a, MAX_UW_FWD_SPEED
        ld      (cam_throttle), a
        jr      .cl_uspd
.cl_uthr_neg:
        cp      MAX_UW_REV_SPEED
        jr      nc, .cl_uspd
        ld      a, MAX_UW_REV_SPEED
        ld      (cam_throttle), a
.cl_uspd:
        ; Clamp cam_speed to [-1..+5] (instant water drag on splashdown!)
        ld      a, (cam_speed)
        bit     7, a
        jr      nz, .cl_uspd_neg
        cp      MAX_UW_FWD_SPEED + 1
        jr      c, .check_alt_up
        ld      a, MAX_UW_FWD_SPEED
        ld      (cam_speed), a
        jr      .check_alt_up
.cl_uspd_neg:
        cp      MAX_UW_REV_SPEED
        jr      nc, .check_alt_up
        ld      a, MAX_UW_REV_SPEED
        ld      (cam_speed), a

.check_alt_up:
        ; --- Raise Altitude: R (row $FB, bit 3) ---
        ld      a, (key_row_qwert)
        bit     3, a
        jr      nz, .check_alt_dn
        ld      hl, (cam_y)
        ld      de, HOVER_ALT_STEP
        add     hl, de
        ld      (cam_y), hl

.check_alt_dn:
        ; --- Lower Altitude / Dive Underwater: F (row $FD, bit 3) ---
        ld      a, (key_row_asdfg)
        bit     3, a
        jr      nz, .check_space
        ld      hl, (cam_y)
        ld      de, -HOVER_ALT_STEP
        add     hl, de
        ld      (cam_y), hl

.check_space:
        ; --- SPACE (row $7F, bit 0): instant hover stop & level wings ---
        ld      a, $7F
        in      a, (PORT_ULA)
        bit     0, a
        jr      nz, .check_new_seed
        xor     a
        ld      (cam_roll), a
        ld      (cam_throttle), a
        ld      (cam_speed), a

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
        call    proc_bake_world         ; Re-bake 256x256 seeded world into pages 32..47!
        ld      hl, 15984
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
        ; 0. Update 2-byte power/fuel (burn |cam_throttle| >> 3)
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
        bit     7, a
        jr      z, .thr_pos_fuel
        neg                             ; |throttle| for reverse
.thr_pos_fuel:
        add     a, 7
        srl     a : srl a : srl a       ; 1..5 fuel units/frame
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de
        jr      nc, .save_fuel
        ld      hl, 0
.save_fuel:
        ld      (ship_fuel), hl

.update_speed:
        ; Smooth signed inertia: ease signed cam_speed toward signed cam_throttle
        ld      hl, speed_tick
        inc     (hl)
        bit     0, (hl)
        jr      nz, .speed_ready
        ld      a, (cam_throttle)
        ld      hl, cam_speed
        sub     (hl)                    ; Signed diff = throttle - speed (-44..+44)
        jr      z, .speed_ready
        bit     7, a
        jr      nz, .decel
        inc     (hl)
        jr      .speed_ready
.decel:
        dec     (hl)

.speed_ready:
        ; Save previous 3D position for solid terrain / seabed collision response
        ld      hl, (cam_x)
        ld      (prev_cam_x), hl
        ld      hl, (cam_y)
        ld      (prev_cam_y), hl
        ld      hl, (cam_z)
        ld      (prev_cam_z), hl

        ; 1. Move along heading (supports signed forward +40 and reverse -4!)
        ld      a, (cam_speed)
        or      a
        jr      z, .apply_bank_steer

        ld      a, (cam_yaw)
        call    load_angle_trig         ; BC = sin(yaw), DE = cos(yaw)
        push    bc                      ; Save sin(yaw)

        ; Compute dz_step = (signed_cam_speed * cos(yaw)) >> 8
        ld      c, e
        ld      b, d                    ; BC = cos(yaw)
        ld      a, (cam_speed)
        ld      l, a
        rla
        sbc     a, a
        ld      h, a                    ; HL = sign-extended cam_speed (-4..+40)
        call    mul_s16_trig
        ex      de, hl
        ld      hl, (cam_z)
        add     hl, de
        ld      (cam_z), hl

        ; Compute dx_step = (signed_cam_speed * sin(yaw)) >> 8
        pop     bc                      ; Restore BC = sin(yaw)
        ld      a, (cam_speed)
        ld      l, a
        rla
        sbc     a, a
        ld      h, a                    ; HL = sign-extended cam_speed
        call    mul_s16_trig
        ex      de, hl
        ld      hl, (cam_x)
        add     hl, de
        ld      (cam_x), hl

.apply_bank_steer:
        ; 2. Bank-to-steer: banking +/-45 deg smoothly turns heading 360 deg!
        ;    sin(+-32) = +-181 -> >> 6 = +-2..3 yaw/frame (~4 deg/frame)
        ld      a, (cam_roll)
        or      a
        jr      z, .check_ground_clearance
        ld      l, a
        ld      h, high SIN_LO
        ld      e, (hl)
        inc     h
        ld      d, (hl)                 ; -181..+181
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e
        sra     d : rr e                ; >> 6 -> -3..+3 yaw/frame
        ld      a, (cam_yaw)
        add     a, e
        ld      (cam_yaw), a

.check_ground_clearance:
        ; ====================================================================
        ; Exact Point-Blank (Distance 0) 3D Collision at (cam_x, cam_y, cam_z)
        ; ====================================================================
        ld      a, 1
        ld      (lod_ring), a

        ; hx = (cam_x + 16) >> 5
        ld      hl, (cam_x)
        ld      de, 16
        add     hl, de
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        ld      a, l
        ld      (col_nose_hx), a

        ; hz = (cam_z + 16) >> 5
        ld      hl, (cam_z)
        ld      de, 16
        add     hl, de
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        ld      c, l
        ld      a, (col_nose_hx)
        ld      b, a

        call    eval_solid_at_bc        ; HL = solid_top at exact ship (hx, hz)
        ld      (col_solid_top), hl

        ; Point-blank compare: if cam_y < col_solid_top -> IMPACT!
        ex      de, hl                  ; DE = col_solid_top
        ld      hl, (cam_y)
        call    cmp_s16_lt
        jr      nc, .col_after_ground

        ; Point-blank impact! Restore pos, stop movement, and bounce if moving horizontally
        ld      hl, (prev_cam_x)
        ld      (cam_x), hl
        ld      hl, (prev_cam_z)
        ld      (cam_z), hl
        ; Clamp cam_y >= col_solid_top so vertical descent (F) rests cleanly on ground/seabed
        ld      hl, (col_solid_top)
        ld      (cam_y), hl
        call    collision_stop_and_bounce

.col_after_ground:
.check_max_alt:
        ; Cap max altitude at +950 ($03B6)
        ld      hl, (cam_y)
        ld      a, h
        bit     7, a
        jr      nz, .update_uw_flag
        cp      $03
        jr      c, .update_uw_flag
        jr      nz, .clamp_cy_max
        ld      a, l
        cp      low 951
        jr      c, .update_uw_flag
.clamp_cy_max:
        ld      hl, 950
        ld      (cam_y), hl

.update_uw_flag:
        ; Underwater whenever cam_y < 64 (exact visible top surface of the blue ocean!)
        ld      hl, (cam_y)
        ld      de, 64
        call    cmp_s16_lt              ; Carry = 1 if cam_y < 64
        ld      a, 0
        rla                             ; A = 1 if underwater, 0 if above water
        ld      (is_underwater), a
        ret

; ----------------------------------------------------------------------------
; eval_solid_at_bc
; Input:  B = hx, C = hz
; Output: HL = solid_top (H_base + 56 + pillar/peak height)
;         DE = H_base
;         A  = proc_feat
; ----------------------------------------------------------------------------
eval_solid_at_bc:
        call    proc_sample_cell        ; Fast 256x256 RAM lookup!
        ld      (col_tiers), a
        push    hl

        ld      de, 56
        add     hl, de

        ld      a, (proc_feat)
        cp      2                       ; Protruding rock pillar (+92)
        jr      nz, .es_peaks
        ld      de, 92
        add     hl, de
        jr      .es_done
.es_peaks:
        ld      a, (col_tiers)
        or      a
        jr      z, .es_done
        ld      d, a
        ld      e, 28                   ; Matches tightened 4-tier peak height
        mul     d, e
        add     hl, de
.es_done:
        pop     de
        ld      a, (proc_feat)
        ret

; ----------------------------------------------------------------------------
; collision_stop_and_bounce
; Stops all horizontal movement, flashes border red, drains -1 fuel,
; and bounces back 1 m (16 units) when moving forward/backward.
; ----------------------------------------------------------------------------
collision_stop_and_bounce:
        ld      a, (cam_speed)
        ld      b, a                    ; Save speed sign before zeroing
        xor     a
        ld      (cam_speed), a
        ld      (cam_throttle), a
        ld      a, 6
        ld      (hit_flash), a

        ; Drain small impact damage (-16 fuel)
        ld      hl, (ship_fuel)
        ld      de, 16
        or      a
        sbc     hl, de
        jr      nc, .save_dmg
        ld      hl, 0
.save_dmg:
        ld      (ship_fuel), hl

        ; Only bounce horizontally if we were moving horizontally
        ld      a, b
        or      a
        ret     z

        ; Bounce 16 units opposite travel direction (+16 if reversing, -16 if forward)
        bit     7, b
        ld      hl, 16
        jr      z, .bounce_mag_ok
        ld      hl, -16
.bounce_mag_ok:
        push    hl
        ld      a, (cam_yaw)
        call    load_angle_trig         ; BC = sin(yaw), DE = cos(yaw)
        pop     hl
        push    hl
        push    bc

        ; cam_z -= (bounce * cos(yaw)) >> 8
        ld      c, e
        ld      b, d
        call    mul_s16_trig
        ex      de, hl
        ld      hl, (cam_z)
        or      a
        sbc     hl, de
        ld      (cam_z), hl

        ; cam_x -= (bounce * sin(yaw)) >> 8
        pop     bc
        pop     hl
        call    mul_s16_trig
        ex      de, hl
        ld      hl, (cam_x)
        or      a
        sbc     hl, de
        ld      (cam_x), hl
        ret

; ----------------------------------------------------------------------------
; cmp_s16_lt - Signed 16-bit comparison: Carry = 1 if HL < DE, else 0
; ----------------------------------------------------------------------------
cmp_s16_lt:
        push    hl
        or      a
        sbc     hl, de
        pop     hl
        jp      pe, .ovf
        jp      m, .is_lt
        or      a
        ret
.ovf:
        jp      p, .is_lt
        or      a
        ret
.is_lt:
        scf
        ret
