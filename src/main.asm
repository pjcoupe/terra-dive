; ============================================================================
; main.asm - Sphere-Canyon Flight Engine (ZX Spectrum Next, 2 MB, Core 3.0.0+)
;
; Assembled with SjASMPlus v1.24+:
;   sjasmplus --nologo src/main.asm
; Produces:
;   build/sphere_canyon.nex (NEX V1.2, 2 MB RAM flag set, Core 3.0.0+)
; ============================================================================

        DEVICE ZXSPECTRUMNEXT

        INCLUDE "src/constants.inc"

; ----------------------------------------------------------------------------
; MMU3 (Page 11, $6000-$7FFF): Fixed Core Engine Code
; ----------------------------------------------------------------------------
        MMU 3, 11
        ORG $6000

start_main:
        di
        ld      sp, STACK_TOP

        ; 1. Lock CPU to 28 MHz (NextReg $07 = $03)
        nextreg NR_TURBO, $03

        ; 2. Disable RAM & I/O contention (NextReg $08 bit 6 = 1)
        ;    Read-modify-write NextReg $08 to preserve other peripheral bits
        ld      bc, PORT_NEXTREG_SEL
        ld      a, NR_PERIPH3
        out     (c), a
        inc     b                       ; $253B
        in      a, (c)
        or      $40                     ; Bit 6: disable RAM contention
        out     (c), a

        ; 3. Clear ULA screen ($4000-$5AFF) to 0 (paper 0, ink 0 -> Copper sky)
        ld      hl, $4000
        ld      de, $4001
        ld      bc, $1AFF
        ld      (hl), 0
        ldir
        xor     a
        out     (PORT_ULA), a           ; Border 0 (Copper sky gradient)

        ; 4. Install IM2 VBlank interrupt handler in fixed high RAM ($FCFC / $FD00)
        call    setup_im2

        ; 5. Initialize engine state variables
        call    init_state

        ; 6. Initialize hardware sprites, patterns, RGB333 palette, and radius LUTs
        call    sprites_init

        ; 7. Initialize Copper background gradient (Fallback Colour $4A)
        call    copper_init

        ; 8. Initialize 32-column ULA Row 0 telemetry bar (SPD, THR, HDG, PWR, ALT)
        call    hud_bar_init

        ei

; ============================================================================
; Main 50/60 Hz Flight Loop
; ============================================================================
main_loop:
        ; Sync to vertical blank (IM2 increments vblank_flag)
        call    wait_vblank

        ; Optional border-colour frame profiler:
        ;   Blue  (1) = VBlank sprite burst upload
        ;   Red   (2) = Input + 3D transform + 360-deg roll + depth sort
        ;   Black (0) = Idle / CPU headroom (shows Copper sky gradient)
        ld      a, (debug_border)
        or      a
        jr      z, .no_dbg_1
        ld      a, 1                    ; Blue: sprite upload
        out     (PORT_ULA), a
.no_dbg_1:
        ; Upload previous frame's staged 128 sprites (640 bytes) to port $57
        call    sprites_upload_all
        ; Select active Sprite Palette (0 = above water, 1 = underwater)
        ld      a, (is_underwater)
        or      a
        jr      z, .pal_above
        nextreg NR_PAL_CTRL, %00001000  ; Bit 3 = 1 -> Sprite Palette 1 (underwater)
        jr      .pal_done
.pal_above:
        nextreg NR_PAL_CTRL, %00000000  ; Bit 3 = 0 -> Sprite Palette 0 (above water)
.pal_done:
        ; Update Copper horizon / Snell's window if pitch or underwater state changed
        call    copper_update_horizon
        ; Update top telemetry bar (SPD, THR, HDG, PWR, ALT)
        call    hud_bar_update

        ld      a, (debug_border)
        or      a
        jr      z, .no_dbg_2
        ld      a, 2                    ; Red: transform + roll + depth sort
        out     (PORT_ULA), a
.no_dbg_2:
        ; Read controls & update camera physics
        call    input_update

        ; Stream banked canyon slices, transform, depth-sort, and stage next frame
        call    engine_render_frame

        ; Handle brief red border flash on terrain / cliff / pillar / cave impact
        ld      a, (hit_flash)
        or      a
        jr      z, .no_hit_flash
        dec     a
        ld      (hit_flash), a
        ld      a, 2                    ; Red impact flash!
        out     (PORT_ULA), a
        jr      main_loop
.no_hit_flash:
        ld      a, (debug_border)
        or      a
        jr      z, .clear_hit_border
        xor     a                       ; Black (0): back to sky (shows CPU headroom)
        out     (PORT_ULA), a
        jr      main_loop
.clear_hit_border:
        xor     a
        out     (PORT_ULA), a
        jr      main_loop

; ----------------------------------------------------------------------------
; setup_im2 - Installs a tiny VBlank ISR at $FCFC and 257-byte vector table at $FD00
; ----------------------------------------------------------------------------
setup_im2:
        ; Fill 257-byte vector table at $FD00..$FE00 with $FC (-> $FCFC)
        ld      hl, IM2_TABLE_ADDR
        ld      de, IM2_TABLE_ADDR + 1
        ld      bc, 256
        ld      (hl), $FC
        ldir

        ; Copy ISR code to $FCFC
        ld      hl, im2_isr_template
        ld      de, IM2_ISR_ADDR
        ld      bc, im2_isr_template_end - im2_isr_template
        ldir

        ld      a, high IM2_TABLE_ADDR
        ld      i, a
        im      2
        ret

im2_isr_template:
        push    af
        ld      a, (vblank_flag)
        inc     a
        ld      (vblank_flag), a
        pop     af
        ei
        reti
im2_isr_template_end:

; ----------------------------------------------------------------------------
; wait_vblank - Halts CPU cleanly until next VBlank interrupt
; ----------------------------------------------------------------------------
wait_vblank:
        ld      hl, vblank_flag
        ld      a, (hl)
.wait:
        halt
        cp      (hl)
        jr      z, .wait
        ret

; ----------------------------------------------------------------------------
; init_state - Sets initial flight camera and control state
; ----------------------------------------------------------------------------
init_state:
        ld      hl, 0
        ld      (cam_x), hl
        ld      hl, 260                 ; Clean open-air starting altitude above canyon rims
        ld      (cam_y), hl
        ld      hl, 0
        ld      (cam_z), hl
        xor     a
        ld      (cam_roll), a           ; Level wings (0..255)
        ld      (cam_pitch), a          ; Level pitch (-28..+28)
        ld      (cam_yaw), a            ; Facing +Z (full 360-deg 0..255)
        ld      (vblank_flag), a
        ld      (debug_border), a       ; Press 'B' to toggle frame-time border bars
        ld      (key_b_prev), a
        ld      (key_n_prev), a
        ld      (kemp_state), a
        ld      hl, $5A3C               ; Default deterministic world seed (press N for new)
        ld      (world_seed), hl

        ; Spawn safely in open air (+120 above terrain at spawn (0, 0..2))
        ld      a, 1
        ld      (lod_ring), a
        ld      b, 0
        ld      c, 2
        call    eval_solid_at_bc        ; HL = solid_top right ahead of spawn
        ld      de, 120
        add     hl, de
        ld      (cam_y), hl
        ld      hl, 15984               ; 2-byte power/fuel (displays 999)
        ld      (ship_fuel), hl
        xor     a
        ld      (is_underwater), a
        ld      (hit_flash), a
        ld      a, 14                   ; Cruising forward speed & throttle
        ld      (cam_speed), a
        ld      (cam_throttle), a
        ret

; --- Include engine modules in fixed MMU3 ($6000-$7FFF) ---
        INCLUDE "src/math.asm"
        INCLUDE "src/copper.asm"
        INCLUDE "src/sprites.asm"
        INCLUDE "src/hud_bar.asm"
        INCLUDE "src/input.asm"
        INCLUDE "src/procedural.asm"
        INCLUDE "src/engine.asm"

        ASSERT $ < $8000, "Core engine code overflowed MMU3 ($6000-$7FFF)!"

; ----------------------------------------------------------------------------
; MMU6 (Page 0, $C000-$DFFF): Fixed Aligned Lookup Tables
; ----------------------------------------------------------------------------
        MMU 6, 0

        ORG SIN_LO
        INCBIN "build/sin_lut.bin"      ; 512 B ($C000-$C1FF: SIN_LO + SIN_HI)

        ORG INV_Z_LO
        INCBIN "build/inv_z_lut.bin"    ; 512 B ($C200-$C3FF: INV_Z_LO + INV_Z_HI)

        ORG RADIUS_TO_SPRITE
        INCBIN "build/radius_lut.bin"   ; 516 B ($C400-$C603: RADIUS_TO_SPRITE[0..128])

        ORG FOG_LUT
        INCBIN "build/fog_lut.bin"      ; 256 B ($C700-$C7FF: FOG_LUT[0..255])

; ----------------------------------------------------------------------------
; MMU7 (Page 1, $E000-$FFFF): Fixed State Variables, Stack, IM2
; ----------------------------------------------------------------------------
        MMU 7, 1
        ORG VARS_BASE

vblank_flag:        db 0
debug_border:       db 0
key_b_prev:         db 0
key_n_prev:         db 0
kemp_state:         db 0
key_row_qwert:      db 0
key_row_asdfg:      db 0
prev_copper_pitch:  db 0
prev_copper_uw:     db $FF
cur_horizon_y:      db 96
is_underwater:      db 0
cur_pat_add:        db 0
cur_mat_row:        db 0
ship_fuel:          dw 15984
cam_throttle:       db 14
speed_tick:         db 0
hit_flash:          db 0
prev_cam_x:         dw 0
prev_cam_y:         dw 0
prev_cam_z:         dw 0
col_base_y:         dw 0
col_solid_top:      dw 0
col_arch_bot:       dw 0
col_arch_top:       dw 0
col_tiers:          db 0
col_nose_hx:        db 0
col_nose_hz:        db 0
col_feat_best:      db 0
col_probe_hx:       db 0
col_probe_hz:       db 0
col_x_cnt:          db 0
col_z_cnt:          db 0

world_seed:         dw $5A3C
proc_h1:            dw 0
proc_h2:            dw 0
proc_t1:            dw 0
proc_peak_val:      db 0
proc_biome:         db 0
proc_shore_var:     db 0
proc_river_abs:     db 0
proc_feat:          db 0
proc_massif_lo:     db 0
proc_massif_hi:     db 0

grid_gx_start:      dw 0
grid_gx:            dw 0
grid_gx_step:       dw 1
grid_gz:            dw 0
grid_gz_step:       dw 1
grid_x_rem:         db 0
grid_z_rem:         db 0
r0_hx_min:          dw 0
r0_hz_min:          dw 0
r1_hx_min:          dw 0
r1_hz_min:          dw 0
hole_x_min:         dw 0
hole_z_min:         dw 0
hole_span:          db 0
tmp_ahead:          dw 0
lod_ring:           db 0
lod_grid_size:      db 5
cur_diam_shift:     db 0
row_dz:             dw 0
tmp_tz:             dw 0
cur_diam:           db 0
cell_tx:            dw 0
cell_tz:            dw 0
cell_base_y:        dw 0
cell_tiers:         db 0

cam_x:              dw 0
cam_y:              dw 0
cam_z:              dw 0
cam_roll:           db 0
cam_pitch:          db 0
cam_yaw:            db 0
cam_speed:          db 0

roll_sin_lo:        db 0
roll_sin_flags:     db 0
roll_cos_lo:        db 0
roll_cos_flags:     db 0
yaw_sin_lo:         db 0
yaw_sin_flags:      db 0
yaw_cos_lo:         db 0
yaw_cos_flags:      db 0
pitch_sin_lo:       db 0
pitch_sin_flags:    db 0
pitch_cos_lo:       db 0
pitch_cos_flags:    db 0

vis_count:          db 0
tmp_rad_idx:        db 0
cur_z_idx:          db 0
cur_screen_r:       db 0
cur_offset:         db 0
cur_dx:             dw 0
cur_dy:             dw 0
cur_dz:             dw 0
cur_rx:             dw 0
cur_ry:             dw 0
cur_sx:             dw 0
cur_sy:             dw 0
tmp_term:           dw 0
tmp_tx:             dw 0
hud_dx:             dw 0
hud_dy:             dw 0
hud_hy:             dw 0

; ----------------------------------------------------------------------------
; Page 16 (Startup-only assets, mapped briefly to MMU4 during sprites_init)
; ----------------------------------------------------------------------------
        MMU 4, PAGE_STARTUP_ASSETS
        ORG $8000

ASSET_SPHERES_4BIT:
        INCBIN "build/spheres_4bit.bin" ; 2,048 B (patterns  0..15: land/seabed)
ASSET_HUD_4BIT:
        INCBIN "build/hud_4bit.bin"     ;   512 B (patterns 16..19: cockpit HUD)
ASSET_WATER_4BIT:
        INCBIN "build/water_4bit.bin"   ; 2,048 B (patterns 20..35: blue water)
ASSET_PALETTE:
        INCBIN "build/palette.bin"      ;   512 B (Sprite Palette 0: above water)
ASSET_PALETTE_UW:
        INCBIN "build/palette_uw.bin"   ;   512 B (Sprite Palette 1: underwater)

; ----------------------------------------------------------------------------
; Export .NEX V1.2 binary (Core 3.0.0+, 2 MB RAM required)
; ----------------------------------------------------------------------------
        SAVENEX OPEN "build/terra-dive.nex", start_main, STACK_TOP
        SAVENEX CORE 3, 0, 0
        SAVENEX CFG 0, 0, 0, 1          ; border=0, filehandle=0, preserve=0, 2MB=1
        SAVENEX AUTO
        SAVENEX CLOSE
