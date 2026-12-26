; ============================================================================
; fx.asm - Water Transition Visual FX (Bubbles & White Foam Splash)
;          + AY-3-8912 Sound Effects (Bubble Bloops & White-Noise Splash)
;
; Uses hardware sprite slots 114..119 (6 particles, rendered above terrain
; and below cockpit HUD 120..127) and AY-3-8912 Channel A ($FFFD / $BFFD).
; ============================================================================

FX_MAX_PARTICLES    EQU 6
FX_FIRST_SLOT       EQU 114

; ----------------------------------------------------------------------------
; fx_init - Silences AY audio and clears FX particle state
; ----------------------------------------------------------------------------
fx_init:
        xor     a
        ld      (fx_mode), a
        ld      (fx_timer), a
        ld      (sfx_mode), a
        ld      (sfx_timer), a
        ld      (prev_is_underwater), a
        ld      a, 28
        ld      (uw_bubble_cd), a

        ; Silence AY-3-8912 Channel A/B/C
        ld      de, ($07 << 8) | %00111111  ; Reg 7: all tone & noise OFF
        call    ay_write
        ld      de, ($08 << 8) | 0          ; Reg 8: Ch A volume = 0
        call    ay_write
        ld      de, ($09 << 8) | 0          ; Reg 9: Ch B volume = 0
        call    ay_write
        ld      de, ($0A << 8) | 0          ; Reg 10: Ch C volume = 0
        call    ay_write
        ret

; ----------------------------------------------------------------------------
; fx_update - Detects submerge/breach transitions, updates particles & AY audio
; ----------------------------------------------------------------------------
fx_update:
        ; 1. Detect transition between above-water (0) and underwater (1)
        ld      a, (is_underwater)
        ld      hl, prev_is_underwater
        cp      (hl)
        jr      z, .no_transition
        ld      (hl), a
        or      a
        jr      nz, .trigger_submerge

        ; --- Transition: Underwater -> Above Water = WHITE FOAM SPLASH! ---
        call    fx_start_splash
        jr      .no_transition

.trigger_submerge:
        ; --- Transition: Above Water -> Underwater = RISING BUBBLES! ---
        call    fx_start_bubbles

.no_transition:
        ; 1b. Periodic ambient underwater bubbles every ~1 second while submerged!
        ld      a, (is_underwater)
        or      a
        jr      z, .step_fx_particles
        ld      a, (fx_timer)
        or      a
        jr      nz, .step_fx_particles
        ld      hl, uw_bubble_cd
        dec     (hl)
        jr      nz, .step_fx_particles
        ld      (hl), 25                ; ~1.0 second interval at 25 FPS
        call    fx_start_ambient_bubbles

.step_fx_particles:
        ; 2. Advance visual FX particles
        ld      a, (fx_timer)
        or      a
        jr      z, .update_sfx
        dec     a
        ld      (fx_timer), a

        ld      a, (fx_mode)
        cp      1
        jr      z, .step_bubbles

        ; --- Mode 2: White Foam Splash (ballistic arc + outward spray!) ---
        ld      ix, fx_particles
        ld      b, FX_MAX_PARTICLES
.sp_loop:
        ld      a, (ix+0)               ; X += vx
        add     a, (ix+2)
        ld      (ix+0), a
        ld      a, (ix+1)               ; Y += vy
        add     a, (ix+3)
        ld      (ix+1), a
        inc     (ix+3)                  ; Gravity: vy += 1 each frame!
        ld      de, 4
        add     ix, de
        djnz    .sp_loop
        jr      .update_sfx

.step_bubbles:
        ; --- Mode 1: Rising Bubbles (float upward + gentle sine-like wobble!) ---
        ld      ix, fx_particles
        ld      b, FX_MAX_PARTICLES
        ld      a, (fx_timer)
        and     3
        sub     2                       ; Wobble -2..+1
        ld      c, a
.bb_loop:
        ld      a, (ix+0)               ; X += wobble
        add     a, c
        ld      (ix+0), a
        ld      a, (ix+1)               ; Y += vy (upward)
        add     a, (ix+3)
        ld      (ix+1), a
        ; Alternate wobble sign per bubble so they drift independently
        ld      a, c
        neg
        ld      c, a
        ld      de, 4
        add     ix, de
        djnz    .bb_loop

.update_sfx:
        ; 3. Advance AY-3-8912 sound effects
        ld      a, (sfx_timer)
        or      a
        ret     z
        dec     a
        ld      (sfx_timer), a
        jr      nz, .sfx_active

        ; Silence AY Channel A when finished
        ld      de, ($08 << 8) | 0
        call    ay_write
        ld      de, ($07 << 8) | %00111111
        call    ay_write
        ret

.sfx_active:
        ld      a, (sfx_mode)
        cp      1
        jr      z, .sfx_bubbles

        ; --- SFX Mode 2: Rushing White-Noise Splash (PSHHHH!) ---
        ; Noise period sweeps 4 -> 26 as sfx_timer counts 24 -> 1
        ld      a, 28
        ld      hl, sfx_timer
        sub     (hl)                    ; 4..27
        ld      e, a
        ld      d, 6                    ; Reg 6: Noise period
        call    ay_write

        ; Volume decays 15 -> 1 smoothly
        ld      a, (sfx_timer)
        srl     a
        add     a, 3
        cp      16
        jr      c, .sp_vol_ok
        ld      a, 15
.sp_vol_ok:
        ld      e, a
        ld      d, 8                    ; Reg 8: Ch A volume
        call    ay_write
        ret

.sfx_bubbles:
        ; --- SFX Mode 1: Playful Rising Bubble Bloops (bloop-bloop-bloop!) ---
        ; Every 4 frames starts a fresh upward pitch sweep (period drops fast!)
        ld      a, (sfx_timer)
        and     3                       ; 3, 2, 1, 0 within each bubble chirp
        ld      b, a
        ; Pitch period = 80 + (phase * 70) + ((sfx_timer & 4) * 16)
        ; Phase 3 (start of bloop) = low pitch (~290), Phase 0 (pop) = high pitch (~80)!
        ld      d, b
        ld      e, 68
        mul     d, e                    ; DE = phase * 68 (0..204)
        ld      hl, 76
        add     hl, de
        ld      a, (sfx_timer)
        and     12
        rlca : rlca                     ; 0..48 slight pitch variation per bubble
        ld      e, a
        ld      d, 0
        add     hl, de                  ; HL = 12-bit AY tone period

        ld      d, 0                    ; Reg 0: Ch A fine pitch
        ld      e, l
        call    ay_write
        ld      d, 1                    ; Reg 1: Ch A coarse pitch
        ld      e, h
        call    ay_write

        ; Soft volume envelope per bubble + overall fadeout
        ld      a, (sfx_timer)
        srl     a
        add     a, 2
        cp      13
        jr      c, .bb_vol_ok
        ld      a, 12
.bb_vol_ok:
        ld      e, a
        ld      d, 8                    ; Reg 8: Ch A volume
        call    ay_write
        ret

; ----------------------------------------------------------------------------
; fx_start_bubbles - Spawns 6 rising bubbles & starts AY bubble bloops
; ----------------------------------------------------------------------------
fx_start_bubbles:
        ld      a, 1
        ld      (fx_mode), a
        ld      (sfx_mode), a
        ld      a, 54                   ; Float smoothly all the way up the screen (~2.2 s)
        ld      (fx_timer), a
        ld      a, 28
        ld      (sfx_timer), a

        ; Copy initial bubble positions/velocities
        ld      hl, fx_bubble_init_tbl
        ld      de, fx_particles
        ld      bc, FX_MAX_PARTICLES * 4
        ldir

        ; Enable AY Ch A tone + soft noise
        ld      de, ($06 << 8) | 12     ; Reg 6: gentle water murmur noise
        call    ay_write
        ld      de, ($07 << 8) | %00110110  ; Reg 7: Ch A tone ON + noise ON
        call    ay_write
        ret

; ----------------------------------------------------------------------------
; fx_start_ambient_bubbles - Periodic gentle underwater bubbles every ~1 sec
; (varied X offset + soft 8-frame bubble bloop)
; ----------------------------------------------------------------------------
fx_start_ambient_bubbles:
        ld      a, 1
        ld      (fx_mode), a
        ld      (sfx_mode), a
        ld      a, 42
        ld      (fx_timer), a
        ld      a, 10                   ; Short soft ambient bloop
        ld      (sfx_timer), a

        ; Copy bubble table and shift X by pseudo-random jitter so each stream differs
        ld      hl, fx_bubble_init_tbl
        ld      de, fx_particles
        ld      bc, FX_MAX_PARTICLES * 4
        ldir

        ld      a, (vblank_flag)
        and     31
        sub     16                      ; -16..+15 px horizontal shift
        ld      c, a
        ld      ix, fx_particles
        ld      b, FX_MAX_PARTICLES
.amb_jit:
        ld      a, (ix+0)
        add     a, c
        ld      (ix+0), a
        ld      de, 4
        add     ix, de
        djnz    .amb_jit

        ld      de, ($06 << 8) | 14
        call    ay_write
        ld      de, ($07 << 8) | %00110110
        call    ay_write
        ret

; ----------------------------------------------------------------------------
; fx_start_splash - Spawns 6 white foam bursts & starts AY white-noise splash
; ----------------------------------------------------------------------------
fx_start_splash:
        ld      a, 2
        ld      (fx_mode), a
        ld      (sfx_mode), a
        ld      a, 24
        ld      (fx_timer), a
        ld      a, 24
        ld      (sfx_timer), a

        ; Copy initial white foam splash positions/velocities
        ld      hl, fx_splash_init_tbl
        ld      de, fx_particles
        ld      bc, FX_MAX_PARTICLES * 4
        ldir

        ; Enable AY Ch A pure white noise (tone OFF)
        ld      de, ($06 << 8) | 4      ; Reg 6: crisp initial splash spray
        call    ay_write
        ld      de, ($07 << 8) | %00110111  ; Reg 7: Ch A noise ONLY
        call    ay_write
        ld      de, ($08 << 8) | 15     ; Reg 8: full splash volume
        call    ay_write
        ret

; Initial particle tables: [x, y, vx, vy] x 6
fx_bubble_init_tbl:
        db  68, 212,  0, -4
        db 104, 226,  0, -3
        db 142, 206,  0, -5
        db 178, 222,  0, -4
        db 214, 210,  0, -3
        db 246, 228,  0, -5

fx_splash_init_tbl:
        db  84, 174, -3, -8
        db 116, 166, -2, -10
        db 144, 162, -1, -11
        db 172, 162,  1, -11
        db 200, 166,  2, -10
        db 232, 174,  3, -8

; ----------------------------------------------------------------------------
; fx_build_sprites - Writes FX particles into hardware sprite slots 114..119
; ----------------------------------------------------------------------------
fx_build_sprites:
        ld      iy, SPRITE_BUF + (FX_FIRST_SLOT * 5)
        ld      a, (fx_timer)
        or      a
        jr      z, .hide_all_fx

        ; Choose pattern: PAT_FX_BUBBLE (100) for mode 1, PAT_FX_FOAM (101) for mode 2
        ; Both render at crisp 1x scale so droplets & bubbles stay fine and delicate!
        ld      a, (fx_mode)
        cp      1
        jr      z, .use_bubble_pat
        ld      c, PAT_FX_FOAM
        ld      d, %00000000            ; 1x scale: ~100 fine tiny white splash particles!
        jr      .pat_ok
.use_bubble_pat:
        ld      c, PAT_FX_BUBBLE
        ld      d, %00000000            ; 1x scale: small delicate rising bubbles!
.pat_ok:
        ; Precompute Attr 3 and Attr 4 base
        ld      a, c
        srl     a
        or      $C0
        ld      (fx_tmp_a3), a

        ld      a, c
        and     1
        rrca : rrca                     ; N6 in bit 6
        or      $80                     ; H = 1 (4-bit mode)
        or      d                       ; Scale bits
        ld      (fx_tmp_a4), a

        ld      ix, fx_particles
        ld      b, FX_MAX_PARTICLES
.fx_spr_loop:
        ; Hide particle if Y < 28 or Y > 235
        ld      a, (ix+1)
        cp      28
        jr      c, .hide_one
        cp      236
        jr      nc, .hide_one

        ld      a, (ix+0)               ; X (0..255)
        ld      (iy+0), a
        ld      a, (ix+1)               ; Y (28..235)
        ld      (iy+1), a
        xor     a                       ; Palette row 0, X_msb = 0
        ld      (iy+2), a
        ld      a, (fx_tmp_a3)
        ld      (iy+3), a
        ld      a, (fx_tmp_a4)
        ld      (iy+4), a
        jr      .next_fx_spr

.hide_one:
        xor     a
        ld      (iy+0), a
        ld      (iy+1), a
        ld      (iy+2), a
        ld      (iy+3), $40             ; V=0, E=1 (hidden 5-byte slot)
        ld      (iy+4), a

.next_fx_spr:
        ld      de, 4
        add     ix, de
        ld      de, 5
        add     iy, de
        djnz    .fx_spr_loop
        ret

.hide_all_fx:
        ld      b, FX_MAX_PARTICLES
.hide_loop:
        xor     a
        ld      (iy+0), a
        ld      (iy+1), a
        ld      (iy+2), a
        ld      (iy+3), $40
        ld      (iy+4), a
        ld      de, 5
        add     iy, de
        djnz    .hide_loop
        ret

; ----------------------------------------------------------------------------
; ay_write - Write E to AY-3-8912 register D (ports $FFFD / $BFFD)
; Clobbers: BC
; ----------------------------------------------------------------------------
ay_write:
        ld      bc, $FFFD
        out     (c), d
        ld      b, $BF
        out     (c), e
        ret
