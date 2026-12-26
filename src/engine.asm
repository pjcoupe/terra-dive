; ============================================================================
; engine.asm - 3-Ring Nested LOD 360-degree Seeded World Renderer
;
; Universal half-grid coordinates (hx, hz): 1 unit = 32 world units (<< 5).
;
; Pass 1 (Ring 0 - Super-Close High-LOD):
;   5x5 grid (S = 32, D = 64, step = 1, flush +32) right in front of the ship.
;   Seals the bottom screen edge completely (zero 128-px sprite cap gaps!) and
;   adds live-toggleable micro-detail via smoothInterpOrCraggy (P key).
;
; Pass 2 (Ring 1 - Mid Detail):
;   7x7 grid (S = 64, D = 128, step = 2, flush 0) with stacked pyramid peaks,
;   skipping the Ring 0 covered core.
;
; Pass 3 (Ring 2 - Far Horizon):
;   9x9 grid (S = 128, D = 256, step = 4, flush -64) stretching to Z_FAR = 2,040,
;   skipping the Ring 1 covered core.
; ============================================================================

engine_render_frame:
        ; 1. Precompute roll, yaw, and pitch sin/cos factors once per frame
        call    math_load_camera_trig

        ; 1b. Look up 12-angle (30-deg) world-locked jagged sprite rotation from cam_roll
        ld      a, (cam_roll)
        ld      l, a
        ld      h, high ROLL_ROT_PAT
        ld      a, (hl)
        ld      (cur_rot_p3), a         ; 0, 8, or 16 (Attr 3 offset for 0/30/60 deg)
        inc     h                       ; high ROLL_ROT_ATTR2
        ld      a, (hl)
        ld      (cur_rot_a2), a         ; $00, $0E, $0C, or $02 (hardware 90-deg rot bits)

        ; 2. Reset active sphere counter and clear 64-entry depth bucket heads to $FF
        xor     a
        ld      (vis_count), a

        ld      hl, BUCKET_HEAD
        ld      de, BUCKET_HEAD + 1
        ld      bc, 63
        ld      (hl), $FF
        ldir

        ; ====================================================================
        ; PASS 1: Ring 0 — Dense 9x9 = 81 Small High-Res Circles (S=32, D=64!)
        ;         Each small circle has craggy micro-detail & subtle shade jitter
        ; ====================================================================
        ld      hl, 184
        ld      a, (cam_pitch)
        bit     7, a
        jr      z, .r0_ahead_ok
        cp      -10 & $FF
        jr      nc, .r0_ahead_ok
        ld      hl, 112
.r0_ahead_ok:
        ld      (tmp_ahead), hl

        call    calc_halfgrid_center    ; Returns DE = hx_center, HL = hz_center
        push    hl
        ex      de, hl
        ld      de, -RING0_HALF         ; -4
        add     hl, de
        ld      (r0_hx_min), hl
        ld      (grid_gx_start), hl
        pop     hl

        push    hl
        ld      de, -RING0_HALF         ; -4
        add     hl, de
        ld      (r0_hz_min), hl
        pop     hl

        xor     a
        ld      (lod_ring), a           ; Ring 0 (small D=64 circles!)
        ld      (cur_diam_shift), a
        ld      (hole_span), a
        ld      a, 64                   ; Reserve 50 sprites for Ring 1 & Ring 2!
        ld      (cur_max_spheres), a
        ld      a, RING0_SIZE
        ld      (lod_grid_size), a
        ld      de, RING0_STEP          ; +1
        ld      (grid_gx_step), de

        ld      a, (yaw_cos_flags)
        bit     7, a
        jr      nz, .r0_gz_neg
        ld      de, -RING0_HALF
        add     hl, de
        ld      (grid_gz), hl
        ld      hl, RING0_STEP
        ld      (grid_gz_step), hl
        jr      .run_pass1
.r0_gz_neg:
        ld      de, RING0_HALF
        add     hl, de
        ld      (grid_gz), hl
        ld      hl, -RING0_STEP
        ld      (grid_gz_step), hl
.run_pass1:
        call    render_lod_grid

        ; ====================================================================
        ; PASS 2: Ring 1 — Outer-Mid Detail (7x7, S = 64, D = 128, craggy!)
        ; ====================================================================
        ld      a, (vis_count)
        cp      MAX_SPHERES
        jp      nc, .all_passes_done

        ld      hl, 256
        ld      a, (cam_pitch)
        bit     7, a
        jr      z, .r1_ahead_ok
        cp      -10 & $FF
        jr      nc, .r1_ahead_ok
        ld      hl, 160
.r1_ahead_ok:
        ld      (tmp_ahead), hl

        call    calc_halfgrid_center    ; DE = hx_center, HL = hz_center
        ; Snap to even (multiple of 2) for world-locked S=64 grid
        ld      a, e
        and     $FE
        ld      e, a
        ld      a, l
        and     $FE
        ld      l, a

        push    hl
        ex      de, hl
        ld      de, -(RING1_HALF * RING1_STEP)  ; -6
        add     hl, de
        ld      (r1_hx_min), hl
        ld      (grid_gx_start), hl
        pop     hl

        push    hl
        ld      de, -(RING1_HALF * RING1_STEP)  ; -6
        add     hl, de
        ld      (r1_hz_min), hl
        pop     hl

        ; Set hole skip = inner 5x5 core of 7x7 Ring 0: [r0_min+1 .. r0_min+5] (span = 5)
        ld      de, (r0_hx_min)
        inc     de
        ld      (hole_x_min), de
        ld      de, (r0_hz_min)
        inc     de
        ld      (hole_z_min), de
        ld      a, 5
        ld      (hole_span), a

        ld      a, 1
        ld      (lod_ring), a           ; Ring 1
        xor     a
        ld      (cur_diam_shift), a     ; 1x (cur_diam = 128)
        ld      a, 92                   ; Reserve at least 22 sprites for Ring 2 horizon!
        ld      (cur_max_spheres), a
        ld      a, RING1_SIZE
        ld      (lod_grid_size), a
        ld      de, RING1_STEP          ; +2
        ld      (grid_gx_step), de

        ld      a, (yaw_cos_flags)
        bit     7, a
        jr      nz, .r1_gz_neg
        ld      de, -(RING1_HALF * RING1_STEP)
        add     hl, de
        ld      (grid_gz), hl
        ld      hl, RING1_STEP
        ld      (grid_gz_step), hl
        jr      .run_pass2
.r1_gz_neg:
        ld      de, RING1_HALF * RING1_STEP
        add     hl, de
        ld      (grid_gz), hl
        ld      hl, -RING1_STEP
        ld      (grid_gz_step), hl
.run_pass2:
        call    render_lod_grid

        ; ====================================================================
        ; PASS 3: Ring 2 — Far Horizon (9x9, S = 128, D = 256, step = 4)
        ; ====================================================================
        ld      a, (vis_count)
        cp      MAX_SPHERES
        jp      nc, .all_passes_done

        ld      hl, 640
        ld      a, (cam_pitch)
        bit     7, a
        jr      z, .r2_ahead_ok
        cp      -10 & $FF
        jr      nc, .r2_ahead_ok
        ld      hl, 320
.r2_ahead_ok:
        ld      (tmp_ahead), hl

        call    calc_halfgrid_center    ; DE = hx_center, HL = hz_center
        ; Snap to multiple of 4 for world-locked S=128 grid
        ld      a, e
        and     $FC
        ld      e, a
        ld      a, l
        and     $FC
        ld      l, a

        push    hl
        ex      de, hl
        ld      de, -(RING2_HALF * RING2_STEP)  ; -16
        add     hl, de
        ld      (grid_gx_start), hl
        pop     hl

        ; Set hole skip = inner core of 7x7 Ring 1: [r1_min+2 .. r1_min+10] (span = 9)
        ld      de, (r1_hx_min)
        inc     de
        inc     de
        ld      (hole_x_min), de
        ld      de, (r1_hz_min)
        inc     de
        inc     de
        ld      (hole_z_min), de
        ld      a, 9
        ld      (hole_span), a

        ld      a, 2
        ld      (lod_ring), a           ; Ring 2
        ld      a, 1
        ld      (cur_diam_shift), a     ; 2x (128 << 1 = 256!)
        ld      a, MAX_SPHERES          ; Use full 120-sprite pool!
        ld      (cur_max_spheres), a
        ld      a, RING2_SIZE
        ld      (lod_grid_size), a
        ld      de, RING2_STEP          ; +4
        ld      (grid_gx_step), de

        ld      a, (yaw_cos_flags)
        bit     7, a
        jr      nz, .r2_gz_neg
        ld      de, -(RING2_HALF * RING2_STEP)
        add     hl, de
        ld      (grid_gz), hl
        ld      hl, RING2_STEP
        ld      (grid_gz_step), hl
        jr      .run_pass3
.r2_gz_neg:
        ld      de, RING2_HALF * RING2_STEP
        add     hl, de
        ld      (grid_gz), hl
        ld      hl, -RING2_STEP
        ld      (grid_gz_step), hl
.run_pass3:
        call    render_lod_grid

.all_passes_done:
        ; 3. Walk depth buckets 63 down to 0 (farthest-to-nearest painter's order)
        ld      de, SPRITE_BUF
        ld      b, 64
        ld      hl, BUCKET_HEAD + 63
.bucket_loop:
        ld      a, (hl)
        cp      $FF
        jr      z, .next_bucket
        push    hl
        push    bc
.chain_loop:
        ld      c, a

        ld      h, high VIS_ATTR0
        ld      l, c
        ld      a, (hl)
        ld      (de), a
        inc     de

        ld      a, c
        add     a, low VIS_ATTR1
        ld      l, a
        ld      h, high VIS_ATTR1
        ld      a, (hl)
        ld      (de), a
        inc     de

        ld      h, high VIS_ATTR2
        ld      l, c
        ld      a, (hl)
        ld      (de), a
        inc     de

        ld      a, c
        add     a, low VIS_ATTR3
        ld      l, a
        ld      h, high VIS_ATTR3
        ld      a, (hl)
        ld      (de), a
        inc     de

        ld      h, high VIS_ATTR4
        ld      l, c
        ld      a, (hl)
        ld      (de), a
        inc     de

        ld      a, c
        add     a, low SORT_NEXT
        ld      l, a
        ld      h, high SORT_NEXT
        ld      a, (hl)
        cp      $FF
        jr      nz, .chain_loop

        pop     bc
        pop     hl
.next_bucket:
        dec     hl
        djnz    .bucket_loop

        ; 4. Hide any unused canyon sprite slots (vis_count .. 119)
        ld      a, MAX_SPHERES
        ld      hl, vis_count
        sub     (hl)
        jr      z, .hud_step
        ld      b, a
        ex      de, hl
.hide_loop:
        xor     a
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), a
        inc     hl
        ld      (hl), $40               ; V=0 (hidden), E=1 (5-byte slot)
        inc     hl
        ld      (hl), a
        inc     hl
        djnz    .hide_loop

.hud_step:
        ; 5. Populate water FX particles (slots 114..119) & cockpit HUD (120..127)
        call    fx_build_sprites
        call    sprites_build_hud
        ret

; ----------------------------------------------------------------------------
; calc_halfgrid_center
; Input:  (tmp_ahead) = look-ahead distance in world units
; Output: DE = hx_center ((cam_x + ahead*sin(yaw)) >> 5)
;         HL = hz_center ((cam_z + ahead*cos(yaw)) >> 5)
; ----------------------------------------------------------------------------
calc_halfgrid_center:
        ld      hl, (tmp_ahead)
        ld      a, (yaw_sin_lo)
        ld      c, a
        ld      a, (yaw_sin_flags)
        ld      b, a
        call    mul_s16_trig
        ld      de, (cam_x)
        add     hl, de
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l                ; >> 5 (32 units per half-grid cell)
        push    hl                      ; Save hx_center

        ld      hl, (tmp_ahead)
        ld      a, (yaw_cos_lo)
        ld      c, a
        ld      a, (yaw_cos_flags)
        ld      b, a
        call    mul_s16_trig
        ld      de, (cam_z)
        add     hl, de
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l
        sra     h : rr l                ; HL = hz_center
        pop     de                      ; DE = hx_center
        ret

; ============================================================================
; render_lod_grid
; Shared grid renderer for Ring 0 (5x5), Ring 1 (7x7), and Ring 2 (9x9).
; ============================================================================
render_lod_grid:
        ; Precompute per-column incremental yaw steps ONCE per ring:
        ;   step_world = grid_gx_step << 5 (32, 64, or 128)
        ;   inc_dtx_col = step_world * cos(yaw), inc_dtz_col = step_world * sin(yaw)
        ld      de, (grid_gx_step)
        ld      b, 5
        bsla    de, b
        push    de                      ; Save step_world
        ex      de, hl
        ld      a, (yaw_cos_lo)
        ld      c, a
        ld      a, (yaw_cos_flags)
        ld      b, a
        call    mul_s16_trig
        ld      (inc_dtx_col), hl

        pop     hl                      ; HL = step_world
        ld      a, (yaw_sin_lo)
        ld      c, a
        ld      a, (yaw_sin_flags)
        ld      b, a
        call    mul_s16_trig
        ld      (inc_dtz_col), hl

        ld      a, (lod_grid_size)
        ld      (grid_z_rem), a

.row_loop:
        ld      hl, cur_max_spheres
        ld      a, (vis_count)
        cp      (hl)
        ret     nc

        ; Compute world_z = grid_gz << 5 and world dz = world_z - cam_z
        ld      de, (grid_gz)
        ld      b, 5
        bsla    de, b
        ex      de, hl
        ld      de, (cam_z)
        or      a
        sbc     hl, de
        ld      (row_dz), hl

        ; Compute starting world dx = (grid_gx_start << 5) - cam_x
        ld      de, (grid_gx_start)
        ld      b, 5
        bsla    de, b
        ex      de, hl
        ld      de, (cam_x)
        or      a
        sbc     hl, de
        ld      (cur_dx), hl

        ; Transform row start (cur_dx, row_dz) by cam_yaw ONCE per row!
        ld      a, (cam_yaw)
        or      a
        jr      nz, .row_do_yaw
        ld      hl, (cur_dx)
        ld      (inc_cur_tx), hl
        ld      hl, (row_dz)
        ld      (inc_cur_tz), hl
        jr      .row_yaw_done
.row_do_yaw:
        ld      hl, (cur_dx)
        ld      a, (yaw_sin_lo)
        ld      c, a
        ld      a, (yaw_sin_flags)
        ld      b, a
        call    mul_s16_trig
        ld      (tmp_term), hl

        ld      hl, (row_dz)
        ld      a, (yaw_cos_lo)
        ld      c, a
        ld      a, (yaw_cos_flags)
        ld      b, a
        call    mul_s16_trig
        ld      de, (tmp_term)
        add     hl, de
        ld      (inc_cur_tz), hl

        ld      hl, (cur_dx)
        ld      a, (yaw_cos_lo)
        ld      c, a
        ld      a, (yaw_cos_flags)
        ld      b, a
        call    mul_s16_trig
        ld      (tmp_term), hl

        ld      hl, (row_dz)
        ld      a, (yaw_sin_lo)
        ld      c, a
        ld      a, (yaw_sin_flags)
        ld      b, a
        call    mul_s16_trig
        ex      de, hl
        ld      hl, (tmp_term)
        or      a
        sbc     hl, de
        ld      (inc_cur_tx), hl
.row_yaw_done:

        ld      hl, (grid_gx_start)
        ld      (grid_gx), hl
        ld      a, (lod_grid_size)
        ld      (grid_x_rem), a

.col_loop:
        ld      hl, cur_max_spheres
        ld      a, (vis_count)
        cp      (hl)
        ret     nc

        ; Skip cells strictly inside the previous inner ring's covered core
        ld      a, (hole_span)
        or      a
        jr      z, .not_in_hole
        ld      c, a                    ; C = hole_span

        ld      hl, (grid_gx)
        ld      de, (hole_x_min)
        or      a
        sbc     hl, de
        ld      a, h
        or      a
        jr      nz, .not_in_hole
        ld      a, l
        cp      c
        jr      nc, .not_in_hole

        ld      hl, (grid_gz)
        ld      de, (hole_z_min)
        or      a
        sbc     hl, de
        ld      a, h
        or      a
        jr      nz, .not_in_hole
        ld      a, l
        cp      c
        jp      c, .next_col            ; Covered by finer inner ring -> skip!

.not_in_hole:
        ; Fast depth reject on incremental tz (ZERO multiplies!)
        ld      hl, (inc_cur_tz)
        bit     7, h
        jp      nz, .next_col
        ld      de, Z_FAR + 128
        or      a
        sbc     hl, de
        jp      nc, .next_col

        ; Fast frustum X-reject BEFORE proc_sample_cell: reject if |tx| > tz + 192!
        ld      hl, (inc_cur_tx)
        bit     7, h
        jr      z, .tx_pos
        xor     a
        sub     l
        ld      l, a
        sbc     a, a
        sub     h
        ld      h, a
.tx_pos:
        ld      de, (inc_cur_tz)
        ex      de, hl
        ld      bc, 192
        add     hl, bc                  ; HL = tz + 192
        or      a
        sbc     hl, de                  ; (tz + 192) - |tx|
        jp      c, .next_col            ; Outside horizontal FOV -> skip cell early!

        ld      hl, (inc_cur_tx)
        ld      (cell_tx), hl
        ld      hl, (inc_cur_tz)
        ld      (cell_tz), hl

        ; --- Evaluate 2D Seeded Heightfield at half-grid (hx, hz) ---
        ld      a, (grid_gx)
        ld      b, a
        ld      a, (grid_gz)
        ld      c, a
        call    proc_sample_cell
        ld      (cell_tiers), a
        ld      (cell_base_y), hl

        ; --- Select Natural Cohesive Hardware Sprite Material ---
        xor     a
        ld      (cur_pat_add), a
        ld      (cur_mat_row), a

        ld      a, (is_underwater)
        or      a
        jp      nz, .emit_base_now

        bit     7, h
        jr      z, .pick_land_mat

        ; Submerged cell seen from above water -> Deep Ocean / Meandering River Blue at Y = 0
        ld      hl, 0
        ld      (cell_base_y), hl
        xor     a
        ld      (cell_tiers), a
        ld      (cur_mat_row), a
        ld      a, 24                   ; Slots 48..95 (48>>1 = 24): Col 9/8 Deep Ocean Blue
        ld      (cur_pat_add), a
        jp      .emit_base_now

.pick_land_mat:
        ; 1. Steep mountains (cell_tiers >= 1): Mountain Brown
        ld      a, (cell_tiers)
        or      a
        jr      nz, .mtn_base

        ; 2. Gentle shore touching sea (0 <= H < 10 and NOT a shear cliff): Yellow Sand!
        ld      a, h
        or      a
        jr      nz, .land_elev
        ld      a, l
        cp      10
        jr      c, .set_yellow_sand

.land_elev:
        ld      a, h
        or      a
        jr      nz, .set_warm_brown
        ld      a, l
        cp      45
        jr      c, .set_light_green
        cp      95
        jr      c, .set_med_green
        cp      145
        jr      c, .set_dark_green
        jr      .set_warm_brown

.mtn_base:
        cp      2
        jr      nc, .set_dark_mtn_brown
        jr      .set_warm_brown

.set_light_green:
        xor     a
        ld      (cur_pat_add), a
        ld      (cur_mat_row), a
        jr      .emit_base_now
.set_med_green:
        xor     a
        ld      (cur_pat_add), a
        ld      a, $40
        ld      (cur_mat_row), a
        jr      .emit_base_now
.set_dark_green:
        xor     a
        ld      (cur_pat_add), a
        ld      a, $80
        ld      (cur_mat_row), a
        jr      .emit_base_now
.set_warm_brown:
        xor     a
        ld      (cur_pat_add), a
        ld      a, $C0
        ld      (cur_mat_row), a
        jr      .emit_base_now
.set_yellow_sand:
        ld      a, 24
        ld      (cur_pat_add), a
        ld      a, $40
        ld      (cur_mat_row), a
        jr      .emit_base_now
.set_dark_mtn_brown:
        ld      a, 24
        ld      (cur_pat_add), a
        ld      a, $80
        ld      (cur_mat_row), a

.emit_base_now:
        ; Top-surface alignment across all 3 rings (all tops at H + 64):
        ld      a, (lod_ring)
        or      a
        jr      z, .ring0_emit
        cp      1
        jp      z, .ring1_emit

        ; --- Ring 2 (Far Horizon, D = 256) ---
        ld      hl, (cell_base_y)
        ld      de, -64
        add     hl, de
        ld      a, (cell_tiers)
        or      a
        jr      z, .r2_no_peak
        ld      d, a
        ld      e, 48                   ; Bold distant alpine peak lift
        mul     d, e
        add     hl, de
        ld      a, (is_underwater)
        or      a
        jr      nz, .r2_no_peak
        ld      a, 24
        ld      (cur_pat_add), a
        ld      a, $80                  ; Dark Mountain Brown
        ld      (cur_mat_row), a
.r2_no_peak:
        ld      (cell_base_y), hl
        ld      a, 128                  ; 128 << 1 = 256
        ld      (cur_diam), a
        call    emit_cell_sphere
        jp      .next_col

.ring0_emit:
        ; --- Ring 0: Crisp small D=64 circle with subtle world-locked shade jitter ---
        ld      hl, (cell_base_y)
        push    hl                      ; Save true H_base for peak stack
        ld      de, 32
        add     hl, de                  ; Top surface flush at H + 64
        ld      (cell_base_y), hl

        ; Subtle world-locked shade variation ($00 or $10 within material's 4 shades)
        ld      a, (grid_gx)
        ld      b, a
        add     a, a
        add     a, b
        ld      hl, grid_gz
        xor     (hl)
        and     1
        rlca : rlca : rlca : rlca
        ld      (cur_shade_jit), a

        ld      a, 64
        ld      (cur_diam), a
        call    emit_cell_sphere

        xor     a
        ld      (cur_shade_jit), a
        pop     hl
        ld      (cell_base_y), hl

        ; Emit stacked peak/pillar circles on even (hx, hz) cells (matches Ring 1)
        ld      a, (grid_gx)
        ld      hl, grid_gz
        or      (hl)
        and     1
        jp      nz, .next_col
        jr      .emit_peak_tiers

.ring1_emit:
        ; --- Ring 1 (Mid Detail, D = 128 + stacked small summit circles) ---
        ld      a, 128
        ld      (cur_diam), a
        call    emit_cell_sphere

.emit_peak_tiers:
        ; 1. Check for sparse PROTRUDING ROCK PILLAR (proc_feat == 2) in valleys/rivers
        ld      a, (proc_feat)
        cp      2
        jr      nz, .do_mountain_peaks
        ld      b, 5
        ld      iy, pillar_tier_table
.pillar_loop:
        ld      hl, cur_max_spheres
        ld      a, (vis_count)
        cp      (hl)
        ret     nc
        push    bc
        ld      a, (iy+0)
        ld      hl, (cell_base_y)
        add     hl, a
        ld      (cell_base_y), hl
        ld      a, (iy+1)
        ld      (cur_diam), a
        ld      a, (is_underwater)
        or      a
        jr      nz, .pil_mat_done
        ld      a, 24
        ld      (cur_pat_add), a
        ld      a, $80                  ; Dark Mountain Brown rock pillar
        ld      (cur_mat_row), a
.pil_mat_done:
        push    iy
        call    emit_cell_sphere
        pop     iy
        inc     iy
        inc     iy
        pop     bc
        djnz    .pillar_loop
        jp      .next_col

.do_mountain_peaks:
        ; 2. Crisp tapering small-circle mountain summits
        ld      a, (cell_tiers)
        or      a
        jp      z, .next_col

        ld      b, a
        ld      c, 1
        ld      iy, peak_tier_table
.tier_loop:
        ld      hl, cur_max_spheres
        ld      a, (vis_count)
        cp      (hl)
        ret     nc

        push    bc
        ld      a, (iy+0)
        ld      hl, (cell_base_y)
        add     hl, a
        ld      (cell_base_y), hl

        ld      a, (iy+1)
        ld      (cur_diam), a

        ld      a, (is_underwater)
        or      a
        jr      nz, .tier_mat_done

        ld      a, c
        cp      4
        jr      nc, .tier_tip
        cp      2
        jr      nc, .tier_dark_brown
        xor     a
        ld      (cur_pat_add), a
        ld      a, $C0                  ; Warm Mountain Brown
        ld      (cur_mat_row), a
        jr      .tier_mat_done
.tier_dark_brown:
        ld      a, 24
        ld      (cur_pat_add), a
        ld      a, $80                  ; Dark Mountain Brown
        ld      (cur_mat_row), a
        jr      .tier_mat_done
.tier_tip:
        ld      a, 24
        ld      (cur_pat_add), a
        ld      a, $C0                  ; Light Rocky Brown summit tip
        ld      (cur_mat_row), a

.tier_mat_done:
        push    iy
        call    emit_cell_sphere
        pop     iy
        inc     iy
        inc     iy
        pop     bc
        inc     c
        djnz    .tier_loop

.next_col:
        ; Step incremental yaw coordinates (22 T-states instead of 4x mul_s16_trig!)
        ld      hl, (inc_cur_tx)
        ld      de, (inc_dtx_col)
        add     hl, de
        ld      (inc_cur_tx), hl

        ld      hl, (inc_cur_tz)
        ld      de, (inc_dtz_col)
        add     hl, de
        ld      (inc_cur_tz), hl

        ld      hl, (grid_gx)
        ld      de, (grid_gx_step)
        add     hl, de
        ld      (grid_gx), hl
        ld      a, (grid_x_rem)
        dec     a
        ld      (grid_x_rem), a
        jp      nz, .col_loop

        ld      hl, (grid_gz)
        ld      de, (grid_gz_step)
        add     hl, de
        ld      (grid_gz), hl
        ld      a, (grid_z_rem)
        dec     a
        ld      (grid_z_rem), a
        jp      nz, .row_loop
        ret

; Tightly stacked alpine peak table: (dy_step_up, sphere_diameter)
; Steps <= 24 world units so adjacent 8x-clamped (128px) circles NEVER separate at point-blank!
peak_tier_table:
        db 48, 96
        db 24, 80
        db 22, 64
        db 20, 48

; Tightly stacked rock pillar / sea-stack table: (dy_step_up, diameter)
; Steps <= 22 world units (<= 110px at dz=32 < 128px 8x max!) -> 100% joined up close!
pillar_tier_table:
        db 48, 66
        db 22, 58
        db 20, 50
        db 18, 42
        db 16, 34

; ----------------------------------------------------------------------------
; emit_cell_sphere
; Transforms (cell_tx, cell_base_y - cam_y, cell_tz) through Pitch + 360-deg Roll,
; perspective projects with (cur_diam << cur_diam_shift), clips, and buckets.
; ----------------------------------------------------------------------------
emit_cell_sphere:
        ld      hl, (cell_tx)
        ld      (cur_dx), hl
        ld      hl, (cell_tz)
        ld      (cur_dz), hl

        ld      hl, (cell_base_y)
        ld      de, (cam_y)
        or      a
        sbc     hl, de
        ld      (cur_dy), hl

        ld      a, (cam_pitch)
        or      a
        jr      z, .skip_pitch

        ld      hl, (cur_dy)
        ld      a, (pitch_cos_lo)
        ld      c, a
        ld      a, (pitch_cos_flags)
        ld      b, a
        call    mul_s16_trig
        ld      (tmp_term), hl

        ld      hl, (cur_dz)
        ld      a, (pitch_sin_lo)
        ld      c, a
        ld      a, (pitch_sin_flags)
        ld      b, a
        call    mul_s16_trig
        ex      de, hl
        ld      hl, (tmp_term)
        or      a
        sbc     hl, de
        ld      (tmp_tx), hl

        ld      hl, (cur_dy)
        ld      a, (pitch_sin_lo)
        ld      c, a
        ld      a, (pitch_sin_flags)
        ld      b, a
        call    mul_s16_trig
        ld      (tmp_term), hl

        ld      hl, (cur_dz)
        ld      a, (pitch_cos_lo)
        ld      c, a
        ld      a, (pitch_cos_flags)
        ld      b, a
        call    mul_s16_trig
        ld      de, (tmp_term)
        add     hl, de
        ld      (cur_dz), hl
        ld      hl, (tmp_tx)
        ld      (cur_dy), hl
.skip_pitch:

        ld      hl, (cur_dz)
        bit     7, h
        ret     nz
        ld      de, Z_FAR + 1
        or      a
        sbc     hl, de
        ret     nc
        add     hl, de
        ld      a, h
        or      a
        jr      nz, .dz_ok
        ld      a, l
        cp      Z_NEAR
        ret     c
.dz_ok:
        ex      de, hl
        ld      b, Z_SHIFT
        bsrl    de, b
        ld      a, e
        ld      (cur_z_idx), a

        ld      a, (cam_roll)
        or      a
        jr      nz, .do_roll
        ld      hl, (cur_dx)
        ld      (cur_rx), hl
        ld      hl, (cur_dy)
        ld      (cur_ry), hl
        jr      .roll_done
.do_roll:
        ld      hl, (cur_dx)
        ld      a, (roll_cos_lo)
        ld      c, a
        ld      a, (roll_cos_flags)
        ld      b, a
        call    mul_s16_trig
        ld      (tmp_term), hl

        ld      hl, (cur_dy)
        ld      a, (roll_sin_lo)
        ld      c, a
        ld      a, (roll_sin_flags)
        ld      b, a
        call    mul_s16_trig
        ex      de, hl
        ld      hl, (tmp_term)
        or      a
        sbc     hl, de
        ld      (cur_rx), hl

        ld      hl, (cur_dx)
        ld      a, (roll_sin_lo)
        ld      c, a
        ld      a, (roll_sin_flags)
        ld      b, a
        call    mul_s16_trig
        ld      (tmp_term), hl

        ld      hl, (cur_dy)
        ld      a, (roll_cos_lo)
        ld      c, a
        ld      a, (roll_cos_flags)
        ld      b, a
        call    mul_s16_trig
        ld      de, (tmp_term)
        add     hl, de
        ld      (cur_ry), hl
.roll_done:

        ld      a, (cur_z_idx)
        ld      l, a
        ld      h, high INV_Z_LO
        ld      c, (hl)
        inc     h
        ld      b, (hl)

        ld      a, (cur_diam)
        call    mul_u8_u88_clamp128
        ld      hl, cur_diam_shift
        ld      e, (hl)
        inc     e
        dec     e
        jr      z, .diam_ready
.shift_diam:
        cp      65
        jr      nc, .clamp_128
        add     a, a
        dec     e
        jr      nz, .shift_diam
        jr      .diam_ready
.clamp_128:
        ld      a, 128
.diam_ready:
        ld      (cur_screen_r), a

        ld      hl, (cur_rx)
        call    mul_s16_u88
        ld      de, SCREEN_CX
        add     hl, de
        ld      a, (cur_screen_r)
        ld      e, a
        ld      d, high RAD_OFFSET_LUT
        ld      a, (de)
        ld      (cur_offset), a
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de

        push    hl
        ld      de, 127
        add     hl, de
        ld      a, h
        cp      2
        jp      nc, .cull_pop
        cp      1
        jr      nz, .x_ok
        ld      a, l
        cp      low 447
        jp      nc, .cull_pop
.x_ok:
        pop     hl
        ld      (cur_sx), hl

        ld      hl, (cur_ry)
        call    mul_s16_u88
        ex      de, hl
        ld      hl, SCREEN_CY
        or      a
        sbc     hl, de
        ld      a, (cur_offset)
        ld      e, a
        ld      d, 0
        or      a
        sbc     hl, de

        push    hl
        ld      de, 127
        add     hl, de
        ld      a, h
        cp      2
        jp      nc, .cull_pop
        cp      1
        jr      nz, .y_ok
        ld      a, l
        cp      low 383
        jp      nc, .cull_pop
.y_ok:
        pop     hl
        ld      (cur_sy), hl

        ld      a, (vis_count)
        ld      e, a

        ld      hl, (cur_sx)
        ld      d, high VIS_ATTR0
        ld      a, l
        ld      (de), a

        ld      a, h
        and     1
        ld      b, a
        ld      a, (cur_z_idx)
        ld      l, a
        ld      h, high FOG_LUT
        ld      a, (hl)                 ; Base 4-step depth shade ($00, $10, $20, $30)
        ld      hl, cur_shade_jit
        add     a, (hl)                 ; Apply subtle per-sub-circle shade offset (+$00 or +$10)
        cp      $40
        jr      c, .shade_ok
        ld      a, $30                  ; Clamp within this material's 4-row shade block!
.shade_ok:
        ld      hl, cur_mat_row
        or      (hl)
        ld      hl, cur_rot_a2
        or      (hl)                    ; Apply hardware 90-deg rotation bits (Attr2 bits 3-1)!
        or      b
        ld      d, high VIS_ATTR2
        ld      (de), a

        ld      a, e
        add     a, low VIS_ATTR1
        ld      l, a
        ld      h, high VIS_ATTR1
        ld      a, (cur_sy)
        ld      (hl), a

        ld      a, (cur_screen_r)
        ld      l, a
        ld      h, high RAD_ATTR3_LUT
        ld      a, (hl)
        ld      hl, cur_pat_add
        add     a, (hl)
        ld      hl, cur_rot_p3
        add     a, (hl)                 ; Apply 0/30/60-deg baked angle bank offset!
        ld      b, a
        ld      a, e
        add     a, low VIS_ATTR3
        ld      l, a
        ld      h, high VIS_ATTR3
        ld      (hl), b

        ld      a, (cur_screen_r)
        ld      l, a
        ld      h, high RAD_ATTR4_LUT
        ld      b, (hl)
        ld      a, (cur_sy + 1)
        and     1
        or      b
        ld      l, e
        ld      h, high VIS_ATTR4
        ld      (hl), a

        ld      a, (cur_z_idx)
        srl     a
        srl     a
        ld      l, a
        ld      h, high BUCKET_HEAD
        ld      b, (hl)
        ld      (hl), e

        ld      a, e
        add     a, low SORT_NEXT
        ld      l, a
        ld      h, high SORT_NEXT
        ld      (hl), b

        ld      a, e
        inc     a
        ld      (vis_count), a
        ret

.cull_pop:
        pop     hl
        ret
