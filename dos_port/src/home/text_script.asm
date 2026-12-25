; text_script.asm — DisplayTextID dialogue-dispatch tree.
;
; Faithful translation of pret `home/text_script.asm` (Pokémon Yellow):
; DisplayTextID / CloseTextDisplay / HoldTextDisplayOpen and the special-case
; dialogue branches (mart / PokéCenter nurse / fainted / blacked-out / repel /
; Pikachu-emotion / Safari game-over). Plus the general `DisplayTextBoxID`
; dispatcher (pret home/textbox.asm). `FarPrintText` (pret home/print_num.asm) was
; also carried here until chunk 18 moved it to src/home/print_num.asm.
;
; This file is linked in the default build. The ordinary map-text path uses the
; port's generated flat map table, while the TEXT_PREDEF path preserves pret's
; wCurMapTextPtr lookup. The service-dialog tails below are intentionally owned
; by their subsystems; unresolved behavior lives behind structured stubs there,
; not behind a DisplayTextID link-time stand-in.
;
; Register map (project convention): A=AL, HL=ESI, BC=BX (B=BH,C=BL),
; DE=DX (D=DH,E=DL), EBP=GB base; GB memory accessed as [EBP + addr].
; GB 16-bit pointers are treated as EBP-relative GB-space addresses and read
; little-endian (x86 is LE, matching the GB) only for the TEXT_PREDEF path.
; Ordinary map text uses the port's generated flat MapTextTablePointers table.
;
;   ── ADDRESSING MODEL CAVEAT (follow-up glue) ──────────────────────────────
;   pret resolves the text address by walking the map's ROM text-pointer table
;   via `wCurMapTextPtr`. The port's live map text subsystem is generated as flat
;   {dd stream, dd size} rows and published as w_map_text_table_ptr. The ordinary
;   map path therefore uses that flat table, while the TEXT_PREDEF path keeps the
;   faithful 16-bit GB pointer walk used by PrintPredefTextID.
;
; Build: nasm -f coff -I include/ -I . -o text_script.o text_script.asm

bits 32

%include "gb_memmap.inc"
%include "gb_constants.inc"
%include "gb_macros.inc"                ; BUG_FIX_LEVEL
%include "gb_text.inc"                  ; text_far / text_end wrappers
%include "assets/event_constants.inc"
%include "events.inc"

section .text

global UnknownText_2812
global DisplayTextID
global AfterDisplayingTextID
global HoldTextDisplayOpen
global CloseTextDisplay
global DisplayPokemartDialogue
global DisplayPokemonCenterDialogue     ; SCRIPT table target (gen_npc_dialogs.py nurse rows)
global PokecenterNurseScript            ; SCRIPT table shim: pushes hLoadedROMBank (see below)
global LoadItemList

; ── text printers (text/text.asm) ──
extern PrintText                    ; pret PrintText (window.asm) — ESI = FLAT TX stream ptr
extern PrintText_NoCreatingTextBox                  ; pret PrintText_NoCreatingTextBox
extern DelayFrame
extern WaitForTextScrollButtonPress ; src/home/joypad2.asm

; ── non-home glue ─────────────────────────────────────────────────────────────
; RESOLVED (menus S2): DisplayTextIDInit is now a real linked routine
; (src/engine/menus/display_text_id_init.asm).
extern DisplayTextIDInit
extern SwitchToMapRomBank               ; ld a,[wCurMap]; bankswitch (flat = no-op wrapper)
extern InitMapSprites                   ; reload sprite tile patterns after text
extern LoadCurrentMapView
extern LoadPlayerSpriteGraphics
extern UpdateSprites                    ; src/home/update_sprites.asm — final jp target
extern LoadGBPal                        ; palettes/fade (Wave 10)
extern hide_window                      ; src/ppu/ppu.asm — empty the window list (count=0)
extern BankswitchCommon                 ; home/bankswitch2.asm (no-op flat)
extern text_row_stride
extern menu_redraw_cb
extern w_map_text_table_ptr             ; map_sprites.asm — flat ptr to current map TextTable
extern w_predef_text_table_ptr           ; home/predef_text.asm — port-only flat ptr to TextPredefs
%ifdef DEBUG_POKECENTER_HEAL
extern pokecenter_heal_dump_armed
%endif
%ifdef DEBUG_VENDING
extern vending_dump_armed
%endif
%ifdef DEBUG_PRIZE_CORNER
extern prize_corner_dump_armed
%endif
%ifdef DEBUG_POKEMART
extern pokemart_dump_armed
%endif
%ifdef DEBUG_SIGNTEXT
extern DumpBackbuffer                  ; src/debug/debug_dump.asm — sign golden dump
%endif
extern wMapSpriteData                   ; map_sprites.asm — flat [movbyte2,textid] per slot
extern TrainerTalkHook                  ; src/scripts/trainer_map_script.asm — TEXT_ENTRY_TRAINER_TALK
extern DisplayStartMenu
extern TalkToPikachu                    ; callfar (engine/pikachu)
extern PrintSafariGameOverText          ; callfar (engine/safari)
; The home-layer dispatch to these non-home service bodies is faithful. Some
; service bodies remain structured stubs in their owning subsystem.
extern DisplayPokemartDialogue_         ; homecall (engine/menus)
extern DisplayPokemonCenterDialogue_    ; homecall (engine/menus)
extern TextScript_ItemStoragePC
extern TextScript_BillsPC
extern TextScript_PokemonCenterPC
extern VendingMachineMenu               ; farcall
extern TextScript_GameCornerPrizeMenu
extern CableClubNPC                     ; callfar
; RESOLVED (menus S2): the DisplayTextBoxID home wrapper now lives canonically in
;   src/home/textbox.asm (linked), calling the real DisplayTextBoxID_
;   (src/engine/menus/text_box.asm). The interim definition here is gone.
extern DisplayTextBoxID
extern Joypad                           ; src/home/joypad.asm
extern msgbox_dialog                    ; src/home/text.asm — overworld dialog projection
extern text_msgbox                      ; src/home/text.asm — active msgbox projection (msgbox.inc)

; ---------------------------------------------------------------------------
; UnknownText_2812 — pret home/text_script.asm, marked `; unreferenced` there and
; unreferenced here too. A plain text_far wrapper over _PokemonText ("#MON!"),
; ported because it is a real pret label with a real stream; the payload is
; Tier-1 data from gen_overworld_strings.py, never hand-encoded.
; ---------------------------------------------------------------------------
UnknownText_2812:
    text_far _PokemonText
    text_end

; ─────────────────────────────────────────────────────────────────────────────
; DisplayTextID — display sign messages, sprite dialog, etc.
; INPUT: [hSpriteIndex]==[hTextID] = sprite ID or text ID (same HRAM slot).
; pret home/text_script.asm:DisplayTextID
; ─────────────────────────────────────────────────────────────────────────────
DisplayTextID:
    ; ldh a,[hLoadedROMBank] / push af   (save bank around the whole routine)
    movzx eax, byte [ebp + hLoadedROMBank]
    push eax

    ; farcall DisplayTextIDInit — box setup / reg save (non-home, deferred)
    call DisplayTextIDInit
    mov dword [text_msgbox], msgbox_dialog ; ensure active projection is overworld dialog

    ; ld hl, wTextPredefFlag / bit BIT_TEXT_PREDEF,[hl] / res BIT_TEXT_PREDEF,[hl]
    ; jr nz,.skipSwitchToMapBank
    xor edi, edi                         ; 0 = flat map TextTable, 1 = GB pointer table
    mov al, [ebp + wTextPredefFlag]
    mov ah, al                          ; save original for the bit test (below)
    ; res BIT_TEXT_PREDEF,[hl] (clear regardless — pret does `res` after `bit`).
    ; NOTE: `and` sets x86 flags, so it must precede the deciding `test`.
    and al, ~(1 << BIT_TEXT_PREDEF) & 0xFF
    mov [ebp + wTextPredefFlag], al
    ; bit BIT_TEXT_PREDEF,[hl] / jr nz — branch on the ORIGINAL flag value
    test ah, (1 << BIT_TEXT_PREDEF)
    jnz .skipSwitchToMapBank
    ; ld a,[wCurMap] / call SwitchToMapRomBank
    mov al, [ebp + wCurMap]
    call SwitchToMapRomBank
    xor edi, edi                         ; ordinary map table: flat {ptr,size} rows
    jmp .selectMapTextTable
.skipSwitchToMapBank:
    mov edi, 1                           ; TEXT_PREDEF keeps the GB pointer-table path
.selectMapTextTable:
    ; ld a,30 / ldh [hFrameCounter],a  — used as joypad poll timer (half a second)
    mov al, 30
    mov [ebp + hFrameCounter], al

    ; ld hl, wCurMapTextPtr / ld a,[hli] / ld h,[hl] / ld l,a  → hl = map text pointer.
    ; Port ordinary maps use w_map_text_table_ptr (flat {ptr,size} rows) instead.
    test edi, edi
    jnz .loadPredefTextPtr
    mov esi, [w_map_text_table_ptr]
    jmp .checkTextTable
.loadPredefTextPtr:
    ; TEXT_PREDEF: read the port-only FLAT table pointer published by
    ; PrintPredefTextID, NOT `movzx esi, word [ebp + wCurMapTextPtr]`. That GB walk
    ; was the Option-A blocker: TextPredefs and its streams are flat program-image
    ; data, so truncating the table address to 16 bits and dereferencing it as
    ; [ebp + offset] read unrelated bytes inside the GB allocation — silent
    ; corruption, and no static gate could catch it. wCurMapTextPtr is still written
    ; and restored byte-faithfully by Set/RestoreMapTextPointer; it is simply no
    ; longer the thing this branch dereferences. See the DEVIATION in
    ; src/home/predef_text.asm.
    mov esi, [w_predef_text_table_ptr]
.checkTextTable:
    ; ld d,$00 / ldh a,[hTextID] / ld [wSpriteIndex],a
    xor edx, edx                        ; d = 0 (de high byte)
    movzx eax, byte [ebp + hTextID]
    mov [ebp + wSpriteIndex], al

    ; dict TEXT_START_MENU, DisplayStartMenu   (and a / jp z since id==0)
    ;
    ; *** ORDER IS LOAD-BEARING. *** This dispatch MUST be tested BEFORE the
    ; null-text-table guard below, and that is also pret's order: pret's
    ; home/text_script.asm runs `dict TEXT_START_MENU, DisplayStartMenu` (:29)
    ; immediately after loading hTextID and only dereferences the map text
    ; pointer much later (:60) — pret has no null bail at all. The port needs
    ; one (its ordinary-map table is a flat {dd stream, dd size} array) but
    ; placing it first made START do NOTHING on every map whose
    ; MapTextTablePointers entry is 0: 34 maps, emitted as `dd 0 ; (no NPCs)`
    ; by assets/npc_dialogs/all_dialogs.inc. Measured live 2026-10-01 on
    ; REDS_HOUSE_2F (0x26), the first map of a new game — w_map_text_table_ptr
    ; was 0, DisplayStartMenu was never reached, and the same press worked one
    ; map later (REDS_HOUSE_1F, non-null).
    test al, al
    jz DisplayStartMenu

    ; PORT-ONLY guard, now at the point pret first dereferences the table: an
    ; ordinary map with no NPC dialogs publishes a NULL pointer, so bail rather
    ; than index through it. Reached only for non-zero text IDs.
    ; DEVIATION{class=data-model; pret=home/text_script.asm:DisplayTextID; behavior=an ordinary map whose generated MapTextTablePointers entry is 0 bails to AfterDisplayingTextID instead of indexing a null table, so a non-zero hTextID resolves to no text; evidence=the port publishes the map text table as a flat stream-and-size pointer array (w_map_text_table_ptr, map_sprites.asm) and 34 maps have no NPC dialogs so all_dialogs.inc emits a null entry for them, where pret always has a real wCurMapTextPtr table; lifetime=retire if the generator emits an empty table instead of a null pointer}
    test esi, esi
    jz AfterDisplayingTextID
    ; dict TEXT_PIKACHU_ANIM, DisplayPikachuEmotion
    cmp al, TEXT_PIKACHU_ANIM
    jz DisplayPikachuEmotion
    ; dict TEXT_SAFARI_GAME_OVER, DisplaySafariGameOverText
    cmp al, TEXT_SAFARI_GAME_OVER
    jz DisplaySafariGameOverText
    ; dict TEXT_MON_FAINTED, DisplayPokemonFaintedText
    cmp al, TEXT_MON_FAINTED
    jz DisplayPokemonFaintedText
    ; dict TEXT_BLACKED_OUT, DisplayPlayerBlackedOutText
    cmp al, TEXT_BLACKED_OUT
    jz DisplayPlayerBlackedOutText
    ; dict TEXT_REPEL_WORE_OFF, DisplayRepelWoreOffText
    cmp al, TEXT_REPEL_WORE_OFF
    jz DisplayRepelWoreOffText

    ; ── sprite-vs-textID branch: if hSpriteIndex >= wNumSprites → skip sprite path ──
    ; ld a,[wNumSprites]/ld e,a ; ldh a,[hSpriteIndex]; cp e; jr z .spriteHandling;
    ; jr nc,.skipSpriteHandling
    mov dl, [ebp + wNumSprites]          ; e = wNumSprites
    movzx eax, byte [ebp + hSpriteIndex] ; a = sprite ID (restore a, clobbered above)
    cmp al, dl
    je .spriteHandling
    ja .skipSpriteHandling
.spriteHandling:
    ; get the text ID of the sprite:
    ;   push hl ; ld hl,wMapSpriteData ; ldh a,[hSpriteIndex]; dec a; add a; ld e,a;
    ;   ld d,0 ; add hl,de ; inc hl ; ld a,[hl] ; pop hl
    push esi                             ; push hl (preserve map text ptr)
    movzx eax, byte [ebp + hSpriteIndex]
    dec al
    add al, al                           ; a = (spriteID-1)*2
    movzx edx, al                        ; de = a (d=0)
    movzx eax, byte [wMapSpriteData + edx + 1] ; a = text ID of the sprite (byte 1 of entry)
    pop esi                              ; pop hl (map text ptr)
.skipSpriteHandling:
    ; ── look up the address of the text in the map's text entries ──
    ; dec a ; ld e,a ; ld d,0 ; add hl,de ; add hl,de ; ld a,[hli]; ld h,[hl]; ld l,a
    dec al
    movzx edx, al                        ; de = (textID-1), d=0
    ; ONE lookup for BOTH tables. The predef table now uses the same flat
    ; {dd stream, dd size} rows as the per-map table (Option A, 2026-08-02), so the
    ; old `.lookupGbPointerTable` GB-address-space walk — hl += 2*(id-1), wrap to 16
    ; bits, movzx from [ebp+esi] — is GONE rather than left unreachable. It was only
    ; ever correct for streams living inside the GB allocation, and the port has
    ; none. EDI still selects which TABLE was loaded above; it no longer selects a
    ; lookup shape.
    lea edx, [edx * 8]                   ; flat rows are {dd stream, dd size}
    mov ebx, [esi + edx + 4]             ; 0xFFFFFFFF marks text_asm script entry
    mov esi, [esi + edx]                 ; flat pointer to TX stream
    test esi, esi
    jnz .gotTextPtr
    jmp AfterDisplayingTextID
.gotTextPtr:
    cmp ebx, 0xFFFFFFFF
    jne .notScriptEntry
    call esi                             ; text_asm routine owns its own text stream
    jmp AfterDisplayingTextID
.notScriptEntry:
    ; 0xFFFFFFFE TRAINER TALK — the pointer is a TRAINER HEADER, not a stream and
    ; not a routine. CheckNPCInteraction's dispatch
    ; (src/engine/overworld/map_sprites.asm) has always handled this discriminator;
    ; DisplayTextID tested ONLY 0xFFFFFFFF and fell through to .readFirstByte, so a
    ; trainer row printed the HEADER BYTES as a text stream.
    ;
    ; MEASURED 2026-08-05, and it is the root cause of BOTH open symptoms: the
    ; garbage pre-battle/NPC text, and the TextBoxBorder page fault filed as
    ; regression-battle-live-trainer-entry-exits. Route3TrainerHeader2 begins
    ; `db 0x04, 0x20` + `dd 0xD7C2` = bytes 04 20 C2 D7 00. Walked as text, 0x04 IS
    ; TX_BOX, whose operands then read addr_lo=$20, addr_hi=$C2 -> ESI=$C220 and
    ; height=$D7, width=$00 -> EBX=$D700 — byte for byte the registers in that
    ; fault report. This is the caller the bug-class memory said to find; the
    ; TextBoxBorder counter-width fix bounded the blast radius but could not, and
    ; must not, be read as fixing this.
    ;
    ; This is the trainer path DisplayEnemyTrainerTextAndStartBattle takes:
    ; it calls DisplayTextID with the trainer's sprite index.
    cmp ebx, 0xFFFFFFFE
    jne .readFirstByte
    call TrainerTalkHook                 ; ESI = flat trainer-header ptr (pret: ld hl)
    jmp AfterDisplayingTextID
.readFirstByte:
    ; ld a,[hl] — a = first byte of text.
    ; ESI IS FLAT HERE ON BOTH PATHS. This read was `[ebp + esi]`, which on the
    ; ordinary map path double-biased an already-flat pointer from
    ; w_map_text_table_ptr and landed outside the ~96 KB GB allocation, so the
    ; TX_SCRIPT_* dispatch below compared an arbitrary byte. It was masked
    ; because that garbage rarely equals a TX_SCRIPT_* constant and
    ; PrintText_NoCreatingTextBox then received the correct flat ESI — i.e. the
    ; whole golden suite passed THROUGH the bug rather than over it.
    movzx eax, byte [esi]

    ; ── check first byte of text for special cases (pret `dict`/`dict2`) ──
    ; dict  TX_SCRIPT_MART,             DisplayPokemartDialogue
    cmp al, TX_SCRIPT_MART
    jz DisplayPokemartDialogue
    ; dict  TX_SCRIPT_POKECENTER_NURSE, DisplayPokemonCenterDialogue
    cmp al, TX_SCRIPT_POKECENTER_NURSE
    jz DisplayPokemonCenterDialogue
    ; dict  TX_SCRIPT_PLAYERS_PC,       TextScript_ItemStoragePC
    cmp al, TX_SCRIPT_PLAYERS_PC
    jz TextScript_ItemStoragePC
    ; dict  TX_SCRIPT_BILLS_PC,         TextScript_BillsPC
    cmp al, TX_SCRIPT_BILLS_PC
    jz TextScript_BillsPC
    ; dict  TX_SCRIPT_POKECENTER_PC,    TextScript_PokemonCenterPC
    cmp al, TX_SCRIPT_POKECENTER_PC
    jz TextScript_PokemonCenterPC
    ; dict2 TX_SCRIPT_VENDING_MACHINE,  farcall VendingMachineMenu
    cmp al, TX_SCRIPT_VENDING_MACHINE
    jnz .notVending
    call VendingMachineMenu              ; farcall (bank switch = no-op flat)
    jmp AfterDisplayingTextID
.notVending:
    ; dict  TX_SCRIPT_PRIZE_VENDOR,     TextScript_GameCornerPrizeMenu
    cmp al, TX_SCRIPT_PRIZE_VENDOR
    jz TextScript_GameCornerPrizeMenu
    ; dict2 TX_SCRIPT_CABLE_CLUB_RECEPTIONIST, callfar CableClubNPC
    cmp al, TX_SCRIPT_CABLE_CLUB_RECEPTIONIST
    jnz .notCableClub
    call CableClubNPC                    ; callfar
    jmp AfterDisplayingTextID
.notCableClub:

    ; call PrintText_NoCreatingTextBox   (ESI already = text stream)
    mov dword [text_msgbox], msgbox_dialog     ; overworld dialog projection
    call PrintText_NoCreatingTextBox
    ; ld a,[wDoNotWaitForButtonPressAfterDisplayingText]; and a; jr nz,HoldTextDisplayOpen
    mov al, [ebp + wDoNotWaitForButtonPressAfterDisplayingText]
    test al, al
    jnz HoldTextDisplayOpen
    ; fall through to AfterDisplayingTextID

AfterDisplayingTextID:
    %ifdef DEBUG_SIGNTEXT
    ; Streamed-text golden: the sign's two-page stream has been fully printed via
    ; PrintText (including the <cont> scroll that AutoKey answered), so the box now
    ; shows page 2 ("journey await!") and waits for the final A. Dump before that
    ; wait — the exact state the mGBA golden captures. The ShowTextStream hook that
    ; previously served this gate no longer fires after the DisplayTextID realign
    ; (b76b5e063), so this is the replacement.
    call DelayFrame
    call DelayFrame
    call DelayFrame
    call DumpBackbuffer
    %endif
%ifdef DEBUG_ITEMTM
    ; TM teach: the "X learned Y!" message would hang waiting for A via
    ; WaitForTextScrollButtonPress / HoldTextDisplayOpen. Auto-advance headless.
    push ecx
    mov ecx, 30
.tm_item_after:
    call DelayFrame
    loop .tm_item_after
    pop ecx
    jmp CloseTextDisplay
%endif
    ; ld a,[wEnteringCableClub]; and a; jr nz,HoldTextDisplayOpen
    mov al, [ebp + wEnteringCableClub]
    test al, al
    jnz HoldTextDisplayOpen
    call WaitForTextScrollButtonPress
    ; fall through to hold-open

; loop to hold the dialogue box open as long as the player keeps holding A
HoldTextDisplayOpen:
    call DelayFrame
    call Joypad                         ; pret: call Joypad
    mov al, [ebp + hJoyHeld]
    test al, PAD_A
    jnz HoldTextDisplayOpen
    ; fall through to CloseTextDisplay

CloseTextDisplay:
    ; ld a,[wCurMap]; call SwitchToMapRomBank
    mov al, [ebp + wCurMap]
    call SwitchToMapRomBank
    ; ld a,$90; ldh [hWY],a   — move the window off screen
    ; TODO-HW: software PPU window register (hWY shadow of rWY)
    mov al, 0x90
    mov [ebp + hWY], al
    ; PORT PROJECTION of that pret store: the port's dialog box is a WINDOW
    ; DESCRIPTOR (PrintText's dialog projection registers it via
    ; set_single_window), so "move the window off screen" means dismissing the
    ; descriptor — hide_window empties the list and parks hWY at RENDER_H.
    ; WITHOUT this, a text closed on the direct-DisplayTextID path (map scripts,
    ; trainer engage) left its window registered forever: the walk-tile reload
    ; below swaps the font out of vFont, and the stale window kept compositing
    ; its $80+ glyph ids as walk-tile garbage. Invisible on the trainer path
    ; only because the battle takes the screen immediately (ea7fe429's stale-box
    ; diagnosis); user-visible in the Pallet Oak cutscene, whose next beat is
    ; Oak's walk (maintainer repro 2026-08-06). CheckNPCInteraction's dialog
    ; wrapper already made this exact call (overworld.asm .dialog_done), which
    ; is why ordinary NPC/sign dialog never showed it.
    call hide_window
    call DelayFrame
    call LoadGBPal
    ; xor a; ldh [hAutoBGTransferEnabled],a — disable continuous WRAM→VRAM transfer
    xor eax, eax
    mov [ebp + hAutoBGTransferEnabled], al

    ; ── restore each sprite's original facing direction (walk 15 structs) ──
    ; ld hl, wSprite01StateData2OrigFacingDirection ; ld c, NUM_SPRITESTATEDATA_STRUCTS-1
    ; ld de, SPRITESTATEDATA1_LENGTH
    ; .loop: ld a,[hl]; dec h; ld [hl],a; inc h; add hl,de; dec c; jr nz,.loop
    ; Flat port: OrigFacing is in StateData2 ($C2xx); FacingDirection is the same
    ; low byte one page lower in StateData1 ($C1xx) — pret's `dec h`/`inc h` = -0x100.
    mov esi, wSprite01StateData2OrigFacingDirection
    mov cl, NUM_SPRITESTATEDATA_STRUCTS - 1
.restoreSpriteFacingDirectionLoop:
    mov al, [ebp + esi]                  ; a = SPRITESTATEDATA2_ORIGFACINGDIRECTION
    mov [ebp + esi - 0x100], al          ; dec h → StateData1 FACINGDIRECTION
    add esi, SPRITESTATEDATA1_LENGTH      ; add hl, de (0x10)
    dec cl
    jnz .restoreSpriteFacingDirectionLoop

    ; call InitMapSprites — reload sprite tiles (text overwrote some)
    call InitMapSprites
    ; ld hl, wFontLoaded ; res BIT_FONT_LOADED,[hl]
    and byte [ebp + wFontLoaded], ~(1 << BIT_FONT_LOADED) & 0xFF
    ; ld a,[wStatusFlags6]; bit BIT_FLY_WARP,a; call z, LoadPlayerSpriteGraphics
    mov al, [ebp + wStatusFlags6]
    test al, (1 << BIT_FLY_WARP)
    jnz .skipLoadPlayerGfx
    call LoadPlayerSpriteGraphics
.skipLoadPlayerGfx:
    call LoadCurrentMapView
    mov dword [text_row_stride], 20     ; restore overworld dialog stride
    mov dword [menu_redraw_cb], 0       ; disarm menu redraw callback
    ; pop af / call BankswitchCommon — restore the entry ROM bank (no-op flat)
    pop eax
    call BankswitchCommon
%ifdef DEBUG_POKECENTER_HEAL
    mov byte [pokecenter_heal_dump_armed], 1
%endif
%ifdef DEBUG_VENDING
    mov byte [vending_dump_armed], 1
%endif
%ifdef DEBUG_PRIZE_CORNER
    mov byte [prize_corner_dump_armed], 1
%endif
%ifdef DEBUG_POKEMART
    mov byte [pokemart_dump_armed], 1
%endif
    ; jp UpdateSprites
    jmp UpdateSprites

; ─────────────────────────────────────────────────────────────────────────────
; DisplayPokemartDialogue — pret home/text_script.asm:136
; ─────────────────────────────────────────────────────────────────────────────
DisplayPokemartDialogue:
    push esi                             ; push hl (text ptr → points at TX_SCRIPT_MART byte)
    mov esi, PokemartGreetingText        ; ld hl, PokemartGreetingText
    mov dword [text_msgbox], msgbox_dialog     ; overworld dialog projection
    call PrintText
    ; Discard held-A that dismissed the greeting so the mart's BUY/SELL/QUIT
    ; menu (HandleMenuInput via hJoy5, hJoy7==0→hJoyHeld) doesn't read it as
    ; a fresh A press and autoadvance into BUY.
    xor eax, eax
    mov [ebp + hJoyPressed], al
    mov [ebp + hJoyHeld], al
    pop esi                              ; pop hl
    inc esi                              ; inc hl — skip the TX_SCRIPT_MART byte → item list
    call LoadItemList
    mov al, PRICEDITEMLISTMENU
    mov [ebp + wListMenuID], al
    ; homecall DisplayPokemartDialogue_  (bank switch = no-op flat)
    call DisplayPokemartDialogue_
    jmp AfterDisplayingTextID

PokemartGreetingText:
    text_far _PokemartGreetingText
    text_end

; ─────────────────────────────────────────────────────────────────────────────
; LoadItemList — pret home/text_script.asm:152. Copies the $ff-terminated item id
; list at HL into wItemList and records the source pointer in wItemListPointer.
; ─────────────────────────────────────────────────────────────────────────────
LoadItemList:
    mov al, 1
    mov [ebp + wUpdateSpritesEnabled], al
    ; ld a,h; ld [wItemListPointer],a ; ld a,l; ld [wItemListPointer+1],a
    ; NOTE (faithful quirk): pret stores H then L, i.e. BIG-endian into wItemListPointer.
    mov eax, esi
    mov [ebp + wItemListPointer], ah     ; high byte first
    mov [ebp + wItemListPointer + 1], al ; low byte second
    ; ld de, wItemList ; .loop: ld a,[hli]; ld [de],a; inc de; cp $ff; jr nz,.loop
    mov edx, wItemList
.loop:
    mov al, [esi]
    inc esi
    mov [ebp + edx], al
    inc edx
    cmp al, 0xFF
    jne .loop
    ret

; ─────────────────────────────────────────────────────────────────────────────
; DisplayPokemonCenterDialogue — pret home/text_script.asm:168
; ─────────────────────────────────────────────────────────────────────────────
DisplayPokemonCenterDialogue:
    ; zero hItemPrice (3 bytes) — pret notes this serves no purpose but is faithful
    xor eax, eax
    mov [ebp + hItemPrice], al
    mov [ebp + hItemPrice + 1], al
    mov [ebp + hItemPrice + 2], al
    inc esi                              ; inc hl
    ; homecall DisplayPokemonCenterDialogue_
    call DisplayPokemonCenterDialogue_
    jmp AfterDisplayingTextID

; ─────────────────────────────────────────────────────────────────────────────
; PokecenterNurseScript — PORT-ONLY glue, no pret counterpart.
; CheckNPCInteraction dispatches SCRIPT entries by calling the flat routine
; pointer directly (call edi). DisplayPokemonCenterDialogue_ runs the full
; healing dialogue flow, whose farewell text already waits for a button press
; (ends in `done` / 0x57). Setting wDoNotWaitForButtonPressAfterDisplayingText = 1
; signals CheckNPCInteraction to skip npc_dialog_wait_impl and cleanly tear down
; the dialog via .dialog_done.
; DEVIATION{class=projection; pret=home/text_script.asm:DisplayTextID; behavior=the nurse text id dispatches through CheckNPCInteraction's generated SCRIPT table into this shim which calls DisplayPokemonCenterDialogue_ directly and returns to CheckNPCInteraction's dialog teardown; evidence=the port's overworld NPC-talk path is the generated dialog table map_sprites.asm CheckNPCInteraction which owns the dialog lifecycle and teardown; lifetime=permanent overworld dialog-dispatch projection}
; ─────────────────────────────────────────────────────────────────────────────
PokecenterNurseScript:
    xor eax, eax
    mov [ebp + hItemPrice], al
    mov [ebp + hItemPrice + 1], al
    mov [ebp + hItemPrice + 2], al
    call DisplayPokemonCenterDialogue_
    mov byte [ebp + wDoNotWaitForButtonPressAfterDisplayingText], 1
%ifdef DEBUG_POKECENTER_HEAL
    mov byte [pokecenter_heal_dump_armed], 1
%endif
    ret

; ─────────────────────────────────────────────────────────────────────────────
; DisplaySafariGameOverText — pret home/text_script.asm:179
; ─────────────────────────────────────────────────────────────────────────────
DisplaySafariGameOverText:
    call PrintSafariGameOverText         ; callfar
    jmp AfterDisplayingTextID

; ─────────────────────────────────────────────────────────────────────────────
; DisplayPokemonFaintedText — pret home/text_script.asm:183
; ─────────────────────────────────────────────────────────────────────────────
DisplayPokemonFaintedText:
    mov esi, PokemonFaintedText
    mov dword [text_msgbox], msgbox_dialog     ; overworld dialog projection
    call PrintText
    jmp AfterDisplayingTextID

PokemonFaintedText:
    text_far _PokemonFaintedText
    text_end

; ─────────────────────────────────────────────────────────────────────────────
; DisplayPlayerBlackedOutText — pret home/text_script.asm:192
; ─────────────────────────────────────────────────────────────────────────────
DisplayPlayerBlackedOutText:
    mov esi, PlayerBlackedOutText
    mov dword [text_msgbox], msgbox_dialog     ; overworld dialog projection
    call PrintText
    ; ld a,[wStatusFlags6]; res BIT_ALWAYS_ON_BIKE,a; ld [wStatusFlags6],a
    mov al, [ebp + wStatusFlags6]
    and al, ~(1 << BIT_ALWAYS_ON_BIKE) & 0xFF
    mov [ebp + wStatusFlags6], al
    CheckEvent EVENT_IN_SAFARI_ZONE
    jz .didnotblackoutinsafari
    xor al, al
    mov [ebp + wNumSafariBalls], al
    mov [ebp + wSafariSteps], al
    mov [ebp + wSafariSteps + 1], al
    ResetEvent EVENT_IN_SAFARI_ZONE
    xor al, al
    mov [ebp + wNextSafariZoneGateScript], al
    mov [ebp + wSafariZoneGateCurScript], al
.didnotblackoutinsafari:
    jmp HoldTextDisplayOpen

PlayerBlackedOutText:
    text_far _PlayerBlackedOutText
    text_end

; ─────────────────────────────────────────────────────────────────────────────
; DisplayRepelWoreOffText — pret home/text_script.asm:214
; ─────────────────────────────────────────────────────────────────────────────
DisplayRepelWoreOffText:
    mov esi, RepelWoreOffText
    mov dword [text_msgbox], msgbox_dialog     ; overworld dialog projection
    call PrintText
    jmp AfterDisplayingTextID

RepelWoreOffText:
    text_far _RepelWoreOffText
    text_end

; ─────────────────────────────────────────────────────────────────────────────
; DisplayPikachuEmotion — pret home/text_script.asm:223
; ─────────────────────────────────────────────────────────────────────────────
DisplayPikachuEmotion:
    call TalkToPikachu                   ; callfar
    jmp CloseTextDisplay

; ─────────────────────────────────────────────────────────────────────────────
; DisplayTextBoxID — moved to its canonical pret home, src/home/textbox.asm
; (menus S2). Externed above.
; ─────────────────────────────────────────────────────────────────────────────

%include "assets/text_script_text.inc"
