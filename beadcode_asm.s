; =============================================================================
; KITSUNE'S BINARY BEAD DESIGNER 2026 - COMMODORE 64 (6502 ASSEMBLY EDITION)
; =============================================================================
; Target  : Completely stock original Commodore 64 (6510/6502, 64KB RAM,
;           VIC-II 40x25 text mode, stock KERNAL ROM, 1541 Dev 8, Prt Dev 4).
; Build   : ca65 --cpu 6502 beadcode_asm.s && ld65 -C c64_prg.cfg ...
; Start   : LOAD "BEADCODE",8  ->  RUN   (or LOAD "BEADCODE",8,1 -> RUN)
;
; Memory Map:
;   $0801 - $080F : BASIC V2 auto-start stub (10 SYS 2064)
;   $0810 - $2FFF : Pure 6502 machine code (CODE)
;   $3000 - $37FF : Custom 8x8 Tall-Bead Loom Charset (copied from Char ROM)
;   $3800 - $5FFF : Read-Only Strings, Tables & Custom Glyph Bitmaps (RODATA)
;   $6000 - $67FF : Runtime RAM buffers & state variables (BSS)
;
; Zero Page Usage:
;   ONLY $FB, $FC, $FD, $FE (official user-reserved ZP; 100% KERNAL-safe)
; =============================================================================

        .setcpu "6502"
        .macpack longbranch

; -----------------------------------------------------------------------------
; Stock Commodore 64 Hardware & KERNAL Constants
; -----------------------------------------------------------------------------
CPU_PORT        = $01
SCREEN_RAM      = $0400
COLOR_RAM       = $D800
CHAR_ROM_LO     = $D800         ; Lowercase/Uppercase ROM charset (2KB)
CHAR_RAM        = $3000         ; Custom RAM charset (VIC Bank 0, $D018=$1C)

VIC_MEMPTR      = $D018         ; $1C = Screen $0400, Charset $3000
VIC_BORDER      = $D020
VIC_BG          = $D021

; Safe User Zero Page Pointers
ZP0_LO          = $FB
ZP0_HI          = $FC
ZP1_LO          = $FD
ZP1_HI          = $FE

; Stock C64 KERNAL Jump Table
K_READST        = $FFB7
K_SETLFS        = $FFBA
K_SETNAM        = $FFBD
K_OPEN          = $FFC0
K_CLOSE         = $FFC3
K_CHKIN         = $FFC6
K_CHKOUT        = $FFC9
K_CLRCHN        = $FFCC
K_CHRIN         = $FFCF
K_CHROUT        = $FFD2
K_GETIN         = $FFE4

; C64 VIC-II Colors
COL_BLACK       = 0
COL_WHITE       = 1
COL_RED         = 2
COL_CYAN        = 3
COL_GREEN       = 5
COL_BLUE        = 6
COL_YELLOW      = 7
COL_ORANGE      = 8
COL_DGREY       = 11
COL_LBLUE       = 14
COL_LGREY       = 15

; Custom Loom Screen Codes (installed in $3000 + code*8)
CH_BLK_BEAD     = $78           ; Tall rounded Black bead (6x8 cylinder)
CH_WHT_BEAD     = $79           ; Tall rounded White bead (6x8 with sheen)
CH_WARP         = $7A           ; Seamless 1px vertical warp thread
CH_HRULE        = $7B           ; Crisp horizontal divider bar
CH_ARROW        = $7C           ; Active weaving tracker arrow (>)
CH_SHUTTLE      = $7D           ; Moving status bar bead shuttle
CH_CARET        = $7E           ; Decoder tray upward cursor (^)
CH_EMPTY        = $7F           ; Empty decoder bead slot outline

MAX_MSG_LEN     = 240
MAX_TITLE_LEN   = 24
MAX_FNAME_LEN   = 12

; =============================================================================
; 2-Byte PRG Load Address ($0801)
; =============================================================================
        .segment "LOADADDR"
        .word $0801

; =============================================================================
; BASIC V2 Auto-Start Stub: 10 SYS 2064 ($0810)
; =============================================================================
        .segment "STARTUP"
        .word basic_end         ; $0801: pointer to next BASIC line ($080B)
        .word 10                ; $0803: line number 10
        .byte $9E               ; $0805: SYS token
        .byte "2064"            ; $0806: "2064" = $0810
        .byte $00               ; $080A: end of BASIC line
basic_end:
        .word $0000             ; $080B: end of BASIC program
        .byte $00, $00, $00     ; $080D-$080F: pad cleanly to $0810

; =============================================================================
; MAIN CODE ($0810)
; =============================================================================
        .segment "CODE"

entry_main:
        ; Set pleasant stock C64 palette (Dark Grey border, Classic Blue bg)
        lda #COL_DGREY
        sta VIC_BORDER
        lda #COL_BLUE
        sta VIC_BG

        ; Initialize defaults & busy shuttle state
        lda #$00
        sta INVERT_FLAG
        sta CHAR_MODE           ; 0 = ASCII (PC compatible)
        sta DEC_LEN
        sta DEC_POS
        sta SPIN_IDX
        sta SHUTTLE_X
        sta REV_MASK
        lda #$01
        sta SHUTTLE_DIR
        sta GUIDE_PAGE
        sta ACTIVE_ROW
        sta TOP_ROW
        lda #$08
        sta DISK_DEV
        lda #$07
        sta PRT_SA              ; 7 = Upper/Lower Commodore printer SA

        ; Set default filename "HELLO.KBBD"
        ldx #$00
@copy_fn:
        lda str_def_fname,x
        sta FNAME_BUF,x
        beq @fn_done
        inx
        bne @copy_fn
@fn_done:
        stx FNAME_LEN

        ; Draw initial frame & status bar before copying custom charset
        jsr draw_screen_frame
        lda #<str_init_chr
        ldy #>str_init_chr
        jsr set_status_msg

        ; Copy stock Lowercase/Uppercase ROM charset ($D800-$DFFF) to $3000
        ; and install our 8 custom tall-bead loom glyphs ($78-$7F)
        jsr init_custom_charset

        ; Activate custom charset at $3000 (Screen $0400 -> $D018 = $1C)
        lda #$1C
        sta VIC_MEMPTR

        ; Load default sample ("Hello C64") & compute initial stats
        jsr load_demo_sample

; =============================================================================
; MAIN MENU LOOP
; =============================================================================
main_menu:
        jsr draw_screen_frame

        ; Subtitle on row 1
        lda #1
        ldx #2
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_subtitle
        ldy #>str_subtitle
        jsr print_str

        ; Miniature visual 'K' bead logo (ASCII $4B = 01001011) on row 3
        lda #3
        ldx #2
        ldy #COL_LGREY
        jsr set_cursor_xy
        lda #<str_logo_lbl
        ldy #>str_logo_lbl
        jsr print_str

        lda #3
        ldx #12
        jsr calc_row_col_ptrs
        lda #$4B                ; 'K'
        jsr draw_beads_at_zp

        lda #3
        ldx #30
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_logo_dim
        ldy #>str_logo_dim
        jsr print_str

        lda #4
        jsr draw_hrule

        ; Project summary (rows 5-7)
        lda #5
        ldx #1
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_lbl_proj
        ldy #>str_lbl_proj
        jsr print_str
        lda #<TITLE_BUF
        ldy #>TITLE_BUF
        jsr print_str

        lda #6
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_lbl_rows
        ldy #>str_lbl_rows
        jsr print_str
        lda MSG_LEN
        ldx #$00
        jsr print_u16_trim

        lda #<str_lbl_beads
        ldy #>str_lbl_beads
        jsr print_str
        lda TOT_BEADS_LO
        ldx TOT_BEADS_HI
        jsr print_u16_trim

        lda INVERT_FLAG
        bne @menu_inv
        lda #<str_pol_norm
        ldy #>str_pol_norm
        jmp @menu_pol_p
@menu_inv:
        lda #<str_pol_inv
        ldy #>str_pol_inv
@menu_pol_p:
        jsr print_str

        lda #7
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_lbl_mode
        ldy #>str_lbl_mode
        jsr print_str
        lda CHAR_MODE
        bne @menu_pet
        lda #<str_mode_asc
        ldy #>str_mode_asc
        jmp @menu_mode_p
@menu_pet:
        lda #<str_mode_pet
        ldy #>str_mode_pet
@menu_mode_p:
        jsr print_str

        lda #<str_lbl_dev
        ldy #>str_lbl_dev
        jsr print_str
        lda DISK_DEV
        ldx #$00
        jsr print_u16_trim
        lda #<str_lbl_prt4
        ldy #>str_lbl_prt4
        jsr print_str

        lda #8
        jsr draw_hrule

        ; Menu items (rows 10-19)
        lda #10
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_m1
        ldy #>str_m1
        jsr print_str

        lda #11
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_m2
        ldy #>str_m2
        jsr print_str

        lda #12
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_m3
        ldy #>str_m3
        jsr print_str

        lda #13
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_m4
        ldy #>str_m4
        jsr print_str

        lda #14
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_m5
        ldy #>str_m5
        jsr print_str

        lda #15
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_m6
        ldy #>str_m6
        jsr print_str

        lda #16
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_m7
        ldy #>str_m7
        jsr print_str

        lda #17
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_m8
        ldy #>str_m8
        jsr print_str

        lda #19
        ldx #2
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_mq
        ldy #>str_mq
        jsr print_str

        lda #21
        jsr draw_hrule

        lda #22
        ldx #2
        ldy #COL_LGREY
        jsr set_cursor_xy
        lda #<str_menu_hint
        ldy #>str_menu_hint
        jsr print_str

        lda #<str_stat_ready
        ldy #>str_stat_ready
        jsr set_status_msg

@menu_wait:
        jsr wait_key_upper
        cmp #'1'
        beq @go_s1
        cmp #'2'
        beq @go_s2
        cmp #'3'
        beq @go_s3
        cmp #'4'
        beq @go_s4
        cmp #'5'
        beq @go_s5
        cmp #'6'
        beq @go_s6
        cmp #'7'
        beq @go_s7
        cmp #'8'
        beq @go_s8
        cmp #'Q'
        beq @go_quit
        jmp @menu_wait

@go_s1: jmp screen_edit
@go_s2: jmp screen_pattern
@go_s3: jmp screen_decode
@go_s4: jmp screen_stats
@go_s5: jmp screen_guide
@go_s6: jmp screen_disk
@go_s7: jmp screen_print
@go_s8: jmp screen_options
@go_quit:
        jmp quit_to_basic

; =============================================================================
; SCREEN 1: ENTER / EDIT MESSAGE & PROJECT TITLE
; =============================================================================
screen_edit:
        jsr draw_screen_frame
        lda #1
        ldx #6
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s1_hdr
        ldy #>str_s1_hdr
        jsr print_str

        lda #3
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s1_tlbl
        ldy #>str_s1_tlbl
        jsr print_str

        lda #4
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<TITLE_BUF
        ldy #>TITLE_BUF
        jsr print_str

        lda #6
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s1_mlbl
        ldy #>str_s1_mlbl
        jsr print_str
        lda MSG_LEN
        ldx #$00
        jsr print_u16_trim
        lda #<str_s1_mmax
        ldy #>str_s1_mmax
        jsr print_str

        jsr draw_msg_preview

        lda #15
        jsr draw_hrule

        lda #16
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s1_o1
        ldy #>str_s1_o1
        jsr print_str

        lda #17
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s1_o2
        ldy #>str_s1_o2
        jsr print_str

        lda #18
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s1_o3
        ldy #>str_s1_o3
        jsr print_str

        lda #19
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s1_o4
        ldy #>str_s1_o4
        jsr print_str

        lda #20
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s1_o5
        ldy #>str_s1_o5
        jsr print_str

        lda #21
        ldx #2
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s1_o6
        ldy #>str_s1_o6
        jsr print_str

        lda #<str_s1_stat
        ldy #>str_s1_stat
        jsr set_status_msg

@s1_key:
        jsr wait_key_upper
        cmp #'M'
        beq @s1_menu
        cmp #$03                ; RUN/STOP
        beq @s1_menu
        cmp #'V'
        beq @s1_view
        cmp #'T'
        beq @s1_title
        cmp #'E'
        beq @s1_newmsg
        cmp #'A'
        beq @s1_appmsg
        cmp #'S'
        beq @s1_sample
        cmp #'C'
        beq @s1_clear
        jmp @s1_key

@s1_menu:
        jmp main_menu
@s1_view:
        jmp screen_pattern
@s1_sample:
        jsr load_demo_sample
        jmp screen_edit
@s1_clear:
        lda #$00
        sta MSG_LEN
        sta BLK_CNT_LO
        sta BLK_CNT_HI
        sta WHT_CNT_LO
        sta WHT_CNT_HI
        sta TOT_BEADS_LO
        sta TOT_BEADS_HI
        lda #$01
        sta ACTIVE_ROW
        sta TOP_ROW
        jmp screen_edit

@s1_title:
        lda #<str_ed_title
        ldy #>str_ed_title
        jsr set_status_msg
        lda #4
        sta EDIT_ROW
        lda #1
        sta EDIT_COL
        lda #MAX_TITLE_LEN
        sta EDIT_MAX
        lda #<TITLE_BUF
        sta EDIT_PTR_LO
        lda #>TITLE_BUF
        sta EDIT_PTR_HI
        jsr edit_single_line
        jmp screen_edit

@s1_newmsg:
        lda #$00
        sta MSG_LEN
@s1_appmsg:
        lda #<str_ed_msg
        ldy #>str_ed_msg
        jsr set_status_msg
        jsr edit_message_buf
        lda #<str_stat_enc
        ldy #>str_stat_enc
        jsr set_status_msg
        lda #$01
        sta ACTIVE_ROW
        sta TOP_ROW
        jsr compute_bead_stats
        jmp screen_edit

; Draw MSG_BUF preview across rows 7-13 (38 chars/row, up to 240 chars)
draw_msg_preview:
        ldx #7
@clr_p:
        txa
        jsr clear_row
        inx
        cpx #14
        bne @clr_p

        lda MSG_LEN
        bne @has_msg
        lda #7
        ldx #1
        ldy #COL_LGREY
        jsr set_cursor_xy
        lda #<str_empty
        ldy #>str_empty
        jsr print_str
        rts
@has_msg:
        lda #$00
        sta TMP_IDX
        lda #7
        sta TMP_ROW
        lda #1
        sta TMP_COL
@mp_loop:
        ldx TMP_IDX
        cpx MSG_LEN
        bcs @mp_done
        lda TMP_ROW
        cmp #14
        bcs @mp_done
        lda TMP_ROW
        ldx TMP_COL
        jsr calc_row_col_ptrs
        ldx TMP_IDX
        lda MSG_BUF,x
        jsr ascii_to_scrcode
        ldy #$00
        sta (ZP0_LO),y
        lda #COL_WHITE
        sta (ZP1_LO),y

        inc TMP_IDX
        inc TMP_COL
        lda TMP_COL
        cmp #39
        bcc @mp_loop
        lda #1
        sta TMP_COL
        inc TMP_ROW
        jmp @mp_loop
@mp_done:
        rts

; Interactive multi-line message editor directly into MSG_BUF (up to 240 bytes)
edit_message_buf:
        jsr draw_msg_preview
@em_redraw_cur:
        ; Compute cursor row/col for MSG_LEN (38 chars per row starting at row 7)
        lda MSG_LEN
        ldx #7
@em_div:
        cmp #38
        bcc @em_got_rc
        sec
        sbc #38
        inx
        jmp @em_div
@em_got_rc:
        clc
        adc #1
        sta TMP_COL
        stx TMP_ROW
        cpx #14
        bcs @em_wait
        txa
        ldx TMP_COL
        jsr calc_row_col_ptrs
        ldy #$00
        lda #$A0                ; Solid cursor block
        sta (ZP0_LO),y
        lda #COL_YELLOW
        sta (ZP1_LO),y
@em_wait:
        jsr wait_key_raw
        cmp #$0D                ; RETURN
        beq @em_exit
        cmp #$03                ; RUN/STOP
        beq @em_exit
        cmp #$14                ; DEL
        beq @em_del
        ; Convert key to ASCII (or PETSCII if CHAR_MODE=1)
        jsr key_to_msg_byte
        bcc @em_wait            ; Carry clear = ignored key
        ldx MSG_LEN
        cpx #MAX_MSG_LEN
        bcs @em_wait
        sta MSG_BUF,x
        inc MSG_LEN
        jsr draw_msg_preview
        jmp @em_redraw_cur

@em_del:
        lda MSG_LEN
        beq @em_wait
        dec MSG_LEN
        jsr draw_msg_preview
        jmp @em_redraw_cur

@em_exit:
        jsr draw_msg_preview
        rts

; =============================================================================
; SCREEN 2: VIEW PATTERN & LINE-BY-LINE WEAVING TRACKER
; =============================================================================
screen_pattern:
        lda MSG_LEN
        bne @sp_has
        lda #<str_no_msg
        ldy #>str_no_msg
        jsr set_status_msg
        jmp screen_edit

@sp_has:
        ; Clamp ACTIVE_ROW and TOP_ROW (1-based)
        lda ACTIVE_ROW
        bne @sp_c1
        lda #$01
        sta ACTIVE_ROW
@sp_c1:
        lda MSG_LEN
        cmp ACTIVE_ROW
        bcs @sp_c2
        sta ACTIVE_ROW
@sp_c2:
        lda TOP_ROW
        bne @sp_c3
        lda #$01
        sta TOP_ROW
@sp_c3:
        lda ACTIVE_ROW
        cmp TOP_ROW
        bcs @sp_c4
        sta TOP_ROW
@sp_c4:
        lda TOP_ROW
        clc
        adc #12
        cmp ACTIVE_ROW
        bcs @sp_full
        lda ACTIVE_ROW
        sec
        sbc #12
        sta TOP_ROW

@sp_full:
        jsr draw_screen_frame

        ; Header row 1: title + polarity
        lda #1
        ldx #1
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<TITLE_BUF
        ldy #>TITLE_BUF
        jsr print_str_max20
        lda INVERT_FLAG
        bne @sp_hi
        lda #<str_pol_norm
        ldy #>str_pol_norm
        jmp @sp_hp
@sp_hi:
        lda #<str_pol_inv
        ldy #>str_pol_inv
@sp_hp:
        jsr print_str

        ; Column header row 3
        lda #3
        ldx #0
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_pat_cols
        ldy #>str_pat_cols
        jsr print_str

        lda #4
        jsr draw_hrule
        lda #18
        jsr draw_hrule
        lda #22
        jsr draw_hrule

        lda #23
        ldx #0
        ldy #COL_LGREY
        jsr set_cursor_xy
        lda #<str_pat_keys
        ldy #>str_pat_keys
        jsr print_str

@sp_draw_rows:
        lda #<str_stat_draw
        ldy #>str_stat_draw
        jsr set_status_msg

        lda #$00
        sta TMP_IDX             ; 0..12 viewport row offset
@sp_rloop:
        lda TMP_IDX
        clc
        adc #5
        sta TMP_ROW             ; screen row 5..17
        jsr clear_row

        lda TOP_ROW
        clc
        adc TMP_IDX             ; 1-based pattern row index
        cmp MSG_LEN
        beq @sp_do_row
        bcs @sp_next_r
@sp_do_row:
        sta TMP_VAL             ; 1-based row number
        lda TMP_ROW
        ldx TMP_VAL
        jsr draw_pattern_row
        jsr tick_busy_fast
@sp_next_r:
        inc TMP_IDX
        lda TMP_IDX
        cmp #13
        bcc @sp_rloop

        jsr draw_tracker_callout
        jsr update_tracker_status

@sp_key:
        jsr wait_key_upper
        cmp #'M'
        beq @sp_menu
        cmp #$03
        beq @sp_menu
        cmp #'E'
        beq @sp_edit
        cmp #'I'
        beq @sp_invert
        cmp #$11                ; CRSR DOWN
        beq @sp_down
        cmp #'S'
        beq @sp_down
        cmp #$91                ; CRSR UP
        jeq @sp_up
        cmp #'W'
        jeq @sp_up
        cmp #$86                ; F3 (Page Down)
        jeq @sp_pgdn
        cmp #'>'
        jeq @sp_pgdn
        cmp #$85                ; F1 (Page Up)
        jeq @sp_pgup
        cmp #'<'
        jeq @sp_pgup
        jmp @sp_key

@sp_menu:
        jmp main_menu
@sp_edit:
        jmp screen_edit

@sp_invert:
        lda INVERT_FLAG
        eor #$01
        sta INVERT_FLAG
        lda #<str_stat_pol
        ldy #>str_stat_pol
        jsr set_status_msg
        jsr compute_bead_stats
        jmp @sp_full

@sp_down:
        lda ACTIVE_ROW
        cmp MSG_LEN
        bcs @sp_key
        ; Unhighlight old row
        sec
        sbc TOP_ROW
        clc
        adc #5
        ldx ACTIVE_ROW
        inc ACTIVE_ROW
        jsr draw_pattern_row
        ; Check if we scrolled past bottom of viewport
        lda TOP_ROW
        clc
        adc #12
        cmp ACTIVE_ROW
        bcs @sp_down_fast
        inc TOP_ROW
        jmp @sp_draw_rows
@sp_down_fast:
        lda ACTIVE_ROW
        sec
        sbc TOP_ROW
        clc
        adc #5
        ldx ACTIVE_ROW
        jsr draw_pattern_row
        jsr draw_tracker_callout
        jsr update_tracker_status
        jmp @sp_key

@sp_up:
        lda ACTIVE_ROW
        cmp #$02
        jcc @sp_key
        sec
        sbc TOP_ROW
        clc
        adc #5
        ldx ACTIVE_ROW
        dec ACTIVE_ROW
        jsr draw_pattern_row
        lda ACTIVE_ROW
        cmp TOP_ROW
        bcs @sp_up_fast
        dec TOP_ROW
        jmp @sp_draw_rows
@sp_up_fast:
        lda ACTIVE_ROW
        sec
        sbc TOP_ROW
        clc
        adc #5
        ldx ACTIVE_ROW
        jsr draw_pattern_row
        jsr draw_tracker_callout
        jsr update_tracker_status
        jmp @sp_key

@sp_pgdn:
        lda ACTIVE_ROW
        clc
        adc #13
        bcs @sp_pgdn_clamp
        cmp MSG_LEN
        bcc @sp_pgdn_ok
        beq @sp_pgdn_ok
@sp_pgdn_clamp:
        lda MSG_LEN
@sp_pgdn_ok:
        sta ACTIVE_ROW
        sta TOP_ROW
        jmp @sp_draw_rows

@sp_pgup:
        lda ACTIVE_ROW
        sec
        sbc #13
        bcc @sp_pgup_clamp
        beq @sp_pgup_clamp
        jmp @sp_pgup_ok
@sp_pgup_clamp:
        lda #$01
@sp_pgup_ok:
        sta ACTIVE_ROW
        sta TOP_ROW
        jmp @sp_draw_rows

; Draw Weaving Tracker callout box on rows 19-21
draw_tracker_callout:
        lda #19
        jsr clear_row
        lda #20
        jsr clear_row
        lda #21
        jsr clear_row

        lda #19
        ldx #1
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_pickup
        ldy #>str_pickup
        jsr print_str

        ldx ACTIVE_ROW
        dex
        lda MSG_BUF,x
        sta TMP_BYTE
        lda #$00
        sta TMP_BLK_ROW
        ldx #$00
@pk_loop:
        txa
        pha
        lda TMP_BYTE
        and bit_masks,x
        beq @pk_b0
        lda #$01
        jmp @pk_inv
@pk_b0:
        lda #$00
@pk_inv:
        eor INVERT_FLAG
        beq @pk_wht
        inc TMP_BLK_ROW
        lda #'B'
        jmp @pk_out
@pk_wht:
        lda #'W'
@pk_out:
        jsr put_char_cur
        pla
        tax
        cpx #$07
        beq @pk_done
        lda #'-'
        jsr put_char_cur
        inx
        jmp @pk_loop
@pk_done:
        ; Row 20: active row # and Black/White counts
        lda #20
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_act_row
        ldy #>str_act_row
        jsr print_str
        lda ACTIVE_ROW
        ldx #$00
        jsr print_u16_trim
        lda #'/'
        jsr put_char_cur
        lda MSG_LEN
        ldx #$00
        jsr print_u16_trim
        lda #<str_act_blk
        ldy #>str_act_blk
        jsr print_str
        lda TMP_BLK_ROW
        ldx #$00
        jsr print_u16_trim
        lda #<str_act_wht
        ldy #>str_act_wht
        jsr print_str
        lda #$08
        sec
        sbc TMP_BLK_ROW
        ldx #$00
        jsr print_u16_trim

        ; Row 21: needle pass reminder
        lda #21
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_needle_tip
        ldy #>str_needle_tip
        jsr print_str
        rts

update_tracker_status:
        lda #<str_stat_trk
        ldy #>str_stat_trk
        jsr set_status_msg
        rts

; =============================================================================
; SCREEN 3: DECODE BEADS (B & SPACEBAR)
; =============================================================================
screen_decode:
        jsr draw_screen_frame
        lda #1
        ldx #2
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s3_hdr
        ldy #>str_s3_hdr
        jsr print_str
        lda INVERT_FLAG
        bne @s3_hi
        lda #<str_pol_norm
        ldy #>str_pol_norm
        jmp @s3_hp
@s3_hi:
        lda #<str_pol_inv
        ldy #>str_pol_inv
@s3_hp:
        jsr print_str

        lda #3
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s3_tray
        ldy #>str_s3_tray
        jsr print_str

        lda #4
        ldx #5
        ldy #COL_LGREY
        jsr set_cursor_xy
        lda #<str_s3_bits
        ldy #>str_s3_bits
        jsr print_str

        lda #7
        jsr draw_hrule
        lda #8
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s3_dtxt
        ldy #>str_s3_dtxt
        jsr print_str

        lda #12
        jsr draw_hrule
        lda #13
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s3_drows
        ldy #>str_s3_drows
        jsr print_str

        lda #21
        jsr draw_hrule
        lda #22
        ldx #0
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s3_k1
        ldy #>str_s3_k1
        jsr print_str

        lda #23
        ldx #0
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s3_k2
        ldy #>str_s3_k2
        jsr print_str

        jsr draw_decode_tray
        jsr draw_decoded_text
        jsr draw_decoded_rows

        lda #<str_s3_stat
        ldy #>str_s3_stat
        jsr set_status_msg

@s3_key:
        jsr wait_key_upper
        cmp #'M'
        beq @s3_menu
        cmp #$03
        beq @s3_menu
        cmp #'B'
        beq @s3_blk
        cmp #' '
        beq @s3_wht
        cmp #$14                ; DEL
        jeq @s3_undo
        cmp #'C'
        jeq @s3_clr
        cmp #'I'
        jeq @s3_inv
        cmp #'U'
        jeq @s3_use
        jmp @s3_key

@s3_menu:
        jmp main_menu

@s3_blk:
        lda #$01
        jmp @s3_add
@s3_wht:
        lda #$00
@s3_add:
        ldx DEC_LEN
        cpx #MAX_MSG_LEN
        bcc @s3_space_ok
        lda #<str_s3_full
        ldy #>str_s3_full
        jsr set_status_msg
        jmp @s3_key
@s3_space_ok:
        ldx DEC_POS
        sta DEC_TRAY,x
        inc DEC_POS
        lda DEC_POS
        cmp #$08
        bcc @s3_partial

        ; Complete 8-bead byte!
        lda #$00
        sta TMP_BYTE
        ldx #$00
@s3_pack:
        lda DEC_TRAY,x
        eor INVERT_FLAG
        beq @s3_z
        lda TMP_BYTE
        ora bit_masks,x
        sta TMP_BYTE
@s3_z:
        inx
        cpx #$08
        bne @s3_pack

        ldx DEC_LEN
        lda TMP_BYTE
        sta DEC_BUF,x
        inc DEC_LEN
        lda #$00
        sta DEC_POS
        jsr draw_decode_tray
        jsr draw_decoded_text
        jsr draw_decoded_rows
        jmp @s3_key

@s3_partial:
        jsr draw_decode_tray
        jmp @s3_key

@s3_undo:
        lda DEC_POS
        beq @s3_undo_prev
        dec DEC_POS
        jsr draw_decode_tray
        jmp @s3_key
@s3_undo_prev:
        lda DEC_LEN
        jeq @s3_key
        dec DEC_LEN
        ldx DEC_LEN
        lda DEC_BUF,x
        sta TMP_BYTE
        ldx #$00
@s3_unpack:
        lda TMP_BYTE
        and bit_masks,x
        beq @s3_u0
        lda #$01
        jmp @s3_u1
@s3_u0:
        lda #$00
@s3_u1:
        eor INVERT_FLAG
        sta DEC_TRAY,x
        inx
        cpx #$08
        bne @s3_unpack
        lda #$07
        sta DEC_POS
        jsr draw_decode_tray
        jsr draw_decoded_text
        jsr draw_decoded_rows
        jmp @s3_key

@s3_clr:
        lda #$00
        sta DEC_LEN
        sta DEC_POS
        jsr draw_decode_tray
        jsr draw_decoded_text
        jsr draw_decoded_rows
        jmp @s3_key

@s3_inv:
        lda INVERT_FLAG
        eor #$01
        sta INVERT_FLAG
        lda #<str_stat_redec
        ldy #>str_stat_redec
        jsr set_status_msg
        ldx #$00
@s3_inv_loop:
        cpx DEC_LEN
        bcs @s3_inv_done
        lda DEC_BUF,x
        eor #$FF
        sta DEC_BUF,x
        txa
        pha
        jsr tick_busy_vis
        pla
        tax
        inx
        bne @s3_inv_loop
@s3_inv_done:
        jsr compute_bead_stats
        jmp screen_decode

@s3_use:
        lda DEC_LEN
        bne @s3_use_ok
        lda #<str_s3_none
        ldy #>str_s3_none
        jsr set_status_msg
        jmp @s3_key
@s3_use_ok:
        lda #<str_stat_copy
        ldy #>str_stat_copy
        jsr set_status_msg
        ldx #$00
@s3_cp:
        cpx DEC_LEN
        bcs @s3_cp_done
        lda DEC_BUF,x
        sta MSG_BUF,x
        txa
        pha
        jsr tick_busy_vis
        pla
        tax
        inx
        bne @s3_cp
@s3_cp_done:
        lda DEC_LEN
        sta MSG_LEN
        ldx #$00
@s3_ct:
        lda str_dec_title,x
        sta TITLE_BUF,x
        beq @s3_ct_done
        inx
        bne @s3_ct
@s3_ct_done:
        lda #$01
        sta ACTIVE_ROW
        sta TOP_ROW
        jsr compute_bead_stats
        jmp screen_pattern

; Draw 8-slot Decoder Tray on rows 5-6
draw_decode_tray:
        lda #5
        jsr clear_row
        lda #6
        jsr clear_row

        lda #5
        ldx #4
        jsr calc_row_col_ptrs

        ldx #$00
        ldy #$00
@dt_loop:
        ; Warp thread
        lda #CH_WARP
        sta (ZP0_LO),y
        lda #COL_CYAN
        sta (ZP1_LO),y
        iny

        cpx DEC_POS
        bcs @dt_empty
        lda DEC_TRAY,x
        beq @dt_wht
        lda #CH_BLK_BEAD
        sta (ZP0_LO),y
        lda #COL_BLACK
        sta (ZP1_LO),y
        jmp @dt_nxt
@dt_wht:
        lda #CH_WHT_BEAD
        sta (ZP0_LO),y
        lda #COL_WHITE
        sta (ZP1_LO),y
        jmp @dt_nxt
@dt_empty:
        lda #CH_EMPTY
        sta (ZP0_LO),y
        lda #COL_LGREY
        sta (ZP1_LO),y
@dt_nxt:
        iny
        inx
        cpx #$08
        bne @dt_loop

        ; Final 9th warp thread
        lda #CH_WARP
        sta (ZP0_LO),y
        lda #COL_CYAN
        sta (ZP1_LO),y

        ; Partial bit readout + (N/8) at row 5 col 23
        lda #5
        ldx #23
        ldy #COL_YELLOW
        jsr set_cursor_xy
        ldx #$00
@dt_bits:
        cpx DEC_POS
        bcs @dt_dash
        lda DEC_TRAY,x
        eor INVERT_FLAG
        clc
        adc #'0'
        jmp @dt_bout
@dt_dash:
        lda #'-'
@dt_bout:
        stx TMP_IDX
        jsr put_char_cur
        ldx TMP_IDX
        inx
        cpx #$08
        bne @dt_bits

        lda #' '
        jsr put_char_cur
        lda #'('
        jsr put_char_cur
        lda DEC_POS
        clc
        adc #'0'
        jsr put_char_cur
        lda #'/'
        jsr put_char_cur
        lda #'8'
        jsr put_char_cur
        lda #')'
        jsr put_char_cur

        ; Upward caret cursor on row 6 under active slot (col 5 + DEC_POS*2)
        lda DEC_POS
        asl a
        clc
        adc #5
        tax
        lda #6
        jsr calc_row_col_ptrs
        ldy #$00
        lda #CH_CARET
        sta (ZP0_LO),y
        lda #COL_YELLOW
        sta (ZP1_LO),y
        rts

; Draw decoded ASCII text on rows 9-11 (last 114 chars)
draw_decoded_text:
        lda #9
        jsr clear_row
        lda #10
        jsr clear_row
        lda #11
        jsr clear_row

        lda DEC_LEN
        bne @dtxt_has
        lda #9
        ldx #1
        ldy #COL_LGREY
        jsr set_cursor_xy
        lda #<str_s3_empty
        ldy #>str_s3_empty
        jsr print_str
        rts

@dtxt_has:
        lda #$00
        sta TMP_IDX
        lda DEC_LEN
        cmp #115
        bcc @dtxt_st
        sec
        sbc #114
        sta TMP_IDX
@dtxt_st:
        lda #9
        sta TMP_ROW
        lda #1
        sta TMP_COL
@dtxt_loop:
        ldx TMP_IDX
        cpx DEC_LEN
        bcs @dtxt_done
        lda TMP_ROW
        ldx TMP_COL
        jsr calc_row_col_ptrs
        ldx TMP_IDX
        lda DEC_BUF,x
        jsr ascii_to_scrcode
        ldy #$00
        sta (ZP0_LO),y
        lda #COL_WHITE
        sta (ZP1_LO),y
        inc TMP_IDX
        inc TMP_COL
        lda TMP_COL
        cmp #39
        bcc @dtxt_loop
        lda #1
        sta TMP_COL
        inc TMP_ROW
        jmp @dtxt_loop
@dtxt_done:
        rts

; Draw last 7 decoded rows on rows 14-20
draw_decoded_rows:
        ldx #14
@dr_clr:
        txa
        jsr clear_row
        inx
        cpx #21
        bne @dr_clr

        lda DEC_LEN
        beq @dr_done

        lda #$00
        sta TMP_IDX
        lda DEC_LEN
        cmp #$08
        bcc @dr_start
        sec
        sbc #$07
        sta TMP_IDX
@dr_start:
        lda #14
        sta TMP_ROW
@dr_loop:
        ldx TMP_IDX
        cpx DEC_LEN
        bcs @dr_done
        ; Print 1-based row number
        lda TMP_ROW
        ldx #1
        ldy #COL_LGREY
        jsr set_cursor_xy
        ldx TMP_IDX
        inx
        txa
        jsr print_u8_3dig

        ; Draw 9 warps + 8 beads at col 5
        lda TMP_ROW
        ldx #5
        jsr calc_row_col_ptrs
        ldx TMP_IDX
        lda DEC_BUF,x
        sta TMP_BYTE
        jsr draw_beads_at_zp

        ; Draw 8 bits at col 23
        lda TMP_ROW
        ldx #23
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda TMP_BYTE
        jsr print_8bits

        ; Hex at col 32
        lda TMP_ROW
        ldx #32
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda TMP_BYTE
        jsr print_hex_byte

        ; Char label at col 35
        lda TMP_ROW
        ldx #35
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda TMP_BYTE
        jsr print_char_label

        inc TMP_IDX
        inc TMP_ROW
        jmp @dr_loop
@dr_done:
        rts

; =============================================================================
; SCREEN 4: BEAD COUNTS & LOOM SIZING
; =============================================================================
screen_stats:
        jsr draw_screen_frame
        lda #1
        ldx #6
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s4_hdr
        ldy #>str_s4_hdr
        jsr print_str

        lda #<str_stat_calc
        ldy #>str_stat_calc
        jsr set_status_msg
        jsr compute_bead_stats

        lda #3
        ldx #2
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_lbl_proj
        ldy #>str_lbl_proj
        jsr print_str
        lda #<TITLE_BUF
        ldy #>TITLE_BUF
        jsr print_str

        lda #4
        jsr draw_hrule

        lda #5
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s4_w
        ldy #>str_s4_w
        jsr print_str

        lda #6
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s4_r
        ldy #>str_s4_r
        jsr print_str
        lda MSG_LEN
        ldx #$00
        jsr print_u16_trim
        lda #<str_s4_chars
        ldy #>str_s4_chars
        jsr print_str

        lda #7
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s4_t
        ldy #>str_s4_t
        jsr print_str
        lda TOT_BEADS_LO
        ldx TOT_BEADS_HI
        jsr print_u16_trim
        lda #<str_s4_beads
        ldy #>str_s4_beads
        jsr print_str

        ; Black beads + 10% spare
        lda #9
        ldx #2
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s4_bk
        ldy #>str_s4_bk
        jsr print_str
        lda BLK_CNT_LO
        ldx BLK_CNT_HI
        jsr print_u16_trim
        lda #<str_s4_sp
        ldy #>str_s4_sp
        jsr print_str
        lda BLK_CNT_LO
        ldx BLK_CNT_HI
        jsr add_10pct_u16
        jsr print_u16_trim
        lda #')'
        jsr put_char_cur

        ; White beads + 10% spare
        lda #10
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s4_wh
        ldy #>str_s4_wh
        jsr print_str
        lda WHT_CNT_LO
        ldx WHT_CNT_HI
        jsr print_u16_trim
        lda #<str_s4_sp
        ldy #>str_s4_sp
        jsr print_str
        lda WHT_CNT_LO
        ldx WHT_CNT_HI
        jsr add_10pct_u16
        jsr print_u16_trim
        lda #')'
        jsr put_char_cur

        lda #12
        jsr draw_hrule

        lda #13
        ldx #2
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s4_len
        ldy #>str_s4_len
        jsr print_str

        ; 11/0 Delica: mm = (MSG_LEN * 13 + 5) / 10
        lda #14
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s4_del
        ldy #>str_s4_del
        jsr print_str
        lda #13
        jsr print_loom_len

        ; 11/0 Seed: mm = (MSG_LEN * 15 + 5) / 10
        lda #15
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s4_sed
        ldy #>str_s4_sed
        jsr print_str
        lda #15
        jsr print_loom_len

        lda #16
        ldx #2
        ldy #COL_LGREY
        jsr set_cursor_xy
        lda #<str_s4_lw
        ldy #>str_s4_lw
        jsr print_str

        lda #18
        jsr draw_hrule

        lda #19
        ldx #2
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s4_bar
        ldy #>str_s4_bar
        jsr print_str

        ; Compute filled cells (0..32) = (BLK_CNT * 32 + TOT/2) / TOT
        lda #$00
        sta TMP_VAL
        lda MSG_LEN
        beq @s4_drawbar
        ; Multiply BLK_CNT by 32 (shift left 5)
        lda BLK_CNT_LO
        sta M16_LO
        lda BLK_CNT_HI
        sta M16_HI
        ldx #$05
@s4_shl:
        asl M16_LO
        rol M16_HI
        dex
        bne @s4_shl
        ; Add TOT_BEADS / 2
        lda TOT_BEADS_HI
        lsr a
        sta D16_HI
        lda TOT_BEADS_LO
        ror a
        clc
        adc M16_LO
        sta M16_LO
        lda M16_HI
        adc D16_HI
        sta M16_HI
        ; Divide M16 by TOT_BEADS (repeated subtraction, max 32 steps!)
        ldx #$00
@s4_div:
        lda M16_HI
        cmp TOT_BEADS_HI
        bcc @s4_div_done
        bne @s4_sub
        lda M16_LO
        cmp TOT_BEADS_LO
        bcc @s4_div_done
@s4_sub:
        lda M16_LO
        sec
        sbc TOT_BEADS_LO
        sta M16_LO
        lda M16_HI
        sbc TOT_BEADS_HI
        sta M16_HI
        inx
        cpx #32
        bcc @s4_div
@s4_div_done:
        stx TMP_VAL

@s4_drawbar:
        lda #20
        ldx #3
        jsr calc_row_col_ptrs
        ldy #$00
        lda #$1B                ; '['
        sta (ZP0_LO),y
        lda #COL_LGREY
        sta (ZP1_LO),y
        iny
        ldx #$00
@s4_bloop:
        cpx TMP_VAL
        bcc @s4_bblk
        lda #CH_WHT_BEAD
        sta (ZP0_LO),y
        lda #COL_WHITE
        sta (ZP1_LO),y
        jmp @s4_bnxt
@s4_bblk:
        lda #CH_BLK_BEAD
        sta (ZP0_LO),y
        lda #COL_BLACK
        sta (ZP1_LO),y
@s4_bnxt:
        iny
        inx
        cpx #32
        bne @s4_bloop
        lda #$1D                ; ']'
        sta (ZP0_LO),y
        lda #COL_LGREY
        sta (ZP1_LO),y

        lda #22
        ldx #2
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_any_menu
        ldy #>str_any_menu
        jsr print_str

        lda #<str_s4_stat
        ldy #>str_s4_stat
        jsr set_status_msg
        jsr wait_key_raw
        jmp main_menu

; Helper: A = tenths of mm per row (13 or 15). Prints "XXX MM (X.X IN)"
print_loom_len:
        sta TMP_BYTE
        ; M16 = MSG_LEN * TMP_BYTE
        lda #$00
        sta M16_LO
        sta M16_HI
        ldx TMP_BYTE
@pl_mul:
        beq @pl_m_done
        lda M16_LO
        clc
        adc MSG_LEN
        sta M16_LO
        bcc @pl_nc
        inc M16_HI
@pl_nc:
        dex
        bne @pl_mul
@pl_m_done:
        ; Add 5 and divide by 10 -> M16 = mm
        lda M16_LO
        clc
        adc #$05
        sta M16_LO
        bcc @pl_nc2
        inc M16_HI
@pl_nc2:
        jsr div_m16_by_10       ; M16 = mm
        lda M16_LO
        sta D16_LO              ; save mm
        lda M16_HI
        sta D16_HI

        lda D16_LO
        ldx D16_HI
        jsr print_u16_trim
        lda #<str_mm_open
        ldy #>str_mm_open
        jsr print_str

        ; Compute tenths of inch = (mm * 100 + 127) / 254
        ; Multiply D16 by 100 = D16*64 + D16*32 + D16*4
        lda #$00
        sta M16_LO
        sta M16_HI
        ldx #100
@pl_m100:
        lda M16_LO
        clc
        adc D16_LO
        sta M16_LO
        lda M16_HI
        adc D16_HI
        sta M16_HI
        dex
        bne @pl_m100
        ; Add 127
        lda M16_LO
        clc
        adc #127
        sta M16_LO
        bcc @pl_nc3
        inc M16_HI
@pl_nc3:
        ; Divide M16 by 254 -> quotient in X (max ~150)
        ldx #$00
@pl_d254:
        lda M16_HI
        bne @pl_s254
        lda M16_LO
        cmp #254
        bcc @pl_d254_done
@pl_s254:
        lda M16_LO
        sec
        sbc #254
        sta M16_LO
        bcs @pl_d254_n
        dec M16_HI
@pl_d254_n:
        inx
        bne @pl_d254
@pl_d254_done:
        ; Print X / 10, '.', X % 10
        stx M16_LO
        lda #$00
        sta M16_HI
        jsr div_m16_by_10       ; M16_LO = whole inches, A = tenths digit
        pha
        lda M16_LO
        ldx #$00
        jsr print_u16_trim
        lda #'.'
        jsr put_char_cur
        pla
        clc
        adc #'0'
        jsr put_char_cur
        lda #<str_in_close
        ldy #>str_in_close
        jsr print_str
        rts

; =============================================================================
; SCREEN 5: BUILT-IN BEAD LOOM WEAVING GUIDE (3 PAGES)
; =============================================================================
screen_guide:
        jsr draw_screen_frame
        lda #1
        ldx #4
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s5_hdr
        ldy #>str_s5_hdr
        jsr print_str
        lda GUIDE_PAGE
        clc
        adc #'0'
        jsr put_char_cur
        lda #<str_s5_of3
        ldy #>str_s5_of3
        jsr print_str

        lda GUIDE_PAGE
        cmp #$01
        jeq @g_p1
        cmp #$02
        jeq @g_p2
        jmp @g_p3

@g_p1:
        lda #3
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_g1_1
        ldy #>str_g1_1
        jsr print_str
        lda #4
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g1_2
        ldy #>str_g1_2
        jsr print_str
        lda #5
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g1_3
        ldy #>str_g1_3
        jsr print_str
        lda #6
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g1_4
        ldy #>str_g1_4
        jsr print_str

        ; Visual 9-warp + 8 custom tall-bead diagram on rows 8-11!
        lda #8
        ldx #2
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_g1_warps
        ldy #>str_g1_warps
        jsr print_str

        ; Draw 9 vertical warp threads on rows 9, 10, 11 at cols 3,6,9..27
        lda #9
        jsr draw_guide_warps
        lda #10
        jsr draw_guide_warps
        lda #11
        jsr draw_guide_warps

        ; Draw 8 tall beads for 'K' ($4B) between the 9 warps on row 10!
        ldx #$00
        lda #4
        sta TMP_COL
@g1_beads:
        stx TMP_IDX
        lda #10
        ldx TMP_COL
        jsr calc_row_col_ptrs
        ldx TMP_IDX
        lda #$4B
        and bit_masks,x
        beq @g1_bw
        lda #CH_BLK_BEAD
        ldx #COL_BLACK
        jmp @g1_bo
@g1_bw:
        lda #CH_WHT_BEAD
        ldx #COL_WHITE
@g1_bo:
        ldy #$00
        sta (ZP0_LO),y
        iny
        sta (ZP0_LO),y
        txa
        ldy #$00
        sta (ZP1_LO),y
        iny
        sta (ZP1_LO),y
        lda TMP_COL
        clc
        adc #$03
        sta TMP_COL
        ldx TMP_IDX
        inx
        cpx #$08
        bne @g1_beads

        lda #13
        ldx #1
        ldy #COL_LGREY
        jsr set_cursor_xy
        lda #<str_g1_5
        ldy #>str_g1_5
        jsr print_str
        lda #14
        ldx #1
        ldy #COL_LGREY
        jsr set_cursor_xy
        lda #<str_g1_6
        ldy #>str_g1_6
        jsr print_str
        lda #15
        ldx #1
        ldy #COL_LGREY
        jsr set_cursor_xy
        lda #<str_g1_7
        ldy #>str_g1_7
        jsr print_str
        lda #17
        ldx #1
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_g1_8
        ldy #>str_g1_8
        jsr print_str
        jmp @g_footer

@g_p2:
        lda #3
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_g2_1
        ldy #>str_g2_1
        jsr print_str
        lda #5
        ldx #1
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_g2_2
        ldy #>str_g2_2
        jsr print_str
        lda #6
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g2_3
        ldy #>str_g2_3
        jsr print_str
        lda #7
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g2_4
        ldy #>str_g2_4
        jsr print_str
        lda #9
        ldx #1
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_g2_5
        ldy #>str_g2_5
        jsr print_str
        lda #10
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g2_6
        ldy #>str_g2_6
        jsr print_str
        lda #11
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g2_7
        ldy #>str_g2_7
        jsr print_str
        lda #12
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g2_8
        ldy #>str_g2_8
        jsr print_str
        lda #14
        ldx #1
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_g2_9
        ldy #>str_g2_9
        jsr print_str
        lda #15
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g2_10
        ldy #>str_g2_10
        jsr print_str
        lda #16
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g2_11
        ldy #>str_g2_11
        jsr print_str
        lda #17
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g2_12
        ldy #>str_g2_12
        jsr print_str
        jmp @g_footer

@g_p3:
        lda #3
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_g3_1
        ldy #>str_g3_1
        jsr print_str
        lda #5
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g3_2
        ldy #>str_g3_2
        jsr print_str
        lda #6
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g3_3
        ldy #>str_g3_3
        jsr print_str
        lda #7
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g3_4
        ldy #>str_g3_4
        jsr print_str
        lda #8
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g3_5
        ldy #>str_g3_5
        jsr print_str
        lda #9
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g3_6
        ldy #>str_g3_6
        jsr print_str
        lda #11
        ldx #1
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_g3_7
        ldy #>str_g3_7
        jsr print_str
        lda #12
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g3_8
        ldy #>str_g3_8
        jsr print_str
        lda #13
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g3_9
        ldy #>str_g3_9
        jsr print_str
        lda #14
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g3_10
        ldy #>str_g3_10
        jsr print_str
        lda #15
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g3_11
        ldy #>str_g3_11
        jsr print_str
        lda #16
        ldx #1
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_g3_12
        ldy #>str_g3_12
        jsr print_str

@g_footer:
        lda #21
        jsr draw_hrule
        lda #22
        ldx #1
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_g_nav
        ldy #>str_g_nav
        jsr print_str
        lda #<str_s5_stat
        ldy #>str_s5_stat
        jsr set_status_msg

@g_key:
        jsr wait_key_upper
        cmp #'M'
        beq @g_menu
        cmp #$03
        beq @g_menu
        cmp #'N'
        beq @g_next
        cmp #' '
        beq @g_next
        cmp #$86
        beq @g_next
        cmp #'P'
        beq @g_prev
        cmp #$85
        beq @g_prev
        jmp @g_key
@g_menu:
        jmp main_menu
@g_next:
        inc GUIDE_PAGE
        lda GUIDE_PAGE
        cmp #$04
        bcc @g_go
        lda #$01
        sta GUIDE_PAGE
@g_go:  jmp screen_guide
@g_prev:
        dec GUIDE_PAGE
        bne @g_go
        lda #$03
        sta GUIDE_PAGE
        jmp screen_guide

; Draw 9 warp threads on row A at cols 3, 6, 9, ..., 27
draw_guide_warps:
        sta TMP_ROW
        lda #$03
        sta TMP_COL
        ldx #$09
@dgw:
        stx TMP_IDX
        lda TMP_ROW
        ldx TMP_COL
        jsr calc_row_col_ptrs
        ldy #$00
        lda #CH_WARP
        sta (ZP0_LO),y
        lda #COL_CYAN
        sta (ZP1_LO),y
        lda TMP_COL
        clc
        adc #$03
        sta TMP_COL
        ldx TMP_IDX
        dex
        bne @dgw
        rts

; =============================================================================
; SCREEN 6: DISK SAVE / LOAD / DIRECTORY / ERROR CHANNEL (KBBD-TXT-1 SEQ)
; =============================================================================
screen_disk:
        jsr draw_screen_frame
        lda #1
        ldx #3
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s6_hdr
        ldy #>str_s6_hdr
        jsr print_str

        lda #3
        ldx #2
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s6_dev
        ldy #>str_s6_dev
        jsr print_str
        lda DISK_DEV
        ldx #$00
        jsr print_u16_trim

        lda #4
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s6_fn
        ldy #>str_s6_fn
        jsr print_str
        lda #<FNAME_BUF
        ldy #>FNAME_BUF
        jsr print_str

        lda #5
        ldx #2
        ldy #COL_LGREY
        jsr set_cursor_xy
        lda #<str_s6_rows
        ldy #>str_s6_rows
        jsr print_str
        lda MSG_LEN
        ldx #$00
        jsr print_u16_trim

        lda #7
        jsr draw_hrule

        lda #9
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s6_s
        ldy #>str_s6_s
        jsr print_str
        lda #10
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s6_l
        ldy #>str_s6_l
        jsr print_str
        lda #11
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s6_d
        ldy #>str_s6_d
        jsr print_str
        lda #12
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s6_e
        ldy #>str_s6_e
        jsr print_str
        lda #14
        ldx #2
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s6_m
        ldy #>str_s6_m
        jsr print_str

        lda #16
        jsr draw_hrule

        lda #<str_s6_stat
        ldy #>str_s6_stat
        jsr set_status_msg

s6_key_loop:
        jsr wait_key_upper
        cmp #'M'
        beq @s6_menu
        cmp #$03
        beq @s6_menu
        cmp #'S'
        beq @s6_save
        cmp #'L'
        beq @s6_load
        cmp #'D'
        beq @s6_dir
        cmp #'E'
        beq @s6_err
        jmp s6_key_loop

@s6_menu:
        jmp main_menu
@s6_save:
        jmp disk_do_save
@s6_load:
        jmp disk_do_load
@s6_dir:
        jmp disk_do_dir
@s6_err:
        jsr read_drive_err
        lda #18
        jsr clear_row
        lda #18
        ldx #1
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<LINE_BUF
        ldy #>LINE_BUF
        jsr print_str
        jmp s6_key_loop

; --- Save KBBD-TXT-1 SEQ file to DISK_DEV ---
disk_do_save:
        lda MSG_LEN
        bne @ds_ask
        lda #<str_s6_nosv
        ldy #>str_s6_nosv
        jsr set_status_msg
        jmp s6_key_loop
@ds_ask:
        lda #18
        jsr clear_row
        lda #18
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s6_sfn
        ldy #>str_s6_sfn
        jsr print_str
        lda #19
        sta EDIT_ROW
        lda #1
        sta EDIT_COL
        lda #MAX_FNAME_LEN
        sta EDIT_MAX
        lda #<FNAME_BUF
        sta EDIT_PTR_LO
        lda #>FNAME_BUF
        sta EDIT_PTR_HI
        jsr edit_single_line
        jcc @ds_cancel
        lda FNAME_BUF
        jeq @ds_cancel

        ; Build "@0:<FNAME>,S,W" in LINE_BUF
        ldx #$00
        lda #'@'
        sta LINE_BUF,x
        inx
        lda #'0'
        sta LINE_BUF,x
        inx
        lda #':'
        sta LINE_BUF,x
        inx
        ldy #$00
@ds_bfn:
        lda FNAME_BUF,y
        beq @ds_bfn_d
        sta LINE_BUF,x
        inx
        iny
        bne @ds_bfn
@ds_bfn_d:
        lda #','
        sta LINE_BUF,x
        inx
        lda #'S'
        sta LINE_BUF,x
        inx
        lda #','
        sta LINE_BUF,x
        inx
        lda #'W'
        sta LINE_BUF,x
        inx
        stx TMP_LEN

        lda #<str_stat_sav
        ldy #>str_stat_sav
        jsr set_status_msg

        lda #$02                ; LFN 2
        ldx DISK_DEV
        ldy #$02                ; SA 2
        jsr K_SETLFS
        lda TMP_LEN
        ldx #<LINE_BUF
        ldy #>LINE_BUF
        jsr K_SETNAM
        jsr K_OPEN
        jcs @ds_fail
        jsr K_READST
        and #$80
        jne @ds_fail

        ldx #$02
        jsr K_CHKOUT
        jcs @ds_fail

        jsr tick_busy_fast
        lda #<str_k_eq
        ldy #>str_k_eq
        jsr io_write_line
        lda #<str_k_app
        ldy #>str_k_app
        jsr io_write_line
        lda #<str_k_fmt
        ldy #>str_k_fmt
        jsr io_write_line
        lda #<str_k_prj
        ldy #>str_k_prj
        jsr io_write_str
        lda #<TITLE_BUF
        ldy #>TITLE_BUF
        jsr io_write_line
        lda #<str_k_wid
        ldy #>str_k_wid
        jsr io_write_line
        lda INVERT_FLAG
        bne @ds_pol1
        lda #<str_k_b1
        ldy #>str_k_b1
        jsr io_write_line
        lda #<str_k_w0
        ldy #>str_k_w0
        jsr io_write_line
        jmp @ds_rows
@ds_pol1:
        lda #<str_k_b0
        ldy #>str_k_b0
        jsr io_write_line
        lda #<str_k_w1
        ldy #>str_k_w1
        jsr io_write_line
@ds_rows:
        lda #<str_k_rws
        ldy #>str_k_rws
        jsr io_write_str
        lda MSG_LEN
        jsr io_write_u8_trim
        lda #$0D
        jsr K_CHROUT
        lda #<str_k_eq
        ldy #>str_k_eq
        jsr io_write_line
        lda #$0D
        jsr K_CHROUT

        ; [PLAINTEXT]
        lda #<str_k_pt
        ldy #>str_k_pt
        jsr io_write_line
        ldx #$00
@ds_pt_lp:
        cpx MSG_LEN
        bcs @ds_pt_dn
        lda MSG_BUF,x
        cmp #32
        bcc @ds_pt_sk
        cmp #127
        bcs @ds_pt_sk
        stx TMP_IDX
        jsr K_CHROUT
        jsr tick_busy_fast
        ldx TMP_IDX
@ds_pt_sk:
        inx
        bne @ds_pt_lp
@ds_pt_dn:
        lda #$0D
        jsr K_CHROUT
        lda #$0D
        jsr K_CHROUT

        ; [BEAD_PATTERN]
        lda #<str_k_bp
        ldy #>str_k_bp
        jsr io_write_line
        lda #<str_k_hdr
        ldy #>str_k_hdr
        jsr io_write_line

        lda #$00
        sta TMP_IDX
@ds_row_lp:
        ldx TMP_IDX
        cpx MSG_LEN
        bcs @ds_row_dn
        lda MSG_BUF,x
        sta TMP_BYTE
        ; "  001  "
        lda #' '
        jsr K_CHROUT
        lda #' '
        jsr K_CHROUT
        ldx TMP_IDX
        inx
        txa
        jsr io_write_u8_3dig
        lda #' '
        jsr K_CHROUT
        lda #' '
        jsr K_CHROUT
        ; 8 bits
        lda TMP_BYTE
        jsr io_write_8bits
        lda #' '
        jsr K_CHROUT
        lda #' '
        jsr K_CHROUT
        ; 8 beads (. or B)
        lda TMP_BYTE
        jsr io_write_8beads
        lda #' '
        jsr K_CHROUT
        lda #' '
        jsr K_CHROUT
        ; Char annotation
        lda TMP_BYTE
        jsr io_write_char_ann
        lda #$0D
        jsr K_CHROUT

        jsr tick_busy_fast
        inc TMP_IDX
        jmp @ds_row_lp

@ds_row_dn:
        lda #$0D
        jsr K_CHROUT
        lda #<str_k_end
        ldy #>str_k_end
        jsr io_write_line

        jsr K_CLRCHN
        lda #$02
        jsr K_CLOSE

        jsr read_drive_err
        lda #20
        jsr clear_row
        lda #20
        ldx #1
        ldy #COL_GREEN
        jsr set_cursor_xy
        lda #<LINE_BUF
        ldy #>LINE_BUF
        jsr print_str
        lda #<str_s6_svok
        ldy #>str_s6_svok
        jsr set_status_msg
        jmp s6_key_loop

@ds_fail:
        jsr K_CLRCHN
        lda #$02
        jsr K_CLOSE
        lda #<str_dev_err
        ldy #>str_dev_err
        jsr set_status_msg
        jmp s6_key_loop

@ds_cancel:
        jmp screen_disk

; --- Load KBBD-TXT-1 or Plain Text SEQ file from DISK_DEV ---
disk_do_load:
        lda #18
        jsr clear_row
        lda #18
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s6_lfn
        ldy #>str_s6_lfn
        jsr print_str
        lda #19
        sta EDIT_ROW
        lda #1
        sta EDIT_COL
        lda #MAX_FNAME_LEN
        sta EDIT_MAX
        lda #<FNAME_BUF
        sta EDIT_PTR_LO
        lda #>FNAME_BUF
        sta EDIT_PTR_HI
        jsr edit_single_line
        jcc @dl_cancel
        lda FNAME_BUF
        jeq @dl_cancel

        ; Build "<FNAME>,S,R" in LINE_BUF
        ldx #$00
@dl_bfn:
        lda FNAME_BUF,x
        beq @dl_bfn_d
        sta LINE_BUF,x
        inx
        bne @dl_bfn
@dl_bfn_d:
        lda #','
        sta LINE_BUF,x
        inx
        lda #'S'
        sta LINE_BUF,x
        inx
        lda #','
        sta LINE_BUF,x
        inx
        lda #'R'
        sta LINE_BUF,x
        inx
        stx TMP_LEN

        lda #<str_stat_lod
        ldy #>str_stat_lod
        jsr set_status_msg

        lda #$02
        ldx DISK_DEV
        ldy #$02
        jsr K_SETLFS
        lda TMP_LEN
        ldx #<LINE_BUF
        ldy #>LINE_BUF
        jsr K_SETNAM
        jsr K_OPEN
        jcs @dl_fail
        jsr K_READST
        and #$80
        jne @dl_fail

        ; Check 1541 error channel for File Not Found (>=20)
        jsr read_drive_err
        lda LINE_BUF
        cmp #'2'
        jcs @dl_err_msg

        ldx #$02
        jsr K_CHKIN
        jcs @dl_fail

        lda #$00
        sta MSG_LEN
        sta PARSE_IN_BP         ; 0=header/plain, 1=in [BEAD_PATTERN]
        sta PARSE_IS_KBBD       ; 1 if FORMAT: or [BEAD_PATTERN] seen
        sta PARSE_EOF

@dl_line_lp:
        lda PARSE_EOF
        jne @dl_done
        jsr tick_busy_fast
        ; Read one line into LINE_BUF (max 75 chars, stop on CR/LF/EOF)
        ldx #$00
@dl_ch_lp:
        stx TMP_LEN
        jsr K_CHRIN
        sta TMP_BYTE
        jsr K_READST
        and #$40                ; EOF bit
        beq @dl_no_eof
        lda #$01
        sta PARSE_EOF
@dl_no_eof:
        lda TMP_BYTE
        cmp #$0D
        beq @dl_eol
        cmp #$0A
        beq @dl_eol
        ldx TMP_LEN
        cpx #75
        bcs @dl_ch_chk
        sta LINE_BUF,x
        inx
        stx TMP_LEN
@dl_ch_chk:
        lda PARSE_EOF
        beq @dl_ch_lp
@dl_eol:
        ldx TMP_LEN
        lda #$00
        sta LINE_BUF,x
        cpx #$00
        beq @dl_line_lp

        ; Match known KBBD-TXT-1 tags
        lda #<str_k_fmt_p
        ldy #>str_k_fmt_p
        jsr line_starts_with
        bcc @dl_chk_prj
        lda #$01
        sta PARSE_IS_KBBD
        jmp @dl_line_lp

@dl_chk_prj:
        lda #<str_k_prj
        ldy #>str_k_prj
        jsr line_starts_with
        bcc @dl_chk_blk
        ; Copy project title from LINE_BUF+9 (max 24 chars)
        ldx #$00
@dl_cp_t:
        lda LINE_BUF+9,x
        beq @dl_cp_td
        sta TITLE_BUF,x
        inx
        cpx #MAX_TITLE_LEN
        bcc @dl_cp_t
@dl_cp_td:
        lda #$00
        sta TITLE_BUF,x
        jmp @dl_line_lp

@dl_chk_blk:
        lda #<str_k_blk_p
        ldy #>str_k_blk_p
        jsr line_starts_with
        bcc @dl_chk_bp
        ; Check if '0' appears after "BLACK:"
        lda #$00
        sta INVERT_FLAG
        ldx #$06
@dl_blp:
        lda LINE_BUF,x
        jeq @dl_line_lp
        cmp #'0'
        bne @dl_bnx
        lda #$01
        sta INVERT_FLAG
@dl_bnx:
        inx
        bne @dl_blp

@dl_chk_bp:
        lda #<str_k_bp
        ldy #>str_k_bp
        jsr line_starts_with
        bcc @dl_chk_end
        lda #$01
        sta PARSE_IN_BP
        sta PARSE_IS_KBBD
        lda #$00
        sta MSG_LEN
        jmp @dl_line_lp

@dl_chk_end:
        lda #<str_k_end
        ldy #>str_k_end
        jsr line_starts_with
        jcs @dl_done

        lda PARSE_IN_BP
        beq @dl_plain

        ; Parse [BEAD_PATTERN] row: cols 7..14 (0-based) are 8 bits!
        lda LINE_BUF
        cmp #'#'
        jeq @dl_line_lp
        lda TMP_LEN
        cmp #15
        jcc @dl_line_lp
        lda #$00
        sta TMP_BYTE
        ldx #$00
@dl_bit_lp:
        lda LINE_BUF+7,x
        cmp #'0'
        beq @dl_bit_ok
        cmp #'1'
        jne @dl_line_lp         ; Not a valid 8-bit row
        lda TMP_BYTE
        ora bit_masks,x
        sta TMP_BYTE
@dl_bit_ok:
        inx
        cpx #$08
        bne @dl_bit_lp
        ldx MSG_LEN
        cpx #MAX_MSG_LEN
        jcs @dl_line_lp
        lda TMP_BYTE
        sta MSG_BUF,x
        inc MSG_LEN
        jmp @dl_line_lp

@dl_plain:
        lda PARSE_IS_KBBD
        jne @dl_line_lp
        ; Plain text file: append raw bytes
        ldx #$00
@dl_pl_lp:
        cpx TMP_LEN
        jcs @dl_line_lp
        ldy MSG_LEN
        cpy #MAX_MSG_LEN
        jcs @dl_line_lp
        lda LINE_BUF,x
        sta MSG_BUF,y
        inc MSG_LEN
        inx
        bne @dl_pl_lp

@dl_done:
        jsr K_CLRCHN
        lda #$02
        jsr K_CLOSE

        lda #$01
        sta ACTIVE_ROW
        sta TOP_ROW
        lda #<str_stat_calc
        ldy #>str_stat_calc
        jsr set_status_msg
        jsr compute_bead_stats

        lda #20
        jsr clear_row
        lda #20
        ldx #1
        ldy #COL_GREEN
        jsr set_cursor_xy
        lda #<str_s6_ldok
        ldy #>str_s6_ldok
        jsr print_str
        lda MSG_LEN
        ldx #$00
        jsr print_u16_trim
        lda #<str_s6_rws2
        ldy #>str_s6_rws2
        jsr print_str

        lda #<str_any_cont
        ldy #>str_any_cont
        jsr set_status_msg
        jsr wait_key_raw
        jmp screen_pattern

@dl_err_msg:
        lda #$02
        jsr K_CLOSE
        lda #20
        jsr clear_row
        lda #20
        ldx #1
        ldy #COL_RED
        jsr set_cursor_xy
        lda #<LINE_BUF
        ldy #>LINE_BUF
        jsr print_str
        jmp s6_key_loop

@dl_fail:
        jsr K_CLRCHN
        lda #$02
        jsr K_CLOSE
        lda #<str_dev_err
        ldy #>str_dev_err
        jsr set_status_msg
        jmp s6_key_loop

@dl_cancel:
        jmp screen_disk

; --- Show 1541 Disk Directory ($) ---
disk_do_dir:
        jsr draw_screen_frame
        lda #1
        ldx #5
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s6_dhdr
        ldy #>str_s6_dhdr
        jsr print_str
        lda DISK_DEV
        ldx #$00
        jsr print_u16_trim
        lda #')'
        jsr put_char_cur

        lda #<str_stat_dir
        ldy #>str_stat_dir
        jsr set_status_msg

        lda #$02
        ldx DISK_DEV
        ldy #$00                ; SA 0 for directory "$"
        jsr K_SETLFS
        lda #$01
        ldx #<str_dollar
        ldy #>str_dollar
        jsr K_SETNAM
        jsr K_OPEN
        jcs @dd_fail
        jsr K_READST
        and #$80
        jne @dd_fail
        ldx #$02
        jsr K_CHKIN
        jcs @dd_fail

        ; Skip 2-byte load address
        jsr K_CHRIN
        jsr K_CHRIN
        lda #3
        sta TMP_ROW

@dd_entry:
        ; Read 2-byte BASIC next-line link (00 00 = end of dir)
        jsr K_CHRIN
        sta TMP_VAL
        jsr K_CHRIN
        ora TMP_VAL
        jeq @dd_eof
        jsr K_READST
        and #$40
        jne @dd_eof

        ; Read 2-byte block count
        jsr K_CHRIN
        sta M16_LO
        jsr K_CHRIN
        sta M16_HI

        ; Print block count & directory text on TMP_ROW
        lda TMP_ROW
        ldx #1
        ldy #COL_WHITE
        lda TMP_ROW
        cmp #3
        bne @dd_c_ok
        ldy #COL_YELLOW
@dd_c_ok:
        jsr set_cursor_xy
        lda M16_LO
        ldx M16_HI
        jsr print_u16_trim
        lda #' '
        jsr put_char_cur

        lda #$00
        sta TMP_IDX
@dd_text:
        jsr K_CHRIN
        beq @dd_eol
        pha
        jsr K_READST
        and #$40
        bne @dd_eof_pop
        pla
        cmp #32
        bcc @dd_text
        ldx TMP_IDX
        cpx #32
        bcs @dd_text
        inc TMP_IDX
        jsr put_char_cur
        jmp @dd_text
@dd_eof_pop:
        pla
        jmp @dd_eof
@dd_eol:
        jsr tick_busy_fast
        inc TMP_ROW
        lda TMP_ROW
        cmp #22
        bcc @dd_entry

        ; Pause for next page
        jsr K_CLRCHN
        lda #<str_dir_more
        ldy #>str_dir_more
        jsr set_status_msg
        jsr wait_key_raw
        ldx #3
@dd_clrp:
        txa
        jsr clear_row
        inx
        cpx #22
        bne @dd_clrp
        lda #3
        sta TMP_ROW
        ldx #$02
        jsr K_CHKIN
        jmp @dd_entry

@dd_eof:
        jsr K_CLRCHN
        lda #$02
        jsr K_CLOSE
        lda #<str_dir_end
        ldy #>str_dir_end
        jsr set_status_msg
        jsr wait_key_raw
        jmp screen_disk

@dd_fail:
        jsr K_CLRCHN
        lda #$02
        jsr K_CLOSE
        lda #<str_dev_err
        ldy #>str_dev_err
        jsr set_status_msg
        jsr wait_key_raw
        jmp screen_disk

; Read 1541 error channel (device DISK_DEV, channel 15) into LINE_BUF
read_drive_err:
        lda #15
        ldx DISK_DEV
        ldy #15
        jsr K_SETLFS
        lda #$00
        jsr K_SETNAM
        jsr K_OPEN
        bcs @re_np
        jsr K_READST
        and #$80
        bne @re_np
        ldx #15
        jsr K_CHKIN
        bcs @re_np
        ldx #$00
@re_lp:
        stx TMP_IDX
        jsr K_CHRIN
        cmp #$0D
        beq @re_dn
        ldx TMP_IDX
        cpx #37
        bcs @re_dn
        sta LINE_BUF,x
        inx
        stx TMP_IDX
        jsr K_READST
        and #$40
        beq @re_lp
@re_dn:
        ldx TMP_IDX
        lda #$00
        sta LINE_BUF,x
        jsr K_CLRCHN
        lda #15
        jsr K_CLOSE
        rts
@re_np:
        jsr K_CLRCHN
        lda #15
        jsr K_CLOSE
        ldx #$00
@re_cp:
        lda str_dev_err,x
        sta LINE_BUF,x
        beq @re_r
        inx
        bne @re_cp
@re_r:  rts

; =============================================================================
; SCREEN 7: PRINT PATTERN TO IEC DEVICE 4
; =============================================================================
screen_print:
        jsr draw_screen_frame
        lda #1
        ldx #5
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s7_hdr
        ldy #>str_s7_hdr
        jsr print_str

        lda #4
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_lbl_proj
        ldy #>str_lbl_proj
        jsr print_str
        lda #<TITLE_BUF
        ldy #>TITLE_BUF
        jsr print_str

        lda #5
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s6_rows
        ldy #>str_s6_rows
        jsr print_str
        lda MSG_LEN
        ldx #$00
        jsr print_u16_trim

        lda #6
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s7_sa
        ldy #>str_s7_sa
        jsr print_str
        lda PRT_SA
        ldx #$00
        jsr print_u16_trim

        lda #8
        ldx #2
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s7_p
        ldy #>str_s7_p
        jsr print_str
        lda #9
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s7_s
        ldy #>str_s7_s
        jsr print_str
        lda #10
        ldx #2
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s6_m
        ldy #>str_s6_m
        jsr print_str

        lda #<str_s7_stat
        ldy #>str_s7_stat
        jsr set_status_msg

@s7_key:
        jsr wait_key_upper
        cmp #'M'
        beq @s7_menu
        cmp #$03
        beq @s7_menu
        cmp #'S'
        beq @s7_tsa
        cmp #'P'
        beq @s7_do
        jmp @s7_key

@s7_menu:
        jmp main_menu
@s7_tsa:
        lda #$07
        sec
        sbc PRT_SA
        sta PRT_SA
        jmp screen_print

@s7_do:
        lda MSG_LEN
        bne @s7_open
        lda #<str_s7_nop
        ldy #>str_s7_nop
        jsr set_status_msg
        jmp @s7_key

@s7_open:
        lda #<str_stat_prt
        ldy #>str_stat_prt
        jsr set_status_msg

        lda #$04                ; LFN 4
        ldx #$04                ; IEC Device 4
        ldy PRT_SA              ; SA 7 or 0
        jsr K_SETLFS
        lda #$00
        jsr K_SETNAM
        jsr K_OPEN
        jcs @s7_fail
        jsr K_READST
        and #$80
        jne @s7_fail
        ldx #$04
        jsr K_CHKOUT
        jcs @s7_fail

        jsr tick_busy_fast
        lda #<str_k_eq
        ldy #>str_k_eq
        jsr io_write_line
        lda #<str_k_app
        ldy #>str_k_app
        jsr io_write_line
        lda #<str_k_prj
        ldy #>str_k_prj
        jsr io_write_str
        lda #<TITLE_BUF
        ldy #>TITLE_BUF
        jsr io_write_line
        lda #<str_p_wid
        ldy #>str_p_wid
        jsr io_write_line
        lda #<str_k_eq
        ldy #>str_k_eq
        jsr io_write_line
        lda #<str_p_hdr
        ldy #>str_p_hdr
        jsr io_write_line

        lda #$00
        sta TMP_IDX
@s7_rlp:
        ldx TMP_IDX
        cpx MSG_LEN
        bcs @s7_rdn
        lda MSG_BUF,x
        sta TMP_BYTE
        inx
        txa
        jsr io_write_u8_3dig
        lda #' '
        jsr K_CHROUT
        lda #' '
        jsr K_CHROUT
        lda TMP_BYTE
        jsr io_write_8bits
        lda #' '
        jsr K_CHROUT
        lda #' '
        jsr K_CHROUT
        lda TMP_BYTE
        jsr io_write_8beads
        lda #' '
        jsr K_CHROUT
        lda #' '
        jsr K_CHROUT
        lda TMP_BYTE
        jsr io_write_prt_char
        lda #$0D
        jsr K_CHROUT

        jsr tick_busy_fast
        jsr K_READST
        and #$80
        bne @s7_fail
        inc TMP_IDX
        jmp @s7_rlp

@s7_rdn:
        lda #<str_k_eq
        ldy #>str_k_eq
        jsr io_write_line
        lda #<str_p_tip
        ldy #>str_p_tip
        jsr io_write_line
        lda #$0D
        jsr K_CHROUT

        jsr K_CLRCHN
        lda #$04
        jsr K_CLOSE

        lda #<str_s7_ok
        ldy #>str_s7_ok
        jsr set_status_msg
        jsr wait_key_raw
        jmp main_menu

@s7_fail:
        jsr K_CLRCHN
        lda #$04
        jsr K_CLOSE
        lda #<str_prt_err
        ldy #>str_prt_err
        jsr set_status_msg
        jmp @s7_key

; =============================================================================
; SCREEN 8: OPTIONS
; =============================================================================
screen_options:
        jsr draw_screen_frame
        lda #1
        ldx #10
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s8_hdr
        ldy #>str_s8_hdr
        jsr print_str

        lda #4
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s8_1
        ldy #>str_s8_1
        jsr print_str
        lda INVERT_FLAG
        bne @s8_pi
        lda #<str_s8_pn
        ldy #>str_s8_pn
        jmp @s8_pp
@s8_pi:
        lda #<str_s8_pv
        ldy #>str_s8_pv
@s8_pp: jsr print_str

        lda #6
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s8_2
        ldy #>str_s8_2
        jsr print_str
        lda CHAR_MODE
        bne @s8_mp
        lda #<str_mode_asc
        ldy #>str_mode_asc
        jmp @s8_mo
@s8_mp:
        lda #<str_mode_pet
        ldy #>str_mode_pet
@s8_mo: jsr print_str

        lda #8
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s8_3
        ldy #>str_s8_3
        jsr print_str
        lda DISK_DEV
        ldx #$00
        jsr print_u16_trim

        lda #10
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_s8_4
        ldy #>str_s8_4
        jsr print_str
        lda PRT_SA
        ldx #$00
        jsr print_u16_trim
        lda PRT_SA
        bne @s8_s7
        lda #<str_s8_sa0
        ldy #>str_s8_sa0
        jmp @s8_so
@s8_s7:
        lda #<str_s8_sa7
        ldy #>str_s8_sa7
@s8_so: jsr print_str

        lda #12
        ldx #2
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda #<str_s8_5
        ldy #>str_s8_5
        jsr print_str

        lda #15
        ldx #2
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_s6_m
        ldy #>str_s6_m
        jsr print_str

        lda #<str_s8_stat
        ldy #>str_s8_stat
        jsr set_status_msg

@s8_key:
        jsr wait_key_upper
        cmp #'M'
        beq @s8_menu
        cmp #$03
        beq @s8_menu
        cmp #'1'
        beq @s8_k1
        cmp #'2'
        beq @s8_k2
        cmp #'3'
        beq @s8_k3
        cmp #'4'
        beq @s8_k4
        cmp #'5'
        beq @s8_k5
        jmp @s8_key
@s8_menu:
        jmp main_menu
@s8_k1:
        lda INVERT_FLAG
        eor #$01
        sta INVERT_FLAG
        lda #<str_stat_pol
        ldy #>str_stat_pol
        jsr set_status_msg
        jsr compute_bead_stats
        jmp screen_options
@s8_k2:
        lda CHAR_MODE
        eor #$01
        sta CHAR_MODE
        jmp screen_options
@s8_k3:
        inc DISK_DEV
        lda DISK_DEV
        cmp #12
        bcc @s8_go
        lda #8
        sta DISK_DEV
@s8_go: jmp screen_options
@s8_k4:
        lda #7
        sec
        sbc PRT_SA
        sta PRT_SA
        jmp screen_options
@s8_k5:
        jsr load_demo_sample
        jmp main_menu

; =============================================================================
; CLEAN EXIT BACK TO STOCK COMMODORE BASIC V2
; =============================================================================
quit_to_basic:
        lda #$15                ; Restore default uppercase/graphics ROM charset
        sta VIC_MEMPTR
        lda #COL_LBLUE          ; Restore stock C64 Light Blue border
        sta VIC_BORDER
        lda #COL_BLUE           ; Classic C64 Blue background
        sta VIC_BG
        lda #$93                ; Clear screen via KERNAL CHROUT
        jsr K_CHROUT
        ldx #$00
@qb_lp:
        lda str_quit_msg,x
        beq @qb_done
        jsr K_CHROUT
        inx
        bne @qb_lp
@qb_done:
        rts

; =============================================================================
; CUSTOM CHARSET INITIALIZATION ($D800 ROM -> $3000 RAM + 8 LOOM GLYPHS)
; =============================================================================
init_custom_charset:
        ; Copy 8 pages (2048 bytes) from Character ROM $D800 to RAM $3000
        lda #$00
        sta ZP0_LO
        sta ZP1_LO
        lda #>CHAR_ROM_LO       ; $D8
        sta ZP0_HI
        lda #>CHAR_RAM          ; $30
        sta ZP1_HI

        ldx #$08                ; 8 pages
@cc_page:
        stx TMP_IDX
        sei                     ; Disable IRQ while Character ROM is mapped
        lda CPU_PORT
        pha
        and #$FB                ; Clear bit 2 -> map Character ROM at $D000
        sta CPU_PORT

        ldy #$00
@cc_byte:
        lda (ZP0_LO),y
        sta (ZP1_LO),y
        iny
        bne @cc_byte

        pla
        sta CPU_PORT            ; Restore standard I/O & KERNAL mapping
        cli

        inc ZP0_HI
        inc ZP1_HI
        jsr tick_busy_vis       ; Animate moving shuttle per page copied!
        ldx TMP_IDX
        dex
        bne @cc_page

        ; Install 8 custom tall-bead loom glyphs at $3000 + $78*8 = $33C0 (64 bytes)
        ldx #$00
@cc_g:
        lda custom_glyphs,x
        sta CHAR_RAM + (CH_BLK_BEAD * 8),x
        inx
        cpx #64
        bne @cc_g
        rts

; =============================================================================
; DEMO SAMPLE LOADER ("Hello C64")
; =============================================================================
load_demo_sample:
        lda #<str_stat_demo
        ldy #>str_stat_demo
        jsr set_status_msg
        ldx #$00
@ld_t:
        lda str_demo_title,x
        sta TITLE_BUF,x
        beq @ld_td
        inx
        bne @ld_t
@ld_td:
        ldx #$00
@ld_m:
        lda demo_msg_bytes,x
        beq @ld_md
        sta MSG_BUF,x
        txa
        pha
        jsr tick_busy_vis
        pla
        tax
        inx
        bne @ld_m
@ld_md:
        stx MSG_LEN
        lda #$01
        sta ACTIVE_ROW
        sta TOP_ROW
        jsr compute_bead_stats
        rts

; =============================================================================
; COMPUTE BEAD STATS (TOT_BEADS, BLK_CNT, WHT_CNT) WITH MOVING INDICATOR
; =============================================================================
compute_bead_stats:
        lda #$00
        sta BLK_CNT_LO
        sta BLK_CNT_HI
        sta WHT_CNT_LO
        sta WHT_CNT_HI
        ; TOT_BEADS = MSG_LEN * 8
        lda MSG_LEN
        sta TOT_BEADS_LO
        lda #$00
        sta TOT_BEADS_HI
        asl TOT_BEADS_LO
        rol TOT_BEADS_HI
        asl TOT_BEADS_LO
        rol TOT_BEADS_HI
        asl TOT_BEADS_LO
        rol TOT_BEADS_HI

        lda MSG_LEN
        beq @cs_done
        lda #$00
        sta TMP_IDX
@cs_row:
        ldx TMP_IDX
        cpx MSG_LEN
        bcs @cs_done
        lda MSG_BUF,x
        sta TMP_BYTE
        ldy #$08
@cs_bit:
        asl TMP_BYTE
        lda #$00
        rol a
        eor INVERT_FLAG
        beq @cs_w
        inc BLK_CNT_LO
        bne @cs_nb
        inc BLK_CNT_HI
        jmp @cs_nb
@cs_w:
        inc WHT_CNT_LO
        bne @cs_nb
        inc WHT_CNT_HI
@cs_nb:
        dey
        bne @cs_bit

        jsr tick_busy_vis
        inc TMP_IDX
        jmp @cs_row
@cs_done:
        rts

; =============================================================================
; CORE SCREEN & DRAWING SUBROUTINES (DIRECT VIC-II SCREEN + COLOR RAM)
; =============================================================================

; Clear entire 40x25 screen and draw top banner + divider + status bar
draw_screen_frame:
        ldx #$00
@cs_lp:
        lda #$20
        sta SCREEN_RAM,x
        sta SCREEN_RAM+$100,x
        sta SCREEN_RAM+$200,x
        sta SCREEN_RAM+$2E8,x
        lda #COL_WHITE
        sta COLOR_RAM,x
        sta COLOR_RAM+$100,x
        sta COLOR_RAM+$200,x
        sta COLOR_RAM+$2E8,x
        inx
        bne @cs_lp

        ; Top solid white reverse banner bar (row 0) & cyan status bar (row 24)
        ldx #39
@bar_lp:
        lda #$A0
        sta SCREEN_RAM,x
        sta SCREEN_RAM+960,x
        lda #COL_WHITE
        sta COLOR_RAM,x
        lda #COL_CYAN
        sta COLOR_RAM+960,x
        dex
        bpl @bar_lp

        ; Centered reverse title on row 0
        lda #$80
        sta REV_MASK
        lda #0
        ldx #2
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda #<str_banner
        ldy #>str_banner
        jsr print_str
        lda #$00
        sta REV_MASK

        lda #2
        jsr draw_hrule
        rts

; Draw crisp horizontal rule across row A
draw_hrule:
        ldx #$00
        jsr calc_row_col_ptrs
        ldy #39
@hr_lp:
        lda #CH_HRULE
        sta (ZP0_LO),y
        lda #COL_LBLUE
        sta (ZP1_LO),y
        dey
        bpl @hr_lp
        rts

; Clear single screen row A
clear_row:
        ldx #$00
        jsr calc_row_col_ptrs
        ldy #39
@cr_lp:
        lda #$20
        sta (ZP0_LO),y
        lda #COL_WHITE
        sta (ZP1_LO),y
        dey
        bpl @cr_lp
        rts

; Compute Screen RAM pointer (ZP0) and Color RAM pointer (ZP1) for row A, col X
calc_row_col_ptrs:
        stx TMP_COL_SAVE
        tax
        lda row_addr_lo,x
        clc
        adc TMP_COL_SAVE
        sta ZP0_LO
        sta ZP1_LO
        lda row_addr_hi,x
        adc #$00
        sta ZP0_HI
        clc
        adc #(>COLOR_RAM - >SCREEN_RAM)
        sta ZP1_HI
        rts

; Set cursor state for print_str / put_char_cur (A=row, X=col, Y=color)
set_cursor_xy:
        sty CUR_COLOR
        jsr calc_row_col_ptrs
        lda ZP0_LO
        sta CUR_SCR_LO
        lda ZP0_HI
        sta CUR_SCR_HI
        lda ZP1_LO
        sta CUR_COL_LO
        lda ZP1_HI
        sta CUR_COL_HI
        rts

; Print null-terminated ASCII string at (A=lo, Y=hi) to current cursor
print_str:
        sta ZP0_LO
        sty ZP0_HI
        ldy #$00
@ps_lp:
        lda (ZP0_LO),y
        beq @ps_dn
        sty TMP_STR_Y
        jsr put_char_cur
        ldy TMP_STR_Y
        iny
        bne @ps_lp
@ps_dn: rts

; Print up to 20 chars of null-terminated string at (A=lo, Y=hi)
print_str_max20:
        sta ZP0_LO
        sty ZP0_HI
        ldy #$00
@pm_lp:
        cpy #20
        bcs @pm_dn
        lda (ZP0_LO),y
        beq @pm_dn
        sty TMP_STR_Y
        jsr put_char_cur
        ldy TMP_STR_Y
        iny
        bne @pm_lp
@pm_dn: rts

; Output single ASCII byte in A to current cursor and advance cursor
put_char_cur:
        jsr ascii_to_scrcode
        ora REV_MASK
        pha
        lda CUR_SCR_LO
        sta ZP1_LO
        lda CUR_SCR_HI
        sta ZP1_HI
        ldy #$00
        pla
        sta (ZP1_LO),y
        lda CUR_COL_LO
        sta ZP1_LO
        lda CUR_COL_HI
        sta ZP1_HI
        lda CUR_COLOR
        sta (ZP1_LO),y
        inc CUR_SCR_LO
        bne @pcc1
        inc CUR_SCR_HI
@pcc1:
        inc CUR_COL_LO
        bne @pcc2
        inc CUR_COL_HI
@pcc2:  rts

; Convert standard ASCII byte in A to Lowercase/Uppercase C64 screen code
; Note: Custom loom glyphs ($78-$7F) are written directly to Screen RAM and
; never pass through here, so ASCII 'x'($78), 'y'($79), 'z'($7A) map cleanly
; to lowercase screen codes $18, $19, $1A!
ascii_to_scrcode:
        cmp #'a'
        bcc @at_chk_upper
        cmp #'z'+1
        bcs @at_q
        sec
        sbc #96                 ; 'a'..'z' ($61..$7A) -> screen codes 1..26
        rts
@at_chk_upper:
        cmp #'A'
        bcc @at_chk_at
        cmp #'Z'+1
        bcc @at_raw             ; 'A'..'Z' ($41..$5A) -> screen codes $41..$5A
        cmp #'['
        bne @at_chk_rb
        lda #$1B
        rts
@at_chk_rb:
        cmp #']'
        bne @at_q
        lda #$1D
        rts
@at_chk_at:
        cmp #'@'
        bne @at_chk_pr
        lda #$00
        rts
@at_chk_pr:
        cmp #32
        bcc @at_q
@at_raw:
        rts
@at_q:
        lda #'?'
        rts

; =============================================================================
; MOVING STATUS BAR & ANIMATED BEAD SHUTTLE (ROW 24)
; =============================================================================
set_status_msg:
        pha                     ; Save string lo on stack
        tya
        pha                     ; Save string hi on stack
        ; Fill row 24 uniform cyan reverse bar
        ldx #39
@ssm_c:
        lda #$A0
        sta SCREEN_RAM+960,x
        lda #COL_CYAN
        sta COLOR_RAM+960,x
        dex
        bpl @ssm_c

        ; Position cursor at (24, 1) in reverse cyan (blue letters on cyan bar)
        lda #$80
        sta REV_MASK
        lda #24
        ldx #1
        ldy #COL_CYAN
        jsr set_cursor_xy

        ; Restore string pointer into ZP0 AFTER set_cursor_xy!
        pla
        sta ZP0_HI
        pla
        sta ZP0_LO
        ldy #$00
@ssm_lp:
        cpy #26
        bcs @ssm_rdy
        lda (ZP0_LO),y
        beq @ssm_rdy
        sty TMP_STR_Y
        jsr put_char_cur
        ldy TMP_STR_Y
        iny
        bne @ssm_lp

@ssm_rdy:
        lda #24
        ldx #28
        ldy #COL_YELLOW
        jsr set_cursor_xy
        lda #<str_rdy_box
        ldy #>str_rdy_box
        jsr print_str
        lda #$00
        sta REV_MASK
        rts

; Advance moving bead shuttle + rotating spinner (no extra delay - for Disk/Print)
tick_busy_fast:
        ; Row 24, cols 28..39: [--------] /  (reverse video)
        lda #$1B + $80          ; '[' reverse
        sta SCREEN_RAM+988
        lda #COL_YELLOW
        sta COLOR_RAM+988

        ldx #$00
@tbf_lp:
        cpx SHUTTLE_X
        beq @tbf_sh
        lda #'-' + $80
        sta SCREEN_RAM+989,x
        lda #COL_LBLUE
        sta COLOR_RAM+989,x
        jmp @tbf_nx
@tbf_sh:
        lda #CH_SHUTTLE + $80   ; Glowing custom bead shuttle!
        sta SCREEN_RAM+989,x
        lda #COL_YELLOW
        sta COLOR_RAM+989,x
@tbf_nx:
        inx
        cpx #$08
        bne @tbf_lp

        lda #$1D + $80          ; ']' reverse
        sta SCREEN_RAM+997
        lda #COL_YELLOW
        sta COLOR_RAM+997

        lda #$20 + $80
        sta SCREEN_RAM+998
        lda #COL_CYAN
        sta COLOR_RAM+998

        ldx SPIN_IDX
        lda spin_chars,x
        ora #$80
        sta SCREEN_RAM+999
        lda #COL_YELLOW
        sta COLOR_RAM+999

        ; Advance spinner (0..3) and bounce shuttle (0..7..0)
        lda SPIN_IDX
        clc
        adc #$01
        and #$03
        sta SPIN_IDX

        lda SHUTTLE_X
        clc
        adc SHUTTLE_DIR
        sta SHUTTLE_X
        cmp #$07
        bcc @tbf_chk0
        lda #$07
        sta SHUTTLE_X
        lda #$FF                ; -1
        sta SHUTTLE_DIR
        rts
@tbf_chk0:
        cmp #$00
        bne @tbf_ret
        lda #$01
        sta SHUTTLE_DIR
@tbf_ret:
        rts

; Visible busy tick with tiny ~2ms visual pace for fast RAM computations
tick_busy_vis:
        jsr tick_busy_fast
        ldy #$06
@tbv_o:
        ldx #$40
@tbv_i:
        dex
        bne @tbv_i
        dey
        bne @tbv_o
        rts

; =============================================================================
; PATTERN ROW & BEAD DRAWING HELPERS
; =============================================================================

; Draw 9 vertical warp threads + 8 tall rounded beads for byte A at (ZP0)/(ZP1)
draw_beads_at_zp:
        sta TMP_BEAD_B
        ldx #$00
        ldy #$00
@db_lp:
        lda #CH_WARP
        sta (ZP0_LO),y
        lda #COL_CYAN
        sta (ZP1_LO),y
        iny

        lda TMP_BEAD_B
        and bit_masks,x
        beq @db_b0
        lda #$01
        jmp @db_inv
@db_b0:
        lda #$00
@db_inv:
        eor INVERT_FLAG
        beq @db_wht
        lda #CH_BLK_BEAD
        sta (ZP0_LO),y
        lda #COL_BLACK
        sta (ZP1_LO),y
        jmp @db_nx
@db_wht:
        lda #CH_WHT_BEAD
        sta (ZP0_LO),y
        lda #COL_WHITE
        sta (ZP1_LO),y
@db_nx:
        iny
        inx
        cpx #$08
        bne @db_lp

        ; 9th warp thread
        lda #CH_WARP
        sta (ZP0_LO),y
        lda #COL_CYAN
        sta (ZP1_LO),y
        rts

; Draw one full 40-col pattern row on screen row A for 1-based row index X
draw_pattern_row:
        sta TMP_PROW
        stx TMP_PIDX
        dex
        lda MSG_BUF,x
        sta TMP_PBYTE

        ; Determine if active tracker row
        lda #$00
        sta TMP_IS_ACT
        lda TMP_PIDX
        cmp ACTIVE_ROW
        bne @dpr_na
        lda #$01
        sta TMP_IS_ACT
@dpr_na:
        ; Col 0: tracker arrow or space
        lda TMP_PROW
        ldx #$00
        jsr calc_row_col_ptrs
        ldy #$00
        lda TMP_IS_ACT
        beq @dpr_sp
        lda #CH_ARROW
        sta (ZP0_LO),y
        lda #COL_YELLOW
        sta (ZP1_LO),y
        jmp @dpr_num
@dpr_sp:
        lda #$20
        sta (ZP0_LO),y
        lda #COL_LGREY
        sta (ZP1_LO),y

@dpr_num:
        ; Cols 1-3: 3-digit row number (reverse yellow if active)
        lda TMP_IS_ACT
        beq @dpr_n_n
        lda #$80
        sta REV_MASK
        ldy #COL_YELLOW
        jmp @dpr_n_go
@dpr_n_n:
        lda #$00
        sta REV_MASK
        ldy #COL_LGREY
@dpr_n_go:
        lda TMP_PROW
        ldx #1
        jsr set_cursor_xy
        lda TMP_PIDX
        jsr print_u8_3dig
        lda #$00
        sta REV_MASK

        ; Cols 5-21: 9 warps + 8 beads
        lda TMP_PROW
        ldx #5
        jsr calc_row_col_ptrs
        lda TMP_PBYTE
        jsr draw_beads_at_zp

        ; Cols 23-30: 8-bit binary
        ldy #COL_WHITE
        lda TMP_IS_ACT
        beq @dpr_b_c
        ldy #COL_YELLOW
@dpr_b_c:
        lda TMP_PROW
        ldx #23
        jsr set_cursor_xy
        lda TMP_PBYTE
        jsr print_8bits

        ; Cols 32-33: Hex
        lda TMP_PROW
        ldx #32
        ldy #COL_CYAN
        jsr set_cursor_xy
        lda TMP_PBYTE
        jsr print_hex_byte

        ; Cols 35-39: Char label
        ldy #COL_WHITE
        lda TMP_IS_ACT
        beq @dpr_c_c
        ldy #COL_YELLOW
@dpr_c_c:
        lda TMP_PROW
        ldx #35
        jsr set_cursor_xy
        lda TMP_PBYTE
        jsr print_char_label
        rts

; =============================================================================
; NUMBER, BIT, HEX & CHARACTER FORMATTING HELPERS
; =============================================================================

; Print 8-bit binary of A at cursor
print_8bits:
        sta TMP_FMT_B
        ldx #$00
@p8_lp:
        lda TMP_FMT_B
        and bit_masks,x
        beq @p8_0
        lda #'1'
        jmp @p8_o
@p8_0:
        lda #'0'
@p8_o:
        stx TMP_FMT_X
        jsr put_char_cur
        ldx TMP_FMT_X
        inx
        cpx #$08
        bne @p8_lp
        rts

; Print 2-digit hex of A at cursor
print_hex_byte:
        pha
        lsr a
        lsr a
        lsr a
        lsr a
        tax
        lda hex_digits,x
        jsr put_char_cur
        pla
        and #$0F
        tax
        lda hex_digits,x
        jsr put_char_cur
        rts

; Print char label ('H', SPC, or [XX]) for byte A at cursor
print_char_label:
        cmp #32
        bne @pcl_pr
        lda #<str_spc
        ldy #>str_spc
        jsr print_str
        rts
@pcl_pr:
        cmp #33
        bcc @pcl_hx
        cmp #127
        bcs @pcl_hx
        pha
        lda #$27                ; '\''
        jsr put_char_cur
        pla
        jsr put_char_cur
        lda #$27
        jsr put_char_cur
        rts
@pcl_hx:
        pha
        lda #'['
        jsr put_char_cur
        pla
        jsr print_hex_byte
        lda #']'
        jsr put_char_cur
        rts

; Print 8-bit A as zero-padded 3-digit decimal ("001".."255") at cursor
print_u8_3dig:
        sta M16_LO
        lda #$00
        sta M16_HI
        jsr div_m16_by_10
        pha                     ; ones
        jsr div_m16_by_10
        pha                     ; tens
        lda M16_LO
        clc
        adc #'0'
        jsr put_char_cur        ; hundreds
        pla
        clc
        adc #'0'
        jsr put_char_cur        ; tens
        pla
        clc
        adc #'0'
        jsr put_char_cur        ; ones
        rts

; Print 16-bit unsigned integer (A=lo, X=hi) without leading zeros
print_u16_trim:
        sta M16_LO
        stx M16_HI
        ldx #$00
@pu_lp:
        stx TMP_FMT_X
        jsr div_m16_by_10       ; remainder in A
        ldx TMP_FMT_X
        sta NUM_DIGS,x
        inx
        lda M16_LO
        ora M16_HI
        bne @pu_lp
@pu_out:
        dex
        stx TMP_FMT_X
        lda NUM_DIGS,x
        clc
        adc #'0'
        jsr put_char_cur
        ldx TMP_FMT_X
        bne @pu_out
        rts

; Divide 16-bit M16_LO/M16_HI by 10 -> quotient in M16, remainder in A
div_m16_by_10:
        lda #$00                ; remainder
        ldx #16
@d10_lp:
        asl M16_LO
        rol M16_HI
        rol a
        cmp #10
        bcc @d10_no
        sbc #10
        inc M16_LO
@d10_no:
        dex
        bne @d10_lp
        rts

; Compute val + ceil(val / 10) for 16-bit (A=lo, X=hi) -> returns (A=lo, X=hi)
add_10pct_u16:
        sta D16_LO
        stx D16_HI
        clc
        adc #$09
        sta M16_LO
        txa
        adc #$00
        sta M16_HI
        jsr div_m16_by_10       ; M16 = (val + 9) / 10
        lda D16_LO
        clc
        adc M16_LO
        pha
        lda D16_HI
        adc M16_HI
        tax
        pla
        rts

; =============================================================================
; KEYBOARD & SINGLE-LINE SAFE EDITOR HELPERS
; =============================================================================

; Wait for raw KERNAL keypress -> A
wait_key_raw:
        jsr K_GETIN
        beq wait_key_raw
        rts

; Wait for keypress, normalize shifted A-Z ($C1-$DA) to $41-$5A -> A
wait_key_upper:
        jsr wait_key_raw
        cmp #$C1
        bcc @wku_r
        cmp #$DB
        bcs @wku_r
        sec
        sbc #$80
@wku_r: rts

; Convert raw C64 key in A to message byte (Carry set if valid, clear if ignored)
key_to_msg_byte:
        ldx CHAR_MODE
        bne @kmb_pet
        ; ASCII mode: unshifted $41-$5A -> 'a'-'z' ($61-$7A), shifted $C1-$DA -> 'A'-'Z'
        cmp #$41
        bcc @kmb_sym
        cmp #$5B
        bcs @kmb_sh
        clc
        adc #$20
        sec
        rts
@kmb_sh:
        cmp #$C1
        bcc @kmb_chk_br
        cmp #$DB
        bcs @kmb_bad
        sec
        sbc #$80
        sec
        rts
@kmb_chk_br:
        cmp #$5B
        beq @kmb_ok
        cmp #$5D
        beq @kmb_ok
@kmb_bad:
        clc
        rts
@kmb_sym:
        cmp #$20
        bcc @kmb_bad
        cmp #$41
        bcc @kmb_ok
        clc
        rts
@kmb_pet:
        cmp #$20
        bcc @kmb_bad
        cmp #$60
        bcc @kmb_ok
        cmp #$C1
        bcc @kmb_bad
        cmp #$DB
        bcc @kmb_ok
        clc
        rts
@kmb_ok:
        sec
        rts

; Single-line safe editor for uppercase Title / Filename
; Input: EDIT_ROW, EDIT_COL, EDIT_MAX, EDIT_PTR_LO/HI
; Output: Carry=1 if RETURN accepted, Carry=0 if RUN/STOP cancelled
edit_single_line:
        lda EDIT_PTR_LO
        sta ZP0_LO
        lda EDIT_PTR_HI
        sta ZP0_HI
        ; Find current length
        ldy #$00
@esl_len:
        lda (ZP0_LO),y
        beq @esl_gotlen
        iny
        cpy EDIT_MAX
        bcc @esl_len
@esl_gotlen:
        sty EDIT_LEN

@esl_draw:
        lda EDIT_ROW
        jsr clear_row
        lda EDIT_ROW
        ldx EDIT_COL
        ldy #COL_WHITE
        jsr set_cursor_xy
        lda EDIT_PTR_LO
        ldy EDIT_PTR_HI
        jsr print_str
        ; Cursor block
        lda EDIT_LEN
        cmp EDIT_MAX
        bcs @esl_wait
        clc
        adc EDIT_COL
        tax
        lda EDIT_ROW
        jsr calc_row_col_ptrs
        ldy #$00
        lda #$A0
        sta (ZP0_LO),y
        lda #COL_YELLOW
        sta (ZP1_LO),y

@esl_wait:
        jsr wait_key_upper
        cmp #$0D                ; RETURN
        beq @esl_accept
        cmp #$03                ; RUN/STOP
        beq @esl_cancel
        cmp #$14                ; DEL
        beq @esl_del
        ; Accept A-Z, 0-9, space, punctuation $20..$5A
        cmp #$20
        bcc @esl_wait
        cmp #$5B
        bcs @esl_wait
        ldy EDIT_LEN
        cpy EDIT_MAX
        bcs @esl_wait
        pha
        lda EDIT_PTR_LO
        sta ZP0_LO
        lda EDIT_PTR_HI
        sta ZP0_HI
        pla
        sta (ZP0_LO),y
        iny
        lda #$00
        sta (ZP0_LO),y
        sty EDIT_LEN
        jmp @esl_draw

@esl_del:
        ldy EDIT_LEN
        beq @esl_wait
        dey
        sty EDIT_LEN
        lda EDIT_PTR_LO
        sta ZP0_LO
        lda EDIT_PTR_HI
        sta ZP0_HI
        lda #$00
        sta (ZP0_LO),y
        jmp @esl_draw

@esl_accept:
        sec
        rts
@esl_cancel:
        clc
        rts

; =============================================================================
; DISK & PRINTER I/O STREAM HELPERS (CHROUT TO ACTIVE CHANNEL)
; =============================================================================

; Write null-terminated string (A=lo, Y=hi) to active CHROUT channel
io_write_str:
        sta ZP0_LO
        sty ZP0_HI
        ldy #$00
@iws_lp:
        lda (ZP0_LO),y
        beq @iws_dn
        sty TMP_STR_Y
        jsr K_CHROUT
        ldy TMP_STR_Y
        iny
        bne @iws_lp
@iws_dn:
        rts

; Write string + CR ($0D) to active CHROUT channel
io_write_line:
        jsr io_write_str
        lda #$0D
        jsr K_CHROUT
        rts

; Write 8-bit A as trimmed decimal to CHROUT
io_write_u8_trim:
        sta M16_LO
        lda #$00
        sta M16_HI
        ldx #$00
@iut_lp:
        stx TMP_FMT_X
        jsr div_m16_by_10
        ldx TMP_FMT_X
        sta NUM_DIGS,x
        inx
        lda M16_LO
        ora M16_HI
        bne @iut_lp
@iut_o:
        dex
        stx TMP_FMT_X
        lda NUM_DIGS,x
        clc
        adc #'0'
        jsr K_CHROUT
        ldx TMP_FMT_X
        bne @iut_o
        rts

; Write 8-bit A as zero-padded 3-digit decimal to CHROUT
io_write_u8_3dig:
        sta M16_LO
        lda #$00
        sta M16_HI
        jsr div_m16_by_10
        pha
        jsr div_m16_by_10
        pha
        lda M16_LO
        clc
        adc #'0'
        jsr K_CHROUT
        pla
        clc
        adc #'0'
        jsr K_CHROUT
        pla
        clc
        adc #'0'
        jsr K_CHROUT
        rts

; Write 8 bits ('0'/'1') of byte A to CHROUT
io_write_8bits:
        sta TMP_FMT_B
        ldx #$00
@iw8_lp:
        lda TMP_FMT_B
        and bit_masks,x
        beq @iw8_0
        lda #'1'
        jmp @iw8_o
@iw8_0: lda #'0'
@iw8_o:
        stx TMP_FMT_X
        jsr K_CHROUT
        ldx TMP_FMT_X
        inx
        cpx #$08
        bne @iw8_lp
        rts

; Write 8 beads ('.'/'B') of byte A respecting INVERT_FLAG to CHROUT
io_write_8beads:
        sta TMP_FMT_B
        ldx #$00
@iwb_lp:
        lda TMP_FMT_B
        and bit_masks,x
        beq @iwb_0
        lda #$01
        jmp @iwb_i
@iwb_0: lda #$00
@iwb_i:
        eor INVERT_FLAG
        beq @iwb_w
        lda #'B'
        jmp @iwb_o
@iwb_w: lda #'.'
@iwb_o:
        stx TMP_FMT_X
        jsr K_CHROUT
        ldx TMP_FMT_X
        inx
        cpx #$08
        bne @iwb_lp
        rts

; Write KBBD-TXT-1 char annotation for byte A to CHROUT
io_write_char_ann:
        cmp #32
        bne @iwc_p
        lda #<str_k_spc
        ldy #>str_k_spc
        jsr io_write_str
        rts
@iwc_p:
        cmp #33
        bcc @iwc_h
        cmp #127
        bcs @iwc_h
        pha
        lda #$27
        jsr K_CHROUT
        pla
        jsr K_CHROUT
        lda #$27
        jsr K_CHROUT
        rts
@iwc_h:
        pha
        lda #<str_k_0x
        ldy #>str_k_0x
        jsr io_write_str
        pla
        pha
        lsr a
        lsr a
        lsr a
        lsr a
        tax
        lda hex_digits,x
        jsr K_CHROUT
        pla
        and #$0F
        tax
        lda hex_digits,x
        jsr K_CHROUT
        lda #']'
        jsr K_CHROUT
        rts

; Write printer-formatted char label for byte A using PRT_SA (0 or 7)
io_write_prt_char:
        cmp #32
        bne @iwp_p
        lda #<str_spc
        ldy #>str_spc
        jsr io_write_str
        rts
@iwp_p:
        cmp #33
        bcc @iwp_h
        cmp #127
        bcs @iwp_h
        sta TMP_FMT_B
        lda #$27
        jsr K_CHROUT
        lda TMP_FMT_B
        ldx PRT_SA
        bne @iwp_sa7
        ; SA=0 uppercase: fold 'a'..'z' -> 'A'..'Z'
        cmp #'a'
        bcc @iwp_out
        cmp #'z'+1
        bcs @iwp_out
        sec
        sbc #$20
        jmp @iwp_out
@iwp_sa7:
        ; SA=7 Commodore upper/lower: 'A'..'Z' -> +128, 'a'..'z' -> -32
        cmp #'A'
        bcc @iwp_out
        cmp #'Z'+1
        bcs @iwp_s7l
        clc
        adc #$80
        jmp @iwp_out
@iwp_s7l:
        cmp #'a'
        bcc @iwp_out
        cmp #'z'+1
        bcs @iwp_out
        sec
        sbc #$20
@iwp_out:
        jsr K_CHROUT
        lda #$27
        jsr K_CHROUT
        rts
@iwp_h:
        jmp io_write_char_ann

; Check if LINE_BUF starts with null-terminated prefix at (A=lo, Y=hi) -> Carry=1 if match
line_starts_with:
        sta ZP0_LO
        sty ZP0_HI
        ldy #$00
@lsw_lp:
        lda (ZP0_LO),y
        beq @lsw_yes
        cmp LINE_BUF,y
        bne @lsw_no
        iny
        bne @lsw_lp
@lsw_yes:
        sec
        rts
@lsw_no:
        clc
        rts

; =============================================================================
; READ-ONLY DATA, LOOKUP TABLES, CUSTOM BEAD GLYPHS & UI STRINGS
; =============================================================================
        .segment "RODATA"

; Screen RAM row start addresses ($0400 + row*40, rows 0..24)
row_addr_lo:
        .byte <(SCREEN_RAM+0),   <(SCREEN_RAM+40),  <(SCREEN_RAM+80),  <(SCREEN_RAM+120), <(SCREEN_RAM+160)
        .byte <(SCREEN_RAM+200), <(SCREEN_RAM+240), <(SCREEN_RAM+280), <(SCREEN_RAM+320), <(SCREEN_RAM+360)
        .byte <(SCREEN_RAM+400), <(SCREEN_RAM+440), <(SCREEN_RAM+480), <(SCREEN_RAM+520), <(SCREEN_RAM+560)
        .byte <(SCREEN_RAM+600), <(SCREEN_RAM+640), <(SCREEN_RAM+680), <(SCREEN_RAM+720), <(SCREEN_RAM+760)
        .byte <(SCREEN_RAM+800), <(SCREEN_RAM+840), <(SCREEN_RAM+880), <(SCREEN_RAM+920), <(SCREEN_RAM+960)

row_addr_hi:
        .byte >(SCREEN_RAM+0),   >(SCREEN_RAM+40),  >(SCREEN_RAM+80),  >(SCREEN_RAM+120), >(SCREEN_RAM+160)
        .byte >(SCREEN_RAM+200), >(SCREEN_RAM+240), >(SCREEN_RAM+280), >(SCREEN_RAM+320), >(SCREEN_RAM+360)
        .byte >(SCREEN_RAM+400), >(SCREEN_RAM+440), >(SCREEN_RAM+480), >(SCREEN_RAM+520), >(SCREEN_RAM+560)
        .byte >(SCREEN_RAM+600), >(SCREEN_RAM+640), >(SCREEN_RAM+680), >(SCREEN_RAM+720), >(SCREEN_RAM+760)
        .byte >(SCREEN_RAM+800), >(SCREEN_RAM+840), >(SCREEN_RAM+880), >(SCREEN_RAM+920), >(SCREEN_RAM+960)

bit_masks:
        .byte $80, $40, $20, $10, $08, $04, $02, $01

hex_digits:
        .byte "0123456789ABCDEF"

spin_chars:
        .byte CH_WARP, '/', '-', '+'

; Custom 8x8 Tall-Bead Loom Character Glyphs ($78-$7F)
custom_glyphs:
        ; $78 CH_BLK_BEAD: Tall rounded Black bead (6x8 solid cylinder)
        .byte %00111100
        .byte %01111110
        .byte %01111110
        .byte %01111110
        .byte %01111110
        .byte %01111110
        .byte %01111110
        .byte %00111100

        ; $79 CH_WHT_BEAD: Tall rounded White bead (6x8 cylinder w/ subtle center sheen)
        .byte %00111100
        .byte %01111110
        .byte %01111110
        .byte %01100110
        .byte %01100110
        .byte %01111110
        .byte %01111110
        .byte %00111100

        ; $7A CH_WARP: Crisp seamless 1px vertical warp thread
        .byte %00010000
        .byte %00010000
        .byte %00010000
        .byte %00010000
        .byte %00010000
        .byte %00010000
        .byte %00010000
        .byte %00010000

        ; $7B CH_HRULE: Crisp horizontal bar
        .byte %00000000
        .byte %00000000
        .byte %00000000
        .byte %11111111
        .byte %00000000
        .byte %00000000
        .byte %00000000
        .byte %00000000

        ; $7C CH_ARROW: Active tracker pointer (>)
        .byte %00000000
        .byte %00100000
        .byte %00110000
        .byte %00111000
        .byte %00111100
        .byte %00111000
        .byte %00110000
        .byte %00100000

        ; $7D CH_SHUTTLE: Glowing diamond bead shuttle for moving status bar
        .byte %00011000
        .byte %00111100
        .byte %01111110
        .byte %11111111
        .byte %11111111
        .byte %01111110
        .byte %00111100
        .byte %00011000

        ; $7E CH_CARET: Upward decoder slot caret (^)
        .byte %00011000
        .byte %00111100
        .byte %01111110
        .byte %11111111
        .byte %00011000
        .byte %00011000
        .byte %00011000
        .byte %00000000

        ; $7F CH_EMPTY: Empty decoder slot outline
        .byte %00111100
        .byte %01000010
        .byte %01000010
        .byte %01000010
        .byte %01000010
        .byte %01000010
        .byte %01000010
        .byte %00111100

; Demo sample ("Hello C64")
demo_msg_bytes:
        .byte "Hello C64", 0
str_demo_title:
        .asciiz "HELLO C64 SAMPLE"
str_dec_title:
        .asciiz "DECODED BEADS"
str_def_fname:
        .asciiz "HELLO.KBBD"

; UI Banner & Menu Strings (strictly <= 40 columns!)
str_banner:     .asciiz "KITSUNE'S BINARY BEAD DESIGNER 2026"
str_subtitle:   .asciiz "COMMODORE 64 - 6502 ASSEMBLY EDITION"
str_logo_lbl:   .asciiz "LOGO 'K':"
str_logo_dim:   .asciiz "8W X 9WARP"
str_lbl_proj:   .asciiz "PROJECT: "
str_lbl_rows:   .asciiz "ROWS: "
str_lbl_beads:  .asciiz "  BEADS: "
str_pol_norm:   .asciiz "  [B=1 W=0]"
str_pol_inv:    .asciiz "  [W=1 B=0]"
str_lbl_mode:   .asciiz "MODE: "
str_mode_asc:   .asciiz "ASCII (PC)"
str_mode_pet:   .asciiz "PETSCII"
str_lbl_dev:    .asciiz "  DISK:"
str_lbl_prt4:   .asciiz "  PRT:4"

str_m1:         .asciiz "[1] ENTER / EDIT MESSAGE & TITLE"
str_m2:         .asciiz "[2] VIEW PATTERN & WEAVING TRACKER"
str_m3:         .asciiz "[3] DECODE BEADS (B & SPACEBAR)"
str_m4:         .asciiz "[4] BEAD COUNTS & LOOM SIZING"
str_m5:         .asciiz "[5] BEAD LOOM WEAVING GUIDE"
str_m6:         .asciiz "[6] DISK SAVE / LOAD (KBBD-TXT-1)"
str_m7:         .asciiz "[7] PRINT PATTERN (DEVICE 4)"
str_m8:         .asciiz "[8] OPTIONS & LOAD DEMO SAMPLE"
str_mq:         .asciiz "[Q] QUIT TO COMMODORE BASIC"
str_menu_hint:  .asciiz "PRESS A MENU KEY [1-8] OR [Q]"

str_rdy_box:    .asciiz "[READY    ]"
str_stat_ready: .asciiz "READY. SELECT AN OPTION."
str_init_chr:   .asciiz "BUILDING CUSTOM CHARSET..."
str_stat_demo:  .asciiz "LOADING SAMPLE PATTERN..."
str_stat_enc:   .asciiz "ENCODING & BEAD STATS..."
str_stat_draw:  .asciiz "DRAWING BEAD PATTERN..."
str_stat_pol:   .asciiz "RECALCULATING POLARITY..."
str_stat_trk:   .asciiz "TRACKER READY. W/S=ROW."
str_stat_redec: .asciiz "RE-DECODING POLARITY..."
str_stat_copy:  .asciiz "COPYING TO DESIGNER..."
str_stat_calc:  .asciiz "COMPUTING BEAD STATS..."
str_stat_sav:   .asciiz "SAVING KBBD-TXT-1 SEQ..."
str_stat_lod:   .asciiz "LOADING SEQ FILE..."
str_stat_dir:   .asciiz "READING 1541 DIRECTORY..."
str_stat_prt:   .asciiz "PRINTING TO DEVICE 4..."

; Screen 1 Strings
str_s1_hdr:     .asciiz "ENTER / EDIT MESSAGE & TITLE"
str_s1_tlbl:    .asciiz "PROJECT TITLE (MAX 24 CHARS):"
str_s1_mlbl:    .asciiz "CURRENT MESSAGE ("
str_s1_mmax:    .asciiz "/240 CHARS):"
str_empty:      .asciiz "(EMPTY)"
str_s1_o1:      .asciiz "[E] EDIT / TYPE NEW MESSAGE (MAX 240)"
str_s1_o2:      .asciiz "[T] EDIT PROJECT TITLE"
str_s1_o3:      .asciiz "[A] APPEND TEXT TO MESSAGE"
str_s1_o4:      .asciiz "[S] LOAD SAMPLE ('HELLO C64')"
str_s1_o5:      .asciiz "[C] CLEAR MESSAGE"
str_s1_o6:      .asciiz "[V] VIEW PATTERN   [M] MAIN MENU"
str_s1_stat:    .asciiz "USE SHIFT FOR UPPERCASE."
str_ed_title:   .asciiz "TYPE TITLE, RET=OK, STOP=ESC"
str_ed_msg:     .asciiz "TYPE TEXT, RET=SAVE, DEL=BS"
str_no_msg:     .asciiz "NO MESSAGE! ENTER TEXT."

; Screen 2 Strings
str_pat_cols:   .asciiz "ROW   7 6 5 4 3 2 1 0  BITS     HX CHAR"
str_pat_keys:   .asciiz "W/S:ROW  F1/F3:PG  I:INV  E:EDT  M:MNU"
str_pickup:     .asciiz "PICKUP L>R: "
str_act_row:    .asciiz "ACTIVE ROW "
str_act_blk:    .asciiz "   BLK:"
str_act_wht:    .asciiz "  WHT:"
str_needle_tip: .asciiz "NEEDLE: PASS 1 UNDER / PASS 2 OVER"
str_spc:        .asciiz "SPC"

; Screen 3 Strings
str_s3_hdr:     .asciiz "DECODE BEADS"
str_s3_tray:    .asciiz "CURRENT ROW TRAY (LEFT=128..RIGHT=1)"
str_s3_bits:    .asciiz "7 6 5 4 3 2 1 0"
str_s3_dtxt:    .asciiz "DECODED TEXT:"
str_s3_drows:   .asciiz "RECENT DECODED ROWS:"
str_s3_k1:      .asciiz "B:BLK SPC:WHT DEL:UNDO I:INV C:CLR"
str_s3_k2:      .asciiz "U:USE IN DESIGNER   M:MAIN MENU"
str_s3_stat:    .asciiz "TAP [B]=BLACK, [SPC]=WHITE."
str_s3_empty:   .asciiz "(TAP B & SPACE TO DECODE)"
str_s3_full:    .asciiz "BUFFER FULL (240 MAX)!"
str_s3_none:    .asciiz "NOTHING DECODED YET!"

; Screen 4 Strings
str_s4_hdr:     .asciiz "BEAD COUNTS & LOOM SIZING"
str_s4_w:       .asciiz "PATTERN WIDTH : 8 BEADS (9 WARPS)"
str_s4_r:       .asciiz "TOTAL ROWS    : "
str_s4_chars:   .asciiz " CHARACTERS"
str_s4_t:       .asciiz "TOTAL BEADS   : "
str_s4_beads:   .asciiz " BEADS"
str_s4_bk:      .asciiz "BLACK BEADS   : "
str_s4_wh:      .asciiz "WHITE BEADS   : "
str_s4_sp:      .asciiz "  (+10%: "
str_s4_len:     .asciiz "ESTIMATED FINISHED LOOM LENGTH:"
str_s4_del:     .asciiz "11/0 DELICA: "
str_s4_sed:     .asciiz "11/0 SEED  : "
str_mm_open:    .asciiz " MM ("
str_in_close:   .asciiz " IN)"
str_s4_lw:      .asciiz "LOOM WIDTH : 14 MM (0.55 IN)"
str_s4_bar:     .asciiz "BLACK / WHITE BEAD RATIO BAR:"
str_any_menu:   .asciiz "PRESS ANY KEY FOR MAIN MENU"
str_s4_stat:    .asciiz "STATS READY."

; Screen 5 Guide Strings
str_s5_hdr:     .asciiz "BEAD LOOM WEAVING GUIDE ("
str_s5_of3:     .asciiz "/3)"
str_s5_stat:    .asciiz "GUIDE: [N] NEXT, [P] PREV."
str_g_nav:      .asciiz "[N]/SPC:NEXT  [P]:PREV  [M]:MAIN MENU"
str_g1_1:       .asciiz "1. WARP THE LOOM WITH 9 THREADS"
str_g1_2:       .asciiz "8 BEADS WIDE ALWAYS NEEDS 9 VERTICAL"
str_g1_3:       .asciiz "WARP THREADS (BEADS+1), POINTING AWAY"
str_g1_4:       .asciiz "FROM YOU WITH 6 INCH TAILS EACH END."
str_g1_warps:   .asciiz " W1 W2 W3 W4 W5 W6 W7 W8 W9"
str_g1_5:       .asciiz "EACH BEAD SITS TALLER THAN WIDE WITH"
str_g1_6:       .asciiz "ITS HOLE FACING LEFT & RIGHT FOR THE"
str_g1_7:       .asciiz "HORIZONTAL WEFT NEEDLE."
str_g1_8:       .asciiz "TIE 4-5 FT WEFT THREAD TO WARP W1."
str_g2_1:       .asciiz "2. WEAVE ONE 8-BEAD ROW AT A TIME"
str_g2_2:       .asciiz "STEP A - PICK UP 8 BEADS (LEFT>RIGHT)"
str_g2_3:       .asciiz "LOAD 8 BEADS ON NEEDLE FROM BIT 128"
str_g2_4:       .asciiz "(COL 1) DOWN TO BIT 1 (COL 8)."
str_g2_5:       .asciiz "STEP B - PASS 1 (LEFT TO RIGHT)"
str_g2_6:       .asciiz "PASS NEEDLE UNDER ALL 9 WARP THREADS."
str_g2_7:       .asciiz "PUSH EACH BEAD UP BETWEEN WARPS SO"
str_g2_8:       .asciiz "BEADS SIT SNUGLY IN THEIR 8 SLOTS."
str_g2_9:       .asciiz "STEP C - PASS 2 (RIGHT TO LEFT)"
str_g2_10:      .asciiz "RETURN NEEDLE BACK THROUGH ALL 8"
str_g2_11:      .asciiz "BEAD HOLES STRICTLY OVER EVERY WARP"
str_g2_12:      .asciiz "THREAD TO LOCK THE ROW IN PLACE!"
str_g3_1:       .asciiz "3. FINISHING OFF & DECODING"
str_g3_2:       .asciiz "- WEAVE WEFT TAIL BACK THROUGH LAST"
str_g3_3:       .asciiz "  2-3 ROWS AND TRIM CLOSE."
str_g3_4:       .asciiz "- RELEASE WARPS FROM LOOM, TIE PAIRS"
str_g3_5:       .asciiz "  IN DOUBLE SQUARE KNOTS, WEAVE TAILS"
str_g3_6:       .asciiz "  BACK INTO BEADS BEFORE TRIMMING."
str_g3_7:       .asciiz "BINARY READING & PC COMPATIBILITY:"
str_g3_8:       .asciiz "- BIT ORDER: MSB 128 LEFT -> 1 RIGHT"
str_g3_9:       .asciiz "- DEFAULT: BLACK=1 (B), WHITE=0 (.)"
str_g3_10:      .asciiz "- SAVED SEQ FILES USE KBBD-TXT-1"
str_g3_11:      .asciiz "  FORMAT, 100% COMPATIBLE WITH THE"
str_g3_12:      .asciiz "  WINDOWS/LINUX/MACOS DESKTOP APP!"

; Screen 6 Disk Strings & KBBD-TXT-1 Format Templates
str_s6_hdr:     .asciiz "DISK SAVE / LOAD (KBBD-TXT-1 SEQ)"
str_s6_dev:     .asciiz "ACTIVE DISK DEVICE : "
str_s6_fn:      .asciiz "LAST FILENAME      : "
str_s6_rows:    .asciiz "CURRENT ROWS       : "
str_s6_s:       .asciiz "[S] SAVE PROJECT AS KBBD-TXT-1 SEQ"
str_s6_l:       .asciiz "[L] LOAD KBBD-TXT-1 OR TEXT SEQ"
str_s6_d:       .asciiz "[D] SHOW 1541 DISK DIRECTORY ($)"
str_s6_e:       .asciiz "[E] CHECK 1541 DRIVE ERROR CHANNEL"
str_s6_m:       .asciiz "[M] RETURN TO MAIN MENU"
str_s6_stat:    .asciiz "DISK READY."
str_s6_nosv:    .asciiz "NOTHING TO SAVE (0 ROWS)!"
str_s6_sfn:     .asciiz "SAVE FILENAME (MAX 12):"
str_s6_lfn:     .asciiz "LOAD FILENAME (MAX 12):"
str_s6_svok:    .asciiz "SAVED KBBD-TXT-1 OK!"
str_s6_ldok:    .asciiz "LOADED "
str_s6_rws2:    .asciiz " ROWS OK!"
str_s6_dhdr:    .asciiz "1541 DISK DIRECTORY (DEV "
str_dollar:     .asciiz "$"
str_dir_more:   .asciiz "MORE... PRESS ANY KEY."
str_dir_end:    .asciiz "END OF DIR. PRESS ANY KEY."
str_any_cont:   .asciiz "LOAD OK! PRESS ANY KEY."
str_dev_err:    .asciiz "DEVICE NOT PRESENT!"

str_k_eq:       .asciiz "========================================"
str_k_app:      .asciiz "KITSUNE'S BINARY BEAD DESIGNER 2026"
str_k_fmt:      .asciiz "FORMAT: KBBD-TXT-1"
str_k_fmt_p:    .asciiz "FORMAT: "
str_k_prj:      .asciiz "PROJECT: "
str_k_wid:      .asciiz "WIDTH: 8"
str_k_blk_p:    .asciiz "BLACK:"
str_k_b1:       .asciiz "BLACK: 1 (B)"
str_k_w0:       .asciiz "WHITE: 0 (.)"
str_k_b0:       .asciiz "BLACK: 0 (B)"
str_k_w1:       .asciiz "WHITE: 1 (.)"
str_k_rws:      .asciiz "ROWS: "
str_k_pt:       .asciiz "[PLAINTEXT]"
str_k_bp:       .asciiz "[BEAD_PATTERN]"
str_k_hdr:      .asciiz "# ROW  BITS      BEADS     CHAR"
str_k_end:      .asciiz "[END]"
str_k_spc:      .asciiz "' ' (SPC)"
str_k_0x:       .asciiz "[0x"

; Screen 7 Print Strings
str_s7_hdr:     .asciiz "PRINT PATTERN (IEC DEVICE 4)"
str_s7_sa:      .asciiz "PRINTER : DEVICE 4, SA="
str_s7_p:       .asciiz "[P] PRINT PATTERN & LOOM SUMMARY"
str_s7_s:       .asciiz "[S] TOGGLE SA (7=UP/LO, 0=UPPER)"
str_s7_stat:    .asciiz "CONNECT PRINTER TO DEV 4."
str_s7_nop:     .asciiz "NOTHING TO PRINT!"
str_s7_ok:      .asciiz "PRINT DONE! PRESS ANY KEY."
str_prt_err:    .asciiz "PRINTER NOT PRESENT (DEV 4)"
str_p_wid:      .asciiz "WIDTH: 8 BEADS (9 WARP THREADS)"
str_p_hdr:      .asciiz "ROW  BITS      BEADS     CHAR"
str_p_tip:      .asciiz "WEAVE: PASS 1 UNDER / PASS 2 OVER"

; Screen 8 Options & Quit Strings
str_s8_hdr:     .asciiz "OPTIONS & SETTINGS"
str_s8_1:       .asciiz "[1] POLARITY   : "
str_s8_pn:      .asciiz "BLACK=1 / WHITE=0"
str_s8_pv:      .asciiz "WHITE=1 / BLACK=0"
str_s8_2:       .asciiz "[2] CHAR MODE  : "
str_s8_3:       .asciiz "[3] DISK DRIVE : DEVICE "
str_s8_4:       .asciiz "[4] PRINTER SA : "
str_s8_sa7:     .asciiz " (UPPER/LOWER)"
str_s8_sa0:     .asciiz " (UPPERCASE)"
str_s8_5:       .asciiz "[5] LOAD DEMO SAMPLE ('HELLO C64')"
str_s8_stat:    .asciiz "PRESS [1-5] OR [M] MENU."
str_quit_msg:   .byte "KITSUNE'S BINARY BEAD DESIGNER 2026", $0D
                .byte "EXITED CLEANLY TO BASIC V2.", $0D, 0

; =============================================================================
; RUNTIME RAM BUFFERS & VARIABLES ($3800 - $3FFF, NOT STORED IN .PRG)
; =============================================================================
        .segment "BSS"

MSG_BUF:        .res 244        ; Encoded message bytes (up to 240)
DEC_BUF:        .res 244        ; Decoded message bytes (up to 240)
TITLE_BUF:      .res 32         ; Null-terminated project title
FNAME_BUF:      .res 20         ; Null-terminated 1541 filename
LINE_BUF:       .res 80         ; Disk / error channel line buffer
DEC_TRAY:       .res 8          ; Current 8-bead decoder tray (0=W, 1=B)
NUM_DIGS:       .res 8          ; Decimal formatting digit stack

MSG_LEN:        .res 1
INVERT_FLAG:    .res 1
CHAR_MODE:      .res 1
DISK_DEV:       .res 1
PRT_SA:         .res 1
ACTIVE_ROW:     .res 1
TOP_ROW:        .res 1
DEC_LEN:        .res 1
DEC_POS:        .res 1
GUIDE_PAGE:     .res 1
SPIN_IDX:       .res 1
SHUTTLE_X:      .res 1
SHUTTLE_DIR:    .res 1
REV_MASK:       .res 1

TOT_BEADS_LO:   .res 1
TOT_BEADS_HI:   .res 1
BLK_CNT_LO:     .res 1
BLK_CNT_HI:     .res 1
WHT_CNT_LO:     .res 1
WHT_CNT_HI:     .res 1

CUR_SCR_LO:     .res 1
CUR_SCR_HI:     .res 1
CUR_COL_LO:     .res 1
CUR_COL_HI:     .res 1
CUR_COLOR:      .res 1

EDIT_ROW:       .res 1
EDIT_COL:       .res 1
EDIT_MAX:       .res 1
EDIT_LEN:       .res 1
EDIT_PTR_LO:    .res 1
EDIT_PTR_HI:    .res 1

M16_LO:         .res 1
M16_HI:         .res 1
D16_LO:         .res 1
D16_HI:         .res 1

TMP_IDX:        .res 1
TMP_ROW:        .res 1
TMP_COL:        .res 1
TMP_VAL:        .res 1
TMP_BYTE:       .res 1
TMP_LEN:        .res 1
TMP_BLK_ROW:    .res 1
TMP_COL_SAVE:   .res 1
TMP_STR_Y:      .res 1
TMP_BEAD_B:     .res 1
TMP_PROW:       .res 1
TMP_PIDX:       .res 1
TMP_PBYTE:      .res 1
TMP_IS_ACT:     .res 1
TMP_FMT_B:      .res 1
TMP_FMT_X:      .res 1

PARSE_IN_BP:    .res 1
PARSE_IS_KBBD:  .res 1
PARSE_EOF:      .res 1
FNAME_LEN:      .res 1
