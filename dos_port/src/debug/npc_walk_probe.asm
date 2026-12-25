; ===========================================================================
; npc_walk_probe.asm — port-only fixture for two movement.asm fixes.
; Guard: %ifdef DEBUG_NPC_WALK_PROBE, which REQUIRES DEBUG_NPC_WALK (transport).
;
; SUBJECTS
;   FIX 1  CheckSpriteAvailability's grass comparand must be the 2x2 block's
;          TOP-RIGHT tile, not whatever EAX happened to hold.
;   FIX 2  CanWalkOntoTile must commit YDISPLACEMENT/XDISPLACEMENT only after
;          sprite collision accepts the step.
;
; WHY A PROBE AND NOT A GOLDEN. The 2026-11 board rejected an RNG-driven
; roaming design for three correct reasons: a passable=0 byte cannot tell wall
; from visible-zone bound from sprite collision from STAY, and nothing isolated
; an ACCEPTED step. So every case below carries the three facts needed to
; attribute its outcome:
;     tilePassable  IsTilePassable(destination tile)
;     collBit       COLLISIONDATA & direction bit, from a pre-pass that runs
;                   DetectCollisionBetweenSprites the same way the subject does
;     cf            TryWalking's own answer
; Attribution is mechanical: CF=1 + tilePassable=1 + collBit=1 => SPRITE
; COLLISION; tilePassable=0 => WALL; tilePassable=1 + collBit=0 => BOUND; CF=0
; => ACCEPTED. No Random_ call happens in this file, so no case depends on the
; port's RNG stream and no run is frame-count dependent.
;
; WHAT IS REAL. TryWalking is called with the exact input set UpdateNPCSprite
; builds (movement.asm:365-403): EBX = GetTileSpriteStandsOn(slot) plus the
; direction delta, CL = [ebp+EBX], BL = direction bit, CH = facing, DH/DL =
; step. Everything below TryWalking — SetSpriteDirectionAndStepVectors, CanWalkOntoTile,
; IsTilePassable, DetectCollisionBetweenSprites, both bound tests, AdvanceSpriteMapPosition —
; is production code. Only the random direction CHOICE is bypassed.
;
; PLACEMENT GEOMETRY. InitializeSpriteScreenPosition gives
; YPixels = ((MAPY-wYCoord)<<4)-4 and XPixels = ((MAPX-wXCoord)<<4), and
; DetectCollisionBetweenSprites snaps to 16px cells, so block delta 0 is cell 0
; and one block east is cell 16. A step is only blocked by sprite collision when
; the other sprite sits where the step would land, so the collision case puts
; the NPC one block NORTH of the player and steps SOUTH, into the player's own
; block — the one destination tile whose passability the fixture does not have
; to guess, because the player is standing on it. The accepted case uses the
; same pose and steps AWAY, discovering a passable destination with an
; IsTilePassable scan in a fixed direction order (deterministic, not map-pinned).
;
; TRANSPORT. Records go into npc_log and are written by DumpNpcLog (NPCLOG.BIN);
; both are exported only under DEBUG_NPC_WALK. That flag also makes
; CanWalkOntoTile call npc_dbg_record, so npc_dbg_record's 12-byte rows
; INTERLEAVE with this file's 16-byte rows in one file. Every row here starts
; with A5 5A and a reader MUST filter on it; npc_dbg_record's first byte is
; (slot >> 4) = 0 or 1, so the magic cannot collide. Do not move these rows
; elsewhere and do not edit npc_dbg_record's columns for them (board #33).
;
; RECORD — 16 bytes:
;   +0 A5, +1 5A, +2 kind (1=walk, 2=grass), +3 caseID, +15 status
;     (0x11 conclusive / 0xEE precondition failed)
;   walk caseIDs: 1 accepted, 2 sprite-collision, 3 displacement-bound control.
;   grass caseIDs: 4 forced grass tile, 5 forced non-grass tile, 6 margin band,
;                  0xFF nothing to run (no visible sprite slot).
;   kind 1: +4 dirBit, +5 preY, +6 preX, +7 tilePassable, +8 collBit,
;           +9 ok (1 = TryWalking ACCEPTED, i.e. CF cleared; 0 = refused — this is
;           a boolean success flag, NOT the raw CF bit),
;           +10 postY, +11 postX, +12 npcMAPY, +13 npcMAPX, +14 destTile
;   kind 2: +4 dy, +5 dx, +6 tileIsGrassTile, +7 grassPrio, +8 cf(invisible),
;           +10 wGrassTile, +11 SLOT, +14 tileAtTR.  +9, +12, +13 are UNUSED in
;           kind 2 (they hold whatever the previous record left there; a reader
;           must not consume them).
;
; Exit: DumpNpcLog writes NPCLOG.BIN and terminates the program.
; ===========================================================================

%ifdef DEBUG_NPC_WALK_PROBE

bits 32

%include "gb_memmap.inc"
%include "gb_macros.inc"

extern TryWalking                     ; src/engine/overworld/movement.asm
extern GetTileSpriteStandsOn          ; src/engine/overworld/movement.asm
extern IsTilePassable                 ; src/home/copy2.asm (tail -> _IsTilePassable)
extern DetectCollisionBetweenSprites  ; src/engine/overworld/sprite_collisions.asm
extern InitializeSpriteScreenPosition ; src/engine/overworld/movement.asm
extern CheckSpriteAvailability        ; src/engine/overworld/movement.asm

extern npc_log                        ; src/debug/debug_dump.asm (%ifdef DEBUG_NPC_WALK)
extern npc_log_n                      ; src/debug/debug_dump.asm (%ifdef DEBUG_NPC_WALK)
extern DumpNpcLog                     ; src/debug/debug_dump.asm (%ifdef DEBUG_NPC_WALK)
extern g_bg_whiteout                  ; src/ppu/ppu.asm — 1 = whiteout takeover
extern g_window_count                 ; src/ppu/ppu.asm — window descriptor count

global NpcWalkProbeRun

NPC_PROBE_SLOT   equ 0x10             ; slot 1; slots are 16 bytes apart
NPC_PROBE_PIC    equ 1                ; any nonzero PICTUREID (collision returns early on 0)
NPC_PROBE_LOG_CAP equ 4096 - 16

section .bss
probe_dir:      resb 1                ; 1=east 2=west 4=south 8=north
probe_preY:     resb 1
probe_preX:     resb 1
probe_postY:    resb 1
probe_postX:    resb 1
probe_tilePass: resb 1
probe_collBit:  resb 1
probe_ok:       resb 1                ; 1 = TryWalking accepted (CF clear), 0 = refused
probe_slot:     resb 1                ; grass fixture: the slot the map actually shows
probe_tmp:      resb 1                ; slot scan cursor
probe_forcedTile: resb 1              ; the byte written into the compared tilemap cell
probe_case:     resb 1                ; grass case id (4/5/6)
probe_destTile: resb 1
probe_saveWUSE: resb 1                ; wUpdateSpritesEnabled across the pre-pass
probe_poseDY:   resb 1                ; grass case: pose arguments + verdict, kept
probe_poseDX:   resb 1                ; in memory because the calls between the
probe_invis:    resb 1                ; pose and the record clobber the registers
probe_haveTR:   resb 1                ; 1 = the pose's block is inside wTileMap

section .text

; ---------------------------------------------------------------------------
; NpcWalkProbeRun — the fixture. Never returns.
; ---------------------------------------------------------------------------
NpcWalkProbeRun:
    ; Independent of how the gate chain was entered: no window in front of the
    ; sprites, and wWalkCounter 0 so CheckSpriteAvailability updates grass.
    mov dword [g_bg_whiteout], 0
    mov dword [g_window_count], 0
    mov byte [ebp + wWalkCounter], 0
    ; Every walk-case field starts zeroed, so an INCONCLUSIVE case (0xEE) is
    ; never mistaken for a case that ran and produced 0.
    mov byte [probe_tilePass], 0
    mov byte [probe_collBit], 0
    mov byte [probe_ok], 0
    mov byte [probe_postY], 0
    mov byte [probe_postX], 0
    mov byte [probe_destTile], 0

    ; --- player pose: slot 0 exactly on (wYCoord, wXCoord) -------------------
    ; MAPY/MAPX carry pret's +4 block bias (gen_map_headers emits y+4/x+4), so a
    ; sprite on the player's own block has delta 4, not 0: YPixels = 4*16-4 = 60
    ; -> YAdj 0x40, XPixels = 4*16 = 64 -> XAdj 0x40. One block north is delta 3
    ; -> YAdj 0x30, i.e. exactly one 16px collision cell away. Both sides of
    ; every collision assertion below are computed by production code
    ; (InitializeSpriteScreenPosition + DetectCollisionBetweenSprites).
    xor esi, esi
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_PICTUREID], NPC_PROBE_PIC
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YSTEPVECTOR], 0
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XSTEPVECTOR], 0
    mov al, [ebp + wYCoord]
    add al, 4
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY], al
    mov al, [ebp + wXCoord]
    add al, 4
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX], al
    call InitializeSpriteScreenPosition

    ; --- CASE 1: accepted step ----------------------------------------------
    ; NPC one block north, stepping away: west, then east, then north — first
    ; destination whose tile IsTilePassable accepts. Nothing passable => the
    ; case is recorded INCONCLUSIVE, never as a pass (board #33).
    call ProbePoseNpcNorth
    mov byte [probe_dir], 2
    call ProbeTileForDir
    cmp byte [probe_tilePass], 1
    je .case1Run
    mov byte [probe_dir], 1
    call ProbeTileForDir
    cmp byte [probe_tilePass], 1
    je .case1Run
    mov byte [probe_dir], 8
    call ProbeTileForDir
    cmp byte [probe_tilePass], 1
    jne .case1Emit
.case1Run:
    call ProbeWalkCase
    mov dl, 0x11
    jmp .case1Store
.case1Emit:
    mov dl, 0xEE                        ; precondition failed
.case1Store:
    mov al, 1
    call ProbeEmitWalk
    call ProbeResetCounters

    ; --- CASE 2: sprite-collision rejection ---------------------------------
    ; Same pose, stepping SOUTH into the player's block. tilePassable must read
    ; 1 (the player's tile); the discriminator is the counter, not the block.
    call ProbePoseNpcNorth
    mov byte [probe_dir], 4
    call ProbeTileForDir
    call ProbeWalkCase
    mov dl, 0x11
    cmp byte [probe_tilePass], 1
    je .case2Store
    mov dl, 0xEE
.case2Store:
    mov al, 2
    call ProbeEmitWalk
    call ProbeResetCounters

    ; --- CASE 3: bound control ----------------------------------------------
    ; Stepping north with YDISPLACEMENT 0 is refused by the port's own bound
    ; test before any store, on BOTH builds, with collBit 0 — so a reader can
    ; tell this refusal apart from case 2's.
    call ProbePoseNpcNorth
    mov byte [ebp + NPC_PROBE_SLOT + wSpriteStateData2 + SPRITESTATEDATA2_YDISPLACEMENT], 0
    mov byte [probe_dir], 8
    call ProbeTileForDir
    call ProbeWalkCase
    mov dl, 0x11
    cmp byte [probe_tilePass], 1
    je .case3Store
    mov dl, 0xEE
.case3Store:
    mov al, 3
    call ProbeEmitWalk
    call ProbeResetCounters

    ; --- FIX 1: CONTROLLED TILEMAP fixture ----------------------------------
    ; The previous blind sweep is RETIRED, not tuned. Measured on the fixed
    ; build (board #65): all 16 rows came back invisible=1 and no TOP-RIGHT tile
    ; of 0x52 existed anywhere in the grid. Cause: every candidate posed SLOT 1,
    ; and CheckSpriteAvailability's first act is IsObjectHidden -> bail to
    ; .spriteInvisible; one slot the map rejects makes ALL of its candidates
    ; invisible, so the sweep could never reach the grass logic. Worse, it also
    ; depended on the map happening to contain the tileset's grass tile.
    ; Now: find a slot the map actually SHOWS (nonzero PICTUREID and a visible
    ; answer), then WRITE the byte the routine compares into its TOP-RIGHT
    ; wTileMap cell — grass tile, then a non-grass tile, then one margin-band
    ; pose. Three rows, each with a known input, instead of 16 with an unknown
    ; one.
    call ProbeFindVisibleSlot
    mov al, [probe_slot]
    test al, al
    jz .grassNoSlot

    ; (4) the compared cell IS the grass tile -> GRASSPRIORITY must be 0x80
    mov al, [ebp + wGrassTile]
    mov [probe_forcedTile], al
    mov byte [probe_case], 4
    xor dh, dh
    mov dl, 1
    call ProbeForceGrassCase

    ; (5) the compared cell is any OTHER tile -> GRASSPRIORITY must be 0x00.
    ; wGrassTile+1 rather than 0x00/0xFF so the value is guaranteed to differ
    ; even if some tileset's grass tile were 0 or 0xFF.
    mov al, [ebp + wGrassTile]
    inc al
    mov [probe_forcedTile], al
    mov byte [probe_case], 5
    xor dh, dh
    mov dl, 1
    call ProbeForceGrassCase

    ; (6) MARGIN BAND: dy=+4 puts the block's bottom row at wTileMap row 25,
    ; past the last row, which is the band that must take the "no tile id" exit
    ; and report priority 0 instead of comparing out-of-range WRAM. The cell
    ; write is skipped there by ProbeForceGrassCase's own bounds check.
    mov al, [ebp + wGrassTile]
    mov [probe_forcedTile], al
    mov byte [probe_case], 6
    mov dh, 4
    xor dl, dl
    call ProbeForceGrassCase
    jmp .grassDone

.grassNoSlot:
    ; No visible, populated sprite slot at all: say so with a status-0xEE row
    ; (caseID 0xFF, slot 0) rather than emitting nothing and letting the run
    ; look clean.
    mov byte [probe_case], 0xFF
    mov byte [probe_forcedTile], 0
    mov byte [probe_poseDY], 0
    mov byte [probe_poseDX], 0
    mov byte [probe_haveTR], 0
    mov byte [probe_invis], 1
    mov byte [probe_destTile], 0
    call ProbeEmitGrassVoid
.grassDone:

    call DumpNpcLog
    ret                                 ; DumpNpcLog terminates; belt and braces

; ---------------------------------------------------------------------------
; ProbePoseNpcNorth — slot 1 one block north of the player, WALK movement, and
; both counters/step vectors reset so every case starts from the same state.
; ---------------------------------------------------------------------------
ProbePoseNpcNorth:
    mov esi, NPC_PROBE_SLOT
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_PICTUREID], NPC_PROBE_PIC
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1], WALK
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 1
    mov al, [ebp + wYCoord]
    add al, 4
    dec al                              ; dy = -1
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY], al
    mov al, [ebp + wXCoord]
    add al, 4
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX], al
    call InitializeSpriteScreenPosition
    call ProbeResetCounters
    ret

; ---------------------------------------------------------------------------
; ProbeResetCounters — Y/X displacement back to 8 (InitializeSpriteStatus) and
; step vectors cleared, so a previous case cannot skew the next collision cell.
; ---------------------------------------------------------------------------
ProbeResetCounters:
    mov esi, NPC_PROBE_SLOT
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_YDISPLACEMENT], 8
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_XDISPLACEMENT], 8
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YSTEPVECTOR], 0
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XSTEPVECTOR], 0
    ret

; ---------------------------------------------------------------------------
; ProbeDestOffset — EBX = wTileMap offset of the destination block.
; In: probe_dir. Out: EBX. Clobbers AL, ECX (GetTileSpriteStandsOn's contract).
; ---------------------------------------------------------------------------
ProbeDestOffset:
    mov esi, NPC_PROBE_SLOT
    call GetTileSpriteStandsOn
    mov al, [probe_dir]
    cmp al, 1
    je .east
    cmp al, 2
    je .west
    cmp al, 4
    je .south
    sub ebx, 2 * SCREEN_WIDTH           ; north
    ret
.east:
    add ebx, 2
    ret
.west:
    sub ebx, 2
    ret
.south:
    add ebx, 2 * SCREEN_WIDTH
    ret

; ---------------------------------------------------------------------------
; ProbeTileForDir — destination tile + passability for probe_dir.
; Out: probe_destTile, probe_tilePass (1 = passable).
; ---------------------------------------------------------------------------
ProbeTileForDir:
    call ProbeDestOffset
    mov al, [ebp + ebx]
    mov [probe_destTile], al
    mov cl, al
    push esi                            ; IsTilePassable clobbers ESI
    call IsTilePassable
    pop esi
    mov al, 1
    jc .blocked
    jmp .store
.blocked:
    xor al, al
.store:
    mov [probe_tilePass], al
    ret

; ---------------------------------------------------------------------------
; ProbeSetStepVectors — the three stores SetSpriteDirectionAndStepVectors makes for probe_dir, so the
; pre-pass computes the same adjusted cells the subject will (it reads
; YSTEPVECTOR/XSTEPVECTOR).
; ---------------------------------------------------------------------------
ProbeSetStepVectors:
    call ProbeLoadStepRegs              ; CH = facing, DH/DL = step
    mov esi, NPC_PROBE_SLOT
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_FACINGDIRECTION], ch
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YSTEPVECTOR], dh
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XSTEPVECTOR], dl
    ret

; ---------------------------------------------------------------------------
; ProbeLoadStepRegs — probe_dir -> CH, DH, DL. Same values UpdateNPCSprite's
; .moveRight/.moveLeft/.moveDown/.moveUp pass.
; ---------------------------------------------------------------------------
ProbeLoadStepRegs:
    mov al, [probe_dir]
    xor dh, dh
    xor dl, dl
    cmp al, 1
    je .east
    cmp al, 2
    je .west
    cmp al, 4
    je .south
    mov ch, SPRITE_FACING_UP
    mov dh, 0xFF
    ret
.east:
    mov ch, SPRITE_FACING_RIGHT
    mov dl, 1
    ret
.west:
    mov ch, SPRITE_FACING_LEFT
    mov dl, 0xFF
    ret
.south:
    mov ch, SPRITE_FACING_DOWN
    mov dh, 1
    ret

; ---------------------------------------------------------------------------
; ProbeWalkCase — collision pre-pass, then the real TryWalking call.
; Pre-pass mirrors CanWalkOntoTile's own sequence (save wUpdateSpritesEnabled,
; set $FF, DetectCollisionBetweenSprites, restore); per its header the routine
; clobbers every register, so the whole call is wrapped in pushad/popad.
; In: probe_dir. Out: probe_ok, probe_collBit, pre/post counters, npc MAPY/MAPX.
; ---------------------------------------------------------------------------
ProbeWalkCase:
    mov esi, NPC_PROBE_SLOT
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_YDISPLACEMENT]
    mov [probe_preY], al
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_XDISPLACEMENT]
    mov [probe_preX], al

    call ProbeSetStepVectors
    mov byte [ebp + hCurrentSpriteOffset], NPC_PROBE_SLOT
    mov al, [ebp + wUpdateSpritesEnabled]
    mov [probe_saveWUSE], al
    mov byte [ebp + wUpdateSpritesEnabled], 0xFF
    pushad
    call DetectCollisionBetweenSprites
    popad
    mov al, [probe_saveWUSE]
    mov [ebp + wUpdateSpritesEnabled], al
    mov al, [ebp + NPC_PROBE_SLOT + wSpriteStateData1 + SPRITESTATEDATA1_COLLISIONDATA]
    mov bl, [probe_dir]
    and al, bl
    mov [probe_collBit], al

    ; the real call — same operands UpdateNPCSprite sets up
    call ProbeSetStepVectors
    call ProbeDestOffset
    mov cl, [ebp + ebx]                 ; CL = destination tile
    mov bl, [probe_dir]                 ; BL = direction bit
    call ProbeLoadStepRegs              ; CH = facing, DH/DL = step
    call TryWalking
    mov al, 0
    jc .blocked
    mov al, 1
.blocked:
    mov [probe_ok], al

    mov esi, NPC_PROBE_SLOT
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_YDISPLACEMENT]
    mov [probe_postY], al
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_XDISPLACEMENT]
    mov [probe_postX], al
    ret

; ---------------------------------------------------------------------------
; ProbeTopRightOffset — EDX = wTileMap offset of the 2x2 block's TOP-RIGHT
; cell, CF = 1 if the block is outside wTileMap. Mirrors the arithmetic the
; grass fix uses (and GetTileSpriteStandsOn uses for the lower-left):
; row = 2*(MAPY-wYCoord)+9, col = 2*(MAPX-wXCoord)+16, top-right at
; (row-1, col+1) with stride 40. The fixture needs the ADDRESS, not the value:
; it writes the byte under test itself.
; In: ESI = slot byte offset. Clobbers EAX, ECX, EDX.
; ---------------------------------------------------------------------------
ProbeTopRightOffset:
    movsx eax, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY]
    movsx edx, byte [ebp + wYCoord]
    sub eax, edx
    add eax, eax
    add eax, 9
    cmp eax, 1
    jl .outside
    cmp eax, 24
    jg .outside
    mov edx, eax                        ; EDX = bottom row
    movsx eax, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX]
    movsx ecx, byte [ebp + wXCoord]
    sub eax, ecx
    add eax, eax
    add eax, 16
    cmp eax, 0
    jl .outside
    cmp eax, SCREEN_WIDTH - 2
    jg .outside
    dec edx                             ; top row
    imul edx, edx, SCREEN_WIDTH
    add edx, eax
    inc edx                             ; +1 -> right column of that row
    clc
    ret
.outside:
    xor edx, edx
    stc
    ret

; ---------------------------------------------------------------------------
; ProbeFindVisibleSlot — pick a sprite slot the map actually SHOWS.
; The retired sweep posed SLOT 1 for every candidate; one slot that
; IsObjectHidden (or the visibility/window tests) rejects made all 16 come back
; invisible, so the grass logic was never reached. Scan slots 1..15 in order,
; skip empty ones (PICTUREID 0), and take the first that CheckSpriteAvailability
; reports visible at one block east of the player. Out: probe_slot (0 = none).
; ---------------------------------------------------------------------------
ProbeFindVisibleSlot:
    mov byte [probe_slot], 0
    mov byte [probe_tmp], 1
.scan:
    mov al, [probe_tmp]
    cmp al, 16
    jae .none
    movzx eax, al
    shl eax, 4                          ; slot byte offset
    mov esi, eax
    mov al, [probe_tmp]
    shl al, 4
    mov [ebp + hCurrentSpriteOffset], al
    cmp byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_PICTUREID], 0
    je .next                            ; unpopulated slot: never a witness
    mov al, [ebp + wYCoord]
    add al, 4
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY], al
    mov al, [ebp + wXCoord]
    add al, 4
    inc al
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX], al
    call InitializeSpriteScreenPosition
    mov byte [ebp + wWalkCounter], 0
    call CheckSpriteAvailability
    jc .next
    mov al, [probe_tmp]
    mov [probe_slot], al
    ret
.next:
    inc byte [probe_tmp]
    jmp .scan
.none:
    ret

; ---------------------------------------------------------------------------
; ProbeForceGrassCase — pose the chosen slot at (DH, DL), WRITE probe_forcedTile
; into the top-right cell the routine compares, run CheckSpriteAvailability, and
; append a kind-2 record.
; In: DH = dy, DL = dx (signed block deltas), probe_forcedTile, probe_case.
; Every input is stashed in memory first: CheckSpriteAvailability lists EDX
; among its clobbers and ProbeTopRightOffset clobbers EAX/ECX/EDX.
; ---------------------------------------------------------------------------
ProbeForceGrassCase:
    mov [probe_poseDY], dh
    mov [probe_poseDX], dl
    mov al, [probe_slot]
    shl al, 4
    mov [ebp + hCurrentSpriteOffset], al
    movzx eax, al
    mov esi, eax
    mov al, [ebp + wYCoord]
    add al, 4
    add al, [probe_poseDY]
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY], al
    mov al, [ebp + wXCoord]
    add al, 4
    add al, [probe_poseDX]
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX], al
    call InitializeSpriteScreenPosition
    ; control the exact byte under test
    mov byte [probe_haveTR], 0
    mov byte [probe_destTile], 0
    call ProbeTopRightOffset
    jc .noCell
    mov al, [probe_forcedTile]
    mov [ebp + edx + wTileMap], al
    mov byte [probe_haveTR], 1
.noCell:
    mov byte [probe_invis], 0
    mov byte [ebp + wWalkCounter], 0
    call CheckSpriteAvailability
    jnc .rec
    mov byte [probe_invis], 1
.rec:
    ; read the compared byte BACK after the call, so the record shows what the
    ; routine was actually looking at, not just what the fixture wrote
    movzx esi, byte [ebp + hCurrentSpriteOffset]
    call ProbeTopRightOffset
    jc .noTile
    mov al, [ebp + edx + wTileMap]
    mov [probe_destTile], al
.noTile:
    call ProbeEmitGrass
    ret

; ---------------------------------------------------------------------------
; ProbeEmitGrass — append the kind-2 record from probe_* scratch.
; ---------------------------------------------------------------------------
ProbeEmitGrass:
    mov edi, [npc_log_n]
    cmp edi, NPC_PROBE_LOG_CAP
    jae .full
    mov byte [npc_log + edi + 0], 0xA5
    mov byte [npc_log + edi + 1], 0x5A
    mov byte [npc_log + edi + 2], 2
    mov al, [probe_case]
    mov [npc_log + edi + 3], al         ; caseID
    mov al, [probe_poseDY]
    mov [npc_log + edi + 4], al         ; dy
    mov al, [probe_poseDX]
    mov [npc_log + edi + 5], al         ; dx
    mov al, 0
    mov cl, [probe_destTile]
    cmp cl, [ebp + wGrassTile]
    jne .notGrass
    mov al, 1
.notGrass:
    mov [npc_log + edi + 6], al         ; tileIsGrassTile
    mov al, [ebp + hCurrentSpriteOffset]
    movzx eax, al
    mov al, [ebp + eax + wSpriteStateData2 + SPRITESTATEDATA2_GRASSPRIORITY]
    mov [npc_log + edi + 7], al         ; grassPrio
    mov al, [probe_invis]
    mov [npc_log + edi + 8], al         ; 1 = invisible this call
    mov al, [ebp + wGrassTile]
    mov [npc_log + edi + 10], al
    mov al, [probe_slot]
    mov [npc_log + edi + 11], al        ; which slot the pose used
    mov al, [probe_destTile]
    mov [npc_log + edi + 14], al        ; tile read back from the cell
    ; Status. Cases 4 and 5 are conclusive only if the cell existed; case 6 is
    ; the MARGIN probe, whose expected input is precisely "no cell", so it is
    ; conclusive when there is no cell AND the priority came back 0.
    cmp byte [probe_case], 6
    je .margin
    cmp byte [probe_haveTR], 0
    je .void
    jmp .ok
.margin:
    cmp byte [probe_haveTR], 0
    jne .void
    movzx eax, byte [ebp + hCurrentSpriteOffset]
    cmp byte [ebp + eax + wSpriteStateData2 + SPRITESTATEDATA2_GRASSPRIORITY], 0
    jne .void
.ok:
    mov byte [npc_log + edi + 15], 0x11
    jmp .advance
.void:
    mov byte [npc_log + edi + 15], 0xEE ; precondition not met -> inconclusive
.advance:
    add edi, 16
    mov [npc_log_n], edi
.full:
    ret

; ---------------------------------------------------------------------------
; ProbeEmitGrassVoid — one status-0xEE row saying "no visible slot existed".
; ---------------------------------------------------------------------------
ProbeEmitGrassVoid:
    mov byte [probe_destTile], 0
    call ProbeEmitGrass
    ret

; ---------------------------------------------------------------------------
; ProbeEmitWalk — append the kind-1 record.
; In: AL = caseID, DL = status (0x11 conclusive / 0xEE precondition failed).
; ---------------------------------------------------------------------------
ProbeEmitWalk:
    mov edi, [npc_log_n]
    cmp edi, NPC_PROBE_LOG_CAP
    jae .full
    mov byte [npc_log + edi + 0], 0xA5
    mov byte [npc_log + edi + 1], 0x5A
    mov byte [npc_log + edi + 2], 1
    mov [npc_log + edi + 3], al         ; caseID
    mov al, [probe_dir]
    mov [npc_log + edi + 4], al
    mov al, [probe_preY]
    mov [npc_log + edi + 5], al
    mov al, [probe_preX]
    mov [npc_log + edi + 6], al
    mov al, [probe_tilePass]
    mov [npc_log + edi + 7], al
    mov al, [probe_collBit]
    mov [npc_log + edi + 8], al
    mov al, [probe_ok]
    mov [npc_log + edi + 9], al
    mov al, [probe_postY]
    mov [npc_log + edi + 10], al
    mov al, [probe_postX]
    mov [npc_log + edi + 11], al
    mov esi, NPC_PROBE_SLOT
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY]
    mov [npc_log + edi + 12], al
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX]
    mov [npc_log + edi + 13], al
    mov al, [probe_destTile]
    mov [npc_log + edi + 14], al
    mov [npc_log + edi + 15], dl        ; status
    add edi, 16
    mov [npc_log_n], edi
.full:
    ret

%endif ; DEBUG_NPC_WALK_PROBE
