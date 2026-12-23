; SilphCo11F.asm — translated from pret scripts/SilphCo11F.asm, scripts/SilphCo11F_2.asm by dos_port/tools/sm83xlat.
;
; ONE-SHOT OUTPUT, NOW HAND-MAINTAINED. The transpiler ran once at the SHA
; recorded in dos_port/tools/sm83xlat/README.md and is not re-run; this file is
; ordinary Tier-2 source and editing it is the normal way it changes. There is
; deliberately no DO NOT EDIT header.
;
; Every pret label is preserved verbatim so the file stays line-for-line
; cross-referenceable against the disassembly.
;
; Regions the tool could not lower WITH CERTAINTY are reproduced below as
; commented pret source under a `; BAIL[reason]` banner, and define NO symbol —
; so a reference to one is a link error rather than a plausible wrong lowering.

bits 32

%include "gb_memmap.inc"
%include "gb_constants.inc"
%include "gb_text.inc"
%include "events.inc"
%include "assets/event_constants.inc"
%include "assets/script_constants.inc"

%ifndef EVENT_SILPH_CO_11_JESSIE_JAMES_ON_MIDDLE
%define EVENT_SILPH_CO_11_JESSIE_JAMES_ON_MIDDLE EVENT_780
%endif
%ifndef EVENT_SILPH_CO_11_JESSIE_JAMES_ON_LEFT
%define EVENT_SILPH_CO_11_JESSIE_JAMES_ON_LEFT EVENT_781
%endif

%undef SFX_UNKNOWN_802CC_4
%include "assets/audio_constants.inc"
; Trainer headers and battle text are DEFINED once, by the single carrier
; src/data/trainer_headers.asm. Declare what this script uses; do NOT %include
; assets/trainer_headers.inc here — the asset DEFINES all 1302 symbols, so an
; include makes every one of them a duplicate global the moment a second script
; links. (That is what kept 202 link-ready scripts out of the build.)
extern SilphCo11FRocketBattleText ; assets/trainer_headers.inc
extern SilphCo11TrainerHeader0    ; assets/trainer_headers.inc
extern SilphCo11TrainerHeaders    ; assets/trainer_headers.inc

global SilphCo11FDefaultScript
global SilphCo11FGiovanniILostAgainText
global SilphCo11FBeautyText
global SilphCo11FGateCallbackScript
global SilphCo11FGiovanniAfterBattleScript
global SilphCo11FGiovanniStartBattleScript
global SilphCo11FGiovanniText
global SilphCo11FGiovanniYouRuinedOurPlansText
global SilphCo11FJamesEncounterRightMovementData
global SilphCo11FMovementData_622f5
global SilphCo11FJessieEncounterRightMovementData
global SilphCo11FMovementData_622fb
global SilphCo11FJamesEncounterMiddleMovementData
global SilphCo11FMovementData_62300
global SilphCo11FJessieEncounterMiddleMovementData
global SilphCo11FMovementData_62305
global SilphCo11FJamesEncounterLeftMovementData
global SilphCo11FMovementData_6230b
global SilphCo11FJessieEncounterLeftMovementData
global SilphCo11FMovementData_62311
global SilphCo11FResetCurScript
global SilphCo11FRocketText
global SilphCo11FScript10
global SilphCo11FScript11
global SilphCo11FScript12
global SilphCo11FScript13
global SilphCo11FScript14
global SilphCo11FScript5
global SilphCo11FScript6
global SilphCo11FScript7
global SilphCo11FScript8
global SilphCo11FScript9
global SilphCo11FBattleGiovanniScript
global SilphCo11FScript_621c5
global SilphCo11FSetPlayerDirFacingScript
global SilphCo11FScript_621ff
global SilphCo11FEncounterJessieJamesScript
global SilphCo11FScript_6229c
global SilphCo11FScript_HideObject
global SilphCo11FScript_ShowObject
global SilphCo11FSetCurScript
global SilphCo11FSetUnlockedDoorEventScript
global SilphCo11FSilphPresidentText
global SilphCo11FTeamRocketLeavesScript
global SilphCoJessieJamesText4
global SilphCo11FText10
global SilphCoJessieJamesText2
global SilphCo11FText9
global SilphCoJessieJamesText3
global SilphCo11FText_624c2
global SilphCo11F_Script
global SilphCo11F_ScriptPointers
global SilphCo11F_SetCardKeyDoorYScript
global SilphCo11GateCoords

extern ArePlayerCoordsInArray
extern Bankswitch
extern CheckFightingMapTrainers
extern Delay3
extern DelayFrames
extern DisplayEnemyTrainerTextAndStartBattle
extern DisplayTextID
extern EmotionBubble
extern EnableAutoTextBoxDrawing
extern EndTrainerBattle
extern EngageMapTrainer
extern ExecuteCurMapScriptInTable
extern GBFadeInFromBlack
extern GBFadeOutToBlack
extern GiveItem
extern HideObject
extern InitBattleEnemyParameters
extern IsMoveSprite2Done
extern MoveSprite
extern MoveSprite2
extern PlayDefaultMusic
extern PlayMusic
extern PrintText
extern ReplaceTileBlock
extern SaveEndBattleTextPointers
extern SetSpriteMovementBytesToFF
extern ShowObject
extern SilphCo11FRocketBattleText
extern SilphCo11F_TextPointers   ; NOT YET DEFINED IN THE PORT
extern SilphCo11TrainerHeader0
extern SilphCo11TrainerHeaders
extern StopAllMusic
extern TalkToTrainer
extern TextScriptEnd
extern UpdateSprites

; Script constants — pret defines these via dw_const in this file.
SCRIPT_SILPHCO11F_DEFAULT                      equ 0
SCRIPT_SILPHCO11F_GIOVANNI_AFTER_BATTLE        equ 3
SCRIPT_SILPHCO11F_GIOVANNI_START_BATTLE        equ 4
SCRIPT_SILPHCO11F_SCRIPT5                      equ 5
SCRIPT_SILPHCO11F_SCRIPT6                      equ 6
SCRIPT_SILPHCO11F_SCRIPT9                      equ 9
SCRIPT_SILPHCO11F_SCRIPT12                     equ 12
SCRIPT_SILPHCO11F_SCRIPT13                     equ 13
SCRIPT_SILPHCO11F_SCRIPT14                     equ 14
TEXT_SILPHCO11F_GIOVANNI                       equ 3
TEXT_SILPHCO11F_GIOVANNI_YOU_RUINED_OUR_PLANS  equ 7
TEXT_SILPHCO11F_TEXT8                          equ 8
TEXT_SILPHCO11F_TEXT9                          equ 9
TEXT_SILPHCO11F_TEXT10                         equ 10

; Code and data are emitted in pret's SOURCE ORDER, in one section.
; That is not cosmetic: a NASM local label binds to the last
; non-local label above it, so hoisting the text streams into a
; separate section rebound every `.Text` to the wrong parent.
; Far text streams for this map — pret text/silph_co_11f, generated by
; tools/generators/gen_map_text.py. Defined HERE because every one is used
; only by this script, exactly as pret keeps text/<Map>.asm beside scripts/<Map>.asm.
section .data
%include "assets/map_text/SilphCo11F.inc"

section .text

%assign event_byte -1
%assign event_byte_a -1
SilphCo11F_Script:
    call SilphCo11FGateCallbackScript
    call EnableAutoTextBoxDrawing
    mov esi, SilphCo11TrainerHeaders
    mov edi, SilphCo11F_ScriptPointers   ; pret: ld de, SilphCo11F_ScriptPointers — ExecuteCurMapScriptInTable takes it in EDI
    mov al, [ebp + wSilphCo11FCurScript]
    call ExecuteCurMapScriptInTable
    mov [ebp + wSilphCo11FCurScript], al
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FGateCallbackScript:
    mov esi, wCurrentMapScriptFlags
    test byte [ebp + esi], (1 << (BIT_CUR_MAP_LOADED_1))
    pushfd    ; SM83 form writes no flags
        and byte [ebp + esi], ~(1 << (BIT_CUR_MAP_LOADED_1)) & 0xFF
    popfd
    jnz .nr_15
        ret
.nr_15:
    mov esi, SilphCo11GateCoords
    call SilphCo11F_SetCardKeyDoorYScript
    call SilphCo11FSetUnlockedDoorEventScript
    CheckEvent EVENT_SILPH_CO_11_UNLOCKED_DOOR
    jz .nr_20
        ret
.nr_20:
    mov al, 0x20
    mov [ebp + wNewTileBlockID], al
    mov bx, ((6) << 8) | (3)
; DEVIATION{class=banking; pret=macros/predef.asm:predef; behavior=Predef dispatch replaced by a direct call, and A is left holding whatever the callee left rather than pret's parent ROM bank; evidence=pret Predef saves hLoadedROMBank with push af and restores it with pop af before returning so A holds a BANK NUMBER on return - not the predef id - and the flat DPMI model has no banks for that value to mean anything, plus dataflow shows no direct read of A after this site; lifetime=retired when PredefPointers is ported}
    call ReplaceTileBlock
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11GateCoords:
    db 6, 3
    db -1

%assign event_byte -1
%assign event_byte_a -1
SilphCo11F_SetCardKeyDoorYScript:
    push esi
    mov esi, wCardKeyDoorY
    mov al, [ebp + esi]
    lea esi, [esi+1]
    mov bh, al
    mov al, [ebp + esi]
    mov bl, al
    xor al, al
    mov [ebp + hUnlockedSilphCoDoors], al
    pop esi
.loop_check_doors:
    mov al, [esi]
    lea esi, [esi+1]
    cmp al, 0xff
    jz .exit_loop
    push esi
    mov esi, hUnlockedSilphCoDoors
    inc byte [ebp + esi]
    pop esi
    cmp al, bh
    jz .check_y_coord
    lea esi, [esi+1]
    jmp .loop_check_doors

%assign event_byte -1
%assign event_byte_a -1
.check_y_coord:
    mov al, [esi]
    lea esi, [esi+1]
    cmp al, bl
    jnz .loop_check_doors
    mov esi, wCardKeyDoorY
    xor al, al
    mov [ebp + esi], al
    lea esi, [esi+1]
    mov [ebp + esi], al
    ret

%assign event_byte -1
%assign event_byte_a -1
.exit_loop:
    xor al, al
    mov [ebp + hUnlockedSilphCoDoors], al
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FSetUnlockedDoorEventScript:
    mov al, [ebp + hUnlockedSilphCoDoors]
    test al, al
    jnz .nr_70
        ret
.nr_70:
    SetEvent EVENT_SILPH_CO_11_UNLOCKED_DOOR
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FResetCurScript:
    xor al, al
    mov [ebp + wJoyIgnore], al
SilphCo11FSetCurScript:
    mov [ebp + wSilphCo11FCurScript], al
    mov [ebp + wCurMapScript], al
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11F_ScriptPointers:
    dd SilphCo11FDefaultScript
    dd DisplayEnemyTrainerTextAndStartBattle
    dd EndTrainerBattle
    dd SilphCo11FGiovanniAfterBattleScript
    dd SilphCo11FGiovanniStartBattleScript
    dd SilphCo11FScript5
    dd SilphCo11FScript6
    dd SilphCo11FScript7
    dd SilphCo11FScript8
    dd SilphCo11FScript9
    dd SilphCo11FScript10
    dd SilphCo11FScript11
    dd SilphCo11FScript12
    dd SilphCo11FScript13
    dd SilphCo11FScript14

%assign event_byte -1
%assign event_byte_a -1
; LABEL-DROP REPAIR: the transpiler lowered this body correctly but emitted NO
; label for it — pret guards the routine's first lines with IF DEF(_DEBUG), and the
; tool consumed the label along with the stripped block. The body below is the
; tool's own output, unchanged; only the pret label is restored.
SilphCo11FDefaultScript:
    CheckEvent EVENT_BEAT_SILPH_CO_11F_JESSIE_JAMES
    jnz .sk_107
        call SilphCo11FEncounterJessieJamesScript
.sk_107:
    CheckEvent EVENT_782
    jz .nr_109
        ret
.nr_109:
    CheckEvent EVENT_BEAT_SILPH_CO_GIOVANNI
    jnz .sk_111
        call SilphCo11FBattleGiovanniScript
.sk_111:
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FBattleGiovanniScript:
SilphCo11FScript_621c5:
    mov esi, .PlayerCoordsArray
    call ArePlayerCoordsInArray
    jae CheckFightingMapTrainers
    mov al, [ebp + wCoordIndex]
    mov [ebp + wSavedCoordIndex], al
    xor al, al
    mov [ebp + hJoyHeld], al
    mov al, PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    mov al, TEXT_SILPHCO11F_GIOVANNI
    mov [ebp + hTextID], al
    call DisplayTextID
    mov al, 3
    mov [ebp + hSpriteIndex], al
    call SetSpriteMovementBytesToFF
    mov edi, .GiovanniMovement   ; pret: ld de, .GiovanniMovement — MoveSprite takes it in EDI
    call MoveSprite
    mov al, SCRIPT_SILPHCO11F_GIOVANNI_START_BATTLE
    call SilphCo11FSetCurScript
    ret

%assign event_byte -1
%assign event_byte_a -1
.PlayerCoordsArray:
    db 13, 6
    db 12, 7
    db -1
.GiovanniMovement:
    db NPC_MOVEMENT_DOWN
    db NPC_MOVEMENT_DOWN
    db NPC_MOVEMENT_DOWN
    db -1

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FSetPlayerDirFacingScript:
SilphCo11FScript_621ff:
    mov [ebp + wPlayerMovingDirection], al
    mov al, bh
    mov [ebp + wSprite03StateData1FacingDirection], al
    mov al, 0x2
    mov [ebp + wSprite03StateData1MovementStatus], al
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FGiovanniAfterBattleScript:
    mov al, [ebp + wIsInBattle]
    cmp al, LOST_BATTLE
    jz SilphCo11FResetCurScript
    mov al, [ebp + wSavedCoordIndex]
    cmp al, 1
    jz .face_player_up
    mov al, PLAYER_DIR_LEFT
    mov bh, SPRITE_FACING_RIGHT
    jmp .continue

%assign event_byte -1
%assign event_byte_a -1
.face_player_up:
    mov al, PLAYER_DIR_UP
    mov bh, SPRITE_FACING_DOWN
.continue:
    call SilphCo11FScript_621ff
    mov al, PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    mov al, TEXT_SILPHCO11F_GIOVANNI_YOU_RUINED_OUR_PLANS
    mov [ebp + hTextID], al
    call DisplayTextID
    call GBFadeOutToBlack
; DEVIATION{class=banking; pret=macros/farcall.asm:farcall; behavior=bank switch dropped, call goes straight to the target; evidence=the DPMI model is flat so every routine is always addressable, and Bankswitch has no port counterpart; lifetime=permanent}
    call SilphCo11FTeamRocketLeavesScript
    call UpdateSprites
    call Delay3
    call GBFadeInFromBlack
    SetEvent EVENT_BEAT_SILPH_CO_GIOVANNI
    xor al, al
    mov [ebp + wJoyIgnore], al
    jmp SilphCo11FSetCurScript

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FGiovanniStartBattleScript:
    mov al, [ebp + wStatusFlags5]
    test al, (1 << (BIT_SCRIPTED_NPC_MOVEMENT))
    jz .nr_188
        ret
.nr_188:
    mov al, 3
    mov [ebp + hSpriteIndex], al
    call SetSpriteMovementBytesToFF
    mov al, [ebp + wSavedCoordIndex]
    cmp al, 1
    jz .face_player_up
    mov al, PLAYER_DIR_LEFT
    mov bh, SPRITE_FACING_RIGHT
    jmp .continue

%assign event_byte -1
%assign event_byte_a -1
.face_player_up:
    mov al, PLAYER_DIR_UP
    mov bh, SPRITE_FACING_DOWN
.continue:
    call SilphCo11FSetPlayerDirFacingScript
    call Delay3
    xor al, al
    mov [ebp + wJoyIgnore], al
    mov esi, wStatusFlags3
    or byte [ebp + esi], (1 << (BIT_TALKED_TO_TRAINER))
    or byte [ebp + esi], (1 << (BIT_PRINT_END_BATTLE_TEXT))
    mov esi, SilphCo11FGiovanniILostAgainText
    mov edx, SilphCo11FGiovanniILostAgainText   ; pret: ld de, SilphCo11FGiovanniILostAgainText — SaveEndBattleTextPointers takes it in EDX
    call SaveEndBattleTextPointers
    mov al, [ebp + hSpriteIndex]
    mov [ebp + wSpriteIndex], al
    call EngageMapTrainer
    call InitBattleEnemyParameters
    mov al, SCRIPT_SILPHCO11F_GIOVANNI_AFTER_BATTLE
    jmp SilphCo11FSetCurScript

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FEncounterJessieJamesScript:
SilphCo11FScript_6229c:
    mov al, [ebp + wYCoord]
    cmp al, 0x3
    jz .nr_222
        ret
.nr_222:
    mov al, [ebp + wXCoord]
    cmp al, 0x4
    jb .nr_225
        ret
.nr_225:
    ResetEvents EVENT_SILPH_CO_11_JESSIE_JAMES_ON_MIDDLE, EVENT_SILPH_CO_11_JESSIE_JAMES_ON_LEFT
    mov al, [ebp + wXCoord]
    cmp al, 0x3
    jz .got_hallway_column
    SetEventReuseHL EVENT_SILPH_CO_11_JESSIE_JAMES_ON_MIDDLE
    mov al, [ebp + wXCoord]
    cmp al, 0x2
    jz .got_hallway_column
    ResetEventReuseHL EVENT_SILPH_CO_11_JESSIE_JAMES_ON_MIDDLE
    SetEventReuseHL EVENT_SILPH_CO_11_JESSIE_JAMES_ON_LEFT
.got_hallway_column:
    call StopAllMusic
    mov bl, 32
    mov al, MUSIC_MEET_JESSIE_JAMES
    call PlayMusic
    xor al, al
    mov [ebp + hJoyHeld], al
    mov al, PAD_SELECT | PAD_START | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    mov al, 0x1
    mov [ebp + wDoNotWaitForButtonPressAfterDisplayingText], al
    mov al, TEXT_SILPHCO11F_TEXT8
    mov [ebp + hTextID], al
    call DisplayTextID
    xor al, al
    mov [ebp + wDoNotWaitForButtonPressAfterDisplayingText], al
    mov al, PAD_BUTTONS | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    SetEvent EVENT_782
    mov al, SCRIPT_SILPHCO11F_SCRIPT5
    call SilphCo11FSetCurScript
    ret

%assign event_byte -1
%assign event_byte_a -1
; DEVIATION{class=projection; pret=scripts/SilphCo11F.asm:SilphCo11FJamesEncounterRightMovementData; behavior=Jessie and James start 2 tiles further south at y=10 via map_overrides/SilphCo11F.json instead of pret y=8 and walk 2 extra UP steps in all 6 encounter streams; evidence=player triggers at y=3 where DOS 320x200 shows y up to 9 so pret y=8 is on screen while y=10 is off-screen south in the hallway; lifetime=permanent while the viewport is the 320x200 projection}
SilphCo11FJamesEncounterRightMovementData:
SilphCo11FMovementData_622f5:
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0xff
SilphCo11FJessieEncounterRightMovementData:
SilphCo11FMovementData_622fb:
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0xff
SilphCo11FJamesEncounterMiddleMovementData:
SilphCo11FMovementData_62300:
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0xff
SilphCo11FJessieEncounterMiddleMovementData:
SilphCo11FMovementData_62305:
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0xff
SilphCo11FJamesEncounterLeftMovementData:
SilphCo11FMovementData_6230b:
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x6
    db 0x5
    db 0x5
    db 0xff
SilphCo11FJessieEncounterLeftMovementData:
SilphCo11FMovementData_62311:
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x5
    db 0x6
    db 0x5
    db 0x5
    db 0xff

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FScript5:
    ; DEVIATION{class=timing; pret=scripts/SilphCo11F.asm:SilphCo11FScript5; behavior=James (slot 4) and Jessie (slot 6) are armed together by MoveSprite2 and walk simultaneously instead of pret walking James to completion in Script5/6 and only then Jessie in Script8/9; evidence=the port shifts their start 2 tiles south for the 320x200 viewport which would make pret sequential pair walk unduly long, and MoveSprite2 arms Jessie on the second 90-byte half of wNPCMovementDirections while Script7 jumps to Script10 to skip pret second half; lifetime=permanent while the pair is staged for the wider viewport}
    mov edi, SilphCo11FJamesEncounterRightMovementData
    mov edx, SilphCo11FJessieEncounterRightMovementData
    CheckEitherEventSet EVENT_SILPH_CO_11_JESSIE_JAMES_ON_MIDDLE, EVENT_SILPH_CO_11_JESSIE_JAMES_ON_LEFT
    test al, al
    jz .got_movement_data
    mov edi, SilphCo11FJamesEncounterMiddleMovementData
    mov edx, SilphCo11FJessieEncounterMiddleMovementData
    cmp al, 1 << (EVENT_SILPH_CO_11_JESSIE_JAMES_ON_MIDDLE % 8)
    jz .got_movement_data
    mov edi, SilphCo11FJamesEncounterLeftMovementData
    mov edx, SilphCo11FJessieEncounterLeftMovementData
.got_movement_data:
    mov al, 4
    mov [ebp + hSpriteIndex], al
    mov bl, 6
    call MoveSprite2
    mov al, PAD_BUTTONS | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    mov al, SCRIPT_SILPHCO11F_SCRIPT6
    call SilphCo11FSetCurScript
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FScript6:
    mov al, PAD_BUTTONS | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    mov al, 4
    mov bl, 6
    call IsMoveSprite2Done
    jc .nr_330
        ret
.nr_330:
SilphCo11FScript7:
    mov al, 0x2
    mov [ebp + wSprite04StateData1MovementStatus], al
    mov esi, wSprite04StateData1FacingDirection
    mov byte [ebp + esi], SPRITE_FACING_RIGHT
    CheckEitherEventSet EVENT_SILPH_CO_11_JESSIE_JAMES_ON_MIDDLE, EVENT_SILPH_CO_11_JESSIE_JAMES_ON_LEFT
    test al, al
    jz .got_facing
    mov byte [ebp + esi], SPRITE_FACING_UP
.got_facing:
    call Delay3
    mov al, PAD_SELECT | PAD_START | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    jmp SilphCo11FScript10
SilphCo11FScript8:
    mov edi, SilphCo11FJessieEncounterRightMovementData   ; pret: ld de, SilphCo11FJessieEncounterRightMovementData — MoveSprite takes it in EDI
    CheckEitherEventSet EVENT_SILPH_CO_11_JESSIE_JAMES_ON_MIDDLE, EVENT_SILPH_CO_11_JESSIE_JAMES_ON_LEFT
    test al, al
    jz .got_movement_data
    mov edi, SilphCo11FJessieEncounterMiddleMovementData   ; pret: ld de, SilphCo11FJessieEncounterMiddleMovementData — MoveSprite takes it in EDI
    cmp al, 1 << (EVENT_SILPH_CO_11_JESSIE_JAMES_ON_MIDDLE % 8)
    jz .got_movement_data
    mov edi, SilphCo11FJessieEncounterLeftMovementData   ; pret: ld de, SilphCo11FJessieEncounterLeftMovementData — MoveSprite takes it in EDI
.got_movement_data:
    mov al, 6
    mov [ebp + hSpriteIndex], al
    call MoveSprite
    mov al, PAD_BUTTONS | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    mov al, SCRIPT_SILPHCO11F_SCRIPT9
    call SilphCo11FSetCurScript
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FScript9:
    mov al, PAD_BUTTONS | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    mov al, [ebp + wStatusFlags5]
    test al, (1 << (BIT_SCRIPTED_NPC_MOVEMENT))
    jz .nr_368
        ret
.nr_368:
    mov al, PAD_SELECT | PAD_START | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
SilphCo11FScript10:
    mov al, 0x2
    mov [ebp + wSprite06StateData1MovementStatus], al
    mov esi, wSprite06StateData1FacingDirection
    mov byte [ebp + esi], SPRITE_FACING_UP
    CheckEitherEventSet EVENT_SILPH_CO_11_JESSIE_JAMES_ON_MIDDLE, EVENT_SILPH_CO_11_JESSIE_JAMES_ON_LEFT
    test al, al
    jz .got_facing
    mov byte [ebp + esi], SPRITE_FACING_LEFT
.got_facing:
    call Delay3
    mov al, TEXT_SILPHCO11F_TEXT9
    mov [ebp + hTextID], al
    call DisplayTextID
SilphCo11FScript11:
    mov esi, wStatusFlags3
    or byte [ebp + esi], (1 << (BIT_TALKED_TO_TRAINER))
    or byte [ebp + esi], (1 << (BIT_PRINT_END_BATTLE_TEXT))
    mov esi, SilphCoJessieJamesText3
    mov edx, SilphCoJessieJamesText3   ; pret: ld de, SilphCoJessieJamesText3 — SaveEndBattleTextPointers takes it in EDX
    call SaveEndBattleTextPointers
    mov al, OPP_ROCKET
    mov [ebp + wCurOpponent], al
    mov al, 0x2d
    mov [ebp + wTrainerNo], al
    xor al, al
    mov [ebp + hJoyHeld], al
    mov [ebp + wJoyIgnore], al
    mov al, SCRIPT_SILPHCO11F_SCRIPT12
    call SilphCo11FSetCurScript
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FScript12:
    mov al, PAD_BUTTONS | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    mov al, [ebp + wIsInBattle]
    cmp al, LOST_BATTLE
    jz SilphCo11FResetCurScript
    mov al, 0x2
    mov [ebp + wSprite04StateData1MovementStatus], al
    mov [ebp + wSprite06StateData1MovementStatus], al
    xor al, al
    mov [ebp + wSprite04StateData1FacingDirection], al
    mov [ebp + wSprite06StateData1FacingDirection], al
    mov al, PAD_SELECT | PAD_START | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    mov al, 0x1
    mov [ebp + wDoNotWaitForButtonPressAfterDisplayingText], al
    mov al, TEXT_SILPHCO11F_TEXT10
    mov [ebp + hTextID], al
    call DisplayTextID
    xor al, al
    mov [ebp + wDoNotWaitForButtonPressAfterDisplayingText], al
    call StopAllMusic
    mov bl, 32
    mov al, MUSIC_MEET_JESSIE_JAMES
    call PlayMusic
    mov al, PAD_BUTTONS | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    mov al, SCRIPT_SILPHCO11F_SCRIPT13
    call SilphCo11FSetCurScript
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FScript13:
    mov al, PAD_BUTTONS | PAD_CTRL_PAD
    mov [ebp + wJoyIgnore], al
    call GBFadeOutToBlack
    mov al, 188
    call SilphCo11FScript_HideObject
    mov al, 190
    call SilphCo11FScript_HideObject
    call UpdateSprites
    call Delay3
    call GBFadeInFromBlack
    mov al, SCRIPT_SILPHCO11F_SCRIPT14
    call SilphCo11FSetCurScript
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FScript14:
    call PlayDefaultMusic
    xor al, al
    mov [ebp + hJoyHeld], al
    mov [ebp + wJoyIgnore], al
    ResetEvent EVENT_782
    SetEventReuseHL EVENT_BEAT_SILPH_CO_11F_JESSIE_JAMES
    mov al, SCRIPT_SILPHCO11F_DEFAULT
    call SilphCo11FSetCurScript
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FScript_ShowObject:
    mov [ebp + wToggleableObjectIndex], al
; DEVIATION{class=banking; pret=macros/predef.asm:predef; behavior=Predef dispatch replaced by a direct call, and A is left holding whatever the callee left rather than pret's parent ROM bank; evidence=pret Predef saves hLoadedROMBank with push af and restores it with pop af before returning so A holds a BANK NUMBER on return - not the predef id - and the flat DPMI model has no banks for that value to mean anything, plus dataflow shows no direct read of A after this site; lifetime=retired when PredefPointers is ported}
    call ShowObject
    call UpdateSprites
    call Delay3
    ret

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FScript_HideObject:
    mov [ebp + wToggleableObjectIndex], al
; DEVIATION{class=banking; pret=macros/predef.asm:predef; behavior=Predef dispatch replaced by a direct call, and A is left holding whatever the callee left rather than pret's parent ROM bank; evidence=pret Predef saves hLoadedROMBank with push af and restores it with pop af before returning so A holds a BANK NUMBER on return - not the predef id - and the flat DPMI model has no banks for that value to mean anything, plus dataflow shows no direct read of A after this site; lifetime=retired when PredefPointers is ported}
    call HideObject
    ret

; SilphCo11F_TextPointers (scripts/SilphCo11F.asm:473-492) — not re-emitted: SilphCo11TrainerHeaders is already defined in assets/trainer_headers.inc.

%assign event_byte -1
%assign event_byte_a -1
    mov bl, 10
    call DelayFrames
    mov al, 0x4
    mov [ebp + wPlayerMovingDirection], al
    mov al, 0x0
    mov [ebp + wEmotionBubbleSpriteIndex], al
    mov al, EXCLAMATION_BUBBLE
    mov [ebp + wWhichEmotionBubble], al
; DEVIATION{class=banking; pret=macros/predef.asm:predef; behavior=Predef dispatch replaced by a direct call, and A is left holding whatever the callee left rather than pret's parent ROM bank; evidence=pret Predef saves hLoadedROMBank with push af and restores it with pop af before returning so A holds a BANK NUMBER on return - not the predef id - and the flat DPMI model has no banks for that value to mean anything, plus dataflow shows no direct read of A after this site; lifetime=retired when PredefPointers is ported}
    call EmotionBubble
    mov bl, 20
    call DelayFrames
    jmp TextScriptEnd

%assign event_byte -1
%assign event_byte_a -1
SilphCoJessieJamesText2:
SilphCo11FText9:
    text_far _SilphCoJessieJamesText2
    text_end
SilphCoJessieJamesText3:
SilphCo11FText_624c2:
    text_far _SilphCoJessieJamesText3
    text_end
SilphCoJessieJamesText4:
SilphCo11FText10:
    text_far _SilphCoJessieJamesText4

%assign event_byte -1
%assign event_byte_a -1
    mov bl, 64
    call DelayFrames
    jmp TextScriptEnd

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FSilphPresidentText:
    CheckEvent EVENT_GOT_MASTER_BALL
    jnz .got_item
    mov esi, .Text
    call PrintText
    mov bx, ((MASTER_BALL) << 8) | (1)
    call GiveItem
    jae .bag_full
    mov esi, .ReceivedMasterBallText
    call PrintText
    SetEvent EVENT_GOT_MASTER_BALL
    jmp .done

%assign event_byte -1
%assign event_byte_a -1
.bag_full:
    mov esi, .NoRoomText
    call PrintText
    jmp .done

%assign event_byte -1
%assign event_byte_a -1
.got_item:
    mov esi, .MasterBallDescriptionText
    call PrintText
.done:
    jmp TextScriptEnd

%assign event_byte -1
%assign event_byte_a -1
.Text:
    text_far _SilphCo11FSilphPresidentText
    text_end
.ReceivedMasterBallText:
    text_far _SilphCo11FSilphPresidentReceivedMasterBallText
    sound_get_key_item
    text_end
.MasterBallDescriptionText:
    text_far _SilphCo11FSilphPresidentMasterBallDescriptionText
    text_end
.NoRoomText:
    text_far _SilphCo11FSilphPresidentNoRoomText
    text_end
SilphCo11FBeautyText:
    text_far _SilphCo11FBeautyText
    text_end
SilphCo11FGiovanniText:
    text_far _SilphCo11FGiovanniText
    text_end
SilphCo11FGiovanniILostAgainText:
    text_far _SilphCo11FGiovanniILostAgainText
    text_end
SilphCo11FGiovanniYouRuinedOurPlansText:
    text_far _SilphCo11FGiovanniYouRuinedOurPlansText
    text_end

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FRocketText:
    mov esi, SilphCo11TrainerHeader0
    call TalkToTrainer
    jmp TextScriptEnd

; SilphCo11FRocketBattleText (scripts/SilphCo11F.asm:585-594) — not re-emitted: SilphCo11FRocketBattleText is already defined in assets/trainer_headers.inc.

%assign event_byte -1
%assign event_byte_a -1
SilphCo11FTeamRocketLeavesScript:
    mov esi, .HideToggleableObjectIDs
.hide_loop:
    mov al, [esi]
    lea esi, [esi+1]
    cmp al, 0xff
    jz .done_hiding
    push esi
    mov [ebp + wToggleableObjectIndex], al
; DEVIATION{class=banking; pret=macros/predef.asm:predef; behavior=Predef dispatch replaced by a direct call, and A is left holding whatever the callee left rather than pret's parent ROM bank; evidence=pret Predef saves hLoadedROMBank with push af and restores it with pop af before returning so A holds a BANK NUMBER on return - not the predef id - and the flat DPMI model has no banks for that value to mean anything, plus dataflow shows no direct read of A after this site; lifetime=retired when PredefPointers is ported}
    call HideObject
    pop esi
    jmp .hide_loop

%assign event_byte -1
%assign event_byte_a -1
.done_hiding:
    mov esi, .ShowToggleableObjectIDs
.show_loop:
    mov al, [esi]
    lea esi, [esi+1]
    cmp al, -1
    jnz .nr_17
        ret
.nr_17:
    push esi
    mov [ebp + wToggleableObjectIndex], al
; DEVIATION{class=banking; pret=macros/predef.asm:predef; behavior=Predef dispatch replaced by a direct call, and A is left holding whatever the callee left rather than pret's parent ROM bank; evidence=pret Predef saves hLoadedROMBank with push af and restores it with pop af before returning so A holds a BANK NUMBER on return - not the predef id - and the flat DPMI model has no banks for that value to mean anything, plus dataflow shows no direct read of A after this site; lifetime=retired when PredefPointers is ported}
    call ShowObject
    pop esi
    jmp .show_loop

%assign event_byte -1
%assign event_byte_a -1
.ShowToggleableObjectIDs:
    db 18
    db 19
    db 20
    db 21
    db 22
    db 23
    db -1
.HideToggleableObjectIDs:
    db 11
    db 12
    db 13
    db 14
    db 15
    db 16
    db 17
    db 24
    db 25
    db 142
    db 143
    db 144
    db 145
    db 146
    db 147
    db 149
    db 150
    db 151
    db 155
    db 156
    db 157
    db 158
    db 162
    db 163
    db 164
    db 167
    db 168
    db 169
    db 170
    db 175
    db 176
    db 177
    db 178
    db 179
    db 180
    db 181
    db 182
    db 187
    db 188
    db 189
    db 190
    db -1
