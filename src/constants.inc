; ============================================================================
; constants.inc - Hardware registers, memory map, and engine constants
; Sphere-Canyon Flight Engine (ZX Spectrum Next, 2 MB, Core 3.0.0+)
; ============================================================================

; --- NextReg definitions ---
NR_TURBO            EQU $07     ; Bits 1-0: 11 = 28 MHz
NR_PERIPH3          EQU $08     ; Bit 6 = disable RAM/IO contention
NR_L2_RAM_BANK      EQU $12     ; Layer 2 active 16 KB RAM bank
NR_L2_SHADOW_BANK   EQU $13     ; Layer 2 shadow 16 KB RAM bank
NR_TRANSP_GLOBAL    EQU $14     ; Global transparency colour ($E3 default)
NR_SPRITE_LAYERS    EQU $15     ; Sprite enable, over-border, layer priority
NR_L2_CLIP          EQU $18     ; Layer 2 clip window
NR_L2_SCROLL_Y      EQU $17     ; Layer 2 Y-scroll (Copper 2x scanline doubling!)
NR_CLIP_SPRITE      EQU $19     ; Sprite clip window
NR_PAL_INDEX        EQU $40     ; Palette index (0..255)
NR_PAL_CTRL         EQU $43     ; Palette select & auto-increment control
NR_PAL_VAL9         EQU $44     ; 9-bit RGB333 palette data (2 writes/entry)
NR_FALLBACK_COL     EQU $4A     ; Transparency fallback colour
NR_SPRITE_TRANSP    EQU $4B     ; Sprite transparency index (0 for 4-bit)
NR_MMU4             EQU $54     ; $8000-$9FFF 8 KB page register
NR_MMU5             EQU $55     ; $A000-$BFFF 8 KB page register
NR_COPPER_DATA8     EQU $60     ; Copper 8-bit data write
NR_COPPER_ADDR_LO   EQU $61     ; Copper address LSB
NR_COPPER_CTRL      EQU $62     ; Copper control + address MSB (bits 2-0)
NR_COPPER_DATA16    EQU $63     ; Copper 16-bit atomic data write
NR_L2_CONTROL       EQU $70     ; Layer 2 resolution control ($00 = 256x192 8-bit)

; --- Hardware I/O ports ---
PORT_ULA            EQU $FE     ; Border colour (bits 2-0) & keyboard
PORT_KEMPSTON       EQU $1F     ; Kempston joystick (R,L,D,U,F)
PORT_DMA            EQU $6B     ; ZXN DMA control port
PORT_LAYER2         EQU $123B   ; Layer 2 access & visibility port
PORT_NEXTREG_SEL    EQU $243B   ; NextReg select
PORT_NEXTREG_DAT    EQU $253B   ; NextReg read/write
PORT_SPRITE_SLOT    EQU $303B   ; Sprite attribute / pattern slot select
PORT_SPRITE_ATTR    EQU $57     ; Sprite attribute upload (5 bytes when E=1)
PORT_SPRITE_PAT     EQU $5B     ; Sprite pattern upload

; --- Memory map (fixed RAM) ---
; MMU2 ($4000-$5FFF): Page 10 (ULA screen $4000-$5AFF)
; MMU3 ($6000-$7FFF): Page 11 (Core engine code)
; MMU4 ($8000-$9FFF): Dynamic canyon window A (pages 32..47)
; MMU5 ($A000-$BFFF): Dynamic canyon window B (pages 32..47)
; MMU6 ($C000-$DFFF): Page 0  (Aligned LUTs, sprite buffer, sort buffers)
; MMU7 ($E000-$FFFF): Page 1  (Derived tables, state vars, stack, IM2)

PAGE_STARTUP_ASSETS EQU 16      ; Startup page A: sprite patterns 0..63 (8,192 B)
PAGE_STARTUP_B      EQU 17      ; Startup page B: sprite patterns 64..99 + palettes (5,632 B)
L2_BANK_A           EQU 9       ; Layer 2 Buffer A: 16 KB banks 9..11 (8 KB pages 18..23)
L2_BANK_B           EQU 12      ; Layer 2 Buffer B: 16 KB banks 12..14 (8 KB pages 24..29)
L2_PAGE_A           EQU 18
L2_PAGE_B           EQU 24
L2_TRANSP_COL       EQU $E3     ; Global transparency colour (reveals Copper sky!)
L2_CX               EQU 128     ; Layer 2 center X (aligns with Sprite SCREEN_CX = 160)
L2_CY               EQU 48      ; Layer 2 center Y in 256x96 (Copper 2x -> display line 96!)
CANYON_FIRST_PAGE   EQU 32      ; First 8 KB page of banked canyon data
CANYON_NUM_PAGES    EQU 16      ; 16 x 8 KB = 128 KB (pages 32..47, 65536 Z-loop)
CANYON_PAGE_MASK    EQU 15      ; CANYON_NUM_PAGES - 1 (power of 2 for fast wrap)

; --- Fixed RAM addresses in MMU6 (Page 0, $C000-$DFFF) ---
SIN_LO              EQU $C000   ; 256 B: low bytes of signed 8.8 sine
SIN_HI              EQU $C100   ; 256 B: high bytes of signed 8.8 sine
INV_Z_LO            EQU $C200   ; 256 B: low bytes of unsigned 8.8 fov/z
INV_Z_HI            EQU $C300   ; 256 B: high bytes of unsigned 8.8 fov/z
RADIUS_TO_SPRITE    EQU $C400   ; 516 B: [pat, sx, sy, offset] x 129 (for future enemy sprites)
FOG_LUT             EQU $C700   ; 256 B: quantized depth -> (fog_row << 4)
SPRITE_BUF          EQU $C800   ; 640 B: 128 hardware sprites (0..119 enemies, 120..127 HUD)

; Active visible hardware sprite pool (114 terrain; 114..119 water FX; 120..127 HUD)
MAX_SPHERES         EQU 114
VIS_ATTR0           EQU $CB00   ; 128 B (120 used): screen_x lo
VIS_ATTR1           EQU $CB80   ; 128 B (120 used): screen_y lo
VIS_ATTR2           EQU $CC00   ; 128 B (120 used): (fog_row << 4) | x_msb
VIS_ATTR3           EQU $CC80   ; 128 B (120 used): $C0 | (pat >> 1)
VIS_ATTR4           EQU $CD00   ; 128 B (120 used): $80 | (n6<<6) | (sx<<3) | (sy<<1) | y_msb
SORT_NEXT           EQU $CD80   ; 128 B (120 used): next sphere index in bucket ($FF = end)
BUCKET_HEAD         EQU $CE00   ; 64 B: head index per depth bucket (0..63, $FF = empty)

; Derived fast-lookup tables built at startup from RADIUS_TO_SPRITE (MMU6)
RAD_ATTR3_LUT       EQU $CF00   ; 129 B: pre-baked $C0 | (pat >> 1)
RAD_ATTR4_LUT       EQU $D000   ; 129 B: pre-baked $80 | ((pat&1)<<6) | (sx<<3) | (sy<<1)
RAD_OFFSET_LUT      EQU $D100   ; 129 B: pre-baked center_offset_px (8,16,32,64)
ROLL_ROT_PAT        EQU $D200   ; 256 B: cam_roll -> Attr3 offset (0, 8, or 16)
ROLL_ROT_ATTR2      EQU $D300   ; 256 B: cam_roll -> Attr2 rot bits ($00, $0E, $0C, $02)

; --- Fixed RAM addresses in MMU7 (Page 1, $E000-$FFFF) ---
VARS_BASE           EQU $E000
STACK_TOP           EQU $FB00
IM2_ISR_ADDR        EQU $FCFC
IM2_TABLE_ADDR      EQU $FD00

; --- Projection & 3-Ring Nested LOD world parameters ---
; Universal half-grid coordinates (hx, hz): 1 unit = 32 world units (x = hx<<5, z = hz<<5)
SCREEN_CX           EQU 160     ; Center X in 320x256 over-border sprite space (32 + 128)
SCREEN_CY           EQU 128     ; Center Y in 320x256 over-border sprite space (32 + 96)
Z_NEAR              EQU 16      ; Point-blank near clip (matches 0-distance collision!)
Z_FAR               EQU 2040    ; Full horizon draw distance (outer LOD ring)
Z_SHIFT             EQU 3       ; dz >> 3 -> 0..255 index into INV_Z_LUT / FOG_LUT

RING0_SIZE          EQU 7       ; Pass 1: 7x7 = 49 close small circles (S=32, D=64, step=1)
RING0_HALF          EQU 3
RING0_STEP          EQU 1

RING1_SIZE          EQU 7       ; Pass 2: 7x7 mid-field ring (skips Ring-0 core, S=64, D=128)
RING1_HALF          EQU 3
RING1_STEP          EQU 2

RING2_SIZE          EQU 9       ; Pass 3: 9x9 far horizon ring (skips Ring-1 core, S=128, D=256)
RING2_HALF          EQU 4
RING2_STEP          EQU 4

; --- HUD & Water FX pattern indices (96..101; 102..127 = 26 slots free for enemies!) ---
PAT_HUD_RETICLE     EQU 96
PAT_HUD_HORIZON     EQU 97
PAT_HUD_SPEED       EQU 98
PAT_HUD_CHEVRON     EQU 99
PAT_FX_BUBBLE       EQU 100
PAT_FX_FOAM         EQU 101
