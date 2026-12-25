; movement.asm — the overworld sprite walk/facing state machine.
;
; Mirror of pret engine/overworld/movement.asm:
;   UpdatePlayerSprite / UpdateNPCSprite / InitializeSpriteStatus /
;   InitializeSpriteScreenPosition / Func_5033 / CheckSpriteAvailability /
;   GetTileSpriteStandsOn / UpdateSpriteImage / UpdateSpriteMovementDelay /
;   UpdateSpriteInWalkingAnimation / NotYetMoving / TryWalking / CanWalkOntoTile /
;   SetSpriteDirectionAndStepVectors / AdvanceSpriteMapPosition / UpdateSpriteScreenPosition / MakeNPCFacePlayer / ChangeFacingDirection /
;   Func_4e32 / AdvanceScriptedNPCIntraAnimFrameCounter (Func_5274) / the DoScriptedNPCMovement chain
;
; WHAT IS NO LONGER HERE (chunk 17 of the relocated-label grind): this file used
; to carry the entry point and the collision engine as well, under labels whose
; pret home is elsewhere. They now sit in their own mirrors:
;   UpdateSprites                                   src/home/update_sprites.asm
;   _UpdateSprites / UpdateNonPlayerSprite /        src/engine/overworld/
;   DetectCollisionBetweenSprites /                   sprite_collisions.asm
;   SetSpriteCollisionValues
;
; The per-frame chain is unchanged: UpdateSprites -> _UpdateSprites walks all 16
; sprite slots; slot 0 -> UpdatePlayerSprite (facing + walk animation), slots
; 1-15 -> UpdateNonPlayerSprite, which dispatches into UpdateNPCSprite here (the
; full NPC walk state machine: delay countdown, 16-frame pixel-step animation,
; direction selection with UP_DOWN/LEFT_RIGHT constraints, tile passability +
; sprite-collision gating). PrepareOAMData (sprite_oam.asm) then turns the image
; indices into shadow-OAM entries each DelayFrame.
;
; Direction constraint is read from wMapSpriteData[(slot-1)*2] (pret wMapSpriteData;
; OW-A.2 P2 relocated it there from the bespoke SPRITESTATEDATA2 offset 0x1).
; Scripted NPC movement (MOVEMENTBYTE1 < WALK) is fully implemented.
;
; Build: nasm -f coff -I include/ -I . -o movement.o src/engine/overworld/movement.asm

bits 32

%include "gb_memmap.inc"
%include "gb_macros.inc"

global MakeNPCFacePlayer
global UpdateSpriteScreenPosition
global InitializeSpriteScreenPosition
; Reached from sprite_collisions.asm:_UpdateSprites / UpdateNonPlayerSprite, which
; are the other half of the per-frame chain (see the header).
global UpdatePlayerSprite
global UpdateNPCSprite
global CanWalkOntoTile
global TryWalking
global GetTileSpriteStandsOn
global AdvanceSpriteMapPosition
; Scripted NPC movement chain (OW-2.1)
global DoScriptedNPCMovement
global InitScriptedNPCMovement
global AnimScriptedNPCMovement
global AdvanceScriptedNPCAnimFrameCounter
global GetSpriteScreenYPointer
global GetSpriteScreenXPointer
global GetSpriteScreenXYPointerCommon
%ifdef DEBUG_NPC_WALK_PROBE
; Test-only export for src/debug/npc_walk_probe.asm, which poses one sprite slot
; and asserts the GRASSPRIORITY byte this routine writes. It is NOT a production
; entry: pret keeps CheckSpriteAvailability internal to the sprite-update chain,
; so the label stays here, its body is untouched, and the export exists only in
; the probe's build. The alternative — driving the public UpdateNPCSprite — would
; run the whole state machine including the RANDOM direction choice, which is
; exactly what the fixture must not depend on (board #33).
global CheckSpriteAvailability
%endif

extern IsTilePassable                   ; home/copy2.asm — CL=tile, CF=1 blocked
extern Random_

extern DetectCollisionBetweenSprites  ; src/engine/overworld/sprite_collisions.asm
extern wMapSpriteData            ; map_sprites.asm — [movbyte2, textid] per slot (pret wMapSpriteData)
extern IsObjectHidden          ; src/engine/overworld/toggleable_objects.asm (pret predef)
extern g_window_count          ; ppu.asm — window descriptor count
extern g_windows               ; ppu.asm — window descriptor array
extern g_bg_whiteout           ; ppu.asm — 1 = whiteout takeover

%ifdef DEBUG_NPC_WALK
extern npc_log
extern npc_log_n
extern dbg_destTile
%endif

section .text

%ifdef DEBUG_NPC_WALK
; ---------------------------------------------------------------------------
; npc_dbg_record — append one 12-byte NPC walk-decision record to npc_log.
; In: AL = passable (0/1); ESI = slot offset; EBX = destination GB tilemap
;     offset; [dbg_destTile] = tile read from wTileMap (saved at CanWalkOntoTile
;     entry). Recomputes the "true" tile from wSurroundingTiles using the CURRENT
;     sub-block coords; a mismatch with dbg_destTile proves wTileMap was copied
;     with stale block coords (the suspected wall-clip cause). Preserves all
;     registers and flags.
; Record: [slot, dir(BL), destTile, trueTile, passable, walkCtr, xBlock, yBlock,
;          SCX, SCY, MAPY, MAPX]
; ---------------------------------------------------------------------------
npc_dbg_record:
    pushfd
    pushad
    movzx eax, al                            ; AL = passable (0/1)
    push eax                                 ; save across div (which clobbers EDX)
    mov edi, [npc_log_n]
    cmp edi, 4096 - 12
    jae .done
    ; recompute "true" tile from wSurroundingTiles using CURRENT sub-block coords
    mov eax, ebx
    sub eax, wTileMap                       ; EAX = wTileMap offset (0..999)
    xor edx, edx
    mov ecx, SCREEN_WIDTH                    ; 40
    div ecx                                  ; EAX=row, EDX=col
    mov ecx, eax                             ; ECX = row
    cmp byte [ebp + wYBlockCoord], 0
    je .y0
    add ecx, 2                               ; yoff: skip 2 rows when in bottom half-block
.y0:
    imul ecx, ecx, SURROUNDING_WIDTH         ; (yoff+row)*48
    add ecx, edx                             ; + col
    cmp byte [ebp + wXBlockCoord], 0
    je .x0
    add ecx, 2                               ; xoff: skip 2 cols when in right half-block
.x0:
    movzx eax, byte [ebp + ecx + wSurroundingTiles]  ; AL = trueTile
    mov bh, al                               ; BH = trueTile (BL still = dir bit)
    ; emit record ------------------------------------------------------------
    mov eax, esi
    shr eax, 4
    mov [npc_log + edi + 0], al              ; slot
    mov [npc_log + edi + 1], bl              ; dir bit
    mov al, [dbg_destTile]
    mov [npc_log + edi + 2], al              ; destTile (what collision read, from wTileMap)
    mov [npc_log + edi + 3], bh              ; trueTile (render source, from wSurroundingTiles)
    mov eax, [esp]                           ; passable (saved)
    mov [npc_log + edi + 4], al
    mov al, [ebp + wWalkCounter]
    mov [npc_log + edi + 5], al
    mov al, [ebp + wXBlockCoord]
    mov [npc_log + edi + 6], al
    mov al, [ebp + wYBlockCoord]
    mov [npc_log + edi + 7], al
    mov al, [ebp + hSCX]
    mov [npc_log + edi + 8], al
    mov al, [ebp + hSCY]
    mov [npc_log + edi + 9], al
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY]
    mov [npc_log + edi + 10], al
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX]
    mov [npc_log + edi + 11], al
    add edi, 12
    mov [npc_log_n], edi
.done:
    pop eax                                  ; balance the push
    popad
    popfd
    ret
%endif

; ---------------------------------------------------------------------------
; UpdateNPCSprite — free-roam NPC walk state machine.
; pret: engine/overworld/movement.asm:UpdateNPCSprite.
;
; Status dispatch (SPRITESTATEDATA1_MOVEMENTSTATUS):
;   0 → InitializeSpriteStatus (first-frame init)
;   1 → CheckSpriteAvailability; if visible and player not walking: direction
;       selection → TryWalking (WALK/STAY) or scripted (<WALK)
;   2 → UpdateSpriteMovementDelay (countdown to next walk)
;   3 → UpdateSpriteInWalkingAnimation (pixel-step animation)
;   4 → UpdateSpriteScreenPosition (finish-step / item-ball emerge / STAY-and-face)
;
; Direction constraint (wCurSpriteMovement2 in pret) is read from
; wMapSpriteData[(slot-1)*2] (OW-A.2 P2 relocation). Reached by jne from
; sprite_collisions.asm:UpdateNonPlayerSprite (pret jp's here from its .unequal
; path — the port realizes it as the not-taken arm of the same compare). ESI is live from
; the dispatcher; caller pushad/popad, so all other registers are free.
; ---------------------------------------------------------------------------
UpdateNPCSprite:
    mov al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS]
    test al, al
    jz .initStatus                       ; status 0 → first-frame init

    call CheckSpriteAvailability
    jc .ret                              ; CF=1 → invisible

    ; Re-read status after availability check
    mov al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS]
    test al, 0x80                        ; BIT_FACE_PLAYER (bit 7): NPC must face player
    jnz .facePlayer

    ; Freeze NPC if text/font is loaded (dialog open)
    mov bl, [ebp + wFontLoaded]
    test bl, 1 << BIT_FONT_LOADED
    jnz .notYetMoving

    cmp al, 2
    je .updateDelay                      ; status 2 → UpdateSpriteMovementDelay
    cmp al, 3
    je .updateWalk                       ; status 3 → UpdateSpriteInWalkingAnimation
    cmp al, 4
    je .status4                          ; status 4 → UpdateSpriteScreenPosition (OW-A.7: was silently dropped)
    ; status 1: ready to move
    cmp byte [ebp + wWalkCounter], 0
    jne .ret                             ; player is walking: don't start new NPC step

    call InitializeSpriteScreenPosition  ; snap screen position to map coords

    ; Check movement type
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1]
    inc al
    jz .randomMovement                   ; STAY (0xFF+1=0) → random (always blocked)
    inc al
    jz .randomMovement                   ; WALK (0xFE+1→0xFF+1=0) → random walk
    ; Scripted movement (MOVEMENTBYTE1 < WALK): the MoveSprite-list stepper
    ; (pret "; scripted movement", movement.asm:150-184). MOVEMENTBYTE1 is the
    ; list index; each ready-tick consumes one byte of wNPCMovementDirections.
    ; Used by cutscenes: Oak's Lab rival exit, SilphCo11F, Bill's House, etc.
    ; AL = MOVEMENTBYTE1 + 2 here (the two `inc al` above), exactly pret's A.
    dec al                               ; pret: dec a
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1], al ; increment movement byte 1 (data index)
    dec al                               ; AL = original index
    dec byte [ebp + wNPCNumScriptedSteps] ; pret: push hl / dec [wNPCNumScriptedSteps] / pop hl
    mov dx, wNPCMovementDirections    ; pret: ld de, wNPCMovementDirections
    call LoadDEPlusA                     ; AL = [wNPCMovementDirections + index]
    cmp al, NPC_CHANGE_FACING
    je ChangeFacingDirection             ; pret: jp z (tail — ChangeFacingDirection rets to our caller)
    cmp al, STAY
    jne .scriptedNext
    ; reached end of wNPCMovementDirections list (pret verbatim)
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1], al ; store $ff, disabling scripted movement
    and byte [ebp + wStatusFlags5], ~(1 << BIT_SCRIPTED_NPC_MOVEMENT) & 0xFF ; res BIT_SCRIPTED_NPC_MOVEMENT,[hl]
    xor al, al
    mov [ebp + wSimulatedJoypadStatesIndex], al
    mov [ebp + wUnusedOverrideSimulatedJoypadStatesIndex], al
    jmp .ret
.scriptedNext:                           ; pret .next
    cmp al, WALK
    jne .asm_4ecb
    ; current NPC movement data is WALK ($fe). pret: "this seems buggy" —
    ; sets the index to 1 and re-reads [wNPCMovementDirections + $fe], an
    ; out-of-bounds read landing on wTradedEnemyMonOTID (0xCD59) garbage.
    ; Replicated verbatim (no shipped movement list contains WALK mid-list).
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1], 1 ; ld [hl],$1
    mov al, WALK
    mov dx, wNPCMovementDirections
    call LoadDEPlusA                     ; a = [wNPCMovementDirections + $fe] (?)
.asm_4ecb:                               ; pret .asm_4ecb
    push eax                             ; pret: push af
    call FastNPCMovement                       ; CF=1 → special code consumed
    pop eax                              ; pret: pop bc / ld a,b (pop leaves CF intact)
    jc .ret                              ; pret: jr nc,.determineDirection / ret
    ; Fall into .determineDirection with pret's register state mirrored:
    ; EBX := pret's HL = wSpriteStateData2 + off + 6 — NOT a tilemap pointer.
    ; The .move* dest-tile read ([ebp+ebx±]) is garbage on this path exactly as
    ; in pret; harmless because CanWalkOntoTile's scripted-movement early-allow
    ; never consults the tile. CL := direction constraint, same source as the
    ; random path (wMapSpriteData[(slot-1)*2] — the port's wCurSpriteMovement2).
    lea ebx, [esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1]
    mov edx, esi
    shr edx, 4                           ; slot number (1-15)
    dec edx
    add edx, edx                         ; (slot-1)*2 → wMapSpriteData index
    movzx ecx, byte [wMapSpriteData + edx]
    jmp .determineDirection

.updateDelay:
    call UpdateSpriteMovementDelay
    jmp .ret

.updateWalk:
    call UpdateSpriteInWalkingAnimation
    jmp .ret

.status4:
    call UpdateSpriteScreenPosition
    jmp .ret

.facePlayer:
    call MakeNPCFacePlayer
    jmp .ret

.notYetMoving:
    call NotYetMoving
    jmp .ret

.clampedOutOfWindow:
    ; On clamp-fail, still apply forced facing ($D0-$D3) so visible NPCs in the clamp
    ; window don't stay stuck facing down. For unconstrained NPCs (ANY / UP_DOWN /
    ; LEFT_RIGHT), write no facing: facing comes from random walk which is suppressed.
    mov edx, esi
    shr edx, 4                           ; slot number (1-15)
    dec edx
    add edx, edx                         ; (slot-1)*2 -> wMapSpriteData index
    movzx ecx, byte [wMapSpriteData + edx]
    mov al, cl
    sub al, NPC_DIR_DOWN
    cmp al, 3
    ja .noForcedFacing                   ; not $D0-$D3 -> leave facing alone
    shl al, 2
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_FACINGDIRECTION], al
.noForcedFacing:
    jmp .notYetMoving

.randomMovement:
    ; DEVIATION{class=projection; pret=engine/overworld/movement.asm:UpdateNPCSprite; behavior=a port-only clamp on WALK/STAY random movement to MAPY in [wYCoord-3, wYCoord+6] and MAPX in [wXCoord-7, wXCoord+10], so a random NPC that is visible in the southern or eastern margin idles instead of walking; evidence=GetTileSpriteStandsOn addresses wTileMap at row (MAPY-wYCoord)*2+9 and col (MAPX-wXCoord)*2+16, and each direction handler reads the destination at that pointer plus or minus 2 by one block, so the destination read stays inside the port 40x25 wTileMap only while the current MAPY-wYCoord is in [-3,6] (base rows 3..21, destination reads 1..23) and MAPX-wXCoord is in [-7,10] (base cols 2..36, destination reads 0..38). The visible zone is wider ([-2,9]/[-6,13]), so a random NPC whose current MAPY-wYCoord is 7..9 (south margin) or MAPX-wXCoord is 11..13 (east margin) is visible but is not read at all and idles instead of walking. The map-data extension that would have covered it was permanently rejected 2026-08-16. Widening further needs a clamped tile index, which would make the NPC test a tile up to 5 rows from its true position; lifetime=permanent while the wTileMap is 40x25 with the player at row 17}
    ; pret has NO MAPY/MAPX clamp here — it relies on CanWalkOntoTile +
    ; CheckSpriteAvailability to reject bad destinations. On clamp-fail, forced
    ; $D0-$D3 facing is still applied via .clampedOutOfWindow (only the tile read /
    ; walk attempt is guarded; robitnet key: regression-overworld-facing-clamp-band).
    ; Movement-safe bounds: destination accesses ±2 tile rows/cols from current EBX.
    ; .moveDown: EBX+2*40 → needs row+2 ≤ 24 → MAPY ≤ wYCoord+6.
    ; .moveUp:   EBX-2*40 → needs row-2 ≥ 0  → MAPY ≥ wYCoord-3.
    ; .moveRight/Left: EBX±2 → col ∈ [2,37]  → MAPX ∈ [wXCoord-7, wXCoord+10].
    movzx edx, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY]
    movzx eax, byte [ebp + wYCoord]
    lea ecx, [eax - 3]
    cmp ecx, edx
    jg .clampedOutOfWindow               ; MAPY < wYCoord-3 → too far north to move
    lea ecx, [eax + 6]
    cmp ecx, edx
    jl .clampedOutOfWindow               ; MAPY > wYCoord+6 → too far south to move
    movzx edx, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX]
    movzx eax, byte [ebp + wXCoord]
    lea ecx, [eax - 7]
    cmp ecx, edx
    jg .clampedOutOfWindow               ; MAPX < wXCoord-7 → too far west to move
    lea ecx, [eax + 10]
    cmp ecx, edx
    jl .clampedOutOfWindow               ; MAPX > wXCoord+10 → too far east to move
    ; GetTileSpriteStandsOn clobbers EBX, ECX, AL.
    ; Random_ clobbers AL, BL. Push EBX around Random call.
    call GetTileSpriteStandsOn          ; EBX = wTileMap offset of lower-left tile under NPC
    push ebx                            ; save tile ptr (BL clobbered by Random_)
    call Movement_Random                ; hRandomAdd updated; AL = random byte
    pop ebx                             ; restore tile ptr
    ; AL = random value; CL = direction constraint from wMapSpriteData[(slot-1)*2]
    ; (OW-A.2 P2 relocation, pret LoadSprite). EDX is free after the pop ebx above.
    mov edx, esi
    shr edx, 4                           ; slot number (1-15)
    dec edx
    add edx, edx                         ; (slot-1)*2 -> wMapSpriteData index
    movzx ecx, byte [wMapSpriteData + edx]

.determineDirection:
    ; Forced single directions: DOWN=0xD0, UP=0xD1, LEFT=0xD2, RIGHT=0xD3
    cmp cl, NPC_DIR_DOWN
    je .moveDown
    cmp cl, NPC_DIR_UP
    je .moveUp
    cmp cl, NPC_DIR_LEFT
    je .moveLeft
    cmp cl, NPC_DIR_RIGHT
    je .moveRight
    ; Random direction from high 2 bits of AL; apply UP_DOWN/LEFT_RIGHT constraints
    cmp al, NPC_MOVEMENT_UP             ; < 0x40 → try down
    jnc .notRandDown
    cmp cl, LEFT_RIGHT
    je .moveLeft                        ; LEFT_RIGHT constraint → go left instead of down
    jmp .moveDown
.notRandDown:
    cmp al, NPC_MOVEMENT_LEFT           ; 0x40-0x7F → try up
    jnc .notRandUp
    cmp cl, LEFT_RIGHT
    je .moveRight                       ; LEFT_RIGHT → right instead of up
    jmp .moveUp
.notRandUp:
    cmp al, NPC_MOVEMENT_RIGHT          ; 0x80-0xBF → try left
    jnc .notRandLeft
    cmp cl, UP_DOWN
    je .moveUp                          ; UP_DOWN → up instead of left
    jmp .moveLeft
.notRandLeft:                           ; 0xC0-0xFF → try right
    cmp cl, UP_DOWN
    je .moveDown                        ; UP_DOWN → down instead of right
    ; fall through to .moveRight

.moveRight:
    add ebx, 2
    mov cl, byte [ebp + ebx]            ; tile ID at destination
    mov bl, 1                           ; direction bit
    mov ch, SPRITE_FACING_RIGHT         ; = 0x0C
    xor dh, dh                          ; Y step = 0
    mov dl, 1                           ; X step = +1
    call TryWalking
    jmp .ret

.moveLeft:
    sub ebx, 2
    mov cl, byte [ebp + ebx]
    mov bl, 2
    mov ch, SPRITE_FACING_LEFT          ; = 0x08
    xor dh, dh
    mov dl, 0xFF                        ; X step = -1
    call TryWalking
    jmp .ret

.moveDown:
    add ebx, 2*SCREEN_WIDTH
    mov cl, byte [ebp + ebx]
    mov bl, 4
    mov ch, SPRITE_FACING_DOWN          ; = 0x00
    mov dh, 1                           ; Y step = +1
    xor dl, dl
    call TryWalking
    jmp .ret

.moveUp:
    sub ebx, 2*SCREEN_WIDTH
    mov cl, byte [ebp + ebx]
    mov bl, 8
    mov ch, SPRITE_FACING_UP            ; = 0x04
    mov dh, 0xFF                        ; Y step = -1
    xor dl, dl
    call TryWalking
    ; fall through to .ret

.ret:
    ret
.initStatus:
    call InitializeSpriteStatus
    ret

; ---------------------------------------------------------------------------
; Random — update hRandomAdd/hRandomSub, return result in AL.
; Pret ref: home/random.asm (calls Random_ from engine/math/random.asm).
; AL = hRandomAdd after update. Clobbers AL, BL.
; ---------------------------------------------------------------------------
Movement_Random:
    call Random_
    mov al, [ebp + hRandomAdd]
    ret

; ---------------------------------------------------------------------------
; SetSpriteDirectionAndStepVectors — set FACINGDIRECTION, YSTEPVECTOR, XSTEPVECTOR for NPC slot ESI.
; Semantic (pret label is auto-generated; keep it until pret names it):
; "SetSpriteFacingAndStepVectors" — writes the chosen facing + per-frame step
; deltas into the sprite's state; every walk/glide/face path funnels through it.
; Pret ref: engine/overworld/movement.asm:SetSpriteDirectionAndStepVectors.
; In: CH = facing direction, DH = Y step (-1/0/+1 as 0xFF/0x00/0x01), DL = X step.
; ---------------------------------------------------------------------------
SetSpriteDirectionAndStepVectors:
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_FACINGDIRECTION], ch
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YSTEPVECTOR], dh
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XSTEPVECTOR], dl
    ret

; ---------------------------------------------------------------------------
; AdvanceSpriteMapPosition — advance MAPY and MAPX by the step vectors at walk start.
; Semantic (auto-generated pret label): "AdvanceSpriteMapCoords" — commits the
; sprite's map-square position to the walk destination up front (the pixel
; glide catches up over the following frames).
; Pret ref: engine/overworld/movement.asm:AdvanceSpriteMapPosition.
; In: DH = Y step, DL = X step, ESI = slot byte offset.
; ---------------------------------------------------------------------------
AdvanceSpriteMapPosition:
    mov al, dh
    add [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY], al
    mov al, dl
    add [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX], al
    ret

; ---------------------------------------------------------------------------
; ChangeFacingDirection — zero the movement delta and fall through to TryWalking
; (a stationary "walk" that only rewrites the facing).
; Pret ref: engine/overworld/movement.asm:ChangeFacingDirection.
; QUIRK (pret-faithful): the facing written comes from the STALE C register in
; pret — undefined at this dispatch site; the port's stale CH is the same class
; of undefined value. Unreachable from shipped data: the only NPC_CHANGE_FACING
; byte in any movement list (OaksLab .RivalExitMovement[0]) is overwritten with
; NPC_MOVEMENT_LEFT/RIGHT by OaksLabRivalStartsExitScript before the list runs.
; ---------------------------------------------------------------------------
ChangeFacingDirection:
    xor dh, dh                          ; pret: ld de, $0
    xor dl, dl
    ; fall through to TryWalking

; ---------------------------------------------------------------------------
; TryWalking — attempt to walk the NPC one metatile in a chosen direction.
; Pret ref: engine/overworld/movement.asm:TryWalking.
;
; In:  CL = tile ID at destination (from wTileMap), BL = direction bit (1/2/4/8),
;      CH = facing direction, DH = Y step, DL = X step, ESI = slot byte offset.
; Out: CF=0 → walk started (WALKANIMCOUNTER=16, MOVEMENTSTATUS=3);
;      CF=1 → blocked (CanWalkOntoTile already set MOVEMENTSTATUS=2, random delay).
; Clobbers: EAX, ECX, EDX (stack-saved around CanWalkOntoTile).
; ---------------------------------------------------------------------------
TryWalking:
    call SetSpriteDirectionAndStepVectors                      ; write facing+step vectors to sprite state
    ; CanWalkOntoTile uses DH/DL (reads but does not modify them).
    ; ESI (slot offset) is preserved by CanWalkOntoTile.
    call CanWalkOntoTile                ; CF=1 → blocked
    jc .ret
    call AdvanceSpriteMapPosition                      ; update MAPY/MAPX to destination (walk start)
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_WALKANIMCOUNTER], 16
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 3
    call UpdateSpriteImage
    clc
.ret:
    ret

; ---------------------------------------------------------------------------
; CanWalkOntoTile — passability + sprite-collision check for NPC movement.
; Pret ref: engine/overworld/movement.asm:CanWalkOntoTile.
;
; In:  CL = tile ID at destination, BL = direction bit (1/2/4/8),
;      DH = Y step, DL = X step, ESI = slot byte offset.
; Out: CF=0 → passable; CF=1 → blocked (MOVEMENTSTATUS=2 + random delay set).
; Clobbers: EAX, ECX.  EBX (BL direction bit) and EDX preserved.
; ---------------------------------------------------------------------------
CanWalkOntoTile:
%ifdef DEBUG_NPC_WALK
    mov [dbg_destTile], cl              ; save destination tile before IsTilePassable clobbers CL
%endif
    ; If scripted movement (MOVEMENTBYTE1 < WALK=0xFE), always allow
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1]
    cmp al, WALK
    jnc .checkTile
    clc
    ret

.checkTile:
    push esi                            ; IsTilePassable clobbers ESI
    call IsTilePassable                 ; CL = tile ID; CF=1 if blocked
    pop esi
    jc .impassable

    ; STAY sentinel (MOVEMENTBYTE1 == 0xFF): never actually walk
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1]
    inc al                              ; 0xFF+1=0 (ZF)
    jz .impassable

    ; DEVIATION{class=projection; pret=engine/overworld/movement.asm:CanWalkOntoTile; behavior=the off-screen bound tests the destination block delta against the port 320x200-visible zone, MAPY-wYCoord in [-2,9] and MAPX-wXCoord in [-6,13], instead of pret GB pixel-edge literals $80/$90; evidence=pret tests delta16+4 < 128 (Y) and delta16 < 144 (X), i.e. keep the 16px sprite on the 160x144 GB screen, and those literals treat every negative delta as a byte >= $80 and block it, which froze NPCs north and west of the player inside the port larger viewport. The port visible zone is defined in CheckSpriteAvailability (dos_base = delta16+32 Y and delta16+96 X over the 320x200 canvas), which is exactly those deltas; lifetime=permanent while the viewport is the 320x200 projection}
    ; Destination block delta: (MAPY + dh) - wYCoord and (MAPX + dl) - wXCoord.
    ; Sprite MAPY/MAPX are map_block+4 (gen_map_headers emits object_event y+4/x+4)
    ; and wYCoord/wXCoord are the player's raw block, so this delta is the same
    ; [-2,9]/[-6,13] quantity CheckSpriteAvailability uses. EAX/ECX are scratch
    ; (EDX holds the live DH/DL step and must survive).
    movzx eax, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY]
    movzx ecx, byte [ebp + wYCoord]
    sub eax, ecx
    movsx ecx, dh                       ; signed Y step (-1/0/+1)
    add eax, ecx
    cmp eax, -2
    jl .impassable                      ; destination above the visible zone
    cmp eax, 9
    jg .impassable                      ; destination below the visible zone
    movzx eax, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX]
    movzx ecx, byte [ebp + wXCoord]
    sub eax, ecx
    movsx ecx, dl                       ; signed X step (-1/0/+1)
    add eax, ecx
    cmp eax, -6
    jl .impassable                      ; destination left of the visible zone
    cmp eax, 13
    jg .impassable                      ; destination right of the visible zone

    ; The Y/X displacement bookkeeping — pret's boundary between a refused step
    ; and a taken one — is DOWN BELOW, after the sprite-collision test. See the
    ; comment there for why it may not run before it.

.detectCollision:
    ; Run collision detection to populate COLLISIONDATA for direction check.
    ; Must save/restore wUpdateSpritesEnabled (pret pattern).
    movzx eax, byte [ebp + wUpdateSpritesEnabled]
    push eax
    mov byte [ebp + wUpdateSpritesEnabled], 0xFF
    call DetectCollisionBetweenSprites  ; preserves EBX, ECX, EDX, ESI, EDI
    pop eax
    mov [ebp + wUpdateSpritesEnabled], al
    ; BL = direction bit (preserved through DetectCollisionBetweenSprites)
    mov al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_COLLISIONDATA]
    test al, bl
    jnz .impassable

    ; --- Y/X displacement bookkeeping: PRET COMMITS THIS ONLY AT .passable ---
    ; pret order (engine/overworld/movement.asm CanWalkOntoTile): tile test ->
    ; STAY sentinel -> screen-edge tests -> DetectCollisionBetweenSprites ->
    ; Y/X displacement bounds -> `ld [hld],a / ld [hl],d` on the SUCCESS path.
    ; The port used to run these bound checks — and STORE their results — BEFORE
    ; DetectCollisionBetweenSprites, so a step that sprite collision then refused
    ; had already moved the stored YDISPLACEMENT/XDISPLACEMENT. A wandering NPC
    ; boxed in by the player therefore drifted its own roam window westward /
    ; northward on every blocked attempt, shrinking (or growing, south/east,
    ; where Yellow removed the bound) the reach it was supposed to keep. Nothing
    ; between the two positions depends on the order except that side effect:
    ; every failure here and at the collision test lands on .impassable.
    ; YDISPLACEMENT starts at 8 (InitializeSpriteStatus).
    ; Moving north (DH=0xFF): needs YDISPLACEMENT > 0.
    ; Moving south (DH=0x01): always allowed (Yellow bug-fix: no upper bound).
    movzx eax, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_YDISPLACEMENT]
    test dh, dh
    jz .checkXDisp                      ; DH=0: not moving vertically
    js .moveNorth                       ; DH=0xFF (bit 7 set): moving north
    ; moving south: increment displacement, no upper bound (Yellow fix)
    add al, 1
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_YDISPLACEMENT], al
    jmp .checkXDisp
.moveNorth:
    sub al, 1                           ; YDISPLACEMENT - 1; CF=1 if was 0 → blocked
    jc .impassable
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_YDISPLACEMENT], al

.checkXDisp:
    movzx eax, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_XDISPLACEMENT]
    test dl, dl
    jz .passable
    js .moveWest
    ; moving east: always allowed
    add al, 1
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_XDISPLACEMENT], al
    jmp .passable
.moveWest:
    sub al, 1
    jc .impassable
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_XDISPLACEMENT], al

.passable:
%ifdef DEBUG_NPC_WALK
    mov al, 1                           ; passable → log a commit record
    call npc_dbg_record
%endif
    clc
    ret

.impassable:
%ifdef DEBUG_NPC_WALK
    xor al, al                          ; blocked → log a block record (BL/EBX still valid)
    call npc_dbg_record
%endif
    ; Set status=2 (delayed), zero step vectors, assign random delay.
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 2
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YSTEPVECTOR], 0
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XSTEPVECTOR], 0
    call Movement_Random                ; AL = hRandomAdd (clobbers AL, BL)
    and al, 0x7F                        ; random 0–127 frames
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTDELAY], al
    stc
    ret

; ---------------------------------------------------------------------------
; UpdateSpriteMovementDelay — decrement inter-walk delay, transition to status 1.
; Pret ref: engine/overworld/movement.asm:UpdateSpriteMovementDelay.
; In: ESI = slot byte offset. Clobbers AL.
; Falls through to NotYetMoving when ready.
; ---------------------------------------------------------------------------
UpdateSpriteMovementDelay:
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1]
    cmp al, WALK
    jnc .tickCounter                    ; WALK or STAY: decrement counter
    ; Scripted: clear delay immediately → ready to move
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTDELAY], 0
    jmp .moving

.tickCounter:
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTDELAY]
    dec al
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTDELAY], al
    jnz NotYetMoving                    ; still waiting: freeze animation

.moving:
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 1
    ; fall through to NotYetMoving

; ---------------------------------------------------------------------------
; NotYetMoving — reset NPC animation counter and refresh image index.
; Pret ref: engine/overworld/movement.asm:NotYetMoving.
; Called whenever the NPC's visual state needs refreshing but position doesn't change.
; In: ESI = slot byte offset. Clobbers AL.
; ---------------------------------------------------------------------------
NotYetMoving:
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_ANIMFRAMECOUNTER], 0
    call UpdateSpriteImage
    ret

; ---------------------------------------------------------------------------
; MakeNPCFacePlayer — turn NPC at slot ESI to face the player.
; Pret ref: engine/overworld/movement.asm:MakeNPCFacePlayer.
;
; Reads W_SPRITE_PLAYER_FACING_DIR and XORs with 0x04 to invert:
;   DOWN(0x00)↔UP(0x04), LEFT(0x08)↔RIGHT(0x0C).
; Clears BIT_FACE_PLAYER (bit 7) from MOVEMENTSTATUS.
; In: ESI = slot byte offset. All registers preserved.
; ---------------------------------------------------------------------------
MakeNPCFacePlayer:
    push eax
    ; OW-A.7: skip facing the player if BIT_NO_NPC_FACE_PLAYER is set (pret
    ; movement.asm:365-367). Only set while rubbing the S.S. Anne captain's back;
    ; was silently dropped. Like pret's `jr nz, NotYetMoving`, the guarded path also
    ; skips the res BIT_FACE_PLAYER below (bit stays set), just refreshing the image.
    test byte [ebp + wStatusFlags3], (1 << BIT_NO_NPC_FACE_PLAYER)
    jnz .noFace
    ; DIVERGENCE: pret reads wPlayerDirection (movement-dir bits) and maps via a
    ; PLAYER_DIR_BIT_* test-chain to the inverted SPRITE_FACING_*. The port instead
    ; reads W_SPRITE_PLAYER_FACING_DIR (already a SPRITE_FACING_* value) and XORs $04
    ; (DOWN<->UP, LEFT<->RIGHT) — a different WRAM cell. Equivalent whenever the
    ; player's facing == movement direction, which always holds for a standing player
    ; being spoken to (the only caller path), so the result matches pret here.
    movzx eax, byte [ebp + W_SPRITE_PLAYER_FACING_DIR]
    xor al, 0x04                ; invert facing direction
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_FACINGDIRECTION], al
    and byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], ~(1 << BIT_FACE_PLAYER)
.noFace:
    call NotYetMoving           ; pret: jr NotYetMoving (both paths converge) — refresh image
    pop eax
    ret

; ---------------------------------------------------------------------------
; UpdateSpriteInWalkingAnimation — advance one frame of NPC pixel-step walk.
; Pret ref: engine/overworld/movement.asm:UpdateSpriteInWalkingAnimation.
;
; Per-frame: advance anim counters (Func_5274); YPIXELS+=YSTEP; XPIXELS+=XSTEP;
; decrement WALKANIMCOUNTER. When counter reaches 0:
;   WALK/STAY → random delay (0–127) + status=2; clear step vectors.
;   scripted  → status=1 (ready for next scripted step).
;
; In: ESI = slot byte offset (hCurrentSpriteOffset set by outer loop).
; Clobbers AL, DL (from Func_5274).
; ---------------------------------------------------------------------------
UpdateSpriteInWalkingAnimation:
    call AdvanceScriptedNPCIntraAnimFrameCounter ; advance intra-anim and anim-frame counters

    ; YPIXELS += YSTEPVECTOR
    mov al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YSTEPVECTOR]
    add [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YPIXELS], al

    ; XPIXELS += XSTEPVECTOR
    mov al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XSTEPVECTOR]
    add [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XPIXELS], al

    ; Decrement walk animation counter; if still > 0, animation continues
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_WALKANIMCOUNTER]
    dec al
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_WALKANIMCOUNTER], al
    jnz .animRunning

    ; Walk finished: check if random (WALK/STAY) or scripted
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1]
    cmp al, WALK
    jnc .initNextCounter                ; WALK or STAY → random inter-walk delay

    ; Scripted: immediately ready for next scripted step
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 1
    ret

.initNextCounter:
    call Movement_Random                ; AL = hRandomAdd
    and al, 0x7F                        ; random 0–127 frames
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTDELAY], al
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 2
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YSTEPVECTOR], 0
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XSTEPVECTOR], 0
    ret

.animRunning:
    ret

; ---------------------------------------------------------------------------
; InitializeSpriteStatus — first-frame NPC init.
; Pret ref: engine/overworld/movement.asm:InitializeSpriteStatus.
; Sets MOVEMENTSTATUS=1 (ready), IMAGEINDEX=$ff (invisible), YDISPLACEMENT/
; XDISPLACEMENT=8, then computes initial screen position.
; In: ESI = slot byte offset. Clobbers AL.
; ---------------------------------------------------------------------------
InitializeSpriteStatus:
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 1
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_IMAGEINDEX], 0xFF
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_YDISPLACEMENT], 8
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_XDISPLACEMENT], 8
    call InitializeSpriteScreenPosition
    ret

; ---------------------------------------------------------------------------
; InitializeSpriteScreenPosition — compute screen Y/X from map coords.
; Pret ref: engine/overworld/movement.asm:InitializeSpriteScreenPosition.
;
; YPixels = Func_5033(MAPY - wYCoord) - 4
; XPixels = Func_5033(MAPX - wXCoord)
;
; Func_5033 reads CF from the preceding sub instruction — they must be adjacent.
; In: ESI = slot byte offset. Clobbers AL.
; ---------------------------------------------------------------------------
InitializeSpriteScreenPosition:
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY]
    sub al, [ebp + wYCoord]           ; CF = 1 if MAPY < wYCoord (NPC above player)
    call Func_5033                       ; AL = signed (MAPY-wYCoord)*16
    sub al, 4
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YPIXELS], al
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX]
    sub al, [ebp + wXCoord]           ; CF = 1 if MAPX < wXCoord
    call Func_5033                       ; AL = signed (MAPX-wXCoord)*16
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XPIXELS], al
    ret

; ---------------------------------------------------------------------------
; Func_5033 — signed 8-bit multiply by 16 (nibble swap with sign extension).
; Pret ref: engine/overworld/movement.asm:Func_5033.
; Equivalent to SM83 `swap a` with sign handling: a * 16 mod 256.
; In: AL = value, CF = sign (1 if value is negative = wrapped subtraction).
; Out: AL = AL * 16 mod 256 (signed). Clobbers AL.
; ---------------------------------------------------------------------------
Func_5033:
    jnc .positive
    not al                               ; ones complement
    inc al                               ; two's complement negate: AL = -AL
    ror al, 4                            ; nibble swap = *16 mod 256
    not al
    inc al                               ; negate result: AL = -((-orig)*16) = orig*16
    ret
.positive:
    ror al, 4                            ; nibble swap = *16 mod 256 for AL < 16
    ret

; ---------------------------------------------------------------------------
; CheckSpriteAvailability — visibility test for one NPC slot.
; Pret ref: engine/overworld/movement.asm:CheckSpriteAvailability.
;
; Hidden-object gate: IsObjectHidden / hIsToggleableObjectOff (pret's predef contract,
; ported 2026-08-21 — this line previously read "always visible — no predef yet").
; Scripted movement (MOVEMENTBYTE1 < WALK) skips X/Y range tests.
; Calls UpdateSpriteImage and sets GRASSPRIORITY when wWalkCounter == 0.
;
; In: ESI = slot byte offset, hTilePlayerStandingOn = VRAM tile group byte.
; Out: CF = 1 → invisible (IMAGEINDEX set to $ff); CF = 0 → visible.
; Clobbers AL, CL, EDX, EBX, ECX.
; ---------------------------------------------------------------------------
CheckSpriteAvailability:
    ; pret: predef IsObjectHidden / ldh a,[hIsToggleableObjectOff] / and a /
    ; jp nz, .spriteInvisible — the PER-FRAME hidden-object gate, and it must be
    ; per-frame: ShowObject/HideObject flip the flag at runtime and pret's model
    ; is that the SLOT persists while only visibility tracks the flag. The
    ; IsObjectHidden (toggleable_objects.asm) is pret's predef itself; it delegates
    ; the flat-model lookup to IsToggleableHidden (map_sprites.asm), which
    ; InitMapSprites also uses at map-load time.
    ; This line was a documented "always visible" stub while hiding was done
    ; DESTRUCTIVELY at map load (ApplyToggleableHiddenGate zeroed the slot's
    ; PICTUREID) — which made a runtime ShowObject a no-op on a slot that no
    ; longer existed: measured 2026-08-06 as the Pallet Oak cutscene wedge
    ; (Oak's slot had coords+facing but PICTUREID=0, UpdateSprites skipped it,
    ; BIT_SCRIPTED_NPC_MOVEMENT never cleared —
    ; regression-oak-cutscene-never-advances).
    ; pret's own shape, restored 2026-08-21: the predef publishes its answer in
    ; hIsToggleableObjectOff and the caller tests that byte. This used to call the
    ; port-only IsToggleableHidden directly, which left pret's IsObjectHidden label
    ; with no body anywhere in the tree (a name fork). IsObjectHidden now exists at
    ; its mirror path, reads hCurrentSpriteOffset and delegates to that helper.
    ; hCurrentSpriteOffset is the slot byte offset this loop is working on — the
    ; same value ESI carries — so publish it before the call, exactly as pret's
    ; _UpdateSprites loop does.
    mov eax, esi
    mov [ebp + hCurrentSpriteOffset], al
    call IsObjectHidden                 ; predef IsObjectHidden
    mov al, [ebp + hIsToggleableObjectOff]
    test al, al                         ; and a
    jnz .spriteInvisible                ; jp nz, .spriteInvisible
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1]
    cmp al, WALK
    jb .skipXYVisibility                 ; scripted movement: always show, skip range test
    ; --- OUTER: screen-visibility bounds ---
    ; NPC dos_base_y = (MAPY-wYCoord)*16 + 32 (PrepareOAMData formula).
    ; Sprite tile Y offsets: 0 (upper body) and 8 (lower body) — see SpriteFacingAndAnimationTable.
    ; South: lower body top at (Δ)*16+40 ≥ RENDER_H=200 → Δ > 9 → invisible when MAPY > wYCoord+9.
    ; North: upper body bottom at (Δ)*16+32+7 < 0 → Δ < -2 → invisible when MAPY < wYCoord-2.
    ; Similarly for X with dos_base_x = (MAPX-wXCoord)*16 + 96, tile X offsets 0 and 8.
    ; East: MAPX > wXCoord+13 → invisible; West: MAPX < wXCoord-6 → invisible.
    movzx edx, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY]
    movzx eax, byte [ebp + wYCoord]
    lea ecx, [eax - 2]
    cmp ecx, edx
    jg  .spriteInvisible                 ; MAPY < wYCoord-2 → above screen
    lea ecx, [eax + 9]
    cmp ecx, edx
    jl  .spriteInvisible                 ; MAPY > wYCoord+9 → below screen
    movzx edx, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX]
    movzx eax, byte [ebp + wXCoord]
    lea ecx, [eax - 6]
    cmp ecx, edx
    jg  .spriteInvisible                 ; MAPX < wXCoord-6 → left of screen
    lea ecx, [eax + 13]
    cmp ecx, edx
    jl  .spriteInvisible                 ; MAPX > wXCoord+13 → right of screen
    ; --- INNER: GetTileSpriteStandsOn access-safe bounds ---
    ; row = (MAPY-wYCoord)*2+9; row ∈ [1,23] requires MAPY ∈ [wYCoord-4, wYCoord+7].
    ; col = (MAPX-wXCoord)*2+16; col ∈ [0,38] requires MAPX ∈ [wXCoord-8, wXCoord+11].
    ; North/west inner bounds are already stricter than the outer check above, so
    ; only south and east need to be tested here.  If outside inner but inside outer
    ; (MAPY ∈ {+8,+9} or MAPX ∈ {+12,+13}), show the sprite without the tile check.
    movzx edx, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY]
    movzx eax, byte [ebp + wYCoord]
    lea ecx, [eax + 7]
    cmp ecx, edx
    jl  .spriteVisibleEdge               ; MAPY ∈ {+8,+9} → on-screen but S of safe zone
    movzx edx, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX]
    movzx eax, byte [ebp + wXCoord]
    lea ecx, [eax + 11]
    cmp ecx, edx
    jl  .spriteVisibleEdge               ; MAPX ∈ {+12,+13} → on-screen but E of safe zone
.skipXYVisibility:
    ; Moved to new window locations where those boxes are actually drawn
    ; (dialog 87,152, list 199,16 etc. as g_windows), on the larger 40×25
    ; viewport. PRET’s wTileMap >=$60 at old hlcoord 8,9 (20) is pruned —
    ; GetTileSpriteStandsOn_WindowCheck tests 16×16 dos_base vs g_windows.
    call GetTileSpriteStandsOn_WindowCheck ; CF=1 → overlap → hide
    jc .spriteInvisible
    jmp .spriteVisible

.spriteInvisible:
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_IMAGEINDEX], 0xFF
    stc
    ret
.spriteVisibleEdge:
    ; On-screen but outside GetTileSpriteStandsOn safe zone: no tile ID available.
    ; Update the image index and clear grass priority (edge sprites are never in grass).
    cmp byte [ebp + wWalkCounter], 0
    jne .done
    call UpdateSpriteImage
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_GRASSPRIORITY], 0
    jmp .done
.spriteVisible:
    ; --- grass comparand: the 2x2 block's TOP-RIGHT tile ---
    ; pret: GetTileSpriteStandsOn returns the LOWER-LEFT tile of the 2x2 block,
    ; then `[hli]` BL / `[hld]` BR / `add hl,-SCREEN_WIDTH` / `[hli]` TL / `[hl]`
    ; TR, and .spriteVisible's `ld c,a` makes C the TOP-RIGHT tile — the byte
    ; `ld a,[wGrassTile] / cp c` tests. This line used to be `mov cl, al`, but AL
    ; is never a tile id on this path: GetTileSpriteStandsOn_WindowCheck returns
    ; CF only, leaving EAX = the 16x16 box's top pixel row (or, on its
    ; g_window_count == 0 early exit, whatever the inner-bounds check above last
    ; left there — wXCoord). So GRASSPRIORITY was set only when a canvas pixel
    ; coordinate happened to equal the tileset's grass tile id.
    ; Same MAPY/MAPX arithmetic GetTileSpriteStandsOn uses (row/col of the
    ; block's bottom row / left column), plus the range guard a SCRIPTED sprite
    ; needs: `movement byte 1 < WALK` skips BOTH visibility bound tests above,
    ; so its delta can point outside wTileMap and out-of-range WRAM must never
    ; be compared against wGrassTile. Out of range reuses the margin-band exit,
    ; which is the existing "no tile id available" contract (priority 0).
    movsx eax, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY]
    movsx edx, byte [ebp + wYCoord]
    sub eax, edx
    add eax, eax
    add eax, 9                           ; EAX = BOTTOM row of the 2x2 block
    cmp eax, 1
    jl .spriteVisibleEdge                ; top row would be above wTileMap
    cmp eax, 24
    jg .spriteVisibleEdge                ; block below the last wTileMap row
    mov edx, eax                         ; EDX = bottom row
    movsx eax, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX]
    movsx ecx, byte [ebp + wXCoord]
    sub eax, ecx
    add eax, eax
    add eax, 16                          ; EAX = LEFT column of the 2x2 block
    cmp eax, 0
    jl .spriteVisibleEdge                ; left of the tilemap
    cmp eax, SCREEN_WIDTH - 2
    jg .spriteVisibleEdge                ; right column would leave the row
    dec edx                              ; EDX = TOP row of the block
    imul edx, edx, SCREEN_WIDTH
    add edx, eax
    mov cl, [ebp + edx + wTileMap + 1]   ; CL = TOP-RIGHT tile of the block
    cmp byte [ebp + wWalkCounter], 0
    jne .done                            ; player mid-walk: don't update image/grass yet
    call UpdateSpriteImage               ; set IMAGEINDEX = animFrame + facing + tileGroup
    mov al, [ebp + wGrassTile]
    cmp al, cl
    mov al, 0
    jne .notInGrass
    mov al, OAM_PRIO                     ; $80 = draw NPC under grass overlay
.notInGrass:
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_GRASSPRIORITY], al
.done:
    clc
    ret

; ---------------------------------------------------------------------------
; GetTileSpriteStandsOn — wTileMap pointer for the tile under the sprite.
; Pret ref: engine/overworld/movement.asm:GetTileSpriteStandsOn.
;
; Computes the lower-left wTileMap entry of the 2×2 block the NPC occupies.
; Uses MAPY/MAPX (block coordinates) instead of YPIXELS/XPIXELS so the result
; is always correct regardless of when InitializeSpriteScreenPosition last ran.
;
; Formula (derived from MAPY/MAPX with +4 offset vs wYCoord/wXCoord):
;   row = (MAPY - wYCoord)*2 + 9    (player foot row=17; MAPY has +4 bias)
;   col = (MAPX - wXCoord)*2 + 16   (player foot col=24; MAPX has +4 bias)
;   EBX = wTileMap + row*SCREEN_WIDTH + col
;
; In: ESI = slot byte offset. Out: EBX = wTileMap offset. Clobbers AL, ECX, EBX.
; ---------------------------------------------------------------------------
GetTileSpriteStandsOn:
    movsx ecx, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY]
    movsx eax, byte [ebp + wYCoord]
    sub ecx, eax                         ; ECX = MAPY - wYCoord (= delta_blocks + 4)
    add ecx, ecx                         ; ECX = (MAPY - wYCoord) * 2
    add ecx, 9                           ; ECX = wTileMap row

    movsx ebx, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX]
    movsx eax, byte [ebp + wXCoord]
    sub ebx, eax                         ; EBX = MAPX - wXCoord (= delta_blocks + 4)
    add ebx, ebx                         ; EBX = (MAPX - wXCoord) * 2
    add ebx, 16                          ; EBX = wTileMap col

    imul ecx, ecx, SCREEN_WIDTH          ; row * 40
    add ebx, ecx
    add ebx, wTileMap
    ret
; ---------------------------------------------------------------------------
; GetTileSpriteStandsOn — window overlap extension (single label)
; PRET’s hide was wTileMap >=$60 at old hlcoord 8,9 (20×18). Port moves those
; boxes to new window constants (dialog 87,152, list 199,16 etc.) as g_windows
; descriptors; this extension tests the same sprite (16×16 at dos_base) against
; the new g_windows rects on the larger 40×25 viewport. Walking caller ignores
; CF and uses EBX; hide caller (CheckSpriteAvailability) tests CF.
; ---------------------------------------------------------------------------
GetTileSpriteStandsOn_WindowCheck:
    push ebx
    push ecx
    push edx
    push esi
    push edi
    push ebp
    ; flat-canvas (town map/battle) or whiteout (start/save) → hide all overworld NPCs
    ; (matte white area around centered windows, not window overlap)
    cmp dword [g_bg_whiteout], 0
    jne .win_hide
    cmp word [ebp + W_CURRENT_TILE_BLOCK_MAP_VIEW_PTR], 0
    je .win_hide
    cmp dword [g_window_count], 0
    je .win_visible
    ; sprite 16×16 canvas box: dos_base = (MAP- wCoord)*16 + 32/96
    movsx eax, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPY]
    movsx ecx, byte [ebp + wYCoord]
    sub eax, ecx
    imul eax, eax, 16
    add eax, 32                          ; EAX = top
    movsx ecx, byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MAPX]
    movsx edx, byte [ebp + wXCoord]
    sub ecx, edx
    imul ecx, ecx, 16
    add ecx, 96                          ; ECX = left
    mov edx, ecx
    add edx, 16                          ; EDX = right
    mov ebx, eax
    add ebx, 16                          ; EBX = bottom
    ; EAX=top, EBX=bottom, ECX=left, EDX=right
    xor esi, esi                         ; i = 0
.win_loop:
    cmp esi, [g_window_count]
    jae .win_visible
    imul edi, esi, 32                    ; WIN_DESC_SIZE
    add edi, g_windows
    mov ebp, [edi + 0]                   ; WIN_WX
    ; window: left=WX, right=WX+CLIP_W, top=WY, bottom=MAX_Y
    ; overlap if sprite right > win left && left < win right && bottom > win top && top < win bottom
    cmp edx, ebp                         ; right > win left?
    jbe .win_next
    mov ebp, [edi + 8]                   ; WIN_CLIP_W
    add ebp, [edi + 0]                   ; win right = WX+CLIP
    cmp ecx, ebp                         ; left < win right?
    jae .win_next
    mov ebp, [edi + 4]                   ; WIN_WY
    cmp ebx, ebp                         ; bottom > win top?
    jbe .win_next
    mov ebp, [edi + 12]                  ; WIN_MAX_Y
    cmp eax, ebp                         ; top < win bottom?
    jae .win_next
.win_hide:
    ; overlap or flat-canvas/whiteout → hide
    pop ebp
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    stc
    ret
.win_next:
    inc esi
    jmp .win_loop
.win_visible:
    pop ebp
    pop edi
    pop esi
    pop edx
    pop ecx
    pop ebx
    clc
    ret

; ---------------------------------------------------------------------------
; UpdateSpriteImage — compute and store IMAGEINDEX for the current NPC slot.
; Pret ref: engine/overworld/movement.asm:UpdateSpriteImage.
;
; imageIndex = animFrameCounter + facingDirection + hTilePlayerStandingOn
; In: ESI = slot byte offset, hTilePlayerStandingOn set by UpdateNonPlayerSprite.
; Clobbers AL.
; ---------------------------------------------------------------------------
UpdateSpriteImage:
    mov al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_ANIMFRAMECOUNTER]
    add al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_FACINGDIRECTION]
    add al, [ebp + hTilePlayerStandingOn]
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_IMAGEINDEX], al
    ret

; ---------------------------------------------------------------------------
; UpdatePlayerSprite — set the player's facing/image index and walk animation.
; Pret ref: engine/overworld/movement.asm:UpdatePlayerSprite.
;
; Omissions vs pret: the spinning-tile path is inert (wMovementFlags stays 0).
; Everything else (text-box detection, DetectCollisionBetweenSprites, facing
; from wPlayerMovingDirection, moving vs. standing animation, grass priority)
; is faithful.
; ---------------------------------------------------------------------------
UpdatePlayerSprite:
    ; walk-animation counter (data2+0): nonzero locks the sprite hidden
    mov al, [ebp + wSpritePlayerStateData2WalkAnimationCounter]
    test al, al
    jz .checkTextBox
    cmp al, 0xFF
    je .disable
    dec al
    mov [ebp + wSpritePlayerStateData2WalkAnimationCounter], al
    jmp .disable

.checkTextBox:
    ; lower-left BG tile the sprite stands on; >= $60 → text box
    mov al, [ebp + wTileMap + PLAYER_STANDING_ROW * SCREEN_TILES_W + PLAYER_STANDING_COL]
    mov [ebp + hTilePlayerStandingOn], al
    cmp al, MAP_TILESET_SIZE
    jb .lowerLeftIsMapTile
.disable:
    mov byte [ebp + wSpritePlayerStateData1ImageIndex], 0xFF
    ret

.lowerLeftIsMapTile:
    call DetectCollisionBetweenSprites

    mov al, [ebp + wWalkCounter]
    test al, al
    jnz .moving

    ; standing: derive facing from wPlayerMovingDirection
    mov al, [ebp + wPlayerMovingDirection]
    test al, PLAYER_DIR_DOWN
    jz .checkUp
    mov dl, SPRITE_FACING_DOWN
    jmp .setFacing
.checkUp:
    test al, PLAYER_DIR_UP
    jz .checkLeft
    mov dl, SPRITE_FACING_UP
    jmp .setFacing
.checkLeft:
    test al, PLAYER_DIR_LEFT
    jz .checkRight
    mov dl, SPRITE_FACING_LEFT
    jmp .setFacing
.checkRight:
    test al, PLAYER_DIR_RIGHT
    jz .notMoving
    mov dl, SPRITE_FACING_RIGHT
.setFacing:
    mov [ebp + W_SPRITE_PLAYER_FACING_DIR], dl
    ; if the text font is loaded, treat as standing (reload pose only)
    mov al, [ebp + wFontLoaded]
    test al, 1 << BIT_FONT_LOADED
    jz .moving

.notMoving:
    mov byte [ebp + W_SPRITE_PLAYER_INTRA_ANIM], 0
    mov byte [ebp + W_SPRITE_PLAYER_ANIM_FRAME], 0
    call .setImageIndex
    jmp .grassPriority

.moving:
    mov al, [ebp + wMovementFlags]
    test al, 1 << BIT_SPINNING
    jnz .grassPriority
    call AdvanceScriptedNPCIntraAnimFrameCounter
    call .setImageIndex

.grassPriority:
    ; under-grass BG priority if the standing tile is the tileset's grass tile
    mov al, [ebp + hTilePlayerStandingOn]
    mov cl, al
    mov al, [ebp + wGrassTile]
    cmp al, cl
    mov al, 0
    jne .storeGrass
    mov al, OAM_PRIO
.storeGrass:
    mov [ebp + W_SPRITE_PLAYER_GRASS_PRIORITY], al
    ret

; ---------------------------------------------------------------------------
; .setImageIndex / Func_4e32 — image index = anim frame counter + facing direction.
; Pret ref: engine/overworld/movement.asm:.setImageIndex (formerly Func_4e32).
; ---------------------------------------------------------------------------
.setImageIndex:
Func_4e32:
    mov al, [ebp + W_SPRITE_PLAYER_ANIM_FRAME]
    add al, [ebp + W_SPRITE_PLAYER_FACING_DIR]
    mov [ebp + wSpritePlayerStateData1ImageIndex], al
    ret

; ===========================================================================
; Scripted NPC movement (OW-2.1) — pret engine/overworld/movement.asm.
; An alternative NPC-movement method used the few times an NPC must walk in sync
; with the player (player-follows-NPC cutscenes, e.g. Oak walking to the lab).
; Dispatched from UpdateNonPlayerSprite when hCurrentSpriteOffset ==
; wNPCMovementScriptSpriteOffset. Gated internally on BIT_SCRIPTED_MOVEMENT_STATE
; so it is inert until a script (pret MoveSprite, OW-2.2) arms it.
; ===========================================================================

; DoScriptedNPCMovement — per-frame scripted stepper. In: hCurrentSpriteOffset.
DoScriptedNPCMovement:
    test byte [ebp + wStatusFlags5], (1 << BIT_SCRIPTED_MOVEMENT_STATE)
    jz .ret                              ; pret: ret z (not in scripted movement)
    ; init once: pret bit-tests BIT_INIT_SCRIPTED_MOVEMENT then sets it, jp z init.
    ; Split so the set doesn't clobber the tested ZF (or would).
    test byte [ebp + wStatusFlags4], (1 << BIT_INIT_SCRIPTED_MOVEMENT)
    jnz .running                         ; already initialised
    or byte [ebp + wStatusFlags4], (1 << BIT_INIT_SCRIPTED_MOVEMENT)
    jmp InitScriptedNPCMovement          ; pret: jp z, InitScriptedNPCMovement (tail)
.running:
    ; a = wNPCMovementDirections2[wNPCMovementDirections2Index]
    movzx eax, byte [ebp + wNPCMovementDirections2Index]
    mov al, [ebp + eax + wNPCMovementDirections2]
    cmp al, NPC_MOVEMENT_UP
    jne .checkDown
    call GetSpriteScreenYPointer         ; EDI = &YPIXELS
    mov bl, SPRITE_FACING_UP             ; pret c = facing
    mov al, -2
    jmp .move
.checkDown:
    cmp al, NPC_MOVEMENT_DOWN
    jne .checkLeft
    call GetSpriteScreenYPointer
    mov bl, SPRITE_FACING_DOWN
    mov al, 2
    jmp .move
.checkLeft:
    cmp al, NPC_MOVEMENT_LEFT
    jne .checkRight
    call GetSpriteScreenXPointer         ; EDI = &XPIXELS
    mov bl, SPRITE_FACING_LEFT
    mov al, -2
    jmp .move
.checkRight:
    cmp al, NPC_MOVEMENT_RIGHT
    jne .noMatch
    call GetSpriteScreenXPointer
    mov bl, SPRITE_FACING_RIGHT
    mov al, 2
    jmp .move
.noMatch:
    cmp al, 0xFF                         ; pret: cp $ff / ret ($ff = end of script)
.ret:
    ret
.move:
    mov bh, al                           ; pret: ld b, a (step delta)
    add [ebp + edi], bh                  ; pixel += delta (pret: a=[hl]; add b; [hl]=a)
    movzx esi, byte [ebp + hCurrentSpriteOffset]
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_FACINGDIRECTION], bl
    call AnimScriptedNPCMovement
    dec byte [ebp + wScriptedNPCWalkCounter]
    jnz .ret                             ; pret: ret nz (mid-step)
    mov byte [ebp + wScriptedNPCWalkCounter], 8
    inc byte [ebp + wNPCMovementDirections2Index]
    ret

; InitScriptedNPCMovement — reset the script cursor + walk counter, prime the anim.
InitScriptedNPCMovement:
    mov byte [ebp + wNPCMovementDirections2Index], 0
    mov byte [ebp + wScriptedNPCWalkCounter], 8
    jmp AnimScriptedNPCMovement          ; pret: jp AnimScriptedNPCMovement (tail)

; GetSpriteScreenYPointer / XPointer — return EDI = &wSpriteStateData1[offset+field]
; for the Y or X screen-pixel byte. (pret returns HL.)
GetSpriteScreenYPointer:
    mov bh, SPRITESTATEDATA1_YPIXELS     ; pret b = field
    jmp GetSpriteScreenXYPointerCommon
GetSpriteScreenXPointer:
    mov bh, SPRITESTATEDATA1_XPIXELS
GetSpriteScreenXYPointerCommon:
    movzx edi, byte [ebp + hCurrentSpriteOffset]
    movzx eax, bh
    lea edi, [edi + eax + wSpriteStateData1]
    ret

; AnimScriptedNPCMovement — set IMAGEINDEX from VRAM slot + facing + anim frame.
AnimScriptedNPCMovement:
    movzx esi, byte [ebp + hCurrentSpriteOffset]
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_IMAGEBASEOFFSET]
    dec al
    ror al, 4                            ; (slot-1) << 4 (pret: dec a; swap a)
    mov bh, al                           ; b = base
    mov al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_FACINGDIRECTION]
    cmp al, SPRITE_FACING_DOWN
    je .anim
    cmp al, SPRITE_FACING_UP
    je .anim
    cmp al, SPRITE_FACING_LEFT
    je .anim
    cmp al, SPRITE_FACING_RIGHT
    je .anim
    ret                                  ; non-cardinal facing → no anim
.anim:
    add al, bh                           ; facing + (slot-1)<<4
    mov [ebp + hSpriteVRAMSlotAndFacing], al
    call AdvanceScriptedNPCAnimFrameCounter
    movzx esi, byte [ebp + hCurrentSpriteOffset]
    mov al, [ebp + hSpriteAnimFrameCounter]
    add al, [ebp + hSpriteVRAMSlotAndFacing]
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_IMAGEINDEX], al
    ret

; AdvanceScriptedNPCAnimFrameCounter — tick the anim counters, publish frame index.
AdvanceScriptedNPCAnimFrameCounter:
    call AdvanceScriptedNPCIntraAnimFrameCounter ; advance intra-anim + anim-frame counters
    movzx esi, byte [ebp + hCurrentSpriteOffset]
    mov al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_ANIMFRAMECOUNTER]
    and al, 0x03
    mov [ebp + hSpriteAnimFrameCounter], al
    ret

; ---------------------------------------------------------------------------
; AdvanceScriptedNPCIntraAnimFrameCounter (formerly Func_5274) — advance the current sprite's walk-animation counters.
; Semantic (auto-generated pret label): "AdvanceSpriteAnimFrameCounters".
; Pret ref: engine/overworld/movement.asm:AdvanceScriptedNPCIntraAnimFrameCounter.
; intra-anim counter ticks 0->3 each call; every 4th tick advances the anim
; frame counter 0->3 (16 ticks = a full 4-frame walk cycle).
; In: hCurrentSpriteOffset = slot byte offset.
; ---------------------------------------------------------------------------
AdvanceScriptedNPCIntraAnimFrameCounter:
Func_5274:
    movzx eax, byte [ebp + hCurrentSpriteOffset]
    mov dl, [ebp + eax + wSpriteStateData1 + SPRITESTATEDATA1_INTRAANIMFRAMECOUNTER]
    inc dl
    and dl, 0x03
    mov [ebp + eax + wSpriteStateData1 + SPRITESTATEDATA1_INTRAANIMFRAMECOUNTER], dl
    jnz .done                            ; ret nz — only roll the frame every 4th tick
    mov dl, [ebp + eax + wSpriteStateData1 + SPRITESTATEDATA1_ANIMFRAMECOUNTER]
    inc dl
    and dl, 0x03
    mov [ebp + eax + wSpriteStateData1 + SPRITESTATEDATA1_ANIMFRAMECOUNTER], dl
.done:
    ret

; ---------------------------------------------------------------------------
; LoadDEPlusA — AL = [DX + AL] (GB-address table read).
; Pret ref: engine/overworld/movement.asm:LoadDEPlusA (`a = [de + a]`).
; In: DX = GB base address, AL = index. Out: AL = byte. DX preserved.
; ---------------------------------------------------------------------------
LoadDEPlusA:
    push edx
    movzx eax, al
    movzx edx, dx
    add edx, eax
    mov al, [ebp + edx]
    pop edx
    ret

; ---------------------------------------------------------------------------
; FastNPCMovement — special scripted-movement code handler ("nice lookup table").
; Semantic (auto-generated pret label): "TryHandleSpecialMovementCode" — decode
; one movement-list byte; $04-$07 = quick-step (teleport a block + status-4
; glide, one code per direction D/U/L/R), $11-$14 = turn-and-animate-in-place
; (same direction order). Anything else falls through to the normal walk codes.
; Pret ref: engine/overworld/movement.asm:FastNPCMovement.
; Called from UpdateNPCSprite's scripted branch (.asm_4ecb) with AL = the raw
; movement-list byte ("a is supposedly [wNPCMovementDirections + $fe]" — pret's
; comment refers to the WALK-bug entry path; the normal path passes the list
; byte). Two live code sets:
;   set 1 ($04-$07): teleport the sprite one block (MAPY/MAPX updated) and glide
;     via movement status 4 with an 8-frame anim — used by Oak's Lab rival exit
;     ($04 ×5) and the SilphCo11F rocket sequences ($05).
;   set 2 ($11-$14): face + step vectors, status 3, NO MAPY/MAPX update — carries
;     pret's H-page bug (see .asm_52fa). Unreachable from shipped movement data.
;   set 3 (.asm_52d2-.asm_52e1): UNREFERENCED in pret ("set 3? (unused)").
; Out: CF=1 code consumed (sprite state written); CF=0 not a special code (AL=0).
; In: ESI = slot byte offset. Clobbers EAX, CH, DH, DL.
; ---------------------------------------------------------------------------
FastNPCMovement:
    cmp al, 0x05
    je .asm_52af
    cmp al, 0x04
    je .asm_52aa
    cmp al, 0x06
    je .asm_52b4
    cmp al, 0x07
    je .asm_52b9
    cmp al, 0x11
    je .asm_52c3
    cmp al, 0x12
    je .asm_52be
    cmp al, 0x13
    je .asm_52c8
    cmp al, 0x14
    je .asm_52cd
    xor al, al                          ; pret: xor a (clears CF on both CPUs)
    ret
; set 1?
.asm_52aa:
    call Func_531f
    jmp .asm_52e6
.asm_52af:
    call Func_5325
    jmp .asm_52e6
.asm_52b4:
    call Func_5331
    jmp .asm_52e6
.asm_52b9:
    call Func_532b
    jmp .asm_52e6
; set 2?
.asm_52be:
    call Func_531f
    jmp .asm_52fa
.asm_52c3:
    call Func_5325
    jmp .asm_52fa
.asm_52c8:
    call Func_5331
    jmp .asm_52fa
.asm_52cd:
    call Func_532b
    jmp .asm_52fa
; set 3? (unused)
; UNREFERENCED (pret: no callers — kept for completeness, exactly as pret keeps them)
.asm_52d2:
    call Func_531f
    jmp .asm_530b
.asm_52d7:
    call Func_5325
    jmp .asm_530b
.asm_52dc:
    call Func_5331
    jmp .asm_530b
.asm_52e1:
    call Func_532b
    jmp .asm_530b

.asm_52e6:
    call SetSpriteDirectionAndStepVectors
    call AdvanceSpriteMapPosition
    ; pret: ldh a,[hCurrentSpriteOffset] / ld l,a / ld [hl],$8 / dec h / inc l /
    ; ld [hl],$4 — H is $C2 (data2) after AdvanceSpriteMapPosition, so this writes
    ; data2[off] = WALKANIMCOUNTER = 8, then data1[off+1] = MOVEMENTSTATUS = 4.
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_WALKANIMCOUNTER], 8
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 4
    call UpdateSpriteImage
    stc
    ret

.asm_52fa:
    call SetSpriteDirectionAndStepVectors
    ; BUG{class=data-model; pret=engine/overworld/movement.asm:FastNPCMovement; behavior=the $11-$14 movement path decrements H from data1 into audio WRAM and writes value 3; evidence=pret .asm_52fa H-page sequence plus matching port GB-memory offsets; lifetime=permanent latent Gen-1 behavior}
    ; pret's latent H-page bug is replicated byte-for-byte. This path skips
    ; AdvanceSpriteMapPosition, so pret's H is still $C1 (data1) from SetSpriteDirectionAndStepVectors — the same
    ; `ld [hl],$8 / dec h / inc l / ld [hl],$3` sequence that set 1 runs against
    ; data2/data1 here writes data1[off] = PICTUREID = 8, then dec h lands on
    ; page $C0 and writes $C000+off+1 = 3 — one byte into AUDIO ENGINE WRAM
    ; (slot-dependent: $C011 wChannelCommandPointers+11, $C031 wChannelFlags1+3,
    ; …). The port memmap mirrors pret's WRAM layout, so [ebp+wSoundID+off] hits
    ; the port's live audio state the same way. Reachability: no shipped movement
    ; list contains $11-$14; only the WALK OOB-read path (see .scriptedNext) or
    ; memory corruption can route here — latent in the original, latent here.
    ; pret ref: movement.asm:.asm_52fa; port analysis 2026-07-10 (OW-2.1 tail).
%if BUG_FIX_LEVEL >= 2
    ; Fixed form: the writes set 1/set 3 perform (walk-anim counter + status),
    ; without set 1's MAPY/MAPX teleport — i.e. what the sequence writes when H
    ; is on the data2 page as everywhere else in this routine.
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_WALKANIMCOUNTER], 8
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 3
%else
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_PICTUREID], 8
    mov byte [ebp + esi + 0xC001], 3    ; $C000 + off + 1 — audio WRAM clobber (see BUG note)
%endif
    call UpdateSpriteImage
    stc
    ret

.asm_530b:
    call SetSpriteDirectionAndStepVectors
    call AdvanceSpriteMapPosition
    ; Same data2/data1 pair as .asm_52e6 (H=$C2 after AdvanceSpriteMapPosition), status 3.
    mov byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_WALKANIMCOUNTER], 8
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 3
    call UpdateSpriteImage
    stc
    ret

; ---------------------------------------------------------------------------
; Func_531f / Func_5325 / Func_532b / Func_5331 — direction parameter setters
; for FastNPCMovement: step vectors + facing, in the port's SetSpriteDirectionAndStepVectors ABI
; (CH = facing, DH = Y step, DL = X step; pret: C / D / E).
; Semantic (auto-generated pret labels): "LoadDownMovementParams" ($531f),
; "LoadUpMovementParams" ($5325), "LoadRightMovementParams" ($532b),
; "LoadLeftMovementParams" ($5331).
; Pret ref: engine/overworld/movement.asm:Func_531f..Func_5331.
; ---------------------------------------------------------------------------
Func_531f:
    mov dh, 1                           ; pret: lb de, 1, 0
    xor dl, dl
    mov ch, SPRITE_FACING_DOWN          ; pret: ld c, SPRITE_FACING_DOWN
    ret

Func_5325:
    mov dh, -1                          ; pret: lb de, -1, 0
    xor dl, dl
    mov ch, SPRITE_FACING_UP
    ret

Func_532b:
    xor dh, dh                          ; pret: lb de, 0, 1
    mov dl, 1
    mov ch, SPRITE_FACING_RIGHT
    ret

Func_5331:
    xor dh, dh                          ; pret: lb de, 0, -1
    mov dl, -1
    mov ch, SPRITE_FACING_LEFT
    ret

; ---------------------------------------------------------------------------
; UpdateSpriteScreenPosition — finish an in-progress non-player sprite step (movement status 4).
; Semantic (auto-generated pret label): "UpdateSpriteInGlideStep" — the status-4
; counterpart of UpdateSpriteInWalkingAnimation (status 3): 2 px/frame with an
; 8-frame counter, i.e. the double-speed step FastNPCMovement's quick-step codes start.
; Pret ref: engine/overworld/movement.asm:UpdateSpriteScreenPosition.
; Each frame: advance the anim counters (Func_5274), then move the sprite 2 px in
; its current step direction (YPIXELS += 2*YSTEP, XPIXELS += 2*XSTEP) and decrement
; the 8-frame walk-anim counter. When the counter expires, transition out of the
; step: MOVEMENTBYTE1 < $FE (scripted) → status 1 (ready); >= $FE (WALK/STAY) →
; status 2 (delayed) with a fresh random delay (hRandomAdd & $7F) and cleared step
; vectors. In: hCurrentSpriteOffset = slot byte offset.
; ---------------------------------------------------------------------------
UpdateSpriteScreenPosition:
    call AdvanceScriptedNPCIntraAnimFrameCounter ; advance intra-anim + anim-frame counters
    movzx esi, byte [ebp + hCurrentSpriteOffset]
    ; YPIXELS += 2 * YSTEPVECTOR  (pret: a=[+3]; add a; b=a; a=[+4]; add b; [+4]=a)
    mov al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YSTEPVECTOR]
    add al, al
    add al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YPIXELS]
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YPIXELS], al
    ; XPIXELS += 2 * XSTEPVECTOR
    mov al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XSTEPVECTOR]
    add al, al
    add al, [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XPIXELS]
    mov [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XPIXELS], al
    ; dec WALKANIMCOUNTER (data2+0); still animating → return
    dec byte [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_WALKANIMCOUNTER]
    jnz .ret                             ; pret: ret nz
    ; step finished — decide next status from MOVEMENTBYTE1
    mov al, [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTBYTE1]
    cmp al, 0xFE
    jae .random                          ; pret: cp $fe / jr nc (>= $FE → WALK/STAY random)
    ; scripted: ready to move again
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 1
.ret:
    ret
.random:
    call Movement_Random                 ; AL = hRandomAdd (clobbers AL, BL)
    mov al, [ebp + hRandomAdd]         ; pret: ldh a, [hRandomAdd]
    and al, 0x7F
    mov [ebp + esi + wSpriteStateData2 + SPRITESTATEDATA2_MOVEMENTDELAY], al
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_MOVEMENTSTATUS], 2
    ; clear step vectors (pret reads them into b/c then discards)
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_YSTEPVECTOR], 0
    mov byte [ebp + esi + wSpriteStateData1 + SPRITESTATEDATA1_XSTEPVECTOR], 0
    ret
