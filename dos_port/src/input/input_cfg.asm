; input_cfg.asm — on-disk configuration parser (POKEMON.CFG) for keyboard
; rebinding and input device selection.
;
; Format (POKEMON.CFG):
;   [keyboard]
;   up = up         ; or 0x48 / w
;   down = down     ; or 0x50 / s
;   left = left     ; or 0x4B / a
;   right = right   ; or 0x4D / d
;   a = x           ; or 0x2D / z
;   b = z           ; or 0x2C / x
;   start = enter   ; or 0x1C / space
;   select = backspace ; or 0x0E / tab / rshift
;   device = keyboard  ; or gamepad
;   [gamepad]
;   gamepad_a = 1      ; gameport button (1-4) driving GB A; identity = Gravis order
;   gamepad_b = 2      ; (bottom face on modern diamond pads)
;   gamepad_select = 3
;   gamepad_start = 4
;   [audio]
;   covox_rate = 7000   ; Covox DAC rate in Hz, decimal; clamped 4000-44500
;   device = auto       ; requested device: none|opl|tandy|spk|innova|covox|gb|pas
;                       ; (default auto: a /FLAG above wins, else the OPL
;                       ; probe / speaker auto-fill decides)
;
; Loaded ONCE at boot in boot/entry.asm before any pret-translated code runs.
; Populates static byte literals (cfg_key_*) in memory with fallback to current
; defaults if the file is missing or omitted. Zero parsing overhead during frames.
;
; Build: nasm -f coff -I include/ -I . -o input_cfg.o input_cfg.asm

bits 32

%include "gb_memmap.inc"
%include "gb_macros.inc"

extern ds_base

global input_config_load
global cfg_key_up
global cfg_key_down
global cfg_key_left
global cfg_key_right
global cfg_key_a
global cfg_key_b
global cfg_key_start
global cfg_key_select
global g_input_device
global g_covox_rate
global g_cry_rate
global g_cfg_audio_device
global cfg_pad_a
global cfg_pad_b
global cfg_pad_select
global cfg_pad_start

; Input device constants
INPUT_DEVICE_KBD     equ 0
INPUT_DEVICE_GAMEPAD equ 1

; DPMI real-mode call structure offsets
RMCS_EBX     equ 0x10
RMCS_EDX     equ 0x14
RMCS_ECX     equ 0x18
RMCS_EAX     equ 0x1C
RMCS_FLAGS   equ 0x20
RMCS_DS      equ 0x24
RMCS_SIZE    equ 0x32

CFG_BUF_SIZE equ 4096

section .data
align 4

; --- Configuration Byte Literals (initialized to default bindings) ---
cfg_key_up:     db 0x48    ; Up Arrow
cfg_key_down:   db 0x50    ; Down Arrow
cfg_key_left:   db 0x4B    ; Left Arrow
cfg_key_right:  db 0x4D    ; Right Arrow
cfg_key_a:      db 0x2D    ; 'X'
cfg_key_b:      db 0x2C    ; 'Z'
cfg_key_start:  db 0x1C    ; Enter
cfg_key_select: db 0x0E    ; Backspace
g_input_device: db INPUT_DEVICE_KBD
; Gamepad button remap (POKEMON.CFG [gamepad], parsed once at boot): gameport
; button index (0..3) driving each GB bit. Identity = Gravis order. These four
; bytes MUST stay consecutive and in this order: input_init indexes them as
; [cfg_pad_a + f] when it builds the per-frame lookup table (see input_hal).
cfg_pad_a:      db 0
cfg_pad_b:      db 1
cfg_pad_select: db 2
cfg_pad_start:  db 3
; --- Audio Literals (parsed once at boot; zero per-frame cost) ---
; Covox DAC render/playback rate in Hz (POKEMON.CFG [audio] covox_rate,
; decimal; clamped at parse to 4000-44500). Default is the DSS fixed rate.
g_covox_rate: dw 7000
; Pokemon cry render/playback rate in Hz (POKEMON.CFG [audio] cry_rate,
; decimal; clamped at parse to 4000-44500). Default is 22050 Hz.
g_cry_rate:   dw 22050
; Requested audio device (POKEMON.CFG [audio] device, parsed once at boot;
; zero per-frame cost). 0xFF = auto (default: /FLAG wins, else the OPL probe
; / speaker auto-fill decides); 0 = none (silence like /NOSOUND once no /FLAG
; stands); else a DEV_* index (1 = OPL, 2 = TANDY, 3 = SPK, 4 = INNOVA,
; 5 = COVOX, 8 = CMS, 10 = PAS). Unknown strings leave the default, so a
; typo keeps today's behavior.
g_cfg_audio_device: db 0xFF
; Current [section] while parsing (0 = no header seen yet, 1 = [keyboard],
; 2 = [audio], 3 = [gamepad]). The parser is otherwise section-blind (headers used to be
; skipped); only the two DEVICE rows below consult this, so every other key
; behaves exactly as before.
cfg_section: db 0

cfg_filename:   db "POKEMON.CFG", 0

; --- Option dispatch table for extensible parsing ---
PARSE_TYPE_SCANCODE equ 1
PARSE_TYPE_DEVICE   equ 2
PARSE_TYPE_COVOX_RATE equ 3
PARSE_TYPE_AUDIO_DEVICE equ 4
PARSE_TYPE_GAMEPAD_BUTTON equ 5

align 4
opt_table:
    dd .str_up,     cfg_key_up,     PARSE_TYPE_SCANCODE
    dd .str_down,   cfg_key_down,   PARSE_TYPE_SCANCODE
    dd .str_left,   cfg_key_left,   PARSE_TYPE_SCANCODE
    dd .str_right,  cfg_key_right,  PARSE_TYPE_SCANCODE
    dd .str_a,      cfg_key_a,      PARSE_TYPE_SCANCODE
    dd .str_b,      cfg_key_b,      PARSE_TYPE_SCANCODE
    dd .str_start,  cfg_key_start,  PARSE_TYPE_SCANCODE
    dd .str_select, cfg_key_select, PARSE_TYPE_SCANCODE
    dd .str_device, g_input_device, PARSE_TYPE_DEVICE
    dd .str_covox_rate, g_covox_rate, PARSE_TYPE_COVOX_RATE
    dd .str_cry_rate, g_cry_rate, PARSE_TYPE_COVOX_RATE
    ; The audio DEVICE row shares its key text with the input row above; the
    ; [section] decides which one a line means (see cfg_section + the guards
    ; in apply_config_key_val). Header-less files keep the legacy input
    ; meaning, so nothing already in the field changes hands.
    dd .str_audio_device, g_cfg_audio_device, PARSE_TYPE_AUDIO_DEVICE
    dd .str_gamepad_a, cfg_pad_a, PARSE_TYPE_GAMEPAD_BUTTON
    dd .str_gamepad_b, cfg_pad_b, PARSE_TYPE_GAMEPAD_BUTTON
    dd .str_gamepad_select, cfg_pad_select, PARSE_TYPE_GAMEPAD_BUTTON
    dd .str_gamepad_start, cfg_pad_start, PARSE_TYPE_GAMEPAD_BUTTON
    dd 0 ; terminator

.str_up:     db "UP", 0
.str_down:   db "DOWN", 0
.str_left:   db "LEFT", 0
.str_right:  db "RIGHT", 0
.str_a:      db "A", 0
.str_b:      db "B", 0
.str_start:  db "START", 0
.str_select: db "SELECT", 0
.str_device: db "DEVICE", 0
.str_covox_rate: db "COVOX_RATE", 0
.str_cry_rate:   db "CRY_RATE", 0
.str_audio_device: db "DEVICE", 0
.str_gamepad_a: db "GAMEPAD_A", 0
.str_gamepad_b: db "GAMEPAD_B", 0
.str_gamepad_select: db "GAMEPAD_SELECT", 0
.str_gamepad_start: db "GAMEPAD_START", 0

; --- Key name to scancode lookup table ---
align 4
key_name_table:
    dd .k_up,        0x48
    dd .k_down,      0x50
    dd .k_left,      0x4B
    dd .k_right,     0x4D
    dd .k_enter,     0x1C
    dd .k_return,    0x1C
    dd .k_space,     0x39
    dd .k_tab,       0x0F
    dd .k_backspace, 0x0E
    dd .k_bksp,      0x0E
    dd .k_esc,       0x01
    dd .k_escape,    0x01
    dd .k_lshift,    0x2A
    dd .k_rshift,    0x36
    dd .k_shift,     0x2A
    dd .k_ctrl,      0x1D
    dd .k_alt,       0x38
    ; Alphabet
    dd .k_a, 0x1E
    dd .k_b, 0x30
    dd .k_c, 0x2E
    dd .k_d, 0x20
    dd .k_e, 0x12
    dd .k_f, 0x21
    dd .k_g, 0x22
    dd .k_h, 0x23
    dd .k_i, 0x17
    dd .k_j, 0x24
    dd .k_k, 0x25
    dd .k_l, 0x26
    dd .k_m, 0x32
    dd .k_n, 0x31
    dd .k_o, 0x18
    dd .k_p, 0x19
    dd .k_q, 0x10
    dd .k_r, 0x13
    dd .k_s, 0x1F
    dd .k_t, 0x14
    dd .k_u, 0x16
    dd .k_v, 0x2F
    dd .k_w, 0x11
    dd .k_x, 0x2D
    dd .k_y, 0x15
    dd .k_z, 0x2C
    ; Numbers
    dd .k_0, 0x0B
    dd .k_1, 0x02
    dd .k_2, 0x03
    dd .k_3, 0x04
    dd .k_4, 0x05
    dd .k_5, 0x06
    dd .k_6, 0x07
    dd .k_7, 0x08
    dd .k_8, 0x09
    dd .k_9, 0x0A
    dd 0 ; terminator

.k_up:        db "UP", 0
.k_down:      db "DOWN", 0
.k_left:      db "LEFT", 0
.k_right:     db "RIGHT", 0
.k_enter:     db "ENTER", 0
.k_return:    db "RETURN", 0
.k_space:     db "SPACE", 0
.k_tab:       db "TAB", 0
.k_backspace: db "BACKSPACE", 0
.k_bksp:      db "BKSP", 0
.k_esc:       db "ESC", 0
.k_escape:    db "ESCAPE", 0
.k_lshift:    db "LSHIFT", 0
.k_rshift:    db "RSHIFT", 0
.k_shift:     db "SHIFT", 0
.k_ctrl:      db "CTRL", 0
.k_alt:       db "ALT", 0
.k_a: db "A", 0
.k_b: db "B", 0
.k_c: db "C", 0
.k_d: db "D", 0
.k_e: db "E", 0
.k_f: db "F", 0
.k_g: db "G", 0
.k_h: db "H", 0
.k_i: db "I", 0
.k_j: db "J", 0
.k_k: db "K", 0
.k_l: db "L", 0
.k_m: db "M", 0
.k_n: db "N", 0
.k_o: db "O", 0
.k_p: db "P", 0
.k_q: db "Q", 0
.k_r: db "R", 0
.k_s: db "S", 0
.k_t: db "T", 0
.k_u: db "U", 0
.k_v: db "V", 0
.k_w: db "W", 0
.k_x: db "X", 0
.k_y: db "Y", 0
.k_z: db "Z", 0
.k_0: db "0", 0
.k_1: db "1", 0
.k_2: db "2", 0
.k_3: db "3", 0
.k_4: db "4", 0
.k_5: db "5", 0
.k_6: db "6", 0
.k_7: db "7", 0
.k_8: db "8", 0
.k_9: db "9", 0

section .bss
align 4
rmcs:           resb RMCS_SIZE
dos_buf_seg:    resw 1
dos_buf_sel:    resw 1
dos_buf_ptr:    resd 1
cfg_file_bytes: resd 1

section .text

; ---------------------------------------------------------------------------
; input_config_load — Read POKEMON.CFG if present and update bindings.
; ---------------------------------------------------------------------------
input_config_load:
    pushad

    ; Allocate conventional memory buffer for real-mode INT 21h (DPMI fn 0100h)
    ; Size in paragraphs: (CFG_BUF_SIZE + 15) >> 4 = 256
    mov ax, 0x0100
    mov bx, (CFG_BUF_SIZE + 15) >> 4
    int 0x31
    jc .done

    mov [dos_buf_seg], ax
    mov [dos_buf_sel], dx

    ; Linear pointer = (segment * 16) - ds_base
    movzx eax, ax
    shl eax, 4
    sub eax, [ds_base]
    mov [dos_buf_ptr], eax

    ; Copy filename "POKEMON.CFG" into beginning of conventional buffer (offset 0)
    mov edi, eax
    mov esi, cfg_filename
.copy_fn:
    lodsb
    stosb
    test al, al
    jnz .copy_fn

    ; Open file (INT 21h AH=3Dh, read-only AL=00h, DS:DX -> filename at offset 0)
    lea edi, [rmcs]
    push edi
    mov ecx, RMCS_SIZE
    xor al, al
    rep stosb
    pop edi

    mov dword [edi + RMCS_EAX], 0x3D00      ; AH=3Dh, AL=0 (read-only)
    mov dword [edi + RMCS_EDX], 0           ; offset 0 in DOS buffer
    mov ax, [dos_buf_seg]
    mov [edi + RMCS_DS], ax

    mov ax, 0x0300
    mov bl, 0x21
    xor bh, bh
    xor ecx, ecx
    mov edx, edi
    int 0x31
    jc .free_buf

    test word [edi + RMCS_FLAGS], 1         ; CF=1 on open error (file not found)
    jnz .free_buf

    mov bx, [edi + RMCS_EAX]                ; BX = file handle

    ; Read up to (CFG_BUF_SIZE - 64) bytes at buffer offset 64
    lea edi, [rmcs]
    push edi
    mov ecx, RMCS_SIZE
    xor al, al
    rep stosb
    pop edi

    mov dword [edi + RMCS_EAX], 0x3F00
    mov [edi + RMCS_EBX], ebx
    mov dword [edi + RMCS_ECX], CFG_BUF_SIZE - 64
    mov dword [edi + RMCS_EDX], 64          ; buffer offset 64
    mov ax, [dos_buf_seg]
    mov [edi + RMCS_DS], ax

    mov ax, 0x0300
    mov bl, 0x21
    xor bh, bh
    xor ecx, ecx
    mov edx, edi
    int 0x31

    test word [edi + RMCS_FLAGS], 1
    jnz .read_err
    mov eax, [edi + RMCS_EAX]               ; bytes read
    mov [cfg_file_bytes], eax
    jmp .close_file
.read_err:
    mov dword [cfg_file_bytes], 0
.close_file:

    ; Close file handle (INT 21h AH=3Eh)
    lea edi, [rmcs]
    push edi
    mov ecx, RMCS_SIZE
    xor al, al
    rep stosb
    pop edi

    mov dword [edi + RMCS_EAX], 0x3E00
    mov [edi + RMCS_EBX], ebx

    mov ax, 0x0300
    mov bl, 0x21
    xor bh, bh
    xor ecx, ecx
    mov edx, edi
    int 0x31

    ; Now parse the buffer if bytes read > 0
    mov ecx, [cfg_file_bytes]
    test ecx, ecx
    jz .free_buf

    mov esi, [dos_buf_ptr]
    add esi, 64                             ; start of file data
    call parse_config_buffer

.free_buf:
    ; Free conventional buffer (DPMI fn 0101h)
    mov dx, [dos_buf_sel]
    mov ax, 0x0101
    int 0x31

.done:
    popad
    ret

; ---------------------------------------------------------------------------
; parse_config_buffer — parse text lines in buffer at ESI, length ECX
; ---------------------------------------------------------------------------
parse_config_buffer:
    pushad
    lea ebx, [esi + ecx]                    ; EBX = buffer end pointer

.line_loop:
    cmp esi, ebx
    jae .parse_done

    ; Skip leading spaces / tabs / newlines
.skip_leading:
    cmp esi, ebx
    jae .parse_done
    mov al, [esi]
    cmp al, ' '
    je .inc_lead
    cmp al, 9                               ; tab
    je .inc_lead
    cmp al, 10                              ; LF
    je .inc_lead
    cmp al, 13                              ; CR
    je .inc_lead
    jmp .got_line_start
.inc_lead:
    inc esi
    jmp .skip_leading

.got_line_start:
    ; Check for comment or section header
    mov al, [esi]
    cmp al, '#'
    je .skip_to_eol
    cmp al, ';'
    je .skip_to_eol
    cmp al, '['
    je .section_header

    ; Found potential key. Record key start
    mov edx, esi                            ; EDX = key start

    ; Scan until '=', EOL, or comment
.find_equals:
    cmp esi, ebx
    jae .parse_done
    mov al, [esi]
    cmp al, '='
    je .found_equals
    cmp al, 10
    je .line_loop
    cmp al, 13
    je .line_loop
    cmp al, '#'
    je .skip_to_eol
    cmp al, ';'
    je .skip_to_eol
    inc esi
    jmp .find_equals

.found_equals:
    mov edi, esi                            ; EDI = end of key (points to '=')
    inc esi                                 ; ESI = start of value

    ; Trim trailing whitespace from key [EDX .. EDI)
.trim_key_tail:
    cmp edi, edx
    jbe .skip_to_eol                        ; empty key
    mov al, [edi - 1]
    cmp al, ' '
    je .dec_key_tail
    cmp al, 9
    je .dec_key_tail
    jmp .key_trimmed
.dec_key_tail:
    dec edi
    jmp .trim_key_tail

.key_trimmed:
    ; Trim leading whitespace from value at ESI
.trim_val_lead:
    cmp esi, ebx
    jae .parse_done
    mov al, [esi]
    cmp al, ' '
    je .inc_val_lead
    cmp al, 9
    je .inc_val_lead
    jmp .got_val_start
.inc_val_lead:
    inc esi
    jmp .trim_val_lead

.got_val_start:
    mov ebp, esi                            ; EBP = val start

    ; Scan until EOL or comment for value end
.find_val_end:
    cmp esi, ebx
    jae .got_val_end
    mov al, [esi]
    cmp al, 10
    je .got_val_end
    cmp al, 13
    je .got_val_end
    cmp al, '#'
    je .got_val_end
    cmp al, ';'
    je .got_val_end
    inc esi
    jmp .find_val_end

.got_val_end:
    push esi                                ; save current scan pointer for next line
    mov ecx, esi                            ; ECX = end of val

    ; Trim trailing whitespace from value [EBP .. ECX)
.trim_val_tail:
    cmp ecx, ebp
    jbe .apply_done                         ; empty val
    mov al, [ecx - 1]
    cmp al, ' '
    je .dec_val_tail
    cmp al, 9
    je .dec_val_tail
    jmp .val_trimmed
.dec_val_tail:
    dec ecx
    jmp .trim_val_tail

.val_trimmed:
    ; Now we have:
    ;   Key: [EDX .. EDI)
    ;   Val: [EBP .. ECX)
    call apply_config_key_val

.apply_done:
    pop esi                                 ; restore scan pointer
    jmp .skip_to_eol

.section_header:
    call update_cfg_section                 ; ESI at '[', EBX = end; ESI kept

.skip_to_eol:
    cmp esi, ebx
    jae .parse_done
    mov al, [esi]
    inc esi
    cmp al, 10
    jne .skip_to_eol
    jmp .line_loop

.parse_done:
    popad
    ret

; ---------------------------------------------------------------------------
; apply_config_key_val
; In: EDX = key start, EDI = key end
;     EBP = val start, ECX = val end
; ---------------------------------------------------------------------------
apply_config_key_val:
    pushad

    ; Match key against opt_table
    lea esi, [opt_table]

.match_opt_loop:
    mov eax, [esi]                          ; EAX = opt string ptr
    test eax, eax
    jz .opt_not_found

    ; Compare string at EAX with key [EDX .. EDI)
    push esi
    mov esi, eax
    mov eax, edx                            ; EAX = key start
.cmp_key_chars:
    cmp eax, edi
    jae .key_at_end
    mov bl, [eax]
    mov bh, [esi]
    test bh, bh
    jz .key_mismatch                        ; opt string shorter than key
    ; Case-insensitive uppercase compare
    and bl, 0xDF
    and bh, 0xDF
    cmp bl, bh
    jne .key_mismatch
    inc eax
    inc esi
    jmp .cmp_key_chars

.key_at_end:
    cmp byte [esi], 0
    jne .key_mismatch                       ; opt string longer than key

    ; Matched! Pop opt_table ptr
    pop esi
    mov eax, [esi + 8]                      ; EAX = parse type

    ; The two DEVICE rows share the key text "DEVICE" — the [section] decides
    ; which one a line means. Header-less files predate sections and keep the
    ; legacy input meaning, so the audio row matches under [audio] only and
    ; the input row everywhere but [audio].
    cmp eax, PARSE_TYPE_DEVICE
    jne .not_input_device
    cmp byte [cfg_section], 2
    je .section_mismatch
.not_input_device:
    cmp eax, PARSE_TYPE_AUDIO_DEVICE
    jne .check_gamepad_btn
    cmp byte [cfg_section], 2
    jne .section_mismatch
    jmp .dispatch_parse
.check_gamepad_btn:
    cmp eax, PARSE_TYPE_GAMEPAD_BUTTON
    jne .dispatch_parse
    cmp byte [cfg_section], 3
    jne .section_mismatch
.dispatch_parse:
    mov edi, [esi + 4]                      ; EDI = target byte ptr (after section check passes)
    ; Parse value [EBP .. ECX) based on type
    cmp eax, PARSE_TYPE_SCANCODE
    je .parse_scancode
    cmp eax, PARSE_TYPE_DEVICE
    je .parse_device
    cmp eax, PARSE_TYPE_COVOX_RATE
    je .parse_covox_rate
    cmp eax, PARSE_TYPE_AUDIO_DEVICE
    je .parse_audio_device
    cmp eax, PARSE_TYPE_GAMEPAD_BUTTON
    je .parse_gamepad_button
    jmp .apply_exit

.section_mismatch:
    add esi, 12                             ; next entry (3 dwords)
    jmp .match_opt_loop

.key_mismatch:
    pop esi
    add esi, 12                             ; next entry (3 dwords)
    jmp .match_opt_loop

.opt_not_found:
    jmp .apply_exit

; --- Value Parsers ---

.parse_device:
    ; Check for "GAMEPAD" or "JOYSTICK" vs "KEYBOARD"
    mov esi, ebp
    cmp esi, ecx
    jae .apply_exit
    mov al, [esi]
    and al, 0xDF
    cmp al, 'G'                             ; Gamepad
    je .set_gamepad
    cmp al, 'J'                             ; Joystick
    je .set_gamepad
    mov byte [edi], INPUT_DEVICE_KBD
    jmp .apply_exit
.set_gamepad:
    mov byte [edi], INPUT_DEVICE_GAMEPAD
    jmp .apply_exit

.parse_scancode:
    ; Check if value starts with "0X" or "$" or is decimal/hex
    mov esi, ebp
    cmp esi, ecx
    jae .apply_exit

    ; Check if it matches "0X" or "$"
    mov al, [esi]
    cmp al, '$'
    je .parse_hex_dollar
    cmp al, '0'
    jne .try_name_lookup
    inc esi
    cmp esi, ecx
    jae .try_name_lookup
    mov al, [esi]
    and al, 0xDF
    cmp al, 'X'
    jne .try_name_lookup
    inc esi                                 ; skip 'x'

    ; Parse hex string starting at ESI up to ECX
    call parse_hex_number
    mov [edi], al
    jmp .apply_exit

.parse_hex_dollar:
    inc esi
    call parse_hex_number
    mov [edi], al
    jmp .apply_exit

.try_name_lookup:
    ; Match string [EBP .. ECX) against key_name_table
    lea esi, [key_name_table]

.match_name_loop:
    mov eax, [esi]
    test eax, eax
    jz .apply_exit                          ; not found in name table

    push esi
    mov esi, eax
    mov eax, ebp
.cmp_name_chars:
    cmp eax, ecx
    jae .name_at_end
    mov bl, [eax]
    mov bh, [esi]
    test bh, bh
    jz .name_mismatch
    and bl, 0xDF
    and bh, 0xDF
    cmp bl, bh
    jne .name_mismatch
    inc eax
    inc esi
    jmp .cmp_name_chars

.name_at_end:
    cmp byte [esi], 0
    jne .name_mismatch

    ; Matched key name!
    pop esi
    mov eax, [esi + 4]                      ; EAX = scancode
    mov [edi], al
    jmp .apply_exit

.name_mismatch:
    pop esi
    add esi, 8                              ; next entry (2 dwords)
    jmp .match_name_loop

.parse_covox_rate:
    ; Decimal Hz into a word literal, clamped 4000-44500. Below 4 kHz the
    ; Nyquist limit eats GB bass; above ~44.5 kHz exceeds any real parallel
    ; port. A non-digit ends the parse; an empty (or zero) value clamps up
    ; to the floor, since 0 Hz is below the usable range, not a default.
    mov esi, ebp
    xor eax, eax
.dec_loop:
    cmp esi, ecx
    jae .dec_done
    mov bl, [esi]
    cmp bl, '0'
    jb .dec_done
    cmp bl, '9'
    ja .dec_done
    sub bl, '0'
    movzx ebx, bl
    imul eax, eax, 10
    add eax, ebx
    inc esi
    jmp .dec_loop
.dec_done:
    cmp eax, 4000
    jae .dec_hi
    mov eax, 4000
.dec_hi:
    cmp eax, 44500
    jbe .dec_store
    mov eax, 44500
.dec_store:
    mov [edi], ax
    jmp .apply_exit

.parse_audio_device:
    ; Value [EBP .. ECX) names the requested device (case-insensitive):
    ; NONE = 0 (silence), OPL = 1, TANDY = 2, SPK = 3, INNOVA = 4,
    ; COVOX = 5, GB = 8, PAS = 10 (DEV_* indices; the 0xFF auto default
    ; stands on any other text, so a typo keeps today's behavior). Length
    ; first, then letters; every compare feeds its own branch, no flags carry.
    mov esi, ebp
    mov edx, ecx
    sub edx, esi                            ; EDX = value length
    cmp edx, 2
    je .aud_2
    cmp edx, 3
    je .aud_3
    cmp edx, 4
    je .aud_4
    cmp edx, 5
    je .aud_5
    cmp edx, 6
    je .aud_6
    jmp .apply_exit
.aud_2:                                     ; GB -> 8
    mov al, [esi]
    and al, 0xDF
    cmp al, 'G'
    jne .apply_exit
    mov al, [esi + 1]
    and al, 0xDF
    cmp al, 'B'
    jne .apply_exit
    mov byte [edi], 8
    jmp .apply_exit
.aud_3:                                     ; OPL -> 1, SPK -> 3, PAS -> 10
    mov al, [esi]
    and al, 0xDF
    cmp al, 'O'
    je .aud_opl
    cmp al, 'S'
    je .aud_spk
    cmp al, 'P'
    je .aud_pas
    jmp .apply_exit
.aud_opl:
    mov al, [esi + 1]
    and al, 0xDF
    cmp al, 'P'
    jne .apply_exit
    mov al, [esi + 2]
    and al, 0xDF
    cmp al, 'L'
    jne .apply_exit
    mov byte [edi], 1
    jmp .apply_exit
.aud_spk:
    mov al, [esi + 1]
    and al, 0xDF
    cmp al, 'P'
    jne .apply_exit
    mov al, [esi + 2]
    and al, 0xDF
    cmp al, 'K'
    jne .apply_exit
    mov byte [edi], 3
    jmp .apply_exit
.aud_pas:
    mov al, [esi + 1]
    and al, 0xDF
    cmp al, 'A'
    jne .apply_exit
    mov al, [esi + 2]
    and al, 0xDF
    cmp al, 'S'
    jne .apply_exit
    mov byte [edi], 10
    jmp .apply_exit
.aud_4:                                     ; NONE -> 0
    mov al, [esi]
    and al, 0xDF
    cmp al, 'N'
    jne .apply_exit
    mov al, [esi + 1]
    and al, 0xDF
    cmp al, 'O'
    jne .apply_exit
    mov al, [esi + 2]
    and al, 0xDF
    cmp al, 'N'
    jne .apply_exit
    mov al, [esi + 3]
    and al, 0xDF
    cmp al, 'E'
    jne .apply_exit
    mov byte [edi], 0
    jmp .apply_exit
.aud_5:                                     ; TANDY -> 2, COVOX -> 5
    mov al, [esi]
    and al, 0xDF
    cmp al, 'T'
    je .aud_tandy
    cmp al, 'C'
    je .aud_covox
    jmp .apply_exit
.aud_tandy:
    mov al, [esi + 1]
    and al, 0xDF
    cmp al, 'A'
    jne .apply_exit
    mov al, [esi + 2]
    and al, 0xDF
    cmp al, 'N'
    jne .apply_exit
    mov al, [esi + 3]
    and al, 0xDF
    cmp al, 'D'
    jne .apply_exit
    mov al, [esi + 4]
    and al, 0xDF
    cmp al, 'Y'
    jne .apply_exit
    mov byte [edi], 2
    jmp .apply_exit
.aud_covox:
    mov al, [esi + 1]
    and al, 0xDF
    cmp al, 'O'
    jne .apply_exit
    mov al, [esi + 2]
    and al, 0xDF
    cmp al, 'V'
    jne .apply_exit
    mov al, [esi + 3]
    and al, 0xDF
    cmp al, 'O'
    jne .apply_exit
    mov al, [esi + 4]
    and al, 0xDF
    cmp al, 'X'
    jne .apply_exit
    mov byte [edi], 5
    jmp .apply_exit
.aud_6:                                     ; INNOVA -> 4
    mov al, [esi]
    and al, 0xDF
    cmp al, 'I'
    jne .apply_exit
    mov al, [esi + 1]
    and al, 0xDF
    cmp al, 'N'
    jne .apply_exit
    mov al, [esi + 2]
    and al, 0xDF
    cmp al, 'N'
    jne .apply_exit
    mov al, [esi + 3]
    and al, 0xDF
    cmp al, 'O'
    jne .apply_exit
    mov al, [esi + 4]
    and al, 0xDF
    cmp al, 'V'
    jne .apply_exit
    mov al, [esi + 5]
    and al, 0xDF
    cmp al, 'A'
    jne .apply_exit
    mov byte [edi], 4
    jmp .apply_exit

.parse_gamepad_button:
    ; Decimal gameport button 1-4 -> store 0-3. Anything else keeps the
    ; default (identity = Gravis order), so a typo can't deaden the pad.
    mov esi, ebp
    xor eax, eax
.gpb_loop:
    cmp esi, ecx
    jae .gpb_done
    mov bl, [esi]
    cmp bl, '0'
    jb .gpb_done
    cmp bl, '9'
    ja .gpb_done
    sub bl, '0'
    movzx ebx, bl
    imul eax, eax, 10
    add eax, ebx
    inc esi
    jmp .gpb_loop
.gpb_done:
    cmp eax, 1
    jb .apply_exit
    cmp eax, 4
    ja .apply_exit
    dec eax
    mov [edi], al
    jmp .apply_exit

.apply_exit:
    popad
    ret

; ---------------------------------------------------------------------------
; update_cfg_section — set cfg_section from the [name] header line at ESI.
; In: ESI = line start ('['), EBX = buffer end. Out: cfg_section = 1 for
; [keyboard], 2 for [audio], 0 for anything else (unknown or malformed keeps
; the legacy section-blind behavior for every key but DEVICE). Name match is
; case-insensitive with optional blanks around the name; anything past the
; ']' is the caller's to skip. Preserves all registers.
; ---------------------------------------------------------------------------
update_cfg_section:
    pushad
    mov byte [cfg_section], 0               ; default: unknown
    lea edx, [esi + 1]                      ; past '['
.skip_pre:
    cmp edx, ebx
    jae .done
    mov al, [edx]
    cmp al, ' '
    je .pre_next
    cmp al, 9
    je .pre_next
    jmp .have_name
.pre_next:
    inc edx
    jmp .skip_pre
.have_name:
    mov al, [edx]
    and al, 0xDF
    cmp al, 'K'
    je .try_keyboard
    cmp al, 'A'
    je .try_audio
    cmp al, 'G'
    je .try_gamepad
    jmp .done
.try_keyboard:
    lea ecx, [edx + 8]
    cmp ecx, ebx
    ja .done
    mov al, [edx + 1]
    and al, 0xDF
    cmp al, 'E'
    jne .done
    mov al, [edx + 2]
    and al, 0xDF
    cmp al, 'Y'
    jne .done
    mov al, [edx + 3]
    and al, 0xDF
    cmp al, 'B'
    jne .done
    mov al, [edx + 4]
    and al, 0xDF
    cmp al, 'O'
    jne .done
    mov al, [edx + 5]
    and al, 0xDF
    cmp al, 'A'
    jne .done
    mov al, [edx + 6]
    and al, 0xDF
    cmp al, 'R'
    jne .done
    mov al, [edx + 7]
    and al, 0xDF
    cmp al, 'D'
    jne .done
    mov cl, 1
    lea edx, [edx + 8]
    jmp .expect_close
.try_audio:
    lea ecx, [edx + 5]
    cmp ecx, ebx
    ja .done
    mov al, [edx + 1]
    and al, 0xDF
    cmp al, 'U'
    jne .done
    mov al, [edx + 2]
    and al, 0xDF
    cmp al, 'D'
    jne .done
    mov al, [edx + 3]
    and al, 0xDF
    cmp al, 'I'
    jne .done
    mov al, [edx + 4]
    and al, 0xDF
    cmp al, 'O'
    jne .done
    mov cl, 2
    lea edx, [edx + 5]
    jmp .expect_close
.try_gamepad:
    lea ecx, [edx + 7]
    cmp ecx, ebx
    ja .done
    mov al, [edx + 1]
    and al, 0xDF
    cmp al, 'A'
    jne .done
    mov al, [edx + 2]
    and al, 0xDF
    cmp al, 'M'
    jne .done
    mov al, [edx + 3]
    and al, 0xDF
    cmp al, 'E'
    jne .done
    mov al, [edx + 4]
    and al, 0xDF
    cmp al, 'P'
    jne .done
    mov al, [edx + 5]
    and al, 0xDF
    cmp al, 'A'
    jne .done
    mov al, [edx + 6]
    and al, 0xDF
    cmp al, 'D'
    jne .done
    mov cl, 3
    lea edx, [edx + 7]
.expect_close:
    cmp edx, ebx
    jae .done
    mov al, [edx]
    cmp al, ']'
    je .matched
    cmp al, ' '
    je .close_next
    cmp al, 9
    je .close_next
    jmp .done
.close_next:
    inc edx
    jmp .expect_close
.matched:
    mov [cfg_section], cl
.done:
    popad
    ret

; ---------------------------------------------------------------------------
; parse_hex_number — parse hex digits at [ESI .. ECX) into AL
; ---------------------------------------------------------------------------
parse_hex_number:
    xor eax, eax
.hex_loop:
    cmp esi, ecx
    jae .hex_done
    mov bl, [esi]
    inc esi
    cmp bl, '0'
    jb .hex_done
    cmp bl, '9'
    jbe .is_digit
    and bl, 0xDF
    cmp bl, 'A'
    jb .hex_done
    cmp bl, 'F'
    ja .hex_done
    sub bl, 'A' - 10
    jmp .accum
.is_digit:
    sub bl, '0'
.accum:
    shl al, 4
    or al, bl
    jmp .hex_loop
.hex_done:
    ret
