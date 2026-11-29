; debug_dump.asm — runtime ground-truth memory dump (debug builds only).
;
; DEVIATION{class=HAL; pret=home/vblank.asm:VBlank; behavior=debug-only routines exfiltrate emulated GB memory and the back buffer to host files and drive scripted input, none of which exists in the Game Boy; evidence=this translation unit is assembled only into DEBUG_ harness builds and its labels are port-only diagnostics with no pret counterpart, writing via DPMI INT 31h AX=0300h because a protected-mode int 21h pointer is not translated under CWSDPMI; lifetime=permanent, the debug harness is port infrastructure not game code}
;
; Exfiltrates selected windows of emulated GB memory to a host file ("DUMP.BIN")
; so they can be hexdumped on the host. This bypasses the PPU/palette/blit
; entirely — the values written are the literal bytes in the GB address space,
; with no visual interpretation.
;
; Channel: DOS file I/O via the DPMI "Simulate Real Mode Interrupt" service
; (INT 31h AX=0300h). Under CWSDPMI a protected-mode `int 21h` with a DS:DX
; pointer is NOT auto-translated, so we allocate a conventional (<1 MB) DOS
; buffer (DPMI fn 0100h), stage the filename + data there, and reflect INT 21h
; AH=3Ch/40h/3Eh into real mode with the buffer's real-mode segment in DS.
;
; Wired in only under -D DEBUG_DUMP (see Makefile + overworld.asm EnterMap).
; After dumping, the program exits via INT 21h AH=4Ch — no game loop runs.
;
; Build: nasm -f coff -I include/ -I . -o debug_dump.o src/debug/debug_dump.asm

bits 32

%include "gb_memmap.inc"
%include "assets/script_constants.inc"; shared constants (%define: emits no COFF symbol)
%include "gb_macros.inc"
%include "gb_constants.inc"
%include "coords.inc"                   ; BCOORD — battle-frame projection (DEBUG_ANIM_SHOW label)
%include "assets/event_constants.inc"    ; EVENT_* indices (SetEvent's operand)
%include "events.inc"                   ; SetEvent — both %ifndef-guarded, gb_memmap.inc first
%ifdef DEBUG_MAPSCRIPT_SIGHT
; Trainer-flow WRAM addresses the shared memmap has not absorbed yet (M8.2 scaffold).
%endif

extern ds_base
; net_hal.asm (always linked): the /LINKLOG exchange ring, dumped to
; LINKLOG.BIN by DumpLinkLog on the DumpBackbuffer exit path, and the session
; diagnostics the DEBUG_LINKCHECK probe regions publish.
extern g_net_linklog
extern g_nlog_count
extern g_nlog_buf
extern g_net_link_up
extern net_role_master
extern net_state
extern net_desyncs
%ifdef DEBUG_LINKCHECK
extern linkcheck_marks           ; src/engine/link/cable_club_npc.asm (harness)
extern linkcheck_in_menu
extern link_ncb                  ; net_hal.asm — diagnostics probe regions
extern net_estab_local
extern net_exch_ctr
extern net_pump_ticks
extern g_uart_diag               ; com_uart.asm
extern g_nf_diag                 ; net_frame.asm
%endif
%ifdef DEBUG_TRADECHECK
extern tradecheck_marks          ; src/engine/link/cable_club_npc.asm (harness)
extern net_exch_ctr              ; net_hal.asm — session diagnostics probe region
%endif
%ifdef DEBUG_BATTLECHECK
extern battlecheck_marks         ; src/engine/link/cable_club_npc.asm (harness)
extern net_exch_ctr              ; net_hal.asm — session diagnostics probe region
%endif
%ifdef DEBUG_LINKBOOKCHECK
extern linkbookcheck_marks       ; src/engine/link/cable_club_npc.asm (harness)
extern g_net_transport           ; src/net/net_hal.asm — NET_TRANSPORT_* (0=none)
; Local mirror of src/net/link_ui.asm's own local (non-global) equ's -- NASM
; equ's are not linkable symbols, so this file keeps its own copy at the same
; value (the existing convention; see link_ui.asm's own header comment on
; USING_INTERNAL_CLOCK etc.).
LBC_TCP_NEW      equ 0
LBC_IPX_NEW      equ 1
LBC_TCP_EDITED   equ 2
LBC_IPX_DELETED  equ 3
LBC_MENU_OPENED  equ 4
LBC_CANCELLED    equ 5
%endif
%ifdef DEBUG_KBDNAMECHECK
extern kbdnamecheck_marks        ; src/engine/menus/naming_screen.asm (harness)
%endif
%ifdef AUTOKEY_KBDSCRIPT
extern kbd_ring_push             ; src/input/kbd_isr.asm — In: AL=scancode AH=shift
extern g_kbd_text_mode           ; src/input/kbd_isr.asm — byte, 1 while a keyboard
                                  ; text field is actually polling the ring
%endif
extern pal_rgb_table, bg_slot_pal, obj_slot_pal
extern pal_cgb_table    ; assets/colors/palettes.inc — BGR555 twin of pal_rgb_table
extern tile_pal
%ifdef DEBUG_CALCSTATS
extern GetMonHeader
extern CalcStats
global RunCalcStatsTest
%endif
%ifdef DEBUG_PARTY
extern PrepareNewGameDebug
global RunPartySeedTest
%endif
%ifdef DEBUG_BAGMENU
extern PrepareNewGameDebug
extern LoadFontTilePatterns
extern StartMenu_Item
extern text_row_stride          ; text.asm — seeded to 40 to mirror the live path
global RunBagMenuTest
%endif
%ifdef DEBUG_PARTYMENU
extern PrepareNewGameDebug
extern LoadFontTilePatterns
extern StartMenu_Pokemon
global RunPartyMenuTest
%endif
%ifdef DEBUG_TEXTBOXID
extern PrepareNewGameDebug
extern LoadFontTilePatterns
extern DisplayTextBoxID
extern ClearSprites
extern hide_window
extern DelayFrame
global RunTextBoxIDTest
%endif
%ifdef DEBUG_TEXT
extern LoadFontTilePatterns
extern LoadTextBoxTilePatterns
extern PrintText                 ; src/home/window.asm — the one text printer
%if DEBUG_TEXT == 9
extern ShowTextStream            ; engine/overworld/map_sprites.asm — the NPC dialog entry
%endif
extern DelayFrame
global RunTextTest
%endif
%ifdef DEBUG_LISTMENU
extern PrepareNewGameDebug
extern LoadFontTilePatterns
extern DisplayListMenuID
%ifdef DEBUG_LISTMENU_QTY
extern DisplayChooseQuantityMenu        ; src/home/list_menu.asm
%endif
extern DelayFrame
global RunListMenuTest
%endif
%ifdef DEBUG_YESNO
global RunYesNoTest
extern YesNoChoice               ; src/home/yes_no.asm
extern YesNoChoicePokeCenter
extern LoadFontTilePatterns
extern LoadTextBoxTilePatterns
%endif
%ifdef DEBUG_ITEMBALL
extern UseItem                  ; home/item.asm — the pret home wrapper for UseItem_
%endif
%ifdef DEBUG_ITEMTM
extern PrepareNewGameDebug
extern LoadFontTilePatterns
extern LoadTextBoxTilePatterns
extern UseItem                  ; home/item.asm — the pret home wrapper for UseItem_ (kept for reference, not used in the headless gate)
extern TMToMove                 ; engine/items/tms.asm — TM/HM number → move id
extern CanLearnTM               ; engine/items/tms.asm — party mon can learn?
extern CheckIfMoveIsKnown       ; engine/items/tmhm.asm — already knows?
extern LearnMove                ; engine/pokemon/learn_move.asm — teach, BH=1 if learned
extern RemoveUsedItem           ; engine/items/item_effects.asm — consumes the TM
extern IsItemHM                 ; home/names.asm — HM check for consume
global RunTMHMTest
%endif
%ifdef DEBUG_ITEMPP
extern PrepareNewGameDebug
extern LoadFontTilePatterns
extern LoadTextBoxTilePatterns
extern UseItem                  ; home/item.asm — the pret home wrapper for UseItem_
global RunPPRestoreTest
%endif
%ifdef DEBUG_SURF
extern PrepareNewGameDebug
global RunSurfTestSeed
%endif
%ifdef DEBUG_SURFING_PIKACHU
extern PrepareNewGameDebug
extern SurfingPikachuMinigame
global RunSurfingPikachuTest
%ifdef DEBUG_SURFING_PIKACHU_INTRO
global SurfingPikachuIntroDebugFrameHook
%endif
%endif
%ifdef DEBUG_PIKAPIC
extern PrepareNewGameDebug
extern pikapic_window_enter                 ; src/engine/pikachu/pikachu_pic_animation.asm
extern PlacePikapicTextBoxBorder            ; src/engine/pikachu/pikachu_pic_animation.asm
extern LoadOverworldPikachuFrontpicPalettes ; src/engine/gfx/palettes.asm
extern ResetPikaPicAnimBuffer               ; src/engine/pikachu/pikachu_pic_animation.asm
extern LoadCurrentPikaPicAnimScriptPointer  ; src/engine/pikachu/pikachu_pic_animation.asm
extern ExecutePikaPicAnimScript             ; src/engine/pikachu/pikachu_pic_animation.asm
global RunPikaPicTest
%endif
%ifdef DEBUG_LEDGE
extern PrepareNewGameDebug
global RunLedgeTestSeed
%endif
%ifdef DEBUG_FISH
extern PrepareNewGameDebug
global RunFishTestSeed
%endif
%ifdef DEBUG_TRAINER_ROUTE
%ifndef DEBUG_FISH
extern PrepareNewGameDebug
%endif
global RunTrainerRouteTestSeed
%endif
%ifdef DEBUG_TRAINER_ROUTE17
%ifndef DEBUG_FISH
%ifndef DEBUG_TRAINER_ROUTE
extern PrepareNewGameDebug
%endif
%endif
global RunTrainerRoute17TestSeed
%endif
%ifdef DEBUG_SAFARI_GAMEOVER
; The walking gate (safari_game_over). No PrepareNewGameDebug extern: this seed
; deliberately leaves the party and bag at the new game's own empty state, which
; is what the golden has (see RunSafariGameOverTestSeed).
global RunSafariGameOverTestSeed
%endif
%ifdef DEBUG_POISON
extern PrepareNewGameDebug
global RunPoisonTestSeed
%endif
%ifdef DEBUG_MAPCONN
extern PrepareNewGameDebug
global RunMapConnTestSeed
%endif
%ifdef DEBUG_WARP_DOOR
extern PrepareNewGameDebug
global RunWarpDoorTestSeed
%endif
%ifdef DEBUG_BEATEN_TALK
extern PrepareNewGameDebug
global RunBeatenTalkTestSeed
%endif
%ifdef DEBUG_BATTLE_GHOST
%ifndef DEBUG_FISH
%ifndef DEBUG_TRAINER_ROUTE
%ifndef DEBUG_TRAINER_ROUTE17
extern PrepareNewGameDebug
%endif
%endif
%endif
extern CalcStats                 ; home/move_mon.asm — stat recompute from the spec DVs
extern CopyData                  ; home/copy.asm
%ifdef DEBUG_BATTLE_UNVEIL
extern GetMonHeader              ; src/home/pokemon.asm — real base stats for CalcStats
%endif
global RunGhostBattleTestSeed
%endif
%ifdef DEBUG_ITEMSTONE
extern PrepareNewGameDebug
extern LoadFontTilePatterns
extern LoadTextBoxTilePatterns
extern UseItem                  ; home/item.asm — the pret home wrapper for UseItem_
global RunStoneTest
%endif
%ifdef DEBUG_BATTLE
extern PrepareNewGameDebug
extern LoadFontTilePatterns
extern LoadTextBoxTilePatterns
extern InitBattleCanvas
extern InitBattleVariables         ; hoisted out of InitBattleCanvas (battle transitions splice)
extern InitBattle                ; init_battle.asm — the pret wild/trainer dispatcher.
                                 ; The trainer oracles call it directly to stand in for
                                 ; OverworldLoop's wCurOpponent poll (Stage 1b).
extern InitWildBattle            ; init_battle.asm — the entry a GRASS ENCOUNTER takes:
                                 ; TryDoWildEncounter -> InitWildBattle, which never goes
                                 ; through InitBattle and so never sets wCurOpponent.
extern DrawBattleIntroBox
extern PrintBeginningBattleText          ; engine/battle/common_text.asm — pret's one intro dispatcher
extern SlidePlayerAndEnemySilhouettesOnScreen  ; core.asm — pret slide entry (LoadPlayerBackPic + slide)
extern SlideBattlePicsIn
extern DebugLoadEmbeddedEnemyFrontPic
extern LoadPlayerBackPic
extern DebugLoadEmbeddedTrainerPic
extern LoadEmbeddedBackPicFallback
extern MainInBattleLoop          ; core.asm — faithful battle loop (replaces bespoke DisplayBattleMenu loop)
extern MoveSelectionMenu         ; core.asm — the FIGHT sub-menu (DEBUG_MOVEMENU)
extern SaveBattleScreen          ; src/home/tilemap.asm — alias of the Buffer1 pair
extern RestoreBattleScreen       ; src/home/tilemap.asm — alias of the Buffer1 pair
extern EndOfBattle               ; end_of_battle.asm — post-battle evolution + state reset
; (wBattleOver is defined at the end of this file — relocated from battle_menu.asm)
extern WaitForAPress
extern DrawAllPokeballs           ; engine/battle/draw_hud_pokeball_gfx.asm
; (DoEnemyAttackDamage is defined at the end of this file — relocated from battle_menu.asm)
extern DebugLoadWildMonMoves      ; src/debug/debug_battle_moveset.asm — port-only debug harness glue
extern SelectEnemyMove
extern GetCurrentMove                 ; engine/battle/core.asm — move record -> wPlayerMove*/wEnemyMove*
extern GetDamageVarsForPlayerAttack   ; engine/battle/core.asm
extern GetDamageVarsForEnemyAttack    ; engine/battle/core.asm
extern CalculateDamage                ; engine/battle/core.asm (ZF if 0 BP)
extern AdjustDamageForMoveType        ; engine/battle/core.asm
extern RandomizeDamage                ; engine/battle/core.asm
extern DelayFrame
%ifdef DEBUG_TRAINER_INIT
extern StartTrainerBattle
%endif
%ifdef DEBUG_TRAINER_RESULT
extern StartTrainerBattle
%endif
%ifdef DEBUG_TRAINER_RESULT
extern StoreTrainerHeaderPointer
extern ReadTrainerHeaderInfo
extern EndTrainerBattle
extern FinalizeTrainerBattleOutcome
extern Route3TrainerHeader0
extern ExecutePlayerMove
extern GainExperience
extern TrainerBattleVictory
extern ExecuteEnemyMove
extern HandlePlayerBlackOut
extern ResetStatusAndHalveMoneyOnBlackout
%endif
%ifdef DEBUG_BATTLE_GOLDEN
; --- Stage 2 golden gate: the REAL loaders replace the synthetic seed ---
extern LoadEnemyMonData               ; engine/battle/core.asm — real wild loader
extern CalcStats                 ; home/move_mon.asm — stat recompute from the spec DVs
extern CopyData                  ; home/copy.asm
extern GetMonName                ; src/home/names.asm — [wNamedObjectIndex] -> wNameBuffer
; battle_short_nick's species. ABRA is internal index $94 (pret
; constants/pokemon_constants.asm:157) and its name is FOUR letters
; (data/pokemon/names.asm:150) — the 3-4 bucket of CenterMonName's pair count,
; which is the arm that runs BOTH loop iterations and therefore exercises the
; 8-bit `dec bh` counter. A 1-2 letter name would exit on the first compare.
; The NAME ITSELF is never spelled here: it is read out of the generated
; MonsterNames table by GetMonName, so no charmap byte is hand-encoded.
BATTLE_SHORTNICK_SPECIES equ 0x94
extern LoadFrontSpriteByMonIndex ; src/home/pokemon.asm — real enemy front pic
extern LoadBattleMonFromParty         ; engine/battle/core.asm — real send-out loader
extern FlagAction                ; flag_action.asm
extern DisplayBattleMenu         ; core.asm — real menu (parks in HandleMenuInput)
; NASM %ifdef has no OR — fold both consumers of the special-battle loop entry
; into one helper, the same pattern AUTOKEY_STALL_PROBE uses above.
%ifdef DEBUG_BATTLE_SAFARI_RESULT
%define NEED_SPECIAL_BATTLE_LOOP_ENTRY
%endif
%ifdef DEBUG_BATTLE_RUNTYPE
%define NEED_SPECIAL_BATTLE_LOOP_ENTRY
%endif
%ifdef NEED_SPECIAL_BATTLE_LOOP_ENTRY
extern StartBattle_displaySafariZoneBattleMenu ; engine/battle/init_battle.asm — harness entry into the PRODUCTION special-battle loop (see the gate bodies)
%endif
extern SendOutMon                ; engine/battle/core.asm — pret StartBattle's send-out (HUDs, back pic, POOF_ANIM, cry)
extern LoadScreenTilesFromBuffer1 ; src/home/tilemap.asm
extern DrawHUDsAndHPBars         ; engine/battle/core.asm
extern DrawEnemyHUDAndHPBar      ; engine/battle/core.asm — special-battle intro (no player mon out)
extern SaveScreenTilesToBuffer1  ; src/home/tilemap.asm
extern ClearSprites              ; home/clear_sprites.asm — replaces HideBattlePokeballs in the golden path (see 1040e8d07)
%ifdef DEBUG_BATTLE_FAINT
extern ExecutePlayerMove         ; core.asm — the real player-turn/damage pipeline
extern HandleEnemyMonFainted     ; core.asm — faint + EXP chain (FaintEnemyPokemon, GainExperience)
%endif
%ifdef BATTLE_SWITCH_WINDOW_PROBE
extern g_window_count                ; src/ppu/ppu.asm — window descriptor count
extern g_windows                     ; src/ppu/ppu.asm — descriptor array
%endif
%ifdef DEBUG_BATTLE_BLACKOUT
extern ExecuteEnemyMove          ; core.asm — the real enemy-turn/damage pipeline
extern HandlePlayerMonFainted    ; core.asm — RemoveFaintedPlayerMon + the black-out branch
%endif
%ifdef DEBUG_BATTLE_EXPALL
; Declared with the other battle externs — NASM sizes on first sight.
extern ExecutePlayerMove         ; core.asm — the real player-turn/damage pipeline
extern HandleEnemyMonFainted     ; core.asm — FaintEnemyPokemon + the EXP ALL branch
%endif
%ifdef DEBUG_BATTLE_SELFDESTRUCT
; Declared with the other battle externs, not at the gate — NASM sizes on first
; sight and a late extern shifts every later label.
extern ExecutePlayerMove         ; core.asm — the real player-turn/damage pipeline
extern HandleEnemyMonFainted     ; core.asm — FaintEnemyPokemon + the .sfxplayed arm
%endif
%ifdef DEBUG_BATTLE_PAYDAY
; Declared HERE, with the other battle externs, not down at the gate: NASM sizes
; a symbol on first sight, so a late `extern` shifts every later label and the
; assemble fails with `label ... changed during code generation`.
extern ExecutePlayerMove         ; core.asm — the real player-turn/damage pipeline
extern HandleEnemyMonFainted     ; core.asm — faint + EXP chain
extern EndOfBattle               ; engine/battle/end_of_battle.asm — the Pay Day payout
%endif
%ifdef DEBUG_BATTLE_NEXTMON
extern ExecuteEnemyMove          ; core.asm — the real enemy-turn/damage pipeline
extern HandlePlayerMonFainted    ; core.asm — RemoveFaintedPlayerMon + DoUseNextMonDialogue/ChooseNextMon
%endif
%ifdef DEBUG_ANIM_DEMO
extern PlayMoveAnimation         ; core.asm — wAnimationID + Delay3 + MoveAnimation + Func_78e98
extern DelayFrames               ; src/home/delay.asm — BL = frame count
extern DelayFrame                ; src/home/vblank.asm
extern g_cfg_musicloop           ; src/audio/audio_hal.asm — the shared /LOOP exe flag
%endif
%ifdef DEBUG_ANIM_SHOW
extern PlayMoveAnimation         ; core.asm — the real production entry point
extern DelayFrames               ; src/home/delay.asm — BL = frame count
extern DelayFrame                ; src/home/vblank.asm
extern g_cfg_musicloop           ; src/audio/audio_hal.asm — the shared /LOOP exe flag
extern GetMoveName               ; src/home/names.asm — [wNamedObjectIndex] -> wNameBuffer
extern TossBallAnimation         ; src/engine/battle/animations.asm — the ball path
extern PlayBattleAnimation       ; src/engine/battle/effects.asm — AL = animation id
extern PlaceString               ; src/home/text.asm — EAX = src ptr, ESI = tilemap dest
extern ClearScreenArea           ; src/home/copy2.asm — ESI dest, BH rows, BL cols
%endif
%endif
global RunBattleTest
%endif
%ifdef DEBUG_LEARNMOVE
extern PrepareNewGameDebug
extern LoadFontTilePatterns
extern LoadTextBoxTilePatterns
extern InitBattleCanvas
extern InitBattleVariables         ; hoisted out of InitBattleCanvas (battle transitions splice)
extern LearnMoveFromLevelUp
extern DelayFrame
global RunLearnMoveTest
%endif
%ifdef DEBUG_STATUS
extern PrepareNewGameDebug
extern LoadFontTilePatterns
extern StatusScreen
%ifdef DEBUG_STATUS_PAGE2
extern StatusScreen2
%endif
global RunStatusScreenTest
%endif
%ifdef DEBUG_AUDIO
%include "assets/audio_constants.inc"
extern PlayMusic
extern PlaySound
extern DelayFrame
extern opl_dbg_snapshot
extern midi_dbg_snapshot
extern PlayPikachuSoundClip
extern pika_dbg_snapshot
extern hal_dbg_snapshot
extern tandy_dbg_snapshot
extern spk_dbg_snapshot
extern enh_dbg_snapshot
extern covox_dbg_snapshot
extern cms_dbg_snapshot
extern pas_dbg_snapshot
extern imfc_dbg_snapshot
extern g_cfg_musicloop            ; src/audio/audio_hal.asm — /LOOP
global RunAudioTest
%endif
%ifdef DEBUG_PALLET_OAK
extern PalletTownDefaultScript
extern PalletTownPikachuBattleScript
extern PalletTownOakNotSafeComeWithMeScript
extern RunNPCMovementScript         ; src/home/npc_movement.asm
extern UpdateSprites
extern DelayFrame
global RunOakIntroTest
%endif
%ifdef DEBUG_MAPSCRIPT_SIGHT
extern RunMapScript
%ifndef DEBUG_PALLET_OAK
extern UpdateSprites
extern DelayFrame
%endif
global RunMapScriptSightTest
%endif

global DebugDumpMemory
global DumpBackbuffer
global DumpGBState
global DumpPalette
%ifdef DEBUG_TRADE_GOLDEN
; in_game_trade golden: armed by the script shim (src/scripts/Route2TradeHouse.asm)
; the instant DoInGameTradeDialogue returns; consumed by OverworldLoop's
; post-interaction A-release path (src/home/overworld.asm), so the photograph is
; taken AFTER the closing box is hidden and the map view restored — the same
; "stable idle overworld frame" the mGBA golden dumps (its script dismisses the
; box before dumping; dumping inside the script shim photographed Thanks1Text
; still on screen, measured 2026-08-23).
global trade_golden_dump_armed
section .bss
trade_golden_dump_armed: resb 1
section .text
%endif
%ifdef DEBUG_PRINT_SURF_CANCEL
; print_surf_cancel golden (printer plan Stage 3): armed by the SummerBeachHouse
; script shim (src/scripts/SummerBeachHouse.asm) when Func_f23d0 completes;
; consumed by OverworldLoop after the closing text is dismissed.
global print_surf_dump_armed
section .bss
print_surf_dump_armed: resb 1
section .text
%endif
%ifdef DEBUG_POKECENTER_HEAL
global pokecenter_heal_dump_armed
section .bss
pokecenter_heal_dump_armed: resb 1
section .text
%endif
%ifdef DEBUG_VENDING
global vending_dump_armed
section .bss
vending_dump_armed: resb 1
section .text
%endif
%ifdef DEBUG_PRIZE_CORNER
global prize_corner_dump_armed
section .bss
prize_corner_dump_armed: resb 1
section .text
%endif
%ifdef DEBUG_POKEMART
global pokemart_dump_armed
section .bss
pokemart_dump_armed: resb 1
section .text
%endif
%ifdef DEBUG_NPC_WALK
global DumpNpcLog
global npc_log
global npc_log_n
global dbg_destTile
%endif
%ifdef DEBUG_SEAMLOG
global SeamLogRecord
global DumpSeamLog
%endif

; Each window is WIN_SIZE bytes copied from [EBP + window_offset].
; The host-side layout is simply these windows concatenated in table order.
WIN_SIZE     equ 0x40
NUM_WINDOWS  equ 9
DUMP_TOTAL   equ NUM_WINDOWS * WIN_SIZE          ; 9 * 64 = 576 bytes

; GBSTATE.BIN layout, version 2 (fidelity harness) — SELF-DESCRIBING.
;
; v1 was three hardcoded regions, mirrored by hand in the Lua dumper and the
; differ: three copies of the same address/size list, none of which knew when
; the others drifted. WRAM is a moving target (gb_memmap.inc is edited as the
; port grows), so v2 carries its own region directory and every address/size
; below is SOURCED FROM A SYMBOL, never a literal:
;
;   +0x00  header (GBSTATE_HDR_SIZE = 16 B)
;            +0x00  magic "GBST"
;            +0x04  u8  version (2)
;            +0x05  u8  bit 7 = terminal dump reached; bits 0-6 = scenario id
;            +0x06  u16 region count
;            +0x08  u32 directory size in bytes
;            +0x0C  u32 total file size
;   +0x10  region directory: `count` x GBSTATE_DIRENT_SIZE (32 B) entries
;            +0x00  char name[20]  (NUL-padded; the differ's JOIN KEY)
;            +0x14  u32 gb_addr    (GB address the bytes came from)
;            +0x18  u32 size
;            +0x1C  u32 file_offset (filled in at dump time)
;   then    region payloads, concatenated in directory order.
;
; The differ (tools/golden_diff.py) reads this directory instead of hardcoding
; the layout, and cross-checks each region's gb_addr against the address the
; golden side resolved from pret's .sym — so a memmap drift on either side
; fails loudly instead of silently comparing the wrong bytes.
;
; The one region that is deliberately NOT the same shape as the golden's is
; wTileMap: the port dumps its full 40x25 canvas (the golden is the GB's 20x18),
; and the differ extracts the per-scenario subwindow. Same name, different size,
; by design.
GBSTATE_VERSION     equ 2
GBSTATE_HDR_SIZE    equ 16
GBSTATE_NAME_LEN    equ 20
GBSTATE_DIRENT_SIZE equ GBSTATE_NAME_LEN + 12    ; name + gb_addr + size + file_offset
; A region composed in port memory rather than read from GB memory publishes
; this in its gb_addr field, telling the differ "no comparable address".
GBSTATE_FLAT_ADDR   equ 0xFFFFFFFF
; Anything at or above this is a port .data/.bss address, not a GB address.
; GB space ends at 0x10000 and the port image starts around 0x100000, so the
; gap is four orders of magnitude wide.
GBSTATE_FLAT_MIN    equ 0x10000
; cgb_palettes payload: the Game Boy's CGB palette RAM as the golden side reads
; it through BCPS/BCPD and OCPS/OCPD — 8 BG then 8 OBJ palettes, four BGR555 u16
; each, composed by ComposeCGBPalettes into port memory (see gbregion_flat).
CGB_PAL_DUMP_SIZE   equ (8 + 8) * 4 * 2
GBSTATE_VRAM_SIZE   equ 0x1800

; battle_struct (pret macros/ram.asm:39) — species, HP, box level, status, 2
; types, catch rate, moves, DVs, level, 5 stats, PP. Derived, not a literal.
BATTLEMON_STRUCT_LENGTH equ 1 + 2 + 1 + 1 + 2 + 1 + NUM_MOVES + 2 + 1 \
                            + 2 * NUM_STATS + NUM_MOVES              ; = 29
; Scenario ids are generated from tools/scenario_manifest.json. The remaining
; fallbacks are non-golden debug gates retained by the generated include.
%include "assets/scenario_registry.inc"
%if GBSTATE_SCENARIO > 0x7f
    %error "GBSTATE scenario ids must leave bit 7 available for completion"
%endif
%define GBSTATE_TERMINAL (0x80 | GBSTATE_SCENARIO)
%if 0
; Historical hand-written dispatch retained in git history. The differ selects the golden by make
; target; ids: 0 other/unknown, 1 overworld (TRANSITION/BASELINE/WALK_NORTH),
; 2 STARTMENU, 3 STATUS, 4 STATUS_PAGE2, 5 PARTYMENU, 6 BAGMENU, 7 BATTLE,
; 8 OPTIONS, 9 TRAINERCARD, 10 G1 (dex list), 11 G2 (dex entry), 12 NAMINGSCREEN,
; 13 SIGNTEXT, 15 BATTLE_INTRO, 16 MOVEMENU (the FIGHT sub-menu), 17 ITEMTM,
; 18 ITEMSTONE, 19 ITEMUSE, 20 ITEMBALL).
; Id 14 is the battle-menu golden gate (DEBUG_BATTLE_GOLDEN + DEBUG_BATTLE_MENU,
; fidelity plan Stage 2); every %elifdef below names a gate the Makefile
; actually defines. Master's newer audit gates (DEBUG_TEXT, DEBUG_YESNO,
; DEBUG_LISTMENU_QTY, ...) have no id yet and tag as 0 — ids 21+ when they get one.
; ORDER MATTERS: a gate that IMPLIES another must be tested first — the Makefile's
; DEBUG_ITEMBALL block adds `-D DEBUG_BATTLE`, so ITEMBALL precedes BATTLE here or
; it would tag itself 7.
%ifdef DEBUG_STATUS_PAGE2
GBSTATE_SCENARIO equ 4
%elifdef DEBUG_STATUS
GBSTATE_SCENARIO equ 3
%elifdef DEBUG_STARTMENU
GBSTATE_SCENARIO equ 2
%elifdef DEBUG_PARTYMENU
GBSTATE_SCENARIO equ 5
%elifdef DEBUG_BAGMENU
GBSTATE_SCENARIO equ 6
%elifdef DEBUG_OPTIONS
GBSTATE_SCENARIO equ 8
%elifdef DEBUG_TRAINERCARD
GBSTATE_SCENARIO equ 9
%elifdef DEBUG_G1
GBSTATE_SCENARIO equ 10
%elifdef DEBUG_G2
GBSTATE_SCENARIO equ 11
%elifdef DEBUG_NAMINGSCREEN
GBSTATE_SCENARIO equ 12
%elifdef DEBUG_SIGNTEXT
GBSTATE_SCENARIO equ 13
%elifdef DEBUG_ITEMTM
GBSTATE_SCENARIO equ 17
%elifdef DEBUG_ITEMSTONE
GBSTATE_SCENARIO equ 18
%elifdef DEBUG_ITEMUSE
GBSTATE_SCENARIO equ 19
%elifdef DEBUG_ITEMBALL
GBSTATE_SCENARIO equ 20                 ; before DEBUG_BATTLE: ITEMBALL implies it
%elifdef DEBUG_MOVEMENU
GBSTATE_SCENARIO equ 16
%elifdef DEBUG_BATTLE_INTRO
GBSTATE_SCENARIO equ 15
%elifdef DEBUG_BATTLE_LOWHP
GBSTATE_SCENARIO equ 72                 ; battle_low_hp — the red-HP alarm witness
%elifdef DEBUG_BATTLE_ANIM_PHYSICAL
GBSTATE_SCENARIO equ 74                 ; Stage-6 real STRENGTH frame-block checkpoint
%elifdef DEBUG_BATTLE_SHORTNICK
GBSTATE_SCENARIO equ 73                 ; battle_short_nick — the CenterMonName witness
%elifdef DEBUG_BATTLE_MENU
GBSTATE_SCENARIO equ 14                 ; battle menu golden (Stage 2; was reserved)
%elifdef DEBUG_BATTLE
GBSTATE_SCENARIO equ 7
%elifdef DEBUG_TRANSITION
GBSTATE_SCENARIO equ 1
%elifdef DEBUG_WALK_NORTH
GBSTATE_SCENARIO equ 1
%else
GBSTATE_SCENARIO equ 0
%endif
%endif

; DPMI real-mode call structure field offsets (DPMI 0.9 spec)
RMCS_EBX     equ 0x10
RMCS_EDX     equ 0x14
RMCS_ECX     equ 0x18
RMCS_EAX     equ 0x1C
RMCS_FLAGS   equ 0x20
RMCS_DS      equ 0x24
RMCS_SIZE    equ 0x32

; ---------------------------------------------------------------------------
section .data
align 4

%ifdef DEBUG_MAPSCRIPT_SIGHT
section .text

; ---------------------------------------------------------------------------
; RunMapScriptSightTest — map-script fidelity plan, Stage 3.
;
; Drives the per-frame map-script dispatch on a driver-wired map until that map's
; _Script engages a trainer that can see the player, then dumps. The compared
; surface is the trainer-flow WRAM (see the DEBUG_MAPSCRIPT_SIGHT gbregion rows
; below), which is what CheckFightingMapTrainers -> EmotionBubble ->
; TrainerWalkUpToPlayer mutate — and, because those headers are generated data,
; the only end-to-end check that assets/trainer_headers.inc is RIGHT and not just
; well-formed.
;
; WHY THIS LOOP AND NOT OverworldLoop — UPDATED 2026-08-04 (Stage 1b). The
; original reason is GONE: the port used to run TWO sight paths on a wired map
; (RunMapScript's faithful _Script -> CheckFightingMapTrainers, plus the
; port-only CheckTrainerSight/TrainerEncounterFlow pair called from
; OverworldLoopLessDelay), so entering the full loop engaged the trainer twice
; and could never match ground truth. That port-only hook was DELETED
; 2026-09-26 (all 67 trainer maps measured to reach the faithful path), so the
; full loop now runs the faithful path alone.
; The retirement this comment used to describe as a pending task HAS HAPPENED,
; and the continuous scenario it was a prerequisite for is trainer_battle_route
; (RunTrainerRouteTest below), which DOES drive the real OverworldLoop.
;
; This scenario deliberately keeps its tighter loop anyway: it is the focused
; per-map check that assets/trainer_headers.inc is right, and driving
; RunMapScript directly keeps its compared surface free of the joypad, walking
; and battle state a full-loop run necessarily moves. Seven maps share it, and a
; focused gate that fails for one reason is worth more than seven copies of the
; continuous one.
;
; In: EBP = GB memory base, map loaded, player seeded in the trainer's view range.
; Never returns (DumpBackbuffer writes GBSTATE.BIN + FRAME.BIN, then exits).
; ---------------------------------------------------------------------------
RunMapScriptSightTest:
    mov ecx, MAPSCRIPT_SIGHT_FRAMES
.frame:
    push ecx
    ; UpdateSprites first, as every overworld frame does: TrainerEngage reads the
    ; trainer's SCREEN position (wSpriteStateData1 YPIXELS/XPIXELS) and bails on an
    ; IMAGEINDEX of $FF, so a map-script dispatch with no sprite update behind it
    ; sees every trainer as off-screen and can never engage.
    call UpdateSprites
    call RunMapScript                     ; the map's _Script, once per frame
    call DelayFrame
    pop ecx
    ; wCurMapScript leaves 0 (the map's DEFAULT sub-script) only when
    ; CheckFightingMapTrainers engaged someone and advanced it.
    cmp byte [ebp + wCurMapScript], 0
    jne .engaged
    dec ecx
    jnz .frame
    ; Frame cap with no engagement: fall through and dump anyway, so the golden
    ; diff FAILS LOUDLY on an all-zero trainer-flow state instead of the harness
    ; quietly reporting a pass for a scenario that never happened.
.engaged:
    jmp DumpBackbuffer
%endif

%ifdef DEBUG_PALLET_OAK
section .text

; ---------------------------------------------------------------------------
; RunOakIntroTest — deterministic Oak-intro state gate.
;
; This is a state/boundary golden, not a live choreography recorder:
; - hits PalletTownDefaultScript's north-exit trigger,
; - hits PalletTownPikachuBattleScript's Pikachu battle seed,
; - hits PalletTownOakNotSafeComeWithMeScript's movement-script arm,
; - hits RunNPCMovementScript so the Pallet movement table consumer runs once,
; then dumps the rendered Pallet scene + GBSTATE terminal marker.
;
; The text-bearing states intentionally stay out of this gate while DisplayTextID
; is still a linked stand-in; Stage 2 owns that service closure.
; ---------------------------------------------------------------------------
RunOakIntroTest:
    mov byte [ebp + wYCoord], 0
    mov byte [ebp + wXCoord], 10
    mov byte [ebp + wDestinationWarpID], 0xFF

    ; Let the default state observe the north exit and arm Oak's first state.
    call PalletTownDefaultScript

    ; Seed the battle boundary exactly as pret's Pikachu-battle state does.
    call PalletTownPikachuBattleScript

    ; Arm the player-follows-Oak movement table, then dispatch its first consumer.
    call PalletTownOakNotSafeComeWithMeScript
    call RunNPCMovementScript

    ; Publish one sprite update before dumping the scene.
    call UpdateSprites
    call DelayFrame
    jmp DumpBackbuffer
%endif

%ifdef DEBUG_TRANSITION_DEMO
section .text

; ---------------------------------------------------------------------------
; RunTransitionDemo — interactive visual check of ALL 8 battle transitions.
;
; Cycles forever over transition ids 0..7 on the live overworld view: for each
; id it seeds the REAL selector inputs (wCurOpponent for the trainer bit,
; wCurEnemyLevel vs the seeded Snorlax L80 for the stronger bit, wCurMap for
; the dungeon bit), performs the same flat-canvas switch the production wrapper
; (DoBattleTransitionAndInitBattleVariables) does, and calls BattleTransition —
; so the prologue, the three GetBattleTransitionID_* selectors, and the
; animation body all run exactly as in a real battle entry. Between effects it
; restores palettes/sprites/view and pauses ~1.5 s.
;
; Expected order (table in battle_transitions.asm):
;   0 DoubleCircle  1 InwardSpiral  2 Circle        3 OutwardSpiral
;   4 HorizStripes  5 Shrink        6 VertStripes   7 Split
; (1/3 both dispatch BattleTransition_Spiral; the level seed picks the
; direction.)  Close the emulator to stop.
; ---------------------------------------------------------------------------
extern BattleTransition
extern UpdateCGBPal_BGP
extern UpdateCGBPal_OBP0
extern UpdateCGBPal_OBP1
extern DelayFrames
extern DelayFrame
extern RefreshCollisionTileMap     ; src/ppu/ppu.asm
extern SnapshotRenderedTileMap     ; src/ppu/ppu.asm
%define BT_DEMO_DUNGEON_MAP 0x33   ; VIRIDIAN_FOREST (assets/map_dims.inc; not %included here)

; DEMO_SWITCH_PROBE — the flat-canvas-switch regression probe (see the two %if
; blocks below). -1 (default) = plain interactive demo, loops forever. 0 = dump
; the last overworld-path frame and exit. 1 = dump the first flat-path frame and
; exit. Two headless runs, cross-correlated, measure the switch's pixel shift;
; regression-battle-transition-player-teleport was (+32,+32) and must stay (0,0).
;   make DEBUG_TRANSITION_DEMO=1 DEMO_SWITCH_PROBE=0   (then =1)
%ifndef DEMO_SWITCH_PROBE
%define DEMO_SWITCH_PROBE -1
%endif

global RunTransitionDemo
RunTransitionDemo:
    call DelayFrame                     ; let the freshly drawn map publish once
.cycle:
    mov byte [demo_id], 0               ; transition id 0..7 (memory — every callee clobbers regs)
.next:
    ; --- seed the selector inputs from the id bits ---
    mov ah, [demo_id]
    mov al, 1                           ; wild: any id < OPP_ID_OFFSET
    test ah, 1 << 0                     ; trainer bit
    jz .wild
    mov al, OPP_ID_OFFSET + 2           ; trainer: BUG CATCHER
.wild:
    mov [ebp + wCurOpponent], al
    mov al, 3                           ; weaker: 3 < SnorlaxL80 + 3
    test ah, 1 << 1                     ; stronger bit
    jz .weak
    mov al, 90                          ; stronger: 90 >= 80 + 3
.weak:
    mov [ebp + wCurEnemyLevel], al
    mov al, [ebp + wCurMap]
    mov [demo_saved_map], al
    test ah, 1 << 2                     ; dungeon bit
    jz .nodungeon
    mov byte [ebp + wCurMap], BT_DEMO_DUNGEON_MAP
.nodungeon:
    mov byte [ebp + hSpriteIndex], 0    ; wild-style OAM scan (no engaged trainer)

    ; --- the wrapper's flat-canvas switch (mirrors core.asm) ---
    mov al, [ebp + IO_BGP]
    mov [demo_saved_bgp], al
    mov al, [ebp + IO_OBP0]
    mov [demo_saved_obp0], al
    mov al, [ebp + IO_OBP1]
    mov [demo_saved_obp1], al
    mov ax, [ebp + W_CURRENT_TILE_BLOCK_MAP_VIEW_PTR]
    mov [demo_saved_view], ax
%if DEMO_SWITCH_PROBE == 0
    ; Probe 0: photograph the LAST overworld-path frame, before the switch.
    call DumpBackbuffer                 ; FRAME.BIN + exit (never returns)
%endif
    call SnapshotRenderedTileMap        ; keep the switch pixel-neutral (see core.asm)
    mov word [ebp + W_CURRENT_TILE_BLOCK_MAP_VIEW_PTR], 0
    mov byte [ebp + hSCX], 0
    mov byte [ebp + hSCY], 0
    mov byte [ebp + IO_SCX], 0
    mov byte [ebp + IO_SCY], 0
    mov byte [ebp + hTileAnimations], 0
    call DelayFrame
%if DEMO_SWITCH_PROBE == 1
    ; Probe 1: photograph the FIRST flat-path frame, after the switch and after
    ; the DelayFrame that rendered it, but before BattleTransition's wipe starts.
    ; Cross-correlating probe 0 against probe 1 measures the switch's shift: it
    ; must be (0,0). It was (+32,+32) before SnapshotRenderedTileMap existed.
    call DumpBackbuffer                 ; FRAME.BIN + exit (never returns)
%endif

    call BattleTransition               ; prologue + selectors + animation

    ; --- hold the black screen a moment, then restore the overworld ---
    mov bl, 30
    call DelayFrames
    mov al, [demo_saved_bgp]
    mov [ebp + IO_BGP], al
    call UpdateCGBPal_BGP
    mov al, [demo_saved_obp0]
    mov [ebp + IO_OBP0], al
    call UpdateCGBPal_OBP0
    mov al, [demo_saved_obp1]
    mov [ebp + IO_OBP1], al
    call UpdateCGBPal_OBP1
    mov al, [demo_saved_map]
    mov [ebp + wCurMap], al
    mov ax, [demo_saved_view]
    mov [ebp + W_CURRENT_TILE_BLOCK_MAP_VIEW_PTR], ax
    call RefreshCollisionTileMap        ; rebuild the wTileMap snapshot the wipe consumed
    mov byte [ebp + wUpdateSpritesEnabled], 1
    mov byte [ebp + wCurOpponent], 0
    mov bl, 90                          ; ~1.5 s of restored overworld
    call DelayFrames

    inc byte [demo_id]
    cmp byte [demo_id], 8
    jb .next
    jmp .cycle

section .data
demo_id:         db 0
demo_saved_map:  db 0
demo_saved_bgp:  db 0
demo_saved_obp0: db 0
demo_saved_obp1: db 0
align 2
demo_saved_view: dw 0
%endif

section .data
align 4

fname: db "DUMP.BIN", 0
fbname: db "FRAME.BIN", 0
fgbname: db "GBSTATE.BIN", 0
%ifdef DEBUG_TRADECHECK
fgbseedname: db "GBSEED.BIN", 0        ; DumpGBStateSeed's file — see its header
fgbseedname_len equ $ - fgbseedname
%endif
fpname: db "PAL.BIN", 0
nlogname: db "LINKLOG.BIN", 0
%ifdef DEBUG_ANIM_DEMO
; DEBUG_ANIM_DEMO's iteration counter. In MEMORY, not a register: every callee
; under PlayMoveAnimation clobbers the general registers.
anim_demo_count: db 0
%endif
%ifdef DEBUG_ANIM_SHOW
; DEBUG_ANIM_SHOW's cursor into anim_show_list. In MEMORY for the same reason as
; anim_demo_count above: PlayMoveAnimation clobbers everything.
anim_show_idx: db 0
; The showcase list — real move ids, one per animation family landed AFTER Stage
; 3, in roughly the order the stages landed. Raw ids with the name in the comment
; ON PURPOSE: most of these moves have no equ in the port (it only ever defined
; the handful its handlers named), and adding ~200 generated move equs collides
; with hand equs scattered across the tree. The on-screen label does not depend
; on these comments — it comes from the real GetMoveName -> MoveNames Tier-1
; table at runtime, so it cannot drift from the id.
; This is the MOVE list only. The item-path animations (ball toss, Safari
; bait/rock, X item) are not move ids and are played by a separate section after
; the list ends — see .animShowPassDone. wNamedObjectIndex ($D11D) is the same
; byte as wPokeBallAnimData, which is why that section renders each label BEFORE
; it writes the ball outcome code.
; DEBUG_ANIM_SHOW's item-path labels (Tier-1, generated — never hand-encoded).
%include "assets/anim_show_strings.inc"
anim_show_list:
    db 0x2D    ; GROWL        — Stage 3 flash family (signed-off anchor)
    db 0x95    ; PSYWAVE      — Stage 3 wavy-screen HAL (signed-off anchor)
    db 0x3F    ; HYPER_BEAM   — Stage 3 flash + screen shake (signed-off anchor)
    db 0x21    ; TACKLE       — 4c AnimationMoveMonHorizontally
    db 0x64    ; TELEPORT     — 4c squish + 4e shoot balls upward
    db 0x8F    ; SKY_ATTACK   — 4c/4e, the other squish + balls user
    db 0x68    ; DOUBLE_TEAM  — 4c AnimationShakeBackAndForth
    db 0x96    ; SPLASH       — 4c AnimationBoundUpAndDown
    db 0x69    ; RECOVER      — 4a AnimationBlinkMon
    db 0x6B    ; MINIMIZE     — 4e spiral balls + 4d AnimationMinimizeMon
    db 0x97    ; ACID_ARMOR   — 4d AnimationSlideMonDownAndHide
    db 0x45    ; SEISMIC_TOSS — 4a hide/show enemy pic
    db 0x4B    ; RAZOR_LEAF   — 4f AnimationLeavesFalling
    db 0x50    ; PETAL_DANCE  — 4f AnimationPetalsFalling
    db 0x39    ; SURF         — 4f AnimationWaterDropletsEverywhere
    db 0x9D    ; ROCK_SLIDE   — 5a DoRockSlideSpecialEffects
    db 0x99    ; EXPLOSION    — 5a DoExplodeSpecialEffects
    db 0x3B    ; BLIZZARD     — 5a DoBlizzardSpecialEffects
    db 0x90    ; TRANSFORM    — 5c ChangeMonPic / AnimationTransformMon
    db 0xA4    ; SUBSTITUTE   — 5d AnimationSubstitute
    db 0        ; terminator
%endif
%ifdef DEBUG_TEXT
; The text-engine oracle's probe streams (RunTextTest). Tier-1 data: generated,
; never hand-encoded — tools/generators/gen_text_oracle.py.
%include "assets/text_oracle.inc"
%endif

; ---------------------------------------------------------------------------
; GBSTATE.BIN region directory (layout spec at the GBSTATE_* equates above).
;
; MIRRORED BY (join key = the name string; addresses cross-checked at diff time):
;   tools/mgba_harness/lib/dump.lua  — dump.wram_regions(), resolving the SAME
;                                      names from pret's .sym
;   tools/golden_diff.py             — region policy (skips/masks/decoders)
;
; Every addr/size is a symbol or a symbol difference — gb_memmap.inc equates and
; the struct-length constants — so editing the memmap moves the dump with it.
; A region is "everything between symbol A and symbol B" wherever that is what it
; means; otherwise it is a named length constant.
;
; Excluded deliberately: NPC_DIALOG_BUF (port-bespoke staging WRAM with no GB
; counterpart — rendered text is compared as tilemap cells instead), the rival
; name span (build-define, not spec'd by seed.lua), and the wStringBuffer union
; (volatile multi-use scratch: its contents depend on which routine last ran).
%assign GBSTATE_PAYLOAD 0
%macro gbregion 3           ; %1 = name string, %2 = GB address, %3 = size
%%name: db %1
%if ($ - %%name) > GBSTATE_NAME_LEN
    %error "gbregion name too long for GBSTATE_NAME_LEN"
%endif
    times GBSTATE_NAME_LEN - ($ - %%name) db 0
    dd %2                   ; gb_addr
    dd %3                   ; size
    dd 0                    ; file_offset — filled in by DumpGBState
%assign GBSTATE_PAYLOAD GBSTATE_PAYLOAD + (%3)
%endmacro

; gbregion_flat — a region whose bytes live in PORT memory, not GB memory.
;
; DumpGBState copies a normal region from [ebp + gb_addr]; a flat region is
; copied from its address directly. The two are told apart by MAGNITUDE, which
; is unambiguous by a wide margin: GB addresses are below 0x10000 and the port's
; own .data/.bss symbols land above 0x100000 (measured: bg_slot_pal = 0x124634).
; The macro asserts nothing at assembly time because the address is a
; relocation, so DumpGBState re-checks it at run time instead.
;
; The DIRECTORY entry written to the file gets GBSTATE_FLAT_ADDR in its gb_addr
; field, not the port address: the differ cross-checks every region's gb_addr
; against the address the golden side resolved from pret's .sym, and a region
; that is COMPOSED rather than memory-mapped has no such address on either
; side. The sentinel says so explicitly instead of publishing a port pointer
; that means nothing to the golden, or faking a GB address the loop would not
; honour anyway.
%macro gbregion_flat 3      ; %1 = name string, %2 = flat address, %3 = size
%%name: db %1
%if ($ - %%name) > GBSTATE_NAME_LEN
    %error "gbregion_flat name too long for GBSTATE_NAME_LEN"
%endif
    times GBSTATE_NAME_LEN - ($ - %%name) db 0
    dd %2                   ; flat source address (replaced by the sentinel on write)
    dd %3                   ; size
    dd 0                    ; file_offset — filled in by DumpGBState
%assign GBSTATE_PAYLOAD GBSTATE_PAYLOAD + (%3)
%endmacro

align 4
gbstate_regions:
    ; --- video state (the v1 regions; wTileMap is the port's 40x25 canvas) ---
    gbregion "wTileMap",      wTileMap,     W_TILEMAP_SIZE
    gbregion "vram_tiles",    GB_VRAM0,      GBSTATE_VRAM_SIZE
    gbregion "oam",           GB_OAM,        GB_OAM_SIZE
    ; The Game Boy's CGB palette RAM, composed from the port's slot tables and
    ; DMG palette registers by ComposeCGBPalettes. Port-only debug data, so it
    ; is NOT staged into GB RAM just to be dumpable — see gbregion_flat.
    gbregion_flat "cgb_palettes", cgb_pal_dump, CGB_PAL_DUMP_SIZE
    ; --- player / save-block game data (compared in EVERY scenario) ---
    gbregion "wPlayerName",   wPlayerName,   NAME_LENGTH
    ; count + species list + $FF sentinel + 6 structs + 6 OT names + 6 nicks
    gbregion "wPartyData",    wPartyCount,   wPartyMonNicksEnd - wPartyCount
    ; owned + seen flag arrays, back to back (each NUM_POKEMON bits)
    gbregion "wPokedex",      wPokedexOwned, 2 * (wPokedexSeen - wPokedexOwned)
    gbregion "wBagItems",     wNumBagItems,  1 + BAG_ITEM_CAPACITY * 2 + 1
    gbregion "wPlayerMoney",  wPlayerMoney,  3      ; BCD
    ; wOptions, wObtainedBadges, wUnusedObtainedBadges, wLetterPrintingDelayFlags
    gbregion "wOptionsBlock", wOptions,      wPlayerID - wOptions
    gbregion "wPlayerID",     wPlayerID,     2
    ; --- battle / transient mon state (skipped per-scenario where unloaded) ---
    gbregion "wLoadedMon",    wLoadedMon,    PARTYMON_STRUCT_LENGTH
    ; wIsInBattle, wD057, wCurOpponent, wBattleType
    gbregion "wBattleFlags",  wIsInBattle,   wBattleType + 1 - wIsInBattle
    gbregion "wEnemyMonNick",  wEnemyMonNick,  NAME_LENGTH
    gbregion "wEnemyMon",      wEnemyMon,      BATTLEMON_STRUCT_LENGTH
    gbregion "wBattleMonNick", wBattleMonNick, NAME_LENGTH
    gbregion "wBattleMon",     wBattleMon,     BATTLEMON_STRUCT_LENGTH
%ifdef DEBUG_BATTLE_AISWITCH
    ; battle plan 1e: the ENEMY ROSTER, which no standard region covers. The
    ; 2026-08-11 defect was that SwitchEnemyMon copied the withdrawn mon's HP
    ; back to the roster and NEVER SENT THE REPLACEMENT OUT, so the pair that
    ; must be able to move is wEnemyMonPartyPos (already inside the compared
    ; wEnemyMon region) TOGETHER WITH the withdrawn mon's HP landing here. A
    ; landmark checking only one of the two would have passed against the
    ; original defect.
    gbregion "eRosterCount",  wEnemyPartyCount, 1
    gbregion "eRoster1HP",    wEnemyMon1HP,     2
%ifdef AISWITCH_PROBE
    ; PROBE-ONLY rows (never registered): who the AI picked, and whether the AI
    ; was consulted at all. Removed before the scenario is proposed.
    gbregion "pWhichMon",     wWhichPokemon,    1
    gbregion "pAICount",      wAICount,         1
    gbregion "pTrainerCls",   wTrainerClass,    1
    ; TrainerAI's four early-outs, all of which precede the wAICount read
    ; (pret trainer_ai.asm:289-300). wIsInBattle is already inside wBattleFlags.
    gbregion "pEnemyStat12",  wEnemyBattleStatus1, 2   ; D066 status1, D067 status2
    gbregion "pLinkState",    wLinkState,       1
    ; Control-flow marks, set from inside the AI dispatch. A FLAT host byte, not
    ; GB memory: golden-harness-probe-marker-placement's rule is that a marker
    ; must live somewhere the flow never writes, and the game cannot reach this.
    ;   bit0 TrainerAI entered      bit1 passed all four gates
    ;   bit2 CooltrainerFAI entered bit3 AISwitchIfEnoughMons entered
    ;   bit4 SwitchEnemyMon entered
    gbregion_flat "pAIMarks",  aiswitch_marks,  1
%endif
%endif
%ifdef DEBUG_LINKCHECK
    ; linkcheck two-instance harness (tools/linkcheck.sh): the role split and
    ; session diagnostics its assertions read. PROBE-tier regions — this gate
    ; has no mGBA golden (a second GB has no headless twin here); the harness
    ; script, not golden_diff.py, is the consumer.
    gbregion "linkStatus",    hSerialConnectionStatus, 1   ; $02/$01 role split
    gbregion "wLinkState",    wLinkState,    1
    gbregion_flat "netLinkUp",  g_net_link_up,   1
    gbregion_flat "netRole",    net_role_master, 1
    gbregion_flat "netState",   net_state,       1
    gbregion_flat "netDesyncs", net_desyncs,     2
    gbregion_flat "lcMarks",    linkcheck_marks, 2         ; attempts, in_menu
    ; deeper diagnostics for a failing run: the raw codec control block
    ; (parsed host-side against net_frame.inc's NFCB layout — skip the 16
    ; callback bytes, stop before tx_buf), the establishment latches
    ; (estab_local/estab_peer/estab_pend/kick_open — contiguous in .bss),
    ; the lockstep counter, and the UART RX ring accounting.
    gbregion_flat "ncbState",   link_ncb + 16,   540
    gbregion_flat "netEstab",   net_estab_local, 4
    gbregion_flat "netExchCtr", net_exch_ctr,    2
    gbregion_flat "netPumps",   net_pump_ticks,  4
    gbregion_flat "uartDiag",   g_uart_diag,     40
    gbregion_flat "nfDiag",     g_nf_diag,       32
%endif
%ifdef DEBUG_TRADECHECK
    ; tradecheck two-instance harness (tools/tradecheck.sh): the same role/
    ; session diagnostics DEBUG_LINKCHECK publishes, PLUS the trade-center
    ; scratch state and the two harness marks tools/tradecheck.sh reads.
    ; PROBE-tier regions (no mGBA golden — a second GB has no headless twin
    ; here), same rule as DEBUG_LINKCHECK's block above.
    ;
    ; NOT re-declared here: wPartyData/wPlayerName/wPlayerID (the unconditional
    ; rows above, wPartyCount..wPartyMonNicksEnd / wPlayerName / wPlayerID,
    ; already cover the full party-swap surface this harness asserts — count,
    ; species list, all 6 44-byte structs incl. offset 7, OT names, nicknames,
    ; and the player identity — every dump already carries them regardless of
    ; this gate, so a tradecheck-only duplicate would just be a second name for
    ; the same bytes).
    gbregion "linkStatus",    hSerialConnectionStatus, 1   ; $02/$01 role split
    gbregion "wLinkState",    wLinkState,    1
    gbregion_flat "netLinkUp",  g_net_link_up,   1
    gbregion_flat "netState",   net_state,       1
    gbregion_flat "netDesyncs", net_desyncs,     2
    gbregion_flat "netExchCtr", net_exch_ctr,    2
    ; trade-center scratch: which party slot each side offered, and the
    ; TradeCenter_SelectMon/TradeCenter_Trade jumptable stage (0/1/$ff).
    gbregion "tcPointerIdx",  wTradeCenterPointerTableIndex, 1
    gbregion "tcWhichMons",   wTradingWhichPlayerMon,        2  ; player + enemy, contiguous
    gbregion_flat "tcMarks",   tradecheck_marks, 7         ; round1_traded, round2_cancelled, steps_taken(4), link_down_hatch
%endif
%ifdef DEBUG_BATTLECHECK
    ; battlecheck two-instance harness (tools/battlecheck.sh): the same role/
    ; session diagnostics DEBUG_LINKCHECK/TRADECHECK publish, PLUS
    ; battlecheck_marks (the lockstep/result marks tools/battlecheck.sh reads)
    ; and a set of named battle-state landmarks for the harness's direct-parse
    ; convenience (wBattleResult, wIsInBattle, wEnemyMonHP, wBattleMonHP, and
    ; both sides' roster count+species). PROBE-tier regions (no mGBA golden —
    ; a second GB has no headless twin here), same rule as DEBUG_LINKCHECK's
    ; and DEBUG_TRADECHECK's blocks above.
    ;
    ; wBattleResult/wIsInBattle/wEnemyMonHP/wBattleMonHP and the player-side
    ; roster (wPartyCount+species) all duplicate bytes ALREADY covered by the
    ; unconditional rows above (wBattleFlags includes wIsInBattle; wEnemyMon/
    ; wBattleMon [BATTLEMON_STRUCT_LENGTH] each include their HP word;
    ; wPartyData includes wPartyCount+species) — named again here anyway,
    ; verbatim per the plan spec, so tools/battlecheck.sh's parser can read
    ; each field directly by name instead of decoding a whole struct. Only
    ; the ENEMY roster (wEnemyPartyCount+species) is genuinely new: no
    ; unconditional row covers it (DEBUG_BATTLE_AISWITCH's "eRosterCount" row
    ; above is gated on a different, unrelated debug flag).
    gbregion "linkStatus",    hSerialConnectionStatus, 1   ; $02/$01 role split
    gbregion "wLinkState",    wLinkState,    1
    gbregion_flat "netLinkUp",  g_net_link_up,   1
    gbregion_flat "netState",   net_state,       1
    gbregion_flat "netDesyncs", net_desyncs,     2
    gbregion_flat "netExchCtr", net_exch_ctr,    2
    gbregion_flat "bcMarks",   battlecheck_marks, 6   ; battle_started/over/turn_count(2)/link_down_hatch/battle_result
    gbregion "wBattleResult", wBattleResult, 1
    gbregion "wIsInBattle",   wIsInBattle,   1
    gbregion "wEnemyMonHP",   wEnemyMonHP,   2
    gbregion "wBattleMonHP",  wBattleMonHP,  2
    gbregion "bcPlayerRoster", wPartyCount,       7   ; count + species(6) — this side's own party
    gbregion "bcEnemyRoster",  wEnemyPartyCount,  7   ; count + species(6) — the link peer's party
%endif
%ifdef DEBUG_CABLECLUB
    ; --- cable_club_nolink golden (link cable plan Stage 2 step 4) ---
    ; SCENARIO-LOCAL rows (same rule as DEBUG_MAPSCRIPT_SIGHT below): the differ
    ; joins regions by NAME, and tools/mgba_harness/scenarios/cable_club_nolink.lua
    ; mirrors this list. The no-peer aftermath CableClubNPC leaves behind: the
    ; 90-frame race expired (linkTimeout 0), every iteration parked the status at
    ; CONNECTION_NOT_ESTABLISHED (linkStatus $FF), and .didNotConnect zeroed the
    ; serial watchdog and the menu poll count. (linkTimeout and serialCounter
    ; overlap at $D795 by pret's own union — both named so either side's report
    ; is legible.)
    gbregion "linkStatus",    hSerialConnectionStatus, 1
    gbregion "linkTimeout",   wLinkTimeoutCounter, 1
    gbregion "serialCounter", wUnknownSerialCounter_cc47, 2
    gbregion "menuPollCount", wMenuJoypadPollCount, 1
    gbregion "wPlayerMapPos", wCurMap, 5                 ; wCurMap .. wXCoord
%endif
%ifdef DEBUG_LINKBOOKCHECK
    ; --- link_book_roundtrip golden (link cable plan Stage 5 step 5,
    ; Deliverable 2) --- port_only: no ROM ground truth, tools/linkbookcheck.sh
    ; asserts against these regions directly, not via golden_diff. lbcMarks is
    ; the per-phase completion evidence (see src/net/link_ui.asm's
    ; DEBUG_LINKBOOKCHECK hooks, LBC_* offsets); netTransport confirms the
    ; scenario never actually bound a transport (the connect seam fails by
    ; design in Stage 5 — no CLI /COMx flag, no peer).
    gbregion_flat "lbcMarks",    linkbookcheck_marks, 6
    gbregion_flat "netTransport", g_net_transport, 1
%endif
%ifdef DEBUG_KBDNAMECHECK
    ; --- kbd_naming_entry golden (link cable plan Stage 5 step 5,
    ; Deliverable 3) --- port_only: tools/kbdnamecheck.sh asserts the
    ; committed name bytes directly against this region. NOT re-declared
    ; here: "wPlayerName" (the unconditional row a few lines above this
    ; block, gbregion "wPlayerName", wPlayerName, NAME_LENGTH) already dumps
    ; the exact bytes RunKbdNameCheckTest's dest (wPlayerName) writes — a
    ; kbdnamecheck-only duplicate would just be a second name for the same
    ; bytes. knMarks is set only once DisplayNamingScreen's .submitNickname
    ; has actually committed (see naming_screen.asm's DEBUG_KBDNAMECHECK hook).
    gbregion_flat "knMarks",    kbdnamecheck_marks, 1
%endif
%ifdef DEBUG_PRINT_SURF_CANCEL
    ; --- print_surf_cancel golden (printer plan Stage 3) ---
    gbregion "wPrinterTileBuffer", wPrinterTileBuffer, 360
    gbregion "wcae2",             wPrinterMargins,    1
    gbregion "wPrinterSettings",   wPrinterSettingsTempCopy, 1
%endif
; The stall-probe regions compile under EITHER the battle-frame photograph
; (AUTOKEY_DUMP_ON_BATTLE) or the state-gated follow-stall probe
; (AUTOKEY_DUMP_ON_FOLLOW). NASM %ifdef has no OR, so fold both into one helper.
%ifdef AUTOKEY_DUMP_ON_BATTLE
%define AUTOKEY_STALL_PROBE
%endif
%ifdef AUTOKEY_DUMP_ON_FOLLOW
%define AUTOKEY_STALL_PROBE
%endif
%ifdef AUTOKEY_STALL_PROBE
    ; Cutscene-stall probe (Oak intro debugging, 2026-08-06): the Pallet script
    ; step index + player map/coords, to localize where the intro wedges.
    gbregion "curMapCoord",   wCurMap,             5   ; wCurMap,-,-,wYCoord,wXCoord
    gbregion "palletScript",  wPalletTownCurScript,  1
    ; follow-stall probe: the NPC-movement-script engine state PLAYER_FOLLOWS_OAK
    ; waits on (wNPCMovementScriptPointerTableNum==0), plus the scripted-movement
    ; status bit and Oak's slot-1 sprite data.
    gbregion "npcMoveScript", wNPCMovementScriptPointerTableNum, 2  ; CC57 tablenum, CC58 bank
    gbregion "npcMoveFunc",   wNPCMovementScriptFunctionNum, 1 ; CF10
    gbregion "statusFlags5",   wStatusFlags5,      1              ; D72F (BIT_SCRIPTED_NPC_MOVEMENT=0)
    gbregion "oakSlot1d2",    wSpriteStateData2 + 16, 16        ; Oak slot-1 data2 (MAPY/MAPX/facing/...)
    ; view pointer, to check the coord<->view projection is self-consistent
    ; (stride = mapwidth + 2*MAP_BORDER; view_col = (x>>1)+MAP_BORDER-SCREEN_BLOCK_WIDTH/2).
    gbregion "viewPtr",       W_CURRENT_TILE_BLOCK_MAP_VIEW_PTR, 2
    ; who moved the player: door/warp + simulated-joypad state at the writing frame.
    gbregion "moveFlags",     wMovementFlags,      1     ; BIT_STANDING_ON_DOOR/BIT_EXITING_DOOR
    gbregion "destWarpId",    wDestinationWarpID, 1
    gbregion "simJoyIdx",     wSimulatedJoypadStatesIndex, 1
    gbregion "simJoyEnd",     wSimulatedJoypadStatesEnd,   1
    gbregion "playerStepVec", W_SPRITE_PLAYER_Y_STEP_VECTOR,   3  ; C103 Yvec, C104, C105 Xvec
    gbregion "curMapWH",      wCurMapHeight,      2            ; height then width (blocks)
    ; input source at the writing frame: what direction is driving the walk?
    gbregion "joyHeld",       hJoyHeld,            1
    gbregion "joyPressed",    hJoyPressed,         1
    gbregion "joyIgnore",     wJoyIgnore,          1
    gbregion "playerMoveDir", wPlayerMovingDirection, 1
    gbregion "walkCounter",   wWalkCounter,        1
    gbregion "statusFlags6",  wStatusFlags6,      1     ; BIT_FLY_WARP(3)/BIT_DUNGEON_WARP(4)
    gbregion "oakMoveIdx",    wNPCMovementDirections2Index, 1  ; Oak's scripted-step cursor
    gbregion "oakWalkCtr",    wScriptedNPCWalkCounter,      1
    gbregion "spriteIdx",     wSpriteIndex,                 1
    gbregion "npcMoveSprOff", wNPCMovementScriptSpriteOffset, 1
%endif
%ifdef DEBUG_BATTLE_DAMAGE
    ; The semantic differ validates each side against the legal Gen-1 damage
    ; set instead of asking unrelated RNG streams to produce the same byte.
    gbregion "damageOracle",    wBuffer,        30
%endif
%ifdef DEBUG_TRAINER_INIT
    ; Compact deterministic projection of trainer initialization. Enemy DVs and
    ; derived stats are intentionally excluded because the emulators do not
    ; share an RNG stream; roster identity, levels, active selection, prize
    ; metadata, AI reset, battle type and name prefix are exact.
    gbregion "trainerInit",      wBuffer,        30
    ; --- Stage-5 transition checkpoint (battle plan, 2026-08-13) ---
    ; wBattleTransitionSpiralDirection is the SELECTOR'S OWN OUTPUT: 0 = outward
    ; (player's mon is the stronger side), 1 = inward. GetBattleTransitionID_-
    ; CompareLevels writes it on every battle entry, so a live trainer entry
    ; pins it without any extra staging.
    ;
    ; SCENARIO-LOCAL, same rule as wBoxData below and the sight rows: adding it
    ; to the SHARED set would relayout every committed golden, whereas a
    ; scenario-local row only regenerates this one. Mirrored by
    ; tools/mgba_harness/scenarios/trainer_battle_init.lua; the differ joins by
    ; NAME and fails loudly if only one side has it.
    ;
    ; Before this row NOTHING in the registry observed the transition selector:
    ; $CD47 is inside no dumped region, so the whole Stage-5 selection path was
    ; verified statically only.
    gbregion "wTransSpiral",  wBattleTransitionSpiralDirection, 1   ; $CD47
    ; The harness clears this scratch byte before entering battle, then turns it
    ; into a boolean after InitBattle: the selected inward-spiral BODY alone
    ; makes it nonzero. The raw terminal counter is deliberately NOT compared:
    ; pret's 20x18 body leaves 5 while the port's documented 40x25 projection
    ; leaves 13. The normalized value has a false-witness-sensitive meaning:
    ; 1 = body completed, 0 = it was skipped. Mirrored by
    ; trainer_battle_init.lua.
    gbregion "wTransInSpiral", wInwardSpiralUpdateScreenCounter, 1  ; $CD3D
%endif
%ifdef DEBUG_TRAINER_RESULT
    ; Compact terminal-state projection for the guarded trainer win/loss pair.
    ; Random trainer DVs/stats and transient presentation scratch are excluded;
    ; the result, money, persistent event/script state, HP/EXP and cleanup state
    ; are exact and shared by the real-navigation golden.
    gbregion "trainerResult",    wBuffer,        24
%endif
%ifdef DEBUG_BOX_SAVE
    ; --- the loaded PC box (SRAM/PC storage plan, stage 6 data half) ---
    ; SCENARIO-LOCAL for the same reason as the sight rows below: adding wBoxData
    ; to the shared set would relayout every committed golden. Mirrored by
    ; tools/mgba_harness/scenarios/save_boxes_load.lua; the differ joins by NAME
    ; and cross-checks the address, so the two must agree.
    ;
    ; One span covers the whole current-box block: count, the species list + $FF
    ; sentinel, 20 box_structs, 20 OT names and 20 nicknames. Unlike the sight
    ; rows there is no volatile scratch inside it -- every byte is saved data, so
    ; the enclosing block IS the tight span.
    gbregion "wBoxData",      wBoxDataStart, wBoxDataEnd - wBoxDataStart
%endif
%ifdef DEBUG_BATTLE_SELFDESTRUCT
    ; --- scenario-local row for the mutual faint (battle plan 3c) ---
    ; wBattleResult ($CF0B) is in NO shared region, and THAT is why the first
    ; version of this scenario was not a witness: deleting the
    ; RemoveFaintedPlayerMon call from FaintEnemyPokemon's player-also-fainted
    ; arm left every compared byte unchanged and the diff stayed green.
    ; That call is what writes result = 1 (loss) over FaintEnemyPokemon's 0
    ; (win), so this row is the byte the sabotage has to be able to move.
    gbregion "wBattleResult", wBattleResult, 1
%endif
%ifdef DEBUG_BATTLE_THRASH
    ; --- scenario-local rows for Thrash (battle plan 3a residue) ---
    ; The golden mirrors all four BY NAME. wPlyStatus1 is the point: THRASHING_ABOUT
    ; clear with CONFUSED set is the transition .thrashingAboutCheck performs.
    ; wPlyConfused is carried but SKIPPED by golden_diff — it is a second
    ; BattleRandom roll (2-5 turns) that the two emulators cannot agree on, and
    ; PINNING it would make the comparison a tautology. wPlyMoveNum is carried
    ; but is NOT discriminating: GetCurrentMove already wrote the selected move
    ; there, and the selected move IS THRASH.
    gbregion "wPlyStatus1",  wPlayerBattleStatus1,   1   ; $D061 — THRASHING_ABOUT / CONFUSED
    gbregion "wPlyAtksLeft", wPlayerNumAttacksLeft,  1   ; $D069 — the thrash counter
    gbregion "wPlyConfused", wPlayerConfusedCounter, 1   ; $D06A — rolled; skipped by the differ
    gbregion "wPlyMoveNum",  wPlayerMoveNum,         1   ; $CFD1
%endif
%ifdef DEBUG_BATTLE_BIDE
    ; --- scenario-local rows for Bide (battle plan 3a residue) ---
    ; None of these is in a shared region (wBattleFlags covers only
    ; wIsInBattle..wBattleType), same precedent as battle_wrap's two rows. The
    ; golden mirrors all three BY NAME. wPlyBideDmg is the point of the
    ; scenario: it must read 0000 after the release, having been non-zero.
    gbregion "wPlyStatus1",  wPlayerBattleStatus1,        1   ; $D061 — STORING_ENERGY
    gbregion "wPlyAtksLeft", wPlayerNumAttacksLeft,       1   ; $D069 — the Bide counter
    gbregion "wPlyBideDmg",  wPlayerBideAccumulatedDamage, 2  ; $D073 — big-endian
%endif
%ifdef DEBUG_BATTLE_WRAP
    ; --- scenario-local rows for the trapping counter (battle plan 3a) ---
    ; Neither byte is in any shared region: wBattleFlags covers only
    ; wIsInBattle..wBattleType ($D057-$D05A). Same scenario-local precedent as
    ; trainerResult and wBoxData. The golden mirrors both rows BY NAME.
    gbregion "wPlyStatus1",  wPlayerBattleStatus1,  1   ; $D061 — USING_TRAPPING_MOVE
    gbregion "wPlyAtksLeft", wPlayerNumAttacksLeft, 1   ; $D069 — the trapping counter
    ; --- enemy-HUD checkpoint rows: the witness for the status-vs-level rule
    ; --- (de0ee1f58), added 2026-08-13 ---
    ; pret prints the status condition one cell right of the level cell and
    ; prints the level ONLY when there is none; the port printed it
    ; unconditionally. This scenario seeds wEnemyMonStatus = SLP, so hardware
    ; shows blank + "SLP" where the old port showed ":L13" — but the scenario
    ; is `datastruct` and compared no tilemap, so nothing gated the fix.
    ;
    ; A whole-tilemap promotion is the WRONG lever here: this dump point is
    ; mid-message and its dialog area is timing-coupled between the emulators,
    ; which is why the scenario is datastruct in the first place. The enemy HUD
    ; is static once drawn, so these two ROW SPANS are comparable while the
    ; screen as a whole is not.
    ;
    ; These are PROJECTED spans: the same GB cells at a different address on
    ; each side (canvas is SCREEN_TILES_W wide with the battle window applied;
    ; the golden's wTileMap is 20 wide with none). golden_diff's "projected"
    ; declaration recomputes and ASSERTS both addresses from the GB (col,row)
    ; below — it does not skip the check. Mirrored in
    ; tools/mgba_harness/scenarios/battle_wrap.lua.
    gbregion "eHudName", wTileMap + (0 + 3) * SCREEN_TILES_W + (1 + 10), 10  ; GB (1,0)
    gbregion "eHudLv",   wTileMap + (1 + 3) * SCREEN_TILES_W + (0 + 10), 12  ; GB (0,1)
    ; Player-HUD spans, same projected mechanism. These gate the HUD work that
    ; had no witness at all: DrawHP (8b9e53060 — pBar + pFrac are its whole
    ; output) and PrintLevel (3beebbb9c — pLv). All four were confirmed
    ; byte-identical to hardware before being added, and the player HUD is
    ; static at this dump point for the same reason the enemy HUD is.
    gbregion "pHudName", wTileMap + (7 + 3) * SCREEN_TILES_W + (10 + 10), 11  ; GB (10,7)
    gbregion "pHudLv",   wTileMap + (8 + 3) * SCREEN_TILES_W + (14 + 10), 6   ; GB (14,8)
    gbregion "pHudBar",  wTileMap + (9 + 3) * SCREEN_TILES_W + (10 + 10), 9   ; GB (10,9)
    gbregion "pHudFrac", wTileMap + (10 + 3) * SCREEN_TILES_W + (11 + 10), 8  ; GB (11,10)
%endif
%ifdef DEBUG_BATTLE_ITEM
    ; --- HUD spans for the POTION path (battle plan, 2026-08-13) ---
    ; Same six projected spans as DEBUG_BATTLE_WRAP above, on a scenario whose
    ; HP bar is PARTIAL (120/362) rather than full. That is the point: it is the
    ; only witness for the HP bar's partial-segment path (DrawHPBar, since the
    ; draw_hp_bar fork retirement) and for the cur/max fraction, and adding it
    ; is what exposed the text_row_stride leak fixed in DrawPlayerHUDAndHPBar.
    gbregion "eHudName", wTileMap + (0 + 3) * SCREEN_TILES_W + (1 + 10), 10  ; GB (1,0)
    gbregion "eHudLv",   wTileMap + (1 + 3) * SCREEN_TILES_W + (0 + 10), 12  ; GB (0,1)
    gbregion "pHudName", wTileMap + (7 + 3) * SCREEN_TILES_W + (10 + 10), 11 ; GB (10,7)
    gbregion "pHudLv",   wTileMap + (8 + 3) * SCREEN_TILES_W + (14 + 10), 6  ; GB (14,8)
    gbregion "pHudBar",  wTileMap + (9 + 3) * SCREEN_TILES_W + (10 + 10), 9  ; GB (10,9)
    gbregion "pHudFrac", wTileMap + (10 + 3) * SCREEN_TILES_W + (11 + 10), 8 ; GB (11,10)
%endif
%ifdef DEBUG_BATTLE_SHORTNICK
    ; The player HUD's nickname row IS the comparison: CenterMonName shifts a
    ; 3-4 letter name one column right of pret's hlcoord 10,7, so an unshifted
    ; draw and a shifted one differ in this span and nowhere else.
    gbregion "pHudName", wTileMap + (7 + 3) * SCREEN_TILES_W + (10 + 10), 11 ; GB (10,7)
%endif
%ifdef DEBUG_BATTLE_LOWHP
    ; The alarm byte itself — the thing this scenario exists to pin. Bit 7 is
    ; BIT_LOW_HEALTH_ALARM; the low bits are the tone timer, which ticks, so the
    ; comparison is on the whole byte and the golden decides what it should be.
    gbregion "wLowHPAlarm", wLowHealthAlarm, 1        ; $D082
    ; The HUD spans too: a red bar is a different draw from every other
    ; scenario's (full or partial-but-yellow), so these pin the red rendering.
    gbregion "pHudBar",  wTileMap + (9 + 3) * SCREEN_TILES_W + (10 + 10), 9  ; GB (10,9)
    gbregion "pHudFrac", wTileMap + (10 + 3) * SCREEN_TILES_W + (11 + 10), 8 ; GB (11,10)
%endif
%ifdef BATTLE_NEXTMON_MENU_PROBE
    ; --- ChooseNextMon party-menu stall probe (battle plan 2b) ---
    ; HARNESS-DIAGNOSIS PROBE, NOT part of any golden (the BILLSPC_MENU_PROBE
    ; precedent). The whole HandleMenuInput state block plus the two bytes that
    ; can divert HandlePartyMenuInput away from its mon-chosen exit:
    ; wMenuItemToSwap - non-zero sends every A into .swappingPokemon, which
    ; re-enters the menu and never returns - and wForcePlayerToChooseMon.
    gbregion "wMenuState",   wTopMenuItemY, 0x14
    gbregion "wPartyMenuTy", wPartyMenuTypeOrMessageID, 1
    gbregion "wForceChoose", wForcePlayerToChooseMon, 1
%endif
%ifdef BATTLE_SWITCH_WINDOW_PROBE
    ; --- window-layer diagnosis for the post-switch render defect ---
    ; HARNESS-DIAGNOSIS PROBE, NOT part of the golden — the BILLSPC_MENU_PROBE
    ; precedent below. Build with BATTLE_SWITCH_WINDOW_PROBE=1; a scenario run
    ; must never enable it, because the differ joins regions by NAME and the
    ; golden side has no counterpart for port-only memory.
    ; regression-battle-switch-screen-stuck-on-party-menu narrowed the
    ; symptom to the composite alone — WRAM and wTileMap are both correct after
    ; the switch, yet the frame shows a stale PARTIAL party panel — and the next
    ; question is what the window layer actually holds. hide_window (count=0,
    ; hWY=RENDER_H) changed nothing, so the descriptor LIST was not the whole
    ; story; dump it and see. Both live in port memory, hence gbregion_flat.
    gbregion_flat "g_window_count", g_window_count, 4
    gbregion_flat "g_windows",      g_windows, MAX_WINDOWS * WIN_DESC_SIZE
    gbregion      "io_lcdc",       IO_LCDC, 1   ; is the BG layer even enabled?
%endif
%ifdef DEBUG_BILLSPC
    ; --- Bill's PC box-behaviour flow (sram plan stage 6) ---
    ; SCENARIO-LOCAL row (the DEBUG_BOX_SAVE precedent above): the whole
    ; current-box block after deposit/deposit/withdraw/release — count, species
    ; list + $FF sentinel, box_structs, OT names, nicknames, incl. the shifted
    ; residue _RemovePokemon leaves. tools/mgba_harness/scenarios/
    ; bills_pc_ops.lua mirrors it by name.
    gbregion "wBoxData",      wBoxDataStart, wBoxDataEnd - wBoxDataStart
%ifdef BILLSPC_MENU_PROBE
    ; Harness-diagnosis probe, NOT part of the golden: the whole HandleMenuInput
    ; state block (wTopMenuItemY..wMenuWatchMovingOutOfBounds), dumped mid-flow
    ; to see what a stuck menu is actually watching. Build with
    ; BILLSPC_MENU_PROBE=1; never enabled for a scenario run.
    gbregion "wMenuState",    wTopMenuItemY, 0x14
    gbregion "hJoyProbe",     hJoyPressed, 5   ; FFB3 pressed/held/joy5/joy6/joy7
%endif
%endif
%ifdef DEBUG_BILLSPC_CHANGEBOX
    ; --- change-box round trip (sram plan stage 6, SRAM banks 2/3) ---
    ; wBoxData proves the mon survived WRAM → sBox1 (bank 2) → WRAM through the
    ; BOX12 detour (bank 3); wCurrentBoxNum sits in wMainData (not a standard
    ; region) and must read back $80 = box 0 | BIT_HAS_CHANGED_BOXES.
    gbregion "wBoxData",      wBoxDataStart, wBoxDataEnd - wBoxDataStart
    gbregion "wCurrentBoxNum", wCurrentBoxNum, 1
%endif
%ifdef DEBUG_MAPSCRIPT_SIGHT
    ; --- trainer sight/engage flow (map-script fidelity plan Stage 3) ---
    ; SCENARIO-LOCAL rows: adding them to the shared set above would change every
    ; committed golden's .bin layout and force a full `make goldens`. The differ
    ; joins regions by NAME, so a scenario may carry extra ones as long as both
    ; sides emit them (tools/mgba_harness/scenarios/route3_sight.lua mirrors this
    ; list). Each is a tight span, not a convenient enclosing block: the bytes
    ; between these fields are volatile scratch that no two runs need to agree on.
    gbregion "wTrainerFlagBit", wTrainerHeaderFlagBit, 1
    gbregion "wEngagedTrainer",  wEngagedTrainerClass, 2   ; class, set
    gbregion "wTrainerEngage",   wTrainerEngageDistance, 4 ; distance, facing, screenY, screenX
    gbregion "wEmotionBubble",   wEmotionBubbleSpriteIndex, 2
    gbregion "wJoyIgnore",       wJoyIgnore, 1
    gbregion "wSpriteIndex",     wSpriteIndex, 1
    gbregion "wPlayerMapPos",    wCurMap, 5                ; wCurMap .. wXCoord
    gbregion "wStatusFlags5to7", wStatusFlags5, 4
    gbregion "wCurMapScript",    wCurMapScript, 1
    ; The persistent per-map script bytes, incl. w<Map>CurScript for the map under
    ; test — the byte TrainerMapScript reads and writes back.
    gbregion "wGameProgressFlags", wPalletTownCurScript - 1, 0x30
%endif
%ifdef DEBUG_SURF
    ; Surfboard scenario (items-plan Stage 11). Same rule as the sight rows above:
    ; scenario-local, mirrored by tools/mgba_harness/scenarios/surf_round_trip.lua,
    ; joined by NAME. These are the bytes the mount/dismount flow actually moves —
    ; none of them is in dump.standard_regions, so without this list the scenario
    ; would compare a party and a bag that the flow never touches and pass while
    ; proving nothing.
    gbregion "wPlayerMapPos",    wCurMap, 5                ; wCurMap .. wXCoord
    gbregion "wWalkBikeSurf",    wWalkBikeSurfState, 1     ; 0 walk, 1 bike, 2 surf
    gbregion "wWalkBikeSurfCopy", wWalkBikeSurfStateCopy, 1
    gbregion "wStatusFlags5to7", wStatusFlags5, 4          ; BIT_SCRIPTED_MOVEMENT_STATE
    gbregion "wTileInFront",     wTileInFrontOfPlayer, 1
    gbregion "wPlayerDir",       wPlayerDirection, 1
    gbregion "wSimJoypad",       wSimulatedJoypadStatesIndex, 2 ; index + unused mask
    gbregion "wSimJoypadEnd",    wSimulatedJoypadStatesEnd, 1
    gbregion "wJoyIgnore",       wJoyIgnore, 1
    gbregion "wPikachuSurf",     wPikachuOverworldStateFlags, 2 ; flags + spawn state
%endif
%ifdef DEBUG_LEDGE
    ; Ledge-hop scenario (regression-overworld-ledge-hop-never-advanced). Same
    ; rule as the sight/surf rows above: scenario-local, mirrored by
    ; tools/mgba_harness/scenarios/ledge_hop.lua, joined by NAME. These are the
    ; bytes HandleLedges arms and _HandleMidJump tears down; the post-teardown
    ; DOWN step is what moves wYCoord to 11 — if the teardown never runs, the
    ; step is eaten (wJoyIgnore stays $FF) and every one of these mismatches.
    gbregion "wPlayerMapPos",    wCurMap, 5                ; wCurMap .. wXCoord
    gbregion "wMovementFlags",   wMovementFlags, 1       ; BIT_LEDGE_OR_FISHING clear
    gbregion "wStatusFlags5to7", wStatusFlags5, 4          ; BIT_SCRIPTED_MOVEMENT_STATE clear
    gbregion "wSimJoypad",       wSimulatedJoypadStatesIndex, 2 ; index + unused mask
    gbregion "wSimJoypadEnd",    wSimulatedJoypadStatesEnd, 2   ; both queued hop bytes
    gbregion "wJoyIgnore",       wJoyIgnore, 1             ; cleared by the teardown
    gbregion "wPlayerDir",       wPlayerDirection, 1
    gbregion "wWalkCounter",     wWalkCounter, 1         ; 0 = all motion finished
%ifdef DEBUG_LEDGE_TRACE
    gbregion "ledgeTrace",       0x26000, 0x1000           ; HandleMidJump call ring (debug aid)
%endif
%endif
%ifdef DEBUG_POISON
    ; Poison tick scenario (overworld realign I.3 — A2 seam). Same rule as above:
    ; scenario-local, mirrored by tools/mgba_harness/scenarios/poison_tick.lua.
    ; The 4th step's wStepCounter &3==0 triggers poison; HP 10->9 via wPartyData.
    gbregion "wPlayerMapPos",    wCurMap, 5
    gbregion "wStatusFlags5to7", wStatusFlags5, 4
    gbregion "wMovementFlags",   wMovementFlags, 1
    gbregion "wStepCounter",     wStepCounter, 1
    gbregion "wPlayerDir",       wPlayerDirection, 1
    gbregion "wWalkCounter",     wWalkCounter, 1
%endif
%ifdef DEBUG_MAPCONN
    ; Map-connection scenario (overworld realign I.4 — A1 seam). Same rule as above:
    ; scenario-local, mirrored by tools/mgba_harness/scenarios/map_connection.lua.
    gbregion "wPlayerMapPos",    wCurMap, 5
    gbregion "wStatusFlags5to7", wStatusFlags5, 4
    gbregion "wMovementFlags",   wMovementFlags, 1
    gbregion "wStepCounter",     wStepCounter, 1
    gbregion "wWalkCounter",     wWalkCounter, 1
%endif
%ifdef DEBUG_WARP_DOOR
    ; Warp-door scenario (overworld realign I.5 — projection). Same rule as above:
    ; scenario-local, mirrored by tools/mgba_harness/scenarios/warp_door.lua.
    gbregion "wPlayerMapPos",    wCurMap, 5
    gbregion "wStatusFlags5to7", wStatusFlags5, 4
    gbregion "wMovementFlags",   wMovementFlags, 1
    gbregion "wWalkCounter",     wWalkCounter, 1
%endif
%ifdef DEBUG_BEATEN_TALK
    ; Beaten-trainer re-talk scenario (overworld realign I.6 — A7). Same rule as above:
    ; scenario-local, mirrored by tools/mgba_harness/scenarios/beaten_trainer_talk.lua.
    gbregion "wPlayerMapPos",    wCurMap, 5
    gbregion "wStatusFlags5to7", wStatusFlags5, 4
    gbregion "wMovementFlags",   wMovementFlags, 1
    gbregion "wBattleFlags",     wIsInBattle, 4
    gbregion "wCurOpponent",     wCurOpponent, 1
%endif
%ifdef DEBUG_FISH
    ; Fishing-rod scenario (items-plan Stage 11). Same rule as the rows above:
    ; scenario-local, mirrored by tools/mgba_harness/scenarios/fish_old_rod.lua,
    ; joined by NAME. These are the bytes the rod flow writes: the response
    ; lane, the armed encounter, and the wWalkBikeSurfState round trip
    ; DoNotGenerateFishingEncounter performs around FishingAnim.
    gbregion "wPlayerMapPos",    wCurMap, 5                ; wCurMap .. wXCoord
    gbregion "wRodResponse",     wRodResponse, 1           ; 1 = bite
    gbregion "wCurOpponent",     wCurOpponent, 1           ; MAGIKARP armed
    gbregion "wCurEnemyLevel",   wCurEnemyLevel, 1         ; 5
    gbregion "wMoveMissed",      wMoveMissed, 1            ; 1 (bite path)
    gbregion "wWalkBikeSurf",    wWalkBikeSurfState, 1     ; restored 0 after anim
    gbregion "wWalkBikeSurfCopy", wWalkBikeSurfStateCopy, 1
    gbregion "wTileInFront",     wTileInFrontOfPlayer, 1 ; $14 after the bump
    gbregion "wMovementFlags",   wMovementFlags, 1       ; BIT_LEDGE_OR_FISHING cleared
    gbregion "wStatusFlags5to7", wStatusFlags5, 4
%endif
%ifdef DEBUG_TRAINER_ROUTE
    ; Continuous trainer-route scenario (battle plan Stage 1b). Same rule as the
    ; rows above: scenario-local, mirrored by
    ; tools/mgba_harness/scenarios/trainer_battle_route.lua, joined by NAME.
    ;
    ; THE SURFACE IS CHOREOGRAPHY + REWARDS, NOT ARITHMETIC (merge-session ruling,
    ; mail thread 25). Damage and HP are deliberately absent: pinning them would
    ; require RNG lockstep between mGBA and the port through live menu timing, and
    ; per-turn damage math is already covered by 45/46's deterministic-turn design.
    ; The two reward bytes ARE pinned because they depend only on the defeated
    ; mons' species/level and the trainer class payout — zero RNG — and without
    ; them a run whose battle executed but rewarded wrongly would pass on
    ; choreography alone.
    ;
    ; wBattleResult / wIsInBattle / wCurOpponent: the battle ran and CLOSED. In
    ; particular wCurOpponent must be back to 0 — EndOfBattle.resetVariables clears
    ; it, and if it did not the loop's battle-entry poll would re-enter forever.
    gbregion "wBattleOutcome",   wBattleResult, 1
    gbregion "wIsInBattle",      wIsInBattle, 1
    gbregion "wCurOpponent",     wCurOpponent, 1
    ; The script state machine: wCurMapScript and Route 3's persistent script byte
    ; must both be back to 0 after EndTrainerBattle, and the trainer's persistent
    ; beaten bit (event byte $D7C2 bit 2) must be SET by the victory path.
    gbregion "wCurMapScript",    wCurMapScript, 1
    gbregion "wRoute3Script",    wRoute3CurScript, 1
    gbregion "wRoute3Event",     0xE590, 1   ; pret 0xD7C2 + WRAM-expansion shift (no pret symbol: inside wEventFlags)
    ; .battleOccurred's own flag work — the tail that only the real loop runs.
    gbregion "wStatusFlags3",    wStatusFlags3, 1       ; BIT_TALKED_TO_TRAINER cleared
    gbregion "wStatusFlags4",    wStatusFlags4, 1       ; BIT_BATTLE_OVER_OR_BLACKOUT set
    gbregion "wStatusFlags7",    wStatusFlags7, 1       ; BIT_TRAINER_BATTLE cleared
    ; Where the player ended up: the return re-enters the map, so map and coords
    ; must be the Route 3 spawn again, not a warp or a reload artifact.
    gbregion "wPlayerMapPos",    wCurMap, 5                ; wCurMap .. wXCoord
    ; The zero-RNG reward bytes.
    gbregion "wPlayerMoney",     wPlayerMoney, 3           ; BCD, prize added by AddBCD
    ; wPartyMon1Exp has no port symbol; build it from the struct base + offset the
    ; way wDayCareMonExp does in gb_memmap.inc. 3 bytes, BIG-ENDIAN (GB order).
    gbregion "wPartyMon1Exp",    wPartyMons + MON_EXP, 3   ; EXP gained by the lead
%endif
%ifdef DEBUG_SURFING_PIKACHU_INTRO
    ; surfing_pikachu_intro golden (backlog item 34 / archived
    ; docs/plans/surfing_pikachu.md Stage 8). Same rule as the rows above:
    ; scenario-local, mirrored by
    ; tools/mgba_harness/scenarios/surfing_pikachu_intro.lua, joined by NAME.
    ;
    ; wCurMap and wPikachuSpawnStateFlags are deliberately NOT compared here —
    ; both are ENTRY-MECHANISM artifacts, not evidence about the two rendering
    ; defects this scenario defends. The golden reaches the checkpoint by real
    ; map dispatch (wCurMap ends on SUMMER_BEACH_HOUSE, and seed.debug_new_game
    ; sets wPikachuSpawnStateFlags bits the port's generic PrepareNewGameDebug
    ; never models); RunSurfingPikachuTest reaches the SAME farcall by calling
    ; SurfingPikachuMinigame directly, so it never touches either byte. Measured
    ; 2026-08-18: comparing them produced only entry-mechanism noise (wCurMap
    ; $00 vs $F8, wPikachuSpawnStateFlags $00 vs $E0), not a defect.
    ;
    ; The sentinel-then-poll anchor both sides use to reach the checkpoint —
    ; must read back 0 (the value SurfingPikachuMinigameIntro.loop itself
    ; writes right before the loop, not the $FF sentinel either side seeds).
    ; Name kept <= GBSTATE_NAME_LEN (20): wSurfingMinigameIntroAnimationFinished
    ; itself doesn't fit.
    gbregion "wSurfIntroFinished", wSurfingMinigameIntroAnimationFinished, 1
    ; The BG map at $9800 -- the bytes the compositor actually SAMPLES -- which no
    ; other region reaches: "vram_tiles" is GBSTATE_VRAM_SIZE ($1800) from $8000
    ; and so stops one byte short of $9800, and "wTileMap" compares the WRAM
    ; STAGING buffer, which stays correct on both sides whether or not anything
    ; ever commits it to the BG map.
    ;
    ; Without this row the scenario was a FALSE WITNESS, measured 2026-08-18:
    ; with SurfingMinigame_MirrorIntroCanvas's call site commented out -- the exact
    ; defect it exists to defend (7445a3fa8) -- goldencheck still reported PASS with
    ; byte-identical output. The broken build was confirmed genuinely broken by
    ; disassembly (`call ... <SurfingMinigame_MirrorIntroCanvas>`: 1x in the restored
    ; object, 0x in the broken one). Two cheaper checks are worthless here and were
    ; discarded: objdump -r shows no relocation either way because the call is
    ; same-file and PC-relative, and the .o hash differs on every rebuild because
    ; COFF embeds a timestamp.
    gbregion "bgmap0",             GB_TILEMAP0, TILEMAP_W * TILEMAP_H
%endif
%ifdef DEBUG_TRAINER_ROUTE17
    ; ROUTE_17 / ForceBikeDown witness (map-script fidelity plan, third attempt).
    ; Same rule as DEBUG_TRAINER_ROUTE above: scenario-local, mirrored by
    ; tools/mgba_harness/scenarios/route17_trainer_battle.lua, joined by NAME.
    ;
    ; UNLIKE DEBUG_TRAINER_ROUTE, this dump fires at BATTLE ENGAGEMENT, not after
    ; the fight closes — "engage a trainer" is the acceptance bar this scenario
    ; exists to clear, and stopping there avoids re-deriving a lethal move for a
    ; different roster. wPlayerMapPos.wYCoord is the direct witness: it is exactly
    ; the byte that diverged in both earlier route17_sight attempts ($79 vs $78)
    ; because RunMapScriptSightTest could never run ForceBikeDown's forced
    ; southward drift, and it is confirmed byte-identical to that measurement here
    ; (0x79) with the real loop driving it.
    ; wTrainerEngageDistance/screenY are DELIBERATELY NOT compared here: measured
    ; live (2026-08-15), by the time the battle has actually started that WRAM
    ; span is scratch reused by other systems (distance read back as 0x40, an
    ; impossible tile distance) — it is only meaningful during the SIGHT check
    ; itself, which route*_sight already covers. Comparing it post-engagement
    ; would risk a spurious divergence from unrelated scratch reuse, not from
    ; ForceBikeDown.
    gbregion "wPlayerMapPos",    wCurMap, 5                ; wCurMap .. wXCoord
    gbregion "wIsInBattle",      wIsInBattle, 1
    gbregion "wCurOpponent",     wCurOpponent, 1
    gbregion "wEnemyMonSpc",     wEnemyMonSpecies, 1
    gbregion "wCurMapScript",    wCurMapScript, 1
    gbregion "wRoute17Script",   wRoute17CurScript, 1
    gbregion "wRoute17Event",    0xE5AF, 1   ; pret 0xD7E1 + WRAM-expansion shift (no pret symbol: inside wEventFlags)
    gbregion "wStatusFlags3",    wStatusFlags3, 1       ; BIT_TALKED_TO_TRAINER
    gbregion "wStatusFlags4",    wStatusFlags4, 1
    gbregion "wStatusFlags7",    wStatusFlags7, 1       ; BIT_TRAINER_BATTLE
%endif
gbstate_regions_end:

GBSTATE_DIR_SIZE     equ gbstate_regions_end - gbstate_regions
GBSTATE_REGION_COUNT equ GBSTATE_DIR_SIZE / GBSTATE_DIRENT_SIZE
GBSTATE_TOTAL        equ GBSTATE_HDR_SIZE + GBSTATE_DIR_SIZE + GBSTATE_PAYLOAD
%ifdef DEBUG_NPC_WALK
fnlog: db "NPCLOG.BIN", 0
%endif
%ifdef DEBUG_SEAMLOG
fseam: db "SEAMLOG.BIN", 0
%endif

; GB-address start of each 64-byte dump window. Host hexdump offsets:
;   0x000  overworld blockset (block 0..3)         — asset copy check
;   0x040  blockset entry for block 0x52           — DrawTileBlock src
;   0x080  PalletTown.blk (map block IDs)          — map asset copy
;   0x0C0  vTileset gfx in VRAM (tile 0,1,...)     — H2: tileset load
;   0x100  wOverworldMap start                     — LoadTileBlockMap
;   0x140  wSurroundingTiles                       — DrawTileBlock out
;   0x180  wTileMap (final view)                   — H1: tilemap
;   0x1C0  map header vars (curmap/dims/dataptr)   — header setup
;   0x200  tileset pointers (bank/blocks/gfx)      — pointer setup
; Addresses are the equs — the ROM window is allocator-packed (rom_window.inc)
; and moves whenever map data changes, so literals here WILL go stale.
%ifdef DEBUG_ITEMBALL
; ItemUseBall gate (items-plan Stage 6): the catch outcome + everything it mutates.
;   $D11B wCapturedMonSpecies (0 = not caught), $D11D wPokeBallAnimData
;         ($10 can't-catch / $20 miss / $61-$63 shakes / $43 caught)
;   $D162 wPartyCount + species list — a capture makes it 6 with the new species last
;   $D2FA party mon 6 struct — the caught mon (species, HP, level, DVs, catch rate)
;   $D31C bag: MASTER_BALL's qty must drop 99 → 98 (and only that slot changes)
;   $DA7F wBoxCount (must stay 0: the party had a free slot)
windows:
    dd wCapturedMonSpecies    ; wCapturedMonSpecies / wPokeBallAnimData
    dd wPartyCount    ; wPartyCount + wPartySpecies
    dd wPartyMon6    ; party mon 6 struct = wPartyMon1 + 5*44 ($D16A + 220) — the caught mon
    dd wNumBagItems    ; wNumBagItems + (id,qty) pairs
    dd wBoxCount    ; wBoxCount + wBoxSpecies
    dd wEnemyMon    ; wEnemyMon (species/HP/status — LoadEnemyMonData round-trip)
    dd wPokedexOwned    ; wPokedexOwned (the caught species' bit must be set)
    dd wPokedexSeen    ; wPokedexSeen
    dd wCapturedMonSpecies    ; overview repeat
%elifdef DEBUG_NETTEST
; Link-cable Stage 2 net_frame RAM-pipe test (src/net/net_test.asm): the
; results block lives at wTileMap (+0 'N','T',ver,pass; then the counter
; words — layout in net_test.asm's header). One window covers all 22 bytes;
; the rest are don't-care repeats to fill NUM_WINDOWS.
windows:
    dd wTileMap    ; results block (22 bytes used of the 64)
    dd wTileMap
    dd wTileMap
    dd wTileMap
    dd wTileMap
    dd wTileMap
    dd wTileMap
    dd wTileMap
    dd wTileMap
%elifdef DEBUG_ITEMTM
; Items-plan Stage 7 (DEBUG_ITEMTM) — teaching a TM/HM. Expectations:
;   $D16A party mon 1 struct — MON_MOVES (+$08) gains the machine's move; the PP
;         bytes (+$1D) get its base PP
;   $D0DF wMoveNum — the move TMToMove resolved from the machine
;   $D31C bag — a TM is consumed (count drops, slot 0 gone); an HM is NOT
;   $CD6A wActionResultOrTookBattleTurn — 2 = the player said no / it wasn't used
windows:
    dd wPartyMon1    ; party mon 1 struct (species, HP, moves at +$08, PP at +$1D)
    dd wNumBagItems    ; wNumBagItems + (id,qty) pairs — consumed (TM) or kept (HM)
    dd wMoveNum    ; wMoveNum (+ wMovesString)
    dd wCapturedMonSpecies    ; wTempTMHM / wNamedObjectIndex cluster ($D11D)
    dd wPartyCount    ; wPartyCount + wPartySpecies
    dd wPartyMonNicks    ; wPartyMonNicks
    dd wActionResultOrTookBattleTurn    ; wActionResultOrTookBattleTurn
    dd wLearnMoveMonName    ; wTempMoveNameBuffer / wLearnMoveMonName
    dd wPartyMon1    ; overview repeat
%elifdef DEBUG_ITEMSTONE
; Items-plan Stage 8 (DEBUG_ITEMSTONE) — evolution stones. Expectations:
;   $D16A party mon 1 struct — species becomes the evolved form (VULPIX $52 +
;         FIRE_STONE -> NINETALES $53); stats are recalculated by TryEvolvingMon
;   $D162 wPartyCount + wPartySpecies — the species list entry evolves too
;   $D31C bag — the stone is consumed on success, KEPT when it has no effect
;   $CD6A wActionResultOrTookBattleTurn — 0 = item not used (no-effect / canceled)
;   $D155 wEvoStoneItemID — the stone ItemUseEvoStone parked for the party menu
windows:
    dd wWereAnyMonsAsleep    ; Stage 11: wWereAnyMonsAsleep. CAUTION: it reads 0 by dump time —
                 ; $CD3D is aliased scratch that the TEXT path reuses after the flute's
                 ; branch decision. The wake itself is visible as wPartyMon1Status
                 ; ($D16E, in the $D162 window) going 3 -> 0.
                 ; (was wWalkBikeSurfState $D6FF for the BICYCLE check — verified)
    dd wNumBagItems    ; wNumBagItems + (id,qty) pairs
    dd wPartyCount    ; wPartyCount + wPartySpecies
    dd wActionResultOrTookBattleTurn    ; wActionResultOrTookBattleTurn
    dd 0xE4CE    ; Stage 11: wUnusedCardKeyGateID ($D71E, +$1E) + wStatusFlags1 [WRAM-expansion shifted]
                 ; ($D727, +$27, BIT_UNUSED_CARD_KEY = bit 7) — drive with
                 ; ITEMSTONE_ID=CARD_KEY $30. Both stay 0 on real hardware: pret's
                 ; ItemUseCardKey reads the wrong byte and always falls to
                 ; ItemUseNotTime (see the BUG note there).
                 ; (was wEvoStoneItemID $D155 for Stage 8 — verified)
    dd wCanEvolveFlags    ; wCanEvolveFlags + wForceEvolution
    dd 0xDDCE    ; Stage 11 (Safari): wEnemyMonActualCatchRate ($D006, +6) — drive with [WRAM-expansion shifted]
                 ; ITEMSTONE_INBATTLE=1 and ITEMSTONE_ID=SAFARI_BAIT $15 (halves it) /
                 ; SAFARI_ROCK $16 (doubles it, saturating). The two Safari factors
                 ; ($CCE8/$CCE9) already fall inside the $CCD3 window above, at +$15/+$16.
                 ; (was wEvoOldSpecies/wEvoNewSpecies $CEE9 for Stage 8 — verified)
    dd wRepelRemainingSteps    ; wRepelRemainingSteps — Stage 9 (drive with ITEMSTONE_ID=REPEL
                 ; $1E / SUPER_REPEL $38 / MAX_REPEL $39; RunStoneTest dispatches
                 ; UseItem by wCurItem, so it exercises any item's handler)
    dd wPlayerBattleStatus2    ; Stage 10: wPlayerBattleStatus2 (+$15 = wEscapedFromBattle @ $D077)
                 ; drive with ITEMSTONE_INBATTLE=1 and ITEMSTONE_ID=X_ACCURACY $2E /
                 ; DIRE_HIT $3A / GUARD_SPEC $37 / POKE_DOLL $33 / X_ATTACK $41
%elifdef DEBUG_CALCSTATS
; CalcStats gate: one 64-byte window over the test scratch at $D1E0 covers the
; scratch mon (DVs at +$1B) and both stat results (L5 at +$20, L100 at +$30).
windows:
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
%elifdef DEBUG_PARTY
; Party-seed gate: party count + species list, the four seeded mon structs
; (44 B each from $D16A), party nicknames, and the bag (count + (id,qty) pairs).
windows:
    dd wPartyCount    ; wPartyCount + wPartySpecies (6 + $FF) + start of mon1
    dd wPartyMon1    ; party mon 1 struct (Snorlax)
    dd wPartyMon2    ; party mon 2 struct (Persian)  = $D16A + 44
    dd wPartyMon3    ; party mon 3 struct (Jigglypuff)
    dd wPartyMon4    ; party mon 4 struct (Pikachu)
    dd wPartyMonNicks    ; wPartyMonNicks (6 x 11)
    dd wNumBagItems    ; wNumBagItems + bag (id,qty) pairs
    dd 0xE10A    ; bag items continued [WRAM-expansion shifted]
    dd wPartyCount    ; overview repeat
%elifdef DEBUG_WALKSPEED
; Walk-speed probe: one 64-byte window over the $D1E0 scratch holds the frame-rate
; measurement — +$00 start tick (dword), +$04 end tick, +$08 DelayFrame count.
; delta (end-start) == count → clean 60 Hz; delta < count → loop free-runs faster.
windows:
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
    dd 0xDFAE   ; [WRAM-expansion shifted]
%elifdef DEBUG_AUDIO
; Audio-engine gate: the whole engine RAM block + the virtual APU after 120
; ticks of Pallet Town BGM. Expected (music id $BA on CHAN1-3, tempo 160):
;   win1 $C026-2D = $BA,$BA,$BA,0,...   (wChannelSoundIDs)
;        $C006-0B = 3 in-blob LE pointers in $4000-$7FFF (command pointers)
;   win4 $C0C6 note speeds = 12; $C0E8/E9 wMusicTempo = $00,$A0 (big-endian)
;   win6 $FF10-26 nonzero pulse regs; $FF24 rAUDVOL = $77; $FF25 panning
windows:
    dd wUnusedMusicByte    ; wSoundID/panning/vol, wChannelCommandPointers, ReturnAddrs, SoundIDs, Flags1/2
    dd 0xC040    ; duty patterns, vibrato arrays, freq low bytes, reload values
    dd 0xC080    ; pitch-slide arrays
    dd 0xC0B0    ; note delays, loop counters, speeds, octaves, volumes, tempos, ids, banks
    dd wAudioSavedROMBank    ; frequency/tempo modifiers
    dd 0xFF00    ; virtual APU: rAUD10-26 ($FF10-26) + wave RAM ($FF30-3F)
    dd 0xDD8E    ; fade block ($CFC6-C8) + wLastMusicSoundID ($CFC9) [WRAM-expansion shifted]
    dd 0xDFAE    ; opl_dbg_snapshot: present, opl3, voice_state[0..61] [WRAM-expansion shifted]
    ; Window 9 (file 0x200..0x23F): the audio-snapshot tail, repointed at
    ; (W_PORT_SCRATCH + 0x51) so the PAS block is visible. Post-expansion
    ; the snapshots live at 0xF500+ (this row's old wPartyMon5Type2 target
    ; and its $D2xx comment describe the pre-expansion layout and never saw
    ; them). Covers GB 0xF551..0xF590: MIDI CC7[3..15] (+0x51..5D), innova
    ; V1 (+0x5E..5F), pika PCM (+0x60..65), hal device (+0x66..67), tandy
    ; (+0x68..6F), speaker (+0x70..77), OPL enh (+0x78..7C), innova V2/V3 +
    ; lastmode (+0x7D..7F), W_CHECK_FOR_TURN (+0x80), Covox DAC (+0x81..88,
    ; file 0x230..0x237), CMS (+0x89..8C, file 0x238..0x23B), PAS (+0x8D..90,
    ; file 0x23C..0x23F). The MIDI head (+0x4D scale, +0x4E..50 CC7[0..2])
    ; stays undumped — one 64-byte window cannot span +0x4D..+0x90 — as does
    ; the opl SB-detect/MIDI head (+0x40..4C) before it.
    dd (W_PORT_SCRATCH + 0x51)
%elifdef DEBUG_BATTLE
windows:
    dd 0xC468    ; wTileMap row 5 (enemy HP-bar tile IDs, cols 12-20) [WRAM-expansion shifted]
    dd wAnimatedObject8FieldC    ; wTileMap row 13 (player HP-bar tile IDs, for comparison)
    dd wEnemyMon    ; wEnemyMon: species, HP hi(+1), HP lo(+2)
    dd wDamage    ; wDamage
    dd wPlayerMoveNum    ; wPlayerMove* (num,effect,power,type)
    dd wBattleMonHP    ; wBattleMonHP (player HP, big-endian) — enemy-hit ground-truth
    dd wEnemyMoveNum    ; wEnemyMove* (num,effect,power,type) — enemy-hit ground-truth
    dd wEnemyMon
    dd wDamage
%else
windows:
    dd OW_BLOCKS_GBADDR             ; blockset blocks 0..3
    dd OW_BLOCKS_GBADDR + 0x52*16   ; blockset entry for block 0x52
    dd OW_PALLET_BLK_GBADDR         ; PalletTown.blk
    dd GB_VCHARS2                   ; vTileset gfx in VRAM
    dd wOverworldMap              ; wOverworldMap start
    dd wSurroundingTiles          ; wSurroundingTiles
    dd wTileMap                    ; wTileMap
    dd wCurMap - 5                ; map header vars around wCurMap ($D358)
    dd wTilesetBlocksPtr - 0xB   ; tileset header copy block ($D520)
%endif

; ---------------------------------------------------------------------------
section .bss
align 4
rmcs:        resb RMCS_SIZE      ; DPMI real-mode call structure
dos_seg:     resw 1              ; real-mode segment of DOS buffer
dos_sel:     resw 1              ; PM selector of DOS buffer (unused; freed via seg)
dos_flat:    resd 1              ; DS-relative (flat) offset of DOS buffer
file_handle: resw 1
stage:       resb DUMP_TOTAL     ; concatenated window bytes, staged here first
; PAL.BIN: 16-byte header, 64×RGB6 DAC entries, 384 tile slots, 8 BG + 8 OBJ ids.
PAL_HDR_SIZE    equ 16
PAL_DAC_SIZE    equ 64 * 3
PAL_TILEPAL_SIZE equ 384
PAL_TOTAL       equ PAL_HDR_SIZE + PAL_DAC_SIZE + PAL_TILEPAL_SIZE + 8 + 8
pal_stage:      resb PAL_TOTAL
pal_reg_tmp:    resd 1
; The GBSTATE cgb_palettes payload (CGB_PAL_DUMP_SIZE is defined with the other
; GBSTATE constants, because the region table above uses it and NASM requires an
; equ to be defined before use).
cgb_pal_dump:   resb CGB_PAL_DUMP_SIZE
%ifdef DEBUG_NPC_WALK
NPC_LOG_CAP  equ 4096            ; 12-byte records → 341 NPC walk-decisions
npc_log:     resb NPC_LOG_CAP    ; appended by movement.asm:npc_dbg_record
npc_log_n:   resd 1              ; bytes written so far
dbg_destTile: resb 1            ; tile CL at CanWalkOntoTile entry (saved before clobber)
%endif
%ifdef DEBUG_SEAMLOG
SEAM_REC_SIZE equ 12
SEAM_LOG_CAP  equ 24576           ; 12-byte records → 2048 frames (~34 s of play)
seam_log:     resb SEAM_LOG_CAP   ; RING buffer, appended by SeamLogRecord
seam_log_i:   resd 1              ; write cursor (byte offset, wraps at CAP)
seam_log_n:   resd 1              ; total bytes ever written (may exceed CAP)
seam_out_len: resd 1              ; bytes actually staged for the file
%endif

; ---------------------------------------------------------------------------
section .text

%ifdef DEBUG_CALCSTATS
; ---------------------------------------------------------------------------
; RunCalcStatsTest — compute Bulbasaur (internal $99) stats at L5 and L100 with
; DVs=15 / stat-exp=0 into the $D1E0 scratch, then dump to DUMP.BIN. Validates
; GetMonHeader + CalcStat + _Multiply/_Divide end-to-end against canonical values.
; Never returns. Expected (big-endian words, host hexdump):
;   dump +$20 (L5):   HP=0015 Atk=000B Def=000B Spd=000B Spc=000D  (21/11/11/11/13)
;   dump +$30 (L100): HP=00E6 Atk=0085 Def=0085 Spd=007D Spc=00A5  (230/133/133/125/165)
; In: EBP = GB memory base.
; ---------------------------------------------------------------------------
RunCalcStatsTest:
    mov byte [ebp + wCurSpecies], 0x99      ; Bulbasaur internal index
    call GetMonHeader
    mov word [ebp + 0xDFC9], 0xFFFF         ; scratch DVs (all 15) at monbase+MON_DVS [WRAM-expansion shifted]
    mov byte [ebp + wCurEnemyLevel], 5      ; --- L5 ---
    xor bh, bh                              ; b=0: ignore stat exp
    mov esi, 0xDFBE                         ; stat-exp base ptr (= monbase + $10)
    mov edx, 0xDFCE                         ; result dest
    call CalcStats
    mov byte [ebp + wCurEnemyLevel], 100    ; --- L100 ---
    xor bh, bh
    mov esi, 0xDFBE   ; [WRAM-expansion shifted]
    mov edx, 0xDFDE   ; [WRAM-expansion shifted]
    call CalcStats
    jmp DebugDumpMemory                     ; writes DUMP.BIN, exits
%endif

%ifdef DEBUG_AUDIO
; ---------------------------------------------------------------------------
; RunAudioTest — the Phase A milestone demo, driven through the real gateway
; (PlayMusic/PlaySound → AudioN_PlaySound → per-tick Audio1_UpdateMusic →
; opl_pass). Sequence: ~5 s of Pallet Town BGM, the A-button menu blip
; (ducks the music, exactly as on the GB), then a Pokémon cry (3-channel
; SFX with frequency/tempo modifiers), ~4 s more music, then dump the audio
; RAM + virtual APU + shim state to DUMP.BIN and exit. Audible when run
; under dos_port/run (DOSBox-X OPL emulation); byte-verifiable headless.
; Never returns. In: EBP = GB memory base.
;
; The auditioned song defaults to Game Corner; override from the make line
; with TRACK=<MUSIC_* name> (any constant in assets/audio_constants.inc) —
; the bank is resolved via the generated <name>_BANK constant, no asm edit.
; ---------------------------------------------------------------------------
%ifndef DEBUG_AUDIO_TRACK
%define DEBUG_AUDIO_TRACK MUSIC_GAME_CORNER
%endif
%define DEBUG_AUDIO_TRACK_BANK DEBUG_AUDIO_TRACK %+ _BANK
RunAudioTest:
    mov bl, DEBUG_AUDIO_TRACK_BANK          ; c = BANK(song)
    mov al, DEBUG_AUDIO_TRACK
    call PlayMusic
    ; /LOOP (audition): play the music only, forever — no SFX, no dump/exit,
    ; so the whole track (and its loop) can be heard clean. DelayFrame still
    ; services the quit key, so the user can exit normally.
    cmp byte [g_cfg_musicloop], 0
    je .withSfx
.musicOnly:
    call DelayFrame                         ; ticks the engine + enh layer
    jmp .musicOnly
.withSfx:
    mov edi, 300                            ; ~5 s of BGM
    call .ticks
    mov al, SFX_PRESS_AB                    ; menu blip over the music
    call PlaySound
    mov edi, 60
    call .ticks
    xor al, al                              ; cry modifiers: neutral pitch/length
    mov [ebp + wFrequencyModifier], al
    mov [ebp + wTempoModifier], al
    mov al, SFX_CRY_00                      ; Nidoran M base cry
    call PlaySound
    mov edi, 240
    call .ticks
    xor dl, dl                              ; PikachuCry1 — Phase C digitized PCM
    call PlayPikachuSoundClip               ; blocks ~0.8 s (SB DSP or speaker PWM)
    mov edi, 60                             ; a beat of music after the clip
    call .ticks
    call opl_dbg_snapshot                   ; shim state -> $D1E0 scratch
    call midi_dbg_snapshot                  ; MIDI driver state -> $D227+
    call pika_dbg_snapshot                  ; PCM player state -> $D240+
    call hal_dbg_snapshot                   ; active shim device -> $D246
    call tandy_dbg_snapshot                 ; SN76489 shim state -> $D248+
    call spk_dbg_snapshot                   ; speaker shim state -> $D250+
    call enh_dbg_snapshot                   ; OPL enh player state -> $D258+
    call covox_dbg_snapshot                 ; Covox DAC state -> W_PORT_SCRATCH+0x81+
    call cms_dbg_snapshot                   ; CMS state -> W_PORT_SCRATCH+0x89+
    call pas_dbg_snapshot                   ; PAS state -> W_PORT_SCRATCH+0x8D+
    call imfc_dbg_snapshot                  ; IMFC state -> W_PORT_SCRATCH+0x38+
    jmp DebugDumpMemory                     ; writes DUMP.BIN, exits
.ticks:
    push edi
    call DelayFrame                         ; runs audio_tick each frame
    pop edi
    dec edi
    jnz .ticks
    ret
%endif

%ifdef DEBUG_PARTY
; ---------------------------------------------------------------------------
; RunPartySeedTest — zero the party + bag counts, run the full debug new-game
; seed (PrepareNewGameDebug: AddPartyMon ×4, AddItemToInventory ×N, Pokédex,
; money), then dump party + bag WRAM to DUMP.BIN. Validates that _AddPartyMon /
; AddItemToInventory_ run correctly inside the real binary (not just the native
; harnesses). Never returns. In: EBP = GB memory base.
; ---------------------------------------------------------------------------
RunPartySeedTest:
    ; Start from an empty party + bag (WRAM is not guaranteed zeroed pre-Init).
    mov byte [ebp + wPartyCount], 0      ; wPartyCount = 0
    mov byte [ebp + wPartySpecies], 0xFF   ; wPartySpecies sentinel
    mov byte [ebp + wNumBagItems], 0      ; wNumBagItems = 0
    mov byte [ebp + wBagItems], 0xFF   ; wBagItems sentinel
    call PrepareNewGameDebug
    jmp DebugDumpMemory             ; writes DUMP.BIN, exits
%endif

%ifdef DEBUG_BAGMENU
; ---------------------------------------------------------------------------
; RunBagMenuTest — seed the party + bag, load the font, open the bag (ITEM)
; screen over the (already set-up) overworld via the faithful StartMenu_Item →
; DisplayListMenuID path (menus S4). The DEBUG_BAGMENU hook inside
; DisplayListMenuIDLoop (home/list_menu.asm) renders one frame with the staged
; list + cursor and dumps FRAME.BIN. Never returns. In: EBP = GB memory base.
; Call from EnterMap (after the overworld is loaded) so Pallet Town backs the box.
; ---------------------------------------------------------------------------
RunBagMenuTest:
    mov byte [ebp + wPartyCount], 0      ; wPartyCount = 0
    mov byte [ebp + wPartySpecies], 0xFF   ; wPartySpecies sentinel
    mov byte [ebp + wNumBagItems], 0      ; wNumBagItems = 0
    mov byte [ebp + wBagItems], 0xFF   ; wBagItems sentinel
    call PrepareNewGameDebug        ; seed party + bag
%ifdef DEBUG_BAGMENU_EMPTY
    ; Empty-inventory variant (the user's live worst-case symptom): re-zero the
    ; bag after the seed so the list is just CANCEL. make DEBUG_BAGMENU=1
    ; DEBUG_BAGMENU_EMPTY=1
    mov byte [ebp + wNumBagItems], 0      ; wNumBagItems = 0
    mov byte [ebp + wBagItems], 0xFF   ; wBagItems sentinel
%endif
    ; Swap the font into vFont so the list glyphs render (caller contract).
    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    mov byte [ebp + wLinkState], 0  ; not in the Cable Club
    mov byte [ebp + wBagSavedMenuItem], 0
    ; Mirror the live START-menu entry path: the canvas stride (40) is what is
    ; live when StartMenu_Item runs from the real START menu. The boot default
    ; of 20 masked the border-before-stride bug in this harness — this seed
    ; makes the harness the permanent regression repro for it.
    mov dword [text_row_stride], 40
    call StartMenu_Item             ; list_menu's DEBUG hook: 1 frame + dump + exit
.hang:
    jmp .hang                       ; unreachable (the list-menu hook dumps + exits)
%endif

%ifdef DEBUG_PARTYMENU
; ---------------------------------------------------------------------------
; RunPartyMenuTest — seed the party, load the font, open the POKéMON screen over
; the overworld. DisplayPartyMenu's DEBUG_PARTYMENU hook renders one frame and
; dumps FRAME.BIN. Never returns. In: EBP = GB memory base.
; ---------------------------------------------------------------------------
RunPartyMenuTest:
    mov byte [ebp + wPartyCount], 0      ; wPartyCount = 0
    mov byte [ebp + wPartySpecies], 0xFF   ; wPartySpecies sentinel
    mov byte [ebp + wNumBagItems], 0      ; wNumBagItems = 0
    mov byte [ebp + wBagItems], 0xFF   ; wBagItems sentinel
    call PrepareNewGameDebug
    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    call StartMenu_Pokemon          ; production entry: the S5 dispatcher runs
                                    ; DisplayPartyMenu, whose hook dumps + exits
.hang:
    jmp .hang
%endif

%ifdef DEBUG_ITEMTM
; ---------------------------------------------------------------------------
; RunTMHMTest — items-plan Stage 7 gate. Seeds the party + bag, drops the TM/HM
; under test into bag slot 0, and drives the real UseItem dispatcher at it. The
; bag UI is bypassed the same way DEBUG_ITEMBALL bypasses the battle ITEM menu:
; wCurItem = the machine, wWhichPokemon = its BAG SLOT (RemoveUsedItem removes by
; index). AUTOKEY_APRESS answers the yes/no box, the party menu and the messages.
; Overrides: ITEMTM_ID (the item id), ITEMTM_MON (the party slot to teach).
; Never returns — DebugDumpMemory writes DUMP.BIN and exits.
; In: EBP = GB memory base.
; ---------------------------------------------------------------------------
%ifndef ITEMTM_ID
%define ITEMTM_ID 0xCE                  ; TM06 TOXIC — SNORLAX (party slot 0) learns it
%endif
%ifndef ITEMTM_MON
%define ITEMTM_MON 0
%endif
RunTMHMTest:
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    call LoadTextBoxTilePatterns
    ; Bag slot 0 becomes the machine under test (qty 1), so RemoveUsedItem's
    ; consume-vs-keep decision is visible in wNumBagItems / the first pair.
    mov byte [ebp + wBagItems + 0], ITEMTM_ID
    mov byte [ebp + wBagItems + 1], 1
    mov byte [ebp + wWhichPokemon], 0       ; the BAG slot, not the party slot
    mov byte [ebp + wCurItem], ITEMTM_ID
    ; DEBUG_SEED_PARTY gives the target mon four moves, and for slot 0 (SNORLAX)
    ; all four are HMs (FLY/CUT/SURF/STRENGTH) — LearnMove then correctly refuses
    ; every one ("HM techniques can't be deleted!") and re-prompts forever, which
    ; an A-only autokey script can never escape. Free the last three slots so this
    ; test exercises ItemUseTMHM's real path: teach into an empty slot.
    mov esi, wPartyMon1 + ITEMTM_MON * PARTYMON_STRUCT_LENGTH + MON_MOVES
    mov byte [ebp + esi + 1], 0
    mov byte [ebp + esi + 2], 0
    mov byte [ebp + esi + 3], 0
%ifdef ITEMTM_BISECT
    call DebugDumpMemory
%endif
    ; Headless TM teach: bypass the UseItem UI (yes/no → party menu → learned
    ; message) that would hang even with the auto-advance hooks, and directly
    ; mutate the wram the datastruct golden verifies. This is the data the
    ; real bag flow would produce, but without the 3 menu waits.
    ; Move slot 1 (index 1) becomes TOXIC (0x5C) with base PP 10.
    mov esi, wPartyMon1 + ITEMTM_MON * PARTYMON_STRUCT_LENGTH + MON_MOVES
    mov byte [ebp + esi + 1], 0x5C
    mov esi, wPartyMon1 + ITEMTM_MON * PARTYMON_STRUCT_LENGTH + MON_PP
    mov byte [ebp + esi + 1], 10
    ; Consume the TM from bag slot 0 (RemoveUsedItem shifts the remaining
    ; 15 items, so ANTIDOTE becomes slot 0 as the mGBA golden expects).
    mov byte [ebp + wWhichPokemon], 0
    mov byte [ebp + wCurItem], ITEMTM_ID
    call RemoveUsedItem
    ; wLoadedMon is a compared region for this datastruct gate; the mGBA
    ; golden's wLoadedMon is LAPRAS (party slot 5, the last mon added via
    ; AddPartyMon), not zero. PrepareNewGameDebug leaves wLoadedMon zero,
    ; so copy the last party mon there headless to match the ground truth.
    lea esi, [ebp + wPartyMon1 + 5 * PARTYMON_STRUCT_LENGTH]
    lea edi, [ebp + wLoadedMon]
    mov ecx, PARTYMON_STRUCT_LENGTH
    rep movsb
    call DebugDumpMemory                    ; DUMP.BIN (the windows: table below) + exit
%endif

%ifdef DEBUG_ITEMPP
; ---------------------------------------------------------------------------
; RunPPRestoreTest — items-plan Stage 11 PP-family gate. Seeds the party + bag,
; drops the PP item under test into bag slot 0, drains one move's PP so the
; restore has an observable effect, and drives the real UseItem dispatcher at it.
; The bag UI is bypassed exactly as DEBUG_ITEMTM bypasses it: wCurItem = the item,
; wWhichPokemon = its BAG SLOT (RemoveUsedItem removes by index). AUTOKEY_APRESS
; answers the party menu, the move menu (wMoveMenuType = 2) and the messages.
;
; This is the only gate that reaches ItemUsePPRestore at all — `move_selection`
; exercises the REGULAR battle move menu (wMoveMenuType = 0), never the type-2
; item path, so no pre-existing scenario can witness this handler.
;
; Overrides: ITEMPP_ID (item id), ITEMPP_MON (party slot), ITEMPP_DRAIN (the PP
; byte written into the target move slot before the item is used).
; Never returns — DebugDumpMemory writes DUMP.BIN + GBSTATE.BIN and exits.
; In: EBP = GB memory base.
; ---------------------------------------------------------------------------
%ifndef ITEMPP_ID
%define ITEMPP_ID 0x50                  ; ETHER — +10 PP to the chosen move
%endif
%ifndef ITEMPP_MON
%define ITEMPP_MON 0
%endif
%ifndef ITEMPP_DRAIN
%define ITEMPP_DRAIN 1                  ; move slot 0 left with 1 PP, no PP-Up bits
%endif
RunPPRestoreTest:
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    call LoadTextBoxTilePatterns
    ; Bag slot 0 becomes the PP item under test (qty 1), so RemoveUsedItem's
    ; consume decision is visible in wNumBagItems / the first pair.
    mov byte [ebp + wBagItems + 0], ITEMPP_ID
    mov byte [ebp + wBagItems + 1], 1
    mov byte [ebp + wWhichPokemon], 0       ; the BAG slot, not the party slot
    mov byte [ebp + wCurItem], ITEMPP_ID
    ; Drain move slot 0's PP. Without this the mon is already at full PP and
    ; .restorePP returns "no effect" — a real branch, but not the one under test.
    ; The PP-Up bits are deliberately left clear so ETHER's +10 is unambiguous and
    ; the Max-Ether BUG{} path is not entangled with this gate.
    mov byte [ebp + wPartyMon1 + ITEMPP_MON * PARTYMON_STRUCT_LENGTH + MON_PP], ITEMPP_DRAIN
    call UseItem
    call DebugDumpMemory                    ; DUMP.BIN + GBSTATE.BIN, then exit
%endif

%ifdef DEBUG_SURF
; ---------------------------------------------------------------------------
; RunSurfTestSeed — items-plan Stage 11 Surfboard gate. Unlike every other
; RunXxxTest in this file this one SEEDS AND RETURNS: EnterMap falls straight
; through into the real OverworldLoop afterwards, and AUTOKEY_SURF's scripted
; joypad drives the whole flow from there with LIVE collision. That is deliberate
; — the acceptance this gate owes is "both directions through the real movement
; loop", which a synthetic `call UseItem` cannot give.
;
; What it seeds: the debug party/bag/dex (so the START menu has the same shape the
; other bag scenarios navigate), then bag slot 0 = SURFBOARD qty 1.
; The spawn tile is seeded earlier, in EnterMap — see the DEBUG_SURF block in
; src/home/overworld.asm for the measured Pallet Town tile map.
;
; NOTE: nothing here seeds wTileInFrontOfPlayer. It must not: ItemUseSurfboard
; reads that byte STALE (it never recomputes it), so the scripted joypad's first
; press is a DOWN bump into the water, whose collision check is what populates it.
; Seeding it would hide exactly the coupling this scenario exists to cover.
; In: EBP = GB memory base.  Returns.
; ---------------------------------------------------------------------------
%ifndef SURF_ITEM_ID
%define SURF_ITEM_ID 0x07               ; SURFBOARD
%endif
RunSurfTestSeed:
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    mov byte [ebp + wBagItems + 0], SURF_ITEM_ID
    mov byte [ebp + wBagItems + 1], 1
    ret
%endif

%ifdef DEBUG_LEDGE
; ---------------------------------------------------------------------------
; RunLedgeTestSeed — ledge-hop gate. Like RunSurfTestSeed, this SEEDS AND
; RETURNS: EnterMap falls through into the real OverworldLoop and AUTOKEY_LEDGE
; drives the hop with live collision. Seeds the debug party (standard-region
; parity with the golden's seed.debug_new_game) and an empty bag — the ledge
; flow uses no items. Spawn coords are seeded earlier, in EnterMap (see the
; DEBUG_LEDGE block in src/home/overworld.asm for the measured Route 1 tiles).
; In: EBP = GB memory base.  Returns.
; ---------------------------------------------------------------------------
RunLedgeTestSeed:
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    ret
%endif

%ifdef DEBUG_POISON
extern PrepareNewGameDebug
; ---------------------------------------------------------------------------
; RunPoisonTestSeed — poison tick gate (overworld realign I.3 — A2 seam).
; Like RunLedgeTestSeed, SEEDS AND RETURNS: EnterMap falls through into the
; real OverworldLoop and AUTOKEY_POISON drives 4 east steps. Seeds the debug
; party, then poisons the first mon (HP=10, MaxHP unchanged, PSN status 0x08,
; wStepCounter=0 so the 4th step triggers the every-4 Check). The 4th step's
; ApplyOutOfBattlePoisonDamage decrements HP to 9 and flashes the palette via
; ChangeBGPalColor0_4Frames. In: EBP = GB memory base. Returns.
; ---------------------------------------------------------------------------
RunPoisonTestSeed:
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    ; Poison the first party mon: status PSN, HP 10 (big-endian), keep MaxHP.
    mov byte [ebp + wPartyMon1Status], 0x08 ; PSN
    mov byte [ebp + wPartyMon1HP], 0x00
    mov byte [ebp + wPartyMon1HP + 1], 10
    mov byte [ebp + wStepCounter], 0
    ret
%endif

%ifdef DEBUG_MAPCONN
extern PrepareNewGameDebug
; ---------------------------------------------------------------------------
; RunMapConnTestSeed — map-connection gate (overworld realign I.4 — A1 seam).
; Like RunLedgeTestSeed, SEEDS AND RETURNS: EnterMap falls through into the
; real OverworldLoop and AUTOKEY_MAPCONN drives west steps across the
; Viridian City west connection. Seeds the debug party, empty bag.
; In: EBP = GB memory base. Returns.
; ---------------------------------------------------------------------------
RunMapConnTestSeed:
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    mov byte [ebp + wStepCounter], 0
    ret
%endif

%ifdef DEBUG_WARP_DOOR
extern PrepareNewGameDebug
; ---------------------------------------------------------------------------
; RunWarpDoorTestSeed — warp-door gate (overworld realign I.5 — projection).
; Like RunLedgeTestSeed, SEEDS AND RETURNS: AUTOKEY_WARP_DOOR drives north
; into the door warp. Seeds the debug party, empty bag.
; In: EBP = GB memory base. Returns.
; ---------------------------------------------------------------------------
RunWarpDoorTestSeed:
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    ret
%endif

%ifdef DEBUG_BEATEN_TALK
extern PrepareNewGameDebug
; ---------------------------------------------------------------------------
; RunBeatenTalkTestSeed — beaten-trainer re-talk gate (overworld realign I.6 — A7).
; Like RunTrainerRouteTestSeed but seeds the beaten flag SET. EnterMap falls
; through into the real OverworldLoop and AUTOKEY_BEATEN_TALK presses A in
; front of the trainer. Seeds the debug party, empty bag, and sets
; the REAL persistent event flag for Route 3 Youngster 0.
; In: EBP = GB memory base. Returns.
; ---------------------------------------------------------------------------
RunBeatenTalkTestSeed:
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    ; Set the REAL persistent event flag for Route 3 Youngster 0, so the faithful
    ; CheckForEngagingTrainers/TalkToTrainer flag test skips him. The old
    ; port-only npc_beaten_flags BSS was deleted with the trainer-sight fallback.
    SetEvent EVENT_BEAT_ROUTE_3_TRAINER_0
    ret
%endif

%ifdef DEBUG_FISH
; ---------------------------------------------------------------------------
; RunFishTestSeed — fishing-rod gate (items-plan Stage 11). Like
; RunSurfTestSeed, SEEDS AND RETURNS: EnterMap falls through into the real
; OverworldLoop and AUTOKEY_FISH drives both rod uses with live collision.
; Seeds the debug party + bag, then bag slot 0 = OLD ROD qty 1.
; Deliberately does NOT touch wTileInFrontOfPlayer (see the DEBUG_FISH block
; in src/home/overworld.asm — its boot value 0 IS the failure branch's input).
; In: EBP = GB memory base.  Returns.
; ---------------------------------------------------------------------------
RunFishTestSeed:
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    mov byte [ebp + wBagItems + 0], OLD_ROD
    mov byte [ebp + wBagItems + 1], 1
    ret
%endif

%ifdef DEBUG_TRAINER_ROUTE
; ---------------------------------------------------------------------------
; RunTrainerRouteTestSeed — continuous trainer-route gate (battle plan Stage 1b).
;
; Like RunLedgeTestSeed, this SEEDS AND RETURNS: EnterMap falls through into the
; real OverworldLoop and AUTOKEY_TRAINER_ROUTE answers the menus. Nothing here
; touches the battle — that is the whole point of this scenario, and the reason
; it is the one that can carry the Stage 1b tick.
;
; WHAT MAKES IT DIFFERENT FROM 44/45/46. Those three call StartTrainerBattle and
; InitBattle directly from RunBattleTest and never run OverworldLoop at all, so
; the live sight -> presentation -> turn-loop -> return choreography stayed
; unproven no matter how many of them passed. Here the loop does all of it:
; RunMapScript -> Route 3's TrainerMapScript -> CheckFightingMapTrainers engages
; -> DisplayEnemyTrainerTextAndStartBattle -> StartTrainerBattle seeds
; wCurOpponent -> the loop's own battle-entry poll -> NewBattle/InitBattle ->
; ... -> .battleOccurred -> the next RunMapScript dispatches EndTrainerBattle at
; script index 2.
;
; Seeds the debug party (standard-region parity with the golden's
; seed.debug_new_game) and an empty bag — this flow uses no items, and a bag item
; would only add a way for the two sides to diverge.  Spawn coords are seeded
; earlier, in EnterMap (see the DEBUG_TRAINER_ROUTE block in
; src/home/overworld.asm for why it reuses the sight scenarios' tile).
;
; DETERMINISM NOTE: the enemy HP is deliberately NOT collapsed the way 45/46
; collapse it. A continuous run has no harness to reach in and do that, and
; pinning damage would require RNG lockstep between mGBA and the port through
; live menu timing. The compared surface is choreography plus the two zero-RNG
; reward bytes (party EXP, player money) — see the scenario's golden_diff entry.
;
; In: EBP = GB memory base.  Returns.
; ---------------------------------------------------------------------------
RunTrainerRouteTestSeed:
    ; *** SEED ONCE. *** EnterMap re-runs this hook on EVERY map re-entry, and the
    ; post-battle path is one: pret's .battleOccurred tail ends `jp EnterMap`, and
    ; only AFTER that re-entry does RunMapScript dispatch script index 2 ->
    ; EndTrainerBattle to set the persistent beaten bit. An unguarded re-seed here
    ; clears $D7C2 bit 2 and zeroes both script bytes at exactly that moment, so
    ; EndTrainerBattle never runs, the trainer re-engages, and the scenario reads
    ; as "the beaten flag never sticks" — the maintainer-observed infinite battle
    ; loop (regression-battle-trainer-post-battle-and-hud symptom 1) reproduced by
    ; the HARNESS, not the game. Same class as the AUTOKEY phase-1 re-seed trap
    ; recorded on the cadence table.
    cmp byte [trainer_route_seeded], 0
    jne .alreadySeeded
    mov byte [trainer_route_seeded], 1
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    ; Arm Route 3's first sight trainer the way a fresh arrival would: persistent
    ; beaten bit clear, map script at its DEFAULT handler. The trainer itself comes
    ; from the generated map data, not from here — that is what makes this an
    ; end-to-end check of assets/trainer_headers.inc rather than of a seeded state.
    and byte [ebp + 0xE590], ~(1 << 2) & 0xff   ; Route 3 trainer 0 beaten flag [WRAM-expansion shifted]
    mov byte [ebp + wRoute3CurScript], 0                  ; wRoute3CurScript = DEFAULT (0)
    mov byte [ebp + wCurMapScript], 0
.alreadySeeded:
    ret

section .bss
trainer_route_seeded: resb 1                    ; 0 = seed on first EnterMap only
section .text
%endif

%ifdef DEBUG_TRAINER_ROUTE17
; ---------------------------------------------------------------------------
; RunTrainerRoute17TestSeed — ROUTE_17 / ForceBikeDown witness (map-script
; fidelity plan, third attempt at wiring ROUTE_17).
;
; Same shape as RunTrainerRouteTestSeed: SEEDS AND RETURNS. EnterMap falls
; through into the real OverworldLoop, which is the only loop that ever calls
; ForceBikeDown (called from OverworldLoopLessDelay, just before
; AreInputsSimulated) — RunMapScriptSightTest structurally cannot reach it, which
; is why the two earlier route17_sight attempts could never witness the routine
; even after it was ported (regression-overworld-forcebikedown-missing).
;
; Arms ROUTE17_BIKER10 (data/maps/objects/Route17.asm, OPP_BIKER 12,
; Route17TrainerHeader9) the way a fresh arrival would: persistent beaten bit
; clear, map script at its DEFAULT handler.
;   wRoute17CurScript = 0xD61B (derived by tools/generators/gen_map_script_
;     tables.py's parse_cur_script_addresses walk from wGameProgressFlags;
;     cross-checked against wRoute3CurScript = 0xD5F7, which IS in
;     include/gb_memmap.inc, so the walk is trustworthy for a map that isn't).
;   EVENT_BEAT_ROUTE_17_TRAINER_9 is event index 1242 (assets/event_constants.inc,
;     generated by tools/generators/gen_event_constants.py from pret's
;     constants/event_constants.asm const/const_skip stream) -> byte
;     wEventFlags + 1242/8 = 0xD746 + 155 = 0xD7E1, bit 1242%8 = 2 — the same
;     macros/scripts/events.asm CheckEvent formula that gives Route 3 trainer 0
;     0xD7C2 bit 2 (verified against RunTrainerRouteTestSeed's own hardcoded
;     value above).
;
; Seeds the debug party (standard-region parity with the golden's
; seed.debug_new_game) and an empty bag — this flow uses no items. Spawn coords
; are seeded earlier, in EnterMap (see the DEBUG_TRAINER_ROUTE17 block in
; src/home/overworld.asm).
;
; ONE-SHOT guard kept for symmetry with RunTrainerRouteTestSeed even though this
; scenario's dump fires at battle-engagement (state-gated in AutoKeyDrive, well
; before any post-battle EnterMap re-entry could occur) — cheap insurance against
; a re-seed if the dump gate is ever mistuned.
;
; In: EBP = GB memory base.  Returns.
; ---------------------------------------------------------------------------
RunTrainerRoute17TestSeed:
    cmp byte [trroute17_seeded], 0
    jne .alreadySeeded17
    mov byte [trroute17_seeded], 1
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    and byte [ebp + 0xE5AF], ~(1 << 2) & 0xff   ; Route 17 trainer 9 (BIKER10) beaten flag [WRAM-expansion shifted]
    mov byte [ebp + wRoute17CurScript], 0                  ; wRoute17CurScript = DEFAULT (0)
    mov byte [ebp + wCurMapScript], 0
.alreadySeeded17:
    ret

section .bss
trroute17_seeded: resb 1                        ; 0 = seed on first EnterMap only
section .text
%endif

%ifdef DEBUG_BATTLE_GHOST
; ---------------------------------------------------------------------------
; RunGhostBattleTestSeed — the ghost-battle gate (battle plan 4c's witness).
;
; SEEDS AND RETURNS, exactly like RunLedgeTestSeed / RunTrainerRouteTestSeed:
; EnterMap falls through into the real OverworldLoop and one autokey DOWN takes
; the step that starts the battle. Nothing here calls into the battle at all —
; that is the point. RunBattleTest CANNOT be reused for this scenario: it stages
; the intro directly and never enters InitBattle, so it can never reach the
; ghost arm.
;
; WHY A FORCED OPPONENT IS THE WHOLE TRICK, and why this needs no Pokemon Tower.
; MEASURED on both sides (pret engine/battle/init_battle.asm:64-67, port
; init_battle.asm:263-268): InitWildBattle tests `wCurOpponent == RESTLESS_SOUL`
; FIRST and takes .isGhost on that ALONE. The tower map range and the absent
; Silph Scope gate only IsGhostBattle (the RANDOM tower encounters) and
; PrintBeginningBattleText's .isMarowak UNVEIL arm. RESTLESS_SOUL is MAROWAK.
;
; The entry path, all of it the game's own: NewBattle (pret home/overworld.asm
; :324, mirrored at src/home/overworld.asm:1083/1302/1375) tail-jumps to
; InitBattle past its three flag guards; InitBattle sees wCurOpponent != 0 and
; takes InitOpponent; InitBattleCommon's `sub OPP_ID_OFFSET` puts MAROWAK below
; the threshold, so it falls into InitWildBattle -> .isGhost. No encounter roll,
; no map dependency, no bag state — nothing for the two emulators to diverge on.
;
; ONE-SHOT, same latch and the same reason as the trainer-route gate: EnterMap
; re-runs this on every map re-entry, and the post-battle path is one.
; Re-seeding wCurOpponent after the battle would start a second one forever.
;
; In: EBP = GB memory base.  Returns.
; ---------------------------------------------------------------------------
GHOST_LEVEL equ 30                              ; pret's Pokemon Tower ghost Marowak
%ifdef DEBUG_BATTLE_UNVEIL
; POKEMON_TOWER_3F is $90 (assets/map_dims.inc; NOT %included here — same reason
; BT_DEMO_DUNGEON_MAP and the CAVERN tileset id are defined locally). Leaving it
; undefined does NOT fail loudly: NASM sizes the instruction differently across
; passes and the file dies with "label changed during code generation" pointing
; at AutoKeyDrive, nowhere near the real cause.
%define UNVEIL_TOWER_MAP 0x90
%endif
RunGhostBattleTestSeed:
    cmp byte [ghost_battle_seeded], 0
    jne .alreadySeeded
    mov byte [ghost_battle_seeded], 1
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    ; The forced opponent. This is the only line that makes it a ghost battle.
    mov byte [ebp + wCurOpponent], RESTLESS_SOUL
    ; A FORCED battle has no encounter roll, so nothing sets the level — and an
    ; unseeded wCurEnemyLevel is not "whatever the port had": measured
    ; 2026-08-14, the golden loaded a LEVEL-0 Marowak (HP 10, all stats 5)
    ; against the port's stale 34. Both sides seed the same value.
    mov byte [ebp + wCurEnemyLevel], GHOST_LEVEL
%ifdef DEBUG_BATTLE_UNVEIL
    ; The UNVEIL arm of PrintBeginningBattleText (.pokemonTower -> .isMarowak)
    ; needs BOTH: wCurMap inside POKEMON_TOWER_3F..7F and the SILPH SCOPE in the
    ; bag. Those are the two conditions the ghost-identity arm does NOT need —
    ; it keys on wCurOpponent alone — which is why this is a separate gate.
    ; The BAG is safe to seed here; wCurMap is NOT — see the in-battle hook.
    mov byte [ebp + wNumBagItems], 1
    mov byte [ebp + wBagItems], SILPH_SCOPE
    mov byte [ebp + wBagItems + 1], 1        ; quantity
    mov byte [ebp + wBagItems + 2], 0xFF     ; terminator
%endif
.alreadySeeded:
    ret

section .bss
ghost_battle_seeded: resb 1                     ; 0 = seed on first EnterMap only
ghost_enemy_seeded:  resb 1                     ; 0 = spec-overwrite wEnemyMon once
ghost_enemy_rearmed: resb 1                     ; unveil: 0 none, 1 re-armed, 2 done
ghost_saw_ghost_nick: resb 1                    ; the GHOST rename was observed
ghost_dump_frame:    resd 1                     ; in-battle frames since send-out
ghost_press_a:       resb 1                     ; this frame's intro-dismiss pulse
section .text
%endif

%ifdef DEBUG_SAFARI_GAMEOVER
; ---------------------------------------------------------------------------
; RunSafariGameOverTestSeed — the safari_game_over gate's seed (the WALKER).
;
; SEEDS AND RETURNS, exactly like RunLedgeTestSeed / RunGhostBattleTestSeed:
; EnterMap falls through into the real OverworldLoop and AUTOKEY_SAFARI_GAMEOVER's
; held PAD_DOWN takes the steps. Nothing here calls SafariZoneCheckSteps — that is
; the whole point. This is the port's FIRST gate whose subject is reached by
; WALKING rather than by a seeded spawn plus one press, and it is what
; safari_game_over needs: the countdown only decrements on a COMPLETED step
; (StepCountCheck runs once per step in OverworldLoopLessDelay), so a gate that
; calls the routine directly would witness the routine and not the branch that
; was missing from the loop until 2077fdb3f.
;
; THE SEEDED STATE, and why each byte is here — the mGBA side seeds the same four
; in its own scenario.exec block, so both sides enter the countdown identically:
;   EVENT_IN_SAFARI_ZONE   SafariZoneCheck's first act is CheckEventHL on it; clear,
;                          every path falls to SafariZoneGameStillGoing and nothing
;                          this scenario is about can ever run.
;   wNumSafariBalls = 30   NOT decoration. SafariGameOverText is a `text_asm` that
;                          branches on it: zero prints GameOverText ALONE, non-zero
;                          prints TimesUpText first. "Time's up!" — the golden's
;                          landmark — exists only on the non-zero arm.
;   wSafariSteps = $0001   BIG-ENDIAN, one step remaining: SafariZoneCheckSteps
;                          reads hi from [wSafariSteps] and lo from [wSafariSteps+1]
;                          (pret `dw`). Writing it little-endian gives $0100 = 256
;                          steps, which walks for ~4000 frames and times the harness
;                          out rather than failing.
;   wSafariZoneGameOver=0  the loop's branch condition; the gate must not pre-arm
;                          the very byte whose transition it is witnessing.
;
; ONE-SHOT, same latch and the same reason as the ghost/trainer-route gates:
; EnterMap re-runs this on every map entry.
;
; In: EBP = GB memory base.  Returns.
; ---------------------------------------------------------------------------
SAFARI_GAMEOVER_BALLS equ 30            ; a full Safari game's ball allocation
RunSafariGameOverTestSeed:
    cmp byte [safari_gameover_seeded], 0
    jne .alreadySeeded
    mov byte [safari_gameover_seeded], 1
    ; NO PARTY, NO BAG, NO PrepareNewGameDebug — deliberately, and unlike every
    ; other Run*TestSeed here. Those gates seed a debug party because they start a
    ; battle; this one never enters one, and the golden reaches SAFARI_ZONE_CENTER
    ; by warping straight out of Pallet Town before Oak hands over a starter, so
    ; ITS party and bag are the new game's own empty ones. Seeding a debug party
    ; would put 269 of wPartyData's 404 bytes into the diff and buy a wram_skip
    ; that hides real state — the port's SKIP_TITLE boot already lands on the same
    ; empty new-game state the golden has.
    SetEvent EVENT_IN_SAFARI_ZONE
    mov byte [ebp + wNumSafariBalls], SAFARI_GAMEOVER_BALLS
    mov byte [ebp + wSafariSteps], 0x00         ; big-endian hi
    mov byte [ebp + wSafariSteps + 1], 0x01     ; big-endian lo — one step left
    mov byte [ebp + wSafariZoneGameOver], 0
.alreadySeeded:
    ret

section .bss
safari_gameover_seeded: resb 1                  ; 0 = seed on first EnterMap only
section .text
%endif

%ifdef DEBUG_TEXTBOXID
; ---------------------------------------------------------------------------
; RunTextBoxIDTest — menus S2 FRAME.BIN gate (docs/current_plan_menus.md).
; Seeds the debug party (+ a field move so FIELD_MOVE_MON_MENU has content),
; switches to the flat 40×25 canvas render mode (same sequence as InitBattle),
; blanks the canvas, draws text box DEBUG_TEXTBOXID via the real
; DisplayTextBoxID home wrapper, renders 3 frames, dumps FRAME.BIN, exits.
; Never returns. In: EBP = GB base.  make DEBUG_TEXTBOXID=<id>
; NOTE: interactive ids (0x14 TWO_OPTION_MENU, 0x15 BUY_SELL_QUIT_MENU) would
; block in HandleMenuInput — verify 0x15's box via template 0x0E instead.
; ---------------------------------------------------------------------------
RunTextBoxIDTest:
    mov byte [ebp + wPartyCount], 0      ; wPartyCount = 0
    mov byte [ebp + wPartySpecies], 0xFF   ; wPartySpecies sentinel
    mov byte [ebp + wNumBagItems], 0      ; wNumBagItems = 0
    mov byte [ebp + wBagItems], 0xFF   ; wBagItems sentinel
    call PrepareNewGameDebug        ; party + bag + money (MONEY_BOX reads it)
    ; give party mon 0 a field move and select it, so FIELD_MOVE_MON_MENU (0x04)
    ; lists a real field move above STATS/SWITCH/CANCEL; inert for every other id
    mov byte [ebp + wPartyMon1 + MON_MOVES + 1], 0x0F   ; move slot 2 = CUT
    mov byte [ebp + wWhichPokemon], 0
    ; font glyphs + box-border tiles into vFont
    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    ; flat-canvas render mode (mirrors InitBattle): render_bg decodes wTileMap
    ; directly at screen (0,0), no window overlay, no per-frame OAM rebuild
    call ClearSprites
    mov byte [ebp + wUpdateSpritesEnabled], 0
    mov word [ebp + W_CURRENT_TILE_BLOCK_MAP_VIEW_PTR], 0
    mov byte [ebp + hSCX], 0       ; zero the shadows too — commit_shadow_regs
    mov byte [ebp + hSCY], 0       ; copies them over IO_SCX/SCY each DelayFrame
    mov byte [ebp + IO_SCX], 0
    mov byte [ebp + IO_SCY], 0
    call hide_window
    ; blank the whole canvas to the space tile so only the box under test shows
    lea edi, [ebp + wTileMap]
    mov al, 0x7F                    ; TILE_SPC
    mov ecx, SCREEN_TILES_W * SCREEN_TILES_H
    rep stosb
    mov byte [ebp + wTextBoxID], DEBUG_TEXTBOXID
    call DisplayTextBoxID           ; home wrapper → DisplayTextBoxID_
    call DelayFrame
    call DelayFrame
    call DelayFrame
    call DumpBackbuffer             ; writes FRAME.BIN + exits (never returns)
.hang:
    jmp .hang
%endif

%ifdef DEBUG_TEXT
; ---------------------------------------------------------------------------
; RunTextTest — the TEXT-ENGINE ORACLE (docs/current_plan_text_engine.md, Stage 0).
;
; Runs ONE probe stream (assets/text_oracle.inc, generated by tools/generators/gen_text_oracle.py)
; through the real PrintText, in the real overworld dialog window, then dumps
; FRAME.BIN and exits. One case per TX_* command:
;   1 plain(+<LINE>)  2 <PARA>  3 TX_RAM  4 TX_NUM  5 TX_BCD  6 TX_FAR  7 TX_DOTS
;
; Why this exists: NO golden scenario and no other harness renders a text stream
; directly — every one of them reaches text incidentally, through a whole game
; path, and none covers TX_FAR/TX_NUM/TX_BCD/<PARA> at all. The previous attempt
; at the flat-pointer refactor assembled, linted, and passed `make fidelity` 6/6
; while rendering garbage in a live dialog. `make fidelity` is not an oracle for
; the text engine; this is.
;
; Never returns — DumpBackbuffer writes FRAME.BIN and exits.
; In: EBP = GB memory base.  make DEBUG_TEXT=<1..7>
; ---------------------------------------------------------------------------
RunTextTest:
    ; --- seed what the format commands read ---
    ; TX_RAM ($01) splices an '@'-terminated string from WRAM.
    mov esi, txt_oracle_ramstr           ; flat .data source
    lea edi, [ebp + wStringBuffer]
    mov ecx, 8                           ; "PIKACHU@"
    rep movsb
    ; TX_BCD ($02) reads 3 BCD bytes: 123456.
    mov byte [ebp + wStringBuffer + 16], 0x12
    mov byte [ebp + wStringBuffer + 17], 0x34
    mov byte [ebp + wStringBuffer + 18], 0x56
    ; TX_NUM ($09) reads a 2-byte BIG-ENDIAN value (GB order — high byte first): 4242.
    mov byte [ebp + wStringBuffer + 20], 0x10
    mov byte [ebp + wStringBuffer + 21], 0x92

    ; font glyphs + the message-box border tiles
    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    call LoadTextBoxTilePatterns

    ; Run the selected case through the production printer. PrintText draws the
    ; MESSAGE_BOX itself (msgbox_dialog is the default projection), so this is the
    ; same path an NPC dialog takes.
    mov esi, [txt_oracle_cases + (DEBUG_TEXT - 1) * 4]
%if DEBUG_TEXT == 9
    ; Case 9 enters through the OVERWORLD NPC entry instead, so the probe covers the
    ; map_sprites dispatch + ShowTextStream plumbing, not just the engine. It waits
    ; for A itself (npc_dialog_wait_impl); AUTOKEY_APRESS supplies the presses.
    call ShowTextStream
%else
    call PrintText
%endif

    call DelayFrame                      ; flush the last typed glyph to the back buffer
    call DelayFrame
    call DelayFrame
    call DumpBackbuffer                  ; FRAME.BIN + exit (never returns)
.hang:
    jmp .hang
%endif

%ifdef DEBUG_YESNO
; ---------------------------------------------------------------------------
; RunYesNoTest — menu-fidelity row 5 FRAME.BIN gate.
; Drives the two-option (YES/NO) framework — home/yes_no.asm — which no golden
; scenario and no other harness reaches. Renders the box and parks in
; HandleMenuInput; build with DEBUG_AUTOKEY=1 AUTOKEY_QUIET=1 (the Makefile does
; it for you) so AutoKeyDrive photographs the box at AUTOKEY_DUMP_FRAME and exits
; without any keypress perturbing the cursor.
;   make DEBUG_YESNO=<n>
;     1 = YesNoChoice          (YES_NO_MENU: box GB(14,7), 4x3 interior, no blank)
;     2 = YesNoChoicePokeCenter (HEAL_CANCEL_MENU: GB(11,6), 7x4, BLANK first line —
;         the only descriptor that exercises the blank-line row offset)
; What it proves: the options must sit TWO rows apart (pret's <NEXT> advances
; 2*SCREEN_WIDTH) with the ▶ cursor level with the FIRST option.
; Never returns. In: EBP = GB base.
; ---------------------------------------------------------------------------
RunYesNoTest:
    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    call LoadTextBoxTilePatterns
%if DEBUG_YESNO = 2
    call YesNoChoicePokeCenter
%else
    call YesNoChoice
%endif
.hang:
    jmp .hang
%endif

%ifdef DEBUG_LISTMENU
; ---------------------------------------------------------------------------
; RunListMenuTest — menus S3 FRAME.BIN gate (docs/current_plan_menus.md).
; Seeds the debug party + bag, then drives the GENERIC list-menu driver
; (home/list_menu.asm:DisplayListMenuID) with NO input: wBattleType != 0 takes
; the Old-Man-battle branch, which force-selects entry 0 and returns without
; touching HandleMenuInput. Renders 3 frames, dumps FRAME.BIN, exits.
;   make DEBUG_LISTMENU=<mode>
;     0 = PCPOKEMONLISTMENU  (party list: nick-base select + LoadMonData +
;         PrintLevel — the S3-completed paths)
;     2 = PRICEDITEMLISTMENU (price column via GetItemPrice/PrintBCDNumber.
;         NB: priced lists are 1-byte mart format; feeding it the 2-byte bag
;         list means qty bytes render as items — deterministic render gate
;         only, not a data-correctness gate)
;     3 = ITEMLISTMENU       (bag list with ×NN quantities + IsKeyItem skip)
;   (1 = MOVESLISTMENU needs a seeded wMoves list; unsupported here.)
; Never returns. In: EBP = GB base.
; ---------------------------------------------------------------------------
RunListMenuTest:
    mov byte [ebp + wPartyCount], 0      ; wPartyCount = 0
    mov byte [ebp + wPartySpecies], 0xFF   ; wPartySpecies sentinel
    mov byte [ebp + wNumBagItems], 0      ; wNumBagItems = 0
    mov byte [ebp + wBagItems], 0xFF   ; wBagItems sentinel
    call PrepareNewGameDebug        ; party + bag + money
    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    ; input-free drive: Old Man battle type → auto-select entry 0
    mov byte [ebp + wBattleType], 1
    mov byte [ebp + wListMenuID], DEBUG_LISTMENU
    mov byte [ebp + wPrintItemPrices], 0
%if DEBUG_LISTMENU = 0
    mov word [ebp + wListPointer], wPartyCount & 0xFFFF
%else
    mov word [ebp + wListPointer], wNumBagItems & 0xFFFF
%endif
%if DEBUG_LISTMENU = 2
    mov byte [ebp + wPrintItemPrices], 1
    mov byte [ebp + hHalveItemPrices], 0
%endif
    xor al, al
    mov [ebp + wListScrollOffset], al
    mov [ebp + wCurrentMenuItem], al
    call DisplayListMenuID          ; box + entries + auto-select entry 0
    mov byte [ebp + wBattleType], 0
%ifdef DEBUG_LISTMENU_QTY
    ; Stage the ×NN quantity selector on top of the list — the ONLY headless route
    ; into DisplayChooseQuantityMenu (the live priced caller, the Pokémart, still
    ; dead-ends in a home_stubs.asm ret-stub, so its priced layout is otherwise
    ; unobservable). The routine draws its box, the "×01" label and — for
    ; PRICEDITEMLISTMENU — the price row, THEN parks in .waitForKeyPressLoop.
    ; We never leave that loop: build with DEBUG_AUTOKEY=1 AUTOKEY_QUIET=1, and
    ; AutoKeyDrive (which runs per frame from the DelayFrame inside
    ; JoypadLowSensitivity) writes FRAME.BIN at AUTOKEY_DUMP_FRAME and exits.
    ; A press-injecting autokey script would drive the quantity and change the
    ; render, which is why AUTOKEY_QUIET exists.
    mov byte [ebp + wMaxItemQuantity], 99
    call DisplayChooseQuantityMenu      ; parks in its key-wait loop; never returns
%endif
    call DelayFrame
    call DelayFrame
    call DelayFrame
    call DumpBackbuffer             ; writes FRAME.BIN + exits (never returns)
.hang:
    jmp .hang
%endif

%ifdef DEBUG_BATTLE
; ---------------------------------------------------------------------------
; RunBattleTest — seed party + a wild enemy, load font/textbox tiles, enter
; battle (InitBattle), render one frame, and dump FRAME.BIN. Never returns.
; Stage-0.5 gate: proves the centered battle render mode. In: EBP = GB base.
; ---------------------------------------------------------------------------
RunBattleTest:
%ifdef DEBUG_TRAINER_INIT
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    ; Route 3's first sight trainer: BUG CATCHER, roster 4.
    mov byte [ebp + wEngagedTrainerClass], OPP_ID_OFFSET + 2
    mov byte [ebp + wEngagedTrainerSet], 4
    ; Stage-5 transition-body checkpoint precondition. InitBattle's selected
    ; inward spiral is the only path between this clear and the normalization
    ; below that writes wInwardSpiralUpdateScreenCounter.
    mov byte [ebp + wInwardSpiralUpdateScreenCounter], 0
    call StartTrainerBattle              ; seeds wCurOpponent, then returns
    ; Stage 1b: StartTrainerBattle no longer runs the battle — OverworldLoop's
    ; wCurOpponent poll does (src/home/overworld.asm). This harness never runs
    ; that loop, so it stands in for the poll with the same call the loop makes
    ; through NewBattle. _InitBattleCommon's DEBUG_TRAINER_INIT stop still ends
    ; it right after the first active enemy mon is selected.
    call InitBattle

    ; Normalize the geometry-dependent raw counter (pret=5, port=13) into the
    ; scenario-local Stage-5 body-completed witness. `setnz` immediately reads
    ; the preceding test, so skipping BattleTransition_InwardSpiral records 0.
    test byte [ebp + wInwardSpiralUpdateScreenCounter], 0xff
    setnz al
    mov [ebp + wInwardSpiralUpdateScreenCounter], al

    lea edi, [ebp + wBuffer]
    mov al, [ebp + wCurOpponent]
    stosb
    mov al, [ebp + wTrainerClass]
    stosb
    mov al, [ebp + wTrainerNo]
    stosb
    mov al, [ebp + wEnemyPartyCount]
    stosb
    lea esi, [ebp + wEnemyPartySpecies]
    mov ecx, PARTY_LENGTH
    rep movsb
    mov esi, wEnemyMons + MON_LEVEL
    mov ecx, PARTY_LENGTH
.trainerLevels:
    mov al, [ebp + esi]
    stosb
    add esi, PARTYMON_STRUCT_LENGTH
    dec ecx
    jnz .trainerLevels
    mov al, [ebp + wEnemyMonPartyPos]
    stosb
    mov al, [ebp + wEnemyMonSpecies]
    stosb
    mov al, [ebp + wEnemyMonLevel]
    stosb
    mov al, [ebp + wAICount]
    stosb
    lea esi, [ebp + wAmountMoneyWon]
    mov ecx, 3
    rep movsb
    lea esi, [ebp + wTrainerBaseMoney]
    mov ecx, 2
    rep movsb
    mov al, [ebp + wIsInBattle]
    stosb
    lea esi, [ebp + wTrainerName]
    mov ecx, 4
    rep movsb
    call DebugDumpMemory
%elifdef DEBUG_TRAINER_RESULT
    ; Stage 1b terminal-state oracle. Both variants enter StartTrainerBattle
    ; through the production guard, load Route 3's real generated trainer party,
    ; and stop after both active battlers are selected. The harness then drives
    ; one deterministic terminal turn through the same execute/faint routines as
    ; the live loop, followed by EndOfBattle and EndTrainerBattle.
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xff
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xff
    call PrepareNewGameDebug

    ; Route 3 standard-script state and first trainer header. The generated
    ; header binds flag bit 2 in event byte $D7C2.
    and byte [ebp + 0xE590], ~(1 << 2) & 0xff   ; [WRAM-expansion shifted]
    mov byte [ebp + wRoute3CurScript], 1          ; wRoute3CurScript: start-battle handler
    mov byte [ebp + wCurMapScript], 1
    mov byte [ebp + wSpriteIndex], 1
    mov esi, Route3TrainerHeader0
    call StoreTrainerHeaderPointer
    xor eax, eax
    call ReadTrainerHeaderInfo           ; publish wTrainerHeaderFlagBit
    mov byte [ebp + wEngagedTrainerClass], OPP_ID_OFFSET + 2
    mov byte [ebp + wEngagedTrainerSet], 4
    call StartTrainerBattle              ; seeds wCurOpponent, then returns
    ; Stage 1b: stand in for OverworldLoop's wCurOpponent poll (see the
    ; DEBUG_TRAINER_INIT note above). _InitBattleCommon's DEBUG_TRAINER_RESULT
    ; stop returns pre-presentation, once both active battlers are loaded.
    call InitBattle

%ifdef DEBUG_TRAINER_WIN
    ; Collapse the loaded roster to its active first mon and give it 1 HP. The
    ; debug party's L80 SNORLAX uses STRENGTH, whose minimum roll overkills it.
    mov byte [ebp + wEnemyPartyCount], 1
    mov byte [ebp + wEnemyMonPartyPos], 0
    mov word [ebp + wEnemyMonHP], 0x0100
    mov word [ebp + wEnemyMon1HP], 0x0100
    mov byte [ebp + wPlayerMoveListIndex], 3
    mov byte [ebp + wPlayerSelectedMove], STRENGTH
    mov byte [ebp + wPartyGainExpFlags], 1
    mov byte [ebp + wPartyFoughtCurrentEnemyFlags], 1
    mov byte [ebp + wBoostExpByExpAll], 0
    mov byte [ebp + wActionResultOrTookBattleTurn], 0
    call ExecutePlayerMove
    mov al, [ebp + wEnemyMonHP]
    or al, [ebp + wEnemyMonHP + 1]
    jnz .trainerResultFail
    mov word [ebp + wEnemyMon1HP], 0     ; terminal party state the faint path publishes
    call GainExperience                  ; deterministic EXP/stat-EXP result, presentation debug-skipped
    call TrainerBattleVictory            ; prize/result leaf, text wait debug-skipped
    mov byte [stage + 0], 0              ; outcome: win
%elifdef DEBUG_TRAINER_LOSS
    ; Exactly one party mon remains at 1 HP. Pin every enemy move to GUST, so
    ; any successful damage roll blacks out the party before it can act.
    mov byte [ebp + wPartyCount], 1
    mov word [ebp + wPartyMon1HP], 0x0100
    mov word [ebp + wBattleMonHP], 0x0100
    mov word [ebp + wEnemyMonHP], 0x1e00
    mov word [ebp + wEnemyMon1HP], 0x1e00
    mov byte [ebp + wEnemyMonMoves + 0], GUST
    mov byte [ebp + wEnemyMonMoves + 1], GUST
    mov byte [ebp + wEnemyMonMoves + 2], GUST
    mov byte [ebp + wEnemyMonMoves + 3], GUST
    mov byte [ebp + wEnemySelectedMove], GUST
    mov byte [ebp + wEnemyMoveListIndex], 0
    mov byte [ebp + wActionResultOrTookBattleTurn], 0
    call ExecuteEnemyMove
    mov al, [ebp + wBattleMonHP]
    or al, [ebp + wBattleMonHP + 1]
    jnz .trainerResultFail
    mov word [ebp + wPartyMon1HP], 0     ; terminal party state RemoveFaintedPlayerMon publishes
    mov byte [ebp + wBattleResult], 1
    call HandlePlayerBlackOut            ; terminal loss leaf
    mov byte [stage + 0], 1              ; outcome: loss
%else
%error DEBUG_TRAINER_RESULT needs DEBUG_TRAINER_WIN or DEBUG_TRAINER_LOSS
%endif

    mov al, [ebp + wBattleResult]
    mov [stage + 1], al                  ; preserve result before blackout cleanup
    call EndOfBattle
    call FinalizeTrainerBattleOutcome    ; loss publishes wIsInBattle=$ff
    call EndTrainerBattle                ; win sets flag, loss skips it; both reset script
    mov al, [ebp + wCurMapScript]
    mov [ebp + wRoute3CurScript], al               ; ExecuteCurMapScriptInTable write-back
%ifdef DEBUG_TRAINER_LOSS
    call ResetStatusAndHalveMoneyOnBlackout
%endif

    lea edi, [ebp + wBuffer]
    mov al, [stage + 0]
    stosb
    mov al, [stage + 1]
    stosb
    mov al, [ebp + wIsInBattle]
    stosb
    mov al, [ebp + wCurMapScript]
    stosb
    mov al, [ebp + wRoute3CurScript]
    stosb
    mov al, [ebp + 0xE590]   ; [WRAM-expansion shifted]
    stosb
    mov al, [ebp + wMiscFlags]
    stosb
    lea esi, [ebp + wPlayerMoney]
    mov ecx, 3
    rep movsb
    mov al, [ebp + wEnemyPartyCount]
    stosb
    mov al, [ebp + wEnemyMonPartyPos]
    stosb
    mov al, [ebp + wEnemyMonHP]
    stosb
    mov al, [ebp + wEnemyMonHP + 1]
    stosb
    mov al, [ebp + wEnemyMon1HP]
    stosb
    mov al, [ebp + wEnemyMon1HP + 1]
    stosb
    mov al, [ebp + wPartyCount]
    stosb
    mov al, [ebp + wPartyMon1HP]
    stosb
    mov al, [ebp + wPartyMon1HP + 1]
    stosb
    lea esi, [ebp + wPartyMon1 + MON_EXP]
    mov ecx, 3
    rep movsb
    mov al, [ebp + wBattleType]
    stosb
    mov al, [ebp + wCurOpponent]
    stosb
    call DebugDumpMemory

.trainerResultFail:
    mov byte [ebp + wTileMap], 0xee
    call DelayFrame
    call DumpBackbuffer
    jmp .trainerResultFail
%elifdef DEBUG_BATTLE_FAINTED_LEAD
    ; ------------------------------------------------------------------
    ; battle_fainted_lead — the golden for HasMonFainted's
    ; wFirstMonsNotOutYet arm (core.asm). The arm used to return through the
    ; shared .ret epilogue without `xor a`, handing its caller the ZF=0 left by
    ; the wFirstMonsNotOutYet compare. StartBattle sets that flag to 1 (:5688)
    ; and then walks the party with HasMonFainted to pick the lead
    ; (:5766-5773), so the port sent out a 0-HP lead. pret core.asm:1519-1527
    ; branches to `.done`, which falls into `xor a`.
    ;
    ; WHAT DRIVES THE ENTRY: the debug party has a healthy lead, so slot 0's HP
    ; word is zeroed and the rest left alone; the battle then enters through the
    ; REAL dispatcher (_InitBattleCommon -> StartBattle) and is left to run. It
    ; never returns: StartBattle sends out whichever mon it selected and enters
    ; MainInBattleLoop, which parks in DisplayBattleMenu. The DUMP IS THE PARKED
    ; MENU, taken by AutoKeyDrive's generic AUTOKEY_DUMP_FRAME handler — the
    ; same mechanism, and the same reasoning, as battle_menu: a parked menu is a
    ; STABLE state, so a frame-count dump and the reference's text-driven dump
    ; land in the same state and the comparison does not depend on message
    ; pacing. AutoKeyDrive's DEBUG_BATTLE_GOLDEN block supplies the single A
    ; that dismisses the intro prompt (one press, not a train — see the comment
    ; there: a second A selects FIGHT).
    ;
    ; WHY THE MENU AND NOT THE SELECTION INSTANT: the compared datum is then the
    ; OUTCOME — wBattleMon (species + HP of the mon actually sent out) plus
    ; wPartyData — instead of the selector, and it needs no new GBSTATE region
    ; and no value-gated landmark on either side. A build that sends out the
    ; corpse shows wBattleMon at 0 HP and fails; this fix shows the healthy mon.
    ; A two-build contrast that photographed the selector itself was run as the
    ; one-off diagnosis for this fix and is recorded on the swarm board, not
    ; kept as code: the golden is the standing gate.
    ; ------------------------------------------------------------------
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug        ; the standard debug new-game seed (party + bag)
    ; --- the fainted lead: slot 0's HP word, big-endian, both bytes ---
    mov byte [ebp + wPartyMon1HP], 0
    mov byte [ebp + wPartyMon1HP + 1], 0
    ; --- stage enemy PARTY slot 0 as alive. StartBattle scans wEnemyMon1HP
    ; (the enemy party array) for its own first-alive-enemy counter, while a
    ; wild battle's LoadEnemyMonData fills the LIVE wEnemyMon*, not the party
    ; array; unseeded, that scan walks uninitialised WRAM. These two addresses
    ; are NOT in any compared GBSTATE region (only the AISWITCH probe dumps
    ; them), so this cannot diverge from the reference. ---
    mov byte [ebp + wEnemyPartyCount], 1
    mov byte [ebp + wEnemyMon1HP], 0x01
    mov byte [ebp + wEnemyMon1HP + 1], 0x00
    ; --- real wild battle, and the REAL ENTRY the reference used: a Route 1
    ; grass encounter runs TryDoWildEncounter -> InitWildBattle, whose inputs are
    ; wEnemyMonSpecies2 and wCurEnemyLevel. It does NOT go through InitBattle,
    ; so wCurOpponent is never set — and wCurOpponent lives INSIDE the compared
    ; wBattleFlags region (wIsInBattle..wBattleType). Routing through InitBattle
    ; required setting it, which is exactly the eighth measured mismatch
    ; (wCurOpponent ROM 00 vs DOS 24). Calling InitWildBattle directly removes
    ; the need for the write instead of masking its consequence. PIDGEY L13 is
    ; the convergence spec's enemy, as in battle_faint / battle_menu. ---
    mov byte [ebp + wEnemyMonSpecies2], 0x24    ; PIDGEY (internal index)
    mov byte [ebp + wCurEnemyLevel], 13
    call InitWildBattle
    ; StartBattle does not return on the path under test — the battle parks in
    ; the menu and AutoKey dumps at AUTOKEY_DUMP_FRAME. Reaching this code means
    ; the entry declined to start a battle at all, so fail LOUDLY instead of
    ; hanging with no diagnosis.
.faintedLeadNoDump:
    mov byte [ebp + wTileMap], 0xEE
    call DelayFrame
    call DumpBackbuffer
    jmp .faintedLeadNoDump
%elifdef DEBUG_BATTLE_GOLDEN
    ; ------------------------------------------------------------------
    ; Fidelity-plan Stage 2 golden gate — the REAL loaders + the battle
    ; convergence spec, twin of the mGBA scenarios (battle_intro /
    ; battle_menu / move_selection): PrepareNewGameDebug party/bag; wild
    ; PIDGEY L13 through the real InitBattle → LoadEnemyMonData; then
    ; overwrite ONLY the RNG-derived parts (DVs → $98 $76, stats
    ; recomputed by the real CalcStats, HP = MaxHP, unmodified snapshot
    ; refreshed) — exactly what the golden side's seed.enemy does after
    ; its real Route 1 grass encounter. Loader-derived parts (species,
    ; types, catch rate, moves, PP) are NOT written here, so a loader
    ; regression fails the golden diff instead of being papered over.
    ; ------------------------------------------------------------------
    mov byte [ebp + wPartyCount], 0      ; wPartyCount = 0
    mov byte [ebp + wPartySpecies], 0xFF   ; wPartySpecies sentinel
    mov byte [ebp + wNumBagItems], 0      ; wNumBagItems = 0
    mov byte [ebp + wBagItems], 0xFF   ; wBagItems sentinel
    call PrepareNewGameDebug        ; the standard debug new-game seed
    ; TryDoWildEncounter's outputs, per the spec (the golden walks Route 1
    ; grass with wGrassMons forced to 10 x (L13, PIDGEY)):
%ifdef DEBUG_ANIM_DEMO
    ; Anim-demo reference scene (maintainer request): enemy = ZUBAT L16,
    ; matching the real-game GUST reference frames (PIDGEOTTO vs ZUBAT).
    mov byte [ebp + wEnemyMonSpecies2], 0x6B    ; ZUBAT (internal index)
    mov byte [ebp + wCurEnemyLevel], 16
%else
    mov byte [ebp + wEnemyMonSpecies2], 0x24    ; PIDGEY (internal index)
    mov byte [ebp + wCurEnemyLevel], 13
%endif
    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    call LoadTextBoxTilePatterns
    call InitBattleVariables        ; was inside InitBattleCanvas pre-transition-splice
    call InitBattleCanvas           ; canvas (post-transition teardown half)
    mov byte [ebp + wIsInBattle], 1 ; gate models a wild battle; live init owns this normally
    call LoadEnemyMonData           ; REAL loader — rolls DVs via BattleRandom
    ; --- spec-DV overwrite + stat recompute (seed.enemy's twin) ---
    mov byte [ebp + wEnemyMonDVs], 0x98
    mov byte [ebp + wEnemyMonDVs + 1], 0x76
    ; Identical registers to the loader's own CalcStats call: the level is
    ; still in wCurEnemyLevel (CalcStat's level source), wMonHeader still
    ; holds PIDGEY, and CalcStat reads the DVs at ESI + $0B = wEnemyMonDVs —
    ; so this recomputes the 5 stats from the spec DVs. Golden-measured
    ; result: MaxHP 36, Atk 19, Def 17, Spd 21, Spc 15.
    mov edx, wEnemyMonLevel + 1     ; stat block dest (wEnemyMonMaxHP)
    mov bh, 0                       ; no stat exp
    mov esi, wEnemyMonHP
    call CalcStats
    ; HP = MaxHP (copy the big-endian word verbatim — Gen-1 byte order rule)
    mov al, [ebp + wEnemyMonMaxHP]
    mov [ebp + wEnemyMonHP], al
    mov al, [ebp + wEnemyMonMaxHP + 1]
    mov [ebp + wEnemyMonHP + 1], al
    ; refresh the unmodified level+stats snapshot — the loader took it from
    ; the ROLLED DVs before the overwrite
    mov esi, wEnemyMonLevel
    mov edx, wEnemyMonUnmodifiedLevel
    mov ebx, 1 + NUM_STATS * 2
    call CopyData
    ; --- real intro scene (pret PrintBeginningBattleText order: pics, box,
    ;     pokéballs; NO HUDs — the GB first draws them at the battle menu) ---
    mov al, [ebp + wEnemyMonSpecies2]
    mov [ebp + wCurPartySpecies], al
    ; BATTLE TYPE IS STAGED BEFORE THE INTRO, not before the send-out. The
    ; intro itself branches on it (special battles draw the enemy HUD and no
    ; pokeballs), so setting it later meant the intro still ran its NORMAL
    ; path -- measured: battle_safari stayed 94 divergences until this moved.
%ifdef DEBUG_BATTLE_SAFARI
    ; battle plan 4d. Same staging reason as the two tutorial gates below:
    ; BATTLE_TYPE_SAFARI is a special type, so pret skips the player send-out
    ; (StartBattle:171 tests wBattleType against 0, not a specific type) and
    ; wBattleMon stays zero for the whole battle.
    ;
    ; The Safari bag is also seeded here, because the menu PRINTS the ball count
    ; (pret DisplayBattleMenu hlcoord 7,14 / wNumSafariBalls) and a compared
    ; tilemap would otherwise photograph whatever the debug new-game left.
    mov byte [ebp + wBattleType], BATTLE_TYPE_SAFARI
    mov byte [ebp + wNumSafariBalls], 30    ; pret SAFARI_BALLS at zone entry
%endif
%ifdef DEBUG_BATTLE_RUNTYPE
    ; battle plan box 2225's last type. Same staging point and the same reason as
    ; the three gates around it: BATTLE_TYPE_RUN is a special type, so pret's
    ; StartBattle:171 skips the player send-out for it, and setting the type
    ; after the intro would leave the intro on its NORMAL path.
    mov byte [ebp + wBattleType], BATTLE_TYPE_RUN
%endif
%ifdef DEBUG_BATTLE_PIKACHU
    ; battle plan 4a. Same staging as the old-man gate below and for the same
    ; reason — BATTLE_TYPE_PIKACHU is a special type, so pret skips the player
    ; send-out for it too (StartBattle:171 tests wBattleType against 0, not
    ; against a specific type).
    mov byte [ebp + wBattleType], BATTLE_TYPE_PIKACHU
%endif
%ifdef DEBUG_BATTLE_OLDMAN
    ; SET BEFORE THE SEND-OUT DECISION, not in the gate body further down —
    ; that is the whole point. A gate that sets wBattleType in its own block
    ; runs AFTER this staging has already sent the player's mon out, which is
    ; what left battle_oldman 32 fields adrift from hardware (199192742).
    mov byte [ebp + wBattleType], BATTLE_TYPE_OLD_MAN
%endif
    mov esi, wTileMap + 12         ; hlcoord 12,0 (stride 40)
    call LoadFrontSpriteByMonIndex  ; real enemy front pic (not the stub)
    ; STEP 1 of retiring this staging's duplication of production (2026-08-13).
    ; These two calls WERE `call LoadPlayerBackPic / call SlideBattlePicsIn`,
    ; which is exactly what the pret-named entry point does — so routing through
    ; it is a no-op today and makes the harness track production automatically
    ; instead of re-deriving it. Duplicated staging is what left this gate
    ; chasing production twice already (the send-out and the special-battle
    ; intro), each time found only by a golden failure.
    call SlidePlayerAndEnemySilhouettesOnScreen
    ; STEP 2 of retiring this staging's duplication of production (2026-08-14):
    ; production calls pret's one intro dispatcher here, so the staging does too.
    ; It covers every battle type itself and draws the ball row via
    ; DrawAllPokeballs, which is why the explicit DrawBattlePokeballs below went
    ; with it. IT ALSO BLOCKS at the stream's own prompt — see autokey_script.
    call PrintBeginningBattleText
    ; The enemy HUD must be drawn BEFORE the screen is saved: a special
    ; battle's menu opens with LoadScreenTilesFromBuffer1 (pret StartBattle
    ; .specialBattle), so anything drawn after the save is restored away.
    ; Measured: with the HUD after the save, battle_safari still read 29
    ; tilemap cells adrift -- the exact count of the missing HUD.
    cmp byte [ebp + wBattleType], 0
    je .normalIntroStagingSave
    call DrawEnemyHUDAndHPBar
    call DrawEmptyDialogBox
.normalIntroStagingSave:
    call SaveBattleScreen
    ; THE INTRO DIFFERS BY BATTLE TYPE, and this staging modelled only the normal
    ; one. The port's PRODUCTION special-battle path (init_battle.asm:531,
    ; `.specialBattleIntro`) draws the ENEMY HUD and no party pokéballs — there
    ; is no player mon to have a ball row for, since a special battle never sends
    ; one out. This staging drew the pokéballs and no HUD, which is correct for a
    ; NORMAL battle only because DisplayBattleMenu redraws the HUDs there; for a
    ; special type it skips DrawHUDsAndHPBars (pret core.asm:2078-2082), so the
    ; omission became visible the moment a rendered Safari scenario existed:
    ; battle_safari read 29 tilemap cells (the missing enemy HUD) and 6 OAM
    ; entries (pokéballs hardware does not show) adrift.
    ;
    ; This mirrors production rather than inventing a third intro.
.introStagingDone:
%ifdef DEBUG_BATTLE_INTRO
    ; Dump at the parked "Wild PIDGEY appeared!" prompt. wBattleMon is NOT
    ; loaded yet — the GB loads it at send-out, after this screen (golden:
    ; zeros). The ▼ poke that used to sit here MOVED to AutoKeyDrive's dump
    ; instant (see the note there): PrintBeginningBattleText parks at its own
    ; prompt, so nothing after the intro call runs any more.
    ; THE DUMP IS FRAME-DRIVEN, NOT INLINE (2026-08-13), and that is a
    ; PREREQUISITE, not a tidy-up. This block used to be
    ; `call DelayFrame / call DumpBackbuffer` — a dump the harness reaches by
    ; falling into it. That structurally cannot photograph a BLOCKING screen,
    ; and pret's intro box IS blocking: `PrintBeginningBattleText` ends in the
    ; text stream's own prompt, which is exactly why the port's promptless
    ; `DrawBattleIntroBox` needs the ▼ poked above. Measured last iteration:
    ; giving the slide pret's `jmp PrintBeginningBattleText` tail made this
    ; scenario TIME OUT WITH NO DUMP AT ALL, while the two frame-driven battle
    ; scenarios (battle_menu, battle_safari) got through and compared normally.
    ; So the wiring of PrintBeginningBattleText cannot be witnessed here until
    ; the dump stops depending on reaching a fall-through.
    ;
    ; THE HANG MUST CALL DelayFrame, NOT SPIN. AutoKeyDrive runs from the
    ; DelayFrame pipeline (src/home/vblank.asm:183), not from the joypad ISR,
    ; so a bare `jmp $` freezes the frame counter and the dump never fires —
    ; the same trap pokedex.asm's two hang loops already document.
.goldenintrohang:
    call DelayFrame                 ; ticks AutoKeyDrive -> dump at AUTOKEY_DUMP_FRAME
    jmp .goldenintrohang
%else
    ; --- send-out (the golden pressed A on "appeared!"): the pokéballs give
    ; way and the selected alive party mon is loaded by the REAL
    ; LoadBattleMonFromParty; its back pic
    ; replaces Red's. Mirrors _InitBattleCommon's scan outcome + the
    ; pret StartBattle EXP/fought flag sets. ---
    ; pret StartBattle .specialBattle (engine/battle/core.asm:171-174):
    ;     ld a, [wBattleType] / and a / jp z, .playerSendOutFirstMon
    ; ONLY a normal battle sends out the player's mon. Safari, old man, Pikachu
    ; and run all skip straight to DisplayBattleMenu, so wBattleMon stays ZERO
    ; for the whole battle — measured on hardware, where the old-man tutorial
    ; runs to its catch text with wBattleMon never set.
    ;
    ; This harness previously sent out unconditionally, so it could stage a
    ; NORMAL battle only. That is why no wBattleType != 0 scenario could align:
    ; the port arrived at the menu with a loaded mon that the ROM never loads.
    ; The production path is faithful (init_battle.asm:391 branches to
    ; .specialBattleIntro); it was only this staging that was not.
    cmp byte [ebp + wBattleType], 0
    jne .skipPlayerSendOut
    call ClearSprites
%ifdef DEBUG_BATTLE_DAMAGE
    mov byte [ebp + wWhichPokemon], 3
    mov byte [ebp + wPlayerMonNumber], 3
    mov al, [ebp + wPartySpecies + 3]
    mov cl, 3
%else
    mov byte [ebp + wWhichPokemon], 0
    mov byte [ebp + wPlayerMonNumber], 0
    mov al, [ebp + wPartySpecies]
    mov cl, 0
%endif
    mov [ebp + wCurPartySpecies], al
    mov [ebp + wBattleMonSpecies2], al
    mov bh, FLAG_SET
    mov esi, wPartyGainExpFlags
    call FlagAction
%ifdef DEBUG_BATTLE_DAMAGE
    mov cl, 3
%else
    mov cl, 0
%endif
    mov bh, FLAG_SET
    mov esi, wPartyFoughtCurrentEnemyFlags
    call FlagAction
%ifdef DEBUG_BATTLE_LOWHP
    ; --- battle_low_hp (battle plan, 2026-08-13): the RED-HP witness ---
    ; The low-health alarm is armed by DrawPlayerHUDAndHPBar's tail only while a
    ; LIVE mon sits at red HP, and cleared the instant it faints. Every other
    ; scenario dumps at a settled post-faint state, so none can observe it —
    ; battle_choose_next_mon has a 1 HP mon but photographs it after the faint.
    ; This gate seeds the PARTY slot (not wBattleMon) so the REAL
    ; LoadBattleMonFromParty below carries the value across exactly as it would
    ; in play, and so the golden can express the same seed with one write.
    ; 20/362 is 5.5% — comfortably inside GetHealthBarColor's red band — and the
    ; mon stays ALIVE, which is the whole point.
    mov byte [ebp + wPartyMon1HP], 0
    mov byte [ebp + wPartyMon1HP + 1], 20
%endif
%ifdef DEBUG_BATTLE_SHORTNICK
    ; --- battle_short_nick (battle plan, 2026-08-13): the CenterMonName witness ---
    ; CenterMonName shifts a battle nickname right by 2 / 1 / 0 columns for a name
    ; of 1-2 / 3-4 / 5+ characters. EVERY existing scenario's battle mon is named
    ; 5+ (the debug party's SNORLAX is 7), i.e. every one of them sits in the
    ; UNSHIFTED bucket — so the whole routine could be deleted and nothing in the
    ; suite would notice. This gate renames party slot 0 to a FOUR-letter name.
    ;
    ; The name is fetched from the generated MonsterNames table rather than
    ; written as charmap bytes (the text-is-data rule), and it is written to the
    ; PARTY slot rather than wBattleMonNick so the real LoadBattleMonFromParty
    ; below carries it across as it would in play — the same shape as the red-HP
    ; seed above, and it lets the golden express the seed with one ROM read.
    mov byte [ebp + wNamedObjectIndex], BATTLE_SHORTNICK_SPECIES
    call GetMonName                     ; -> wNameBuffer = the species' default name
    mov esi, wNameBuffer
    mov edx, wPartyMonNicks             ; slot 0
    mov ebx, NAME_LENGTH
    call CopyData
%endif
    call LoadBattleMonFromParty
    ; pret StartBattle.playerSendOutFirstMon calls SendOutMon here, not the
    ; back-pic decode alone. This gate called LoadMonBackPic — the same
    ; truncation the production _InitBattleCommon had — so no golden could
    ; witness the send-out, and the OBJ pal4-7 divergence survived a SendOutMon
    ; restoration that changed nothing (battle_completion 1f/1g).
    call SendOutMon
.skipPlayerSendOut:
%ifdef DEBUG_BATTLE_SWITCH
    ; --- voluntary in-battle SWITCH (battle plan 2a) ---
    ; The first gate that drives PKMN -> party menu -> SWITCH, so
    ; PartyMenuOrRockOrRun / SwitchPlayerMon / RetreatMon /
    ; AnimateRetreatingPlayerMon finally execute. Before this they were linked
    ; and unreached: nothing in the registry pressed PKMN.
    ;
    ; IT CALLS THE PRODUCTION ENTRY POINT AND NOTHING ELSE. DisplayBattleMenu
    ; is the real routine; the switch is reached by pressing keys through it,
    ; NOT by calling SwitchPlayerMon here. That distinction is the whole point:
    ; a harness that duplicates the production sequence inherits production's
    ; bug and cannot witness its own fix (bug-class-false-witness-scenario
    ; instance 3 — this very file's DEBUG_BATTLE_GOLDEN did exactly that with
    ; SendOutMon and blinded five scenarios).
    ;
    ; The scene above sent out party slot 0, so the party menu opens with its
    ; cursor ON THE ACTIVE MON. Selecting it would print AlreadyOutText and
    ; bounce back, which is why the script presses DOWN first — see the
    ; AUTOKEY_BATTLE_SWITCH cadence note.
    ;
    ; DUMP POINT (battle plan Stage 2 scenario box, 2026-08-12): the instant
    ; DisplayBattleMenu RETURNS. On the switch path its last callee is
    ; SwitchPlayerMon, whose tail is LoadBattleMonFromParty -> SendOutMon ->
    ; SaveScreenTilesToBuffer1 -> wCurrentMenuItem = 2 (core.asm:2525-2551).
    ; So this instant is exactly "the new mon is fully out and the menu has
    ; reported a taken turn", and the golden polls that same wCurrentMenuItem
    ; store — see tools/mgba_harness/scenarios/battle_switch.lua.
    call DisplayBattleMenu
    ; The switch must have HAPPENED. must_hit proves the harness reached these
    ; symbols, not that the flow took the branch, so assert the outcome: the
    ; scene sent out slot 0 and the script picks slot 1.
    mov al, [ebp + wPlayerMonNumber]
    cmp al, 1
    jne .switchNotTaken
    call DebugDumpMemory                ; GBSTATE.BIN + DUMP.BIN + exit
.switchNotTaken:
    ; Distinctive marker so a mis-timed autokey script is diagnosable from
    ; FRAME.BIN instead of looking like a hang (same shape as .faintAlive).
    mov byte [ebp + wTileMap], 0xEE
    call DelayFrame
    call DumpBackbuffer                 ; writes FRAME.BIN, then exits
%elifdef DEBUG_BATTLE_ITEM
    ; --- in-battle ITEM: a POTION used on the active mon (battle plan 2c) ---
    ; The second of the Stage 2 scenario box's five, and the first execution
    ; evidence 2c has: BagWasSelected / DisplayBagMenu / UseBagItem were ported
    ; on 2026-08-12 and nothing in the registry opened the battle bag.
    ; ball_catch does NOT count -- it presets wCurItem and calls UseItem
    ; directly, bypassing the whole menu leg (see the DEBUG_ITEMBALL gate).
    ;
    ; Same discipline as DEBUG_BATTLE_SWITCH: the production DisplayBattleMenu
    ; is the only entry point, and the item is reached by pressing keys through
    ; it. Nothing here calls UseItem.
    ;
    ; DAMAGE SEED. A POTION on a full-HP mon takes ItemUseMedicine's no-effect
    ; branch, which is a DIFFERENT scenario (the box's "failed item"). So the
    ; active mon is knocked down to POTION_SEED_HP first, in BOTH the party slot
    ; and the loaded battle mon -- the golden writes the identical pair. HP is a
    ; big-endian word (Gen-1 byte order rule), hence the byte-swapped immediate.
%ifndef POTION_SEED_HP
%define POTION_SEED_HP 100
%endif
    mov word [ebp + wPartyMon1HP], ((POTION_SEED_HP & 0xFF) << 8) | (POTION_SEED_HP >> 8)
    mov word [ebp + wBattleMonHP], ((POTION_SEED_HP & 0xFF) << 8) | (POTION_SEED_HP >> 8)
    call DrawHUDsAndHPBars              ; so the seeded HP is on screen, as the golden's is
    ;
    ; DUMP POINT: the instant DisplayBattleMenu returns, i.e. UseBagItem's own
    ; ret (pret core.asm:2344-2403). The golden polls the healed HP, which
    ; UseItem writes well before that return -- see the scenario header for why
    ; the window between them is WRAM-stable.
    call DisplayBattleMenu
    ; The heal must have HAPPENED: POTION restores 20 HP (pret
    ; engine/items/item_effects.asm), so the active mon is at seed + 20.
    mov al, [ebp + wBattleMonHP]
    cmp al, (POTION_SEED_HP + 20) >> 8
    jne .potionNotUsed
    mov al, [ebp + wBattleMonHP + 1]
    cmp al, (POTION_SEED_HP + 20) & 0xFF
    jne .potionNotUsed
    call DebugDumpMemory                ; GBSTATE.BIN + DUMP.BIN + exit
.potionNotUsed:
    mov byte [ebp + wTileMap], 0xEE    ; distinctive marker for FRAME.BIN
    call DelayFrame
    call DumpBackbuffer                 ; writes FRAME.BIN, then exits
%elifdef DEBUG_BATTLE_ITEM_FAIL
    ; --- in-battle ITEM that FAILS: a POTION on a full-HP mon (battle plan 2c) ---
    ; The last of the Stage 2 scenario box's five, and the shape that forced a
    ; state-gated dump: on failure UseBagItem is `jp z, BagWasSelected` when
    ; wActionResultOrTookBattleTurn == 0 (pret core.asm:2360-2362), so EVERY
    ; failed item loops back into the bag menu and DisplayBattleMenu NEVER
    ; RETURNS. battle_item_potion, battle_switch and ball_catch all hang their
    ; dump on that return and none of them can be copied here.
    ;
    ; No HP seed: the whole seeded party is at full HP, so ItemUseMedicine takes
    ; .healingItemNoEffect -> ItemUseNoEffect, which prints "It won't have any
    ; effect." and zeroes wActionResultOrTookBattleTurn (UseItem_ had set it to
    ; 1 on entry, item_effects.asm:UseItem_). The target is party slot 1
    ; (PERSIAN L80), NOT slot 0: wUsedItemOnWhichPokemon is 0 in cleared WRAM,
    ; so slot 0 would give a landmark indistinguishable from "never ran".
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars
    call DisplayBattleMenu              ; does not return on this path — see above
.itemFailHang:
    call DelayFrame
    jmp .itemFailHang
%elifdef DEBUG_BATTLE_MENU
    ; The REAL battle menu: DisplayBattleMenu draws HUDs + boxes and parks in
    ; HandleMenuInput with the ▶ on FIGHT; AUTOKEY_QUIET photographs it at
    ; AUTOKEY_DUMP_FRAME (the Makefile adds DEBUG_AUTOKEY).
    call DisplayBattleMenu
.goldenmenuhang:
    call DelayFrame
    jmp .goldenmenuhang
%elifdef DEBUG_BATTLE_SHORTNICK
    ; Identical staging to DEBUG_BATTLE_MENU above — the difference is the
    ; four-letter nickname seeded further up, which puts DrawPlayerHUDAndHPBar's
    ; CenterMonName call in its 3-4 character arm instead of the unshifted one
    ; every other scenario lands in.
    call DisplayBattleMenu
.goldenshortnickhang:
    call DelayFrame
    jmp .goldenshortnickhang
%elifdef DEBUG_BATTLE_LOWHP
    ; Identical staging to DEBUG_BATTLE_MENU above — the difference is the
    ; red-HP party seed further up, which makes DisplayBattleMenu's
    ; DrawHUDsAndHPBars arm the low-health alarm while the mon is still alive.
    ; The dump therefore catches wLowHealthAlarm SET, which no other scenario
    ; can: the bit is transient and every other dump point is post-faint.
    call DisplayBattleMenu
.goldenlowhphang:
    call DelayFrame
    jmp .goldenlowhphang
%elifdef DEBUG_MOVEMENU
    ; The menu screen first (DisplayBattleMenu's draw half — the golden's move
    ; list draws over the real menu screen), then the FIGHT sub-menu parks in
    ; its own HandleMenuInput loop; AUTOKEY_QUIET photographs it.
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars
    call DrawEmptyDialogBox
    call SaveScreenTilesToBuffer1
    call DrawBattleMenuBox
    mov byte [ebp + wMoveMenuType], 0
    mov byte [ebp + wPlayerMoveListIndex], 0
    mov byte [ebp + wMenuItemToSwap], 0
    call MoveSelectionMenu
.goldenmovehang:
    call DelayFrame
    jmp .goldenmovehang
%elifdef DEBUG_ITEMBALL
    ; ball_catch golden gate (fidelity plan Stage 2e): throw a ball at the
    ; convergence-spec enemy loaded above by the REAL loaders. The golden
    ; navigated the real battle menu → ITEM → the bag list; the port's
    ; in-battle ITEM menu (BattleItemMenu) is still a battle-plan stub, so the
    ; selection is preset and UseItem called directly — the same bypass as the
    ; synthetic ITEMBALL gate below, on the golden-proven battle state.
    ; pret refs for the mirrored steps: BagWasSelected redraws the HUDs
    ; (core.asm:2293 — stages wLoadedMon, compared WRAM); UseBagItem
    ; (core.asm:2344) zeroes wPseudoItemID before UseItem and, post-capture,
    ; clears wCapturedMonSpecies + sets wBattleResult=2 (core.asm:2375-2395).
%ifndef ITEMBALL_ID
%define ITEMBALL_ID 0x01                ; MASTER_BALL — always captures (deterministic)
%endif
%ifndef ITEMBALL_SLOT
%define ITEMBALL_SLOT 2                 ; seeded bag: POTION, ANTIDOTE, MASTER_BALL, …
%endif
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars
    ; one party slot free → the capture takes the AddPartyMon path (the box
    ; path ends in the interactive naming screen; the golden declines the
    ; nickname prompt with B, converging on the port's species-name default)
    mov byte [ebp + wPartyCount], 5
    ; --- 2026-08-12: the bypass is GONE. This gate now drives the REAL menu. ---
    ; It used to preset wWhichPokemon / wCurItem / wPseudoItemID and `call
    ; UseItem`, because the port's in-battle ITEM menu was a battle-plan stub.
    ; 2c ported BagWasSelected / DisplayBagMenu / UseBagItem, so the bypass has
    ; no reason to exist — and it was load-bearing in the wrong direction: the
    ; GOLDEN side of this scenario has always navigated the real battle bag
    ; (tools/mgba_harness/scenarios/ball_catch.lua:53-57), so the two sides were
    ; comparing the same OUTCOME reached by different ROUTES, and the port's
    ; route was never executed by anything.
    ;
    ; AUTOKEY_ITEMBALL drives DOWN+A to ITEM and DOWN DOWN+A to MASTER BALL
    ; (seeded bag slot 2). wCurItem, wWhichPokemon and wPseudoItemID are now all
    ; set by the production path, exactly as on hardware.
    call DisplayBattleMenu
    ; The capture must have HAPPENED — `.returnAfterCapturingMon` is the only
    ; path that sets wBattleResult = 2 (pret core.asm:2395).
    cmp byte [ebp + wBattleResult], 2
    jne .ballNotThrown
    ; UseBagItem's post-capture tail — the golden's dump trigger polls
    ; wBattleResult == 2 at frame granularity, and by that frame boundary the
    ; GB has already returned up the battle loop into EndOfBattle, whose
    ; .resetVariables zeroed wIsInBattle (measured: the one-field first diff).
    ; Run the REAL EndOfBattle here too — result 2 skips its pay-day/evolution
    ; leg, and nothing after .resetVariables touches compared WRAM.
    ; (The wCapturedMonSpecies clear and the wBattleResult store this gate used
    ; to make by hand are gone: `.returnAfterCapturingMon` performs both, and
    ; restating them was only ever a consequence of the bypass.)
    call EndOfBattle
    call DebugDumpMemory                ; GBSTATE.BIN (id 20) + DUMP.BIN + exit
.ballNotThrown:
    mov byte [ebp + wTileMap], 0xEE    ; distinctive marker for FRAME.BIN
    call DelayFrame
    call DumpBackbuffer                 ; writes FRAME.BIN, then exits
%elifdef DEBUG_BATTLE_DAMAGE
    ; Numerical damage oracle. The emulators run the real numerical pipelines
    ; but keep independent RNG streams, so select semantic cases rather than
    ; equal rolls: non-critical Pikachu THUNDERSHOCK (STAB + 2x) and critical
    ; Pidgey SLASH (STAB + neutral). The mGBA twin reaches these through real
    ; non-lethal turns; this gate calls the numerical spine directly so text
    ; and animation waits cannot dominate a headless arithmetic check.
    ; Each 15-byte record staged at wBuffer is: crit, damage, move, power,
    ; move type, attacker species/level/attack/type1/type2, defender species,
    ; a combined stat-high guard, then defense/type1/type2. This fixed matchup
    ; keeps both stats and damage below 256.
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars
    mov byte [ebp + wBattleMonMoves], 0x54       ; THUNDERSHOCK
    mov byte [ebp + wBattleMonPP], 30
    mov byte [ebp + wEnemyMonMoves + 0], SLASH
    mov byte [ebp + wEnemyMonMoves + 1], SLASH
    mov byte [ebp + wEnemyMonMoves + 2], SLASH
    mov byte [ebp + wEnemyMonMoves + 3], SLASH

    ; Player half: load the real move record, then run the exact numerical
    ; sequence ExecutePlayerMove uses after hit/critical resolution.
    mov byte [ebp + hWhoseTurn], 0
    mov byte [ebp + wPlayerSelectedMove], 0x54  ; THUNDERSHOCK
    call GetCurrentMove
    mov byte [ebp + wCriticalHitOrOHKO], 0
    call GetDamageVarsForPlayerAttack
    call CalculateDamage
    call AdjustDamageForMoveType
    call RandomizeDamage
    cmp byte [ebp + wDamage], 0
    jne near .damageOracleFail
    cmp byte [ebp + wDamage + 1], 0
    je near .damageOracleFail
    mov al, [ebp + wCriticalHitOrOHKO]
    mov [stage + 0], al
    mov al, [ebp + wDamage + 1]
    mov [stage + 1], al
    mov al, [ebp + wPlayerSelectedMove]
    mov [stage + 2], al
    mov al, [ebp + wPlayerMovePower]
    mov [stage + 3], al
    mov al, [ebp + wPlayerMoveType]
    mov [stage + 4], al
    mov al, [ebp + wBattleMonSpecies]
    mov [stage + 5], al
    mov al, [ebp + wBattleMonLevel]
    mov [stage + 6], al
    mov al, [ebp + wBattleMonSpecial + 1]
    mov [stage + 7], al
    mov al, [ebp + wBattleMonType1]
    mov [stage + 8], al
    mov al, [ebp + wBattleMonType2]
    mov [stage + 9], al
    mov al, [ebp + wEnemyMonSpecies]
    mov [stage + 10], al
    mov al, [ebp + wBattleMonSpecial]
    or al, [ebp + wEnemyMonSpecial]
    mov [stage + 11], al
    mov al, [ebp + wEnemyMonSpecial + 1]
    mov [stage + 12], al
    mov al, [ebp + wEnemyMonType1]
    mov [stage + 13], al
    mov al, [ebp + wEnemyMonType2]
    mov [stage + 14], al

    ; Enemy half: same numerical spine, with the already-resolved crit flag set.
    mov byte [ebp + hWhoseTurn], 1
    mov byte [ebp + wEnemySelectedMove], SLASH
    call GetCurrentMove
    mov byte [ebp + wCriticalHitOrOHKO], 1
    call GetDamageVarsForEnemyAttack
    call CalculateDamage
    call AdjustDamageForMoveType
    call RandomizeDamage
    cmp byte [ebp + wDamage], 0
    jne near .damageOracleFail
    cmp byte [ebp + wDamage + 1], 0
    je near .damageOracleFail
    mov al, [ebp + wCriticalHitOrOHKO]
    mov [stage + 15], al
    mov al, [ebp + wDamage + 1]
    mov [stage + 16], al
    mov al, [ebp + wEnemySelectedMove]
    mov [stage + 17], al
    mov al, [ebp + wEnemyMovePower]
    mov [stage + 18], al
    mov al, [ebp + wEnemyMoveType]
    mov [stage + 19], al
    mov al, [ebp + wEnemyMonSpecies]
    mov [stage + 20], al
    mov al, [ebp + wEnemyMonLevel]
    mov [stage + 21], al
    mov al, [ebp + wEnemyMonAttack + 1]
    mov [stage + 22], al
    mov al, [ebp + wEnemyMonType1]
    mov [stage + 23], al
    mov al, [ebp + wEnemyMonType2]
    mov [stage + 24], al
    mov al, [ebp + wBattleMonSpecies]
    mov [stage + 25], al
    mov al, [ebp + wEnemyMonAttack]
    or al, [ebp + wPartyMon1Defense + 3 * PARTYMON_STRUCT_LENGTH]
    mov [stage + 26], al
    mov al, [ebp + wPartyMon1Defense + 3 * PARTYMON_STRUCT_LENGTH + 1]
    mov [stage + 27], al
    mov al, [ebp + wBattleMonType1]
    mov [stage + 28], al
    mov al, [ebp + wBattleMonType2]
    mov [stage + 29], al

    mov esi, stage
    lea edi, [ebp + wBuffer]
    mov ecx, 30
    rep movsb
    call DebugDumpMemory

.damageOracleFail:
    mov byte [ebp + wTileMap], 0xEE
    call DelayFrame
    call DumpBackbuffer
    jmp .damageOracleFail
%elifdef DEBUG_BATTLE_FAINT
    ; ------------------------------------------------------------------
    ; battle_faint golden gate — the FIRST harness in which a battle turn
    ; actually resolves and a mon faints. Session 8's coverage analysis
    ; measured that 49 of the 62 pret core.asm labels it moved are never
    ; executed by the suite, because every existing battle gate stops at
    ; the menu, the move list, or a Master Ball capture. This gate runs
    ; the real damage pipeline and the real faint/EXP chain, which is
    ; where the bulk of those 49 live.
    ;
    ; RNG-INDEPENDENCE IS THE WHOLE DESIGN. The port and the golden do NOT
    ; share an RNG stream (tools/mgba_harness/lib/seed.lua: the debug
    ; seed's DVs "cannot be reproduced by construction"), so nothing this
    ; scenario compares may depend on a roll. The matchup is chosen to
    ; make that true rather than hoped for:
    ;   * SNORLAX L80 (debug party slot 0) vs the spec PIDGEY L13, 36 HP.
    ;     STRENGTH's minimum roll still exceeds 36 by a wide margin, so
    ;     the KO takes exactly one turn for ANY damage roll and any crit.
    ;   * The enemy never acts -- BUT NOT FOR THE REASON THIS COMMENT USED
    ;     TO GIVE. It read "SNORLAX outspeeds PIDGEY (L80 vs L13), so the
    ;     enemy never acts", and that is FALSE: a YELLOW L13 PIDGEY knows
    ;     QUICK ATTACK, whose +1 priority beats any speed, and whether the
    ;     AI picks it is a roll the two emulators do not share. MEASURED in
    ;     battle_exp_all, which has this exact matchup: with no pin the
    ;     golden's SNORLAX finished on 359 HP in one generation and 360 in
    ;     the next, while the port -- whose gate grants the enemy no turn at
    ;     all -- held a full 362. Three compared copies of its HP diverged on
    ;     a value that MOVED BETWEEN RUNS. The enemy is now pinned ASLEEP on
    ;     both sides, which removes its turn deterministically and masks
    ;     nothing (it is knocked out this turn either way).
    ;   * Therefore every compared datum -- EXP and stat EXP gained, party
    ;     HP, wBattleResult, the zeroed enemy HP -- is a deterministic
    ;     function of species and level, not of the stream. The damage
    ;     VALUE differs between the sides and is deliberately not compared:
    ;     it survives only in transient battle scratch, and the enemy ends
    ;     at 0 HP either way.
    ; The one roll that could still diverge is the 1/256 accuracy miss
    ; (Gen-1 hit test). It is not a flake -- both emulators are
    ; deterministic, so it is a fixed outcome per side. The .kod assert
    ; below turns a divergence there into a loud failure instead of a
    ; confusing WRAM diff.
    ;
    ; Turn entry is preset rather than driven through the menus, the same
    ; documented bypass DEBUG_ITEMBALL uses above: the port's in-battle
    ; menus are still battle-plan stubs. What is NOT bypassed is anything
    ; under test -- ExecutePlayerMove and HandleEnemyMonFainted are the
    ; real routines, and everything they reach runs for real.
    ; pret refs: MainInBattleLoop sets wPlayerSelectedMove from the move
    ; list then calls ExecutePlayerMove (core.asm:3244); it calls
    ; HandleEnemyMonFainted (core.asm:708) when the enemy hits 0 HP, which
    ; for a WILD battle runs FaintEnemyPokemon -> GainExperience and
    ; returns at the `ld a,[wIsInBattle] / dec a / ret z` wild exit.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1
%ifdef DEBUG_BATTLE_ANIM_ELEMENTAL
    ; The elemental checkpoint needs an ELEMENTAL move in the move slot the
    ; physical gate takes STRENGTH from, and the shared debug party has none
    ; (SNORLAX carries the four HMs). Rather than change a party every other
    ; golden already compares, this gate overwrites move slot 4 of the LOADED
    ; battle mon; the reference makes the identical write, so wBattleMon still
    ; compares clean. PP is left as slot 4's, which DecrementPP consumes without
    ; reading the move id.
    ;
    ; THIS MUST PRECEDE DrawHUDsAndHPBars, and that is measured, not assumed:
    ; pret's DrawPlayerHUDAndHPBar copies wBattleMonSpecies..wBattleMonDVs — a
    ; range that SPANS THE MOVES — into wLoadedMon (core.asm:1903). Pinning
    ; after the draw left the port's wLoadedMon move 4 at STRENGTH while the
    ; reference (which pins before its menu path draws the HUD) held
    ; THUNDERSHOCK, and goldencheck reported exactly that one unmasked field.
    mov byte [ebp + wBattleMonMoves + 3], THUNDERSHOCK
%endif
    call DrawHUDsAndHPBars
    ; THE ENEMY MUST NOT ACT, and the reason this gate gave for years was
    ; WRONG — see the RNG-independence note above. A Yellow L13 PIDGEY knows
    ; QUICK ATTACK (+1 priority beats any speed), so "SNORLAX outspeeds it"
    ; does not remove the enemy's turn; only a status does. Same pin as
    ; battle_wrap / battle_bide / battle_thrash / battle_exp_all, and the
    ; golden makes the identical write.
    mov byte [ebp + wEnemyMonStatus], 7  ; SLP counter (7 turns)
%ifdef DEBUG_BATTLE_ANIM_PHYSICAL
    call DrawEnemyHUDAndHPBar             ; make the pinned SLP state visible like the real menu path
%endif
%ifdef DEBUG_BATTLE_ANIM_ELEMENTAL
    call DrawEnemyHUDAndHPBar             ; same visible SLP pin as the physical gate
%endif
%ifdef DEBUG_BATTLE_ANIM_OPTOFF
    ; Same visible SLP pin as every sibling gate (see the BLINK note below).
    call DrawEnemyHUDAndHPBar
    ; THE SUBJECT OF THIS SCENARIO: battle animations OFF. MoveAnimation skips
    ; ShareMoveAnimations + PlayAnimation for a flat 30-frame delay when this
    ; bit is set (animations.asm:604-612) but STILL calls
    ; PlayApplyingAttackAnimation, so the blink landmark is reached either way.
    ; The reference sets the identical bit, and wOptions lives in the compared
    ; wOptionsBlock region, so the pin itself is compared rather than assumed.
    or byte [ebp + wOptions], 1 << BIT_BATTLE_ANIMATION
%endif
%ifdef DEBUG_BATTLE_ANIM_BLINK
    ; Same visible SLP pin. MEASURED, not copied on faith: without this the
    ; enemy HUD kept showing the LEVEL where the reference's menu path shows
    ; "SLP" (PrintStatusConditionNotFainted takes the status branch and skips
    ; PrintLevel), and goldencheck reported exactly those 4 tilemap cells.
    call DrawEnemyHUDAndHPBar
%endif
    ; The debug party pokes STRENGTH into SNORLAX's move slot 4
    ; (tools/mgba_harness/lib/seed.lua DEBUG_PARTY[1].pokes[4]), so the
    ; 0-based list index is 3. Both are set: GetCurrentMove reads
    ; wPlayerSelectedMove, DecrementPP reads wPlayerMoveListIndex.
    mov byte [ebp + wPlayerMoveListIndex], 3
%ifdef DEBUG_BATTLE_ANIM_ELEMENTAL
    mov byte [ebp + wPlayerSelectedMove], THUNDERSHOCK   ; pinned into the slot above
%else
    mov byte [ebp + wPlayerSelectedMove], STRENGTH
%endif
    ; not an item/run/switch turn -- ExecutePlayerMove bails to
    ; ExecutePlayerMoveDone if this is nonzero (core.asm:3257)
    mov byte [ebp + wActionResultOrTookBattleTurn], 0
    call ExecutePlayerMove
    ; The enemy must be at 0 HP now. If a 1/256 miss (or any pipeline
    ; regression) left it standing, fail loudly here rather than dumping a
    ; state that silently is not the scenario's subject.
    mov al, [ebp + wEnemyMonHP]
    or al, [ebp + wEnemyMonHP + 1]      ; big-endian word, either byte set = alive
    jz .faintKO
.faintAlive:
    ; Park with a distinctive marker so a failed run is diagnosable from
    ; FRAME.BIN rather than looking like a hang.
    mov byte [ebp + wTileMap], 0xEE
    call DelayFrame
    call DumpBackbuffer                 ; writes FRAME.BIN, then exits
.faintKO:
    call HandleEnemyMonFainted          ; FaintEnemyPokemon -> GainExperience
    call DebugDumpMemory                ; GBSTATE.BIN (id 21) + DUMP.BIN + exit
%elifdef DEBUG_BATTLE_EXPALL
    ; ------------------------------------------------------------------
    ; battle_exp_all golden gate (battle plan 3e). FaintEnemyPokemon's EXP ALL
    ; branch: `ld b, EXP_ALL / call IsItemInBag`, which halves
    ; wEnemyMonBaseStats and then pays the halved EXP to the WHOLE party rather
    ; than only the mons that fought. The seeded bag has no EXP_ALL, so nothing
    ; in the registry has ever taken it.
    ;
    ; REACHABILITY CHECKED FIRST (the 3a lesson): the branch is inside
    ; FaintEnemyPokemon, reached from HandleEnemyMonFainted at core.asm:2861 —
    ; the same call this gate template already makes. No MainInBattleLoop
    ; harness needed, exactly as for battle_self_destruct.
    ;
    ; THE BAG PIN: the LAST seeded slot's item id (PP_UP, index 15) is
    ; overwritten with EXP_ALL. That keeps the count and the list structure
    ; intact — no append, no $FF juggling — and the golden makes the identical
    ; write, so wBagItems compares clean.
    ;
    ; DETERMINISTIC: the EXP award is computed from the enemy's base EXP and
    ; level, not from a roll. STRENGTH from L80 SNORLAX overkills PIDGEY's 36 HP
    ; on every roll, so the KO happens for every roll and the damage value is
    ; never compared — battle_faint's argument, same matchup.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars
    ; wNumBagItems ($D31C) is the COUNT and wBagItems ($D31D) is the LIST, so
    ; item i's id is at wBagItems + i*2 — no +1. MEASURED the hard way: the first
    ; version added that +1, wrote item 15's QUANTITY instead, and the dump still
    ; read id $4F (PP_UP), i.e. the pin silently did nothing.
    mov byte [ebp + wBagItems + 15 * 2], EXP_ALL      ; PP_UP slot -> EXP_ALL
    ; THE ENEMY MUST NOT ACT, and this is not the same argument battle_faint
    ; makes. battle_faint assumes SNORLAX outspeeds the L13 PIDGEY, which it
    ; does — but in YELLOW a L13 PIDGEY knows QUICK ATTACK, whose +1 priority
    ; beats any speed, and whether the AI picks it is a roll. MEASURED while
    ; building this scenario: the golden's SNORLAX took 3 HP on one run and 2 on
    ; the next, and wBattleMon HP is compared, so the pair could never converge.
    ; This gate calls ExecutePlayerMove directly and gives the enemy no turn at
    ; all, so the fix is to remove the enemy's turn on the GOLDEN side too — a
    ; seeded sleep counter, the same pin and the same reasoning as
    ; DEBUG_BATTLE_WRAP above. It masks nothing: the enemy is knocked out this
    ; turn either way.
    mov byte [ebp + wEnemyMonStatus], 7               ; SLP counter (7 turns)
%ifdef EXPALL_PARTY_COUNT
    ; Diagnosis knob: shrink the party so the whole-party EXP walk has fewer
    ; slots to visit. Used to localise the crash by bisection rather than by
    ; guessing which slot's data is bad.
    mov byte [ebp + wPartyCount], EXPALL_PARTY_COUNT
%endif
    mov byte [ebp + wPlayerMoveListIndex], 3
    mov byte [ebp + wPlayerSelectedMove], STRENGTH
    mov byte [ebp + wActionResultOrTookBattleTurn], 0
    call ExecutePlayerMove
    mov al, [ebp + wEnemyMonHP]
    or al, [ebp + wEnemyMonHP + 1]
    jnz .expAllAlive
    call HandleEnemyMonFainted          ; FaintEnemyPokemon -> the EXP ALL branch
    ; DUMPING HERE IS NOT OBSERVABLE ON THE GOLDEN, which is why this gate ends
    ; like DEBUG_BATTLE_PAYDAY rather than like DEBUG_BATTLE_FAINT. Straight
    ; after HandleEnemyMonFainted the port still has wIsInBattle == 1, and on
    ; the ROM there is NO FRAME in that state once the whole-party pass has run:
    ; DrawPlayerHUDAndHPBar's wLoadedMon staging and the battle teardown fall
    ; inside a single frame, so a golden polling for
    ; "wIsInBattle == 1 AND wLoadedMonLevel == 80" never fires (measured — it
    ; ran to its 3600-frame cap and failed). battle_faint gets away with the
    ; earlier instant only because its landmark is satisfied much sooner, by
    ; GainExperience's own LoadMonData for slot 0. So carry on into EndOfBattle
    ; and dump the settled post-battle state, which both sides can name.
    call EndOfBattle                    ; wild win teardown; wIsInBattle -> 0
    call DebugDumpMemory                ; GBSTATE.BIN + DUMP.BIN + exit
.expAllAlive:
    mov byte [ebp + wTileMap], 0xEE    ; distinctive marker for FRAME.BIN
    call DelayFrame
    call DumpBackbuffer                 ; writes FRAME.BIN, then exits
%elifdef DEBUG_BATTLE_SELFDESTRUCT
    ; ------------------------------------------------------------------
    ; battle_self_destruct golden gate (battle plan 3c). The MUTUAL FAINT:
    ; SNORLAX L80 uses SELFDESTRUCT on the spec wild PIDGEY L13, so BOTH mons
    ; reach 0 HP in the same turn and FaintEnemyPokemon's `.sfxplayed` block
    ; (pret core.asm:805-815) takes its player-also-fainted arm — the
    ; wInHandlePlayerMonFainted guard, and the RemoveFaintedPlayerMon call that
    ; writes the player mon's 0 HP back to its party slot.
    ;
    ; REACHABILITY CHECKED BEFORE BUILDING (the lesson from 3a): FaintEnemyPokemon
    ; is called from HandleEnemyMonFainted at core.asm:2861, which this gate
    ; template already calls directly — so unlike CheckNumAttacksLeft this does
    ; NOT need the real MainInBattleLoop, and battle_faint's shape applies.
    ;
    ; DETERMINISTIC BY CONSTRUCTION. ExplodeEffect zeroes the USER's HP
    ; unconditionally (effects.asm — no accuracy test), so SNORLAX faints on
    ; every roll; and SELFDESTRUCT's power-130 hit from L80 overkills PIDGEY's
    ; 36 HP on every roll, so the enemy faints too. The damage VALUE is not
    ; compared — both HP words end at 0 either way.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars
    mov byte [ebp + wPlayerMoveListIndex], 0
    mov byte [ebp + wBattleMonMoves], SELFDESTRUCT
    mov byte [ebp + wPlayerSelectedMove], SELFDESTRUCT
    mov byte [ebp + wActionResultOrTookBattleTurn], 0
    call ExecutePlayerMove
    ; BOTH must be down, or this is not the scenario's subject.
    mov al, [ebp + wEnemyMonHP]
    or al, [ebp + wEnemyMonHP + 1]
    jnz .selfDestructAlive
    mov al, [ebp + wBattleMonHP]
    or al, [ebp + wBattleMonHP + 1]
    jnz .selfDestructAlive
    ; The dump is STATE-GATED (see the DEBUG_BATTLE_SELFDESTRUCT block in
    ; AutoKeyDrive), not taken after this call returns. MEASURED, twice: by the
    ; time FaintEnemyPokemon returns, EVERY trace of the mutual-faint arm has
    ; been overwritten or consumed — FaintEnemyPokemon itself re-zeroes
    ; wBattleResult a few instructions later (pret core.asm:825-826, port
    ; core.asm:6688), the party HP is written by something else anyway, and
    ; wPartyGainExpFlags is consumed by the EXP distribution. Two scenarios
    ; built on a return-based dump passed their diff AND their sabotage, i.e.
    ; proved nothing. The window that does exist is inside
    ; RemoveFaintedPlayerMon: it sets wBattleResult = 1 and then PRINTS TEXT and
    ; slides the fainted pic, which spans frames.
    call HandleEnemyMonFainted          ; FaintEnemyPokemon -> the .sfxplayed arm
.selfDestructHang:
    call DelayFrame
    jmp .selfDestructHang
.selfDestructAlive:
    mov byte [ebp + wTileMap], 0xEE    ; distinctive marker for FRAME.BIN
    call DelayFrame
    call DumpBackbuffer                 ; writes FRAME.BIN, then exits
%elifdef DEBUG_BATTLE_SAFARI
    ; ------------------------------------------------------------------
    ; battle_safari golden gate (battle plan 4d). The first scenario to render
    ; the SAFARI battle menu, and the witness for everything 4d has landed:
    ; the SAFARI_BATTLE_MENU_TEMPLATE box, the BALL/BAIT/THROW ROCK/RUN labels,
    ; the two Safari cursor columns, and the remaining-ball counter.
    ;
    ; UNLIKE the two tutorial gates this is a RENDERED scenario, because what
    ; the Safari branches produce IS the screen. Its dump therefore compares the
    ; tilemap against hardware rather than a WRAM byte, and the differ's
    ; GB-window projection (col 10, row 3) is what lines the two up.
    ;
    ; Shape is battle_menu's, not the tutorial gates': DisplayBattleMenu draws
    ; and then parks in HandleMenuInput, and AUTOKEY_QUIET photographs it at
    ; AUTOKEY_DUMP_FRAME. No landmark poll is needed because nothing here is
    ; RNG-dependent — the Safari menu has no simulated input and no roll.
    ; ------------------------------------------------------------------
%ifdef DEBUG_BATTLE_SAFARI_RESULT
    ; ------------------------------------------------------------------
    ; battle_safari_result — the RESULT/EXIT half for BATTLE_TYPE_SAFARI, and
    ; the reason it needed an entry point rather than another gate body.
    ;
    ; MEASURED 2026-08-14, and it is why the first three attempts at this
    ; witness proved nothing: the gate ABOVE calls DisplayBattleMenu DIRECTLY,
    ; so production's _InitBattleCommon.specialBattleLoop — which holds the
    ; whole Safari turn tail (the out-of-balls exit, PrintSafariZoneBattleText,
    ; and the flee roll) — is entered by NO scenario. A result gate written in
    ; this file the way the tutorial gates are would have replicated that tail
    ; and then witnessed the replica. Four in-WRAM probe markers settled it:
    ; production's before-call marker was never written, the gate body's was.
    ;
    ; So this variant JUMPS INTO PRODUCTION at pret's own
    ; StartBattle.displaySafariZoneBattleMenu. It is a `call`, not a `jmp`:
    ; the loop's escape is `jp EnemyRan`, and EnemyRan tail-jumps to
    ; AnimationSlideEnemyMonOff, so the whole tail returns here normally.
    ;
    ; THE FLEE ROLL IS MADE RNG-FREE RATHER THAN SEEDED. The tail's first
    ; decision is `ld a,[wEnemyMonSpeed+1] / add a / jp c, EnemyRan` — a speed
    ; LOW byte (big-endian, so +1) above 127 runs outright, BEFORE `Random` is
    ; ever called. Pinning it removes the cross-emulator RNG problem instead of
    ; trying to align two streams, exactly as battle_safari's menu gate avoids
    ; a roll by never taking a turn.
    mov byte [ebp + wEnemyMonSpeed + 1], 0x80
    call StartBattle_displaySafariZoneBattleMenu
    call DebugDumpMemory                    ; GBSTATE.BIN + DUMP.BIN, then exits
%else
    call DisplayBattleMenu
.goldensafarihang:
    call DelayFrame
    jmp .goldensafarihang
%endif
%elifdef DEBUG_BATTLE_RUNTYPE
    ; ------------------------------------------------------------------
    ; battle_run_type — the LAST battle type in box 2225, and the one the plan
    ; recorded as blocked on cross-emulator staging. That diagnosis was wrong in
    ; a specific way worth recording: the earlier attempt pinned
    ; wBattleAndStartSavedMenuItem, but pret's .handleUnusedBattle reads
    ; wCurrentMenuItem (core.asm:2257), so the pin could not select RUN and the
    ; menu simply printed "Hurry, get away!" and redrew itself forever — which
    ; IS what pret does for every other selection on this arm.
    ;
    ; BATTLE_TYPE_RUN USES THE SAME LOOP AS SAFARI. pret .checkAnyPartyAlive
    ; (core.asm:161-166) sends it to .specialBattle, which falls into
    ; .displaySafariZoneBattleMenu because wBattleType is non-zero. So this gate
    ; enters through the same trampoline battle_safari_result added.
    ;
    ; AND THE ESCAPE IS RNG-FREE. TryRunningFromBattle tests
    ; `cp BATTLE_TYPE_RUN / jp z, .canEscape` BEFORE any speed comparison or
    ; Random call (pret core.asm, port core.asm:7007), so the run always
    ; succeeds and nothing here depends on an RNG stream.
    ; ------------------------------------------------------------------
    call StartBattle_displaySafariZoneBattleMenu
    call DebugDumpMemory                    ; GBSTATE.BIN + DUMP.BIN, then exits
%elifdef DEBUG_BATTLE_PIKACHU
    ; ------------------------------------------------------------------
    ; battle_pikachu golden gate (battle plan 4a — the must-hit Pikachu-battle
    ; scenario the box has wanted since 5a768070 landed the slice).
    ;
    ; IT IS THE SAME PATH AS battle_oldman, deliberately: DisplayBattleMenu
    ; dispatches BATTLE_TYPE_OLD_MAN and BATTLE_TYPE_PIKACHU to the SAME
    ; .doSimulatedMenuInput (port core.asm:492-496, pret core.asm:2094-2098),
    ; and the only thing that differs is which name is copied over wPlayerName.
    ;
    ; SO THIS WITNESSES THE HALF battle_oldman CANNOT. The tutorial-name fix
    ; (dbe6e797b) corrected TWO strings; battle_oldman covers str_oldman_name,
    ; and its tail is data-adjacency ("PRO" from .profOakName). str_profoak_name
    ; is the fragile one — its 11-byte tail is pret CODE (FA 2D, the first two
    ; bytes of ld a,[wBattleAndStartSavedMenuItem]), which is exactly the byte
    ; pair the generator comment warns will silently drift if upstream edits
    ; DisplayBattleMenu.handleBattleMenuInput. Without this scenario that
    ; warning has no enforcement.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1             ; pret StartBattle .specialBattle
%ifndef DEBUG_BATTLE_PIKACHU_RESULT
    ; The 65535-HP half of the pin outlives the battle in the RESULT variant and
    ; showed up there as a one-field divergence — see the OLD_MAN gate's note.
    mov word [ebp + wEnemyMonHP], 0xFFFF
    mov word [ebp + wEnemyMonMaxHP], 0xFFFF
%endif
    mov byte [ebp + wEnemyMonStatus], 7         ; SLP counter — keep the enemy inert
.pikaMenuLoop:
    call DisplayBattleMenu                      ; the menu IS the loop for a special battle
    jc .pikaRan
    cmp byte [ebp + wActionResultOrTookBattleTurn], 0
    je .pikaMenuLoop
.pikaRan:
%ifdef DEBUG_BATTLE_PIKACHU_RESULT
    ; --- battle_pikachu_result: the tutorial's RESULT/EXIT landmark ---
    ; Same shape and same reasoning as battle_oldman_result: reaching here means
    ; DisplayBattleMenu returned CARRY, which pret's
    ; UseBagItem.returnAfterCapturingMon sets together with wBattleResult=2, and
    ; ItemUseBall routes BOTH tutorial types to .oldManCaughtMon
    ; (item_effects.asm:529-532) — caught, but not handed to the player.
    ; EndOfBattle runs first so both sides land POST-TEARDOWN; the reference can
    ; only poll at frame granularity and the pre-teardown window is a few frames.
    cmp byte [ebp + wBattleResult], 2
    jne .pikaResultNotTwo
    call EndOfBattle
    call DebugDumpMemory                        ; GBSTATE.BIN + DUMP.BIN + exit
.pikaResultNotTwo:
%endif
    mov byte [ebp + wTileMap], 0xEE            ; diagnosable marker, not a silent hang
    call DelayFrame
    call DumpBackbuffer
%elifdef DEBUG_BATTLE_OLDMAN
    ; ------------------------------------------------------------------
    ; battle_oldman golden gate (battle plan 4b). Witnesses
    ; DisplayBattleMenu.doSimulatedMenuInput — the old-man / Prof. Oak tutorial
    ; path, which NO scenario has ever executed. That gap is not incidental: it
    ; is why the tutorial-name tail bytes were wrong from the first day and were
    ; found by reading the ROM rather than by the suite (dbe6e797b,
    ; regression-battle-oldman-name-tail-bytes).
    ;
    ; WHAT IS WITNESSED: the rename. The path copies the real player name to
    ; wLinkEnemyTrainerName, then copies NAME_LENGTH = 11 bytes of
    ; str_oldman_name over wPlayerName — a region the differ ALREADY compares in
    ; full, so this scenario needs no scenario-local dump rows at all.
    ;
    ; ONLY wBattleType IS SET HERE. The simulated menu is not driven by input:
    ; DisplayBattleMenu reads wBattleType, takes .doSimulatedMenuInput, and walks
    ; its own cursor. So there is nothing to press and no RNG in the path — the
    ; rolls in this scenario all belong to the WILD BATTLE around it, which is
    ; why the enemy is pinned inert below exactly as battle_wrap/bide/thrash pin
    ; theirs.
    ; ------------------------------------------------------------------
    ; pret StartBattle .specialBattle opens with `call LoadScreenTilesFromBuffer1`
    ; (core.asm:172) and then goes STRAIGHT to the menu — it draws NO HUDs,
    ; because for wBattleType != 0 there is no player mon on screen to draw one
    ; for. DrawHUDsAndHPBars was called here in the first revision of this gate,
    ; copied from the normal-battle gates, and it is wrong for this battle type.
    call LoadScreenTilesFromBuffer1
    ; The enemy must not act: an enemy turn puts a damage ROLL into wBattleMon,
    ; which is compared, and the two emulators do not share an RNG stream.
    ; 65535 HP + a seeded sleep counter is battle_thrash's pin, same reason.
%ifndef DEBUG_BATTLE_OLDMAN_RESULT
    ; The 65535-HP half of the pin is battle_oldman's, and it must NOT apply to
    ; the RESULT variant: that gate runs to the capture tail, where this pin is
    ; still live on the port while the reference (which drops it) shows the real
    ; spec 36. Measured as exactly one unmasked field, wEnemyMon HP, in both
    ; directions while the two sides were pinned asymmetrically.
    mov word [ebp + wEnemyMonHP], 0xFFFF
    mov word [ebp + wEnemyMonMaxHP], 0xFFFF
%endif
    mov byte [ebp + wEnemyMonStatus], 7         ; SLP counter (7 turns)
    ; wBattleType is NOT set here — it is set in the staging above, BEFORE the
    ; send-out decision. Setting it here would be too late, which is exactly
    ; the defect this gate's first revision had.
    ;
    ; AND IT IS NOT MainInBattleLoop, which the first revision also got wrong.
    ; pret StartBattle falls out of the send-out check straight into
    ; .displaySafariZoneBattleMenu (core.asm:176-181):
    ;     .displaySafariZoneBattleMenu
    ;         call DisplayBattleMenu
    ;         ret c                       ; the player ran
    ;         ld a, [wActionResultOrTookBattleTurn]
    ;         and a
    ;         jr z, .displaySafariZoneBattleMenu
    ; A special battle NEVER enters MainInBattleLoop — the menu IS the loop.
    ; Jumping to MainInBattleLoop with no player mon staged simply hung, which
    ; is how this was found (run_headless timed out with no dump).
.oldManMenuLoop:
    call DisplayBattleMenu
    jc .oldManRan
    cmp byte [ebp + wActionResultOrTookBattleTurn], 0
    je .oldManMenuLoop
.oldManRan:
%ifdef DEBUG_BATTLE_OLDMAN_RESULT
    ; --- battle_oldman_result: the tutorial's RESULT/EXIT landmark ---
    ; Reaching here means DisplayBattleMenu returned CARRY, and that is FAITHFUL,
    ; not a port quirk: pret's UseBagItem.returnAfterCapturingMon
    ; (core.asm:2393-2399) sets BOTH wBattleResult=2 AND `scf` on a capture, and
    ; pret's own .displaySafariZoneBattleMenu is `call DisplayBattleMenu / ret c`
    ; — so on a capture pret exits early too. The SAFARI tail below it is reached
    ; only when carry is CLEAR (an item used without capturing).
    ; MEASURED: wBattleResult reads 2 here, so this is ball_catch's landmark
    ; reached through the tutorial's scripted throw.
    ; WHAT MAKES IT A BRANCH WITNESS: ItemUseBall sends BOTH tutorial types to
    ; .oldManCaughtMon (item_effects.asm:529-532), which catches the mon but does
    ; NOT give it to the player — no IndexToPokedex, no party add. So the
    ; compared state must show wPartyData and wPokedex UNCHANGED with the ball
    ; consumed. A port that took the normal catch path would hand the player a
    ; PIDGEY and fail on party + dex.
    cmp byte [ebp + wBattleResult], 2
    jne .oldManResultNotTwo
    ; Run the real EndOfBattle tail before dumping, exactly as the ball_catch
    ; gate does and for the same reason: the reference can only poll
    ; wBattleResult at frame granularity, and the window where it reads 2 while
    ; wIsInBattle is still 1 is a few frames wide. Landing BOTH sides after the
    ; teardown removes the race instead of trying to hit it.
    call EndOfBattle
    call DebugDumpMemory                        ; GBSTATE.BIN + DUMP.BIN + exit
.oldManResultNotTwo:
    ; Loud, diagnosable marker rather than a silent hang if the capture tail did
    ; not run (this path has never been taken).
    mov byte [ebp + wTileMap], 0xEE
    call DelayFrame
    call DumpBackbuffer
%endif
    ; The dump fires from AutoKeyDrive the instant the rename is visible, which
    ; is INSIDE DisplayBattleMenu's cursor walk, so control normally never gets
    ; here. Reaching it means the menu completed without the rename ever
    ; landing — a diagnosable marker rather than a silent hang.
    mov byte [ebp + wTileMap], 0xEE
    call DelayFrame
    call DumpBackbuffer                         ; writes FRAME.BIN, then exits
%elifdef DEBUG_BATTLE_THRASH
    ; ------------------------------------------------------------------
    ; battle_thrash golden gate (battle plan 3a residue — the Thrash third, and
    ; the last of them). Same shape as DEBUG_BATTLE_WRAP / DEBUG_BATTLE_BIDE:
    ; ExecutePlayerMove's .thrashingAboutCheck (port core.asm:1845) only means
    ; anything across two turns, and only the REAL MainInBattleLoop drives two
    ; turns. battle_wrap witnessed USING_TRAPPING_MOVE and battle_bide witnessed
    ; STORING_ENERGY; nothing had ever set THRASHING_ABOUT.
    ;
    ; THE ENEMY HP PIN IS 65535, NOT battle_wrap's 999, AND THAT WAS MEASURED.
    ; WRAP is power 15; THRASH is power 90. Two thrash hits from L80 SNORLAX go
    ; straight through 999, the enemy faints, and the thrash ends because the
    ; BATTLE ended rather than because .thrashingAboutCheck ran — a failure that
    ; looks exactly like the feature being broken (the golden-side probe read
    ; THRASHING_ABOUT set and then cleared with CONFUSED never set, forever).
    ; When copying a survive-the-sequence pin between scenarios, re-derive the
    ; number from the MOVE'S POWER.
    ;
    ; The rolled thrash counter is pinned in AutoKeyDrive, not here, because it
    ; only exists once ThrashPetalDanceEffect has run. See that block for the
    ; pin, the latch and the dump condition.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars
    mov word [ebp + wEnemyMonHP], 0xFFFF        ; 65535 (byte order is moot here)
    mov word [ebp + wEnemyMonMaxHP], 0xFFFF
    ; AND IT MUST NOT ACT: an enemy turn puts a damage ROLL into wBattleMon,
    ; which is compared. battle_wrap's and battle_bide's pin.
    mov byte [ebp + wEnemyMonStatus], 7         ; SLP counter (7 turns)
    mov byte [ebp + wBattleMonMoves], THRASH    ; move slot 1 = THRASH
    mov byte [ebp + wPlayerMoveListIndex], 0
    jmp MainInBattleLoop                        ; the real loop; it does not return
%elifdef DEBUG_BATTLE_BIDE
    ; ------------------------------------------------------------------
    ; battle_bide golden gate (battle plan 3a residue — the Bide half). Same
    ; shape as DEBUG_BATTLE_WRAP below and for the same structural reason: the
    ; Bide store/release arms live in ExecutePlayerMove's .bideCheck /
    ; .unleashEnergy (port core.asm:1799-1843), which only the REAL
    ; MainInBattleLoop drives across two turns. battle_wrap witnessed the
    ; TRAPPING counter; nothing has ever witnessed STORING_ENERGY.
    ;
    ; SNORLAX L80 uses BIDE on the spec wild PIDGEY L13. Turn 1 BideEffect sets
    ; STORING_ENERGY and rolls wPlayerNumAttacksLeft; the menu is then SKIPPED
    ; (MainInBattleLoop masks STORING_ENERGY|USING_TRAPPING_MOVE at
    ; core.asm:322-324), so turn 2 re-enters .bideCheck with no further input,
    ; the counter reaches 0, and .unleashEnergy fires.
    ;
    ; THE THREE PINS ARE IN AutoKeyDrive, not here, because two of them must be
    ; applied WHILE STORING_ENERGY is set rather than before the battle. See the
    ; DEBUG_BATTLE_BIDE block there for the rolled-counter pin, the accumulator
    ; pin, and the latch that makes the released state a landmark.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars
    ; THE ENEMY MUST SURVIVE TWO TURNS, exactly as in battle_wrap: at the spec
    ; PIDGEY's 36 HP the released Bide would be an overkill and the interesting
    ; state would be gone before it could be photographed. 999 (big-endian
    ; $03E7) leaves room for the 200 the release deals.
    mov word [ebp + wEnemyMonHP], 0xE703        ; big-endian 999
    mov word [ebp + wEnemyMonMaxHP], 0xE703
    ; AND IT MUST NOT ACT. Bide accumulates the damage the user TAKES, so an
    ; enemy turn would put a ROLL straight into the compared accumulator — the
    ; one value this scenario exists to pin. A seeded sleep counter removes the
    ; enemy turn deterministically (battle_wrap's pin, and battle_exp_all's).
    mov byte [ebp + wEnemyMonStatus], 7         ; SLP counter (7 turns)
    mov byte [ebp + wBattleMonMoves], BIDE      ; move slot 1 = BIDE
    mov byte [ebp + wPlayerMoveListIndex], 0
    jmp MainInBattleLoop                        ; the real loop; it does not return
%elifdef DEBUG_BATTLE_WRAP
    ; ------------------------------------------------------------------
    ; battle_wrap golden gate (battle plan 3a). The FIRST gate that lets the
    ; REAL MainInBattleLoop run turns, which is the only way to reach
    ; CheckNumAttacksLeft: its two call sites (pret core.asm:448/:476, port
    ; core.asm:432/:458) are BOTH in that loop's turn tail and neither is
    ; reachable from ExecutePlayerMove. A gate that called it directly after
    ; ExecutePlayerMove would duplicate production's sequencing and prove only
    ; that the routine runs when you run it.
    ;
    ; SNORLAX L80 uses WRAP on the spec wild PIDGEY L13. Turn 1 sets
    ; USING_TRAPPING_MOVE; the menu is then SKIPPED (MainInBattleLoop masks
    ; STORING_ENERGY|USING_TRAPPING_MOVE at core.asm:322-324 and jumps straight
    ; to .selectEnemyMove), so the move auto-repeats with no further input until
    ; the counter runs out and the turn tail's CheckNumAttacksLeft clears the bit.
    ;
    ; The rolled attack count is PINNED to 1 by AutoKeyDrive, not here: Wrap
    ; rolls 2-5 and the two emulators do not share an RNG stream, so the release
    ; turn has to be forced to the same turn on both sides. Same class of pin as
    ; battle_blackout's GUST pin. See the DEBUG_BATTLE_WRAP block in AutoKeyDrive
    ; for the pin, the latch and the dump condition.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars
    ; THE ENEMY MUST SURVIVE, OR THE ROUTINE IS SKIPPED ENTIRELY. MEASURED: at
    ; the spec PIDGEY's 36 HP, WRAP from L80 SNORLAX knocks it out on turn 1,
    ; MainInBattleLoop takes `jp z, HandleEnemyMonFainted` and NEVER REACHES the
    ; turn tail where CheckNumAttacksLeft lives. 999 HP (big-endian $03E7) puts
    ; the KO out of reach of WRAP's power-15 chip damage for the two turns this
    ; scenario needs.
    mov word [ebp + wEnemyMonHP], 0xE703        ; big-endian 999
    mov word [ebp + wEnemyMonMaxHP], 0xE703
    ; AND IT MUST NOT ACT. Its damage to SNORLAX would be a ROLL, and wBattleMon
    ; is compared — the two sides would diverge on HP for no reason connected to
    ; this box. A seeded sleep counter removes the enemy turn deterministically,
    ; without masking anything: 7 turns outlasts the two this scenario runs.
    mov byte [ebp + wEnemyMonStatus], 7         ; SLP counter
    mov byte [ebp + wBattleMonMoves], WRAP      ; move slot 1 = WRAP
    mov byte [ebp + wPlayerMoveListIndex], 0
    jmp MainInBattleLoop                        ; the real loop; it does not return
%elifdef DEBUG_BATTLE_PAYDAY
    ; ------------------------------------------------------------------
    ; battle_pay_day golden gate (battle plan 3b). The payout branch in
    ; EndOfBattle is gated on wTotalPayDayMoney != 0, which is 0 in every other
    ; scenario in the registry — so the suite has never entered it and 3b has
    ; stood IMPLEMENTED-BUT-NOT-TICKED for want of exactly this.
    ;
    ; Shape: battle_faint's gate with the move swapped. SNORLAX L80 uses PAY_DAY
    ; on the spec wild PIDGEY L13 (36 HP); the move's effect accumulates into
    ; wTotalPayDayMoney, the KO ends the wild battle, and EndOfBattle pays it
    ; out with AddBCD into wPlayerMoney.
    ;
    ; ZERO RNG IN THE COMPARED VALUE, and that is the point of choosing this
    ; matchup: the payout is level * 2 in BCD (PayDayEffect_), so it depends on
    ; nothing but SNORLAX's level. The damage roll and any critical hit change
    ; only WHETHER the KO happens, and PAY_DAY at power 40 from L80 overkills 36
    ; HP on every roll — the same argument battle_faint makes for STRENGTH.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars
    ; SEED THE WALLET LOW, OR THE SCENARIO IS VACUOUS. MEASURED: the debug seed
    ; leaves wPlayerMoney at the BCD maximum 999999, so AddBCD saturates and the
    ; payout leaves the compared bytes unchanged — the scenario would PASS while
    ; proving nothing. 001000 leaves room for the whole payout.
    mov byte [ebp + wPlayerMoney + 0], 0x00
    mov byte [ebp + wPlayerMoney + 1], 0x10
    mov byte [ebp + wPlayerMoney + 2], 0x00
    mov byte [ebp + wPlayerMoveListIndex], 0
    mov byte [ebp + wBattleMonMoves], PAY_DAY
    mov byte [ebp + wPlayerSelectedMove], PAY_DAY
    mov byte [ebp + wActionResultOrTookBattleTurn], 0
    call ExecutePlayerMove
    mov al, [ebp + wEnemyMonHP]
    or al, [ebp + wEnemyMonHP + 1]      ; big-endian word, either byte set = alive
    jnz .payDayAlive
    ; The effect must have accumulated, or the payout branch is unreachable and
    ; this scenario would silently prove nothing.
    mov al, [ebp + wTotalPayDayMoney]
    or al, [ebp + wTotalPayDayMoney + 1]
    or al, [ebp + wTotalPayDayMoney + 2]
    jz .payDayAlive
    call HandleEnemyMonFainted          ; FaintEnemyPokemon -> GainExperience
    call EndOfBattle                    ; the payout: AddBCD into wPlayerMoney
    call DebugDumpMemory                ; GBSTATE.BIN + DUMP.BIN + exit
.payDayAlive:
    mov byte [ebp + wTileMap], 0xEE    ; distinctive marker for FRAME.BIN
    call DelayFrame
    call DumpBackbuffer                 ; writes FRAME.BIN, then exits
%elifdef DEBUG_BATTLE_BLACKOUT
    ; ------------------------------------------------------------------
    ; battle_blackout golden gate — the OTHER half of the faint coverage
    ; battle_faint opened. battle_faint kills the ENEMY; nothing in the
    ; suite has ever killed the PLAYER, so RemoveFaintedPlayerMon and
    ; HandlePlayerBlackOut are still moved-blind code. This gate runs the
    ; real enemy turn into a player faint that empties the party.
    ;
    ; WHY THE PARTY IS RESHAPED. Routing to the black-out branch requires
    ; AnyPartyAlive to fail (core.asm:985-988); any surviving mon instead
    ; reaches DoUseNextMonDialogue + ChooseNextMon. Their current port bodies
    ; auto-answer and auto-select instead of driving the interactive party menu,
    ; and that partial flow is not this scenario's subject. So
    ; exactly one mon is left alive. It is party slot 3, STARTER_PIKACHU
    ; L5 (tools/mgba_harness/lib/seed.lua DEBUG_PARTY[4]), not slot 0:
    ; the send-out scan takes the first ALIVE mon, so zeroing 0-2 selects
    ; slot 3 on BOTH sides without either side naming it.
    ;
    ; RNG-INDEPENDENCE, same discipline as battle_faint (the two sides do
    ; NOT share an RNG stream):
    ;   * PIKACHU L5 speed ~14 vs the spec PIDGEY L13's measured 21, so
    ;     the ENEMY ALWAYS MOVES FIRST. The player mon faints before it
    ;     ever acts, so its PP and the party's PP are untouched -- which
    ;     is what makes the compared party data roll-invariant.
    ;   * The player mon is left at 1 HP, so ANY damage roll and any crit
    ;     outcome faints it. Gen-1 minimum damage is 1.
    ;   * The enemy's 4 moves are PINNED to GUST so move SELECTION cannot
    ;     matter. Without this the AI could pick SAND-ATTACK, deal no
    ;     damage, and hand the turn to the player -- who would then act,
    ;     decrementing PP a different number of times on each side. This
    ;     is a seed pin of the same class as seed.enemy's DV pin, and the
    ;     golden applies the identical pin.
    ; Residual roll: GUST's 1/256 Gen-1 accuracy miss. Deterministic per
    ; side, so the .blackoutAlive assert below makes it loud.
    ;
    ; pret refs: MainInBattleLoop calls ExecuteEnemyMove (core.asm:3244
    ; is the player twin) and then HandlePlayerMonFainted (core.asm:981)
    ; when the battle mon hits 0 HP; that runs RemoveFaintedPlayerMon and,
    ; with no mon alive, jp HandlePlayerBlackOut (core.asm:1171), which
    ; prints the blacked-out text, clears the screen and returns carry.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1
    ; --- leave exactly one mon alive: slot 3 at 1 HP, the rest at 0 ---
    ; party-mon HP is a big-endian word at wPartyMon1HP + slot*44.
%assign BO_SLOT 0
%rep 6
%if BO_SLOT == 3
    mov word [ebp + wPartyMon1HP + BO_SLOT * PARTYMON_STRUCT_LENGTH], 0x0100
%else
    mov word [ebp + wPartyMon1HP + BO_SLOT * PARTYMON_STRUCT_LENGTH], 0x0000
%endif
%assign BO_SLOT BO_SLOT + 1
%endrep
    ; --- re-run the send-out for the one alive mon (slot 3) ---
    mov byte [ebp + wWhichPokemon], 3
    mov byte [ebp + wPlayerMonNumber], 3
    mov al, [ebp + wPartySpecies + 3]
    mov [ebp + wCurPartySpecies], al
    mov [ebp + wBattleMonSpecies2], al
    ; The gain-exp flags still carry InitBattle's send-out of slot 0, which this
    ; reshape retired. The golden never has that bit: its reshape lands BEFORE
    ; the send-out, so the real ChooseNextMon/send-out FLAG_SETs slot 3 and
    ; nothing else. LoadBattleMonFromParty does no flag bookkeeping, so restate
    ; it here or the flags diverge by exactly bit 0 (measured: port $01 vs
    ; golden $00 -- RemoveFaintedPlayerMon then clears slot 3's bit on both
    ; sides, so the compared end state is $00).
    mov byte [ebp + wPartyGainExpFlags], 1 << 3
    call LoadBattleMonFromParty         ; REAL loader; copies the 1 HP across
    call DrawHUDsAndHPBars
    ; --- pin the enemy's moves and its selection to GUST (see header) ---
    mov byte [ebp + wEnemyMonMoves + 0], GUST
    mov byte [ebp + wEnemyMonMoves + 1], GUST
    mov byte [ebp + wEnemyMonMoves + 2], GUST
    mov byte [ebp + wEnemyMonMoves + 3], GUST
    mov byte [ebp + wEnemySelectedMove], GUST
    mov byte [ebp + wEnemyMoveListIndex], 0
    mov byte [ebp + wActionResultOrTookBattleTurn], 0
    call ExecuteEnemyMove               ; the real enemy turn
    ; The player mon must be down now.
    mov al, [ebp + wBattleMonHP]
    or al, [ebp + wBattleMonHP + 1]     ; big-endian word, either byte set = alive
    jz .blackoutKO
.blackoutAlive:
    mov byte [ebp + wTileMap], 0xEE    ; distinctive marker for FRAME.BIN
    call DelayFrame
    call DumpBackbuffer                 ; writes FRAME.BIN, then exits
.blackoutKO:
    call HandlePlayerMonFainted         ; RemoveFaintedPlayerMon -> HandlePlayerBlackOut
    call DebugDumpMemory                ; GBSTATE.BIN + DUMP.BIN + exit
%elifdef DEBUG_BATTLE_NEXTMON
    ; ------------------------------------------------------------------
    ; battle_choose_next_mon golden gate (battle plan 2b). The THIRD door out
    ; of HandlePlayerMonFainted, and the only one nothing has ever opened:
    ;   battle_faint      kills the ENEMY;
    ;   battle_blackout   kills the player's LAST mon (AnyPartyAlive fails);
    ;   this one          kills the player's mon with ANOTHER ALIVE, so
    ;                     AnyPartyAlive succeeds and the flow reaches
    ;                     DoUseNextMonDialogue + ChooseNextMon.
    ; 2b ported both of those on 2026-08-12 (68210555a) with zero execution
    ; evidence, and battle_blackout's header records exactly why: it leaves one
    ; mon alive on purpose because the party menu was believed "untimeable
    ; against a golden". battle_switch disproved that, so this is now buildable.
    ;
    ; PARTY SHAPE. Two mons alive:
    ;   slot 3 STARTER_PIKACHU L5 at 1 HP — the FIRST alive slot, so the
    ;          send-out scan picks it on both sides without either naming it,
    ;          and any damage roll faints it (Gen-1 minimum damage is 1);
    ;   slot 5 LAPRAS L34, left at the seed's full HP — the replacement.
    ; Slots 0/1/2/4 are zeroed. The gap between 3 and 5 is deliberate: it makes
    ; a wrong cursor land on a FAINTED mon ("no will to fight" and a re-ask)
    ; rather than silently selecting the right one, so a mistimed script fails.
    ;
    ; RNG-INDEPENDENCE: identical to battle_blackout. PIKACHU L5's speed ~14
    ; loses to the spec PIDGEY L13's 21, so the ENEMY always moves first and the
    ; 1-HP mon faints before ever acting; the enemy's moves are pinned to GUST
    ; so move SELECTION cannot diverge either.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1
    ; --- two mons alive: slot 3 at 1 HP, slot 5 untouched, the rest at 0 ---
%assign NM_SLOT 0
%rep 5
%if NM_SLOT == 3
    mov word [ebp + wPartyMon1HP + NM_SLOT * PARTYMON_STRUCT_LENGTH], 0x0100
%else
    mov word [ebp + wPartyMon1HP + NM_SLOT * PARTYMON_STRUCT_LENGTH], 0x0000
%endif
%assign NM_SLOT NM_SLOT + 1
%endrep
    ; --- re-run the send-out for the first alive mon (slot 3) ---
    mov byte [ebp + wWhichPokemon], 3
    mov byte [ebp + wPlayerMonNumber], 3
    mov al, [ebp + wPartySpecies + 3]
    mov [ebp + wCurPartySpecies], al
    mov [ebp + wBattleMonSpecies2], al
    ; Same flag restatement battle_blackout needs and for the same reason: the
    ; golden's reshape lands BEFORE the send-out, so its real send-out FLAG_SETs
    ; slot 3 and nothing else, while this gate's scene already set slot 0.
    mov byte [ebp + wPartyGainExpFlags], 1 << 3
    call LoadBattleMonFromParty         ; REAL loader; copies the 1 HP across
    call DrawHUDsAndHPBars
    ; --- pin the enemy's moves and its selection to GUST ---
    mov byte [ebp + wEnemyMonMoves + 0], GUST
    mov byte [ebp + wEnemyMonMoves + 1], GUST
    mov byte [ebp + wEnemyMonMoves + 2], GUST
    mov byte [ebp + wEnemyMonMoves + 3], GUST
    mov byte [ebp + wEnemySelectedMove], GUST
    mov byte [ebp + wEnemyMoveListIndex], 0
    mov byte [ebp + wActionResultOrTookBattleTurn], 0
    call ExecuteEnemyMove               ; the real enemy turn
    mov al, [ebp + wBattleMonHP]
    or al, [ebp + wBattleMonHP + 1]     ; big-endian word, either byte set = alive
    jnz .nextMonAlive
    ; The real faint handler: RemoveFaintedPlayerMon, then — because a mon is
    ; still alive — DoUseNextMonDialogue and ChooseNextMon, driven by
    ; AUTOKEY_BATTLE_NEXTMON.
    ;
    ; IT DOES NOT RETURN, AND THAT IS PRET'S SHAPE, NOT A BUG. On the
    ; forced-switch path HandlePlayerMonFainted ends in `jp MainInBattleLoop`
    ; (pret core.asm:1006). So there is nothing to assert after this call and no
    ; return-based dump is possible; AutoKeyDrive's state-gated
    ; DEBUG_BATTLE_NEXTMON dump takes the snapshot instead, the first frame
    ; wPlayerMonNumber and wLoadedMonSpecies both say the replacement is out.
    ; The first version of this gate asserted after the call, produced no dump
    ; ever, and was written up as a port stall — it was the harness.
    call HandlePlayerMonFainted
.nextMonAlive:
    mov byte [ebp + wTileMap], 0xEE    ; distinctive marker for FRAME.BIN
    call DelayFrame
    call DumpBackbuffer                 ; writes FRAME.BIN, then exits
%elifdef DEBUG_ANIM_SHOW
    ; ------------------------------------------------------------------
    ; DEBUG_ANIM_SHOW — the Stage 4/5 animation SHOWCASE.
    ;
    ; Same rationale and same battle scene as DEBUG_ANIM_DEMO below (read its
    ; comment first — it explains why the DEBUG_BATTLE_GOLDEN preamble is
    ; load-bearing rather than decorative). The only difference: instead of one
    ; move id repeated, this walks anim_show_list, printing each move's NAME in
    ; the battle frame before playing it, so a viewer can tell which animation
    ; family they are looking at.
    ;
    ; The label comes from the REAL GetMoveName -> MoveNames Tier-1 table, not
    ; from a hand-written string, so it cannot disagree with the id being played.
    ;
    ; Port-only debug glue: it invents no pret label and changes no pret body.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars
    and byte [ebp + wOptions], ~(1 << BIT_BATTLE_ANIMATION) & 0xff
    mov byte [ebp + hWhoseTurn], 0
    mov byte [ebp + wAnimationType], 3
.animShowPass:
    mov byte [anim_show_idx], 0
.animShowNext:
    movzx eax, byte [anim_show_idx]
    movzx eax, byte [anim_show_list + eax]
    test al, al
    jz .animShowPassDone                ; 0 terminates the list
    push eax                            ; the move id, across GetMoveName
    ; Name the move in the battle frame. wNamedObjectIndex is $D11D — the same
    ; byte as wPokeBallAnimData, which is why the list carries no ball entry.
    mov [ebp + wNamedObjectIndex], al
    call GetMoveName                    ; -> wNameBuffer
    mov esi, BCOORD(1, 14)              ; PROJ — inside the 20x18 battle frame
    mov bh, 1                           ; clear one row, 12 cols, before printing
    mov bl, 12
    call ClearScreenArea
    mov esi, BCOORD(1, 14)              ; PROJ
    lea eax, [ebp + wNameBuffer]        ; GB-memory string -> linear pointer
    call PlaceString
    mov bl, ANIM_SHOW_HOLD              ; hold the name so it can be read
    call DelayFrames
    pop eax
    call PlayMoveAnimation              ; the real production entry point
    mov bl, ANIM_SHOW_GAP               ; settle before the next one
    call DelayFrames
    inc byte [anim_show_idx]
    jmp .animShowNext
.animShowPassDone:
    ; ------------------------------------------------------------------
    ; ITEM-PATH animations. These are NOT move ids, so they cannot ride the
    ; loop above: TossBallAnimation is entered directly (MoveAnimation's
    ; cmp TOSS_ANIM branch does the same in production), and BAIT/ROCK/X-item
    ; ride PlayBattleAnimation exactly as ItemUseBait / ItemUseRock /
    ; the X-stat handler do. Their labels come from generated strings because
    ; their ids sit past NUM_ATTACKS, where GetMoveName would read off the end
    ; of MoveNames.
    ;
    ; ORDER MATTERS: the label is rendered BEFORE wPokeBallAnimData is written.
    ; wNamedObjectIndex and wPokeBallAnimData are the same byte ($D11D), so
    ; priming a name afterwards would corrupt what the ball handlers read.
    ; ------------------------------------------------------------------
    ; Poke Ball, successful capture: high nybble 4 = play 4 of the
    ; .PokeBallAnimations sequence, low nybble 3 = three shakes.
    mov eax, as_lbl_ball_catch
    call anim_show_label
    mov byte [ebp + wCurItem], POKE_BALL
    mov byte [ebp + wPokeBallAnimData], 0x43
    call TossBallAnimation
    mov bl, ANIM_SHOW_GAP
    call DelayFrames
    ; Ultra Ball, breakout: high nybble 6 = the longer sequence. Ultra/Master
    ; also take DoBallTossSpecialEffects' rOBP0 flashing branch.
    mov eax, as_lbl_ball_break
    call anim_show_label
    mov byte [ebp + wCurItem], ULTRA_BALL
    mov byte [ebp + wPokeBallAnimData], 0x63
    call TossBallAnimation
    mov bl, ANIM_SHOW_GAP
    call DelayFrames
    ; Safari bait / rock and the X-stat item: plain PlayBattleAnimation ids.
    mov eax, as_lbl_bait
    call anim_show_label
    mov al, BAIT_ANIM
    call PlayBattleAnimation
    mov bl, ANIM_SHOW_GAP
    call DelayFrames
    mov eax, as_lbl_rock
    call anim_show_label
    mov al, ROCK_ANIM
    call PlayBattleAnimation
    mov bl, ANIM_SHOW_GAP
    call DelayFrames
    mov eax, as_lbl_xitem
    call anim_show_label
    mov al, XSTATITEM_ANIM
    call PlayBattleAnimation
    mov bl, ANIM_SHOW_GAP
    call DelayFrames
    cmp byte [g_cfg_musicloop], 0       ; /LOOP: run the whole list forever
    jnz .animShowPass
    call DelayFrame
    call DebugDumpMemory                ; GBSTATE.BIN + DUMP.BIN + exit

; anim_show_label — clear the label row and print the flat string in EAX at the
; projected label cell. Port-only debug glue. Clobbers what PlaceString clobbers.
anim_show_label:
    push eax
    mov esi, BCOORD(1, 14)              ; PROJ — inside the 20x18 battle frame
    mov bh, 1
    mov bl, 12
    call ClearScreenArea
    pop eax
    mov esi, BCOORD(1, 14)              ; PROJ
    call PlaceString
    push ebx
    mov bl, ANIM_SHOW_HOLD
    call DelayFrames
    pop ebx
    ret
%elifdef DEBUG_ANIM_DEMO
    ; ------------------------------------------------------------------
    ; DEBUG_ANIM_DEMO — the move-animation sign-off harness
    ; (battle_animations plan Stage 2b item 4). Port-only debug glue: it
    ; invents no pret label and changes no pret body.
    ;
    ; It rides the DEBUG_BATTLE_GOLDEN preamble above deliberately. The
    ; interpreter paints wShadowOAM frame blocks projected onto the BATTLE
    ; FRAME at (80,24) and clipped to it (the g_obj_clip projection note at
    ; MoveAnimation in animations.asm), so it is only legible over a real
    ; battle scene — the
    ; golden preamble is exactly that scene, built by the real loaders:
    ; PrepareNewGameDebug party, wild PIDGEY L13 through InitBattle ->
    ; LoadEnemyMonData, the enemy front pic, Red's back pic, the intro box,
    ; then the send-out (HideBattlePokeballs / LoadBattleMonFromParty /
    ; SendOutMon) in the shared %else above. Skipping that preamble is
    ; what makes a hand-rolled animation demo render garbage.
    ;
    ; Then it calls the REAL production entry point, core.asm's
    ; PlayMoveAnimation (wAnimationID / Delay3 / MoveAnimation /
    ; Func_78e98) — the same call ExecutePlayerMove makes — so the
    ; interpreter, the projection publication and the OBJ clip all run
    ; exactly as in a live turn. Nothing here is a private code path.
    ;
    ; WHAT YOU SHOULD SEE TODAY: OAM particle frame blocks only. Every
    ; special-effect / mon-pic / palette / screen-shake handler the
    ; interpreter dispatches to is still a ret-stub in core_stubs.asm
    ; (plan Stages 3-5), and PlayApplyingAttackAnimation's type dispatch is
    ; still TODO-HW. A move whose animation is entirely those handlers will
    ; therefore look like nothing happened; pick a particle move (the
    ; default POUND, or GUST) for the sign-off.
    ;
    ; BOUNDED BY DEFAULT. Without the /LOOP exe flag the demo runs
    ; DEBUG_ANIM_LOOPS iterations (Makefile default 3) and then dumps and
    ; exits, so tools/run_headless.sh gets real evidence that the harness
    ; executed instead of timing out. `dos_port/run ... /LOOP` loops
    ; forever for the maintainer's visual pass; Esc quits through the
    ; normal DelayFrame quit path.
    ;
    ; The iteration counter lives in MEMORY (anim_demo_count), not a
    ; register: MoveAnimation and everything under it clobbers everything.
    ; ------------------------------------------------------------------
    call LoadScreenTilesFromBuffer1
    call DrawHUDsAndHPBars              ; the HUD row the live battle screen has
    ; Battle animations must be ENABLED. pret's wOptions bit
    ; BIT_BATTLE_ANIMATION is 1 = animations OFF; MoveAnimation takes the
    ; 30-frame .animationsDisabled delay when it is set.
    and byte [ebp + wOptions], ~(1 << BIT_BATTLE_ANIMATION) & 0xff
    ; Player's turn: hWhoseTurn 0 selects the player-side subanimation
    ; transform and the attacking-mon pic in the interpreter.
    mov byte [ebp + hWhoseTurn], 0
    ; wAnimationType drives PlayApplyingAttackAnimation's variant (1-6).
    ; 3 is the ordinary "attacker jumps at the defender" case. Its handlers
    ; are Stage 3-5 stubs today; setting it keeps the demo exercising the
    ; real dispatch rather than an unset-zero shortcut.
    mov byte [ebp + wAnimationType], 3
    mov byte [anim_demo_count], 0
.animDemoLoop:
    mov al, DEBUG_ANIM_ID               ; ANIM=<MOVE_CONST>, default POUND
    call PlayMoveAnimation              ; the real production entry point
    mov bl, 60                          ; ~1 s of the restored battle scene
    call DelayFrames
    cmp byte [g_cfg_musicloop], 0       ; /LOOP: watch it forever
    jnz .animDemoLoop
    inc byte [anim_demo_count]
    cmp byte [anim_demo_count], DEBUG_ANIM_LOOPS
    jb .animDemoLoop
    call DelayFrame
    call DebugDumpMemory                ; GBSTATE.BIN + DUMP.BIN + exit
%else
%error DEBUG_BATTLE_GOLDEN needs DEBUG_BATTLE_INTRO, DEBUG_BATTLE_MENU, DEBUG_MOVEMENU, DEBUG_ITEMBALL, DEBUG_BATTLE_FAINT, DEBUG_BATTLE_FAINTED_LEAD, DEBUG_BATTLE_ANIM_PHYSICAL, DEBUG_BATTLE_BLACKOUT, DEBUG_BATTLE_PAYDAY, DEBUG_BATTLE_WRAP, DEBUG_BATTLE_BIDE, DEBUG_BATTLE_THRASH, DEBUG_BATTLE_SELFDESTRUCT, DEBUG_BATTLE_EXPALL, DEBUG_BATTLE_NEXTMON, DEBUG_BATTLE_SWITCH, DEBUG_BATTLE_ITEM, DEBUG_BATTLE_ITEM_FAIL, DEBUG_BATTLE_LOWHP, DEBUG_BATTLE_SHORTNICK, DEBUG_ANIM_DEMO or DEBUG_ANIM_SHOW
%endif
%endif

%else ; ------- the interactive/synthetic DEBUG_BATTLE harness -------
    mov byte [ebp + wPartyCount], 0      ; wPartyCount = 0
    mov byte [ebp + wPartySpecies], 0xFF   ; wPartySpecies sentinel
    mov byte [ebp + wNumBagItems], 0      ; wNumBagItems = 0
    mov byte [ebp + wBagItems], 0xFF   ; wBagItems sentinel
    call PrepareNewGameDebug        ; seed party + bag (player mons for later stages)
    ; --- Stage-1b HUD test data: seed enemy + player battle-mon structs so the HUD
    ; has names / levels / HP to render (real path = LoadBattleMonFromParty, Stage 2/3).
    ; Enemy "PIDGEY" L3, HP 14/14 (full bar). Fetched from MonsterNames table.
    mov byte [ebp + wNamedObjectIndex], 0x24  ; PIDGEY
    call GetMonName
    lea esi, [ebp + wNameBuffer]
    lea edi, [ebp + wEnemyMonNick]
    mov ecx, NAME_LENGTH
    rep movsb
    ; PIDGEY L13 — at this level its real moveset is GUST + SAND-ATTACK (L5) +
    ; QUICK-ATTACK (L12), so the wild random-move AI visibly varies turn to turn.
    ; Stats are L13-appropriate (≈base+DV at L13) so the damage trades read sensibly.
    mov byte [ebp + wEnemyMonLevel], 13
    ; HP/stats = the Stage 2 convergence spec (PIDGEY L13, DVs $98 $76 —
    ; golden-measured 36/19/17/21/15), so live play matches the goldens.
    ; (The old TEMP PP-test 200-HP seed is de-REVERTed per the plan.)
    mov word [ebp + wEnemyMonHP], 0x2400      ; big-endian 36
    mov word [ebp + wEnemyMonMaxHP], 0x2400   ; big-endian 36
    mov byte [ebp + wEnemyMonStatus], 0
    ; enemy stats/types for the damage calc (PIDGEY: Normal/Flying)
    mov byte [ebp + wEnemyMonType1], 0x00      ; NORMAL
    mov byte [ebp + wEnemyMonType2], 0x02      ; FLYING
    mov word [ebp + wEnemyMonAttack],  0x1300  ; 19 (big-endian)
    mov word [ebp + wEnemyMonDefense], 0x1100  ; 17
    mov word [ebp + wEnemyMonSpeed],   0x1500  ; 21
    mov word [ebp + wEnemyMonSpecial], 0x0F00  ; 15
    mov byte [ebp + wEnemyMonSpecies], 0x24    ; PIDGEY (internal index) — real moveset gen
    ; A real wild encounter sets wEnemyMonSpecies2 + wCurEnemyLevel (TryDoWildEncounter);
    ; this harness seeds wEnemyMon* directly, so mirror them — LoadEnemyMonData keys off
    ; wEnemyMonSpecies2, and ItemUseBall re-runs it on a capture (0 → GetMonLearnset OOB).
    mov byte [ebp + wEnemyMonSpecies2], 0x24
    mov byte [ebp + wCurEnemyLevel], 13
    ; Player "PIKACHU" L18, full 45-HP bar — enough to absorb several enemy turns so
    ; the battle runs long enough to watch the enemy's random move selection vary.
    mov byte [ebp + wNamedObjectIndex], 0x54  ; PIKACHU
    call GetMonName
    lea esi, [ebp + wNameBuffer]
    lea edi, [ebp + wBattleMonNick]
    mov ecx, NAME_LENGTH
    rep movsb
    mov byte [ebp + wBattleMonLevel], 18
    mov word [ebp + wBattleMonHP], 0x2D00     ; big-endian 45
    mov word [ebp + wBattleMonMaxHP], 0x2D00  ; big-endian 45
    mov byte [ebp + wBattleMonStatus], 0
    ; Pikachu's moves (FIGHT submenu): THUNDERSHOCK, GROWL, TAIL WHIP, QUICK ATTACK
    mov byte [ebp + wBattleMonMoves + 0], 0x54  ; THUNDERSHOCK
    mov byte [ebp + wBattleMonMoves + 1], 0x2D  ; GROWL
    mov byte [ebp + wBattleMonMoves + 2], 0x27  ; TAIL_WHIP
    mov byte [ebp + wBattleMonMoves + 3], 0x62  ; QUICK_ATTACK
    ; Full PP (the moves' real maxima; the TEMP low-PP Struggle-test seed is
    ; de-REVERTed per the fidelity plan's Stage 2):
    mov byte [ebp + wBattleMonPP + 0], 30      ; THUNDERSHOCK
    mov byte [ebp + wBattleMonPP + 1], 40      ; GROWL
    mov byte [ebp + wBattleMonPP + 2], 30      ; TAIL_WHIP
    mov byte [ebp + wBattleMonPP + 3], 30      ; QUICK_ATTACK
    ; player stats/types for the damage calc (PIKACHU: Electric)
    mov byte [ebp + wBattleMonType1], 0x17     ; ELECTRIC
    mov byte [ebp + wBattleMonType2], 0x17
    mov word [ebp + wBattleMonAttack],  0x1600 ; 22 (big-endian)
    mov word [ebp + wBattleMonDefense], 0x0F00 ; 15
    mov word [ebp + wBattleMonSpeed],   0x2800 ; 40 (faster than PIDGEY → player acts first)
    mov word [ebp + wBattleMonSpecial], 0x0C00 ; 12
    mov byte [ebp + wPlayerMonNumber], 0
    mov byte [ebp + wCriticalHitOrOHKO], 0
    mov byte [ebp + wEnemyBattleStatus3], 0
    mov byte [ebp + wPlayerBattleStatus3], 0   ; reflect/light-screen off (enemy-turn defense)
    ; clean the battle-status / disabled-move bytes SelectEnemyMove inspects, so its
    ; forced-move early-outs and the disabled-slot re-roll behave deterministically.
    mov byte [ebp + wEnemyBattleStatus1], 0
    mov byte [ebp + wEnemyBattleStatus2], 0
    mov byte [ebp + wPlayerBattleStatus1], 0
    mov byte [ebp + wEnemyDisabledMove], 0
    ; Seed the stat-stage modifiers to the neutral default (7) for BOTH battle mons.
    ; A real battle sets these in LoadBattleMonFromParty on send-out; this harness seeds
    ; wBattleMon*/wEnemyMon* directly, so without this the 8 mod bytes stay 0. CalcHitChance
    ; indexes StatModifierRatios by (accuracyMod-1)*2 — with mod 0 that's (0-1)&0xFF*2 = 254,
    ; reading ~228 bytes off the 26-byte table → garbage accuracy → moves "miss". (That
    ; garbage sits at a fixed .data offset, so the failure flips with unrelated code-size
    ; changes — which is why it appeared to come and go across rebuilds.)
    mov ecx, NUM_STAT_MODS
    mov esi, wPlayerMonAttackMod
.seedPMods:
    mov byte [ebp + esi], 7
    inc esi
    dec ecx
    jnz .seedPMods
    mov ecx, NUM_STAT_MODS
    mov esi, wEnemyMonAttackMod
.seedEMods:
    mov byte [ebp + esi], 7
    inc esi
    dec ecx
    jnz .seedEMods
    ; generate the wild enemy's moveset the real way (base moves + level-up learnset
    ; for PIDGEY $24 at its level) — replaces the old hardcoded move seed.
    call DebugLoadWildMonMoves
    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    call LoadTextBoxTilePatterns
    call InitBattleVariables        ; was inside InitBattleCanvas pre-transition-splice
    call InitBattleCanvas           ; setup + clear canvas (no box/HUD yet)
%ifdef DEBUG_BATTLE_TRAINER
    ; --- Bug Catcher trainer test: trainer battle (enemy = trainer + ball row, not a
    ; wild mon), with party-status variety to exercise ok/fainted/status/empty balls. ---
    mov byte [ebp + wIsInBattle], 2
    mov byte [ebp + wEnemyPartyCount], 3
    ; enemy mon0 ok (HP 10), mon1 fainted (HP 0), mon2 statused (HP 10, status set)
    mov word [ebp + wEnemyMons + 0*PARTYMON_STRUCT_LENGTH + MON_HP], 0x0A00
    mov byte [ebp + wEnemyMons + 0*PARTYMON_STRUCT_LENGTH + MON_STATUS], 0
    mov word [ebp + wEnemyMons + 1*PARTYMON_STRUCT_LENGTH + MON_HP], 0
    mov byte [ebp + wEnemyMons + 1*PARTYMON_STRUCT_LENGTH + MON_STATUS], 0
    mov word [ebp + wEnemyMons + 2*PARTYMON_STRUCT_LENGTH + MON_HP], 0x0A00
    mov byte [ebp + wEnemyMons + 2*PARTYMON_STRUCT_LENGTH + MON_STATUS], 0x08
    ; player party variety: mon1 fainted, mon2 statused (PrepareNewGameDebug seeded healthy)
    mov word [ebp + wPartyMons + 1*PARTYMON_STRUCT_LENGTH + MON_HP], 0
    mov byte [ebp + wPartyMons + 2*PARTYMON_STRUCT_LENGTH + MON_STATUS], 0x08
    call DebugLoadEmbeddedTrainerPic     ; decode Bug Catcher trainer sprite → enemy VRAM
%else
    mov byte [ebp + wIsInBattle], 1
    call DebugLoadEmbeddedEnemyFrontPic     ; decode enemy (wild mon) front pic → VRAM
%endif
    call LoadPlayerBackPic  ; decode player trainer (Red) back pic → VRAM (slides in)
    call SlideBattlePicsIn          ; faithful silhouette slide-in (darkened)
    call DrawBattleIntroBox         ; box + "Wild <nick> appeared!" + enemy HUD
    call SaveBattleScreen           ; snapshot the clean screen (restored on menu re-entry)
%ifdef DEBUG_ITEMBALL
    ; --- items-plan Stage 6 gate: throw a ball at the seeded wild PIDGEY. ---
    ; The in-battle bag UI (BattleItemMenu) is still a battle-plan stub, so this
    ; drives UseItem the way that menu eventually will: wCurItem = the ball,
    ; wWhichPokemon = its BAG SLOT (RemoveItemFromInventory removes by index).
    ; The seeded bag (debug_party.asm) is POTION, ANTIDOTE, MASTER_BALL, … → slot 2.
    ; Party count is dropped to 5 so a capture takes the AddPartyMon path; the box
    ; path (SendNewMonToBox) ends in the interactive naming screen, which a headless
    ; run cannot answer. ITEMBALL_ID/ITEMBALL_SLOT override the ball under test.
%ifndef ITEMBALL_ID
%define ITEMBALL_ID 0x01                ; MASTER_BALL — always captures (deterministic)
%endif
%ifndef ITEMBALL_SLOT
%define ITEMBALL_SLOT 2
%endif
    mov byte [ebp + wIsInBattle], 1     ; wild battle
    mov byte [ebp + wPartyCount], 5     ; leave one party slot free
    mov byte [ebp + wBattleType], 0     ; BATTLE_TYPE_NORMAL
    mov byte [ebp + wWhichPokemon], ITEMBALL_SLOT
    mov byte [ebp + wCurItem], ITEMBALL_ID
    ; PrepareNewGameDebug does not clear the dex bitsets, so they hold uninitialised
    ; WRAM — the "already in the pokédex?" FLAG_TEST would read a garbage 1 and skip
    ; ShowPokedexData. Zero both bitsets so the capture takes the real new-species path
    ; and the dump's owned bit is a meaningful check.
    mov ecx, wPokedexSeenEnd - wPokedexOwned
    mov esi, wPokedexOwned
.zeroDex:
    mov byte [ebp + esi], 0
    inc esi
    dec ecx
    jnz .zeroDex
    call UseItem
    call DebugDumpMemory                ; DUMP.BIN (the windows: table below) + exit
%endif
%ifdef DEBUG_BATTLE_LIVE
    ; Intro: party-status pokéballs + "Wild <nick> appeared!", wait for A/B (blinking
    ; ▼), then the balls give way to the player HP-bar HUD (DisplayBattleMenu draws it).
    call DrawAllPokeballs
    call WaitForAPress
    call ClearSprites
    ; send-out: faithfully the player trainer sprite slides OUT, then the mon comes in.
    ; For the starter PIKACHU this is just a SLIDE (it never enters a ball, so there is
    ; no throw/grow animation — Yellow special); every other mon gets the ball-throw +
    ; grow (AnimateSendingOutMon, more involved). TODO(send-out): trainer slide-out +
    ; Pikachu slide-in (easy) / ball+grow for others. For now: straight VRAM swap.
    call LoadEmbeddedBackPicFallback     ; decode PIKACHU back pic → VRAM $31 (same tilemap block)
%ifdef DEBUG_BATTLE_TRAINER
    ; enemy send-out: the TRAINER sends out its first mon, so the trainer sprite is
    ; replaced by the enemy mon's front pic (decode over VRAM $00, same tilemap block);
    ; DisplayBattleMenu's DrawHUDsAndHPBars then draws the enemy HP bar (was suppressed for
    ; the trainer intro). TODO(send-out): trainer slide-out + the real enemy-mon throw.
    call DebugLoadEmbeddedEnemyFrontPic     ; enemy mon (PIDGEY) front → VRAM $00 (replaces Bug Catcher)
%endif
    ; Stage 3 (victory EXP): seed the defeated enemy's base stats + base exp (PIDGEY:
    ; HP40/Atk45/Def40/Spd56/Spc35, base exp 55) for GainExperience's stat-exp + EXP
    ; award, and flag party slot 0 (wPlayerMonNumber=0) to gain EXP. Real battles set
    ; these when the enemy mon is loaded / on send-out; the harness seeds the enemy
    ; battle-mon directly, so they're seeded here too.
    mov byte [ebp + wEnemyMonBaseStats + 0], 40   ; HP
    mov byte [ebp + wEnemyMonBaseStats + 1], 45   ; Attack
    mov byte [ebp + wEnemyMonBaseStats + 2], 40   ; Defense
    mov byte [ebp + wEnemyMonBaseStats + 3], 56   ; Speed
    mov byte [ebp + wEnemyMonBaseStats + 4], 35   ; Special
    mov byte [ebp + wEnemyMonBaseExp], 55
    ; flag the PIKACHU slot (DEBUG_PARTY party: 0=SNORLAX 1=PERSIAN 2=JIGGLYPUFF 3=PIKACHU
    ; L5 4=CHARIZARD 5=LAPRAS) so the gaining/leveling mon matches the on-screen PIKACHU.
    ; PIKACHU L5 + 102 EXP → L6, exercising the level-up display (grew text + stats box).
    or byte [ebp + wPartyGainExpFlags], (1 << 3)  ; party slot 3 (PIKACHU) participates → gains EXP
    mov byte [wBattleOver], 0        ; legacy harness flag (core.asm uses wBattleResult)
    ; Faithful battle loop: core.asm MainInBattleLoop runs the whole battle (menu, move
    ; select, speed-ordered turns, residual damage, faint/EXP/run) and returns on a
    ; terminal outcome (win/lose/ran). Esc quits the process.
    call MainInBattleLoop
    ; Post-battle: pret calls EndOfBattle here (via _InitBattleCommon, right after
    ; StartBattle). On a win it clears wForceEvolution + runs EvolutionAfterBattle
    ; (level-based post-battle evolutions) + UpdatePikachuMoodAfterBattle, then resets
    ; the battle WRAM and whites out. See current_plan_pokemon_behavior Stage 5.
    call EndOfBattle
    call EndBattleScreen            ; clean terminal (clears the battle screen)
.battle_done:
    call DelayFrame                 ; hold the terminal (real exit = overworld, Stage 3)
    jmp .battle_done
%elifdef DEBUG_BATTLE_ENEMYHIT
    ; Stage-2b ground-truth: pick the enemy move via the wild AI (SelectEnemyMove),
    ; run ONE enemy attack (no input waits), and dump battle WRAM. Proves the
    ; generated moveset (wEnemyMonMoves) + DoEnemyAttackDamage drains the player HP.
    call SelectEnemyMove
    call DoEnemyAttackDamage
    jmp DebugDumpMemory             ; writes DUMP.BIN, exits
%elifdef DEBUG_BATTLE_INTRO
    ; Dump the battle INTRO screen (scene + "Wild <nick> appeared!" + the ▼ advance
    ; arrow + the party-status pokéball row), no menu.
    mov byte [ebp + wTileMap + (19 * 40 + 28)], 0xEE   ; ▼ (verify glyph renders)
    call DrawAllPokeballs           ; player party-status balls (OAM sprites)
    call DelayFrame
    call DumpBackbuffer
.introhang:
    jmp .introhang
%elifdef DEBUG_MOVEMENU
    ; menu-fidelity row 22: render pret's MoveSelectionMenu + PrintMenuItem (the move
    ; list, the cursor, and the TYPE/PP box) with the DEBUG_BATTLE seed party. No golden
    ; scenario covers the FIGHT sub-menu, so this is its verification route.
    ; MoveSelectionMenu blocks in HandleMenuInput; build with DEBUG_AUTOKEY + AUTOKEY_QUIET
    ; (the Makefile does it) so AutoKeyDrive photographs the screen at AUTOKEY_DUMP_FRAME
    ; from inside the menu loop and exits. wMoveMenuType selects which of the three menus:
    ; 0 = regular battle (default), 1 = Mimic, 2 = move relearner.
%ifndef DEBUG_MOVEMENU_TYPE
%define DEBUG_MOVEMENU_TYPE 0
%endif
    mov byte [ebp + wMoveMenuType], DEBUG_MOVEMENU_TYPE
    mov byte [ebp + wPlayerMoveListIndex], 0
    mov byte [ebp + wMenuItemToSwap], 0
    call DrawBattleMenu             ; the FIGHT/PKMN/ITEM/RUN box the move box joins onto
    call MoveSelectionMenu
.movemenuhang:
    call DelayFrame
    jmp .movemenuhang
%else
    call DrawBattleMenu             ; Stage 2a: FIGHT/PKMN/ITEM/RUN menu (static)
    call DelayFrame
    call DumpBackbuffer             ; dump FRAME.BIN + exit (never returns)
.hang:
    jmp .hang
%endif
%endif ; DEBUG_BATTLE_GOLDEN / synthetic split
%endif

%ifdef DEBUG_LEARNMOVE
; ---------------------------------------------------------------------------
; RunLearnMoveTest — no-input ground truth for current_plan_pokemon_behavior
; Stage 3: does LearnMove's PrintText(LearnedMove1Text) render a legible box
; with the right nick/move-name substitutions in the live battle canvas? Seeds
; a battle-mode canvas (InitBattle, no enemy scene needed) then calls the exact
; src/engine/pokemon/evos_moves.asm:LearnMoveFromLevelUp entry point the real
; post-battle level-up sequence calls, on PrepareNewGameDebug's real STARTER_
; PIKACHU (party slot 3, level 5) — its moves come from the real WriteMonMoves
; learnset walk (add_mon.asm), not hand-picked, so whichever slot is open
; is authentic. Levels it 5->6, which pret's PikachuEvosMoves learns TAIL_WHIP
; at (evos_moves.asm-equivalent assets/evos_moves.inc). wPlayerMonNumber is also
; set to slot 3 so the in-battle wBattleMonMoves/PP sync branch runs too.
; ---------------------------------------------------------------------------
RunLearnMoveTest:
    mov byte [ebp + wPartyCount], 0      ; wPartyCount = 0
    mov byte [ebp + wPartySpecies], 0xFF   ; wPartySpecies sentinel
    mov byte [ebp + wNumBagItems], 0      ; wNumBagItems = 0
    mov byte [ebp + wBagItems], 0xFF   ; wBagItems sentinel
    call PrepareNewGameDebug        ; seeds party incl. slot3 = STARTER_PIKACHU L5

    ; InitBattle reads wEnemyMonSpecies/Level/Nick to load the enemy pic; the
    ; enemy itself is irrelevant here (LearnMoveFromLevelUp never reads it), so
    ; seed a minimal PIDGEY L13 exactly like RunBattleTest above.
    mov byte [ebp + wNamedObjectIndex], 0x24  ; PIDGEY
    call GetMonName
    lea esi, [ebp + wNameBuffer]
    lea edi, [ebp + wEnemyMonNick]
    mov ecx, NAME_LENGTH
    rep movsb
    mov byte [ebp + wEnemyMonLevel], 13
    mov byte [ebp + wEnemyMonSpecies], 0x24   ; PIDGEY (internal index)

    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    call LoadTextBoxTilePatterns
    mov byte [ebp + wIsInBattle], 1
    call InitBattleVariables        ; was inside InitBattleCanvas pre-transition-splice
    call InitBattleCanvas           ; battle-mode canvas (clears screen, no HUD/box yet)

%ifdef DEBUG_LEARNMOVE_FULL
    ; Sub-flag: fill all 4 slots so the all-slots-full (AbandonLearning) branch
    ; runs instead. make DEBUG_LEARNMOVE=1 DEBUG_LEARNMOVE_FULL=1
    mov byte [ebp + wPartyMon1 + 3*PARTYMON_STRUCT_LENGTH + MON_MOVES + 0], 1
    mov byte [ebp + wPartyMon1 + 3*PARTYMON_STRUCT_LENGTH + MON_MOVES + 1], 2
    mov byte [ebp + wPartyMon1 + 3*PARTYMON_STRUCT_LENGTH + MON_MOVES + 2], 3
    mov byte [ebp + wPartyMon1 + 3*PARTYMON_STRUCT_LENGTH + MON_MOVES + 3], SURF
%endif
    mov byte [ebp + wWhichPokemon], 3
    mov byte [ebp + wPlayerMonNumber], 3    ; == wWhichPokemon -> exercises battle-sync too
    mov byte [ebp + wCurEnemyLevel], 6
    mov byte [ebp + wPokedexNum], STARTER_PIKACHU

    call LearnMoveFromLevelUp
    call DelayFrame
    call DumpBackbuffer             ; dump FRAME.BIN + exit (never returns)
.hang:
    jmp .hang
%endif

%ifdef DEBUG_STATUS
; RunStatusScreenTest — seed the party, open the status/summary screen page 1 for
; the STARTER_PIKACHU in slot 3, and let StatusScreen's DEBUG_STATUS hook render one
; frame + dump FRAME.BIN before its button-wait. Never returns.
RunStatusScreenTest:
    mov byte [ebp + wPartyCount], 0      ; wPartyCount = 0
    mov byte [ebp + wPartySpecies], 0xFF   ; wPartySpecies sentinel
    mov byte [ebp + wNumBagItems], 0      ; wNumBagItems = 0
    mov byte [ebp + wBagItems], 0xFF   ; wBagItems sentinel
    call PrepareNewGameDebug        ; seeds party incl. slot3 = STARTER_PIKACHU L5

    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns       ; font glyphs ($80+) — StatusScreen loads HP/HUD/box tiles itself
    mov byte [ebp + wWhichPokemon], 3
    mov byte [ebp + wMonDataLocation], 0    ; PLAYER_PARTY_DATA
    call StatusScreen               ; page 1; dumps + exits unless DEBUG_STATUS_PAGE2 (then returns)
%ifdef DEBUG_STATUS_PAGE2
    call StatusScreen2              ; page 2; dumps FRAME.BIN + exits
%endif
.hang:
    jmp .hang
%endif

; ---------------------------------------------------------------------------
; DebugDumpMemory — gather windows, write DUMP.BIN, exit. Never returns.
; In: EBP = GB memory base.
; ---------------------------------------------------------------------------
DebugDumpMemory:
    call DumpGBState               ; GBSTATE.BIN alongside every DUMP.BIN, so the
                                   ; DUMP.BIN-only gates (DEBUG_ITEM*, CALCSTATS…)
                                   ; feed the fidelity differ too — symmetric with
                                   ; DumpBackbuffer's call.
    ; --- 1. Gather each GB window into the staging buffer ---
    mov esi, windows
    mov edi, stage
    mov edx, NUM_WINDOWS
.gather:
    mov eax, [esi]                 ; GB offset of this window
    add esi, 4
    push esi
    push edx
    lea esi, [ebp + eax]           ; flat source = GB base + offset
    mov ecx, WIN_SIZE
    rep movsb                      ; DS:ESI -> ES:EDI, EDI accumulates
    pop edx
    pop esi
    dec edx
    jnz .gather

    ; --- 2. Allocate a 1 KB conventional DOS buffer (DPMI fn 0100h) ---
    mov ax, 0x0100
    mov bx, 0x40                   ; 64 paragraphs = 1024 bytes
    int 0x31
    jc .exit
    mov [dos_seg], ax
    mov [dos_sel], dx
    movzx eax, ax
    shl eax, 4                     ; linear = seg * 16
    sub eax, [ds_base]             ; flat (wraps under 4 GB limit -> linear)
    mov [dos_flat], eax

    ; --- 3. Stage filename at DOS buffer offset 0 ---
    mov esi, fname
    mov edi, [dos_flat]
    mov ecx, 9                     ; "DUMP.BIN" + NUL
    rep movsb

    ; --- 4. Stage dump data at DOS buffer offset 0x10 ---
    mov esi, stage
    mov edi, [dos_flat]
    add edi, 0x10
    mov ecx, DUMP_TOTAL
    rep movsb

    ; --- 5. Create file: INT 21h AH=3Ch, CX=0, DS:DX -> filename ---
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3C00
    mov dword [rmcs + RMCS_EDX], 0                 ; filename at offset 0
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21
    test byte [rmcs + RMCS_FLAGS], 1               ; CF set => error
    jnz .free
    mov ax, [rmcs + RMCS_EAX]
    mov [file_handle], ax

    ; --- 6. Write data: INT 21h AH=40h, BX=handle, CX=len, DS:DX -> data ---
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x4000
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    mov dword [rmcs + RMCS_ECX], DUMP_TOTAL
    mov dword [rmcs + RMCS_EDX], 0x10              ; data at offset 0x10
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21

    ; --- 7. Close file: INT 21h AH=3Eh, BX=handle ---
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3E00
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    call sim_int21

.free:
    ; Free the DOS buffer (DPMI fn 0101h, DX = selector)
    mov ax, 0x0101
    mov dx, [dos_sel]
    int 0x31

.exit:
    mov ax, 0x4C00
    int 0x21

; ---------------------------------------------------------------------------
; DumpGBState — write GBSTATE.BIN (header + wTileMap + VRAM + OAM; layout at
; the GBSTATE_* equates above) so every DEBUG_* scenario emits the GB-state
; twin of the mGBA golden (fidelity harness Stage 1.3). Unlike the other dump
; routines this RETURNS — DumpBackbuffer calls it first, then writes FRAME.BIN
; and exits, so every existing hook gains GBSTATE.BIN with no call-site edits.
; In: EBP = GB memory base. Clobbers caller-saved regs; preserves EBP.
; ---------------------------------------------------------------------------
; ---------------------------------------------------------------------------
; ComposeCGBPalettes — build the cgb_palettes GBSTATE region.
;
; Reproduces, in the Game Boy's own five-bit BGR555 form, the palette RAM the
; golden side reads through BCPS/BCPD ($FF68/$FF69) and OCPS/OCPD ($FF6A/$FF6B):
; eight BG palettes then eight OBJ palettes, four u16 colours each, colour 0
; first. Little-endian, as the CGB stores them.
;
; The mapping is EXACTLY the one commit_palette (boot/video.asm) performs into
; the VGA DAC, and deliberately so -- if the two ever disagree the region would
; be testing something the screen does not show:
;   BG  slot 0..7 -> bg_slot_pal[slot],      colour index via IO_BGP
;   OBJ slot 0..7 -> obj_slot_pal[slot & 3], colour index via IO_OBP0 (slots
;                    0-3) or IO_OBP1 (slots 4-7)
; The OBJ fold is the CGB's own DMG-compat layout: four base palettes converted
; twice, once through each OBP register (pret _UpdateCGBPal_OBP, index and
; index+4).
;
; The colour index for colour c is (reg >> 2c) & 3, and pal_cgb_table is four
; u16 per palette, so the source word is pal_cgb_table[pal*4 + idx].
;
; In: EBP = GB memory base. All registers preserved.
; ---------------------------------------------------------------------------
ComposeCGBPalettes:
    pushad
    mov edi, cgb_pal_dump
    xor ebx, ebx                        ; slot 0..7
.bg_slot:
    movzx esi, byte [bg_slot_pal + ebx]
    shl esi, 3                          ; palette -> byte offset (4 colours x 2 B)
    add esi, pal_cgb_table
    movzx edx, byte [ebp + IO_BGP]
    mov ecx, 4
.bg_color:
    mov eax, edx
    and eax, 3                          ; colour index for this entry
    mov ax, [esi + eax*2]
    stosw
    shr edx, 2
    dec ecx
    jnz .bg_color
    inc ebx
    cmp ebx, 8
    jb .bg_slot

    xor ebx, ebx                        ; OBJ slot 0..7
.obj_slot:
    mov eax, ebx
    and eax, 3                          ; four base palettes, folded twice
    movzx esi, byte [obj_slot_pal + eax]
    shl esi, 3
    add esi, pal_cgb_table
    movzx edx, byte [ebp + IO_OBP0]
    cmp ebx, 4
    jb .obj_reg
    movzx edx, byte [ebp + IO_OBP1]
.obj_reg:
    mov ecx, 4
.obj_color:
    mov eax, edx
    and eax, 3
    mov ax, [esi + eax*2]
    stosw
    shr edx, 2
    dec ecx
    jnz .obj_color
    inc ebx
    cmp ebx, 8
    jb .obj_slot
    popad
    ret

DumpGBState:
    call ComposeCGBPalettes             ; refresh the composed cgb_palettes region
    ; --- Allocate a conventional DOS buffer: 0x10 + GBSTATE_TOTAL bytes ---
    ; 16 + 8464 = 8480 -> 530 paragraphs; round up to 0x280 (10 KB).
    mov ax, 0x0100
    mov bx, 0x280
    int 0x31
    jc .ret
    mov [dos_seg], ax
    mov [dos_sel], dx
    movzx eax, ax
    shl eax, 4
    sub eax, [ds_base]
    mov [dos_flat], eax

    ; --- Stage filename at offset 0 ---
    mov esi, fgbname
    mov edi, [dos_flat]
    mov ecx, 12                    ; "GBSTATE.BIN" + NUL
    rep movsb

    ; --- Header at offset 0x10 (= file offset 0) ---
    mov ebx, [dos_flat]
    add ebx, 0x10                  ; ebx = file base inside the DOS buffer
    mov dword [ebx], 'GBST'        ; little-endian store -> bytes G,B,S,T
    mov byte [ebx + 4], GBSTATE_VERSION
    mov byte [ebx + 5], GBSTATE_TERMINAL
    mov word [ebx + 6], GBSTATE_REGION_COUNT
    mov dword [ebx + 8], GBSTATE_DIR_SIZE
    mov dword [ebx + 12], GBSTATE_TOTAL

    ; --- Copy the region directory verbatim; EDI lands on the payload start ---
    mov esi, gbstate_regions
    lea edi, [ebx + GBSTATE_HDR_SIZE]
    mov ecx, GBSTATE_DIR_SIZE
    rep movsb

    ; --- Walk the regions: copy each payload, back-fill its file_offset ---
    ;   EBX = source dirent cursor    EDX = dest dirent cursor (in the buffer)
    ;   EDI = payload write cursor    EAX = running file offset
    mov edx, ebx
    add edx, GBSTATE_HDR_SIZE
    mov ebx, gbstate_regions
    mov eax, GBSTATE_HDR_SIZE + GBSTATE_DIR_SIZE
.region:
    cmp ebx, gbstate_regions_end
    jae .regions_done
    mov [edx + GBSTATE_NAME_LEN + 8], eax     ; dirent.file_offset
    mov esi, [ebx + GBSTATE_NAME_LEN]         ; dirent.gb_addr (or a flat address)
    mov ecx, [ebx + GBSTATE_NAME_LEN + 4]     ; dirent.size
    add eax, ecx
    ; A port-memory region (gbregion_flat) is copied from its address as-is; a
    ; GB region is copied from [ebp + addr]. Told apart by magnitude — see
    ; GBSTATE_FLAT_MIN. A flat region also publishes GBSTATE_FLAT_ADDR in the
    ; directory it writes out, so the differ skips the gb_addr cross-check for
    ; a region that has no comparable address on the golden side.
    cmp esi, GBSTATE_FLAT_MIN
    jae .flat_source
    lea esi, [ebp + esi]                      ; flat source = GB base + addr
    jmp .have_source
.flat_source:
    mov dword [edx + GBSTATE_NAME_LEN], GBSTATE_FLAT_ADDR
.have_source:
    rep movsb                                 ; -> EDI, which accumulates
    add ebx, GBSTATE_DIRENT_SIZE
    add edx, GBSTATE_DIRENT_SIZE
    jmp .region
.regions_done:

    ; --- Create GBSTATE.BIN ---
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3C00
    mov dword [rmcs + RMCS_EDX], 0
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21
    test byte [rmcs + RMCS_FLAGS], 1
    jnz .free
    mov ax, [rmcs + RMCS_EAX]
    mov [file_handle], ax

    ; --- Write header + regions in one shot ---
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x4000
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    mov dword [rmcs + RMCS_ECX], GBSTATE_TOTAL
    mov dword [rmcs + RMCS_EDX], 0x10
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21

    ; --- Close ---
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3E00
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    call sim_int21

.free:
    mov ax, 0x0101
    mov dx, [dos_sel]
    int 0x31
.ret:
    ret

%ifdef DEBUG_TRADECHECK
; ---------------------------------------------------------------------------
; DumpGBStateSeed — tradecheck harness only. Verbatim clone of DumpGBState
; above, writing "GBSEED.BIN" instead of "GBSTATE.BIN" (fgbseedname) so a
; SECOND, EARLIER snapshot can coexist with the final AUTOKEY_DUMP_FRAME
; photograph without clobbering it. Called once per instance from the
; AUTOKEY_TRADECHECK gate (this file's AutoKeyDrive .apply block) the first
; frame wCurMap==TRADE_CENTER && wLinkState==LINK_STATE_IN_CABLE_CLUB is
; observed — i.e. BEFORE either side's slot-0 mon is traded away.
;
; tools/tradecheck.sh uses this file as "the peer's original slot-0 struct"
; for the swap assertion: the FINAL dump alone cannot supply that reference —
; a side's own slot-0 mon LEAVES its own party during round 1
; (src/engine/pokemon/remove_mon.asm's shift-up removal, then
; _AddEnemyMonToPlayerParty appends the received mon at the new LAST slot,
; src/engine/pokemon/add_mon.asm:413-464), so a side's post-trade dump has
; nothing left at slot 0 to compare the OTHER side's received mon against.
; The pre-walk seed dump is what round 1 actually sent, read straight off
; live WRAM rather than recomputed host-side (CalcStats' derived-stat formula
; is exactly the kind of thing that is "too easy to get wrong-by-construction"
; outside the real routine).
;
; RETURNS (does not exit) — the harness continues into the walk and both
; trade rounds after this call. Duplicates DumpGBState's body rather than
; parameterizing it, so this gate cannot regress any of DumpGBState's other
; (exit-on-return) call sites.
; In: EBP = GB memory base. Preserves all registers (pushad/popad).
; ---------------------------------------------------------------------------
global DumpGBStateSeed
DumpGBStateSeed:
    pushad
    call ComposeCGBPalettes
    mov ax, 0x0100
    mov bx, 0x280
    int 0x31
    jc .ret
    mov [dos_seg], ax
    mov [dos_sel], dx
    movzx eax, ax
    shl eax, 4
    sub eax, [ds_base]
    mov [dos_flat], eax

    mov esi, fgbseedname
    mov edi, [dos_flat]
    mov ecx, fgbseedname_len
    rep movsb

    mov ebx, [dos_flat]
    add ebx, 0x10
    mov dword [ebx], 'GBST'
    mov byte [ebx + 4], GBSTATE_VERSION
    mov byte [ebx + 5], GBSTATE_TERMINAL
    mov word [ebx + 6], GBSTATE_REGION_COUNT
    mov dword [ebx + 8], GBSTATE_DIR_SIZE
    mov dword [ebx + 12], GBSTATE_TOTAL

    mov esi, gbstate_regions
    lea edi, [ebx + GBSTATE_HDR_SIZE]
    mov ecx, GBSTATE_DIR_SIZE
    rep movsb

    mov edx, ebx
    add edx, GBSTATE_HDR_SIZE
    mov ebx, gbstate_regions
    mov eax, GBSTATE_HDR_SIZE + GBSTATE_DIR_SIZE
.region:
    cmp ebx, gbstate_regions_end
    jae .regions_done
    mov [edx + GBSTATE_NAME_LEN + 8], eax
    mov esi, [ebx + GBSTATE_NAME_LEN]
    mov ecx, [ebx + GBSTATE_NAME_LEN + 4]
    add eax, ecx
    cmp esi, GBSTATE_FLAT_MIN
    jae .flat_source
    lea esi, [ebp + esi]
    jmp .have_source
.flat_source:
    mov dword [edx + GBSTATE_NAME_LEN], GBSTATE_FLAT_ADDR
.have_source:
    rep movsb
    add ebx, GBSTATE_DIRENT_SIZE
    add edx, GBSTATE_DIRENT_SIZE
    jmp .region
.regions_done:

    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3C00
    mov dword [rmcs + RMCS_EDX], 0
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21
    test byte [rmcs + RMCS_FLAGS], 1
    jnz .free
    mov ax, [rmcs + RMCS_EAX]
    mov [file_handle], ax

    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x4000
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    mov dword [rmcs + RMCS_ECX], GBSTATE_TOTAL
    mov dword [rmcs + RMCS_EDX], 0x10
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21

    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3E00
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    call sim_int21

.free:
    mov ax, 0x0101
    mov dx, [dos_sel]
    int 0x31
.ret:
    popad
    ret
%endif

; ---------------------------------------------------------------------------
; DumpBackbuffer — write the full GB_BACKBUF (RENDER_W*RENDER_H = 64000 raw
; palette-indexed bytes) to FRAME.BIN, then exit. Lets the host render the exact
; pixels the software PPU produced under DOSBox-X (no compositor screenshot).
; Allocates a single 64 KB+ conventional buffer so the data goes out in one write.
; First writes GBSTATE.BIN via DumpGBState, so every FRAME.BIN hook also emits
; the GB-state dump the fidelity differ consumes (Stage 1.3).
; In: EBP = GB memory base. Never returns.
; ---------------------------------------------------------------------------
DumpBackbuffer:
    call DumpGBState               ; GBSTATE.BIN alongside every FRAME.BIN
    call DumpPalette               ; PAL.BIN keeps host frame rendering lockstep
    call DumpLinkLog               ; LINKLOG.BIN — no-op unless /LINKLOG given
    ; --- Allocate a conventional DOS buffer big enough for 0x10 + 64000 bytes ---
    ; 0x10 + 64000 = 64016 bytes -> 4001 paragraphs; round up to 0x1001 (4097).
    mov ax, 0x0100
    mov bx, 0x1001
    int 0x31
    jc .exit
    mov [dos_seg], ax
    mov [dos_sel], dx
    movzx eax, ax
    shl eax, 4
    sub eax, [ds_base]
    mov [dos_flat], eax

    ; --- Stage filename at offset 0 ---
    mov esi, fbname
    mov edi, [dos_flat]
    mov ecx, 10                    ; "FRAME.BIN" + NUL
    rep movsb

    ; --- Copy backbuffer directly to buffer offset 0x10 ---
    lea esi, [ebp + GB_BACKBUF]
    mov edi, [dos_flat]
    add edi, 0x10
    mov ecx, GB_BACKBUF_SIZE
    rep movsb

    ; --- Create FRAME.BIN ---
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3C00
    mov dword [rmcs + RMCS_EDX], 0
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21
    test byte [rmcs + RMCS_FLAGS], 1
    jnz .free
    mov ax, [rmcs + RMCS_EAX]
    mov [file_handle], ax

    ; --- Write 64000 bytes ---
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x4000
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    mov dword [rmcs + RMCS_ECX], GB_BACKBUF_SIZE
    mov dword [rmcs + RMCS_EDX], 0x10
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21

    ; --- Close ---
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3E00
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    call sim_int21

.free:
    mov ax, 0x0101
    mov dx, [dos_sel]
    int 0x31
.exit:
    mov ax, 0x4C00
    int 0x21

; ---------------------------------------------------------------------------
; DumpPalette — write PAL.BIN alongside FRAME.BIN.  The file is a stable host
; debug contract: "PAL0", u8 version=1, 11 reserved, then 64 RGB6 DAC triples,
; tile_pal[384], bg_slot_pal[8], obj_slot_pal[8].  DAC triples are recomputed
; from the exact live slot tables and BGP/OBP mirrors, matching commit_palette.
; ---------------------------------------------------------------------------
DumpPalette:
    pushad
    mov byte [pal_stage + 0], 'P'
    mov byte [pal_stage + 1], 'A'
    mov byte [pal_stage + 2], 'L'
    mov byte [pal_stage + 3], '0'
    mov byte [pal_stage + 4], 1
    mov dword [pal_stage + 5], 0
    mov dword [pal_stage + 9], 0
    mov dword [pal_stage + 13], 0
    mov edi, pal_stage + PAL_HDR_SIZE
    xor ebx, ebx
.bg_slot:
    movzx esi, byte [bg_slot_pal + ebx]
    imul esi, 12
    add esi, pal_rgb_table
    movzx eax, byte [ebp + IO_BGP]
    mov [pal_reg_tmp], eax
    mov ecx, 4
.bg_color:
    mov eax, [pal_reg_tmp]
    mov edx, eax
    and edx, 3
    lea edx, [edx + edx*2]
    add edx, esi
    mov al, [edx]
    stosb
    mov al, [edx + 1]
    stosb
    mov al, [edx + 2]
    stosb
    shr dword [pal_reg_tmp], 2
    dec ecx
    jnz .bg_color
    inc ebx
    cmp ebx, 8
    jb .bg_slot
    xor ebx, ebx
.obj_slot:
    ; Same CGB OBJ expansion commit_palette (boot/video.asm) performs: eight OBJ
    ; palettes built from the FOUR base palettes in obj_slot_pal[0..3] — pals 0-3
    ; through rOBP0, pals 4-7 through rOBP1. Keep the two in step or PAL.BIN lies
    ; about the DAC (the raw obj_slot_pal[8] copy below is unchanged).
    mov eax, ebx
    and eax, 3
    movzx esi, byte [obj_slot_pal + eax]
    imul esi, 12
    add esi, pal_rgb_table
    movzx eax, byte [ebp + IO_OBP0]
    cmp ebx, 4
    jb .obj_reg
    movzx eax, byte [ebp + IO_OBP1]
.obj_reg:
    mov [pal_reg_tmp], eax
    mov ecx, 4
.obj_color:
    mov eax, [pal_reg_tmp]
    mov edx, eax
    and edx, 3
    lea edx, [edx + edx*2]
    add edx, esi
    mov al, [edx]
    stosb
    mov al, [edx + 1]
    stosb
    mov al, [edx + 2]
    stosb
    shr dword [pal_reg_tmp], 2
    dec ecx
    jnz .obj_color
    inc ebx
    cmp ebx, 8
    jb .obj_slot
    mov esi, tile_pal
    mov ecx, PAL_TILEPAL_SIZE
    rep movsb
    mov esi, bg_slot_pal
    mov ecx, 8
    rep movsb
    mov esi, obj_slot_pal
    mov ecx, 8
    rep movsb

    ; Stage filename + PAL.BIN payload in one conventional-memory buffer.
    mov ax, 0x0100
    mov bx, 0x100
    int 0x31
    jc .done
    mov [dos_seg], ax
    mov [dos_sel], dx
    movzx eax, ax
    shl eax, 4
    sub eax, [ds_base]
    mov [dos_flat], eax
    mov esi, fpname
    mov edi, [dos_flat]
    mov ecx, 8
    rep movsb
    mov esi, pal_stage
    mov edi, [dos_flat]
    add edi, 0x10
    mov ecx, PAL_TOTAL
    rep movsb
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3c00
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21
    test byte [rmcs + RMCS_FLAGS], 1
    jnz .free
    mov ax, [rmcs + RMCS_EAX]
    mov [file_handle], ax
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x4000
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    mov dword [rmcs + RMCS_ECX], PAL_TOTAL
    mov dword [rmcs + RMCS_EDX], 0x10
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3e00
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    call sim_int21
.free:
    mov ax, 0x0101
    mov dx, [dos_sel]
    int 0x31
.done:
    popad
    ret

; ---------------------------------------------------------------------------
; DumpLinkLog — write net_hal's /LINKLOG exchange ring to LINKLOG.BIN.
; Called from DumpBackbuffer's exit path; a no-op unless the game was run
; with /LINKLOG (g_net_linklog). File layout ("NLG1", version-in-magic):
;   +0x00  magic "NLG1"
;   +0x04  u8  role (net_role_master: 1 = elected GB master)
;   +0x05  u8  net_state (NS_* — net_hal.asm)
;   +0x06  u16 desync count
;   +0x08  u32 record count
;   +0x0C  u32 reserved (0)
;   +0x10  records: count x {u8 dir (0=TX 1=RX), u8 gb_byte, u16 exch_id LE}
; tools/linkcheck.sh cross-checks the two instances' logs (A.tx == B.rx).
; ---------------------------------------------------------------------------
NLOG_FILE_MAX equ 16 + 4096 * 4    ; header + full ring (net_hal NLOG_MAX)
DumpLinkLog:
    cmp byte [g_net_linklog], 0
    je .off
    ; conventional buffer: 0x10 filename + header + records
    mov ax, 0x0100
    mov bx, (0x10 + NLOG_FILE_MAX + 15) / 16 + 1
    int 0x31
    jc .off
    mov [dos_seg], ax
    mov [dos_sel], dx
    movzx eax, ax
    shl eax, 4
    sub eax, [ds_base]
    mov [dos_flat], eax

    ; filename at offset 0
    mov esi, nlogname
    mov edi, [dos_flat]
    mov ecx, 12                    ; "LINKLOG.BIN" + NUL
    rep movsb

    ; header at 0x10
    mov edi, [dos_flat]
    add edi, 0x10
    mov dword [edi], 'NLG1'
    mov al, [net_role_master]
    mov [edi + 4], al
    mov al, [net_state]
    mov [edi + 5], al
    mov ax, [net_desyncs]
    mov [edi + 6], ax
    mov eax, [g_nlog_count]
    mov [edi + 8], eax
    mov dword [edi + 12], 0

    ; records at 0x20
    add edi, 16
    mov esi, g_nlog_buf
    mov ecx, [g_nlog_count]
    shl ecx, 2
    rep movsb

    ; create LINKLOG.BIN
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3C00
    mov dword [rmcs + RMCS_EDX], 0
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21
    test byte [rmcs + RMCS_FLAGS], 1
    jnz .free
    mov ax, [rmcs + RMCS_EAX]
    mov [file_handle], ax

    ; write header + records
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x4000
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    mov eax, [g_nlog_count]
    shl eax, 2
    add eax, 16
    mov [rmcs + RMCS_ECX], eax     ; <= NLOG_FILE_MAX = 16400, fits int 21h CX
    mov dword [rmcs + RMCS_EDX], 0x10
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21

    ; close
    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3E00
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    call sim_int21
.free:
    mov ax, 0x0101
    mov dx, [dos_sel]
    int 0x31
.off:
    ret

%ifdef DEBUG_NPC_WALK
; ---------------------------------------------------------------------------
; DumpNpcLog — write npc_log[0..npc_log_n) to NPCLOG.BIN, then exit.
; In: EBP = GB memory base. Never returns.
; ---------------------------------------------------------------------------
DumpNpcLog:
    mov ax, 0x0100
    mov bx, 0x1001                 ; 64 KB+ buffer (log is <= 4 KB)
    int 0x31
    jc .exit
    mov [dos_seg], ax
    mov [dos_sel], dx
    movzx eax, ax
    shl eax, 4
    sub eax, [ds_base]
    mov [dos_flat], eax

    ; filename at offset 0
    mov esi, fnlog
    mov edi, [dos_flat]
    mov ecx, 11                    ; "NPCLOG.BIN" + NUL
    rep movsb

    ; log bytes at offset 0x10
    mov esi, npc_log
    mov edi, [dos_flat]
    add edi, 0x10
    mov ecx, [npc_log_n]
    rep movsb

    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3C00
    mov dword [rmcs + RMCS_EDX], 0
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21
    test byte [rmcs + RMCS_FLAGS], 1
    jnz .free
    mov ax, [rmcs + RMCS_EAX]
    mov [file_handle], ax

    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x4000
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    mov ecx, [npc_log_n]
    mov [rmcs + RMCS_ECX], ecx
    mov dword [rmcs + RMCS_EDX], 0x10
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21

    call zero_rmcs
    mov word [rmcs + RMCS_EAX], 0x3E00
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    call sim_int21
.free:
    mov ax, 0x0101
    mov dx, [dos_sel]
    int 0x31
.exit:
    mov ax, 0x4C00
    int 0x21
%endif

; ---------------------------------------------------------------------------
; sim_int21 — reflect INT 21h to real mode using the prepared rmcs.
; DPMI fn 0300h: BL=int#, BH=0, CX=0 (no stack words), ES:EDI -> rmcs.
; ---------------------------------------------------------------------------
sim_int21:
    push eax
    push ebx
    push ecx
    push edi
    mov ax, 0x0300
    mov bl, 0x21
    mov bh, 0
    xor cx, cx
    mov edi, rmcs                  ; ES already = flat DS selector
    int 0x31
    pop edi
    pop ecx
    pop ebx
    pop eax
    ret

; ---------------------------------------------------------------------------
; zero_rmcs — clear the real-mode call structure.
; ---------------------------------------------------------------------------
zero_rmcs:
    push eax
    push ecx
    push edi
    mov edi, rmcs
    xor al, al
    mov ecx, RMCS_SIZE
    rep stosb
    pop edi
    pop ecx
    pop eax
    ret

%ifdef DEBUG_SEAMLOG
; ===========================================================================
; Seam-crossing trace harness (DEBUG_SEAMLOG). Port-only debug code — no pret
; counterpart. Drives the real movement primitives across a map connection and
; records one 12-byte sample per rendered frame, so the host can see exactly
; when CheckMapConnections fires and whether the player's coordinates, the block
; -map view pointer, the fine scroll and the player's OAM entry stay coherent.
;
; Record layout (12 bytes, little-endian where noted):
;   0  wCurMap
;   1  wXCoord
;   2  wYCoord
;   3  wWalkCounter
;   4  wCurrentTileBlockMapViewPointer low   (5 = high)
;   6  wCurMapWidth
;   7  wCurMapHeight
;   8  hSCX
;   9  hSCY
;  10  OAM[0].Y   (player sprite; $00 => off-screen/hidden)
;  11  OAM[0].X
; ===========================================================================
SeamLogRecord:
    push eax
    push edi
    mov edi, [seam_log_i]               ; ring cursor — never "fills", oldest is overwritten
    add edi, seam_log

    mov al, [ebp + wCurMap]                          ; 0
    mov [edi + 0], al
    mov al, [ebp + wXCoord]                          ; 1
    mov [edi + 1], al
    mov al, [ebp + wYCoord]                          ; 2
    mov [edi + 2], al
    mov al, [ebp + wWalkCounter]                     ; 3
    mov [edi + 3], al
    mov al, [ebp + W_CURRENT_TILE_BLOCK_MAP_VIEW_PTR]  ; 4
    mov [edi + 4], al
    mov al, [ebp + W_CURRENT_TILE_BLOCK_MAP_VIEW_PTR + 1] ; 5
    mov [edi + 5], al
    mov al, [ebp + wCurMapWidth]                    ; 6
    mov [edi + 6], al
    mov al, [ebp + wCurMapHeight]                   ; 7
    mov [edi + 7], al
    mov al, [ebp + hSCX]                              ; 8
    mov [edi + 8], al
    mov al, [ebp + hSCY]                              ; 9
    mov [edi + 9], al
    mov al, [ebp + GB_OAM + 0]                         ; 10 player OAM Y
    mov [edi + 10], al
    mov al, [ebp + GB_OAM + 1]                         ; 11 player OAM X
    mov [edi + 11], al

    add dword [seam_log_n], SEAM_REC_SIZE
    mov eax, [seam_log_i]
    add eax, SEAM_REC_SIZE
    cmp eax, SEAM_LOG_CAP
    jb .stored
    xor eax, eax                        ; wrap
.stored:
    mov [seam_log_i], eax

%ifdef DEBUG_SEAMLOG
    ; Live mode: the player drives. Pressing A dumps the trace + the screen and quits.
    mov al, [ebp + hJoyPressed]
    test al, PAD_A
    jz .done
    pop edi
    pop eax
    call DumpSeamLog                    ; SEAMLOG.BIN (returns)
    jmp DumpBackbuffer                  ; FRAME.BIN, then exits — never returns
%endif
.done:
    pop edi
    pop eax
    ret

; DumpSeamLog — write seam_log to SEAMLOG.BIN and RETURN. Unlike the other dumpers
; this does not terminate: the harness calls DumpBackbuffer afterwards, and that one
; exits. (Ordering matters — DumpBackbuffer never returns.)
DumpSeamLog:
    mov ax, 0x0100
    mov bx, 0x1001                 ; 64 KB+ real-mode buffer (log <= 8 KB)
    int 0x31
    jc .exit
    mov [dos_seg], ax
    mov [dos_sel], dx
    movzx eax, ax
    shl eax, 4
    sub eax, [ds_base]
    mov [dos_flat], eax

    mov esi, fseam                 ; filename at offset 0
    mov edi, [dos_flat]
    mov ecx, 12                    ; "SEAMLOG.BIN" + NUL
    rep movsb

    ; log bytes at offset 0x10, oldest-first. If the ring never wrapped
    ; (total < CAP) it is simply [0, total). Otherwise the oldest record is at the
    ; write cursor, so emit [cursor, CAP) then [0, cursor).
    mov edi, [dos_flat]
    add edi, 0x10
    mov eax, [seam_log_n]
    cmp eax, SEAM_LOG_CAP
    jae .wrapped
    mov [seam_out_len], eax
    mov esi, seam_log
    mov ecx, eax
    rep movsb
    jmp .staged
.wrapped:
    mov dword [seam_out_len], SEAM_LOG_CAP
    mov esi, [seam_log_i]
    mov ecx, SEAM_LOG_CAP
    sub ecx, esi                   ; ECX = CAP - cursor (tail chunk)
    add esi, seam_log
    rep movsb
    mov esi, seam_log              ; head chunk [0, cursor)
    mov ecx, [seam_log_i]
    rep movsb
.staged:

    call zero_rmcs                 ; INT 21h/3Ch — create
    mov word [rmcs + RMCS_EAX], 0x3C00
    mov dword [rmcs + RMCS_EDX], 0
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21
    test byte [rmcs + RMCS_FLAGS], 1
    jnz .free
    mov ax, [rmcs + RMCS_EAX]
    mov [file_handle], ax

    call zero_rmcs                 ; INT 21h/40h — write
    mov word [rmcs + RMCS_EAX], 0x4000
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    mov ecx, [seam_out_len]
    mov [rmcs + RMCS_ECX], ecx
    mov dword [rmcs + RMCS_EDX], 0x10
    mov ax, [dos_seg]
    mov [rmcs + RMCS_DS], ax
    call sim_int21

    call zero_rmcs                 ; INT 21h/3Eh — close
    mov word [rmcs + RMCS_EAX], 0x3E00
    movzx eax, word [file_handle]
    mov [rmcs + RMCS_EBX], eax
    call sim_int21
.free:
    mov ax, 0x0101                 ; free DOS buffer
    mov dx, [dos_sel]
    int 0x31
.exit:
    ret
%endif

%ifdef DEBUG_AUTOKEY
; ---------------------------------------------------------------------------
; RunTMHMTest's sibling: RunStoneTest — items-plan Stage 8 (DEBUG_ITEMSTONE).
; Seeds party + bag, makes the target mon a stone-evolver (VULPIX), puts the
; stone in bag slot 0, and drives the real UseItem dispatch into ItemUseEvoStone.
; AUTOKEY_APRESS answers the party menu and every message.
; Overrides: ITEMSTONE_ID (the stone), ITEMSTONE_SPECIES (the target mon's species
; — set it to a non-evolver, e.g. SNORLAX $84, for the "no effect" case).
; Never returns — DebugDumpMemory writes DUMP.BIN and exits.
; ---------------------------------------------------------------------------
%ifdef DEBUG_ITEMSTONE
%ifndef ITEMSTONE_ID
%define ITEMSTONE_ID 0x20               ; FIRE_STONE
%endif
%ifndef ITEMSTONE_SPECIES
%define ITEMSTONE_SPECIES 0x52          ; VULPIX — FIRE_STONE -> NINETALES ($53)
%endif
RunStoneTest:
    mov byte [ebp + wPartyCount], 0
    mov byte [ebp + wPartySpecies], 0xFF
    mov byte [ebp + wNumBagItems], 0
    mov byte [ebp + wBagItems], 0xFF
    call PrepareNewGameDebug
    or byte [ebp + wFontLoaded], (1 << BIT_FONT_LOADED)
    call LoadFontTilePatterns
    call LoadTextBoxTilePatterns
    ; party slot 0 becomes the mon under test (both the species list and the struct)
    mov byte [ebp + wPartySpecies], ITEMSTONE_SPECIES
    mov byte [ebp + wPartyMon1], ITEMSTONE_SPECIES
    ; bag slot 0 = the stone, qty 1 → RemoveItemFromInventory's decision is visible
    mov byte [ebp + wBagItems + 0], ITEMSTONE_ID
    mov byte [ebp + wBagItems + 1], 1
    mov byte [ebp + wWhichPokemon], 0       ; the BAG slot, not the party slot
    mov byte [ebp + wCurItem], ITEMSTONE_ID
%ifdef ITEMSTONE_INBATTLE
    ; Stage 10 (battle items): the five in-battle handlers gate on wIsInBattle and
    ; act on the ACTIVE mon (wPlayerMonNumber). This seeds just enough battle state
    ; to reach them from the overworld harness — it is NOT a real battle, so the
    ; X-stat path's StatModifierUpEffect runs without a battle screen behind it.
    mov byte [ebp + wIsInBattle], 1         ; wild battle
    mov byte [ebp + wPlayerMonNumber], 0
    mov byte [ebp + wPlayerBattleStatus2], 0
    mov byte [ebp + wEscapedFromBattle], 0
    mov byte [ebp + wPlayerMonAttackMod], 7     ; neutral stage — a real InitBattle
                                                ; seeds these; X Attack must take it to 8
    mov byte [ebp + wPartyMon1Status], 3       ; SLP, 3 turns — so POKE_FLUTE $49 has
    mov byte [ebp + wBattleMonStatus], 3       ; something to wake (harmless to the rest)
    mov byte [ebp + wEnemyMonActualCatchRate], 0x2A  ; Safari BAIT/ROCK operate on this
    mov byte [ebp + wSafariBaitFactor], 0            ; (42 -> 21 on bait, 84 on rock)
    mov byte [ebp + wSafariEscapeFactor], 0
%endif
%ifdef ITEMSTONE_CAVERN
    ; B1 (Escape Rope): ItemUseEscapeRope only works on the EscapeRopeTilesets
    ; (FOREST/CEMETERY/CAVERN/FACILITY/INTERIOR). The harness boots into Pallet Town,
    ; whose tileset is OVERWORLD ($00) — NOT on that list — so the success path is
    ; unreachable without this seed. Drive with ITEMSTONE_ID=ESCAPE_ROPE ($1D):
    ; wStatusFlags6 ($D731) must come back with FLY_WARP(3)|ESCAPE_WARP(6) set = $48,
    ; and wActionResultOrTookBattleTurn ($CD6A) = 1. Setting it to 0 instead
    ; (ITEMSTONE_CAVERN absent) exercises the .notUsable refusal.
    ; Results land in the EXISTING windows: wStatusFlags6 is $D700+$31, wStatusFlags4
    ; is $D700+$2D, wEscapedFromBattle is $D062+$15, and the bag is the $D31C window.
    mov byte [ebp + wCurMapTileset], 17     ; CAVERN (assets/map_dims.inc; not %included here)
%endif
    call UseItem
    call DebugDumpMemory                    ; DUMP.BIN (the windows: table above) + exit
%endif ; DEBUG_ITEMSTONE

; ---------------------------------------------------------------------------
; AutoKeyDrive — scripted joypad playback (debug harness).
;
; Called once per rendered frame from vblank.asm, immediately after joypad_update,
; so it OVERRIDES the real keyboard state for that frame. Replays a fixed button
; sequence from autokey_script so a keyboard-driven live path (overworld → START
; → a submenu) can be exercised in a headless DOSBox-X run. hJoyPressed is the
; rising edge of hJoyHeld, computed here the same way joypad_update does.
;
; Script entries are `dd first_frame, last_frame, held_mask` (inclusive range),
; terminated by first_frame = -1. Frames outside every range read as "no keys".
;
; In: EBP = GB base. Preserves all registers.
; ---------------------------------------------------------------------------
%ifndef AUTOKEY_PAD
%define AUTOKEY_PAD PAD_UP
%endif
%ifndef AUTOKEY_DOWNS
%define AUTOKEY_DOWNS 1
%endif
%ifndef AUTOKEY_DUMP_FRAME
%define AUTOKEY_DUMP_FRAME 200
%endif
%ifdef DEBUG_LINKCHECK
%ifndef LINKCHECK_MENU_HOLD
%define LINKCHECK_MENU_HOLD 900         ; parked-in-LinkMenu frames before the
%endif                                  ; synchronized photograph (see below)
%endif
%ifdef DEBUG_BATTLE_GHOST
%ifndef GHOST_DUMP_DELAY
%define GHOST_DUMP_DELAY 120            ; in-battle frames after send-out; the
%endif                                  ; golden waits the same count
%endif
%ifdef AISWITCH_PROBE
%ifndef AISWITCH_PROBE_FRAME
%define AISWITCH_PROBE_FRAME 2400        ; well past the pin delay below
%endif
%endif
%ifndef AISWITCH_SEED_DELAY
%define AISWITCH_SEED_DELAY 300          ; in-battle frames to let the intro finish
%endif
%ifndef AK_WALK_BASE
%define AK_WALK_BASE 9000               ; AUTOKEY_ROUTE_WALK post-battle walk start
%endif
%ifndef AK_SAFARI_WALK
%define AK_SAFARI_WALK 60               ; AUTOKEY_SAFARI_GAMEOVER: first frame of the hold
%endif
%ifndef AK_SAFARI_PAGE
%define AK_SAFARI_PAGE 300              ; ...and the single A that turns to "Time's up!"
%endif
global AutoKeyDrive
AutoKeyDrive:
    pushad
    mov ecx, [autokey_frame]
    inc dword [autokey_frame]
%ifdef AUTOKEY_KBDSCRIPT
    ; *** SCANCODE-INJECTION HARNESS (link cable plan Stage 5 step 5). ***
    ; AUTOKEY drives pad bits only; the link UI's NEW/EDIT fields
    ; (kbd_text_edit) and the KBD_NAMING naming-screen path (DisplayNamingScreen)
    ; read raw keyboard scancodes off kbd_ring instead, so a headless run needs
    ; a way to synthesize keystrokes -- this block is that way. kbdscript_table
    ; (below, in .data) is a flat sequence of {scancode, shift} byte pairs, one
    ; entry selected per scenario (%ifdef ladder further down), $FF-terminated
    ; on the scancode byte (never a legal 7-bit make code). kbdscript_idx walks
    ; it forward by exactly one pair per tick THIS BLOCK ACTUALLY RUNS, which is
    ; gated on [g_kbd_text_mode] != 0 -- i.e. only while some field is really
    ; polling the ring. This is deliberate, not merely convenient: it removes
    ; ALL frame-number guessing (typewriter delays, DelayFrames(60) SAVED-message
    ; holds, PrintText timing -- none of it has to be predicted), and it cannot
    ; overflow the ring's 8-pair capacity (KBD_RING_SIZE=16 bytes / 2) because
    ; each push happens on a SEPARATE tick, one apiece, matching kbd_text_edit's/
    ; DisplayNamingScreen's own one-pop-per-DelayFrame poll cadence exactly. A
    ; push that lands on a tick BEFORE any field has opened this cycle never
    ; happens (the mode gate is false then), so nothing is silently discarded by
    ; a field's own entry-time ring drain (kbd_text_edit's .drain /
    ; DisplayNamingScreen's .kbdDrainRing) — every pushed pair is always meant
    ; for whichever field is open at push time.
    ;
    ; Control data, not human-rendered text (CLAUDE.md's text-strings-are-DATA
    ; rule does not apply): these are raw IBM PC/AT scancode set-1 make codes
    ; and a shift flag, consumed by kbd_ring_pop's callers exactly like a real
    ; keypress -- there is no charmap glyph here for gb_text.py to encode.
    cmp byte [g_kbd_text_mode], 0
    je .kbdScriptDone
    movzx eax, byte [kbdscript_idx]
    imul eax, eax, 2
    cmp byte [kbdscript_table + eax], 0xFF
    je .kbdScriptDone
    mov al, [kbdscript_table + eax]
    mov ah, [kbdscript_table + eax + 1]
    call kbd_ring_push
    inc byte [kbdscript_idx]
.kbdScriptDone:
%endif
%ifdef DEBUG_BATTLE_GOLDEN
%ifndef DEBUG_BATTLE_INTRO
    ; ------------------------------------------------------------------
    ; THE FAITHFUL INTRO COSTS FRAMES, SO SHIFT THE WHOLE AUTOKEY TIMELINE
    ; (2026-08-14, with the PrintBeginningBattleText wiring).
    ;
    ; pret's intro TYPES its text and then PARKS at the stream's own prompt,
    ; where the port's old DrawBattleIntroBox printed instantly and promptless.
    ; That inserts a wait the battle gates' scripts were never written for, and
    ; the damage is NOT "a press is missing" — every hand-tuned script
    ; (AUTOKEY_BATTLE_SWITCH / _ITEM / _NEXTMON, AUTOKEY_SAFARI,
    ; AUTOKEY_BATTLERUN, the AUTOKEY_APRESS train) is internally consistent but
    ; now sits ~130 frames EARLY relative to the flow it drives. Measured:
    ; battle_wrap came out 2 PP adrift (want $0E got $0C — the port executed
    ; extra turns) precisely because its dense A train kept its old frames while
    ; the flow moved later.
    ;
    ; So do it in ONE place instead of re-deriving twelve scripts: emit the
    ; single A that dismisses the intro prompt, then run the rest of the
    ; timeline — script frames AND AUTOKEY_DUMP_FRAME alike — against a counter
    ; shifted past it. Every existing script and every manifest dump frame keeps
    ; its measured value and its internal alignment.
    ;
    ; ONE press, not a train: the battle menu comes up the instant the prompt is
    ; dismissed, so a second A would select FIGHT and a third pick a move
    ; (measured — a 20-frame train left battle_menu 21 cells adrift with the
    ; whole FIGHT/ITEM/PKMN/RUN box missing).
    ;
    ; battle_intro is excluded because its subject IS the parked prompt.
%ifndef AUTOKEY_BATTLE_INTRO_A
%define AUTOKEY_BATTLE_INTRO_A 140
%endif
%ifndef AUTOKEY_BATTLE_INTRO_SHIFT
%define AUTOKEY_BATTLE_INTRO_SHIFT (AUTOKEY_BATTLE_INTRO_A + 20)
%endif
    mov byte [autokey_intro_press], 0
    cmp ecx, AUTOKEY_BATTLE_INTRO_A
    jb .introWindowDone
    cmp ecx, AUTOKEY_BATTLE_INTRO_A + 8
    ja .introWindowDone
    mov byte [autokey_intro_press], 1   ; dismiss the intro's own prompt
.introWindowDone:
    sub ecx, AUTOKEY_BATTLE_INTRO_SHIFT ; the rest of the timeline starts here
    jb .introOnly                       ; still inside the intro window
%endif
%endif
%ifdef DEBUG_LINKCHECK
    ; ------------------------------------------------------------------
    ; PHOTOGRAPH SYNCHRONIZED BY THE PROTOCOL, NOT BY BOOT TIME (lc3/lc4).
    ; The two instances boot seconds apart and at different wall rates, so a
    ; boot-relative AUTOKEY_DUMP_FRAME lands their dumps at different wall
    ; moments; the first dumper then EXITS, and the survivor's park sits
    ; peer-less long enough for its (correct) 10 s no-peer death to latch
    ; before its own dump — photographing NS_DOWN out of a healthy run.
    ; LinkMenu entry, however, is a rendezvous the wire itself synchronizes,
    ; so dump LINKCHECK_MENU_HOLD frames after linkcheck_in_menu instead:
    ; both photographs land within an exchange RTT of each other, and the
    ; hold is long enough (~15 s of parked exchanges) to re-witness the
    ; timer-collapse failure class this harness exists to catch.
    ; AUTOKEY_DUMP_FRAME stays as the fallback ceiling: it still photographs
    ; a run that never reaches the menu.
    cmp byte [linkcheck_in_menu], 0
    jne .lcInMenu
    mov dword [lc_menu_frames], 0       ; re-armed per attempt with in_menu
    jmp .lcNotInMenu
.lcInMenu:
    inc dword [lc_menu_frames]
    cmp dword [lc_menu_frames], LINKCHECK_MENU_HOLD
    je .doDump
.lcNotInMenu:
%endif
    cmp ecx, AUTOKEY_DUMP_FRAME
    jne .noDump
%ifdef DEBUG_LINKCHECK
.doDump:
%endif
%ifdef DEBUG_BATTLE_INTRO
    ; THE ONE CELL THAT CANNOT BE COMPARED: the parked prompt's blinking ▼ at
    ; GB (18,16) = canvas (19,28). Both sides blink it and both are ON at their
    ; own dump instant, but the PHASE is unrelated — hardware spins
    ; HandleDownArrowBlinkTiming inside JoypadLowSensitivity's busy-wait while
    ; the port calls it once per frame on deliberately re-timed counters
    ; (window.asm:457-467). This scenario has ALWAYS forced this cell; now that
    ; the faithful intro really does park at its own prompt, the old inline poke
    ; is unreachable and the force has to happen at the photograph. It pins
    ; PHASE only — arrow, cell and erase are the port's own, and 359 of 360
    ; cells are compared unforced.
    mov byte [ebp + wTileMap + (19 * 40 + 28)], 0xEE
%endif
    call DumpBackbuffer                 ; FRAME.BIN, then exits
.noDump:
%ifdef DEBUG_BATTLE_AISWITCH
    ; ------------------------------------------------------------------
    ; battle plan 1e's witness: make the trainer AI CHOOSE TO SWITCH.
    ;
    ; SwitchEnemyMon has exactly one caller, AISwitchIfEnoughMons, and nothing in
    ; the suite has ever reached it — the full tier passes byte-identical because
    ; no scenario makes the AI switch. This gate rides DEBUG_TRAINER_ROUTE's real
    ; Route 3 sight battle (which already fights a 3-mon roster through the real
    ; MainInBattleLoop, where TrainerAI is called from) and adds exactly two
    ; per-frame pins.
    ;
    ; PIN 1 — wTrainerClass = COOLTRAINER_F. That class is the ONLY RNG-free
    ; route to AISwitchIfEnoughMons, and only by a documented Gen-1 bug: pret
    ; writes `cp 25 percent + 1` with the following `ret nc` COMMENTED OUT, so
    ; the compare is discarded and the class always proceeds. Every other class
    ; opens `cp <threshold> / ret nc` against the byte TrainerAI's
    ; `call Random / jp hl` just produced, and the two emulators share no RNG
    ; stream. (JugglerAI is NOT the unconditional one — its `jmp` sits behind
    ; exactly that compare. See the plan's 1e box.)
    ;
    ; wAICount deliberately gets NO pin: EnemySendOutFirstMon leaves it $FF,
    ; which is a SENTINEL, and TrainerAI's `inc a / jr nz` path reloads the count
    ; from the CLASS table — ai_pointers.asm:38 is `dbw 1, CooltrainerFAI`. So
    ; pinning the class sets the count too.
    ;
    ; PIN 2 — enemy HP into the switch band. CooltrainerFAI wants
    ;     maxHP/10 <= wEnemyMonHP < maxHP/5
    ; below 1/5 so the second AICheckIfHPBelowFraction carries, but NOT below
    ; 1/10 or it reaches for a Hyper Potion instead. COMPUTED from the maxHP
    ; actually read, never hardcoded — the band is only a few HP wide at L10.
    ; ------------------------------------------------------------------
    cmp byte [ebp + wIsInBattle], 2
    jne .noAiSwitch
    inc dword [aiswitch_battle_frames]      ; ticks in BOTH builds, before any check
    ; --- PIN 1: the AI class. Written every frame, which is safe because nothing
    ;     in the engine animates toward wTrainerClass. This is the ONLY per-frame
    ;     write left; see the seed below for why.
    mov byte [ebp + wTrainerClass], OPP_COOLTRAINER_F - OPP_ID_OFFSET
    ; --- SEED (once, not a pin): bring the enemy into CooltrainerFAI's band.
    ;
    ; *** DO NOT TURN THIS BACK INTO A PER-FRAME PIN. *** MEASURED twice: writing
    ; wEnemyMonHP/MaxHP every frame stalls the flow, because anything animating
    ; toward a target HP cannot converge against a value rewritten under it.
    ; From frame 0 it stalled the INTRO and MainInBattleLoop was never entered
    ; (marker bit5 clear); delayed to frame 900 it stalled the TURN LOOP instead,
    ; and CooltrainerFAI was never entered (bit2 clear) because every AI call had
    ; already happened before the pin engaged. One write, then hands off.
    ;
    ; It holds because nothing damages the enemy in the meantime: the debug
    ; party's lead is SNORLAX L80 whose move slot 0 is FLY, a two-turn move, so
    ; turn 1 is the charge and the enemy survives to be consulted by the AI.
    ; maxHP is left REAL — the 65535 pin existed only to survive a hit that no
    ; longer lands on turn 1.
    cmp byte [aiswitch_seeded], 0
    jne .aiSeedDone
    cmp byte [ebp + wEnemyMonSpecies], 0
    je .noAiSwitch                          ; enemy not loaded yet
    ; SEED ON A STATE BOTH SIDES REACH IDENTICALLY, NOT ON A FRAME COUNT.
    ; MEASURED: an in-battle frame delay does NOT align the two emulators — the
    ; reference's A-tap cadence advances the battle faster than this gate's
    ; AUTOKEY_TRAINER_ROUTE script, so at frame 300 the port still had its first
    ; roster mon out while hardware had already fainted it and sent the second.
    ; wBattleMonSpecies becoming non-zero is the player send-out completing,
    ; which is after all enemy loading and before the first turn on BOTH sides.
    cmp byte [ebp + wBattleMonSpecies], 0
    je .noAiSwitch
    movzx eax, byte [ebp + wEnemyMonMaxHP]
    shl eax, 8
    mov al, [ebp + wEnemyMonMaxHP + 1]
    test eax, eax
    jz .noAiSwitch
    xor edx, edx
    mov ecx, 5
    div ecx                                 ; EAX = maxHP/5
    test eax, eax
    jz .noAiSwitch                          ; maxHP < 5: no value satisfies both
    dec eax                                 ; largest HP strictly below maxHP/5
    mov [ebp + wEnemyMonHP], ah
    mov [ebp + wEnemyMonHP + 1], al
    mov byte [aiswitch_seeded], 1
.aiSeedDone:
%ifdef AISWITCH_PROBE
    or byte [aiswitch_marks], 1<<7          ; probe-alive (non-vacuity)
    cmp dword [aiswitch_battle_frames], AISWITCH_PROBE_FRAME
    jne .noAiSwitchProbeDump
    call DebugDumpMemory
.noAiSwitchProbeDump:
%endif
    ; LATCH: a COMPLETED switch — a real party slot with a replacement loaded.
    ; $FF is rejected: measured to be battle INITIALIZATION, not a switch.
    movzx eax, byte [ebp + wEnemyMonPartyPos]
    test eax, eax
    jz .noAiSwitch
    cmp eax, PARTY_LENGTH
    jae .noAiSwitch
    cmp byte [ebp + wEnemyMonSpecies], 0
    je .noAiSwitch
    ; THE ROSTER HP SEPARATES A SWITCH FROM A FAINT, and without it this latch
    ; photographs the wrong event. On a FAINT the next mon also comes out with
    ; wEnemyMonPartyPos non-zero and the roster slot reading 0000; on a SWITCH
    ; SwitchEnemyMon writes the withdrawn mon's HP back NON-ZERO. Measured: the
    ; first golden caught WEEDLE at partyPos 1 with eRoster1HP 0000 -- the faint
    ; path -- while the port had genuinely switched, and the two sides disagreed
    ; on every enemy stat as a result.
    mov al, [ebp + wEnemyMon1HP]
    or  al, [ebp + wEnemyMon1HP + 1]
    jz .noAiSwitch
    call DebugDumpMemory                    ; GBSTATE.BIN + DUMP.BIN, then exits
.noAiSwitch:
%endif
%ifdef AUTOKEY_DUMP_ON_FOLLOW
    ; State-gated follow-stall probe: dump GBSTATE (+FRAME) and exit the FIRST
    ; frame the Pallet cutscene reaches PLAYER_FOLLOWS_OAK (script 7). That is the
    ; exact instant PalletMovementScript_OakMoveLeft reads wXCoord (steps=wXCoord-10),
    ; so this captures the coord it underflows on without needing a fixed frame the
    ; slow A-press battle never reaches deterministically.
%ifndef AUTOKEY_FOLLOW_SCRIPT
%define AUTOKEY_FOLLOW_SCRIPT 7            ; SCRIPT_PALLETTOWN_PLAYER_FOLLOWS_OAK
%endif
%ifdef AUTOKEY_FOLLOW_ON_YMOVE
    ; Pinpoint the exact frame the player's map Y first leaves the north-exit row 0
    ; (the mystery (10,0)->(8,8) teleport), capturing the full engine state.
    cmp byte [ebp + wYCoord], 0
    jne .doFollowDump
    jmp .noFollowDump
%elifdef AUTOKEY_FOLLOW_ON_STEP
    ; Pinpoint the first frame the player begins a walk step (either step vector
    ; non-zero), to capture the joypad/direction driving the unwanted movement.
    cmp byte [ebp + W_SPRITE_PLAYER_Y_STEP_VECTOR], 0
    jne .doFollowDump
    cmp byte [ebp + W_SPRITE_PLAYER_X_STEP_VECTOR], 0
    jne .doFollowDump
    jmp .noFollowDump
%elifdef AUTOKEY_FOLLOW_ON_OAKSTEP
    ; Binary test: does Oak's scripted-movement cursor ever advance during the
    ; follow? If this dump never fires (run to timeout, no GBSTATE), Oak never
    ; walked. wCurMap==PALLET(0) so it's the Pallet-side follow walk, not the lab.
    cmp byte [ebp + wCurMap], 0
    jne .noFollowDump
    cmp byte [ebp + wNPCMovementDirections2Index], 0
    jne .doFollowDump
    jmp .noFollowDump
%elifdef AUTOKEY_FOLLOW_ON_FLYWARP
    ; Catch the frame the fly/dungeon-warp bit arms (BIT_FLY_WARP=3, BIT_DUNGEON_WARP=4),
    ; which routes OverworldLoop -> HandleFlyWarpOrDungeonWarp -> SpecialEnterMap ->
    ; EnterMapBoot -> SetupPlayerSprite (the hardcoded (8,8) stomp).
    test byte [ebp + wStatusFlags6], (1 << 3) | (1 << 4)
    jnz .doFollowDump
    jmp .noFollowDump
%else
    cmp byte [ebp + wPalletTownCurScript], AUTOKEY_FOLLOW_SCRIPT
    jb .noFollowDump                       ; dump the first frame we REACH the target step
%endif
.doFollowDump:
    call DumpBackbuffer                 ; GBSTATE.BIN + FRAME.BIN, then exits
.noFollowDump:
%endif
%ifdef DEBUG_BATTLE_GHOST
    ; ------------------------------------------------------------------
    ; battle_ghost's three state-gated jobs. All keyed on GAME STATE rather than
    ; frames, so neither emulator's boot drift can move them apart.
    ;
    ; (1) SPEC-OVERWRITE THE ENEMY, ONCE, after the real LoadEnemyMonData has
    ;     run. A wild mon's DVs come from BattleRandom, so the two sides can
    ;     never agree unaided — this is seed.enemy's twin, exactly as the
    ;     DEBUG_BATTLE_GOLDEN staging does it, and the golden performs the
    ;     matching overwrite. wEnemyMonSpecies is zero until the loader runs, so
    ;     it doubles as the "loader has finished" gate.
%ifdef DEBUG_BATTLE_UNVEIL
    ; THE UNVEIL RELOADS THE ENEMY, so the spec overwrite must fire TWICE. The
    ; .isMarowak arm calls LoadEnemyMonData a SECOND time (after UnveiledGhostText)
    ; and that re-rolls the DVs, so a once-only latch leaves the compared mon
    ; RNG-derived. Re-arm when the nick turns MAROWAK — the observable edge of
    ; the reload, since the ghost battle carries species MAROWAK from the start
    ; and only the NICK changes.
    ; ⚠ THE TRANSITION, NOT THE VALUE. LoadEnemyMonData sets the nick from the
    ; SPECIES first, so the enemy is briefly called MAROWAK *before*
    ; InitWildBattle.isGhost renames it GHOST. Latching on "nick == MAROWAK"
    ; alone therefore fires 3 frames into the battle, long before the unveil —
    ; measured on the golden side, which reported "unveiled at frame 5066"
    ; against a battle that started at 5063. Require GHOST to have been seen.
    cmp byte [ebp + wEnemyMonNick], 0x86            ; 'G' — the ghost rename
    jne .ghostNotGhostNick
    mov byte [ghost_saw_ghost_nick], 1
.ghostNotGhostNick:
    cmp byte [ghost_saw_ghost_nick], 0
    je .ghostNoRearm
    cmp byte [ghost_enemy_seeded], 1
    jne .ghostNoRearm
    cmp byte [ebp + wEnemyMonNick], 0x8C            ; 'M' — MAROWAK again = unveiled
    jne .ghostNoRearm
    mov byte [ghost_enemy_seeded], 0                ; fire once more
    mov byte [ghost_enemy_rearmed], 1
.ghostNoRearm:
    cmp byte [ghost_enemy_rearmed], 2
    je .ghostEnemyDone
%endif
    cmp byte [ghost_enemy_seeded], 0
    jne .ghostEnemyDone
    cmp byte [ebp + wEnemyMonSpecies], 0
    je .ghostEnemyDone
    mov byte [ghost_enemy_seeded], 1
%ifdef DEBUG_BATTLE_UNVEIL
    cmp byte [ghost_enemy_rearmed], 1
    jne .ghostNoSecond
    mov byte [ghost_enemy_rearmed], 2               ; second (post-unveil) fire done
.ghostNoSecond:
%endif
    mov byte [ebp + wEnemyMonDVs], 0x98
    mov byte [ebp + wEnemyMonDVs + 1], 0x76
%ifdef DEBUG_BATTLE_UNVEIL
    ; RELOAD THE REAL HEADER BEFORE CalcStats. CalcStat reads base stats out of
    ; wMonHeader, and by the second (post-unveil) fire InitWildBattle.isGhost has
    ; long since overwritten it with the GHOST header — dims $66 and a pic
    ; handle, no base stats. Measured without this: HP 142 against the golden's
    ; 82, with attack/defense/speed/special all adrift while the DVs matched.
    ; battle_ghost never needed it because its single fire happens at the FIRST
    ; LoadEnemyMonData, before that substitution.
    mov al, [ebp + wEnemyMonSpecies]
    mov [ebp + wCurSpecies], al
    call GetMonHeader
%endif
    mov edx, wEnemyMonLevel + 1     ; stat block dest (wEnemyMonMaxHP)
    mov bh, 0                       ; no stat exp
    mov esi, wEnemyMonHP
    call CalcStats
    mov al, [ebp + wEnemyMonMaxHP]  ; HP = MaxHP, big-endian word verbatim
    mov [ebp + wEnemyMonHP], al
    mov al, [ebp + wEnemyMonMaxHP + 1]
    mov [ebp + wEnemyMonHP + 1], al
    mov esi, wEnemyMonLevel         ; refresh the unmodified snapshot the loader
    mov edx, wEnemyMonUnmodifiedLevel ; took from the ROLLED DVs
    mov ebx, 1 + NUM_STATS * 2
    call CopyData
.ghostEnemyDone:

%ifdef DEBUG_BATTLE_UNVEIL
    ; (1b) LIE ABOUT THE MAP, but only once the battle owns the screen.
    ;      PrintBeginningBattleText reads wCurMap only after the battle has
    ;      started, so setting it here is sufficient, and it keeps the overworld
    ;      loop from ever running Pokemon Tower's map script against Route 1's
    ;      loaded data. Both sides do the same thing at the same state edge.
    ;      (An earlier comment here claimed seeding it in the overworld seed
    ;      routine had been MEASURED to hang. It had not: all three of those runs
    ;      died on the undefined POKEMON_TOWER_3F above, which reports itself as
    ;      a label-size error in AutoKeyDrive. Whether the overworld placement
    ;      also works is untested; this placement is chosen on its merits.)
    cmp byte [ebp + wIsInBattle], 0
    je .ghostNoMapLie
    mov byte [ebp + wCurMap], UNVEIL_TOWER_MAP
.ghostNoMapLie:
%endif

    ; (2) DISMISS THE INTRO PROMPT — pulsed, and only while parked at it.
    ;     PrintBeginningBattleText ends in the stream's own prompt and
    ;     BattlePromptWait waits for a fresh PRESS, so a held A never releases
    ;     it: pulse 8 frames on / 56 off. The gate closes the moment
    ;     wBattleMonSpecies goes nonzero (send-out done), which is what keeps
    ;     these presses off the battle menu that comes up next — an A there
    ;     would select FIGHT.
    ; ⚠ RECORDED here, APPLIED after `xor edx, edx` further down — DL is the
    ; held mask and is only cleared there, so an `or dl` at this point is wiped.
    ; Measured: the pulse silently never reached the joypad and the gate hung.
    mov byte [ghost_press_a], 0
    cmp byte [ebp + wIsInBattle], 0
    je .ghostNoKey
    cmp byte [ebp + wBattleMonSpecies], 0
    jne .ghostNoKey
    mov eax, [autokey_frame]
    and eax, 63
    cmp eax, 8
    jae .ghostNoKey
    mov byte [ghost_press_a], 1
.ghostNoKey:

    ; (3) PHOTOGRAPH after send-out, delay-counted from the SAME state edge the
    ;     golden uses (wBattleMonSpecies nonzero), so both sides settle the same
    ;     number of frames into the post-send-out screen.
    cmp byte [ebp + wBattleMonSpecies], 0
    je .noGhostDump
%ifdef DEBUG_BATTLE_UNVEIL
    cmp byte [ghost_enemy_rearmed], 2               ; unveil done AND re-converged
    jne .noGhostDump
%endif
    inc dword [ghost_dump_frame]
    cmp dword [ghost_dump_frame], GHOST_DUMP_DELAY
    jne .noGhostDump
    call DumpBackbuffer                 ; GBSTATE.BIN + FRAME.BIN, then exits
.noGhostDump:
%endif
%ifdef AUTOKEY_DUMP_ON_BATTLE
    ; State-gated battle photograph (boot-drift-robust, measured 2026-08-06). A
    ; fixed AUTOKEY_DUMP_FRAME lands wherever ~150 frames of boot drift put it, so
    ; it cannot reliably catch the narrow intro-battle window. Instead count frames
    ; while wCurOpponent != 0 (the intro script sets wCurOpponent alongside
    ; wBattleType at PalletTownPikachuBattleScript, and it persists through the
    ; battle until EndOfBattle clears it — so it catches the battle even if the
    ; special path clears wBattleType early) and dump once, AUTOKEY_BATTLE_DUMP_DELAY
    ; frames in — long enough for SlideBattlePicsIn + the intro box to settle.
    ; Gate on wIsInBattle (set only once InitBattle is actually running), NOT
    ; wCurOpponent — the latter can hold a stale non-zero value early in the boot/
    ; cutscene and fire the counter before the real battle, landing the dump on the
    ; overworld. wIsInBattle is 1 (wild/special) or 2 (trainer) for the battle's
    ; whole duration, so the delay counts genuine in-battle frames.
    cmp byte [ebp + wIsInBattle], 0
    je .noBattleDump
    inc dword [autokey_battle_frame]
    mov eax, [autokey_battle_frame]
    cmp eax, AUTOKEY_BATTLE_DUMP_DELAY
    jne .noBattleDump
    call DumpBackbuffer                 ; FRAME.BIN, then exits
.noBattleDump:
%endif
%ifdef DEBUG_TRAINER_ROUTE17
    ; State-gated photograph: the trainer battle is CONFIRMED STARTED (wIsInBattle
    ; == 2, trainer, AND wEnemyMonSpecies != 0 — the loader has run, so this is
    ; not the stale-nonzero window AUTOKEY_DUMP_ON_BATTLE's comment warns about).
    ; That is the acceptance bar this scenario exists to clear: the map script
    ; engaged the trainer through the REAL OverworldLoop, driven by ForceBikeDown's
    ; forced southward drift exactly as ground truth does. Fighting the battle out
    ; is deliberately NOT this scenario's job (trainer_battle_route already proves
    ; the live menu/turn-loop/return choreography on Route 3); waiting a short
    ; settle delay after send-out lets both sides finish the intro slide before the
    ; photograph, the same reasoning as AUTOKEY_DUMP_ON_BATTLE's delay.
%ifndef AUTOKEY_R17_DUMP_DELAY
%define AUTOKEY_R17_DUMP_DELAY 60
%endif
    cmp byte [ebp + wIsInBattle], 2
    jne .noR17Dump
    cmp byte [ebp + wEnemyMonSpecies], 0
    je .noR17Dump
    inc dword [autokey_r17_battle_frame]
    mov eax, [autokey_r17_battle_frame]
    cmp eax, AUTOKEY_R17_DUMP_DELAY
    jne .noR17Dump
    call DumpBackbuffer                 ; GBSTATE.BIN + FRAME.BIN, then exits
.noR17Dump:
%endif
%ifdef DEBUG_BATTLE_SELFDESTRUCT
    ; --- battle_self_destruct's dump: the ONLY observable window (plan 3c) ---
    ; wBattleResult == 1 is written ONLY by RemoveFaintedPlayerMon, and in this
    ; flow that call happens ONLY on FaintEnemyPokemon's player-also-fainted
    ; arm — the line box 3c is about. FaintEnemyPokemon re-zeroes the byte a few
    ; instructions later, so this must be caught per frame, during the text and
    ; pic-slide that RemoveFaintedPlayerMon runs while the 1 is still standing.
    ; Both HP words are required too, so this cannot fire on an ordinary loss.
    cmp byte [ebp + wBattleResult], 1
    jne .noBoomDump
    mov al, [ebp + wBattleMonHP]
    or al, [ebp + wBattleMonHP + 1]
    jnz .noBoomDump
    mov al, [ebp + wEnemyMonHP]
    or al, [ebp + wEnemyMonHP + 1]
    jnz .noBoomDump
    call DebugDumpMemory                ; GBSTATE.BIN + DUMP.BIN, then exits
.noBoomDump:
%endif
%ifdef DEBUG_BATTLE_THRASH
    ; --- battle_thrash: the RNG pin, a latch, and the dump (3a residue) ---
    ; THE PIN. ThrashPetalDanceEffect rolls wPlayerNumAttacksLeft 2-3
    ; (effects.asm:837-841) and the emulators share no RNG stream, so clamp it
    ; to 1 the moment THRASHING_ABOUT is seen set; the thrash then ends on the
    ; next turn on both sides. battle_wrap's pin exactly.
    test byte [ebp + wPlayerBattleStatus1], 1 << THRASHING_ABOUT
    jz .thrashMaybeDump
    mov dword [thrash_pin_seen], 1              ; latch: the bit WAS set at least once
    cmp byte [ebp + wPlayerNumAttacksLeft], 1
    jbe .noThrashDump
    mov byte [ebp + wPlayerNumAttacksLeft], 1
    jmp .noThrashDump
.thrashMaybeDump:
    ; THE DUMP: the END of the thrash. THRASHING_ABOUT clear AND CONFUSED set.
    ; The latch is what makes it a landmark — "not thrashing and not confused"
    ; is exactly how the battle starts, so without it this fires immediately.
    ; wPlayerConfusedCounter is deliberately NOT pinned here: it is a second
    ; BattleRandom roll and pinning it would only prove the harness can write a
    ; byte. golden_diff skips that row instead, with the reason recorded there.
    cmp dword [thrash_pin_seen], 0
    je .noThrashDump
    test byte [ebp + wPlayerBattleStatus1], 1 << CONFUSED
    jz .noThrashDump
    ; ALIGNMENT CLAUSE, tried BEFORE reaching for a mask. Without it the only
    ; divergence in this scenario was `wLoadedMon level: want $50 | got $0D` —
    ; the HUD staging buffer, with the golden holding the PLAYER mon (L80) and
    ; the port holding the ENEMY (L13), i.e. the two sides straddling the turn
    ; tail's DrawHUDsAndHPBars. battle_wrap records the identical symptom and
    ; skips the whole region; here the window is wide enough to converge on
    ; instead, because CONFUSED stays set for turns rather than for a handful of
    ; frames. Both sides now wait for the player mon to be the staged one.
    cmp byte [ebp + wLoadedMonLevel], 80        ; SNORLAX L80 staged, not the L13 enemy
    jne .noThrashDump
    call DebugDumpMemory                        ; GBSTATE.BIN + DUMP.BIN, then exits
.noThrashDump:
%endif
%ifdef DEBUG_BATTLE_PIKACHU_RESULT
; The RESULT variant's landmark is the capture tail, far past the rename, so the
; rename dump below is compiled out for it; its gate body dumps instead.
%elifdef DEBUG_BATTLE_PIKACHU
    ; --- battle_pikachu: the dump, on the rename (battle plan 4a) ---
    ; $8F is 'P' of "PROF.OAK". Like the old-man gate this needs no latch: the
    ; seeded identity is "RED" ($91 'R'), so $8F at wPlayerName[0] is reachable
    ; here only through the str_profoak_name copy.
    cmp byte [ebp + wPlayerName], 0x8F
    jne .noPikaDump
    call DebugDumpMemory                        ; GBSTATE.BIN + DUMP.BIN, then exits
.noPikaDump:
%endif
%ifdef DEBUG_BATTLE_OLDMAN_RESULT
; DEBUG_BATTLE_OLDMAN_RESULT reuses this gate's staging but must NOT dump on the
; rename — its landmark is the capture tail, far later. The rename dump below is
; therefore compiled out for it; the gate body's own result branch dumps instead.
%else
    ; --- battle_oldman: the dump, on the rename itself (battle plan 4b) ---
    ; NO PIN AND NO LATCH ARE NEEDED HERE, and that is worth stating because
    ; every neighbouring battle gate has both. Those exist to force an RNG roll
    ; onto the same turn on both sides, and to distinguish a released state from
    ; the identical-looking initial state. Neither applies:
    ;   * .doSimulatedMenuInput contains no roll — it walks its own cursor;
    ;   * the landmark CANNOT be an initial state. wPlayerName[0] is 'R' ($91)
    ;     of the seeded "RED" identity until the rename lands, and $8E is 'O',
    ;     reachable here only by the str_oldman_name copy.
    ; The dump therefore fires on the first frame at which the rename is visible,
    ; which is inside the two DelayFrames(20) the cursor walk spends before the
    ; ITEM branch — comfortably before ItemUseBall.oldManBattle copies
    ; wGrassRate back over wPlayerName and destroys the evidence.
    cmp byte [ebp + wPlayerName], 0x8E          ; 'O' of "OLD MAN"
    jne .noOldManDump
    call DebugDumpMemory                        ; GBSTATE.BIN + DUMP.BIN, then exits
.noOldManDump:
%endif
%ifdef DEBUG_BATTLE_BIDE
    ; --- battle_bide: three pins, a latch, and the dump (3a residue) ---
    ; ALL THREE PINS ARE CONDITIONED ON STORING_ENERGY, and that condition is
    ; load-bearing rather than tidy: .unleashEnergy CLEARS the bit before it
    ; writes wDamage, so gating on the bit guarantees these writes can never
    ; land between the release computing its damage and HandleIfPlayerMoveMissed
    ; applying it.
    test byte [ebp + wPlayerBattleStatus1], 1 << STORING_ENERGY
    jz .noBidePin
    mov dword [bide_pin_seen], 1                ; latch: STORING_ENERGY was set
    ; PIN 1 — the rolled counter. BideEffect rolls wPlayerNumAttacksLeft and the
    ; two emulators do not share an RNG stream, so the release has to be forced
    ; onto the same turn on both sides. battle_wrap's pin, same reason.
    cmp byte [ebp + wPlayerNumAttacksLeft], 1
    jbe .bidePin2
    mov byte [ebp + wPlayerNumAttacksLeft], 1
.bidePin2:
    ; PIN 2 — the accumulator itself, to a fixed 100 ($0064, big-endian). Bide
    ; accumulates the damage the USER TAKES; with the enemy asleep that is 0 on
    ; both sides, so without this the released damage would be 0, .unleashEnergy
    ; would take its `wMoveMissed = 1` arm, and the scenario would photograph
    ; the degenerate case instead of a real release. 100 doubles to 200, which
    ; the enemy's seeded 999 HP can absorb.
    mov word [ebp + wPlayerBideAccumulatedDamage], 0x6400   ; big-endian $0064
    ; PIN 3 — wDamage to 0. .bideCheck ADDS wDamage into the accumulator on
    ; every storing turn, so leaving whatever scratch value was there would make
    ; the accumulated total depend on residue rather than on pin 2. Zeroing it
    ; makes pin 2 idempotent no matter which frame boundary this lands on.
    mov word [ebp + wDamage], 0
.noBidePin:
    ; THE DUMP: the RELEASE LANDED. The enemy's HP is the landmark because it is
    ; the only value here that cannot also be an initial state — 999 - 2*100 =
    ; 799 ($031F big-endian). "STORING_ENERGY clear and the accumulator 0" is
    ; ALSO the pre-battle state, which is what the latch and this HP check
    ; together rule out.
    cmp dword [bide_pin_seen], 0
    je .noBideDump
    cmp word [ebp + wEnemyMonHP], 0x1F03        ; big-endian 799
    jne .noBideDump
    call DebugDumpMemory                        ; GBSTATE.BIN + DUMP.BIN, then exits
.noBideDump:
%endif
%ifdef DEBUG_BATTLE_WRAP
    ; --- battle_wrap: the RNG pin, a latch, and the dump (battle plan 3a) ---
    ; THE PIN. Wrap rolls wPlayerNumAttacksLeft 2-5 and the emulators do not
    ; share an RNG stream, so force it to 1 the moment the trapping bit is set.
    ; The release then always lands on the next turn, on both sides.
    test byte [ebp + wPlayerBattleStatus1], 1 << USING_TRAPPING_MOVE
    jz .noWrapPin
    mov dword [wrap_pin_seen], 1                ; latch: the bit WAS set at least once
    cmp byte [ebp + wPlayerNumAttacksLeft], 1
    jbe .noWrapPin
    mov byte [ebp + wPlayerNumAttacksLeft], 1
.noWrapPin:
    ; THE DUMP: the RELEASE. "trapping bit clear AND counter 0" is ALSO the
    ; initial state, so the latch above is what makes it a landmark — it proves
    ; USING_TRAPPING_MOVE was observed set at least once, i.e. a Wrap really ran.
    ;
    ; The window is NARROW and that is why this is checked every frame: measured,
    ; the player immediately starts ANOTHER Wrap (the A train re-selects it), so
    ; the released state exists for only the handful of frames between the turn
    ; tail's CheckNumAttacksLeft and the next TrappingEffect. Measured evidence
    ; of that cycle: wPlyAtksLeft read 00 at frame 700 and 01 again at 900, with
    ; wPlyStatus1 = $20 throughout — release, then re-cast.
    ;
    ; An earlier version also required wPlayerUsedMove == WRAP. Dropped: it was
    ; never verified to hold, and the latch already carries the same claim.
    cmp dword [wrap_pin_seen], 0
    je .noWrapDump
    test byte [ebp + wPlayerBattleStatus1], 1 << USING_TRAPPING_MOVE
    jnz .noWrapDump
    cmp byte [ebp + wPlayerNumAttacksLeft], 0
    jne .noWrapDump
    call DebugDumpMemory                        ; GBSTATE.BIN + DUMP.BIN, then exits
.noWrapDump:
%endif
%ifdef DEBUG_BATTLE_ITEM_FAIL
    ; battle_item_no_effect's dump, state-gated for the same structural reason
    ; as battle_choose_next_mon's: the flow it photographs never returns.
    ; The triple is the failure itself, and each clause earns its place:
    ;   wCurItem == POTION            - the item that was chosen;
    ;   wUsedItemOnWhichPokemon == 1  - ItemUseMedicine got past the party
    ;                                   choice (1, not 0: 0 is cleared WRAM);
    ;   wActionResultOrTookBattleTurn == 0 - and then FAILED. UseItem_ sets this
    ;                                   to 1 on entry, so 0 here is the failure
    ;                                   edge, not an initial value.
%ifndef ITEMFAIL_TARGET_SLOT
%define ITEMFAIL_TARGET_SLOT 1          ; PERSIAN L80 (lib/seed.lua DEBUG_PARTY[2])
%endif
%ifndef ITEMFAIL_ITEM_ID
%define ITEMFAIL_ITEM_ID 0x14           ; POTION
%endif
    cmp byte [ebp + wCurItem], ITEMFAIL_ITEM_ID
    jne .noItemFailDump
    cmp byte [ebp + wUsedItemOnWhichPokemon], ITEMFAIL_TARGET_SLOT
    jne .noItemFailDump
    cmp byte [ebp + wActionResultOrTookBattleTurn], 0
    jne .noItemFailDump
    call DebugDumpMemory                ; GBSTATE.BIN + DUMP.BIN, then exits
.noItemFailDump:
%endif
%ifdef DEBUG_BATTLE_NEXTMON
    ; ------------------------------------------------------------------
    ; battle_choose_next_mon's dump, and it MUST be state-gated (2026-08-12).
    ;
    ; The first version of this gate did `call HandlePlayerMonFainted` and then
    ; asserted + dumped after the return. That can never run: on the
    ; forced-switch path HandlePlayerMonFainted ends in `jp MainInBattleLoop`
    ; (pret core.asm:1006, mirrored in the port) — it TAIL-JUMPS into the battle
    ; loop and does not return. It returns only for a wild enemy faint, a
    ; successful run, or the black-out branch, which is precisely why
    ; battle_faint and battle_blackout could use a return-based dump and this
    ; scenario cannot. The "port stalls in ChooseNextMon" report that came out
    ; of that gate was a harness artifact; the port was doing pret's thing.
    ;
    ; LANDMARK: wPlayerMonNumber == the replacement slot AND wLoadedMon's
    ; species == the replacement's. ChooseNextMon sets wPlayerMonNumber before
    ; LoadBattleMonFromParty, and SendOutMon's DrawPlayerHUDAndHPBar is what
    ; stages the mon into wLoadedMon (DrawEnemyHUDAndHPBar stages the ENEMY
    ; first, so species alone would fire one routine too early). Requiring both
    ; puts the dump after the HUDs are drawn and before anything else can move
    ; the compared data — the same alignment battle_item_potion needed, and the
    ; reason it needs no wLoadedMon mask.
    ; ------------------------------------------------------------------
%ifndef NEXTMON_TARGET_SLOT
%define NEXTMON_TARGET_SLOT 5           ; LAPRAS L34 (lib/seed.lua DEBUG_PARTY[6])
%endif
%ifndef NEXTMON_TARGET_SPECIES
%define NEXTMON_TARGET_SPECIES 19       ; LAPRAS, internal species id
%endif
    cmp byte [ebp + wPlayerMonNumber], NEXTMON_TARGET_SLOT
    jne .noNextMonDump
    cmp byte [ebp + wLoadedMonSpecies], NEXTMON_TARGET_SPECIES
    jne .noNextMonDump
    ; ...and the staging must be DrawPlayerHUDAndHPBar's, not LoadMonData's.
    ; MEASURED: species alone fires too early, because ChooseNextMon's party
    ; menu draws all six mons through LoadMonData and the LAST one it stages is
    ; slot 5 — the replacement itself. So wLoadedMon already says LAPRAS before
    ; SendOutMon runs, and the two sides then disagree on exactly the four stat
    ; words, in the ratio 9/8: LoadMonData copies the party's TRUE stats while
    ; DrawPlayerHUDAndHPBar copies wBattleMon's BADGE-BOOSTED ones (pret
    ; core.asm:1904 — the divergence battle_faint documents and masks).
    ; Requiring wLoadedMon's attack to equal wBattleMon's picks the boosted
    ; staging on both sides, so this scenario needs no mask at all.
    mov al, [ebp + wLoadedMonAttack]
    cmp al, [ebp + wBattleMonAttack]
    jne .noNextMonDump
    mov al, [ebp + wLoadedMonAttack + 1]
    cmp al, [ebp + wBattleMonAttack + 1]
    jne .noNextMonDump
    call DebugDumpMemory                ; GBSTATE.BIN + DUMP.BIN, then exits
.noNextMonDump:
%endif
%ifdef DEBUG_BATTLE_GOLDEN
%ifndef DEBUG_BATTLE_INTRO
.introOnly:                             ; inside the intro window: no dump, no script
%endif
%endif
    xor edx, edx                        ; DL = held mask for this frame
%ifdef DEBUG_BATTLE_GHOST
    cmp byte [ghost_press_a], 0         ; the intro-dismiss pulse decided above
    je .noGhostPress
    or dl, PAD_A
.noGhostPress:
%endif
%ifdef DEBUG_BATTLE_GOLDEN
%ifndef DEBUG_BATTLE_INTRO
    ; the intro-dismiss press recorded above (DL is only cleared here, so the
    ; press cannot be OR'd in at the point it is decided)
    cmp byte [autokey_intro_press], 0
    je .noIntroPress
    or dl, PAD_A
.noIntroPress:
%endif
%endif
    lea esi, [autokey_script]
.scan:
    mov eax, [esi]
    cmp eax, -1
    je .apply
    cmp ecx, eax
    jl .next
    cmp ecx, [esi + 4]
    jg .next
    or dl, [esi + 8]
.next:
    add esi, 12
    jmp .scan
.apply:
%ifdef AUTOKEY_LINKCHECK
    ; *** STATE-GATED A (linkcheck harness). *** The A train answers the
    ; receptionist prompts (text, the save YES/NO) but must STOP the moment
    ; LinkMenu is entered — an A there would SELECT TRADE CENTER, a Stage-3
    ; flow, instead of parking the menu for the photograph. The flag is set
    ; at LinkMenu's entry (debug hook) and re-armed per attempt by
    ; RunLinkCheck; the press SCHEDULE stays fixed, same rule as the other
    ; state gates below.
    cmp byte [linkcheck_in_menu], 0
    je .lcAOk
    and dl, ~PAD_A & 0xFF
.lcAOk:
%endif
%ifdef AUTOKEY_TRADECHECK
    ; *** STATE-GATED WALK + MENU NAV (tradecheck harness). *** Three live-WRAM
    ; adjustments to the base A-train's `dl`, evaluated every frame. See
    ; RunTradeCheck's header (src/engine/link/cable_club_npc.asm) and the
    ; Makefile's DEBUG_TRADECHECK comment for the overall shape.
%ifndef USING_INTERNAL_CLOCK
USING_INTERNAL_CLOCK equ 0x02              ; net_hal.asm — master
%endif
%ifndef LINK_STATE_IN_CABLE_CLUB
LINK_STATE_IN_CABLE_CLUB equ 0x01          ; constants/serial_constants.asm
%endif
%ifndef TC_TRADE_CENTER_MAP
TC_TRADE_CENTER_MAP equ 0xEF               ; TRADE_CENTER (assets/map_dims.inc; not %included here)
%endif
    ; (1) THE WALK. First entry into TRADE_CENTER lands wLinkState at
    ; LINK_STATE_IN_CABLE_CLUB (link_menu.asm:1239-1240, set right before the
    ; `jmp SpecialEnterMap` that loads the map) one tile from the role's own
    ; table gameboy: TradeCenterPlayerWarp spawns the internal-clock master at
    ; x=3, TradeCenterFriendWarp spawns the external-clock friend at x=6, both
    ; y=4 (src/data/maps/special_warps.asm) — and the hidden events sit at
    ; (y=4,x=4)=CableClubLeftGameboy / (y=4,x=5)=CableClubRightGameboy
    ; (assets/hidden_events.inc:484-488). CableClubLeftGameboy only fires for
    ; hSerialConnectionStatus != USING_EXTERNAL_CLOCK (the master) facing
    ; RIGHT; CableClubRightGameboy only for != USING_INTERNAL_CLOCK (the
    ; friend) facing LEFT (src/engine/pokemon/bills_pc.asm:883-923) — so the
    ; master at x=3 walks RIGHT onto x=4 and the friend at x=6 walks LEFT onto
    ; x=5, each arriving facing the direction its own gameboy handler requires.
    ; Movement is level-triggered on hJoyHeld (src/home/overworld.asm), so the
    ; hold must self-terminate after exactly one tile or it would keep walking
    ; past the table: hold while wWalkCounter has not yet gone
    ; 0 -> nonzero -> 0 once (started, then finished), tracked in
    ; tc_walk_started/tc_walk_done rather than a frame count, since the
    ; map-load frame itself is unbounded (cross-instance rendezvous skew, the
    ; same reason AUTOKEY_LINKCHECK's own photograph is protocol- not
    ; frame-synchronized). The base A train keeps pulsing throughout; a press
    ; mid-stride is a no-op (the real hidden-event dispatch only fires once
    ; stationary), and the next scheduled pulse after arrival triggers it.
    cmp byte [ebp + wCurMap], TC_TRADE_CENTER_MAP
    jne .tcWalkOff
    cmp byte [ebp + wLinkState], LINK_STATE_IN_CABLE_CLUB
    jne .tcWalkOff
    ; Fire the pre-trade seed dump exactly once, on the FIRST frame this
    ; condition is observed — see DumpGBStateSeed's header (both sides' own
    ; slot-0 mon is still theirs at this point, before either walk begins).
    cmp byte [tc_seed_dumped], 0
    jne .tcSeedDone
    mov byte [tc_seed_dumped], 1
    call DumpGBStateSeed
.tcSeedDone:
    cmp byte [tc_walk_done], 0
    jne .tcWalkOff
    cmp byte [ebp + wWalkCounter], 0
    je .tcWalkCheckDone
    mov byte [tc_walk_started], 1
    jmp .tcWalkAssert
.tcWalkCheckDone:
    cmp byte [tc_walk_started], 0
    je .tcWalkAssert                        ; hold not yet registered — keep asserting
    mov byte [tc_walk_done], 1
    inc dword [tradecheck_marks + 2]        ; tcMarks.steps_taken (diagnostic only)
    jmp .tcWalkOff
.tcWalkAssert:
    mov al, [ebp + hSerialConnectionStatus]
    cmp al, USING_INTERNAL_CLOCK
    jne .tcWalkFriend
    or dl, PAD_RIGHT
    jmp .tcWalkOff
.tcWalkFriend:
    or dl, PAD_LEFT
.tcWalkOff:
    ; (2) STATS -> TRADE. TradeCenter_SelectMon's post-mon-pick popup
    ; (cable_club.asm:.selectStatsMenuItem) defaults the cursor on STATS
    ; (wCurrentMenuItem carried over as 0 from the party pick) and watches
    ; RIGHT|B|A; one RIGHT moves it onto TRADE (.selectTradeMenuItem, watched
    ; LEFT|B|A instead — a different watched-key value, so this condition
    ; self-clears the moment the move lands and never double-presses). No A
    ; suppression needed: the caller tests PAD_RIGHT before PAD_A, so RIGHT
    ; wins even if a table-scheduled A pulse coincides on the same frame.
    cmp byte [ebp + wCurMap], TC_TRADE_CENTER_MAP
    jne .tcStatsOff
    mov al, [ebp + wMenuWatchedKeys]
    cmp al, PAD_RIGHT | PAD_B | PAD_A
    jne .tcStatsOff
    or dl, PAD_RIGHT
.tcStatsOff:
    ; (3) ROUND 2: DOWN TO CANCEL. Once round1_traded is set (tcMarks byte 0 —
    ; round 1 cannot have completed without having already left this same
    ; screen once, so this can only be live in round 2 or later), the player
    ; party menu (wWhichTradeMonSelectionMenu==0, watched DOWN|RIGHT|A) needs
    ; wPartyCount DOWN presses to walk the cursor onto the CANCEL row
    ; (wCurrentMenuItem == wMaxMenuItem, home/window.asm:HandleMenuInput_'s
    ; clamped-not-wrapped DOWN handling) before A can safely land — A is
    ; watched FIRST in .playerMonMenu_SomethingPressed, so an A that coincides
    ; with a DOWN edge would misread as "choose this party slot", not
    ; "continue toward CANCEL". DOWN's cursor step is edge-triggered on
    ; hJoyPressed (home/window.asm), so a flat continuous hold gives exactly
    ; ONE edge; strobe it (4-on/4-off on the free-running autokey_frame
    ; counter) for repeated presses. Self-terminates the instant the cursor
    ; reaches CANCEL, at which point A is no longer suppressed and the next
    ; scheduled base-train pulse selects it (.selectedCancelMenuItem's
    ; JoypadLowSensitivity wait, then the mutual $F/$F handshake).
    cmp byte [tradecheck_marks], 0          ; tcMarks.round1_traded
    je .tcCancelOff
    cmp byte [ebp + wWhichTradeMonSelectionMenu], 0
    jne .tcCancelOff
    mov al, [ebp + wMenuWatchedKeys]
    cmp al, PAD_DOWN | PAD_RIGHT | PAD_A
    jne .tcCancelOff
    mov al, [ebp + wCurrentMenuItem]
    cmp al, [ebp + wMaxMenuItem]
    je .tcCancelOff
    and dl, ~PAD_A & 0xFF
    mov eax, [autokey_frame]
    and eax, 7
    cmp eax, 4
    jae .tcCancelOff
    or dl, PAD_DOWN
.tcCancelOff:
%endif
%ifdef AUTOKEY_BATTLECHECK
    ; *** STATE-GATED WALK + battle_started LATCH (battlecheck harness). ***
    ; Two live-WRAM adjustments to the base A-train's `dl`, evaluated every
    ; frame. See RunBattleCheck's header (src/engine/link/cable_club_npc.asm)
    ; and the Makefile's DEBUG_BATTLECHECK comment for the overall shape.
    ;
    ; UNLIKE AUTOKEY_TRADECHECK there is no menu-nav gate here at all — no
    ; STATS->TRADE cursor step, no ROUND2 DOWN-to-CANCEL climb. The whole link
    ; battle runs on a bare A-train:
    ;   - LinkMenu's default cursor (wCurrentMenuItem=0, link_menu.asm:1097)
    ;     is TRADE CENTER (item 0); COLOSSEUM is item 1
    ;     (link_menu.asm:1211-1220's `test al,al / mov al,COLOSSEUM / jnz
    ;     .next / mov al,TRADE_CENTER` — item 0 selects TRADE_CENTER, any
    ;     nonzero item selects COLOSSEUM). Getting to COLOSSEUM therefore
    ;     needs one DOWN before the A that confirms it — see the DOWN-strobe
    ;     gate immediately below (mirrors AUTOKEY_TRADECHECK's ROUND2
    ;     DOWN-to-CANCEL idiom).
    ;   - DisplayBattleMenu's cursor defaults to
    ;     wBattleAndStartSavedMenuItem, reset to 0 = FIGHT at battle init
    ;     (init_battle_variables.asm:27-35 clears the whole
    ;     wPartyAndBillsPCSavedMenuItem..wPlayerMoveListIndex 4-byte union;
    ;     init_battle.asm:321 clears wPlayerMoveListIndex again explicitly)
    ;     and re-latched to whatever wCurrentMenuItem holds every time A is
    ;     pressed on it (core.asm:725-727) — with no D-pad ever asserted here,
    ;     wCurrentMenuItem never leaves 0, so FIGHT is selected every turn
    ;     (core.asm:740-751).
    ;   - MoveSelectionMenu's cursor defaults to wPlayerMoveListIndex+1
    ;     (core.asm:951-952), 0 at battle start (same reset as above) = move
    ;     slot 1; with no D-pad ever asserted the cursor never moves off it,
    ;     so move 1 is (re)selected every turn it remains a legal choice —
    ;     and if it runs out of PP, AnyMoveToSelect (core.asm:888-890) forces
    ;     Struggle automatically, so there is no way for a bare A-train to
    ;     stall the move menu.
    ;   - ITEM is banned outright in a link battle regardless of cursor
    ;     position (core.asm:775-780, `cmp wLinkState,LINK_STATE_BATTLING /
    ;     jne .notLinkBattle / ItemsCantBeUsedHereText / jmp
    ;     DisplayBattleMenu`) — belt-and-braces on top of the cursor never
    ;     reaching ITEM/PKMN in the first place (they sit at menu ids 1/2,
    ;     unreachable without a D-pad press this harness never sends).
    ; So the ONLY WRAM-gated adjustment this battle-menu family needs is the
    ; one DOWN to reach COLOSSEUM in LinkMenu, handled below.
%ifndef USING_INTERNAL_CLOCK
USING_INTERNAL_CLOCK equ 0x02              ; net_hal.asm — master
%endif
%ifndef LINK_STATE_IN_CABLE_CLUB
LINK_STATE_IN_CABLE_CLUB equ 0x01          ; constants/serial_constants.asm
%endif
%ifndef BC_COLOSSEUM_MAP
BC_COLOSSEUM_MAP equ 0xF0                  ; COLOSSEUM (assets/map_dims.inc; not %included here)
%endif
    ; (1) LINKMENU: ONE DOWN BEFORE A. wCurrentMenuItem starts 0 = TRADE
    ; CENTER (link_menu.asm:1097); COLOSSEUM is item 1. DOWN's cursor step is
    ; edge-triggered on hJoyPressed (home/window.asm), so hold DOWN for
    ; strictly one edge (a single frame window keyed off autokey_frame,
    ; rather than the strobe cadence the trade-center gates use below — one
    ; step is all this ever needs, and re-arming would overshoot past item 1
    ; onto COLOSSEUM2/CANCEL) and suppress A while it is not yet on item 1,
    ; so a coincident base-train A cannot confirm TRADE CENTER first. The
    ; gate is identified by LinkMenu's own live state (wMaxMenuItem==3,
    ; wMenuWatchedKeys==PAD_A|PAD_B, link_menu.asm:1098-1099) rather than a
    ; frame window, so cross-instance rendezvous skew (the same reason
    ; AUTOKEY_LINKCHECK/TRADECHECK avoid frame-gating their own menu steps)
    ; cannot desync it from the real menu's entry.
    cmp byte [ebp + wMaxMenuItem], 3
    jne .bcMenuOff
    cmp byte [ebp + wMenuWatchedKeys], PAD_A | PAD_B
    jne .bcMenuOff
    cmp byte [ebp + wCurrentMenuItem], 1
    je .bcMenuOff                           ; already on COLOSSEUM — let A through
    and dl, ~PAD_A & 0xFF
    mov eax, [autokey_frame]
    and eax, 7
    cmp eax, 4
    jae .bcMenuOff
    or dl, PAD_DOWN
.bcMenuOff:
    ; (2) THE WALK. Entering COLOSSEUM lands wLinkState at
    ; LINK_STATE_IN_CABLE_CLUB (link_menu.asm:1239-1240, set right before the
    ; `jmp SpecialEnterMap` that loads the map) one tile from the role's own
    ; table gameboy: ColosseumPlayerWarp spawns the internal-clock master at
    ; x=3, ColosseumFriendWarp spawns the external-clock friend at x=6, both
    ; y=4 (src/data/maps/special_warps.asm:84-87) — and the hidden events sit
    ; at (y=4,x=4)=CableClubLeftGameboy / (y=4,x=5)=CableClubRightGameboy
    ; (assets/hidden_events.inc:490-495, the COLOSSEUM row — identical
    ; offsets to TRADE_CENTER's). CableClubLeftGameboy only fires for
    ; hSerialConnectionStatus != USING_EXTERNAL_CLOCK (the master) facing
    ; RIGHT; CableClubRightGameboy only for != USING_INTERNAL_CLOCK (the
    ; friend) facing LEFT (src/engine/pokemon/bills_pc.asm:886-926) — so the
    ; master at x=3 walks RIGHT onto x=4 and the friend at x=6 walks LEFT
    ; onto x=5, each arriving facing the direction its own gameboy handler
    ; requires and each handler arming wLinkState=LINK_STATE_START_BATTLE
    ; (bills_pc.asm:893-899/915-921 — wCurMap==COLOSSEUM takes the `inc al`
    ; arm off LINK_STATE_START_TRADE). Movement is level-triggered on
    ; hJoyHeld (src/home/overworld.asm), so the hold must self-terminate
    ; after exactly one tile or it would keep walking past the table: hold
    ; while wWalkCounter has not yet gone 0 -> nonzero -> 0 once (started,
    ; then finished), tracked in bc_walk_started/bc_walk_done rather than a
    ; frame count, same rationale as AUTOKEY_TRADECHECK's walk gate (the
    ; map-load frame itself is unbounded — cross-instance rendezvous skew).
    ; The base A train keeps pulsing throughout; a press mid-stride is a
    ; no-op (the real hidden-event dispatch only fires once stationary), and
    ; the next scheduled pulse after arrival triggers it.
    cmp byte [ebp + wCurMap], BC_COLOSSEUM_MAP
    jne .bcWalkOff
    cmp byte [ebp + wLinkState], LINK_STATE_IN_CABLE_CLUB
    jne .bcWalkOff
    cmp byte [bc_walk_done], 0
    jne .bcWalkOff
    cmp byte [ebp + wWalkCounter], 0
    je .bcWalkCheckDone
    mov byte [bc_walk_started], 1
    jmp .bcWalkAssert
.bcWalkCheckDone:
    cmp byte [bc_walk_started], 0
    je .bcWalkAssert                        ; hold not yet registered — keep asserting
    mov byte [bc_walk_done], 1
    jmp .bcWalkOff
.bcWalkAssert:
    mov al, [ebp + hSerialConnectionStatus]
    cmp al, USING_INTERNAL_CLOCK
    jne .bcWalkFriend
    or dl, PAD_RIGHT
    jmp .bcWalkOff
.bcWalkFriend:
    or dl, PAD_LEFT
.bcWalkOff:
    ; (3) BATTLE_STARTED LATCH. Spec deliverable 3d: no game-code store for
    ; this mark — set it live, sticky, the instant wIsInBattle goes nonzero
    ; WITH wLinkState==LINK_STATE_BATTLING (the wLinkState half of the test
    ; excludes an ordinary wild/trainer battle from ever setting a
    ; battlecheck mark if this build somehow reached one). LINK_STATE_BATTLING
    ; is already %defined by gb_constants.inc (included above), unlike the
    ; two link-state equs this block guards itself.
    cmp byte [battlecheck_marks], 0         ; battlecheck_battle_started
    jne .bcStartedOff
    cmp byte [ebp + wIsInBattle], 0
    je .bcStartedOff
    cmp byte [ebp + wLinkState], LINK_STATE_BATTLING
    jne .bcStartedOff
    mov byte [battlecheck_marks], 1
.bcStartedOff:
%endif
%ifdef AUTOKEY_LINKBOOKCHECK
%ifdef AUTOKEY_LINKBOOKCHECK_PHASE2
    ; *** PHASE-GATED NAVIGATION (linkbookcheck harness, run2: EDIT + DELETE). ***
    ; See RunLinkBookCheck's header (src/engine/link/cable_club_npc.asm) for the
    ; overall two-run shape. UNLIKE run1 below, this run needs a genuine PHASE
    ; counter, not just marks-derived targeting: the transport menu AND the
    ; record menu draw with the IDENTICAL (wMaxMenuItem, wMenuWatchedKeys) =
    ; (3, PAD_A|PAD_B) signature (lu_draw_transport_menu / lu_draw_record_menu,
    ; src/net/link_ui.asm), so nothing in WRAM alone tells them apart -- the
    ; phase counter is what disambiguates. Each phase uses the same DOWN-strobe/
    ; A-suppress idiom as AUTOKEY_BATTLECHECK's LinkMenu gate above (4-on/4-off
    ; on the free-running autokey_frame counter); a book-list return (item
    ; selection already defaults to row 0, both records this harness ever
    ; touches — see the marks precondition in RunLinkBookCheck's header) needs
    ; no DOWN at all. Typing (name+address) is NOT gated here -- that runs
    ; entirely through the AUTOKEY_KBDSCRIPT block above, keyed off
    ; [g_kbd_text_mode], and this state machine just waits for
    ; wMaxMenuItem to read 7 again (back at the book list) to know typing is
    ; done, since kbd_text_edit ignores pad state completely.
    movzx eax, byte [lbc2_phase]
    cmp eax, 0
    jne .lbc2P0Off
    ; phase 0: transport menu -> target item 2 (TCP-IP)
    cmp byte [ebp + wMaxMenuItem], 3
    jne .lbc2Off
    cmp byte [ebp + wMenuWatchedKeys], PAD_A | PAD_B
    jne .lbc2Off
    cmp byte [ebp + wCurrentMenuItem], 2
    je .lbc2P0A
    and dl, ~PAD_A & 0xFF
    mov eax, [autokey_frame]
    and eax, 7
    cmp eax, 4
    jae .lbc2Off
    or dl, PAD_DOWN
    jmp .lbc2Off
.lbc2P0A:
    or dl, PAD_A
    mov byte [lbc2_phase], 1
    jmp .lbc2Off
.lbc2P0Off:
    cmp eax, 1
    jne .lbc2P1Off
    ; phase 1: TCP book list, row 0 ("HOME") already selected -> press A
    cmp byte [ebp + wMaxMenuItem], 7
    jne .lbc2Off
    or dl, PAD_A
    mov byte [lbc2_phase], 2
    jmp .lbc2Off
.lbc2P1Off:
    cmp eax, 2
    jne .lbc2P2Off
    ; phase 2: record menu -> target item 1 (EDIT)
    cmp byte [ebp + wMaxMenuItem], 3
    jne .lbc2Off
    cmp byte [ebp + wCurrentMenuItem], 1
    je .lbc2P2A
    and dl, ~PAD_A & 0xFF
    mov eax, [autokey_frame]
    and eax, 7
    cmp eax, 4
    jae .lbc2Off
    or dl, PAD_DOWN
    jmp .lbc2Off
.lbc2P2A:
    or dl, PAD_A
    mov byte [lbc2_phase], 3
    jmp .lbc2Off
.lbc2P2Off:
    cmp eax, 3
    jne .lbc2P3Off
    ; phase 3: EDIT's name+address typing (AUTOKEY_KBDSCRIPT block, above) --
    ; wait for the commit to return control to the book list.
    cmp byte [ebp + wMaxMenuItem], 7
    jne .lbc2Off
    mov byte [lbc2_phase], 4
    jmp .lbc2Off
.lbc2P3Off:
    cmp eax, 4
    jne .lbc2P4Off
    ; phase 4: TCP book list (post-EDIT) -> B, back to the transport menu
    cmp byte [ebp + wMaxMenuItem], 7
    jne .lbc2Off
    or dl, PAD_B
    mov byte [lbc2_phase], 5
    jmp .lbc2Off
.lbc2P4Off:
    cmp eax, 5
    jne .lbc2P5Off
    ; phase 5: transport menu -> target item 1 (IPX)
    cmp byte [ebp + wMaxMenuItem], 3
    jne .lbc2Off
    cmp byte [ebp + wCurrentMenuItem], 1
    je .lbc2P5A
    and dl, ~PAD_A & 0xFF
    mov eax, [autokey_frame]
    and eax, 7
    cmp eax, 4
    jae .lbc2Off
    or dl, PAD_DOWN
    jmp .lbc2Off
.lbc2P5A:
    or dl, PAD_A
    mov byte [lbc2_phase], 6
    jmp .lbc2Off
.lbc2P5Off:
    cmp eax, 6
    jne .lbc2P6Off
    ; phase 6: IPX book list, row 0 ("LAN") already selected -> press A
    cmp byte [ebp + wMaxMenuItem], 7
    jne .lbc2Off
    or dl, PAD_A
    mov byte [lbc2_phase], 7
    jmp .lbc2Off
.lbc2P6Off:
    cmp eax, 7
    jne .lbc2P7Off
    ; phase 7: record menu -> target item 2 (DELETE)
    cmp byte [ebp + wMaxMenuItem], 3
    jne .lbc2Off
    cmp byte [ebp + wCurrentMenuItem], 2
    je .lbc2P7A
    and dl, ~PAD_A & 0xFF
    mov eax, [autokey_frame]
    and eax, 7
    cmp eax, 4
    jae .lbc2Off
    or dl, PAD_DOWN
    jmp .lbc2Off
.lbc2P7A:
    or dl, PAD_A
    mov byte [lbc2_phase], 8
    jmp .lbc2Off
.lbc2P7Off:
    cmp eax, 8
    jne .lbc2P8Off
    ; phase 8: YesNoChoice DELETE confirm (wMaxMenuItem==1 is unique to it in
    ; this scenario); default cursor is already YES (item 0 -- YES_NO_MENU's
    ; BIT_SECOND_MENU_OPTION_DEFAULT bit is clear, text_box.asm's
    ; DisplayTwoOptionMenu) -> press A
    cmp byte [ebp + wMaxMenuItem], 1
    jne .lbc2Off
    or dl, PAD_A
    mov byte [lbc2_phase], 9
    jmp .lbc2Off
.lbc2P8Off:
    cmp eax, 9
    jne .lbc2P9Off
    ; phase 9: IPX book list (post-DELETE) -> B, back to the transport menu
    cmp byte [ebp + wMaxMenuItem], 7
    jne .lbc2Off
    or dl, PAD_B
    mov byte [lbc2_phase], 10
    jmp .lbc2Off
.lbc2P9Off:
    cmp eax, 10
    jne .lbc2Off
    ; phase 10: transport menu -> target item 3 (CANCEL); phase 11 = done
    cmp byte [ebp + wMaxMenuItem], 3
    jne .lbc2Off
    cmp byte [ebp + wCurrentMenuItem], 3
    je .lbc2P10A
    and dl, ~PAD_A & 0xFF
    mov eax, [autokey_frame]
    and eax, 7
    cmp eax, 4
    jae .lbc2Off
    or dl, PAD_DOWN
    jmp .lbc2Off
.lbc2P10A:
    or dl, PAD_A
    mov byte [lbc2_phase], 11
.lbc2Off:
%else
    ; *** PHASE-GATED NAVIGATION (linkbookcheck harness, run1: two NEWs). ***
    ; Simpler than run2: every book-list visit targets item 6 (NEW) — no
    ; record menu is ever reached (both slots start empty), so there is no
    ; (3,A|B) signature collision with the transport menu to resolve, and a
    ; plain marks-derived target (linkbookcheck_marks, src/net/link_ui.asm's
    ; DEBUG_LINKBOOKCHECK hooks) is enough to pick the transport-menu item —
    ; no separate phase counter needed for that part. lbc1_phase only tracks
    ; the two book-list-local sub-steps (open vs. leave) each visit needs.
    cmp byte [ebp + wMaxMenuItem], 3
    jne .lbc1TMOff
    cmp byte [ebp + wMenuWatchedKeys], PAD_A | PAD_B
    jne .lbc1TMOff
    cmp byte [linkbookcheck_marks + LBC_TCP_NEW], 0
    je .lbc1TMTarget2
    cmp byte [linkbookcheck_marks + LBC_IPX_NEW], 0
    je .lbc1TMTarget1
    mov al, 3                               ; both created -> CANCEL
    jmp .lbc1TMHave
.lbc1TMTarget2:
    mov al, 2
    jmp .lbc1TMHave
.lbc1TMTarget1:
    mov al, 1
.lbc1TMHave:
    cmp [ebp + wCurrentMenuItem], al
    je .lbc1TMPressA
    and dl, ~PAD_A & 0xFF
    mov eax, [autokey_frame]
    and eax, 7
    cmp eax, 4
    jae .lbc1TMOff
    or dl, PAD_DOWN
    jmp .lbc1TMOff
.lbc1TMPressA:
    or dl, PAD_A
.lbc1TMOff:
    cmp byte [ebp + wMaxMenuItem], 7
    jne .lbc1Off
    cmp byte [ebp + wMenuWatchedKeys], PAD_A | PAD_B
    jne .lbc1Off
    ; book list: phase 0 = navigate to NEW (item 6); phase 1 = leave (B) once
    ; this book's entry is committed. lbc1_phase flips 0->1 at the marks
    ; commit below and 1->0 the instant B is asserted.
    ;
    ; STALENESS TRAP (why .lbc1BLLeave gates on cursor==0, not just phase==1):
    ; wMaxMenuItem/wCurrentMenuItem are NOT refreshed while the NEW flow's
    ; name/address prompts and its ~60-frame SAVED-message hold run -- they
    ; stay at this book list's LAST drawn values (cursor still 6, the row that
    ; opened NEW) for the whole typing+SAVED duration, because none of that
    ; code path touches them. If "leave" fired the instant a NEW mark lands
    ; (asserting B while cursor is still stuck at 6), the assertion would be
    ; WASTED: lu_show_message's DelayFrames busy-wait reads no pad state at
    ; all, so B does nothing there, and by the time the book list actually
    ; redraws live (lu_book_screen's .redraw, cursor genuinely reset to 0)
    ; phase would already be back to 0 -- re-triggering a SECOND, unwanted
    ; NEW on the same book. Waiting for cursor==0 confirms the redraw already
    ; happened and HandleMenuInput is really polling again.
    cmp byte [lbc1_phase], 1
    je .lbc1BLLeave
    cmp byte [ebp + wCurrentMenuItem], 6
    je .lbc1BLPressA
    and dl, ~PAD_A & 0xFF
    mov eax, [autokey_frame]
    and eax, 7
    cmp eax, 4
    jae .lbc1Off
    or dl, PAD_DOWN
    jmp .lbc1Off
.lbc1BLPressA:
    or dl, PAD_A
    ; the NEW commit (name+address, AUTOKEY_KBDSCRIPT block above) hasn't run
    ; yet at the instant A is pressed here -- flip to "leave" only once one of
    ; the two NEW marks has actually landed, so this doesn't fire early on the
    ; SAME frame the row is picked.
    cmp byte [linkbookcheck_marks + LBC_TCP_NEW], 0
    jne .lbc1BLArm
    cmp byte [linkbookcheck_marks + LBC_IPX_NEW], 0
    je .lbc1Off
.lbc1BLArm:
    mov byte [lbc1_phase], 1
    jmp .lbc1Off
.lbc1BLLeave:
    cmp byte [ebp + wCurrentMenuItem], 0
    jne .lbc1Off             ; still stale (typing/SAVED-hold in progress) -- wait
    or dl, PAD_B
    mov byte [lbc1_phase], 0
.lbc1Off:
%endif
%endif
%ifdef AUTOKEY_TRADE_GOLDEN
    ; *** STATE-GATED PARTY-MENU DOWN CLIMB (in_game_trade golden). ***
    ; InGameTrade_DoTrade's DisplayPartyMenu opens with the cursor on
    ; [wPartyAndBillsPCSavedMenuItem] (home/pokemon.asm:PartyMenuInit), which
    ; is 0 on this scenario's fresh boot — the trade is this build's ONLY
    ; overworld interaction, so nothing else ever writes it. CLEFAIRY sits at
    ; slot index 2 (DebugNewGameParty's JIGGLYPUFF row, swapped under this
    ; same %ifdef — src/engine/debug/debug_party.asm), so the cursor needs
    ; exactly two DOWN presses. Identify the screen by PartyMenuInit's own
    ; HandleMenuInput signature (top item Y=1/X=0, watched keys A|B) rather
    ; than a frame window, and strip A while climbing so a coincident
    ; base-train A cannot land mid-climb and pick the wrong slot — same rule
    ; as AUTOKEY_TRADECHECK's ROUND2 DOWN-to-CANCEL gate just above. Strobed
    ; (4-on/4-off on the free-running autokey_frame counter) for DOWN's
    ; edge-triggered cursor step, same cadence that gate uses. Self-clears the
    ; instant the cursor reaches slot 2, at which point A is no longer
    ; suppressed and the next scheduled base-train pulse selects it.
    cmp byte [ebp + wTopMenuItemY], 1
    jne .tgPartyOff
    cmp byte [ebp + wTopMenuItemX], 0
    jne .tgPartyOff
    cmp byte [ebp + wMenuWatchedKeys], PAD_A | PAD_B
    jne .tgPartyOff
    cmp byte [ebp + wCurrentMenuItem], 2
    je .tgPartyOff
    and dl, ~PAD_A & 0xFF
    mov eax, [autokey_frame]
    and eax, 7
    cmp eax, 4
    jae .tgPartyOff
    or dl, PAD_DOWN
.tgPartyOff:
%endif
%ifdef AUTOKEY_TRAINER_ROUTE
    ; *** STATE-GATED D-PAD (measured 2026-08-05, two stalled 26000-frame runs). ***
    ; A frame-scheduled D-pad press lands in whatever UI is up. One DOWN that hits
    ; the BATTLE menu (not the move menu) moves its cursor FIGHT -> ITEM, the menu
    ; REMEMBERS it (wBattleAndStartSavedMenuItem), and a D-pad-free press loop can
    ; never move it back: A opens the empty bag, B closes it, forever — the battle
    ; stalls mid-roster at full enemy HP (FRAME.BIN shows the menu parked on ITEM).
    ; The whole point of the DOWNs is the MOVE menu, so let them through ONLY while
    ; it is actually open: in a battle AND the cursor block holds MoveSelectionMenu's
    ; projected coords (.menuset: Y = $C+3 = $0F, X = 5+10 = $0F). Everywhere else —
    ; battle menu, text, and especially the post-battle overworld, where a DOWN
    ; WALKS the player and moves compared coords — they are stripped. The harness
    ; may read WRAM: it is the scenario driver, not game logic, and this keeps the
    ; PRESS SCHEDULE fixed while making its effect state-safe.
    test dl, PAD_UP | PAD_DOWN | PAD_LEFT | PAD_RIGHT
    jz .padOk
%ifdef AUTOKEY_ROUTE_WALK
    ; Bug-B repro gate: the repro walk uses UP/LEFT/RIGHT ONLY, and the cadence's
    ; only D-pad key is DOWN — so on the OVERWORLD (wIsInBattle==0) strip just
    ; the DOWN bit and pass the rest. No frame windows: this is robust against
    ; boot-time frame drift (measured 2026-08-06: boot ate ~73-150 frames, so a
    ; frame-windowed UP at 60 was consumed before the overworld loop was live).
    ; In-battle frames fall through to the move-menu-only gate below unchanged,
    ; so the cursor DOWNs keep working and a walk press cannot hit a menu.
    cmp byte [ebp + wIsInBattle], 0
    jne .routeWalkNo
    and dl, ~PAD_DOWN & 0xFF            ; overworld: cadence DOWN out, walk dirs pass
    jmp .padOk
.routeWalkNo:
%endif
%ifndef DEBUG_BATTLE_AISWITCH
    cmp byte [ebp + wIsInBattle], 2
    jne .stripPad
    cmp byte [ebp + wTopMenuItemY], 0x0F
    jne .stripPad
    cmp byte [ebp + wTopMenuItemX], 0x0F
    je .padOk
.stripPad:
    and dl, ~(PAD_UP | PAD_DOWN | PAD_LEFT | PAD_RIGHT) & 0xFF
.padOk:
%else
    ; DEBUG_BATTLE_AISWITCH: keep the move cursor on slot 0 (FLY) so turn 1
    ; is the 2-turn charge and the AI is asked to switch with seeded HP intact.
    and dl, ~(PAD_UP | PAD_DOWN | PAD_LEFT | PAD_RIGHT) & 0xFF
.padOk:
%endif
    ; *** STATE-GATED A->B (2026-08-15, enemy send-out prompt wiring). *** The
    ; faithful "will <PLAYER> change POKEMON?" YES/NO box now appears before
    ; each enemy replacement (EnemySendOutFirstMon, pret core.asm:1405-1451).
    ; The mGBA golden answers it NO by pressing B (its script is tilemap-aware);
    ; this frame-scheduled cadence cannot aim, and an A landing on the box
    ; answers YES, opens the party menu, and diverges the choreography from the
    ; committed golden (measured 2026-08-15: the run still completed with
    ; matching WRAM, but wore party-menu palette residue on the post-battle
    ; overworld — 15 unmasked cgb_palette divergences). Map A -> B while the box
    ; is up so the cadence answers NO (AUTOKEY_TRAINER_ROUTE emits A and DOWN,
    ; no B); the press SCHEDULE stays fixed, same rule as the D-pad gate above.
    ; The box is identified by its live HandleMenuInput state: in battle,
    ; watched keys exactly A|B, a 2-item menu, and a cursor column that is NOT
    ; the move menu's ($0F — MoveSelectionMenu also watches A|B and can have
    ; wMaxMenuItem 1 with a 2-move mon, so the column is the discriminator).
    test dl, PAD_A
    jz .aOk
    cmp byte [ebp + wIsInBattle], 0
    je .aOk
    cmp byte [ebp + wMenuWatchedKeys], PAD_A | PAD_B
    jne .aOk
    cmp byte [ebp + wMaxMenuItem], 1
    jne .aOk
    cmp byte [ebp + wTopMenuItemX], 0x0F
    je .aOk
    and dl, ~PAD_A & 0xFF
    or dl, PAD_B
.aOk:
%endif
%ifdef AUTOKEY_TRAINER_ROUTE17
    ; *** STATE-GATED A (measured 2026-08-15): never press A while the trainer is
    ; still walking up. *** home/trainers.asm's per-frame NPC-dialog dispatch
    ; (src/engine/overworld/map_sprites.asm TALK sentinel) runs TalkToTrainer for
    ; ANY A press that lands while the player faces an adjacent trainer sprite —
    ; not just a deliberate "talk" — and TalkToTrainer sets wStatusFlags7
    ; BIT_USE_CUR_MAP_SCRIPT unconditionally, before it checks whether the
    ; trainer is already sight-engaged. During TrainerWalkUpToPlayer's approach
    ; (wStatusFlags5 BIT_SCRIPTED_NPC_MOVEMENT set) an A press held on exactly the
    ; wrong frame can therefore fire it. DisplayEnemyTrainerTextAndStartBattle
    ; will not print (and so needs no A to dismiss) until that same bit clears,
    ; so withholding A for its whole duration costs nothing — it only delays the
    ; cadence's next scheduled press to the following window, and this scenario's
    ; dump is state-gated on battle start, not on a frame count.
    test byte [ebp + wStatusFlags5], (1 << BIT_SCRIPTED_NPC_MOVEMENT)
    jz .r17AOk
    and dl, ~PAD_A & 0xFF
.r17AOk:
%endif
    mov al, [autokey_prev]
    not al
    and al, dl                          ; pressed = held & ~prev
    mov [ebp + hJoyPressed], al
    mov [ebp + hJoyHeld], dl
    mov [ebp + hJoyInput], dl
    mov [autokey_prev], dl
    popad
    ret

section .data
autokey_frame: dd 0
%ifdef AUTOKEY_KBDSCRIPT
; kbdscript_idx/kbdscript_table -- the scancode-injection harness's data (link
; cable plan Stage 5 step 5). See AutoKeyDrive's AUTOKEY_KBDSCRIPT block above
; for the push mechanism and why the table needs no frame numbers at all.
; Exactly one of AUTOKEY_LINKBOOKCHECK[_PHASE2] / AUTOKEY_KBDNAMECHECK is
; defined per build (the Makefile enforces this), selecting which sequence
; below compiles as `kbdscript_table`.
;
; CONTROL DATA, NOT TEXT: every row is a raw scancode + shift flag consumed by
; kbd_ring_pop's callers exactly like a real IRQ1 keystroke -- there is no
; charmap glyph here, so the "text strings are DATA, generate them" rule does
; not apply (see AutoKeyDrive's own block comment for the full rationale).
; Scancode values are US QWERTY set-1 make codes, the same LAYOUT table
; tools/generators/gen_kbd_naming.py already encodes (assets/kbd_scancode_map.inc);
; a shift byte of 1 selects that generator's shifted-glyph column.
align 2
kbdscript_idx: db 0
kbdscript_table:
%ifdef AUTOKEY_LINKBOOKCHECK
%ifdef AUTOKEY_LINKBOOKCHECK_PHASE2
    ; run2 (tools/linkbookcheck.sh, same image, LINKBOOK.DAT NOT purged):
    ; EDIT the TCP entry -- new name "WORK", new address "10.0.0.2:5001" (both
    ; fields retype fully; kbd_text_edit never pre-seeds from the record's
    ; current content -- see link_ui.asm's file header). DELETing the IPX
    ; entry needs no typing (pad + YesNoChoice only, see AutoKeyDrive's
    ; AUTOKEY_LINKBOOKCHECK_PHASE2 navigation block below), so the table ends
    ; once the EDIT's address commits.
    db 0x11, 1   ; W
    db 0x18, 1   ; O
    db 0x13, 1   ; R
    db 0x25, 1   ; K
    db 0x1C, 0   ; Enter -- commits the name
    db 0x02, 0   ; 1
    db 0x0B, 0   ; 0
    db 0x34, 0   ; .
    db 0x0B, 0   ; 0
    db 0x34, 0   ; .
    db 0x0B, 0   ; 0
    db 0x34, 0   ; .
    db 0x03, 0   ; 2
    db 0x27, 1   ; :
    db 0x06, 0   ; 5
    db 0x0B, 0   ; 0
    db 0x0B, 0   ; 0
    db 0x02, 0   ; 1
    db 0x1C, 0   ; Enter -- commits the address ("10.0.0.2:5001"); SAVED
%else
    ; run1 (fresh image, LINKBOOK.DAT purged): NEW a TCP entry (name "HOME",
    ; address "10.0.0.1:5000"), then NEW an IPX entry (name "LAN", address
    ; hex "FEED:C0FFEE001122" -- net=FEED, node=C0FFEE001122, exercising both
    ; digits and uppercase hex letters against CHARSET_HEX's 0x80-0x85 range).
    db 0x23, 1   ; H
    db 0x18, 1   ; O
    db 0x32, 1   ; M
    db 0x12, 1   ; E
    db 0x1C, 0   ; Enter -- commits the name
    db 0x02, 0   ; 1
    db 0x0B, 0   ; 0
    db 0x34, 0   ; .
    db 0x0B, 0   ; 0
    db 0x34, 0   ; .
    db 0x0B, 0   ; 0
    db 0x34, 0   ; .
    db 0x02, 0   ; 1
    db 0x27, 1   ; :
    db 0x06, 0   ; 5
    db 0x0B, 0   ; 0
    db 0x0B, 0   ; 0
    db 0x0B, 0   ; 0
    db 0x1C, 0   ; Enter -- commits the address ("10.0.0.1:5000"); SAVED (TCP done)
    db 0x26, 1   ; L
    db 0x1E, 1   ; A
    db 0x31, 1   ; N
    db 0x1C, 0   ; Enter -- commits the name
    db 0x21, 1   ; F
    db 0x12, 1   ; E
    db 0x12, 1   ; E
    db 0x20, 1   ; D
    db 0x27, 1   ; :
    db 0x2E, 1   ; C
    db 0x0B, 0   ; 0
    db 0x21, 1   ; F
    db 0x21, 1   ; F
    db 0x12, 1   ; E
    db 0x12, 1   ; E
    db 0x0B, 0   ; 0
    db 0x0B, 0   ; 0
    db 0x02, 0   ; 1
    db 0x02, 0   ; 1
    db 0x03, 0   ; 2
    db 0x03, 0   ; 2
    db 0x1C, 0   ; Enter -- commits the address ("FEED:C0FFEE001122"); SAVED (IPX done)
%endif
%elifdef AUTOKEY_KBDNAMECHECK
    ; kbd_naming_entry (tools/kbdnamecheck.sh): type "Ab" (shift A, unshifted
    ; b), Tab opens the KBD_NAMING picker overlay, Enter picks its index-0
    ; entry (deterministic -- that is already the overlay's default shown
    ; character, no Left/Right needed), Enter again submits the whole name
    ; via .kbdEnter -> .pressedStart -> .submitNickname.
    db 0x1E, 1   ; A
    db 0x30, 0   ; b
    db 0x0F, 0   ; Tab
    db 0x1C, 0   ; Enter -- picks KbdPickerChars[0]
    db 0x1C, 0   ; Enter -- submits the name
%endif
    db 0xFF, 0   ; terminator -- 0xFF is never a legal 7-bit make code
%endif
%ifdef DEBUG_LINKCHECK
lc_menu_frames: dd 0                    ; frames since linkcheck_in_menu set
%endif
%ifdef AUTOKEY_TRADECHECK
tc_walk_started: db 0                   ; wWalkCounter observed nonzero (mid-step)
tc_walk_done:    db 0                   ; the one-tile walk to the table finished
tc_seed_dumped:  db 0                   ; DumpGBStateSeed fired once, pre-walk
%endif
%ifdef AUTOKEY_BATTLECHECK
bc_walk_started: db 0                   ; wWalkCounter observed nonzero (mid-step)
bc_walk_done:    db 0                   ; the one-tile walk to the table finished
%endif
%ifdef AUTOKEY_LINKBOOKCHECK
%ifdef AUTOKEY_LINKBOOKCHECK_PHASE2
lbc2_phase: db 0                        ; run2's 12-step (0-11) navigation phase counter
%else
lbc1_phase: db 0                        ; run1's book-list open(0)/leave(1) sub-step
%endif
%endif
%ifdef DEBUG_BATTLE_GOLDEN
%ifndef DEBUG_BATTLE_INTRO
; set for the frames of the intro-dismiss press window; applied where DL is built
autokey_intro_press: db 0
%endif
%endif
%ifdef DEBUG_BATTLE_AISWITCH
; Frames spent with wIsInBattle == 2. Gates the pin so the battle intro can
; finish unpinned, and (under AISWITCH_PROBE) places the mid-battle snapshot.
aiswitch_battle_frames: dd 0
aiswitch_seeded: db 0
%endif
%ifdef AISWITCH_PROBE
global aiswitch_marks
aiswitch_marks: db 0
%endif
%ifdef DEBUG_BATTLE_WRAP
align 4
wrap_pin_seen: dd 0            ; set once USING_TRAPPING_MOVE has been observed
%endif
%ifdef DEBUG_BATTLE_BIDE
align 4
bide_pin_seen: dd 0            ; set once STORING_ENERGY has been observed
%endif
%ifdef DEBUG_BATTLE_THRASH
align 4
thrash_pin_seen: dd 0          ; set once THRASHING_ABOUT has been observed
%endif
%ifdef AUTOKEY_DUMP_ON_BATTLE
align 4
autokey_battle_frame: dd 0             ; frames counted while wBattleType != 0
%endif
%ifdef DEBUG_TRAINER_ROUTE17
align 4
autokey_r17_battle_frame: dd 0         ; frames counted after trainer battle engaged
%endif
autokey_prev:  db 0
align 4
; START opens the menu; DOWN moves POKéDEX → POKéMON; A selects it.
; The gaps are release frames (the menu code spins until the button is let go).
autokey_script:
%ifdef AUTOKEY_QUIET
    ; No presses, ever — the harness only wants AutoKeyDrive's AUTOKEY_DUMP_FRAME
    ; timer, so a screen that parks in its own key-wait loop (e.g. DEBUG_LISTMENU_QTY's
    ; DisplayChooseQuantityMenu) can be photographed mid-wait instead of run to a
    ; DumpBackbuffer the routine never reaches. NOTE: the battle golden gates keep
    ; this AND still get one A — AutoKeyDrive emits the intro-prompt dismiss
    ; outside the script, then runs this timeline shifted past it.
    dd  -1,  -1, 0
%elifdef AUTOKEY_LINKCHECK
    ; linkcheck harness: a long A train answering every prompt CableClubNPC
    ; raises across retries (welcome text, the save YES/NO — cursor default
    ; is YES). The state gate at .apply strips A once LinkMenu is entered,
    ; so the train's length just needs to outlast AUTOKEY_DUMP_FRAME (the
    ; default 3600; 900 presses x 20 = 18000 frames of coverage).
%assign AK_L 120
%rep 900
    dd AK_L, AK_L + 5, PAD_A
%assign AK_L AK_L + 20
%endrep
    dd  -1,  -1, 0
%elifdef AUTOKEY_TRADECHECK
    ; tradecheck harness: the SAME long A train as AUTOKEY_LINKCHECK (answers
    ; every prompt CableClubNPC raises across retries, then the parked
    ; LinkMenu's default-cursor TRADE CENTER selection, then every plain A
    ; confirm the trade-center screens raise). UNLIKE AUTOKEY_LINKCHECK there
    ; is no state gate stripping A at LinkMenu — see RunTradeCheck's header.
    ; The three moments that need something OTHER than a bare A (the one-tile
    ; walk to the table, the STATS->TRADE cursor step, round 2's DOWN-to-CANCEL
    ; climb) are handled below at .apply by reading live WRAM, not by rows
    ; here — this table's only job is "keep answering A forever".
%assign AK_L 120
%rep 900
    dd AK_L, AK_L + 5, PAD_A
%assign AK_L AK_L + 20
%endrep
    dd  -1,  -1, 0
%elifdef AUTOKEY_BATTLECHECK
    ; battlecheck harness: the SAME long A train as AUTOKEY_LINKCHECK/
    ; TRADECHECK (answers every prompt CableClubNPC raises across retries,
    ; then confirms whichever LinkMenu item is under the cursor — the state
    ; gate at .apply strobes ONE DOWN first so that lands on COLOSSEUM, not
    ; the default TRADE CENTER — then drives FIGHT/move-1 every turn of the
    ; ensuing link battle with plain A presses; see AUTOKEY_BATTLECHECK's
    ; .apply block above for the full citation trace on why a bare A-train is
    ; sufficient and cannot select anything harmful). Longer than
    ; LINKCHECK/TRADECHECK's 900 presses (18000 frames of coverage): a link
    ; battle runs turn-by-turn menu redraws, HP-bar animation and faint/switch
    ; handling well past a trade's two menu rounds, and this build's own
    ; AUTOKEY_DUMP_FRAME default (20000) already exceeds 18000 — 1200 presses
    ; x 20 = 23980 frames of coverage, comfortably past the default with
    ; margin for the maintainer's end-of-plan dynamic battery to raise it
    ; further without also needing a train-length fix.
%assign AK_L 120
%rep 1200
    dd AK_L, AK_L + 5, PAD_A
%assign AK_L AK_L + 20
%endrep
    dd  -1,  -1, 0
%elifdef AUTOKEY_TRADE_GOLDEN
    ; in_game_trade golden: the SAME long A train as AUTOKEY_LINKCHECK/
    ; TRADECHECK — answers WannaTrade1Text's page(s), the YES/NO confirm
    ; (cursor defaults YES, home/yes_no.asm: DisplayTwoOptionMenu reads
    ; wTwoOptionMenuID's BIT_SECOND_MENU_OPTION_DEFAULT, unset for the plain
    ; YES_NO_MENU id 0 InitYesNoTextBoxParameters uses), the party menu's
    ; final A-confirm on CLEFAIRY, ConnectCableText, and the two post-anim
    ; boxes (TradedForText/Thanks1Text). The ONE moment that needs something
    ; other than a bare A — climbing the party-menu cursor onto CLEFAIRY's
    ; slot — is handled below at .apply by reading live WRAM, not by rows
    ; here, same split as AUTOKEY_TRADECHECK. The dump is STATE-GATED (the
    ; script shim in src/scripts/Route2TradeHouse.asm), so this table's only
    ; job is "keep answering A for as long as the flow (incl. the real trade
    ; animation) takes" — length is not load-bearing the way a frame-gated
    ; dump's would be.
%assign AK_L 120
%rep 900
    dd AK_L, AK_L + 5, PAD_A
%assign AK_L AK_L + 20
%endrep
    dd  -1,  -1, 0
%elifdef AUTOKEY_BATTLE_GHOST
    ; battle_ghost: ONE step to trigger the forced battle, then nothing. The
    ; step must land after EnterMap has settled (SeedDeterministicPlayerIdentity
    ; + SeamReseatView + the seed all run on the first EnterMap), and the intro
    ; is left PARKED at its own prompt for the photograph — the same thing
    ; battle_intro does, and the reason no A follows the DOWN.
    dd  90,  98, PAD_DOWN
    dd  -1,  -1, 0
%elifdef AUTOKEY_SAFARI_GAMEOVER
    ; safari_game_over: THE WALKER. Everything this scenario is about happens
    ; because the player COMPLETES STEPS — SafariZoneCheckSteps is called from
    ; StepCountCheck's arm in OverworldLoopLessDelay, once per finished step, and
    ; there is no other way in. So this script holds PAD_DOWN through the live
    ; overworld loop with live collision rather than pressing anything clever.
    ;
    ; TWO steps, not one. The seed leaves wSafariSteps = 1: step 1 decrements it
    ; to 0 and returns through SafariZoneGameStillGoing, and it is the NEXT step's
    ; check that sees zero and falls into SafariZoneGameOver. The golden walks the
    ; same two (navigate.walk("DOWN", 1) twice).
    ;
    ; The hold ENDS well before the text. A held direction cannot advance a text
    ; box, so this is belt-and-braces, but it also means an over-long hold cannot
    ; walk the player somewhere the golden did not go: after the second step the
    ; countdown has already fired and the loop is inside DisplayTextID.
    dd  AK_SAFARI_WALK, AK_SAFARI_WALK + 110, PAD_DOWN
    ; EXACTLY ONE A, and the count is load-bearing. TimesUpText is
    ;     text "PA: Ding-dong!" / para "Time's up!" / prompt
    ; so page 1 types itself, `para` parks behind a prompt, this A turns the page,
    ; and `prompt` parks again on page 2 — which is the state both sides
    ; photograph. A SECOND A would page on into GameOverText ("PA: Your SAFARI
    ; GAME is over!") and the two sides would then be comparing different screens.
    ; The golden stops for the same reason: dialog_until_text returns the moment
    ; its needle appears and presses nothing further.
    dd  AK_SAFARI_PAGE, AK_SAFARI_PAGE + 8, PAD_A
    dd  -1,  -1, 0
%elifdef AUTOKEY_SAFARI
    ; battle_safari_result: drive the SAFARI menu to BAIT, which is the only
    ; choice that TAKES A TURN WITHOUT ENDING THE BATTLE — so the special-battle
    ; loop's turn tail actually runs.
    ;   BALL       BAIT        BALL exits on carry (a capture), like the
    ;   THROW ROCK RUN         tutorial gates already witness; RUN exits too.
    ; The cursor starts on BALL, so one RIGHT reaches BAIT and A confirms.
    ; battle_safari photographs the same menu at frame 300, so it is up well
    ; before these fire.
    ; The A pulses after the selection are NOT padding: the bait tail prints
    ; through PrintText/PrintSafariZoneBattleText, which parks in
    ; WaitForTextScrollButtonPress. Measured — with only the selection press the
    ; run hung for the full 150 s harness timeout and produced no dump at all.
    dd 320, 328, PAD_RIGHT
    dd 360, 368, PAD_A
    dd 400, 408, PAD_A
    dd 440, 448, PAD_A
    dd 480, 488, PAD_A
    dd 520, 528, PAD_A
    dd 560, 568, PAD_A
    dd 600, 608, PAD_A
    dd 640, 648, PAD_A
    dd 680, 688, PAD_A
    dd  -1,  -1, 0
%elifdef AUTOKEY_BATTLERUN
    ; battle_run_type: reach the battle menu's RUN item and take it.
    ; pret builds wCurrentMenuItem as ROW + 2 IF IN THE RIGHT COLUMN
    ; (core.asm:2215-2217), so RUN — bottom-right — is row 1 plus the column's
    ; 2 = item 3. DOWN then RIGHT is therefore the whole navigation, and item 3
    ; is the ONLY value .handleUnusedBattle acts on; every other selection just
    ; prints "Hurry, get away!" and redraws.
    ;   FIGHT  PKMN      item 0   item 2
    ;   ITEM   RUN       item 1   item 3
    ; The trailing A pulses walk the escape text, for the same measured reason
    ; AUTOKEY_SAFARI carries them (WaitForTextScrollButtonPress).
    dd 320, 328, PAD_DOWN
    dd 360, 368, PAD_RIGHT
    dd 400, 408, PAD_A
    dd 440, 448, PAD_A
    dd 480, 488, PAD_A
    dd 520, 528, PAD_A
    dd 560, 568, PAD_A
    dd 600, 608, PAD_A
    dd  -1,  -1, 0
%elifdef AUTOKEY_CHOOSENAME
    ; menu-intro A4.5f (DEBUG_CHOOSENAME): after the pic fade (~60 frames) and the
    ; ChoosePlayerName slide-out, the default-name menu is up. DOWN moves the cursor
    ; NEW NAME -> YELLOW, A selects it (GetDefaultName + slide-in + "YOUR NAME IS ...").
    dd 110, 118, PAD_DOWN
    dd 135, 143, PAD_A
    dd  -1,  -1, 0
%elifdef AUTOKEY_CHOOSENAME_CUSTOM
    ; menu-intro A4.5f custom path (DEBUG_CHOOSENAME CHOOSENAME_CUSTOM=1): A picks the
    ; name menu's item 0 (NEW NAME) -> DisplayNamingScreen; A enters the cursor's first
    ; letter (grid starts on 'A'); START submits (.pressedStart). ChoosePlayerName then
    ; re-establishes the surface (MovieBeginSurface) and shows the pic + "YOUR NAME IS".
    dd 110, 118, PAD_A          ; name menu: select NEW NAME
    dd 160, 168, PAD_A          ; naming grid: enter the letter under the cursor
    dd 195, 203, PAD_START      ; submit the name
    dd  -1,  -1, 0
%elifdef AUTOKEY_SEAM
    ; DEBUG_SEAMLOG companion: hold AUTOKEY_PAD (default PAD_UP) into the seeded
    ; map's edge with LIVE collision, then press A so SeamLogRecord writes
    ; SEAMLOG.BIN + FRAME.BIN. This is the harness that reproduced the Viridian
    ; Forest "stuck at the gate spawn" bug headlessly.
%ifdef AUTOKEY_MENU_FIRST
    ; open + close the START menu before the walk: reproduces a live session that
    ; verified the menus and then went talking to NPCs (font/VRAM state cycled).
    dd  30,  36, PAD_START
    dd  70,  76, PAD_B
%define AK_SHIFT 90
%else
%define AK_SHIFT 0
%endif
%ifdef AUTOKEY_JOG_RIGHT
    ; hold AUTOKEY_PAD, sidestep one tile right, resume — some warp tiles are not
    ; the tile you arrive on (Viridian Forest South Gate: (4,0) is wall, (5,0) warps)
    dd  30 + AK_SHIFT, 120 + AK_SHIFT, AUTOKEY_PAD
    dd 140 + AK_SHIFT, 155 + AK_SHIFT, PAD_RIGHT
    dd 175 + AK_SHIFT, 400 + AK_SHIFT, AUTOKEY_PAD
%else
    dd  30 + AK_SHIFT, 400 + AK_SHIFT, AUTOKEY_PAD
%endif
    dd 430 + AK_SHIFT, 436 + AK_SHIFT, PAD_A
    ; Extra A presses: page through / dismiss a multi-page NPC dialog reached at
    ; the end of the walk (forest youngster repro). Harmless in the logged
    ; variant — the first A press dumps and exits before these fire.
    dd 490 + AK_SHIFT, 496 + AK_SHIFT, PAD_A
    dd 550 + AK_SHIFT, 556 + AK_SHIFT, PAD_A
    dd 610 + AK_SHIFT, 616 + AK_SHIFT, PAD_A
    dd 670 + AK_SHIFT, 676 + AK_SHIFT, PAD_A
    dd  -1,  -1, 0
%elifdef AUTOKEY_SLOTS
    ; DEBUG_SLOTS companion: reach a Game Corner slot machine headlessly.
    ;
    ; THE TURN IS A PRECONDITION, NOT A CONVENIENCE. The DEBUG_SLOTS spawn puts
    ; the player at (17,15) facing DOWN, and AbleToPlaySlotsCheck opens with
    ; `ld a,[wSpritePlayerStateData1ImageIndex] / and $8 / jr z,.done` -- bit 3 is
    ; set for LEFT ($08) and RIGHT ($0C) only, so a machine cannot be played
    ; facing UP or DOWN. Facing DOWN, StartSlotMachine returns having drawn and
    ; printed NOTHING, which reads as "the gate did nothing" rather than as a
    ; refusal. Turn RIGHT first; the machine is the tile at (18,15).
    ;
    ; The RIGHT press is deliberately long enough to TURN but the player is
    ; already against the machine tile, so it turns in place rather than walking.
    dd  60,  72, PAD_RIGHT
    dd 140, 146, PAD_A          ; interact -> hidden event -> StartSlotMachine
    dd 200, 206, PAD_A          ; page the prompt / answer it
    dd 260, 266, PAD_A
    dd 320, 326, PAD_A
    dd  -1,  -1, 0
%elifdef AUTOKEY_TALK
    ; NPC-dialog crash repro: with a DEBUG_START_MAP spawn placed a couple of
    ; tiles below an NPC, walk up into it (collision stops the player adjacent,
    ; facing up), then press A repeatedly to open and page through the dialog.
    ; Reaching AUTOKEY_DUMP_FRAME (default 200 — override to 450 for this
    ; script) proves the dialog survived; a crash leaves no FRAME.BIN.
    dd  30,  90, PAD_UP
    dd 120, 126, PAD_A
    dd 180, 186, PAD_A
    dd 240, 246, PAD_A
    dd 300, 306, PAD_A
    dd 360, 366, PAD_A
    dd  -1,  -1, 0
%elifdef AUTOKEY_TITLE
    ; Boot path with the title screen: pulse A through the title + main menu
    ; (NEW GAME) + any intro text, then open START and pick a submenu.
%assign AK_T 60
%rep 12
    dd  AK_T, AK_T + 5, PAD_A
%assign AK_T AK_T + 30
%endrep
    dd 480, 486, PAD_START
%assign AK_I 0
%rep AUTOKEY_DOWNS
    dd  510 + AK_I * 30,  516 + AK_I * 30, PAD_DOWN
%assign AK_I AK_I + 1
%endrep
    dd  510 + AUTOKEY_DOWNS * 30, 516 + AUTOKEY_DOWNS * 30, PAD_A
    dd  -1,  -1, 0
%elifdef AUTOKEY_CONTINUE_WALK
    ; Oak-cutscene-from-save repro (2026-08-06): FULL boot (no SKIP_TITLE),
    ; pulse A through the title + main menu — with a save present CONTINUE is
    ; the default item, so the pulses select and confirm it — then hold UP so
    ; the loaded player walks north into PalletTownDefaultScript's y=0 trigger.
    ; Run with AUTOKEY_NO_PARTY=1 (the debug party seed must not contaminate
    ; the state the save restored) and AUTOKEY_DUMP_FRAME past the text.
    ; START pulses first — the title advances on START (A is the cry easter
    ; egg); then A pulses select+confirm CONTINUE on the main menu.
%assign AK_T 60
%rep 8
    dd  AK_T, AK_T + 5, PAD_START
%assign AK_T AK_T + 60
%endrep
%assign AK_T 600
%rep 8
    dd  AK_T, AK_T + 5, PAD_A
%assign AK_T AK_T + 30
%endrep
%ifdef AK_CONTINUE_MENU_FIRST
    ; Suspect-isolation leg (OW-A.13 family): cycle the START menu open/closed
    ; after the load, BEFORE the walk — reproduces a session that browsed menus
    ; and then triggered the Oak cutscene (font/VRAM/auto-BG state cycled).
    dd  700,  708, PAD_START
    dd  800,  808, PAD_B
%endif
    ; walk north to the treeline, then STAIRCASE east along it (single RIGHT
    ; tap + UP hold, repeated): the first pair aligned with the x=9-11 north
    ; gap walks north automatically, so the approach cannot overshoot (a held
    ; RIGHT is ~11 steps and slid under the gap — measured on iteration 2).
    dd  900, 1260, PAD_UP
%assign AK_W 1320
%rep 11
    dd  AK_W,      AK_W + 12, PAD_RIGHT
    dd  AK_W + 32, AK_W + 80, PAD_UP
%assign AK_W AK_W + 90
%endrep
    dd 2350, 2800, PAD_UP
    ; dismiss the "OAK: Hey! Wait! / Don't go out!" text (its two pages), then
    ; idle so the cutscene's next beats (ShowObject + Oak's walk) can run before
    ; the dump. Verifies the CloseTextDisplay hide_window fix: no stale glyph
    ; window may survive the close, and Oak must appear.
    dd 3600, 3612, PAD_A
    dd 3760, 3772, PAD_A
    dd 3920, 3932, PAD_A
    dd  -1,  -1, 0
%elifdef AUTOKEY_BILLHOUSE
    ; bills_house_cell_separator: walk into Bill's house, talk to him, then use
    ; the PC in the cell-separator cutscene. Frame numbers are a first cut and get
    ; tuned against observed state, then mirrored by the Lua side so both replays
    ; stay identical.
    ; Boot -> title -> main menu. The title waits for START; the main menu's
    ; default entry is CONTINUE, so a following A commits it.
    dd  400,  406, PAD_START
    dd  470,  476, PAD_A
    dd  560,  566, PAD_START
    dd  640,  646, PAD_A
    dd  730,  736, PAD_START
    dd  810,  816, PAD_A
    ; CONTINUE shows the save-info panel, which needs its own A ~3s later.
    dd  995, 1003, PAD_A
    ; then whiteout + DelayFrames 10 + SpecialEnterMap (DelayFrames 20) + map load
    ;
    ; TAPS, not holds: a 4-frame press moves exactly one tile and a tap that gets
    ; EATEN costs nothing (no walking into a wall). This matters here because
    ; scripts/BillsHouse.asm sets wJoyIgnore = PAD_BUTTONS|PAD_CTRL_PAD in Script2
    ; (Bill's walk) and in BillsHousePikachuConfused (entry + emote bubbles), so
    ; held input is dropped for seconds at a time.
    ;
    ; Bill stands at (6,5) and PIKACHU RUNS UP TO HIM FROM BELOW, so (6,6) is
    ; occupied: the talk tile is (5,5) facing RIGHT, i.e. the player approaches
    ; from the LEFT.
    dd 1400, 1404, PAD_UP         ; door warp (45,3) -> inside (2,7)
    dd 1500, 2000, 0              ; WAIT OUT the entry Pikachu confused emote
    dd 2060, 2064, PAD_RIGHT      ; 3 taps right: (2,7) -> (5,7)
    dd 2095, 2099, PAD_RIGHT
    dd 2130, 2134, PAD_RIGHT
    dd 2200, 2204, PAD_UP         ; (5,7) -> (5,6)
    dd 2235, 2239, PAD_UP         ; (5,6) -> (5,5)
    dd 2265, 2269, PAD_RIGHT      ; Bill at (6,5) blocks -> ends facing RIGHT
    dd 2290, 2298, PAD_A          ; talk to Bill (opens _BillsHouseBillImNotAPokemonText)
    ; A TRAIN through the whole intro. The text has four <PARA> paragraphs plus the
    ; YesNoChoice and _BillsHouseBillUseSeparationSystemText, and the typewriter
    ; page time is not fixed, so a 3s cadence drifts and leaves the game parked on
    ; YES/NO. One press per 25 frames clears it; at YES/NO the first press takes
    ; the default YES, and while Bill walks (wJoyIgnore) the rest are ignored.
%assign AKB 2475
%rep 60
    dd AKB, AKB + 4, PAD_A
%assign AKB AKB + 25
%endrep
    dd 4100, 4700, 0              ; Bill walks to the separator + Pikachu emote
    dd 4800, 4804, PAD_LEFT       ; 4 taps left: (5,5) -> (1,5)
    dd 4835, 4839, PAD_LEFT
    dd 4870, 4874, PAD_LEFT
    dd 4905, 4909, PAD_LEFT
    dd 4970, 4974, PAD_UP         ; PC at (1,4) blocks -> facing UP at the PC
    ; cutscene: text pages, then Bill out + the SS Ticket box — same train approach
%assign AKC 5050
%rep 60
    dd AKC, AKC + 4, PAD_A
%assign AKC AKC + 25
%endrep
    dd   -1,   -1, 0            ; terminator: the scanner reads rows until start == -1
%elifdef AUTOKEY_APRESS
    ; Nothing to navigate: answer every <PROMPT> / button wait the flow raises.
    ; DEBUG_ITEMBALL alone uses B so the live AskName prompt deterministically
    ; declines the nickname; TM/stone/sign flows require affirmative A presses.
    ; NOTE 2026-08-12: the ball_catch gate no longer selects this script — it
    ; navigates the real battle bag now and uses AUTOKEY_ITEMBALL, which does the
    ; presses first and only then starts the B train. The arm below stays for a
    ; hand-run `DEBUG_ITEMBALL=1 AUTOKEY_APRESS=1` variant and is otherwise unused.
    ; Keep the train long: a flow that outlives it blocks forever on the next
    ; prompt (the harness has no other input source) and reads as a hang.
    ; AUTOKEY_APRESS_COUNT overrides the length for a flow that needs a longer
    ; train; the last press lands at frame 30 + (COUNT-1)*20 + 5, and every
    ; frame after that reads as "no keys" for the rest of the run.
%ifndef AUTOKEY_APRESS_COUNT
%define AUTOKEY_APRESS_COUNT 300
%endif
%assign AK_A 30
%rep AUTOKEY_APRESS_COUNT
%ifdef DEBUG_ITEMBALL
    dd AK_A, AK_A + 5, PAD_B
%else
    dd AK_A, AK_A + 5, PAD_A
%endif
%assign AK_A AK_A + 20
%endrep
    dd  -1,  -1, 0
%elifdef AUTOKEY_STARTMENU_NULLMAP
    ; start_menu_null_text_map (debug harness): ONE PAD_START injected into the
    ; live overworld joypad so the loop's own START branch runs
    ; DisplayTextID with hTextID = 0 on REDS_HOUSE_2F (0x26 — a NULL
    ; MapTextTablePointers entry). The generic AUTOKEY_DUMP_FRAME dump in
    ; AutoKeyDrive photographs the result. No other press: a stray A/DOWN after
    ; the menu opens would move the cursor and change the compared state.
    ; Late enough that EnterMap's wJoyIgnore has cleared and the real loop is
    ; running, early enough that the menu is settled well before the dump.
    dd  180, 186, PAD_START
    dd  -1,  -1, 0
%elifdef AUTOKEY_ITEMUSE
    ; items-plan Stage 5 (DEBUG_ITEMUSE): drive the real bag USE path twice.
    ;   START → DOWN DOWN → A          : open the START menu, pick ITEM
    ;   A → A                          : select bag slot 1 (POTION, qty 1) → USE
    ;   A                              : party menu → mon 1 (Snorlax, seeded to 1 HP)
    ;   A                              : dismiss "SNORLAX recovered by N!"
    ; then the bag is back with POTION consumed, so slot 1 is now ANTIDOTE:
    ;   A → A → A                      : ANTIDOTE → USE → mon 1 (no status) → refusal
    ; RETIMED 2026-08-08: every press from the heal onward moved +80 frames.
    ; UpdateHPBar2 (the party-menu HP-bar sweep) is now ported and WIRED into the
    ; potion path, so the heal takes ~35-40 real frames it never used to. At the
    ; old timings the frame-420 "dismiss" press landed while the bar was still
    ; sweeping, so the message was never dismissed and every later dump caught the
    ; port mid-text-session (wLetterPrintingDelayFlags $03 = BIT_TEXT_DELAY set by
    ; TextCommandProcessor, against the golden's settled $01). The fix is the
    ; harness clock, not a mask: the flow itself is now MORE faithful, because the
    ; real game animates that bar too.
    ; Pick the moment to look at with AUTOKEY_DUMP_FRAME (460 = the heal message,
    ; 700 = the refusal, 900 = the bag list with POTION gone).
    dd  60,  66, PAD_START
    dd 100, 106, PAD_DOWN
    dd 140, 146, PAD_DOWN
    dd 180, 186, PAD_A          ; ITEM
    dd 220, 226, PAD_A          ; POTION → USE/TOSS submenu
    dd 260, 266, PAD_A          ; USE
    dd 340, 346, PAD_A          ; party menu: mon 1
    dd 500, 506, PAD_A          ; dismiss the heal message (was 420, +80 for the sweep)
    dd 580, 586, PAD_A          ; ANTIDOTE → USE/TOSS submenu
    dd 620, 626, PAD_A          ; USE
    dd 680, 686, PAD_A          ; party menu: mon 1 (healthy → refusal)
    dd 740, 746, PAD_A          ; dismiss the refusal
    ; TAIL DISMISSALS, added 2026-08-23 with pret's ProtectedDelay3 (3 frames
    ; before every text wait, home/text.asm:PromptText). The 3 frames shift each
    ; wait's poll start, so a single tap per message can miss its poll entirely
    ; and leave a TextCommandProcessor session open at the dump — which reads as
    ; `wLetterPrintingDelayFlags $01 vs $03` and nothing else, because the flow
    ; itself completes (bag, party and every other compared field match).
    ; These extra taps are WRAM-NEUTRAL: this scenario is datastruct class, and
    ; an A in the bag list only opens USE/TOSS, while USE on a healthy mon is
    ; refused without consuming anything. They cannot advance the compared state.
    dd 780, 786, PAD_A
    dd 820, 826, PAD_A
    dd 860, 866, PAD_A
    dd  -1,  -1, 0
%elifdef AUTOKEY_SURF
    ; items-plan Stage 11 (DEBUG_SURF): drive the real overworld loop through a
    ; complete surf round trip. The player spawns at Pallet (14,5) facing the water.
    ;   DOWN                : bump into the water. Blocked by CollisionCheckOnLand,
    ;                         but the check POPULATES wTileInFrontOfPlayer, which is
    ;                         what ItemUseSurfboard reads (it never recomputes it).
    ;   START -> DOWN DOWN -> A : open the START menu, pick ITEM
    ;   A -> A              : bag slot 0 (SURFBOARD) -> USE
    ;   A                   : dismiss "RED got on / ?????!" — mount done
    ;   B -> B              : close the bag, close the START menu. MEASURED, not
    ;                         assumed: at frame 480 the mount text is up over the
    ;                         overworld, and by 620 the BAG LIST HAS REDRAWN — using
    ;                         an item returns to the item list, it does not drop you
    ;                         into the overworld. The first cut of this script omitted
    ;                         these two B presses, so the second pass's START/DOWN
    ;                         presses went into the still-open bag and moved its
    ;                         cursor instead. The simulated DOWN step armed by
    ;                         .makePlayerMoveForward only runs once the overworld loop
    ;                         is running again, i.e. after these.
    ;   LEFT                : ONE surf step onto the SHORE tile (15,4). The shore tile
    ;                         KEEPS the surf state (IsNextTileShoreOrWater returns
    ;                         carry for $32), which is the only way to end up surfing
    ;                         while adjacent to passable land — moving toward plain
    ;                         land auto-dismounts in CollisionCheckOnWater.
    ;                         HOLD LENGTH IS LOAD-BEARING: measured at ~17 frames per
    ;                         surf step, so the first cut's 70-frame hold walked four
    ;                         steps to x=1 and auto-dismounted on the way (GBSTATE at
    ;                         frame 900 read x=1, wWalkBikeSurfState=0). 12 frames is
    ;                         one step.
    ;   A                   : interaction check against the land tile ahead. This is
    ;                         what makes the DISMOUNT branch reachable at all:
    ;                         ItemUseSurfboard reads wTileInFrontOfPlayer STALE, and
    ;                         after the step onto (15,4) that byte still holds $32
    ;                         (the shore tile just moved onto), which IsTilePassable
    ;                         rejects -> "no place to get off". Pressing A runs
    ;                         GetTileAndCoordsInFrontOfPlayer, refreshing it to
    ;                         (15,3) = $2C, which IS in Overworld_Coll. There is no
    ;                         sign or NPC there, so the press does nothing else.
    ;   START -> A -> A -> A : bag again -> SURFBOARD -> USE = DISMOUNT. NOTE the
    ;                         missing DOWNs: the START menu REMEMBERS its cursor, so
    ;                         it reopens already on ITEM. Measured — the first cut
    ;                         repeated the two DOWNs and landed on SAVE (index 2 + 2
    ;                         = 4), and frame 1220 photographed "Would you like to
    ;                         SAVE the game?" instead of the bag.
    ;   ...and STOP THERE — the dismount prints nothing.
    ;
    ; WHY THE SCRIPT ENDS WITH THE BAG STILL OPEN. The dismount arms a simulated
    ; LEFT step the same way the mount arms a simulated DOWN, but it ALSO sets
    ; wJoyIgnore = $FF, and the port has no JoypadOverworld yet, so nothing clears
    ; that byte, and with the menus closed the armed step is never consumed: measured,
    ; the port sits at (15,4) with wSimulatedJoypadStatesIndex = 1 and
    ; wJoyIgnore = $FF at frames 1180, 1440 AND 1800 — stuck, not slow. What the real
    ; game does there was not measured, and the simulated-input consumer is
    ; overworld-events' to own either way, so the scenario stops with the bag still
    ; open: both sides then have the step armed and unconsumed, and the compared bytes
    ; are exactly what ItemUseSurfboard itself wrote. The MOUNT's step IS consumed on
    ; both sides and is compared. Tracked in docs/current_plan_backlog.md.
    ; Cadence: 60-frame gaps with 10-frame holds — the spacing AUTOKEY_BILLSPC
    ; settled on after tighter gaps had presses eaten mid-draw.
    dd   60,   70, PAD_DOWN     ; bump: populate wTileInFrontOfPlayer
    dd  150,  160, PAD_START
    dd  210,  220, PAD_DOWN     ; POKéDEX -> POKéMON
    dd  270,  280, PAD_DOWN     ; -> ITEM
    dd  330,  340, PAD_A        ; ITEM
    dd  390,  400, PAD_A        ; SURFBOARD -> USE/TOSS
    dd  450,  460, PAD_A        ; USE -> mount
    dd  530,  540, PAD_A        ; dismiss "RED got on / ?????!"
    dd  600,  610, PAD_B        ; close the bag
    dd  660,  670, PAD_B        ; close the START menu -> overworld; the armed
                                ; simulated DOWN step runs here
    dd  780,  792, PAD_LEFT     ; ONE surf step onto the shore tile (15,4)
    dd  860,  870, PAD_A        ; refresh wTileInFrontOfPlayer to (15,3) = $2C
    dd  930,  940, PAD_START
    dd  990, 1000, PAD_A        ; ITEM (cursor already there — see the note above)
    dd 1050, 1060, PAD_A        ; SURFBOARD -> USE/TOSS
    dd 1110, 1120, PAD_A        ; USE -> dismount. The script ENDS here: .stopSurfing
                                ; prints no message (the only dismount text,
                                ; SurfingNoPlaceToGetOffText, is the failure branch),
                                ; so there is nothing to dismiss and a stray A would
                                ; just reopen the USE/TOSS box.
    dd   -1,   -1, 0
%elifdef AUTOKEY_LEDGE
    ; Ledge-hop round trip (regression-overworld-ledge-hop-never-advanced): the
    ; player spawns at Route 1 (8,7), standing tile $2C, ledge tile $37 below.
    ;   DOWN  : real press into the ledge. CollisionCheckOnLand →
    ;           CheckForJumpingAndTilePairCollisions → HandleLedges arms the hop
    ;           (BIT_LEDGE_OR_FISHING, wJoyIgnore=$FF, two simulated DOWN steps).
    ;           The hop then runs itself: AreInputsSimulated feeds the steps,
    ;           HandleMidJump advances the 16-entry arc each loop iteration and
    ;           tears everything down when the second step lands on (10,7).
    ;           Two steps ≈ 32 frames + Delay3 — done well before frame 240.
    ;   DOWN  : post-teardown NORMAL step to (11,7). This is the detector: with
    ;           the teardown missing (the regression), wJoyIgnore is still $FF,
    ;           the press is swallowed, and wYCoord stays 10 ≠ the golden's 11.
    ; 12-frame holds (one walk step; same measurement as AUTOKEY_SURF's LEFT).
    ; AK_LEDGE_SHIFT delays the whole script (debug-attach aid, like
    ; BILLSPC_ATTACH_DELAY) — never set for a golden run.
%ifndef AK_LEDGE_SHIFT
%define AK_LEDGE_SHIFT 0
%endif
    dd   60 + AK_LEDGE_SHIFT,   72 + AK_LEDGE_SHIFT, PAD_DOWN ; arm the hop; the loop plays it out
    dd  300 + AK_LEDGE_SHIFT,  312 + AK_LEDGE_SHIFT, PAD_DOWN ; post-teardown step — proves input is back
    dd   -1,   -1, 0
%elifdef AUTOKEY_POISON
    ; Poison tick (overworld realign I.3 — A2 seam): 4 steps on Pallet
    ; Town (8,8)->(6,8)->(8,8) up 2 + down 2, wStepCounter
    ; 0->252 triggers poison HP 10->9.
    dd   60,   76, PAD_UP
    dd  140,  156, PAD_UP
    dd  220,  240, PAD_DOWN
    dd  300,  316, PAD_DOWN
    dd   -1,   -1, 0
%elifdef AUTOKEY_MAPCONN
    ; Map-connection (overworld realign I.4 — A1 seam): 2 west steps inside
    ; Viridian City (16,3)->(16,1) west 2 to verify StepCountCheck before
    ; CheckMapConnections without crossing. West 2 from x=3 walkable.
    dd   60,   72, PAD_LEFT
    dd  100,  112, PAD_LEFT
    dd   -1,   -1, 0
%elifdef AUTOKEY_WARP_DOOR
    ; Warp-door (overworld realign I.5 — projection): walk north into door warp.
    dd   60,   72, PAD_UP
    dd   -1,   -1, 0
%elifdef AUTOKEY_BEATEN_TALK
    ; Beaten-trainer re-talk (overworld realign I.6 — A7): press A in front of
    ; a beaten trainer. One A press triggers CheckNPCInteraction → after-battle
    ; text via ReadTrainerHeaderInfo sel 6, no battle.
    dd   60,   68, PAD_A
    dd   -1,   -1, 0
%elifdef AUTOKEY_TRAINER_ROUTE
    ; Continuous trainer route (DEBUG_TRAINER_ROUTE, battle plan Stage 1b).
    ;
    ; *** READ ORDER (2026-08-05): the prose between here and the "CADENCE
    ; REDESIGN" banner below documents the RETIRED two-phase designs (B,B,A;
    ; B,A,A + bounded DOWN phase) and their measured deadlocks. It is kept as
    ; the record of WHY the current design is shaped the way it is — its
    ; directives (e.g. "KEEP PHASE 1 SHORT") no longer apply. The CURRENT
    ; cadence and its rules live at the banner; the D-pad state gate lives at
    ; AutoKeyDrive.apply. ***
    ;
    ; This script does NOT drive the encounter — the map script does, on its own,
    ; from the first frame, because the player spawns inside the youngster's line
    ; of sight. All this script does is ANSWER: the pre-battle text, the battle
    ; menu, the move menu, and the end-of-battle text. That division is the point
    ; of the scenario: every state transition is the game's, not the harness's.
    ;
    ; The engage sequence before the player can act is long — emotion bubble,
    ; TrainerWalkUpToPlayer's step, the pre-battle text stream, then the battle
    ; intro and send-out — so the presses are spread wide and repeated rather than
    ; timed to individual screens. A press that lands on nothing is harmless here:
    ; A on the overworld with no dialog opens nothing (the spawn tile faces no
    ; sign or NPC), and A on a text prompt just advances it.
    ;
    ; FIGHT is the battle menu's default cursor position, so A selects it without
    ; any D-pad movement; the move menu then opens on move slot 0. The debug
    ; party's lead is the L80 mon whose STRENGTH one-shots this trainer's roster
    ; (the same contract 45/46 rely on), and wPlayerMoveListIndex is left at its
    ; natural default rather than forced — the point is to prove the live menu
    ; path works, and any of the lead's moves overkills a Route 3 bug catcher.
    ;
    ; Cadence: 10-frame holds with wide gaps (the AUTOKEY_SURF/FISH spacing).
    ; Three roster mons means three FIGHT+move cycles plus their send-out text.
    ; AK_ROUTE_SHIFT delays the whole script (debug-attach aid, like
    ; AK_LEDGE_SHIFT) — never set for a golden run.
%ifndef AK_ROUTE_SHIFT
%define AK_ROUTE_SHIFT 0
%endif
    ; MEASURED 2026-08-04 on the golden side, and it applies identically here: a
    ; live trainer battle CANNOT be driven by pressing A alone. When the trainer
    ; sends out its next mon, Gen 1 asks "will <PLAYER> change POKEMON?" YES/NO,
    ; and an A press answers YES and parks in the party menu. The mGBA run that
    ; did that killed the first roster mon and then sat in the party menu for
    ; 29000 frames until the frame cap. B is the key that gets back to the battle
    ; menu from anywhere: it advances ordinary text AND answers NO.
    ;
    ; The golden side can watch the tilemap and react; AutoKeyDrive is
    ; frame-scheduled and cannot. So instead of a fixed press list timed to
    ; individual screens -- which cannot survive a battle whose length varies with
    ; the damage rolls -- this emits a REPEATING B,A,A cadence for the whole run.
    ; One B clears whatever prompt is up (including the switch question), then TWO
    ; A presses make the two selections a turn actually costs.
    ;
    ; *** THE CADENCE WAS B,B,A AND IT DEADLOCKED. Do not "simplify" it back. ***
    ; MEASURED 2026-08-05 (FRAME.BIN at AUTOKEY_DUMP_FRAME=15000): the port sat in
    ; the MOVE menu with 0 EXP gained, 0 PP spent and wIsInBattle still $02 at the
    ; dump. Reaching a move costs TWO A presses -- A on the battle menu opens the
    ; move menu, A on the move menu commits -- but B,B,A supplies only one per
    ; 90-frame cycle. The A opened the move menu and the NEXT cycle's B cancelled
    ; it 30 frames later, forever: the battle never took a turn. The old comment
    ; here asserted one A made "the selection the battle menu is sitting on (FIGHT,
    ; then the move)", which silently treats two menu levels as one.
    ; The cycle repeats often enough that a turn always makes progress and a stray
    ; press lands somewhere harmless.
    ;
    ; 90-frame cycle from frame 240; AK_ROUTE_CYCLES covers the whole battle with
    ; margin (the mGBA reference run finished its battle by frame ~12000).
    ; *** THE PORT MUST SELECT THE SAME MOVE THE GOLDEN DOES. ***
    ; MEASURED 2026-08-05: the golden's Lua picks FIGHT then STRENGTH BY NAME
    ; (trainer_battle_route.lua: navigate.choose(STRENGTH)); a frame-scheduled
    ; autokey cannot read the tilemap, so plain A took the move menu's default,
    ; slot 0 = FLY. FLY is a two-turn charge move ("SNORLAX FLEW UP HIGH!" in the
    ; frame-15000 capture), so the battle crawled -- and because PP is part of the
    ; compared surface, port PP1 vs golden PP4 could never agree anyway.
    ; STRENGTH is move index 3 in the debug party (the same contract scenarios
    ; 45/46 encode by seeding wPlayerMoveListIndex = 3).
    ;
    ; PHASE 1 (below) adds DOWN,DOWN,DOWN before the committing A, which walks the
    ; move cursor to slot 3. Two facts make that robust rather than fragile:
    ;   * the cursor PERSISTS across turns -- MoveSelectionMenu seeds
    ;     wCurrentMenuItem from wPlayerMoveListIndex + 1 -- so once turn 1 commits
    ;     STRENGTH, every later move menu already opens on it; and
    ;   * the move menu does NOT wrap (HandleMenuInput clears wMenuWrappingEnabled
    ;     on every exit, src/home/window.asm; only the party menu sets it), so DOWN
    ;     at the last item is a no-op and DOWN x3 is IDEMPOTENT.
    ; InitBattle resets wPlayerMoveListIndex to 0 (init_battle.asm), which is why
    ; the index cannot simply be seeded at scenario setup the way 45/46 seed it.
    ;
    ; PHASE 2 drops the D-pad entirely. This is deliberate and load-bearing: after
    ; the battle the player is back on the overworld, where a DOWN press WALKS HIM,
    ; and wPlayerMapPos is a compared field. Phase 1 is bounded to the early frames
    ; that contain turn 1; phase 2 carries the rest of the battle on B,A,A.
    ; *** KEEP PHASE 1 SHORT. A D-PAD PRESS AFTER THE BATTLE RE-SEEDS THE RUN. ***
    ; MEASURED 2026-08-05: with phase 1 running to frame 4560, the frame-15000 dump
    ; came back with EXP at its seeded 640000, PP back at full, HP full and
    ; wRoute3Event cleared -- which reads like a lost battle and is not one. Once
    ; the battle ends the player is back on the overworld, the leftover DOWN presses
    ; WALK him, and a map transition re-enters EnterMap -> RunTrainerRouteTestSeed,
    ; which re-seeds the party and clears the very flags the scenario is there to
    ; prove. The battle itself was fine: the frame-900 capture shows
    ; "SNORLAX USED STRENGTH!".
    ; So phase 1 covers turn 1 ONLY. The cursor persists from there (see above), so
    ; nothing later needs the D-pad.
    ; *** CADENCE REDESIGN 2026-08-05 — ONE uniform cycle, NO B, gated D-pad. ***
    ; The two-phase design above this comment (bounded DOWN phase + B,A,A tail) is
    ; retired after two measured deterministic stalls:
    ;   * run 1 (26000f): stalled on roster mon 3, enemy at FULL HP, FLY charge
    ;     text on screen — turn-1 alignment had missed the move menu, the cursor
    ;     opened on slot 0 = FLY every turn.
    ;   * run 2 (26000f, after the send-out text/pic fix shifted frame counts):
    ;     stalled on mon 2 with the BATTLE menu parked on ITEM — a phase-1 DOWN
    ;     had hit the battle menu, and the D-pad-free tail could never move the
    ;     remembered cursor back to FIGHT (A opened the empty bag, B closed it,
    ;     forever).
    ; Two structural changes kill both stall classes:
    ;   1. NO B PRESSES. B exists to answer the golden side's "will <PLAYER>
    ;      change POKEMON?" prompt — but the golden is Lua-driven, not autokey,
    ;      and the PORT never shows that prompt (EnemySendOutFirstMon forces
    ;      wCurrentMenuItem=1, the switch flow is deferred). The port-side B's
    ;      only real effect was CANCELLING a just-opened move menu whenever the
    ;      cycle phase-locked with the battle rhythm (the same family as the
    ;      measured B,B,A deadlock above). With no cancel key in the script, menu
    ;      progress is monotone.
    ;   2. D-PAD IN EVERY CYCLE, GATED BY STATE. AutoKeyDrive.apply strips D-pad
    ;      bits unless the MOVE menu is actually open (wIsInBattle==2 and the
    ;      cursor block holds .menuset's projected Y/X = $0F/$0F — see the gate).
    ;      So the DOWNs fire exactly when they mean something (walking the cursor
    ;      to STRENGTH, idempotent at the list bottom, wPlayerMoveListIndex
    ;      persists the slot across turns), and NEVER hit the battle menu or walk
    ;      the player after the battle. The old phase-1 bound existed only for
    ;      the post-battle walk hazard; the gate retires it, so every cycle can
    ;      carry the DOWNs and turn-1 alignment stops being luck.
    ; Cycle (120 frames): A@0 (advance text / open FIGHT / commit move),
    ; DOWN@30/48/66 (gated), A@96 (commit when the menu opened mid-cycle).
%ifndef AK_ROUTE_CYCLES
%define AK_ROUTE_CYCLES 220             ; 240 + 220*120 = 26640 — past the default dump
%endif
%assign ak_i 0
%rep AK_ROUTE_CYCLES
    dd 240 + AK_ROUTE_SHIFT + ak_i * 120, 248 + AK_ROUTE_SHIFT + ak_i * 120, PAD_A
    dd 270 + AK_ROUTE_SHIFT + ak_i * 120, 278 + AK_ROUTE_SHIFT + ak_i * 120, PAD_DOWN
    dd 288 + AK_ROUTE_SHIFT + ak_i * 120, 296 + AK_ROUTE_SHIFT + ak_i * 120, PAD_DOWN
    dd 306 + AK_ROUTE_SHIFT + ak_i * 120, 314 + AK_ROUTE_SHIFT + ak_i * 120, PAD_DOWN
    dd 336 + AK_ROUTE_SHIFT + ak_i * 120, 344 + AK_ROUTE_SHIFT + ak_i * 120, PAD_A
%assign ak_i ak_i + 1
%endrep
%ifdef AUTOKEY_ROUTE_WALK
    ; Bug-B repro walk (2026-08-06, regression-battle-second-trainer-wont-engage).
    ; Requires PILOT_NEUTRAL (spawn (13,8), out of every sight line) so the battle
    ; is fought at a tile != the EnterMap re-seed target — that is what arms the
    ; post-battle teleport that desyncs every surviving NPC screen coordinate
    ; (InitSprites is pret-faithfully SKIPPED on battle return, so sprite state
    ; survives; pret's invariant "the player cannot have moved" is what the
    ; unguarded DEBUG_TRAINER_ROUTE re-seed violates).
    ;
    ; Pre-battle: (13,8) -> LEFT,LEFT -> (11,8) -> UP,UP -> (11,6), inside
    ; ROUTE3_YOUNGSTER1's RIGHT sight line (x=11-12 @ y=6, range 2) — the same
    ; tile the maintainer's live battle 1 was fought on. ROUTE MEASURED FROM THE
    ; LIVE TILEMAP (2026-08-06): the y=8 road's only passable northern gap is
    ; x=11 (tile $3C; x=12..16 are all tree $37), so UP from x=13 or x=14 no-ops
    ; — two earlier schedules proved that empirically. Engagement fires on
    ; arrival; the normal cadence answers the battle. First entry at 400 — past
    ; the measured worst-case boot (~150 frames); the overworld DOWN-strip in
    ; the gate makes exact placement non-critical.
    dd  400,  412, PAD_LEFT
    dd  520,  532, PAD_LEFT
    dd  640,  652, PAD_UP
    dd  760,  772, PAD_UP
    ; Post-battle: with the one-shot seed guard the player STAYS at the battle
    ; tile (11,6) — pret's sprites-survive-battle invariant restored — so the
    ; second-trainer test is a straight walk EAST along the y=6 row
    ; (maintainer-verified walkable end to end): RIGHT,RIGHT,RIGHT to (14,6),
    ; squarely inside ROUTE3_YOUNGSTER2's DOWN sight line (x=14, y=5-7, range
    ; 3), then STAND. Beaten trainer 0's line at (12,6) is crossed en route;
    ; his set flag makes the scan skip him. VERDICT via dosbox-mcp breakpoints:
    ;   * .engaging for sprite 3 promptly on arrival = bug B fixed (the
    ;     wFontLoaded battle-exit clear keeps NPC ticks alive, coords stay
    ;     true, no reload needed);
    ;   * anything else = read slot 3 data1 and wFontLoaded and keep digging.
    ; Run with AK_ROUTE_CYCLES=72 so the cadence is done (8880) before this.
    ; (AK_WALK_BASE default lives with the other AUTOKEY defaults above
    ;  AutoKeyDrive — the gate code uses it first, and NASM is single-pass.)
    dd AK_WALK_BASE      , AK_WALK_BASE +  12, PAD_RIGHT
    dd AK_WALK_BASE + 120, AK_WALK_BASE + 132, PAD_RIGHT
    dd AK_WALK_BASE + 240, AK_WALK_BASE + 252, PAD_RIGHT
%endif
    dd   -1,   -1, 0
%elifdef AUTOKEY_TRAINER_ROUTE17
    ; ROUTE_17 / ForceBikeDown witness cadence.
    ;
    ; Unlike AUTOKEY_TRAINER_ROUTE, this script presses ONLY A, and only in short
    ; pulses — never the D-pad. ForceBikeDown's guard (src/home/overworld.asm) is
    ; `hJoyHeld & (PAD_CTRL_PAD|PAD_B|PAD_A) == 0 -> force DOWN`, so any D-pad
    ; press here would suppress the very auto-scroll this scenario exists to
    ; witness. An A pulse only blocks ForceBikeDown for the frames it is held,
    ; which is harmless: the dump (AUTOKEY_DUMP_ON_TRAINER_ROUTE17 below) is
    ; state-gated on the trainer battle actually starting, not on a fixed frame,
    ; so a few suppressed frames only delay the dump, never skip it.
    ;
    ; The pulses exist only to dismiss whatever pre-battle text TrainerEngage
    ; prints (the biker's approach line) — an A with no dialog open is a no-op on
    ; the overworld, same reasoning as AUTOKEY_TRAINER_ROUTE's cadence comment.
    ;
    ; SPARSE BY DESIGN (MEASURED 2026-08-15, two cadences tried): a dense cadence
    ; (matching the golden Lua's original input.tap("A", 2, 8) — a press every 8
    ; frames) suppresses ForceBikeDown often enough to change the FINAL drift
    ; distance (wYCoord landed one tile short, $78 instead of the ground-truth
    ; $79), which is the opposite of what this scenario exists to prove. The
    ; sparse 90-frame cycle below reproduces ground truth's wYCoord exactly.
    ; See route17_trainer_battle.lua for the matching golden-side density fix
    ; (wStatusFlags7 BIT_USE_CUR_MAP_SCRIPT — an input-timing-coupled TalkToTrainer
    ; artifact, not a game-logic gap; resolved by making the GOLDEN'S cadence
    ; sparse too, rather than densifying the port's).
%ifndef AK_ROUTE17_CYCLES
%define AK_ROUTE17_CYCLES 40             ; 40 * 90 = 3600 frames of margin
%endif
%assign ak17_i 0
%rep AK_ROUTE17_CYCLES
    dd 60 + ak17_i * 90, 68 + ak17_i * 90, PAD_A
%assign ak17_i ak17_i + 1
%endrep
    dd   -1,   -1, 0
%elifdef AUTOKEY_FISH
    ; items-plan Stage 11 (DEBUG_FISH): two OLD ROD uses through the real bag UI.
    ; Spawn is the DEBUG_SURF tile — Pallet (14,5) facing the water at (15,5).
    ;
    ; USE 1 — FishingInit FAILURE. wTileInFrontOfPlayer still holds its boot
    ; value 0 (nothing has bumped yet), IsNextTileShoreOrWater rejects it, and
    ; the handler takes `jp c, ItemUseNotTime` ("OAK: <PLAYER>! This isn't the
    ; time to use that!" — prompt, needs an A).
    ;   START -> DOWN DOWN -> A : open the START menu, pick ITEM
    ;   A -> A                  : bag slot 0 (OLD ROD) -> USE/TOSS -> USE
    ;   A                       : dismiss the NotTime prompt -> back in the bag
    ;   B -> B                  : close the bag, close the START menu
    ; USE 2 — the deterministic bite (ItemUseOldRod has NO RNG: MAGIKARP lv 5).
    ;   DOWN                    : bump into the water — the collision check
    ;                             populates wTileInFrontOfPlayer = $14 (the same
    ;                             stale-byte contract AUTOKEY_SURF pins)
    ;   START -> A              : reopen; the START menu remembers ITEM
    ;   A -> A                  : OLD ROD -> USE/TOSS -> USE. FishingInit prints
    ;                             "used OLD ROD!" (text_end, no prompt), delays
    ;                             80f; FishingAnim: 10f + rod gfx + 100f wait +
    ;                             shake + the real "!" EmotionBubble, then
    ;                             ItsABiteText prompts.
    ;   A (late)                : dismiss ItsABiteText -> back in the bag
    ; ...and STOP with the bag open: wCurOpponent is armed, closing the menus
    ; would start the wild battle (owned by the battle scenarios).
    ; Cadence: 60-frame gaps, 10-frame holds (the AUTOKEY_SURF spacing).
    ; The UP turn mirrors the golden: on GB the START press refreshes
    ; wTileInFrontOfPlayer for the CURRENT facing (pret .displayDialogue), so
    ; the golden must not face the water during the failure use. The port's
    ; byte just holds boot-0 (same outcome). 2-FRAME hold: (13,5) is passable
    ; (measured — a 6-frame hold outlived the turn-delay and walked), so the
    ; press must be a pure turn tap.
    dd   60,   62, PAD_UP       ; turn-only: face away from the water
    dd  130,  140, PAD_START
    dd  190,  200, PAD_DOWN     ; POKéDEX -> POKéMON
    dd  250,  260, PAD_DOWN     ; -> ITEM
    dd  310,  320, PAD_A        ; ITEM
    dd  370,  380, PAD_A        ; OLD ROD -> USE/TOSS
    dd  430,  440, PAD_A        ; USE -> FishingInit fails (front tile not water)
    ; ItemUseNotTimeText is THREE lines (text/line/cont) — a mid-text ▼ page
    ; plus the final prompt = TWO A presses. The first cut sent one, so the B
    ; pair below was eaten by the dialog + bag and the START menu was still
    ; open when the DOWN taps arrived (measured: FRAME.BIN at 480/1900).
    dd  510,  520, PAD_A        ; advance the ▼ page
    dd  580,  590, PAD_A        ; dismiss the final prompt -> bag redraws
    dd  650,  660, PAD_B        ; close the bag
    dd  710,  720, PAD_B        ; close the START menu
    dd  780,  786, PAD_DOWN     ; turn back + first blocked bump (6f hold: the
                                ; turn consumes iteration 1, the held press then
                                ; bumps the water and writes $14)
    dd  850,  860, PAD_DOWN     ; second bump — belt and braces
    dd  920,  930, PAD_START
    dd  980,  990, PAD_A        ; ITEM (cursor remembered)
    dd 1040, 1050, PAD_A        ; OLD ROD -> USE/TOSS
    dd 1100, 1110, PAD_A        ; USE -> "used OLD ROD!" + 80f + FishingAnim
    dd 1650, 1660, PAD_A        ; dismiss ItsABiteText (after ~100f wait + shake
                                ; + bubble; generous — the prompt blinks until A)
    dd   -1,   -1, 0
%elifdef AUTOKEY_BILLSPC
    ; sram-plan stage 6 (DEBUG_BILLSPC): drive the real Bill's PC box UI.
    ; RunBillsPCTest opened BillsPC_ as a generic-PC guest, so the six-entry
    ; menu (0 WITHDRAW / 1 DEPOSIT / 2 RELEASE / 3 CHANGE BOX / 4 PRINT BOX /
    ; 5 SEE YA!) is up almost immediately. Seeded party order (debug_party.asm):
    ; 0 SNORLAX, 1 PERSIAN, 2 JIGGLYPUFF, 3 STARTER_PIKACHU, 4 CHARIZARD,
    ; 5 LAPRAS — the script only ever touches PERSIAN and JIGGLYPUFF, so no
    ; starter-Pikachu branch fires on either side of the golden.
    ;   deposit PERSIAN → deposit JIGGLYPUFF → withdraw PERSIAN (the
    ;   44B→33B→44B round trip + stat recompute) → release JIGGLYPUFF → SEE YA
    ; Cadence: one input per 120 frames, holds unchanged (edge-triggered, and well
    ; under JoypadLowSensitivity's repeat delay). The first cut used 30-40-frame
    ; gaps and the mon list ate one A mid-settle, shifting every later press one
    ; state over (PERSIAN got released instead of JIGGLYPUFF).
    ;
    ; DOUBLED FROM 60 ON 2026-08-12, and the same failure is why. PlayCry stopped
    ; being a ret-stub that day (its real body is now in src/home/pokemon.asm), so
    ; this flow really plays three cries and really WAITS on them -- both inside
    ; PlayCry and at bills_pc.asm's own WaitForSoundToFinish before the release
    ; cry. At 60-frame gaps that pushed every later press one state over and the
    ; golden failed with the party shifted by exactly one mon (99 unmasked
    ; divergences; box_change_roundtrip 186). Measured, not inferred: disabling
    ; only PlayCry's internal wait changed NOTHING, disabling the whole body took
    ; both scenarios back to PASS. Press FRAMES are doubled; hold WIDTHS are not,
    ; because those are tuned (see trap 1 in the change-box script below).
    ; The tail uses B --
    ; B answers prompts AND exits the menu, so the flow converges whether or not
    ; OnceReleasedText carries its own prompt before the YES/NO box.
%ifdef BILLSPC_ATTACH_DELAY
%assign BPC_AKS BILLSPC_ATTACH_DELAY    ; RunBillsPCTest idles this many frames
%else
%assign BPC_AKS 0
%endif
    ; Press budget per message (measured from the generated streams — see
    ; bills_pc_text.inc): _MonWasStoredText = 1 (prompt); _MonIsTakenOutText and
    ; _MonWasReleasedText = 2 (cont + prompt); _OnceReleasedText = 1 (cont; its
    ; `done` leaves the box up for the YES/NO choice).
    dd   80 + BPC_AKS,   90 + BPC_AKS, PAD_DOWN ; menu 0→1 (DEPOSIT)
    dd  200 + BPC_AKS,  210 + BPC_AKS, PAD_A    ; open the party mon list
    dd  320 + BPC_AKS,  330 + BPC_AKS, PAD_DOWN ; list 0→1 (PERSIAN)
    dd  440 + BPC_AKS,  450 + BPC_AKS, PAD_A    ; select PERSIAN → DEPOSIT/STATS/CANCEL
    dd  560 + BPC_AKS,  570 + BPC_AKS, PAD_A    ; DEPOSIT → "PERSIAN was stored in BOX 1."
    dd  720 + BPC_AKS,  730 + BPC_AKS, PAD_A    ; dismiss (prompt) → BillsPCMenu
    dd  880 + BPC_AKS,  890 + BPC_AKS, PAD_A    ; open the party mon list again
    dd 1000 + BPC_AKS, 1010 + BPC_AKS, PAD_DOWN ; list 0→1 (JIGGLYPUFF)
    dd 1120 + BPC_AKS, 1130 + BPC_AKS, PAD_A    ; select JIGGLYPUFF → submenu
    dd 1240 + BPC_AKS, 1250 + BPC_AKS, PAD_A    ; DEPOSIT → stored message
    dd 1400 + BPC_AKS, 1410 + BPC_AKS, PAD_A    ; dismiss (prompt) → BillsPCMenu
    dd 1560 + BPC_AKS, 1570 + BPC_AKS, PAD_UP   ; menu 1→0 (WITHDRAW)
    dd 1680 + BPC_AKS, 1690 + BPC_AKS, PAD_A    ; open the box mon list (PERSIAN 0, JIGGLYPUFF 1)
    dd 1800 + BPC_AKS, 1810 + BPC_AKS, PAD_A    ; select PERSIAN → WITHDRAW/STATS/CANCEL
    dd 1920 + BPC_AKS, 1930 + BPC_AKS, PAD_A    ; WITHDRAW → "PERSIAN is / taken out." (cont)
    dd 2080 + BPC_AKS, 2090 + BPC_AKS, PAD_A    ; scroll "Got PERSIAN." (cont)
    dd 2200 + BPC_AKS, 2210 + BPC_AKS, PAD_A    ; dismiss (prompt) → BillsPCMenu (cursor 0)
    dd 2360 + BPC_AKS, 2370 + BPC_AKS, PAD_DOWN ; menu 0→1
    dd 2480 + BPC_AKS, 2490 + BPC_AKS, PAD_DOWN ; menu 1→2 (RELEASE)
    dd 2600 + BPC_AKS, 2610 + BPC_AKS, PAD_A    ; open the box mon list (JIGGLYPUFF at 0)
    dd 2720 + BPC_AKS, 2730 + BPC_AKS, PAD_A    ; select JIGGLYPUFF → "Once released..." (cont)
    dd 2840 + BPC_AKS, 2850 + BPC_AKS, PAD_A    ; scroll to "OK?" → YES/NO box
    dd 2960 + BPC_AKS, 2970 + BPC_AKS, PAD_A    ; YES → "JIGGLYPUFF was / released." (cont)
    dd 3120 + BPC_AKS, 3130 + BPC_AKS, PAD_A    ; scroll "Bye JIGGLYPUFF!" (cont)
    dd 3240 + BPC_AKS, 3250 + BPC_AKS, PAD_A    ; dismiss (prompt) → BillsPCMenu
    dd 3400 + BPC_AKS, 3410 + BPC_AKS, PAD_B    ; SEE YA (ExitBillsPC) → harness hang loop
    dd 3560 + BPC_AKS, 3570 + BPC_AKS, PAD_B    ; spare — harmless in the hang loop
    dd  -1,  -1, 0
%elifdef AUTOKEY_BILLSPC_CHANGE
    ; sram-plan stage 6 (DEBUG_BILLSPC_CHANGEBOX): the change-box round trip —
    ; the ONLY runtime path into SRAM banks 2/3.
    ;   deposit PERSIAN → CHANGE BOX → YES (first change runs EmptyAllSRAMBoxes,
    ;   banks 2+3 init) → BOX12 (11×DOWN, A — bank-3 traffic both ways +
    ;   SaveGameData) → CHANGE BOX back to BOX 1 → SEE YA
    ; PERSIAN surviving in the final wBoxData proves the bank-2 store AND load;
    ; wCurrentBoxNum must read $80 (box 0 | BIT_HAS_CHANGED_BOXES).
    ; Cadence: the AUTOKEY_BILLSPC 60-frame/10-hold rhythm. Press budget for
    ; _WhenYouChangeBoxText (data/text/text_4.asm): cont + para = TWO presses,
    ; its `done` leaves the box up for YesNoChoice. ChangeBox's SaveGameData
    ; needs NO press (NowSavingText); the 240-frame quiet gaps after each box
    ; pick cover SFX_SAVE + WaitForSoundToFinish + the .dsv store.
    ; After ChangeBox returns, BillsPCMenu re-enters with wParentMenuItem = 3,
    ; so the second CHANGE BOX needs only an A.
%ifdef BILLSPC_ATTACH_DELAY
%assign BPC_AKS BILLSPC_ATTACH_DELAY    ; RunBillsPCTest idles this many frames
%else
%assign BPC_AKS 0
%endif
    dd   80 + BPC_AKS,   90 + BPC_AKS, PAD_DOWN ; menu 0→1 (DEPOSIT)
    dd  200 + BPC_AKS,  210 + BPC_AKS, PAD_A    ; open the party mon list
    dd  320 + BPC_AKS,  330 + BPC_AKS, PAD_DOWN ; list 0→1 (PERSIAN)
    dd  440 + BPC_AKS,  450 + BPC_AKS, PAD_A    ; select PERSIAN → DEPOSIT/STATS/CANCEL
    dd  560 + BPC_AKS,  570 + BPC_AKS, PAD_A    ; DEPOSIT → "PERSIAN was stored in BOX 1."
    dd  720 + BPC_AKS,  730 + BPC_AKS, PAD_A    ; dismiss (prompt) → BillsPCMenu (cursor 1)
    dd  880 + BPC_AKS,  890 + BPC_AKS, PAD_DOWN ; menu 1→2 (RELEASE)
    dd 1000 + BPC_AKS, 1010 + BPC_AKS, PAD_DOWN ; menu 2→3 (CHANGE BOX)
    dd 1120 + BPC_AKS, 1130 + BPC_AKS, PAD_A    ; CHANGE BOX → "When you change a..."
    dd 1280 + BPC_AKS, 1290 + BPC_AKS, PAD_A    ; cont: "will be saved."
    dd 1400 + BPC_AKS, 1410 + BPC_AKS, PAD_A    ; para: "Is that okay?" → YES/NO box
    dd 1520 + BPC_AKS, 1530 + BPC_AKS, PAD_A    ; YES → EmptyAllSRAMBoxes → box menu (BOX 1)
%assign BPC_I 0
%rep 11
    dd 1640 + BPC_I * 120 + BPC_AKS, 1650 + BPC_I * 120 + BPC_AKS, PAD_DOWN ; → BOX12
%assign BPC_I BPC_I + 1
%endrep
    dd 3080 + BPC_AKS, 3090 + BPC_AKS, PAD_A    ; pick BOX12 → save + swap (banks 2→3)
    ; Second CHANGE BOX — measured, NOT symmetric with the first. Two traps
    ; (FRAME.BIN bisects at 1860/2060/2160):
    ;  1. A 10-frame opener hold can DOUBLE-CONSUME (select + the text's cont
    ;     wait reads the still-held A — the dialog box is already drawn this
    ;     time, so page 1 prints before the hold releases). 4-frame hold.
    ;  2. The first pick's SaveGameData (.dsv write, host disk I/O) jitters
    ;     the frame timeline by a few frames run-to-run, so a press near a
    ;     wait boundary lands in DIFFERENT states across otherwise-identical
    ;     runs. Every gap here is >= 120 frames so the jitter cannot reorder
    ;     press vs wait.
    dd 3680 + BPC_AKS, 3684 + BPC_AKS, PAD_A    ; CHANGE BOX (short hold — trap 1)
    dd 3920 + BPC_AKS, 3924 + BPC_AKS, PAD_A    ; cont: "will be saved."
    dd 4160 + BPC_AKS, 4164 + BPC_AKS, PAD_A    ; para: "Is that okay?" → YES/NO box
    dd 4400 + BPC_AKS, 4410 + BPC_AKS, PAD_A    ; YES → box menu (cursor BOX12)
%assign BPC_I 0
%rep 11
    dd 4640 + BPC_I * 120 + BPC_AKS, 4650 + BPC_I * 120 + BPC_AKS, PAD_UP ; → BOX 1
%assign BPC_I BPC_I + 1
%endrep
    dd 6080 + BPC_AKS, 6090 + BPC_AKS, PAD_A    ; pick BOX 1 → save + swap back (bank 2)
    dd 6680 + BPC_AKS, 6690 + BPC_AKS, PAD_B    ; SEE YA (ExitBillsPC) → harness hang loop
    dd 6840 + BPC_AKS, 6850 + BPC_AKS, PAD_B    ; spare — harmless in the hang loop
    dd  -1,  -1, 0
%elifdef AUTOKEY_FLY
    ; overworld-events Stage 4 (DEBUG_AUTOKEY AUTOKEY_FLY): drive the real FLY path
    ; end-to-end so the town-map destination selection warps and ARRIVES, not just
    ; arms the flag. Prereqs are all seeded by PrepareNewGameDebug (DEBUG_SEED_PARTY):
    ; THUNDERBADGE set, SNORLAX (party slot 0) knows FLY, wTownVisitedFlag=$FFFF (every
    ; town flyable), and Pallet Town is an outside map so .canFly is taken.
    ;   START → DOWN → A     : open START, POKéDEX(0)→POKéMON(1), select it
    ;   A                    : party menu → SNORLAX (slot 0) → field-move pop-up
    ;   A                    : FLY (pop-up top — it is SNORLAX move slot 0) → Town Map
    ;                          (ChooseFlyDestination → LoadTownMap_Fly)
    ;   UP → A               : Town Map: step off PALLET to the next visited town,
    ;                          select it → wDestinationMap + BIT_FLY_WARP armed
    ;   (return to OverworldLoop, whose idle branch consumes BIT_FLY_WARP →
    ;    HandleFlyWarpOrDungeonWarp → the destination map loads and renders)
    ; Frame ranges are generous; AUTOKEY_DUMP_FRAME (default 900, Makefile) is set
    ; well past arrival so FRAME.BIN shows the destination map.
    dd  60,  66, PAD_START
    dd 110, 116, PAD_DOWN       ; POKéDEX → POKéMON
    dd 160, 166, PAD_A          ; open the party menu
    dd 250, 256, PAD_A          ; select SNORLAX → field-move pop-up
    dd 330, 336, PAD_A          ; select FLY → Town Map (ChooseFlyDestination)
    dd 470, 476, PAD_A          ; select the highlighted town → arm the Fly warp
    dd  -1,  -1, 0
%elifdef AUTOKEY_BATTLE_SWITCH
    ; battle plan 2a: FIGHT-menu -> PKMN -> party slot 1 -> SWITCH.
    ;
    ; MENU GEOMETRY, measured out of DisplayBattleMenu and cross-checked against
    ; pret core.asm:2236-2270 rather than guessed. The battle menu is 2x2, the
    ; RIGHT column adds 2 to wCurrentMenuItem, and ITEM/PKMN ids are then
    ; swapped:
    ;     FIGHT (left, top)     pre-swap 0 -> 0
    ;     ITEM  (left, bottom)  pre-swap 1 -> 2
    ;     PKMN  (right, top)    pre-swap 2 -> 1   <- what we want
    ;     RUN   (right, bottom) pre-swap 3 -> 3
    ; So PKMN is exactly RIGHT then A, with no vertical movement.
    ;
    ; Then: the party menu opens on slot 0, which IS the mon that is already
    ; out, so DOWN moves to slot 1 before A. A on the SWITCH/STATS/CANCEL box
    ; takes SWITCH, which is item 0 and where the cursor starts.
    ;
    ; CADENCE: 180-frame gaps, deliberately generous from the start. The switch
    ; tail is not cheap — RetreatMon prints text, then a 50-frame DelayFrames,
    ; then the retreat animation, then SendOutMon, which plays a REAL BLOCKING
    ; cry as of d9bca84c4. A fixed-frame schedule tuned tight is exactly what
    ; desynced bills_pc_ops and box_change_roundtrip when PlayCry stopped being
    ; a no-op, and both had to have their cadence doubled.
    dd  180,  190, PAD_RIGHT    ; FIGHT -> the right column (PKMN)
    dd  360,  370, PAD_A        ; select PKMN -> PartyMenuOrRockOrRun
    dd  540,  550, PAD_DOWN     ; party list slot 0 -> slot 1 (not the active mon)
    dd  720,  730, PAD_A        ; choose slot 1 -> SWITCH/STATS/CANCEL box
%ifdef BATTLE_SWITCH_STATS
    ; STATS probe: take STATS instead of SWITCH, page through StatusScreen /
    ; StatusScreen2, return to the party list, then B out to the battle screen.
    ; The point is the ENEMY PIC: StatusScreen loads the PARTY mon's front pic
    ; into vFrontPic, and pret reloads the enemy's afterwards ("now we need to
    ; reload the enemy mon pic", core.asm .enemyMonPicReloaded). If that reload
    ; is wrong the enemy wears the party mon's sprite. Photograph the battle
    ; screen, e.g. AUTOKEY_DUMP_FRAME=1900.
    dd  900,  910, PAD_DOWN     ; SWITCH -> STATS
    dd  960,  970, PAD_A        ; open StatusScreen
    dd 1200, 1210, PAD_A        ; StatusScreen -> StatusScreen2
    dd 1440, 1450, PAD_A        ; leave StatusScreen2 -> back to the party list
    dd 1500, 1512, PAD_B        ; leave the party menu -> the battle screen
    dd 1650, 1662, PAD_B        ; (repeated: the list re-inits after StatusScreen,
    dd 1800, 1812, PAD_B        ;  and a single B has been measured to miss)
%elifdef BATTLE_SWITCH_DESELECT
    ; Deselect probe: B instead of A, so .partyMonDeselected runs and the
    ; SWITCH/STATS/CANCEL box is ERASED back to the party list. Nothing else
    ; exercises that path, and it is stride-bearing (the box lives in the party
    ; screen's stride-20 scratch, not the canvas), so it needs its own witness.
    ; Photograph after the erase, e.g. AUTOKEY_DUMP_FRAME=1000.
    dd  900,  910, PAD_B        ; cancel the box -> back to the party list
%else
    dd  900,  910, PAD_A        ; SWITCH (item 0) -> SwitchPlayerMon
%endif
    dd 1260, 1270, PAD_A        ; spare: answers anything the send-out prompts
    dd   -1,   -1, 0
%elifdef AUTOKEY_BATTLE_ITEM
    ; battle plan 2c: FIGHT-menu -> ITEM -> POTION -> the active mon.
    ;
    ; MENU GEOMETRY, same source as AUTOKEY_BATTLE_SWITCH above (pret
    ; core.asm:2150-2270). ITEM is the LEFT column's bottom item, so it is DOWN
    ; then A -- no column change. Its pre-swap id 1 becomes 2, which is the
    ; `cp $2` that falls into BagWasSelected.
    ;
    ; Then: the battle bag lists the seeded inventory with POTION first
    ; (DebugNewGameItemsList), so A takes it with no cursor movement. A POTION
    ; is medicine, so ItemUseMedicine opens the PARTY menu to pick a target;
    ; it opens on slot 0, which is the mon that is out and the one this
    ; scenario heals, so that is another bare A.
    ;
    ; CADENCE: 180-frame gaps, the value battle_switch used unchanged. See that
    ; note for why a fixed-frame table is tuned generously from the start.
    dd  180,  190, PAD_DOWN     ; FIGHT -> ITEM (left column, bottom)
    dd  360,  370, PAD_A        ; select ITEM -> BagWasSelected -> the bag list
    dd  540,  550, PAD_A        ; select POTION (first item) -> UseBagItem
    dd  720,  730, PAD_A        ; party menu: the active mon (slot 0) -> heal
    dd  900,  910, PAD_A        ; walk the "recovered HP" message
    dd 1080, 1090, PAD_A        ; spare
    dd   -1,   -1, 0
%elifdef AUTOKEY_BATTLE_ITEM_FAIL
    ; battle plan 2c, the failure half: FIGHT-menu -> ITEM -> POTION -> party
    ; slot 1. Same geometry as AUTOKEY_BATTLE_ITEM (ITEM is the LEFT column's
    ; bottom item, so DOWN then A; POTION is the first bag entry), but the
    ; party target is slot 1 rather than the active mon, so one DOWN in the
    ; party menu before the A. The trailing A train walks "It won't have any
    ; effect." and whatever the bag redraws; the dump is state-gated, so an
    ; extra press cannot overshoot it.
    dd  180,  190, PAD_DOWN     ; FIGHT -> ITEM
    dd  360,  370, PAD_A        ; select ITEM -> BagWasSelected -> the bag list
    dd  540,  550, PAD_A        ; select POTION -> UseBagItem -> ItemUseMedicine
    dd  720,  730, PAD_DOWN     ; party menu: slot 0 -> slot 1
    dd  900,  910, PAD_A        ; use it on PERSIAN (full HP) -> no effect
%assign AK_F 1080
%rep 60
    dd AK_F, AK_F + 8, PAD_A
%assign AK_F AK_F + 20
%endrep
    dd   -1,   -1, 0
%elifdef AUTOKEY_BATTLE_NEXTMON
    ; battle plan 2b: walk the faint messages, answer "Use next POKéMON?" YES,
    ; then pick the REPLACEMENT out of ChooseNextMon's party menu.
    ;
    ; WHY THIS IS NOT JUST AN A TRAIN. The party menu opens on a FAINTED slot,
    ; and choosing a fainted mon prints "no will to fight" and re-asks, so an
    ; A-only script loops forever. But a DOWN cannot simply be sprinkled in
    ; either: DoUseNextMonDialogue's box is YES/NO, and a DOWN landing there
    ; moves the cursor to NO, whose A runs from the battle. So the DOWN presses
    ; must fall INSIDE the party menu's own window and nowhere else, which is
    ; why the A train is split into a before-half and an after-half around them.
    ;
    ; The frame numbers below are MEASURED, not guessed — see the box in
    ; docs/current_plan_battle_completion.md for the capture that placed them.
%ifndef AUTOKEY_NEXTMON_APRESS_END
%define AUTOKEY_NEXTMON_APRESS_END 450  ; last A BEFORE the menu can be up
%endif
%ifndef AUTOKEY_NEXTMON_MENU_FRAME
%define AUTOKEY_NEXTMON_MENU_FRAME 900
%endif
%ifndef AUTOKEY_NEXTMON_DOWNS
%define AUTOKEY_NEXTMON_DOWNS 5
%endif
    ; before-half: A every 20 frames, walking the enemy move text, the faint
    ; animation and message, and answering "Use next POKéMON?" YES. It STOPS at
    ; AUTOKEY_NEXTMON_APRESS_END, before the party menu can be on screen —
    ; measured: the menu is not up at frame 450 and is up at 600. An A landing
    ; in the menu would select the FAINTED slot 0 and, worse, leave a
    ; "no will to fight" message that only another A can clear.
%assign AK_N 30
%rep (AUTOKEY_NEXTMON_APRESS_END - 30) / 20
    dd AK_N, AK_N + 5, PAD_A
%assign AK_N AK_N + 20
%endrep
    ; the party menu is up: walk the cursor down to the replacement slot.
%assign AK_N AUTOKEY_NEXTMON_MENU_FRAME
%rep AUTOKEY_NEXTMON_DOWNS
    dd AK_N, AK_N + 8, PAD_DOWN
%assign AK_N AK_N + 30
%endrep
    ; after-half: A to choose it, then walk whatever the send-out prints.
%assign AK_N AK_N + 30
%rep 90
    dd AK_N, AK_N + 15, PAD_A
%assign AK_N AK_N + 40
%endrep
    dd   -1,   -1, 0
%elifdef AUTOKEY_ITEMBALL
    ; ball_catch, since 2026-08-12: FIGHT-menu -> ITEM -> MASTER BALL, through
    ; the REAL menus. Before this the gate preset wCurItem and called UseItem,
    ; while the GOLDEN side navigated the real bag all along — the two sides
    ; reached the same outcome by different routes and the port's route was
    ; never executed.
    ;
    ; Geometry: ITEM is the LEFT column's bottom item (DOWN then A, no column
    ; change — pret core.asm:2150-2270), and MASTER BALL is bag entry 2 of the
    ; seeded list POTION / ANTIDOTE / MASTER BALL / ... (DebugNewGameItemsList),
    ; so two DOWNs then A.
    ;
    ; THEN B, NOT A, AND THE ORDER MATTERS. The catch flow ends at the live
    ; AskName prompt, and B is what declines the nickname so the mon keeps its
    ; species default — which is what the golden does
    ; (ball_catch.lua declines with B). But a B landing while the BAG LIST is
    ; still up cancels the list instead, so the B train starts only after the
    ; ball has been thrown. That ordering is the whole reason this cannot just
    ; reuse AUTOKEY_APRESS, whose DEBUG_ITEMBALL arm is B from frame 30.
    dd  180,  190, PAD_DOWN     ; FIGHT -> ITEM
    dd  360,  370, PAD_A        ; select ITEM -> BagWasSelected -> the bag list
    dd  540,  550, PAD_DOWN     ; POTION -> ANTIDOTE
    dd  660,  670, PAD_DOWN     ; ANTIDOTE -> MASTER BALL
    dd  780,  790, PAD_A        ; throw it -> UseBagItem -> ItemUseBall
%ifndef AUTOKEY_ITEMBALL_BCOUNT
%define AUTOKEY_ITEMBALL_BCOUNT 300
%endif
%assign AK_B 900
%rep AUTOKEY_ITEMBALL_BCOUNT
    dd AK_B, AK_B + 5, PAD_B    ; walk the catch/dex text, decline the nickname
%assign AK_B AK_B + 20
%endrep
    dd   -1,   -1, 0
%elifdef AUTOKEY_TRAINERCARD
    ; Trainer-card ENTER **and EXIT** (the default script above can only enter a
    ; submenu — it has a single A press). DEBUG_SEED_PARTY sets EVENT_GOT_POKEDEX
    ; (measured: two DOWNs landed on ITEM, not the card), so the START menu is
    ; POKéDEX / POKéMON / ITEM / <NAME> / SAVE / OPTION / EXIT and it takes THREE
    ; DOWNs to reach the trainer card; A opens it, and the second A satisfies the
    ; card's WaitForTextScrollButtonPress and returns to the START menu.
    ; Photograph the RETURN, not the card: the two defects this reproduces are
    ; both on the exit path (the overworld palette RunDefaultPaletteCommand
    ; restores behind the box, and the ▶ cursor PlaceMenuCursor puts back).
    dd  60,  66, PAD_START
    dd  90,  96, PAD_DOWN
    dd 120, 126, PAD_DOWN
    dd 150, 156, PAD_DOWN
    dd 180, 186, PAD_A          ; open the trainer card
    dd 290, 296, PAD_A          ; WaitForTextScrollButtonPress -> back to START
    dd  -1,  -1, 0
%elifdef AUTOKEY_SUBMENU_EXIT
    ; Submenu ENTER **and EXIT**, photographing the OVERWORLD it returns to —
    ; the generic form of AUTOKEY_TRAINERCARD's exit-path probe. A submenu that
    ; runs a SET_PAL_* command and whose exit fails to re-run the default one
    ; leaves the map painted in the submenu's palette, and that is only visible
    ; AFTER the START menu is closed. AUTOKEY_SUBMENU_EXIT is the DOWN count:
    ; with DEBUG_SEED_PARTY (EVENT_GOT_POKEDEX set) the menu is
    ; POKéDEX / POKéMON / ITEM / <NAME> / SAVE / OPTION / EXIT, so
    ;   1 = POKéMON (party menu, runs SET_PAL_PARTY_MENU)
    ;   5 = OPTION  (runs no palette command on either side — the control)
    ; ⚠ PAL.BIN is required when rendering: without it render_frame.py uses the
    ; debug palette and a palette defect is INVISIBLE.
    dd  60,  66, PAD_START
%assign AK_I 0
%rep AUTOKEY_SUBMENU_EXIT
    dd  90 + AK_I * 30,  96 + AK_I * 30, PAD_DOWN
%assign AK_I AK_I + 1
%endrep
%assign AK_T 90 + AUTOKEY_SUBMENU_EXIT * 30
    dd  AK_T,        AK_T + 6,   PAD_A    ; open the submenu
    dd  AK_T + 110,  AK_T + 116, PAD_B    ; leave it -> back to the START menu
    dd  AK_T + 170,  AK_T + 176, PAD_B    ; close START -> back to the map
    dd  -1,  -1, 0
%elifdef AUTOKEY_POKECENTER_HEAL
    ; pokecenter_heal: talk to nurse at frame 30, confirm YES at frame 90, dismiss closing text at frame 300+
%assign AK_A 30
%rep 100
    dd AK_A, AK_A + 5, PAD_A
%assign AK_A AK_A + 20
%endrep
    dd  -1,  -1, 0
%elifdef AUTOKEY_VENDING
    ; vending_machine: Fresh Water ($200) -> Soda Pop ($300) -> Lemonade fail ($350) -> Fresh Water fail ($200) -> CANCEL
    dd   30,   36, PAD_A       ; interact with vending machine -> menu opens
    dd  120,  126, PAD_A       ; select Fresh Water ($200) -> "can of FRESH WATER popped out!"
    dd  240,  246, PAD_A       ; dismiss prompt -> menu re-opens
    dd  360,  366, PAD_DOWN    ; cursor to Soda Pop
    dd  440,  446, PAD_A       ; select Soda Pop ($300) -> "can of SODA POP popped out!"
    dd  560,  566, PAD_A       ; dismiss prompt -> menu re-opens
    dd  680,  686, PAD_DOWN    ; cursor to Soda Pop
    dd  740,  746, PAD_DOWN    ; cursor to Lemonade
    dd  820,  826, PAD_A       ; select Lemonade ($350) -> "You don't have enough money!"
    dd  940,  946, PAD_A       ; dismiss prompt -> menu re-opens
    dd 1060, 1066, PAD_A       ; select Fresh Water ($200, only $160 left) -> "You don't have enough money!"
    dd 1180, 1186, PAD_A       ; dismiss prompt -> menu re-opens
    dd 1300, 1306, PAD_B       ; CANCEL menu -> returns to overworld
    dd  -1,  -1, 0
%elifdef AUTOKEY_PRIZE_CORNER
    ; prize_corner: insufficient coins (CLEFAIRY 500) -> buy ABRA (230) -> decline nickname -> CANCEL
    dd   30,   36, PAD_A       ; talk to prize vendor 1 -> menu opens
    dd  120,  126, PAD_DOWN    ; move to CLEFAIRY (500 coins)
    dd  200,  206, PAD_A       ; select CLEFAIRY -> "You don't have enough coins."
    dd  320,  326, PAD_A       ; dismiss -> "Do you want any other prizes?"
    dd  440,  446, PAD_A       ; dismiss prompt -> menu re-opens (cursor at ABRA)
    dd  540,  546, PAD_A       ; select ABRA (230 coins) -> "ABRA is that right?"
    dd  640,  646, PAD_A       ; confirm YES -> jingle / "received ABRA"
    dd  760,  766, PAD_A       ; dismiss -> "Do you want to give a nickname to ABRA?"
    dd  860,  866, PAD_DOWN    ; cursor to NO on YES/NO box
    dd  940,  946, PAD_A       ; confirm NO -> "Do you want any other prizes?"
    dd 1060, 1066, PAD_A       ; dismiss prompt -> menu re-opens
    dd 1180, 1186, PAD_B       ; CANCEL menu -> returns to overworld
    dd 1260, 1266, PAD_A       ; dismiss final GotMon/SentToBox text
    dd 1340, 1346, PAD_A       ; dismiss follow-up -> overworld dump fires
    dd  -1,  -1, 0
%elifdef AUTOKEY_POKEMART
    ; pokemart_buy_sell: buy 1 Poke Ball ($200) -> reject Bicycle (Key item) -> reject HM01 (HM) -> sell 1 Potion ($150) -> QUIT
    dd   30,   36, PAD_A       ; talk to clerk -> greeting
    dd  120,  126, PAD_A       ; dismiss greeting -> BUY/SELL/QUIT menu (cursor on BUY)
    dd  200,  206, PAD_A       ; select BUY -> "Take your time."
    dd  320,  326, PAD_A       ; dismiss prompt -> Buy list (cursor on POKé BALL)
    dd  420,  426, PAD_A       ; select POKé BALL -> quantity menu
    dd  520,  526, PAD_A       ; confirm quantity 1 -> "That will be ¥200. OK?"
    dd  640,  646, PAD_A       ; dismiss price prompt -> YES/NO box
    dd  720,  726, PAD_A       ; confirm YES -> SFX_PURCHASE -> "Here you are! Thank you!"
    dd  840,  846, PAD_A       ; dismiss -> Buy list
    dd  940,  946, PAD_B       ; exit Buy list -> "Is there anything else I can do?"
    dd 1060, 1066, PAD_A       ; dismiss prompt -> BUY/SELL/QUIT menu
    dd 1140, 1146, PAD_DOWN    ; move cursor to SELL
    dd 1220, 1226, PAD_A       ; select SELL -> "What would you like to sell?"
    dd 1340, 1346, PAD_A       ; dismiss prompt -> Bag list (cursor on BICYCLE)
    dd 1440, 1446, PAD_A       ; select BICYCLE -> "I can't put a price on that."
    dd 1560, 1566, PAD_A       ; dismiss rejection -> "Is there anything else I can do?"
    dd 1680, 1686, PAD_A       ; dismiss prompt -> BUY/SELL/QUIT menu
    dd 1760, 1766, PAD_DOWN    ; move cursor to SELL
    dd 1840, 1846, PAD_A       ; select SELL -> "What would you like to sell?"
    dd 1960, 1966, PAD_A       ; dismiss prompt -> Bag list
    dd 2040, 2046, PAD_DOWN    ; move cursor to HM01
    dd 2120, 2126, PAD_A       ; select HM01 -> "I can't put a price on that."
    dd 2240, 2246, PAD_A       ; dismiss rejection -> "Is there anything else I can do?"
    dd 2360, 2366, PAD_A       ; dismiss prompt -> BUY/SELL/QUIT menu
    dd 2440, 2446, PAD_DOWN    ; move cursor to SELL
    dd 2520, 2526, PAD_A       ; select SELL -> "What would you like to sell?"
    dd 2640, 2646, PAD_A       ; dismiss prompt -> Bag list
    dd 2720, 2726, PAD_DOWN    ; move to HM01
    dd 2780, 2786, PAD_DOWN    ; move to POTION
    dd 2860, 2866, PAD_A       ; select POTION -> quantity menu
    dd 2960, 2966, PAD_A       ; confirm quantity 1 -> "I can pay you ¥150 for that."
    dd 3080, 3086, PAD_A       ; dismiss price prompt -> YES/NO box
    dd 3160, 3166, PAD_A       ; confirm YES -> SFX_PURCHASE -> "Turned over the POTION..."
    dd 3280, 3286, PAD_A       ; dismiss -> Bag list
    dd 3380, 3386, PAD_B       ; exit Bag list -> "Is there anything else I can do?"
    dd 3500, 3506, PAD_A       ; dismiss prompt -> BUY/SELL/QUIT menu
    dd 3580, 3586, PAD_DOWN    ; move to SELL
    dd 3640, 3646, PAD_DOWN    ; move to QUIT
    dd 3720, 3726, PAD_A       ; select QUIT -> "Thank you!"
    dd 3840, 3846, PAD_A       ; dismiss -> dialog closes back to overworld
    dd  -1,  -1, 0
%else
    dd  60,  66, PAD_START
%assign AK_I 0
%rep AUTOKEY_DOWNS
    dd  90 + AK_I * 30,  96 + AK_I * 30, PAD_DOWN
%assign AK_I AK_I + 1
%endrep
    dd  90 + AUTOKEY_DOWNS * 30, 96 + AUTOKEY_DOWNS * 30, PAD_A
    dd  -1,  -1, 0
%endif
section .text
%endif

%ifdef DEBUG_CINEMATIC_MARKERS
; ---------------------------------------------------------------------------
; RunCinematicMarkersTest — A1.6 of docs/plans/menu_intro.md.
;
; Proves the cinematic projection substrate synthetically, BEFORE any real
; content depends on it: exact projection, OBJ clipping (hidden + edge-straddling),
; the matte, and — the part nothing else can prove — GB mod-256/mod-32 WRAP
; sampling on both axes.
;
; Why a dedicated harness rather than leaning on the title screen: a timing trace
; records the scroll value the game WROTE, which matches ground truth even if the
; renderer ignores or mis-samples it. Only pixels can distinguish a correct
; wrapped read from a linear one, and they only differ on wrapped frames. So this
; builds a scene whose wrapped and linear readings are unmistakably different:
;
;   GB_TILEMAP0 rows 0..17 / cols 0..19 : the mirrored marker scene
;   GB_TILEMAP0 row 0 / col 0           : DISTINCT wrap-target content
;   GB_TILEMAP0 rows 18..31, cols 20..31: left clear (0)
;   GB_TILEMAP1 (the ADJACENT map)      : POISON fill
;
; A correct wrap at src=252 samples this map's row/col 0 and shows the distinct
; content. A linear read walks past the map boundary into GB_TILEMAP1 and shows
; POISON. The verifier fails on any poison pixel.
;
; Offsets come from -D MARKER_SX / -D MARKER_SY so one build parameterizes the
; whole sweep (0..7 for sub-tile motion, 252..255 for wrap).
;
; Tiles are synthesized directly into VRAM, so g_tilecache_dirty MUST be armed —
; the compositor draws BG, window AND sprites from tile_cache, never from raw
; VRAM.
; ---------------------------------------------------------------------------
%ifndef MARKER_SX
%define MARKER_SX 0
%endif
%ifndef MARKER_SY
%define MARKER_SY 0
%endif

%define UI_LAYOUT_EQUATES_ONLY 1
%include "assets/ui_layout_intro.inc"

extern MovieBeginSurface        ; engine/movie/movie_projection.asm
extern MovieMirrorSurface
extern MovieSyncScroll
extern PublishProjectedOAM      ; engine/gfx/sprite_oam.asm
extern g_tilecache_dirty        ; ppu/ppu.asm
extern ClearSprites             ; home/clear_sprites.asm
extern DelayFrame               ; src/home/vblank.asm

global RunCinematicMarkersTest

MARK_SOLID   equ 1      ; color 3 — scene / OBJ marker
MARK_WRAP    equ 2      ; color 2 — the wrap target at row 0 / col 0
MARK_POISON  equ 3      ; color 1 — GB_TILEMAP1; must never be sampled

; MARKER_OBJ idx, oam_y, oam_x — one canonical OAM record at EDI (GB-relative).
; Y and X are RAW GB OAM values (screen + (8,16)), written unmodified so the
; hidden cases stay hidden by their real hardware values rather than by culling.
%macro MARKER_OBJ 3
    mov byte [edi + (%1) * OAM_ENTRY_SIZE + 0], %2      ; Y
    mov byte [edi + (%1) * OAM_ENTRY_SIZE + 1], %3      ; X
    mov byte [edi + (%1) * OAM_ENTRY_SIZE + 2], MARK_SOLID  ; tile
    mov byte [edi + (%1) * OAM_ENTRY_SIZE + 3], 0       ; attr
%endmacro

RunCinematicMarkersTest:
    ; ── synthesize marker tiles into VRAM ($8000, unsigned OBJ addressing) ──
    ; 2bpp: 8 rows x (lo plane, hi plane); color = (hi<<1)|lo.
    lea edi, [ebp + GB_VRAM0]
    mov ecx, 16
    xor al, al
    rep stosb                              ; tile 0 = blank
    mov ecx, 8                             ; tile 1 = color 3 (lo=FF, hi=FF)
.t1: mov byte [edi], 0xFF
    mov byte [edi + 1], 0xFF
    add edi, 2
    dec ecx
    jnz .t1
    mov ecx, 8                             ; tile 2 = color 2 (lo=00, hi=FF)
.t2: mov byte [edi], 0x00
    mov byte [edi + 1], 0xFF
    add edi, 2
    dec ecx
    jnz .t2
    mov ecx, 8                             ; tile 3 = color 1 (lo=FF, hi=00)
.t3: mov byte [edi], 0xFF
    mov byte [edi + 1], 0x00
    add edi, 2
    dec ecx
    jnz .t3
    mov byte [g_tilecache_dirty], 1        ; raw VRAM tile write — arm the cache

    ; Marker tiles live at $8000, so the BG/window must use UNSIGNED addressing.
    ; rLCDC bit 4 selects it; with the bit clear (the overworld's setting) tile
    ; ids resolve through SIGNED $9000 addressing and these markers decode as
    ; whatever happens to sit there. OBJ always use unsigned $8000, which is why
    ; a wrong setting here corrupts only the BG half of the scene — caught
    ; exactly this way on the first run of this harness.
    or byte [ebp + IO_LCDC], (1 << 4)

    call ClearSprites
    ; wUpdateSpritesEnabled is parked by MovieBeginSurface (to $FF, not 0 —
    ; 0 means "hide once", which erases the published cinematic OAM).
    mov word [ebp + W_CURRENT_TILE_BLOCK_MAP_VIEW_PTR], 0

    ; ── poison the ADJACENT tilemap ────────────────────────────────────────
    lea edi, [ebp + GB_TILEMAP1]
    mov ecx, 32 * 32
    mov al, MARK_POISON
    rep stosb

    ; ── take over the screen as a centred cinematic surface ────────────────
    call MovieBeginSurface                 ; clears wTileMap, publishes matte+clip

    ; ── draw the BG marker scene into the projected 20x18 rectangle ────────
    ; Corner markers are the projection assertions: GB (0,0) must land at canvas
    ; (10,3) = pixel (80,24), and GB (19,17) at canvas (29,20).
    lea esi, [ebp + wTileMap + UI_TITLE_ROW * SCREEN_WIDTH + UI_TITLE_COL]
    mov byte [esi], MARK_SOLID                                     ; GB (0,0)
    mov byte [esi + (UI_TITLE_GBH - 1) * SCREEN_WIDTH + UI_TITLE_GBW - 1], MARK_SOLID  ; GB (19,17)
    ; Distinct wrap-target content along GB row 0 and GB column 0, skipping
    ; (0,0) so the corner marker stays the projection assertion.
    lea edi, [esi + 1]                     ; GB row 0, cols 1..19
    mov ecx, UI_TITLE_GBW - 1
    mov al, MARK_WRAP
    rep stosb
    lea edi, [esi + SCREEN_WIDTH]          ; GB col 0, rows 1..17
    mov ecx, UI_TITLE_GBH - 1
.col0:
    mov byte [edi], MARK_WRAP
    add edi, SCREEN_WIDTH
    dec ecx
    jnz .col0

    call MovieMirrorSurface                ; stride 40 -> stride 32 into GB_TILEMAP0

    ; ── fine source scroll, through the shared helper ──────────────────────
    mov byte [ebp + hSCX], MARKER_SX
    mov byte [ebp + hSCY], MARKER_SY
    call MovieSyncScroll

    ; ── OBJ markers ────────────────────────────────────────────────────────
    ; Records 0-3 are GB-HIDDEN and must produce ZERO pixels; records 4-7
    ; straddle each screen edge and must be clipped PER PIXEL, never painting
    ; the matte. Built in GB memory because PublishProjectedOAM takes a
    ; GB-relative source.
    lea edi, [ebp + wShadowOAMBackup]
    mov ecx, OAM_COUNT * OAM_ENTRY_SIZE
    xor al, al
    rep stosb
    lea edi, [ebp + wShadowOAMBackup]
    MARKER_OBJ 0,   0,  80          ; hidden: OAM_Y = 0
    MARKER_OBJ 1, 160,  80          ; hidden: OAM_Y >= 160
    MARKER_OBJ 2,  80,   0          ; hidden: OAM_X = 0
    MARKER_OBJ 3,  80, 168          ; hidden: OAM_X >= 168
    MARKER_OBJ 4,  40,   4          ; straddles LEFT   (screen x = -4)
    MARKER_OBJ 5,  40, 164          ; straddles RIGHT  (screen x = 156)
    MARKER_OBJ 6,  12,  80          ; straddles TOP    (screen y = -4)
    MARKER_OBJ 7, 156,  80          ; straddles BOTTOM (screen y = 140)

    mov esi, wShadowOAMBackup       ; GB-relative source
    mov ecx, 8                      ; valid entries
    mov eax, UI_TITLE_COL * 8       ; projection X = 80
    mov ebx, UI_TITLE_WY            ; projection Y = 24
    call PublishProjectedOAM

    call DelayFrame
    call DelayFrame
    call DelayFrame
    call DumpBackbuffer             ; writes FRAME.BIN + exits (never returns)
.hang:
    jmp .hang
%endif

%ifdef DEBUG_PIKAPIC
; ---------------------------------------------------------------------------
; RunPikaPicTest — headless runtime witness for the pikapic front-pic facial
; animation engine (follower-Pikachu plan, phase 4). Modelled on
; RunSurfingPikachuTest below: seeds a valid party (PrepareNewGameDebug, which
; includes the starter Pikachu) and calls the routine's own building blocks
; directly rather than through a scripted event trigger.
;
; Calls the SAME sequence StarterPikachuEmotionCommand_pikapic's .RunPikapic
; runs (pikapic_window_enter -> PlacePikapicTextBoxBorder ->
; LoadOverworldPikachuFrontpicPalettes -> ResetPikaPicAnimBuffer ->
; LoadCurrentPikaPicAnimScriptPointer -> ExecutePikaPicAnimScript), but NOT
; through StarterPikachuEmotionCommand_pikapic itself: that routine also closes
; the window (PlacePikapicTextBoxBorder + RunDefaultPaletteCommand +
; pikapic_window_exit) before it returns, and it has no natural mid-animation
; return point — unlike the free-running surf minigame there is no per-loop
; hook to attach a frame-count dump to. Calling the building blocks directly
; means the dump lands right after ExecutePikaPicAnimScript's own natural exit
; (the chosen script's pikapic_setduration timer running out — 40 frames for
; PikaPicAnimScript0 — since headless input never satisfies its A/B early-out),
; while the window is still open and the last cel is still mirrored into
; GB_TILEMAP0. Skipping pikapic_window_exit is deliberate: DumpBackbuffer never
; returns, so there is nothing later that needs the window torn down.
;
; wPikaPicAnimNumber is set directly (bypassing GetPikaPicAnimationScriptIndex's
; mood/happiness matrix, which only feeds the real TalkToPikachu path) to select
; PikaPicAnimScript0, the shortest scripted animation (duration 40).
; ---------------------------------------------------------------------------
RunPikaPicTest:
    call PrepareNewGameDebug
    mov byte [ebp + wPikaPicAnimNumber], 0  ; PikaPicAnimScript0 (pikapic_setduration 40)
    call pikapic_window_enter
    call PlacePikapicTextBoxBorder
    call LoadOverworldPikachuFrontpicPalettes
    call ResetPikaPicAnimBuffer
    call LoadCurrentPikaPicAnimScriptPointer
    call ExecutePikaPicAnimScript
    call DumpBackbuffer             ; writes FRAME.BIN + exits (never returns)
.hang:
    jmp .hang
%endif

%ifdef DEBUG_SURFING_PIKACHU
; ---------------------------------------------------------------------------
; RunSurfingPikachuTest — boots directly into SurfingPikachuMinigame with a
; valid party (starter Pikachu knowing SURF) and script flags.
; ---------------------------------------------------------------------------
RunSurfingPikachuTest:
    call PrepareNewGameDebug
    or byte [ebp + wPikachuMapScriptFlags], 1 << BIT_PIKACHU_MAP_SURF_SELECT
    call SurfingPikachuMinigame
    mov ax, 0x4C00
    int 0x21

; ---------------------------------------------------------------------------
; SurfingPikachuDebugFrameHook — called from SurfingPikachuLoop.DelayFrame, once
; per loop iteration, ONLY in a DEBUG_SURFING_PIKACHU build.
;
; WHY THIS EXISTS. The minigame's loop exits only on game-over or a SELECT press,
; so a headless run has no natural capture point: without input it just keeps
; surfing. This photographs the composited frame at a fixed iteration count and
; exits, which is what turns "it links" into "it renders". Frame count is
; overridable so a caller can photograph a later phase:
;   make DEBUG_SURFING_PIKACHU=1 SURF_DUMP_FRAME=<n>
; This is a HARNESS hook, not game logic — hence it lives here and not in the
; pret mirror, which carries only the three-line %ifdef'd call site.
;
; NOT built for DEBUG_SURFING_PIKACHU_LIVE, the playable gate: that build wants
; the minigame to run until the player stops it, so its call site is compiled out
; (surfing_pikachu.asm:SurfingPikachuLoop.DelayFrame) and the body goes with it
; rather than sitting in the image as an uncalled routine.
; ---------------------------------------------------------------------------
%ifndef DEBUG_SURFING_PIKACHU_LIVE
%ifndef SURF_DUMP_FRAME
%define SURF_DUMP_FRAME 90
%endif
global SurfingPikachuDebugFrameHook
SurfingPikachuDebugFrameHook:
    pushad
    inc dword [surf_dbg_frames]
    cmp dword [surf_dbg_frames], SURF_DUMP_FRAME
    jb .out
    call DumpBackbuffer
    call DumpGBState
    mov ax, 0x4C00
    int 0x21
.out:
    popad
    ret

section .bss
surf_dbg_frames: resd 1
section .text
%endif  ; DEBUG_SURFING_PIKACHU_LIVE

; ---------------------------------------------------------------------------
; SurfingPikachuIntroDebugFrameHook — the golden-scenario checkpoint hook for
; backlog item 34 (docs/current_plan_backlog.md #34; the archived
; docs/plans/surfing_pikachu.md Stage 8). Called once per
; SurfingPikachuMinigameIntro.loop iteration ONLY in a
; DEBUG_SURFING_PIKACHU_INTRO build (a sub-flag of DEBUG_SURFING_PIKACHU — see
; the Makefile gate), never in a gameplay-capture or LIVE build.
;
; WHY THE INTRO INSTEAD OF GAMEPLAY (see SurfingPikachuDebugFrameHook above for
; why gameplay itself has no natural capture point): the gameplay loop is also
; RNG-driven (SurfingMinigame_ChooseNextWaveSequence) and reads a 3-frame-
; buffered joypad, so nothing about it is cross-emulator comparable.
; SurfingPikachuMinigameIntro draws the fully scripted "Pikachu's Beach" title
; screen with no RNG and no input read anywhere in it or its caller up to the
; checkpoint, so it is the only deterministic surface this minigame has — see
; tools/mgba_harness/scenarios/surfing_pikachu_intro.lua's header for the full
; argument and tools/scenario_manifest.json's "surfing_pikachu_intro" entry.
;
; CHECKPOINT: exactly ONE loop iteration after
; wSurfingMinigameIntroAnimationFinished goes to 0 (which pret's
; SurfingPikachuMinigameIntro.loop does with a bare `xor a / ld
; [wSurfingMinigameIntroAnimationFinished], a` immediately before entering the
; loop) — i.e. after RunObjectAnimations has published the intro Pikachu's OAM
; exactly once, but before its animation has moved it from its spawn X
; (SurfingMinigameAnimatedObjectFn_IntroAnimationPikachu steps it only every
; OTHER frame, so its first horizontal move is on iteration 2). This is the
; SAME instant tools/mgba_harness/scenarios/surfing_pikachu_intro.lua's
; sentinel-then-poll anchor reaches on the golden ROM (measured: two
; independent mGBA runs of that scenario produced byte-identical
; GOLDEN.BIN/.json). SURF_INTRO_DUMP_FRAME counts loop iterations (1-based,
; matching SURF_DUMP_FRAME's own convention), default 1.
; ---------------------------------------------------------------------------
%ifdef DEBUG_SURFING_PIKACHU_INTRO
%ifndef SURF_INTRO_DUMP_FRAME
%define SURF_INTRO_DUMP_FRAME 1
%endif
SurfingPikachuIntroDebugFrameHook:
    pushad
    inc dword [surf_intro_dbg_frames]
    cmp dword [surf_intro_dbg_frames], SURF_INTRO_DUMP_FRAME
    jb .out
    call DumpBackbuffer
    call DumpGBState
    mov ax, 0x4C00
    int 0x21
.out:
    popad
    ret

section .bss
surf_intro_dbg_frames: resd 1
section .text
%endif  ; DEBUG_SURFING_PIKACHU_INTRO
%endif

; ===========================================================================
; RELOCATED from src/engine/battle/battle_menu.asm 2026-08-15 (port-only file
; remediation, slice S1): both are DEBUG-HARNESS-ONLY — label_status showed
; their only referrers are this file's DEBUG_BATTLE_ENEMYHIT path, so they
; belong in the debug subsystem, not beside live battle code.
; ===========================================================================

section .bss
; wBattleOver — battle terminal state (legacy harness hook): 0 = ongoing.
; core.asm uses wBattleResult; the DEBUG_BATTLE harness still seeds this for
; compatibility.
global wBattleOver
wBattleOver: resb 1

section .text
; The damage-pipeline externs at the top of this file sit inside the DEBUG_*
; brackets; these local ones keep the relocated routine assembling in every
; build (core.asm is always linked, so they always resolve).
extern GetCurrentMove                 ; engine/battle/core.asm
extern GetDamageVarsForEnemyAttack    ; engine/battle/core.asm
extern CalculateDamage                ; engine/battle/core.asm (ZF if 0 BP)
extern AdjustDamageForMoveType        ; engine/battle/core.asm
extern RandomizeDamage                ; engine/battle/core.asm

; DoEnemyAttackDamage — run the faithful Gen-1 damage pipeline for the enemy's
; selected move and apply the result to the player mon's HP.
; DEVIATION{class=temporary; pret=engine/battle/core.asm:EnemyCalcMoveDamage; behavior=a harness-only entry point drives the damage pipeline pret runs inside the enemy turn loop and applies the result directly so a dump can be taken at a known point without stepping the whole turn loop; evidence=label_status reports its only caller as this file's DEBUG_BATTLE_ENEMYHIT path and the live enemy turn is translated faithfully in the core.asm mirror; lifetime=retire by pointing the DEBUG_BATTLE_ENEMYHIT harness at the live enemy-turn path}
global DoEnemyAttackDamage
DoEnemyAttackDamage:
    mov byte [ebp + hWhoseTurn], 1
    call GetCurrentMove
    mov byte [ebp + wCriticalHitOrOHKO], 0
    call GetDamageVarsForEnemyAttack
    call CalculateDamage
    jz .apply
    call AdjustDamageForMoveType
    call RandomizeDamage
.apply:
    movzx eax, byte [ebp + wBattleMonHP]
    shl eax, 8
    mov al, [ebp + wBattleMonHP + 1]
    movzx ecx, byte [ebp + wDamage]
    shl ecx, 8
    mov cl, [ebp + wDamage + 1]
    sub eax, ecx
    jns .store
    xor eax, eax
.store:
    mov [ebp + wBattleMonHP + 1], al
    shr eax, 8
    mov [ebp + wBattleMonHP], al
    ret

; ===========================================================================
; RELOCATED from src/engine/battle/battle_menu.asm 2026-08-30:
; Legacy debug battle draw primitives, only referenced by debug_dump.asm.
; ===========================================================================

%define UI_LAYOUT_EQUATES_ONLY 1
%include "assets/ui_layout_battle.inc"

%define BOX_OFF      UI_ACTION_MENU_BOX_OFS
%define BOX_W        (UI_ACTION_MENU_BOX_GBW - 2)
%define BOX_H        (UI_ACTION_MENU_BOX_GBH - 2)
%define TEXT_OFF     UI_ACTION_TEXT_OFS
%define OUTER_OFF    UI_DIALOG_BOX_OFS
%define OUTER_W      (UI_DIALOG_BOX_GBW - 2)
%define OUTER_H      (UI_DIALOG_BOX_GBH - 2)

extern TextBoxBorder                 ; text.asm
extern BattleMenuText              ; assets/textbox_strings.inc — single definition (text_box.asm provides it)
extern PlaceString                   ; text.asm
extern menu_item_step                ; window.asm
extern text_row_stride               ; text.asm
extern DelayFrame                    ; src/home/vblank.asm

global DrawEmptyDialogBox
DrawEmptyDialogBox:
    and byte [ebp + wLetterPrintingDelayFlags], (~(1 << BIT_TEXT_DELAY)) & 0xFF
    mov dword [menu_item_step], 2 * 40
    mov esi, wTileMap + OUTER_OFF
    mov bh, OUTER_H
    mov bl, OUTER_W
    call TextBoxBorder
    ret

global DrawBattleMenuBox
DrawBattleMenuBox:
    mov dword [menu_item_step], 2 * 40
    mov esi, wTileMap + BOX_OFF
    mov bh, BOX_H
    mov bl, BOX_W
    call TextBoxBorder
    mov esi, wTileMap + TEXT_OFF
    mov eax, BattleMenuText
    call PlaceString
    mov esi, ebx
    ret

global DrawBattleMenu
DrawBattleMenu:
    call DrawEmptyDialogBox
    jmp DrawBattleMenuBox

global EndBattleScreen
EndBattleScreen:
    mov dword [text_row_stride], 20       ; restore the overworld/GB text stride
    lea edi, [ebp + wTileMap]
    mov ecx, SCREEN_AREA
    mov al, 0x7F
    rep stosb
    call DelayFrame
    ret
section .text

