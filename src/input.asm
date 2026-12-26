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
        ; Save previous 3D position for solid cliff / pillar / cave-arch collision response
        ld      hl, (cam_x)
        ld      (prev_cam_x), hl
        ld      hl, (cam_y)
        ld      (prev_cam_y), hl
        ld      hl, (cam_z)
        ld      (prev_cam_z), hl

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
        ; ====================================================================
        ; Bulletproof 3-Probe 3D Collision Detection:
        ;   Probe 1: Cockpit Nose (64 units ahead along heading) — stops you
        ;            the exact moment your windshield hits a mountain/cliff/pillar
        ;            BEFORE the sphere ever clips past Z_NEAR (48)!
        ;   Probe 2: Nearest Even Peak/Pillar cell at Nose (hx&$FE, hz&$FE) —
        ;            catches all 6-tier mountain spires & rock pillars (even coords)
        ;   Probe 3: Ship Body (cam_x, cam_z) — catches vertical dive/climb!
        ; ====================================================================
        ld      a, 1
        ld      (lod_ring), a           ; Consistent terrain height

        ; Compute nose world position: nose = cam + 64 * (sin(yaw), cos(yaw))
        ld      a, (cam_yaw)
        call    load_angle_trig         ; BC = sin(yaw), DE = cos(yaw)
        push    bc                      ; Save sin(yaw)

        ld      c, e
        ld      b, d                    ; BC = cos(yaw)
        ld      hl, 64
        call    mul_s16_trig
        ld      de, (cam_z)
        add     hl, de
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l                ; nose_hz = nose_z >> 5
        ld      a, l
        ld      (col_nose_hz), a

        pop     bc                      ; Restore sin(yaw)
        ld      hl, 64
        call    mul_s16_trig
        ld      de, (cam_x)
        add     hl, de
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l                ; nose_hx = nose_x >> 5
        ld      a, l
        ld      (col_nose_hx), a

        ; --- 3x3 Half-Grid Footprint around Cockpit Nose (catches EVERY adjacent
        ;     mountain peak, cliff, pillar, & overhang from ANY approach angle!) ---
        ; Initialize col_solid_top = -32000 ($8300) and col_feat_best = 0
        ld      hl, -32000
        ld      (col_solid_top), hl
        xor     a
        ld      (col_feat_best), a

        ; Outer loop: dz_off = -1, 0, +1 (3 rows)
        ld      a, (col_nose_hz)
        dec     a
        ld      (col_probe_hz), a
        ld      a, 3
        ld      (col_z_cnt), a
.col_z_loop:
        ld      a, (col_nose_hx)
        dec     a
        ld      (col_probe_hx), a
        ld      a, 3
        ld      (col_x_cnt), a
.col_x_loop:
        ld      a, (col_probe_hx)
        ld      b, a
        ld      a, (col_probe_hz)
        ld      c, a
        call    eval_solid_at_bc        ; HL = solid_top, DE = H_base, A = proc_feat

        ; If this cell has a rock arch (feat == 3), record it for ceiling check
        cp      3
        jr      nz, .col_not_arch
        ld      (col_feat_best), a
        ld      (col_base_y), de
.col_not_arch:
        ; Keep maximum solid_top across the entire 3x3 nose footprint
        ex      de, hl                  ; DE = candidate solid_top
        ld      hl, (col_solid_top)
        call    cmp_s16_lt              ; If col_solid_top < DE -> update!
        jr      nc, .col_next_x
        ld      (col_solid_top), de

.col_next_x:
        ld      hl, col_probe_hx
        inc     (hl)
        ld      hl, col_x_cnt
        dec     (hl)
        jr      nz, .col_x_loop

        ld      hl, col_probe_hz
        inc     (hl)
        ld      hl, col_z_cnt
        dec     (hl)
        jr      nz, .col_z_loop

        ; Also check Ship Body cell (cam_x >> 5, cam_z >> 5) for vertical hover dive
        ld      hl, (cam_x)
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        ld      b, l
        ld      hl, (cam_z)
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        ld      c, l
        call    eval_solid_at_bc
        ex      de, hl
        ld      hl, (col_solid_top)
        call    cmp_s16_lt
        jr      nc, .do_col_test
        ld      (col_solid_top), de

.do_col_test:
        ; Compare cam_y against max solid_top across all 3 probes:
        ; If cam_y < col_solid_top -> COLLISION!
        ld      de, (col_solid_top)
        ld      hl, (cam_y)
        call    cmp_s16_lt              ; Carry = 1 if HL < DE (signed)
        jr      nc, .check_arch_col     ; Above all solid terrain -> check cave/arch ceiling!

        ; --- Ground / Cliff / Mountain Peak / Pillar Impact! ---
        ; Stop ALL movement immediately and bounce back 1 m!
        ld      hl, (col_solid_top)
        ld      de, -24
        add     hl, de
        ex      de, hl                  ; DE = solid_top - 24
        ld      hl, (prev_cam_y)
        call    cmp_s16_lt
        jr      c, .wall_crash

        ; Hit ground/slope from above: stop all movement + bounce up & back 1 m
        ld      hl, (col_solid_top)
        ld      de, 12
        add     hl, de
        ld      (cam_y), hl
        call    collision_stop_and_bounce
        jp      .col_after_ground

.wall_crash:
        ; Hard horizontal impact with cliff wall, mountain, rock pillar, or arch face!
        ld      hl, (prev_cam_x)
        ld      (cam_x), hl
        ld      hl, (prev_cam_z)
        ld      (cam_z), hl
        ld      hl, (prev_cam_y)
        ld      (cam_y), hl
        call    collision_stop_and_bounce
        jp      .col_after_ground

.check_arch_col:
        ; 2. Check Fly-Through Rock Arch / Cave Ceiling (col_feat_best == 3)
        ;    Solid rock slab occupies [H_base + 122 .. H_base + 248]
        ld      a, (col_feat_best)
        cp      3
        jr      nz, .col_after_ground

        ; If cam_y < H_base + 122 -> safely flying UNDERNEATH the cave/arch!
        ld      hl, (col_base_y)
        ld      de, 122
        add     hl, de
        ld      (col_arch_bot), hl
        ex      de, hl
        ld      hl, (cam_y)
        call    cmp_s16_lt
        jr      c, .col_after_ground

        ; If cam_y >= H_base + 248 -> safely flying ABOVE the arch!
        ld      hl, (col_base_y)
        ld      de, 248
        add     hl, de
        ld      (col_arch_top), hl
        ex      de, hl
        ld      hl, (cam_y)
        call    cmp_s16_lt
        jr      nc, .col_after_ground

        ; Inside the solid rock arch slab! Check whether we came from below, above, or front:
        ld      hl, (prev_cam_y)
        ld      de, (col_arch_bot)
        call    cmp_s16_lt
        jr      c, .hit_arch_underside
        ld      hl, (prev_cam_y)
        ld      de, (col_arch_top)
        call    cmp_s16_lt
        jr      nc, .hit_arch_top
        jr      .wall_crash

.hit_arch_underside:
        ; Bumped cave ceiling from underneath -> stop all movement + bounce down & back 1 m
        ld      hl, (col_arch_bot)
        ld      de, -12
        add     hl, de
        ld      (cam_y), hl
        call    collision_stop_and_bounce
        jr      .col_after_ground

.hit_arch_top:
        ; Touched top of rock arch from above -> stop all movement + bounce up & back 1 m
        ld      hl, (col_arch_top)
        ld      de, 12
        add     hl, de
        ld      (cam_y), hl
        call    collision_stop_and_bounce

.col_after_ground:
.check_max_alt:
        ; Cap max altitude at +950 ($03B6) so ship can soar over the tallest ~+830 alpine peaks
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
        ; Underwater whenever cam_y < 0 (bit 7 of high byte set)
        ld      a, (cam_y + 1)
        rlca
        and     1
        ld      (is_underwater), a
        ret

; ----------------------------------------------------------------------------
; eval_solid_at_bc
; Input:  B = hx, C = hz
; Output: HL = solid_top (H_base + 74 + pillar/overhang/peak height)
;         DE = H_base
;         A  = proc_feat (0..3)
; ----------------------------------------------------------------------------
eval_solid_at_bc:
        call    proc_sample_cell        ; HL = H_base, A = tiers (0..6), (proc_feat)
        ld      (col_tiers), a
        push    hl                      ; Save H_base for DE return

        ld      de, 74                  ; Ground sphere top + ship hull clearance
        add     hl, de

        ld      a, (proc_feat)
        cp      2                       ; Protruding rock pillar (+160)
        jr      nz, .es_not_pillar
        ld      de, 160
        add     hl, de
        jr      .es_done
.es_not_pillar:
        cp      1                       ; Canyon wall overhang (+76)
        jr      nz, .es_peaks
        ld      de, 76
        add     hl, de
.es_peaks:
        ld      a, (col_tiers)
        or      a
        jr      z, .es_done
        ld      d, a
        ld      e, 46                   ; Matches 6-tier stacked alpine peak height (+46..+276)
        mul     d, e
        add     hl, de
.es_done:
        pop     de                      ; DE = H_base
        ld      a, (proc_feat)          ; A = proc_feat
        ret

; ----------------------------------------------------------------------------
; collision_stop_and_bounce
; Stops ALL movement (speed = 0, throttle = 0), bounces ship backward 1 m
; (16 world units opposite cam_yaw heading), flashes border red, and drains -1 PWR.
; ----------------------------------------------------------------------------
collision_stop_and_bounce:
        xor     a
        ld      (cam_speed), a
        ld      (cam_throttle), a
        ld      a, 6
        ld      (hit_flash), a

        ; Bounce back 1 m (16 world units opposite current 360-deg heading)
        ld      a, (cam_yaw)
        call    load_angle_trig         ; BC = sin(yaw), DE = cos(yaw)
        push    bc

        ; cam_z -= (16 * cos(yaw)) >> 8
        ld      c, e
        ld      b, d
        ld      hl, 16
        call    mul_s16_trig            ; HL = +16 * cos(yaw)
        ex      de, hl
        ld      hl, (cam_z)
        or      a
        sbc     hl, de
        ld      (cam_z), hl

        ; cam_x -= (16 * sin(yaw)) >> 8
        pop     bc
        ld      hl, 16
        call    mul_s16_trig            ; HL = +16 * sin(yaw)
        ex      de, hl
        ld      hl, (cam_x)
        or      a
        sbc     hl, de
        ld      (cam_x), hl

        ; Drain small impact damage (-16 fuel = -1 displayed PW)
        ld      hl, (ship_fuel)
        ld      de, 16
        or      a
        sbc     hl, de
        jr      nc, .save_dmg
        ld      hl, 0
.save_dmg:
        ld      (ship_fuel), hl
        ret

; ----------------------------------------------------------------------------
; cmp_s16_lt
; Signed 16-bit comparison: sets Carry = 1 if HL < DE, Carry = 0 if HL >= DE.
; Clobbers: AF (preserves HL, DE)
; ----------------------------------------------------------------------------
cmp_s16_lt:
        push    hl
        or      a
        sbc     hl, de
        pop     hl
        jp      pe, .ovf
        jp      m, .is_lt
        or      a                       ; Clear carry (HL >= DE)
        ret
.ovf:
        jp      p, .is_lt
        or      a
        ret
.is_lt:
        scf                             ; Set carry (HL < DE)
        ret
