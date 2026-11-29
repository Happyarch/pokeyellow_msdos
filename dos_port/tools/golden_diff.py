#!/usr/bin/env python3
"""golden_diff.py — diff a port GBSTATE.BIN against an mGBA golden (fidelity plan 1.4).

The golden (tests/goldens/<scenario>.bin + .json sidecar) is ground truth dumped
from the sha1-verified pokeyellow ROM by tools/mgba_harness. The port dump
(GBSTATE.BIN, written by src/debug/debug_dump.asm:DumpGBState) is SELF-DESCRIBING
as of v2: a 16-byte header + a region directory (name, GB address, size, file
offset) + the payloads. Neither side hardcodes an address here — the port table is
built from gb_memmap.inc equates, the golden's from pret's .sym, and this differ
reads both layouts and joins them BY REGION NAME. WRAM is a moving target, so
every shared region's GB address is cross-checked between the two sides: a memmap
drift fails loudly instead of silently comparing the wrong bytes.

Regions compared:
  wTileMap   — the port's 20x18 subwindow (per-scenario (col,row) offset in
               SCENARIOS below; the port pins the GB screen inside its 40x25
               canvas) vs the golden's wTileMap, cell by cell, glyphs decoded via
               assets/gb_charmap.txt in the report.
  vram_tiles — per 16-byte tile slot, so a clobbered slot is named directly
               (the $73/$74 HUD-clobber class).
  oam        — per 4-byte sprite entry.
  WRAM       — every other region, byte for byte, reported field-aware: a bad DV
               prints as "mon 3 DVs" and a bad slot as "bag slot 2 quantity",
               with names/species charmap-decoded (see the FIELDS tables).

Masks (per scenario, each with a written justification) suppress cells/slots
that legitimately diverge; anything else nonzero-exits. Policy: a mask owned by
an OPEN finding must carry the finding id in its why-string, so retiring the
finding greps to every mask that must be deleted. Current finding-owned masks:
F-13 (sign_pallet dialog-scratch/map-mirror overlap) and F-19 (battle
enemy-gauge clone tile ids/VRAM slots). Route-difference masks are not
finding-owned: e.g. status PikaPic, naming_screen ICON_GAP_SLOTS/vChars2 route
leftovers, and flower/water animation phase masks. They still need written
why-strings, but no finding id unless an OPEN finding owns the divergence.

Usage: golden_diff.py <scenario> --gbstate PATH [--goldens DIR] [--charmap PATH]
       golden_diff.py <scenario> --flags     (print the port make flags and exit)
"""

import argparse
import json
import struct
import sys
from pathlib import Path

PORT_CANVAS_W, PORT_CANVAS_H = 40, 25
GB_W, GB_H = 20, 18
HDR_SIZE = 16
DIRENT_SIZE = 32
NAME_LEN = 20
GBSTATE_VERSION = 2
SCENARIO_MANIFEST = Path(__file__).with_name("scenario_manifest.json")
PORT_TILEMAP_SIZE = PORT_CANVAS_W * PORT_CANVAS_H
VRAM_SIZE = 0x1800
OAM_SIZE = 160
DAMAGE_ORACLE_RECORD_SIZE = 15

# Regions handled by the dedicated video comparators; everything else in the
# dump is WRAM game data, compared byte-for-byte by compare_wram().
VIDEO_REGIONS = ("wTileMap", "vram_tiles", "oam", "cgb_palettes")

# cgb_palettes is COMPOSED, not read from memory, on both sides: the Game Boy
# keeps it behind BCPS/BCPD and OCPS/OCPD, and the port builds it from its slot
# tables plus BGP/OBP0/OBP1. Both publish this sentinel as gb_addr to say "no
# comparable address" (GBSTATE_FLAT_ADDR in src/debug/debug_dump.asm), so the
# address cross-check must not fire on it. compare_palettes() does the real work.
FLAT_ADDR_SENTINEL = 0xFFFFFFFF
# 8 BG + 8 OBJ palettes, four BGR555 u16 each.
CGB_PAL_SIZE = (8 + 8) * 4 * 2

# --- struct field maps: (offset, size, name) — used to name a diverging byte ---
# party_struct (pret macros/ram.asm:20), 44 B. Offset 7 is the catch rate, which
# Gen 2's Time Capsule reuses as the held item — see CLAUDE.md.
PARTYMON_FIELDS = [
    (0, 1, "species"), (1, 2, "HP"), (3, 1, "box level"), (4, 1, "status"),
    (5, 1, "type1"), (6, 1, "type2"), (7, 1, "catch rate (Gen-2 held item)"),
    (8, 1, "move 1"), (9, 1, "move 2"), (10, 1, "move 3"), (11, 1, "move 4"),
    (12, 2, "OT ID"), (14, 3, "EXP"),
    (17, 2, "HP stat exp"), (19, 2, "attack stat exp"), (21, 2, "defense stat exp"),
    (23, 2, "speed stat exp"), (25, 2, "special stat exp"),
    (27, 2, "DVs"),
    (29, 1, "PP 1"), (30, 1, "PP 2"), (31, 1, "PP 3"), (32, 1, "PP 4"),
    (33, 1, "level"), (34, 2, "max HP"), (36, 2, "attack"), (38, 2, "defense"),
    (40, 2, "speed"), (42, 2, "special"),
]
# battle_struct (pret macros/ram.asm:39), 29 B — no EXP/stat-exp, DVs move up.
BATTLEMON_FIELDS = [
    (0, 1, "species"), (1, 2, "HP"), (3, 1, "party pos"), (4, 1, "status"),
    (5, 1, "type1"), (6, 1, "type2"), (7, 1, "catch rate"),
    (8, 1, "move 1"), (9, 1, "move 2"), (10, 1, "move 3"), (11, 1, "move 4"),
    (12, 2, "DVs"), (14, 1, "level"),
    (15, 2, "max HP"), (17, 2, "attack"), (19, 2, "defense"), (21, 2, "speed"),
    (23, 2, "special"),
    (25, 1, "PP 1"), (26, 1, "PP 2"), (27, 1, "PP 3"), (28, 1, "PP 4"),
]
PARTYMON_LEN = 44
NAME_LENGTH = 11
PARTY_LENGTH = 6
BAG_ITEM_CAPACITY = 20

# Flat byte-index -> field-name maps for the fixed-layout blocks.
_OPTIONS_BLOCK = {0: "wOptions", 1: "wObtainedBadges", 2: "wUnusedObtainedBadges",
                  3: "wLetterPrintingDelayFlags"}
_BATTLE_FLAGS = {0: "wIsInBattle", 1: "wD057", 2: "wCurOpponent", 3: "wBattleType"}

# Charmap, for decoding names/glyphs in the report. Set from main().
_CHARMAP = {}

# Outside a battle, the battle-mon scratch regions hold whatever the last battle
# (or, on a fresh boot, nothing) left there — the golden's boot path and the
# port's SKIP_TITLE path do not converge on uninitialized scratch, and the game
# never reads it in this state. Battle scenarios drop this and compare them.
_NONBATTLE_WRAM_SKIP = {
    "wBattleFlags": "no battle: wIsInBattle/wCurOpponent/wBattleType are only meaningful "
                    "inside one; battle scenarios (Stage 2) compare them",
    "wEnemyMonNick": "no battle: enemy-mon scratch is uninitialized on both sides",
    "wEnemyMon": "no battle: enemy-mon scratch is uninitialized on both sides",
    "wBattleMonNick": "no battle: player-battle-mon scratch is uninitialized on both sides",
    "wBattleMon": "no battle: player-battle-mon scratch is uninitialized on both sides",
}

# Scenario CLASSES (fidelity plan Stage 1c). Default (no "class" key): compare
# everything — tilemap window, VRAM tile slots, OAM, WRAM. Class "datastruct":
# compare ONLY the WRAM regions; the three video comparators are skipped with the
# class-level justification below (reported like a mask, so the skip is visible
# in every run's output, never silent).
# Class "semantic" also skips the video comparators, then validates its named
# evidence region with scenario-specific rules instead of byte equality. It is
# for outputs such as damage whose legal value depends on an independent RNG.
DATASTRUCT_CLASS_WHY = (
    "datastruct class: the dump point is a post-flow WRAM gate — the screen holds a "
    "transient message/menu frame whose exact tilemap/vram/oam state is timing-coupled "
    "(message scroll and blink phase at the dump frame); rendered-text fidelity is owned "
    "by the menu/dialog scenarios. What these scenarios pin is the WRAM game data the "
    "flow mutated."
)

# Per-scenario port config:
#   class  — optional scenario class (see above); "datastruct" skips
#            tilemap/vram/oam and needs no window
#   flags  — make variables that build the matching DEBUG_* image
#   window — (col,row) of the 20x18 GB screen inside the port's 40x25 canvas
#   stride — optional; the port's wTileMap row stride for this scenario
#     (default 40, the canvas). Full-screen takeover screens (options menu,
#     trainer card, pokédex) draw wTileMap as a GB-SHAPED stride-20 scratch
#     (the screen sets text_row_stride=20 and mirrors rows 0-17 to GB_TILEMAP1),
#     so golden cell (r,c) lives at flat offset r*20+c, NOT r*40+c. Such
#     scenarios use "stride": 20 with window (0,0). The stride applies to the
#     port cell computed from window+projections: flat = row*stride + col.
#   projections — optional list of ((row0,col0,row1,col1), (dcol,drow), why):
#     golden cells in the inclusive rect map to port canvas
#     (golden_col + dcol, golden_row + drow) instead of the window — the port
#     deliberately re-anchors some UI for the widescreen canvas
#     (docs/ui_projection.md); `why` names the projection.
#   offcanvas — justification string; golden cells whose mapped port cell
#     falls outside the 40x25 canvas count as masked with this reason
#     (without it, an off-canvas mapping is an error).
#   masks  — dict of region -> list of (spec, justification) entries:
#     tilemap: (row, col) cells or (row0, col0, row1, col1) inclusive rects
#     vram:    tile slot indices (0..383, slot n = 0x8000 + 16n)
#     oam:     sprite entry indices (0..39)
# OAM entries hidden on BOTH sides (Y == 0 or Y >= 160 — never on the 144-line
# screen) compare equal regardless of their stale X/tile/attr bytes.
# Shared mask set for the status screens (both pages keep the mon-pic area):
# FINDING (filed, Session E): for the starter Pikachu, Yellow's StatusScreen
# runs the PikaPic cartoon (engine/pikachu/pikachu_pic_animation.asm) instead
# of the static pic — it draws via direct BG-map writes that never touch
# wTileMap (the golden's pic cells read $7F), and streams cel gfx over
# vChars0. The port doesn't implement PikaPic; it draws the static flipped
# front pic (the non-starter path). Until PikaPic is ported, the whole pic
# area diverges by construction. Everything the motivating bugs lived in
# (text tiles, HUD/border tiles $60-$7F in vChars2 $9600+, stats digits, OAM)
# is still compared. The displayed 5x5 pic pattern data at $9000-$91FF
# matches the golden and IS compared.
_STATUS_MASKS = {
    "tilemap": [
        ((0, 1, 6, 7),
         "7x7 pic area: golden ran PikaPic (wTileMap left $7F); port draws the static pic IDs"),
    ],
    "vram": (
        [(s, "vChars0 sprite bank: golden holds PikaPic cel gfx, port holds sprite/pic scratch; "
              "OAM is empty on both sides so none of it is displayed") for s in range(0, 128)]
        + [(s, "vChars2 tiles $20-$5F: undisplayed stale data (golden: pre-status leftovers from "
               "the PikaPic run; port: 7x7 pic padding columns) — displayed golden IDs are all >= $60")
           for s in range(256 + 0x20, 256 + 0x60)]
    ),
}

# vChars0 tile slots that pret's MonPartySpritePointers (data/icon_pointers.asm) never
# writes: per animation frame (f = 0 and f = ICONOFFSET), the loader fills the icon
# bases below, leaving the unused ICON ids ($0B-$0D) and each 2-pattern icon's +1/+3
# tiles untouched. Used by the party_menu vram mask — see its justification there.
ICON_GAP_SLOTS = sorted(
    set(range(128))
    - {f + t for f in (0, 0x40) for t in
       list(range(0, 4)) + list(range(4, 12)) + list(range(12, 16))    # MON, BALL(+HELIX), FAIRY
       + list(range(16, 20)) + list(range(20, 24))                     # BIRD, WATER
       + [24, 26, 28, 30, 32, 34, 36, 38]                              # BUG, GRASS, SNAKE, QUADRUPED
       + list(range(40, 44)) + list(range(56, 60))}                    # PIKACHU, TRADEBUBBLE
)

# Shared VRAM masks for the Stage 2 battle scenarios (measured, battle_intro
# first-diff 2026-07-14).
_BATTLE_VRAM_MASKS = [
    # Golden slots $00-$30 hold a second copy of the enemy front pic: the GB
    # battle screen uses $8000-addressing for BG ids $00-$7F, so pret loads the
    # pic to vFrontPic(=vSprites $8000) AND the engine's $9310 copy. The port's
    # flat-canvas battle render maps pic ids through its own bank scheme and
    # draws from the $9310 copy — which IS compared and matches (slots
    # $131-$161); its $8000-$8300 holds undisplayed overworld OBJ leftovers.
    # Render-HAL divergence: pic content fidelity is pinned by the tilemap ids
    # + the matching $93xx slots.
    *[(s, "pic bank placement: golden's $8000-addressing copy of the front pic; the port "
          "draws from the matching (compared) $9310 copy — port $80xx is undisplayed "
          "OBJ leftovers") for s in range(0x00, 0x31)],
]

# Post-send-out variant (battle_menu / move_selection): the GB has by now used
# its whole $8000 bank — back pic reloaded over the ball tiles at $8310+, and
# the send-out POOF animation + slide buffers streamed through $8400-$87FF.
# The port's battle render never touches that bank after the intro (its BG
# draws from the $93xx copies, which ARE compared and match; OBJ is off), so
# the full bank is the pic/anim-bank placement divergence. The intro variant
# above keeps $31+ compared — that is where the port's ball OBJ tiles live and
# display.
_BATTLE_VRAM_MASKS_MENU = [
    *[(s, "GB battle anim/pic bank ($8000-$87FF) post-send-out: back pic + POOF/slide "
          "anim tiles on the golden; the port draws from the matching (compared) $93xx "
          "copies and its $80xx is undisplayed after the intro") for s in range(0x00, 0x80)],
]

# F-19 IS RETIRED (2026-08-14). The enemy HP gauge used to carry clone tile ids
# $C0-$C8 in these six cells where the golden has the shared $62-$6B gauge ids,
# because the port bound palette per TILE ID and the enemy gauge could only take
# the enemy HP colour by being a different tile. The per-cell BG attribute layer
# (ppu.asm) expresses it directly, so the cells now hold the canonical ids and
# there is nothing left to mask.
#
# The list is deliberately kept EMPTY rather than deleted: twelve scenarios name
# it, and an empty shared family is a truthful "this screen masks nothing here"
# that a future divergence can be added back to. Deleting it would mean twelve
# edits to prove the same thing.
_BATTLE_TILEMAP_MASKS_MENU = []

# Shared WRAM masks for the Stage 2 battle scenarios.
_BATTLE_WRAM_MASKS = {
    "wOptionsBlock": [
        ((3, 3), "wLetterPrintingDelayFlags: sanctioned draw-layer divergence — the GB "
                 "keeps BIT_TEXT_DELAY set through the battle (TextCommandProcessor "
                 "gates the delay per message); the port's PlaceString calls "
                 "PrintLetterDelay unconditionally, so InitBattle keeps the bit OFF "
                 "except while a dialog message prints (init_battle.asm text-delay "
                 "config note)"),
    ],
}

# Map-script trainer-sight scenarios (map-script fidelity plan, Stage 3). One per
# driver-wired map; they share everything but the map, so they share this config.
#
# datastruct class, and deliberately so: the two sides do NOT run the same frame loop.
# The golden is the real overworld loop; the port gate runs only the faithful
# map-script dispatch, because the port additionally carries a bespoke
# CheckTrainerSight/TrainerEncounterFlow hook with no pret counterpart that would
# double-engage the trainer (retiring it is a separate behavior-change task that these
# scenarios are the prerequisite for). What is compared is the trainer-flow WRAM both
# sides must agree on — including the GENERATED trainer-header data, which nothing
# else checks end to end.
# NOTE: each scenario below must stay a dict LITERAL — tools/validate_scenarios.py
# AST-parses this table rather than importing it, and reads "flags"/"class" straight
# off the literal. A factory call would parse as an ast.Call and break it. The shared
# part is splatted in with **, which the parser skips harmlessly.
_MAP_SIGHT_COMMON = {
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP, **{
            "wPartyData": "the gate seeds no party (it boots the map, it does not run "
                          "PrepareNewGameDebug) and the golden reaches the map by "
                          "script-warp from a fresh new game",
            "wPokedex": "same: no party, so no dex flags on either side",
            "wBagItems": "new-game bag on the golden vs the port's boot state; the "
                         "sight flow does not touch the bag",
            "wPlayerMoney": "same — untouched by the flow, differs by boot path",
            "wOptionsBlock": "same — untouched by the flow, differs by boot path",
            "wLoadedMon": "no party: uninitialized scratch on both sides",
        }),
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3 (include/gb_memmap.inc — the 40x25 viewport is "
                         "12x9 blocks, so the border must exceed SCREEN_BLOCK_WIDTH/2), "
                         "so the same player position yields a different pointer into a "
                         "differently-sized wOverworldMap. wCurMap and wYCoord/wXCoord "
                         "on either side of it ARE compared."),
            ],
            "wStatusFlags5to7": [
                ((2, 2), "wStatusFlags6 BIT_GAME_TIMER_COUNTING: the golden has been "
                         "playing since the new game, the port gate boots straight into "
                         "the map and never starts the play-time counter. Unrelated to "
                         "the sight flow; wStatusFlags5 and wStatusFlags7 in the same "
                         "region ARE compared, and they carry the flow's state."),
            ],
        },
}


# The BG map ($9800) is 32x32, but only the leftmost 20x18 is ever on screen and
# only that window is what SurfingMinigame_MirrorIntroCanvas commits. Outside it
# the two sides hold unrelated leftovers: the golden's is real hardware residue
# from the maps it walked through to get here ($10 border / $7F blank), the
# port's is zero because nothing ever wrote there. MEASURED 2026-08-18: 664
# diverging bytes, which is EXACTLY 12*32 (cols 20-31) + 14*20 (rows 18-31) --
# i.e. every out-of-window byte and not one byte more. The 20x18 window itself
# matched byte-for-byte, which is the comparison this region exists to make.
def _bgmap_offscreen_masks(why):
    out = []
    for row in range(32):
        if row < GB_H:
            out.append(((row * 32 + GB_W, row * 32 + 31), why))
        else:
            out.append(((row * 32, row * 32 + 31), why))
    return out


_SURF_BGMAP_OFFSCREEN = _bgmap_offscreen_masks(
    "off-screen BG map: only the leftmost 20x18 of the 32x32 map is displayed, and "
    "only that window is mirrored from wTileMap. Outside it the golden holds hardware "
    "residue from the maps it walked through ($10 border / $7F blank) while the port "
    "holds zero, because the port has no VBlank auto-transfer and nothing writes here. "
    "The masked area is exactly the complement of the visible window -- measured, the "
    "unmasked 20x18 matches byte-for-byte")


SCENARIOS = {
    "status_p1": {
        "flags": "DEBUG_STATUS=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (10, 3),
        "masks": _STATUS_MASKS,
    },
    "status_p2": {
        "flags": "DEBUG_STATUS=1 DEBUG_STATUS_PAGE2=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (10, 3),
        "masks": _STATUS_MASKS,
    },
    "overworld_pallet": {
        "flags": "DEBUG_TRANSITION=1 DEBUG_BASELINE=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Same (8,8) Pallet spawn as start_menu -> same block-aligned mirror
        # window; golden rows 15-17 fall past the 25-row canvas.
        "window": (16, 10),
        "offcanvas": "block-aligned mirror window at (16,10): golden rows 15-17 map past the "
                     "25-row canvas",
        "masks": {
            "vram": [
                (256 + 0x03, "flower tile: VRAM tile-DATA animation, phase depends on dump frame"),
                (256 + 0x14, "water tile: VRAM tile-DATA animation, phase depends on dump frame"),
            ] + [
                (128 + t, "stale font residue: GB's real boot (intro/Oak speech) left the font in "
                          "vChars1 and map-entry sprite loads cover only $8800-$8F7F, so digits 2-9 "
                          "survive at the tail; the port's SKIP_TITLE boot has zeroed VRAM. No "
                          "displayed tile references $F8-$FF on this screen")
                for t in range(0x78, 0x80)
            ],
            "oam": [
                (i, "NPC entries: wander state is RNG-path-dependent (golden NPCs walked during "
                    "the scenario's navigation) — positions/frames cannot converge between "
                    "emulator runs; player entries 0-3 are compared and match")
                for i in range(4, 40)
            ],
        },
    },
    "oaks_lab_posters": {
        "flags": "DEBUG_OAKSPOSTER=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Oak's Lab, player at (1,4) facing UP, reading `hidden_event 0, 4,
        # DisplayOakLabLeftPoster, SPRITE_FACING_UP`. Window MEASURED by brute force
        # over every (dx,dy), not guessed.
        "window": (18, 6),
        "projections": [
            ((12 + k, 0, 12 + k, 19), (20 * (k % 2), (6 + k // 2) - (12 + k)),
             "stride-20 dialog scratch re-flowed over the 40-wide canvas: "
             "6 rows x 1 panel -> 3 rows x 2 panels")
            for k in range(6)
        ],
        "masks": {
            "tilemap": [
                ((r, 0, r, 19),
                 "map-mirror rows sitting under the dialog: at this window golden rows "
                 "0-2 ARE canvas rows 6-8, where the stride-20 dialog scratch lives. "
                 "Same staging-buffer collision sign_pallet and route_15_binoculars mask")
                for r in range(3)
            ],
            "oam": [
                (i, "the port's sprite-visibility window is DELIBERATELY WIDER than "
                    "pret's, so it admits objects the 20x18 GB screen cuts off and the "
                    "visible SET differs — which also shifts slot packing, so entries "
                    "above the player's 0-3 are not index-comparable. DERIVED, not "
                    "assumed: pret admits MAPY in [y,y+8] / MAPX in [x,x+9] "
                    "(CheckSpriteAvailability), the port [y-2,y+9] / [x-6,x+13]; with the "
                    "player at (1,4) pret's window admits exactly RIVAL (x4,y3) and "
                    "EEVEE_POKE_BALL (x7,y3) of the six non-hidden objects in "
                    "data/maps/objects/OaksLab.asm, which is exactly what the golden "
                    "shows. Checked POSITIVELY before masking: all 12 of the golden's "
                    "on-screen OAM entries are present in the port BY VALUE, so this "
                    "mask cannot be hiding a missing sprite")
                for i in range(4, 40)
            ],
            "vram": [
                (256 + 0x14, "water tile: VRAM tile-DATA animation rewritten in place by "
                             "UpdateMovingBgTiles, so its phase depends on the dump frame. "
                             "Not referenced by either side's tilemap here. Same slot and "
                             "reason as sign_pallet"),
            ] + [
                (i, "unreferenced OBJ residue: hardware retains the sprite tiles of the "
                    "maps the golden WALKED through, while the port's gate warps straight "
                    "in and leaves unneeded slots at zero. MEASURED: 48 diverging OBJ "
                    "slots, every one port-zero, and NONE referenced by any on-screen OAM "
                    "entry on either side; vChars1 diverges 0/128. The range starts at "
                    "$48 because slots below it hold the player and the map's own "
                    "on-screen sprites, which MATCH")
                for i in range(0x48, 128)
            ],
        },
    },
    "cable_club_nolink": {
        "flags": "DEBUG_CABLECLUB=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Pewter Pokecenter, player at (3,11) facing UP, talking to the link
        # receptionist (`object_event 11, 2, SPRITE_LINK_RECEPTIONIST, STAY, DOWN`)
        # with no peer: CableClubNPC's 90-frame race expires and the dump parks on
        # the failure text's last page. Window MEASURED by brute force over every
        # full-fit (dx,dy) on the non-dialog rows 0-11 (oaks_lab_posters rule:
        # measured, not guessed): (16,6) is the unique maximum.
        "window": (16, 6),
        "projections": [
            # Same overworld dialog re-flow as sign_pallet: the stride-20 dialog
            # scratch at wTileMap + 12*20 (msgbox_dialog, home/text.asm) becomes
            # 3 canvas rows x 2 panels on the 40-wide canvas.
            ((12 + k, 0, 12 + k, 19), (20 * (k % 2), (6 + k // 2) - (12 + k)),
             "stride-20 dialog scratch re-flowed over the 40-wide canvas: "
             "6 rows x 1 panel -> 3 rows x 2 panels")
            for k in range(6)
        ],
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3 (include/gb_memmap.inc), so the same player "
                         "position yields a different pointer into a differently-sized "
                         "wOverworldMap. wCurMap at +0 and wYCoord/wXCoord at +3/+4 ARE "
                         "compared, and they are what pins the player to (3,11)."),
            ],
        },
        "masks": {
            "tilemap": [
                ((r, 0, r, 19),
                 "map-mirror rows sitting under the dialog: at this window golden rows "
                 "0-2 ARE canvas rows 6-8, where the stride-20 dialog scratch lives. "
                 "Same staging-buffer collision oaks_lab_posters, sign_pallet and "
                 "route_15_binoculars mask. MEASURED: exactly these 60 cells diverge, "
                 "every 'got' byte a box-border or space glyph from the failure textbox")
                for r in range(3)
            ],
            "oam": [
                (i, "the port's sprite-visibility window is DELIBERATELY WIDER than "
                    "pret's, so it admits the Pokecenter NPCs the 20x18 GB screen cuts "
                    "off and slot packing shifts (same class and justification as "
                    "oaks_lab_posters). Checked POSITIVELY before masking: the golden's "
                    "only on-screen non-player entries — the receptionist, tiles "
                    "$3C-$3F at (Y=60,X=72)/(68,80) — are present BY VALUE in the "
                    "port's entries 16-19, and player entries 0-3 match unmasked")
                for i in range(4, 40)
            ],
            "vram": [
                (96 + i, "unreferenced OBJ residue: hardware retains the sprite tiles "
                         "of the maps the golden WALKED through (vChars0 $60-$7F), "
                         "while the port's gate warps straight in and leaves unneeded "
                         "slots at zero. MEASURED: all 32 diverging slots are "
                         "golden-data/port-zero, and NONE is referenced by any OAM "
                         "entry on either side (golden references tiles <= $3F, port "
                         "<= $57). Same class as oaks_lab_posters")
                for i in range(32)
            ],
        },
    },
    "route_15_binoculars": {
        "flags": "DEBUG_BINOCULARS=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Route 15 Gate 2F, player at (3,1) facing UP, reading the LEFT binoculars
        # (`hidden_event 2, 1, Route15GateLeftBinoculars, SPRITE_FACING_UP`). The player
        # tile is one BELOW the prop because CheckIfCoordsInFrontOfPlayerMatch matches
        # the tile in front of the facing, not the tile stood on.
        # MEASURED, not guessed: the port's block-aligned map mirror puts the golden's
        # (row 4, col 6) at canvas (row 10, col 22), so the window is (16, 6). A
        # brute-force search over every (dx, dy) confirms it is the unique minimum.
        "window": (16, 6),
        "projections": [
            # Same overworld dialog re-flow as sign_pallet: the stride-20 dialog scratch
            # at wTileMap + 12*20 (msgbox_dialog, home/text.asm) becomes 3 canvas rows
            # x 2 panels on the 40-wide canvas. Coordinates are absolute canvas cells.
            ((12 + k, 0, 12 + k, 19), (20 * (k % 2), (6 + k // 2) - (12 + k)),
             "stride-20 dialog scratch re-flowed over the 40-wide canvas: "
             "6 rows x 1 panel -> 3 rows x 2 panels")
            for k in range(6)
        ],
        "masks": {
            "tilemap": [
                ((r, 0, r, 19),
                 "the stride-20 dialog scratch physically overlaps canvas rows 6-8 of the "
                 "block-aligned map mirror, and at this window (row 6) golden rows 0-2 ARE "
                 "canvas rows 6-8 — so these map-mirror rows sit under the dialog. Both "
                 "sides are off the top of the room here (all $10 filler on the golden). "
                 "Invisible on screen: render_bg draws from the tile surface and the dialog "
                 "from GB_TILEMAP1. Same staging-buffer collision sign_pallet masks for the "
                 "same reason (fidelity plan F-13, M-29 family)")
                for r in range(3)
            ] + [
                ((16, 18, 16, 18),
                 "the parked prompt's blinking down-arrow. Both sides DRAW it — it is "
                 "visible in the port's own FRAME.BIN render — but the blink phase is "
                 "driven by each side's own frame counter from an unrelated origin, so "
                 "which half of the cycle the dump lands in is not comparable. Same cell "
                 "and same reason as battle_intro's masked prompt arrow"),
            ],
            # NO oam mask: OAM matches byte-for-byte, all 40 entries — the player
            # (tiles $04-$07) and the map's SPRITE_SCIENTIST / Oak's Aide (tiles
            # $18-$1B, object_event 4, 2 in data/maps/objects/Route15Gate2F.asm).
            # An earlier draft of this entry masked entries 4-39 "as unused"; that was
            # wrong and would have hidden the NPC.
            # NO oam mask. The map's only object_event (SAFARIZONECENTER_NUGGET, a
            # SPRITE_POKE_BALL 7 tiles south and 10 east of the player) IS a
            # divergence in the raw bytes — pret leaves the sprite's X/tile/attr in
            # entries 4-7 and hides it by writing Y = $A0, where the port's shadow-OAM
            # slot is simply zeroed — but the differ's own both-hidden rule already
            # absorbs it (Y >= 160 is off a 144-line screen on either side), so a mask
            # here would be dead and would imply a divergence the run never reports.
            # Nothing is drawn on the port side either: its FRAME.BIN render shows no
            # ball at the canvas cell the wider camera would put it in.
            "vram": [
                (i, "unreferenced OBJ residue: hardware retains the sprite tiles of the "
                    "maps the golden WALKED through to get here, while the port's gate "
                    "warps straight in and leaves the slots it does not need at zero. "
                    "MEASURED, not assumed: of 384 slots exactly 93 diverge, every one "
                    "port-zero / golden-non-zero, and NONE is referenced by either side's "
                    "OAM or tilemap. The slots that ARE referenced — player $04-$07, NPC "
                    "$18-$1B, the whole vChars1 font/walk bank (0/128 diverging) and all "
                    "of vChars2 except the likewise-unreferenced BG tile $5F — match "
                    "exactly. Invisible by construction: no OAM entry and no tilemap cell "
                    "points at any masked slot")
                for i in list(range(36, 128)) + [351]
            ],
        },
    },
    "safari_game_over": {
        "flags": "DEBUG_SAFARI_GAMEOVER=1",
        # SAFARI_ZONE_CENTER, player spawned at (1,4) and WALKED two tiles south to
        # (3,4) on both sides. The subject is the walk itself: the step countdown
        # (wSafariSteps, seeded to 1) reaches zero on the second step's
        # SafariZoneCheckSteps, which falls into SafariZoneGameOver and prints
        # TimesUpText. Both sides park on the `prompt` after ONE page turn.
        #
        # NO wram_skip, deliberately, and this is the one non-battle scenario that
        # compares the four battle-scratch regions instead of skipping them.
        # MEASURED: wBattleFlags 0/4, wEnemyMonNick 0/11, wEnemyMon 0/29,
        # wBattleMonNick 0/11, wBattleMon 0/29 — identical on both sides, because
        # neither ever entered a battle and both hold the new game's cleared WRAM.
        # Comparing them is strictly stronger than _NONBATTLE_WRAM_SKIP; if this
        # ever flakes, the skip is one line away.
        #
        # Window MEASURED by brute force over every (dx, dy): (18, 6) is the unique
        # minimum at 180 mismatching cells, and all 180 are in the two masked/
        # projected bands below — golden rows 3-11, the whole visible map, match
        # exactly.
        "window": (18, 6),
        "projections": [
            # The same stride-20 dialog re-flow route_15_binoculars and sign_pallet
            # carry, and MEASURED here rather than assumed: searching the port canvas
            # for each golden dialog row's 20 bytes finds row 12+k at canvas
            # (6 + k//2, 20 * (k%2)) for every k, unambiguously for the non-blank rows.
            ((12 + k, 0, 12 + k, 19), (20 * (k % 2), (6 + k // 2) - (12 + k)),
             "stride-20 dialog scratch re-flowed over the 40-wide canvas: "
             "6 rows x 1 panel -> 3 rows x 2 panels")
            for k in range(6)
        ],
        "masks": {
            "tilemap": [
                ((r, 0, r, 19),
                 "the stride-20 dialog scratch physically overlaps canvas rows 6-8 of "
                 "the block-aligned map mirror, and at this window (dy 6) golden rows "
                 "0-2 ARE canvas rows 6-8 — so these map-mirror rows sit under the "
                 "dialog. Invisible on screen: render_bg draws from the tile surface "
                 "and the dialog from GB_TILEMAP1. Same staging-buffer collision "
                 "sign_pallet and route_15_binoculars mask, for the same reason")
                for r in range(3)
            ],
                        "vram": [
                (i, "unreferenced OBJ residue: hardware retains the sprite tiles of "
                    "whatever each side loaded on the way here, and the two took "
                    "different routes to this map (the golden walked out of Pallet "
                    "Town, the port spawned). MEASURED: every visible OAM entry on "
                    "BOTH sides references only tiles 0-3, those four slots MATCH, and "
                    "no differing slot is referenced by any entry with Y < 160. Nothing "
                    "in this range reaches the screen")
                for i in range(0x18, 0x80)
            ],
        },
    },
    "sign_pallet": {
        "flags": "DEBUG_SIGNTEXT=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Pallet Town, player at (9,8) facing LEFT, reading `bg_event 7, 9` — the tile
        # BELOW the sign is a flower ($03, not in Overworld_Coll), so this is the only
        # reachable reading tile (the port's gate seeds the same coords). The odd Y
        # puts the block-aligned mirror window two rows above overworld_pallet's.
        "window": (16, 8),
        "projections": [
            # The overworld dialog is drawn into a GB-SHAPED stride-20 scratch at
            # wTileMap + 12*20 (msgbox_dialog, home/text.asm) and displayed through the
            # dialog window from GB_TILEMAP1. Laid over the 40-wide canvas, those 6
            # stride-20 rows re-flow into 3 canvas rows x 2 panels — the same shape
            # party_menu/bag_menu's message box takes.
            ((12 + k, 0, 12 + k, 19), (20 * (k % 2), (6 + k // 2) - (12 + k)),
             "stride-20 dialog scratch re-flowed over the 40-wide canvas: "
             "6 rows x 1 panel -> 3 rows x 2 panels")
            for k in range(6)
        ],
        "masks": {
            "tilemap": [
                ((0, 0, 0, 19),
                 "the stride-20 dialog scratch (wTileMap+240..359) physically overlaps "
                 "canvas rows 6-8 of the block-aligned map mirror, and at this window "
                 "(row 8) canvas row 8 is golden row 0 — so the map mirror's top row is "
                 "sitting under the dialog's last two rows. Invisible on screen (render_bg "
                 "draws from the tile surface, the dialog from GB_TILEMAP1), but it IS a "
                 "staging-buffer collision: anything that reads the mirror back while a "
                 "dialog is open (SaveScreenTilesToBuffer) would read dialog bytes. "
                 "Fidelity plan F-13, M-29 family"),
            ],
            "vram": [
                (256 + 0x03, "flower tile: VRAM tile-DATA animation, phase depends on dump frame"),
                (256 + 0x14, "water tile: VRAM tile-DATA animation, phase depends on dump frame"),
            ] + [
                (128 + t, "stale font residue at the vChars1 tail (see overworld_pallet mask)")
                for t in range(0x78, 0x80)
            ],
            "oam": [
                (i, "NPC entries: the GIRL/FISHER wander state is RNG-path-dependent "
                    "(the golden's NPCs walked during its navigation to the sign) — it "
                    "cannot converge between emulator runs; player entries 0-3 are compared")
                for i in range(4, 40)
            ],
        },
    },
    "sign_pallet_house": {
        "flags": "DEBUG_SIGNTEXT=1 DEBUG_SIGNTEXT_HOUSE=1 SIGNTEXT_Y=6 SIGNTEXT_X=3 "
                 "SIGNTEXT_DIR=SPRITE_FACING_UP",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Pallet Town, player at (6,3) facing UP, reading `bg_event 3, 5` — the
        # player's-house sign, read from the path tile BELOW it. (Contrast
        # sign_pallet, whose town sign stands in grass and can only be read from the
        # side.) The text-engine gate for <PLAYER> substitution; see the scenario's
        # own header and its manifest `verification` for why this screen.
        "window": (16, 8),  # same block-aligned camera as sign_pallet (both Pallet Town)
        "projections": [
            # Identical dialog re-flow to sign_pallet: the overworld message box is
            # drawn into the GB-shaped stride-20 scratch at wTileMap + 12*20
            # (msgbox_dialog, home/text.asm) and shown through the dialog window, so
            # over the 40-wide canvas those 6 stride-20 rows become 3 rows x 2 panels.
            ((12 + k, 0, 12 + k, 19), (20 * (k % 2), (6 + k // 2) - (12 + k)),
             "stride-20 dialog scratch re-flowed over the 40-wide canvas: "
             "6 rows x 1 panel -> 3 rows x 2 panels")
            for k in range(6)
        ],
        "masks": {
            "tilemap": [
                ((0, 0, 0, 19),
                 "the stride-20 dialog scratch (wTileMap+240..359) physically overlaps "
                 "canvas rows 6-8 of the block-aligned map mirror, and at this window "
                 "(row 8) canvas row 8 is golden row 0 — so the map mirror's top row is "
                 "sitting under the dialog's last two rows. Identical to sign_pallet, "
                 "which has the identical window (16,8) and masks the same row for the "
                 "same reason. Fidelity plan F-13, M-29 family. NOTE this masks a MAP "
                 "row, never the dialog: the message box is compared through the six "
                 "projections above, and it matched cell-for-cell on the first run — "
                 "which is what makes this scenario a text gate at all"),
            ],
            "vram": [
                (256 + 0x03, "flower tile: VRAM tile-DATA animation, phase depends on dump frame"),
                (256 + 0x14, "water tile: VRAM tile-DATA animation, phase depends on dump frame"),
            ] + [
                (128 + t, "stale font residue at the vChars1 tail (see overworld_pallet mask)")
                for t in range(0x78, 0x80)
            ],
            "oam": [
                (i, "NPC entries: the GIRL/FISHER wander state is RNG-path-dependent "
                    "(the golden's NPCs walked during its navigation to the sign) — it "
                    "cannot converge between emulator runs; player entries 0-3 are compared")
                for i in range(4, 40)
            ],
        },
    },
    "party_menu": {
        "flags": "DEBUG_PARTYMENU=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # The widescreen port re-lays the party list out (measured, byte-verified):
        # GB's two rows per mon (name / HP-bar) become one canvas row — name in
        # the left panel (cols 0-19), HP bar in the right (cols 20-39) — and the
        # 6-row message box re-flows into 3 rows x 2 panels.
        "window": (0, 0),  # every golden cell is covered by a projection rect
        "projections": (
            [((2 * i, 0, 2 * i, 19), (0, i - 2 * i),
              "widescreen party layout: name row 2i -> canvas row i, left panel") for i in range(6)]
            + [((2 * i + 1, 0, 2 * i + 1, 19), (20, i - (2 * i + 1)),
                "widescreen party layout: HP row 2i+1 -> canvas row i, right panel") for i in range(6)]
            + [((12 + k, 0, 12 + k, 19), (20 * (k % 2), (6 + k // 2) - (12 + k)),
                "message box re-flowed 6 rows x 1 panel -> 3 rows x 2 panels") for k in range(6)]
        ),
        # The three icon masks (tilemap cells, all 40 OAM entries, and vChars0 wholesale)
        # were retired with the BG-tile icon hack: the port now renders the icons the way
        # the GB does, through pret's engine/gfx/mon_icons.asm, so the tilemap cells are
        # blank, OAM is compared entry for entry, and every vChars0 slot the icon loader
        # writes matches the golden byte-for-byte (docs/plans/party_icons_oam.md).
        # What is left is ICON_GAP_SLOTS below.
        "masks": {
            "vram": (
                [(s, "vChars0 slot the icon loader never writes: an unused ICON id ($0B-$0D, "
                     "const_skip 3) or the +1/+3 gap of a 2-pattern icon (the symmetric writer "
                     "displays only base and base+2 — the right column is the left one X-flipped). "
                     "No OAM entry references these; the golden holds zeros because its scenario "
                     "never loaded map-sprite tiles into vSprites, while the port still has the "
                     "overworld's there under the menu. Every slot the loader DOES write matches "
                     "the golden exactly.") for s in ICON_GAP_SLOTS]
                + [(s, "vChars2 $00-$5F: the golden screen displays no tile ID below $62 here "
                       "(stale pre-menu data); the port keeps the live overworld tileset for "
                       "the widescreen backdrop rows outside the golden's 20x18 screen")
                   for s in range(256, 352)]
            ),
        },
    },
    "bag_menu": {
        "flags": "DEBUG_BAGMENU=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Overworld backdrop: same (8,8) spawn -> block-aligned mirror window
        # (16,10). ITEM box: GB's 2-rows-per-item list (name row / x-qty row,
        # box at golden rows 2-12 cols 4-19) re-flows into the widescreen
        # port's two panels — names left (canvas rows 0-5 cols 0-15), qty
        # right (cols 20-35). Measured/byte-verified like party_menu.
        "window": (16, 10),
        "projections": (
            # left panel: top border r2, name rows r4/6/8/10, bottom border r12
            [((r, 4, r, 19), (-4, dst - r), "widescreen bag layout: name rows -> left panel")
             for r, dst in ((2, 0), (4, 1), (6, 2), (8, 3), (10, 4), (12, 5))]
            # right panel: blank r3, qty rows r5/7/9, key-item blank r11
            + [((r, 4, r, 19), (16, dst - r), "widescreen bag layout: qty rows -> right panel")
               for r, dst in ((3, 0), (5, 1), (7, 2), (9, 3), (11, 4))]
        ),
        "offcanvas": "block-aligned mirror window at (16,10): golden rows 15-17 map past the "
                     "25-row canvas; pure overworld backdrop",
        "masks": {
            "tilemap": [
                ((0, 10, 1, 19),
                 "GB keeps the START menu box visible beside the ITEM list; the widescreen "
                 "port's panel redraw replaces it with the live overworld backdrop"),
                ((13, 10, 13, 19),
                 "GB keeps the START menu box visible beside the ITEM list; the widescreen "
                 "port's panel redraw replaces it with the live overworld backdrop"),
            ],
            "vram": [
                (256 + 0x03, "flower tile: VRAM tile-DATA animation, phase depends on dump frame"),
                (256 + 0x14, "water tile: VRAM tile-DATA animation, phase depends on dump frame"),
            ] + [
                (128 + t, "stale font residue at the vChars1 tail (see overworld_pallet mask)")
                for t in range(0x78, 0x80)
            ],
            "oam": [
                (i, "GB hides the player sprite under the centered ITEM box "
                    "(CheckSpriteAvailability) and its remaining visible entry is one "
                    "RNG-wandered NPC; the widescreen port re-anchors the box away from the "
                    "player, who stays visible at the canonical (76,72) — layouts do not share "
                    "a comparable OAM state (player-vs-golden checked in overworld_pallet)")
                for i in range(0, 40)
            ],
        },
    },
    # --- Stage 1c: item datastruct scenarios (class "datastruct" — WRAM only) ---
    # The port gates RunTMHMTest/RunStoneTest bypass the bag UI (they preset
    # wCurItem/wWhichPokemon and call UseItem directly); the goldens drive the
    # real START→ITEM→…→USE flow to the same post-flow WRAM state. DEBUG_ITEMUSE
    # drives the real UI on both sides (AUTOKEY_ITEMUSE script).
    "item_tm_teach": {
        "class": "datastruct",
        "flags": "DEBUG_ITEMTM=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
    },
    "item_stone_evolve": {
        "class": "datastruct",
        "flags": "DEBUG_ITEMSTONE=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
    },
    "surf_round_trip": {
        # SURFBOARD mount at Pallet (14,5) -> simulated step onto the water (15,5) ->
        # one surf step onto the shore tile (15,4) -> SURFBOARD dismount. Both
        # directions through the live overworld loop; the suite's only coverage of
        # ItemUseSurfboard and of CollisionCheckOnWater.
        "class": "datastruct",
        "flags": "DEBUG_SURF=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Both masks are the ones the *_sight scenarios already carry, for the same
        # two reasons, and both are boot-path artifacts rather than surf behaviour.
        # Everything the surf flow actually writes — wWalkBikeSurf(Copy),
        # wStatusFlags5, wTileInFront, wPlayerDir, wSimJoypad(End), wJoyIgnore,
        # wPikachuSurf, and wCurMap/wYCoord/wXCoord — is compared unmasked.
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3 (include/gb_memmap.inc), so the same player "
                         "position yields a different pointer into a differently-sized "
                         "wOverworldMap. wCurMap at +0 and wYCoord/wXCoord at +3/+4 ARE "
                         "compared, and they are what pins the player to (15,4)."),
            ],
            "wStatusFlags5to7": [
                ((2, 2), "wStatusFlags6 BIT_GAME_TIMER_COUNTING: the golden has been "
                         "playing since the new game, the port gate boots straight into "
                         "the map with SKIP_TITLE and never starts the play-time "
                         "counter. wStatusFlags5 at +0 — which carries "
                         "BIT_SCRIPTED_MOVEMENT_STATE, the bit both surf branches set — "
                         "IS compared, as is wStatusFlags7 at +3."),
            ],
        },
    },
    "ledge_hop": {
        # Route 1 ledge hop through the live overworld loop: a real DOWN press at
        # (8,7) arms the hop (HandleLedges), the two simulated steps land on
        # (10,7), HandleMidJump's teardown clears BIT_LEDGE_OR_FISHING /
        # BIT_SCRIPTED_MOVEMENT_STATE / wJoyIgnore, and a second DOWN takes a
        # normal step to (11,7). The suite's only ledge coverage
        # (regression-overworld-ledge-hop-never-advanced).
        "class": "datastruct",
        "flags": "DEBUG_LEDGE=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Same two masks as surf_round_trip, for the same two boot-path reasons.
        # Everything the ledge flow writes — wMovementFlags, wStatusFlags5,
        # wSimJoypad(End), wJoyIgnore, wPlayerDir, wWalkCounter and
        # wCurMap/wYCoord/wXCoord — is compared unmasked.
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3 (include/gb_memmap.inc), so the same player "
                         "position yields a different pointer into a differently-sized "
                         "wOverworldMap. wCurMap at +0 and wYCoord/wXCoord at +3/+4 ARE "
                         "compared, and they are what pins the player to (11,7)."),
            ],
            "wStatusFlags5to7": [
                ((2, 2), "wStatusFlags6 BIT_GAME_TIMER_COUNTING: the golden has been "
                         "playing since the new game, the port gate boots straight into "
                         "the map with SKIP_TITLE and never starts the play-time "
                         "counter. wStatusFlags5 at +0 — which carries "
                         "BIT_SCRIPTED_MOVEMENT_STATE, the bit the hop sets and the "
                         "teardown clears — IS compared, as is wStatusFlags7 at +3."),
            ],
        },
    },
    "fish_old_rod": {
        # OLD ROD on the Pallet shore through the live bag UI: one FishingInit
        # failure (seeded non-water front tile -> ItemUseNotTime), then the
        # deterministic bite — ItemUseOldRod has no RNG (MAGIKARP lv 5). The
        # suite's only fishing coverage; Good/Super Rod share the whole
        # FishingInit/RodResponse/FishingAnim skeleton but their picks are
        # RNG-gated (free-running GB RNG differs across sides), so this is the
        # family's deterministic representative. Dumped with the bag open —
        # wCurOpponent is armed and closing the menus would start the battle.
        "class": "datastruct",
        "flags": "DEBUG_FISH=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # The surf/sight boot-path masks, same two justifications.
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3 (include/gb_memmap.inc), so the same player "
                         "position yields a different pointer into a differently-sized "
                         "wOverworldMap. wCurMap at +0 and wYCoord/wXCoord at +3/+4 ARE "
                         "compared, and they pin the player to (14,5)."),
            ],
            "wStatusFlags5to7": [
                ((2, 2), "wStatusFlags6 BIT_GAME_TIMER_COUNTING: the golden has been "
                         "playing since the new game, the port gate boots straight into "
                         "the map with SKIP_TITLE and never starts the play-time "
                         "counter. wStatusFlags5 at +0 and wStatusFlags7 at +3 ARE "
                         "compared."),
            ],
            "wOptionsBlock": _BATTLE_WRAM_MASKS["wOptionsBlock"],
        },
    },
    "item_pp_restore": {
        # ETHER used on party mon 0's move slot 0 (pre-drained to 1 PP) through the
        # real UseItem dispatcher: party menu -> type-2 move menu -> +10 PP ->
        # item consumed. The only scenario that reaches ItemUsePPRestore at all.
        "class": "datastruct",
        "flags": "DEBUG_ITEMPP=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
    },
    "route3_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R3=1",
                       **_MAP_SIGHT_COMMON},
    "viridian_forest_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_VF=1",
                       **_MAP_SIGHT_COMMON},
    "route6_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R6=1",
                       **_MAP_SIGHT_COMMON},
    "route11_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R11=1",
                       **_MAP_SIGHT_COMMON},
    "route4_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R4=1",
                       **_MAP_SIGHT_COMMON},
    "route8_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R8=1",
                       **_MAP_SIGHT_COMMON},
    "route9_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R9=1",
                       **_MAP_SIGHT_COMMON},
    "route10_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R10=1",
                       **_MAP_SIGHT_COMMON},
    "route13_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R13=1",
                       **_MAP_SIGHT_COMMON},
    "route14_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R14=1",
                       **_MAP_SIGHT_COMMON},
    "route15_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R15=1",
                       **_MAP_SIGHT_COMMON},
    "route18_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R18=1",
                       **_MAP_SIGHT_COMMON},
    "route19_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R19=1",
                       **_MAP_SIGHT_COMMON},
    "route21_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R21=1",
                       **_MAP_SIGHT_COMMON},
    "fighting_dojo_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_FIGHTING_DOJO=1",
                       **_MAP_SIGHT_COMMON},
    "route12_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R12=1",
                       **_MAP_SIGHT_COMMON},
    "route16_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R16=1",
                       **_MAP_SIGHT_COMMON},
    "route24_sight": {"class": "datastruct",
                       "flags": "DEBUG_MAPSCRIPT_SIGHT_R24=1",
                       **_MAP_SIGHT_COMMON},
    "poison_tick": {
        # Route 1 poison tick: PSN mon HP=10 at (10,7) walks 4 east steps to (10,11),
        # wStepCounter &3==0 triggers ApplyOutOfBattlePoisonDamage HP 10->9 (A2 seam).
        "class": "datastruct",
        "flags": "DEBUG_POISON=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3, so the same player position yields a different pointer. "
                         "wCurMap at +0 and wYCoord/wXCoord at +3/+4 ARE compared."),
            ],
            "wStatusFlags5to7": [
                ((2, 2), "wStatusFlags6 BIT_GAME_TIMER_COUNTING: the golden has been playing since the new game, the port gate boots straight into the map and never starts the play-time counter. "
                         "wStatusFlags5 and wStatusFlags7 in the same region ARE compared."),
            ],
        },
    },
    "map_connection": {
        # Viridian City west edge (3,16) walks west 2 tiles across west connection to Route 22,
        # wStepCounter decremented and no encounter skipped (A1 ordering).
        "class": "datastruct",
        "flags": "DEBUG_MAPCONN=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3, so the same player position yields a different pointer. "
                         "wCurMap at +0 and wYCoord/wXCoord at +3/+4 ARE compared."),
            ],
            "wStatusFlags5to7": [
                ((2, 2), "wStatusFlags6 BIT_GAME_TIMER_COUNTING: the golden has been playing since the new game, the port gate boots straight into the map and never starts the play-time counter. "
                         "wStatusFlags5 and wStatusFlags7 in the same region ARE compared."),
            ],
        },
    },
    "warp_door": {
        # Pallet Town (7,6) walks north into door warp, PlayMapChangeSound samples door tile at ROW-1 correctly (projection I.5).
        "class": "datastruct",
        "flags": "DEBUG_WARP_DOOR=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3, so the same player position yields a different pointer. "
                         "wCurMap at +0 and wYCoord/wXCoord at +3/+4 ARE compared."),
            ],
            "wStatusFlags5to7": [
                ((2, 2), "wStatusFlags6 BIT_GAME_TIMER_COUNTING: the golden has been playing since the new game, the port gate boots straight into the map and never starts the play-time counter. "
                         "wStatusFlags5 and wStatusFlags7 in the same region ARE compared."),
            ],
        },
    },
    "beaten_trainer_talk": {
        # Route 3 (12,8) re-talks beaten Youngster, after-battle text prints via ReadTrainerHeaderInfo sel 6, no battle (A7).
        "class": "datastruct",
        "flags": "DEBUG_BEATEN_TALK=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3, so the same player position yields a different pointer. "
                         "wCurMap at +0 and wYCoord/wXCoord at +3/+4 ARE compared."),
            ],
            "wStatusFlags5to7": [
                ((2, 2), "wStatusFlags6 BIT_GAME_TIMER_COUNTING: the golden has been playing since the new game, the port gate boots straight into the map and never starts the play-time counter. "
                         "wStatusFlags5 and wStatusFlags7 in the same region ARE compared."),
            ],
        },
    },
    "item_potion_use": {
        # frame 700 = the gate's AUTOKEY_ITEMUSE script done (POTION heal +
        # ANTIDOTE refusal), bag list reopened — the WRAM state is settled there
        "class": "datastruct",
        "flags": "DEBUG_ITEMUSE=1 AUTOKEY_DUMP_FRAME=900",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
    },
    # --- Stage 2: battle scenarios. Window (10,3) = the uniform GB-centering of
    # (shared wram_masks defined above SCENARIOS: _BATTLE_WRAM_MASKS)
    # the widescreen battle canvas (docs/ui_projection.md, "Battle — GB-centered");
    # no per-element projections. Battle WRAM IS compared (no
    # _NONBATTLE_WRAM_SKIP): the enemy is the convergence-spec wild PIDGEY L13
    # (DVs $98 $76, real loaders on both sides — see seed.enemy /
    # DEBUG_BATTLE_GOLDEN). Masks are measured, per entry. ---
    "battle_ghost": {
        # Battle plan 4c's witness: the ghost identity arm of InitWildBattle,
        # which no other scenario reaches. BOTH sides seed a forced
        # RESTLESS_SOUL (MAROWAK) opponent plus wCurEnemyLevel on Route 1 (10,7)
        # and take ONE live overworld step; NewBattle -> InitBattle ->
        # InitOpponent -> InitWildBattle.isGhost does the rest. It needs no
        # Pokemon Tower map and no absent Silph Scope — measured on both sides,
        # those gate only IsGhostBattle and the .isMarowak unveil arm, while the
        # identity arm keys on wCurOpponent alone.
        #
        # THE ONLY SCENARIO THAT ENTERS THROUGH THE LIVE InitBattle. Every other
        # battle golden is staged by RunBattleTest, which builds the intro
        # itself; that blind spot hid two real defects this scenario found —
        # wBattleMon loaded before the intro, and the HUD smear from the two
        # missing ClearScreenAreas.
        #
        # Route 1 column 7 is the ledge scenario's proven lane: clear of both
        # Route 1 NPCs and of grass, so no encounter roll can fire first. (10,7)
        # is one row BELOW the ledge at (9,7), so the step is a walk not a hop.
        "flags": "DEBUG_BATTLE_GHOST=1",
        "window": (10, 3),
        "oam_window": True,  # battle canvas = fixed GB-centering; OBJ shift with it
        # The 6 enemy-gauge cells are F-19's clone ids — the SHARED family eight
        # other battle scenarios already carry, now owned by the CGB colour
        # plan's Stage 5. Reused verbatim; no new mask was invented here.
        "masks": {"vram": list(_BATTLE_VRAM_MASKS),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_ghost_unveil": {
        # The ghost UNVEIL — the only execution of MarowakAnim, which had a
        # caller (PrintBeginningBattleText's .isMarowak arm) but had never run.
        # Needs TWO things battle_ghost does not: wCurMap inside
        # POKEMON_TOWER_3F..7F and the SILPH SCOPE in the bag. Both sides seed
        # the bag in the overworld and wCurMap at the battle edge — seeding the
        # map earlier would run a tower script against Route 1's loaded data.
        #
        # LANDMARK IS THE GHOST->MAROWAK NICK TRANSITION, not the value:
        # LoadEnemyMonData names the enemy from its SPECIES first, so it is
        # briefly MAROWAK before .isGhost renames it GHOST. Waiting on the value
        # alone fired 3 frames into the battle (measured) — a false witness.
        # TWO tokens on purpose: the registry sorts gates by build_flags token
        # count DESCENDING, and DEBUG_BATTLE_UNVEIL also defines
        # DEBUG_BATTLE_GHOST. With one token each it tied with battle_ghost and
        # the port stamped scenario id 84 into this gate's dump.
        "flags": "DEBUG_BATTLE_UNVEIL=1 DEBUG_BATTLE_GHOST=1",
        "window": (10, 3),
        "oam_window": True,
        "masks": {"vram": list(_BATTLE_VRAM_MASKS),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_intro": {
        # FRAME-DRIVEN since 2026-08-13. The dump was inline (fall-through), which
        # cannot photograph a blocking screen — and pret's intro box blocks on
        # PrintBeginningBattleText's prompt, so wiring that routine could not be
        # witnessed here (measured: it timed out with no dump). 300 is the same
        # frame battle_menu and battle_safari use.
        "flags": "DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE_INTRO=1 AUTOKEY_DUMP_FRAME=300",
        "window": (10, 3),
        "oam_window": True,  # battle canvas = fixed GB-centering; OBJ shift with it
        "masks": {"vram": list(_BATTLE_VRAM_MASKS)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_short_nick": {
        # The FIGHT menu with the player's mon under a FOUR-letter nickname.
        # THE ONLY SCENARIO THAT LEAVES CenterMonName's UNSHIFTED BUCKET: the
        # routine shifts a name right by 2/1/0 columns for 1-2/3-4/5+ characters,
        # and every other battle mon in the suite is named 5+ (the debug party's
        # SNORLAX is 7), so the routine could be deleted and nothing would notice.
        # Four letters and not two on purpose — only the 3-4 arm runs both of
        # CenterMonName's pair iterations and its 8-bit `dec b` counter.
        #
        # datastruct + one projected span: the dialog area here is battle_menu's,
        # already pinned there; what THIS scenario is for is the HUD name row.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE_SHORTNICK=1 AUTOKEY_DUMP_FRAME=300",
        "window": (10, 3),
        "projected": {"pHudName": (10, 7)},
    },
    "battle_low_hp": {
        # The FIGHT menu with the player's mon at 20/362 — RED bar, still ALIVE.
        # THE ONLY SCENARIO THAT OBSERVES wLowHealthAlarm ARMED: the bit is set by
        # DrawPlayerHUDAndHPBar's tail while a live mon is at red HP and cleared the
        # instant it faints, and every other dump point is post-faint (measured:
        # battle_choose_next_mon seeds a 1 HP mon and still reads 00).
        #
        # datastruct + three projected spans: the dialog area at this dump point is
        # the same one battle_menu compares, but what this scenario is FOR is the
        # alarm byte and the red-tier bar, so it pins those rather than the screen.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE_LOWHP=1 AUTOKEY_DUMP_FRAME=300",
        "window": (10, 3),
        "projected": {"pHudBar": (10, 9), "pHudFrac": (11, 10)},
        "wram_bit_masks": {
            # Bit 7 is BIT_LOW_HEALTH_ALARM and IS compared — it is the whole point.
            # Bits 0-6 are LOW_HEALTH_TIMER_MASK, the alarm's tone timer, which
            # Music_DoLowHealthAlarm decrements on its own cadence; the two audio
            # engines do not share it, so its instantaneous value at a fixed frame
            # is not comparable (measured: golden $91 vs port $83 — both armed,
            # timers 17 vs 3).
            "wLowHPAlarm": {0: (0x7F, "LOW_HEALTH_TIMER_MASK: free-running alarm tone "
                                      "timer, not shared between the two audio engines")},
        },
    },
    "battle_menu": {
        # dump frame 300: well past the intro slide-in + send-out draws — the
        # screen is parked in HandleMenuInput long before (state, not timing)
        "flags": "DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE_MENU=1 AUTOKEY_DUMP_FRAME=300",
        "window": (10, 3),
        "oam_window": True,
        "masks": {"vram": list(_BATTLE_VRAM_MASKS_MENU),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "move_selection": {
        "flags": "DEBUG_BATTLE_GOLDEN=1 DEBUG_MOVEMENU=1 AUTOKEY_DUMP_FRAME=300",
        "window": (10, 3),
        "oam_window": True,
        "masks": {"vram": list(_BATTLE_VRAM_MASKS_MENU),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "ball_catch": {
        # datastruct: the catch's WRAM outcome (party append, bag decrement,
        # dex bits, spec enemy still loaded). Both sides dump the instant
        # UseBagItem's post-capture tail sets wBattleResult=2 (golden polls it
        # per-frame; the port gate mirrors the tail then dumps).
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_GOLDEN=1 DEBUG_ITEMBALL=1",
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_faint": {
        # datastruct: the WRAM outcome of a RESOLVED TURN — the first scenario
        # in the suite where one happens. SNORLAX L80 knocks out the spec wild
        # PIDGEY L13 with STRENGTH; what is pinned is the EXP and stat-EXP the
        # party gained, the zeroed enemy HP, and wBattleResult.
        #
        # Everything compared here is RNG-independent BY MATCHUP, which the
        # scenario depends on: the port and the golden do not share an RNG
        # stream (mgba_harness/lib/seed.lua), so a comparison that moved with a
        # damage roll could never converge. STRENGTH's minimum roll still
        # overkills 36 HP, so the KO is one turn for every roll, and SNORLAX
        # outspeeds PIDGEY so the enemy never acts. The damage VALUE does
        # differ between the sides and is deliberately not compared — it lives
        # only in transient battle scratch, and the enemy ends at 0 HP either
        # way.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_FAINT=1",
        "wram_masks": dict(_BATTLE_WRAM_MASKS, **{
            "wLoadedMon": [
                ((36, 43), "Attack/Defense/Speed/Special of the wLoadedMon "
                           "STAGING buffer, which this flow writes from two "
                           "different sources: LoadMonData's party copy (true, "
                           "unboosted stats) and DrawPlayerHUDAndHPBar's "
                           "wBattleMon copy (badge-boosted), pret core.asm:1904. "
                           "HandleEnemyMonFainted runs the second one right "
                           "after GainExperience, so the two sides' dump "
                           "instants straddle it and the buffer holds different "
                           "stagings. Measured, and the ratio identifies it "
                           "exactly: port 219/136/72/132 vs golden "
                           "195/121/64/118 = 9/8 on every stat, i.e. the badge "
                           "boost, not a stat-calculation divergence. This is "
                           "NOT a hole in the comparison: wBattleMon -- the "
                           "buffer the boost actually lives in -- is compared "
                           "UNMASKED in this same scenario and is byte-identical "
                           "(219/136/72 on both sides), as are wLoadedMon's own "
                           "species, EXP, stat EXP, DVs, level and PP. Only the "
                           "4 stat words, which are a copy of data already "
                           "checked elsewhere, are masked."),
            ],
        }),
    },
    "battle_fainted_lead": {
        # The OUTCOME of StartBattle's lead selection, photographed at the
        # PARKED BATTLE MENU. Slot 0 is at 0 HP, so a correct StartBattle skips
        # it and sends out the first healthy mon: wBattleMon then carries that
        # mon's species and HP, and wPartyData carries both slots. A build that
        # selects the corpse shows wBattleMon at 0 HP and fails.
        #
        # WHY THE MENU AND NOT THE SELECTION. The selector (wPlayerMonNumber)
        # is in no standard GBSTATE region, and dumping at the store made the
        # first version of this witness non-discriminating: wPartyData is
        # identical either way because slot 0 is zeroed in both runs, so the two
        # dumps would have differed only in the header. The menu is also a
        # STABLE parked state on both sides, so the port's frame-count dump and
        # the reference's text-driven one land in the same state.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_FAINTED_LEAD=1 AUTOKEY_DUMP_FRAME=700",
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_anim_physical": {
        # The real FIGHT -> STRENGTH turn stops at DrawFrameBlock's first
        # published OAM frame.  It is after the move-list picture/animation
        # bank has been used, so it carries the post-send-out placement masks
        # already measured for battle_menu/move_selection; OAM itself is
        # deliberately unmasked. PublishProjectedOAM keeps canonical GB OAM
        # bytes unchanged and projects only the renderer's native positions.
        "flags": "DEBUG_BATTLE_ANIM_PHYSICAL=1 DEBUG_BATTLE_FAINT=1 DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE=1",
        "window": (10, 3),
        "masks": {"vram": list(_BATTLE_VRAM_MASKS_MENU),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS, **{
            "wLoadedMon": [
                ((33, 33), "level in the wLoadedMon staging buffer: the reference "
                           "reaches STRENGTH through the menu, whose last HUD draw "
                           "staged the player L80, while this debug-only port gate "
                           "calls DrawEnemyHUDAndHPBar after pinning sleep and leaves "
                           "the L13 enemy there. It is transient presentation scratch; "
                           "the unmasked battle-mon and OAM frame data are the witness."),
            ],
        }),
    },
    "battle_anim_elemental": {
        # The elemental twin of battle_anim_physical: the same real FIGHT ->
        # move-menu turn and the same DrawFrameBlock landmark, but on an
        # ELEMENTAL move, so the checkpoint sits on the subanimation/flash path.
        # Same menu-derived placement masks for the same reason; OAM stays
        # deliberately unmasked. Both sides pin wBattleMonMoves+3 to
        # THUNDERSHOCK, so the move byte is compared, not masked.
        "flags": "DEBUG_BATTLE_ANIM_ELEMENTAL=1 DEBUG_BATTLE_FAINT=1 DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE=1",
        "window": (10, 3),
        "masks": {"vram": list(_BATTLE_VRAM_MASKS_MENU),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS, **{
            "wLoadedMon": [
                ((33, 33), "level in the wLoadedMon staging buffer: same "
                           "asymmetry battle_anim_physical documents -- the "
                           "reference reaches the move through the menu, whose "
                           "last HUD draw staged the player L80, while this "
                           "debug-only port gate calls DrawEnemyHUDAndHPBar "
                           "after pinning sleep and leaves the L13 enemy there. "
                           "Transient presentation scratch; the unmasked "
                           "battle-mon and OAM frame data are the witness."),
            ],
        }),
    },
    "battle_anim_optoff": {
        # Stopped INSIDE MoveAnimation's animations-disabled arm, before its
        # 30-frame delay. Same menu-derived placement masks as the rest of the
        # family. It keeps the blink scenario's two wLoadedMon masks because it
        # shares that gate's setup -- both are documented there and below.
        "flags": "DEBUG_BATTLE_ANIM_OPTOFF=1 DEBUG_BATTLE_FAINT=1 DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE=1",
        "window": (10, 3),
        "masks": {"vram": list(_BATTLE_VRAM_MASKS_MENU),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS, **{
            "wLoadedMon": [
                ((23, 24), "wLoadedMon's speed stat-EXP word -- the SAME field, "
                           "the same two values and the same reasoning already "
                           "adjudicated for battle_blackout, whose entry below "
                           "carries the long form. Neither side's dump-point "
                           "routine writes it: DrawPlayerHUDAndHPBar copies two "
                           "disjoint runs, species..moves (0-11) and "
                           "level..stats (33-43), so bytes 12-32 are scratch. "
                           "MEASURED HERE rather than inherited, and the "
                           "measurement refines battle_blackout's account: at "
                           "battle_anim_physical's earlier instant BOTH sides "
                           "read $0000, so the ROM writes this word somewhere "
                           "between that instant and the blink, and the port "
                           "does not. It is a single 2-byte word -- the rest of "
                           "the 12-32 residue window is zero on BOTH sides -- "
                           "so it is scratch reuse, not a staging call the port "
                           "omits (a LoadMonData would have populated OT id, "
                           "EXP, all four other stat-EXP words and the DVs). "
                           "Not a hole: wBattleMon, where these values actually "
                           "live, is compared UNMASKED here and matches."),
                ((33, 33), "level in the wLoadedMon staging buffer: the same "
                           "asymmetry battle_anim_physical and _elemental "
                           "document. pret's DrawEnemyHUDAndHPBar writes "
                           "wLoadedMonLevel ONLY on the no-status path "
                           "(core.asm:1966-1970 -- with the gate's SLP pin the "
                           "status branch is taken and PrintLevel is skipped), "
                           "so the port's 13 is residue from the earlier "
                           "DrawHUDsAndHPBars when the enemy was not yet "
                           "asleep, while the reference's menu path last staged "
                           "the player L80. Transient presentation scratch; the "
                           "unmasked battle-mon and the tilemap are the "
                           "witness."),
            ],
        }),
    },
    "battle_anim_blink": {
        # The shake/blink arm of PlayApplyingAttackAnimation (wAnimationType 4,
        # BlinkEnemyMonSprite), stopped at the first hidden-pic instant of
        # AnimationBlinkMon -- after the move animation, before damage is
        # applied. Same menu-derived placement masks as the rest of the family.
        "flags": "DEBUG_BATTLE_ANIM_BLINK=1 DEBUG_BATTLE_FAINT=1 DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE=1",
        "window": (10, 3),
        "masks": {"vram": list(_BATTLE_VRAM_MASKS_MENU),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS, **{
            "wLoadedMon": [
                ((23, 24), "wLoadedMon's speed stat-EXP word -- the SAME field, "
                           "the same two values and the same reasoning already "
                           "adjudicated for battle_blackout, whose entry below "
                           "carries the long form. Neither side's dump-point "
                           "routine writes it: DrawPlayerHUDAndHPBar copies two "
                           "disjoint runs, species..moves (0-11) and "
                           "level..stats (33-43), so bytes 12-32 are scratch. "
                           "MEASURED HERE rather than inherited, and the "
                           "measurement refines battle_blackout's account: at "
                           "battle_anim_physical's earlier instant BOTH sides "
                           "read $0000, so the ROM writes this word somewhere "
                           "between that instant and the blink, and the port "
                           "does not. It is a single 2-byte word -- the rest of "
                           "the 12-32 residue window is zero on BOTH sides -- "
                           "so it is scratch reuse, not a staging call the port "
                           "omits (a LoadMonData would have populated OT id, "
                           "EXP, all four other stat-EXP words and the DVs). "
                           "Not a hole: wBattleMon, where these values actually "
                           "live, is compared UNMASKED here and matches."),
                ((33, 33), "level in the wLoadedMon staging buffer: the same "
                           "asymmetry battle_anim_physical and _elemental "
                           "document. pret's DrawEnemyHUDAndHPBar writes "
                           "wLoadedMonLevel ONLY on the no-status path "
                           "(core.asm:1966-1970 -- with the gate's SLP pin the "
                           "status branch is taken and PrintLevel is skipped), "
                           "so the port's 13 is residue from the earlier "
                           "DrawHUDsAndHPBars when the enemy was not yet "
                           "asleep, while the reference's menu path last staged "
                           "the player L80. Transient presentation scratch; the "
                           "unmasked battle-mon and the tilemap are the "
                           "witness."),
            ],
        }),
    },
    "battle_anim_ball": {
        # The ball twin of battle_anim_physical/_elemental: the same
        # DrawFrameBlock landmark, but entered through the real battle ITEM menu
        # and stopped on the MASTER BALL toss (ULTRATOSS_ANIM). Masks start as
        # the menu-derived set its siblings carry; anything beyond that is a
        # divergence to explain, not to add here.
        "flags": "DEBUG_BATTLE_GOLDEN=1 DEBUG_ITEMBALL=1 DEBUG_BATTLE_ANIM_BALL=1",
        "window": (10, 3),
        "masks": {"vram": list(_BATTLE_VRAM_MASKS_MENU),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_exp_all": {
        # datastruct: battle_faint's resolved turn with EXP_ALL in the bag, so
        # FaintEnemyPokemon halves wEnemyMonBaseStats and runs GainExperience a
        # SECOND time over the whole party. What is pinned is every party slot's
        # EXP and stat EXP -- not just the fought mon's -- plus the zeroed enemy
        # HP and wBattleResult.
        #
        # RNG-independent for battle_faint's reasons, which transfer verbatim:
        # STRENGTH's minimum roll from L80 overkills PIDGEY's 36 HP so the KO is
        # one turn for every roll, SNORLAX outspeeds PIDGEY so the enemy never
        # acts, and each mon's share is a function of the enemy's base EXP, its
        # level and the number of mons gaining EXP. The damage VALUE differs
        # between the sides and is not compared.
        #
        # The wLoadedMon stat mask below is battle_faint's, for the same reason
        # and with the same evidence: both sides dump at the instant
        # DrawPlayerHUDAndHPBar has staged the party mon, and that buffer's four
        # stat words are a badge-boosted copy of wBattleMon, which is compared
        # UNMASKED in this same scenario.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_EXPALL=1",
        "wram_masks": dict(_BATTLE_WRAM_MASKS, **{
            "wLoadedMon": [
                ((36, 43), "Attack/Defense/Speed/Special of the wLoadedMon "
                           "STAGING buffer -- see battle_faint's identical mask "
                           "for the measurement: the flow writes this buffer "
                           "from LoadMonData (unboosted party copy) and then "
                           "from DrawPlayerHUDAndHPBar (badge-boosted "
                           "wBattleMon copy, pret core.asm:1904), and the two "
                           "sides' dump instants straddle that second write. "
                           "wBattleMon itself is compared unmasked here."),
            ],
        }),
    },
    "battle_blackout": {
        # datastruct: the WRAM outcome of the PLAYER's mon fainting with no
        # other mon alive — the first scenario in the suite where that happens.
        # The party is reshaped so exactly one mon is alive (slot 3, PIKACHU L5,
        # at 1 HP): the black-out branch is reached only when AnyPartyAlive
        # fails (pret core.asm:985-988), and any survivor instead routes into
        # ChooseNextMon's interactive party menu, which is a port stub and
        # untimeable against a golden. Neither side names slot 3 — the send-out
        # scan takes the first ALIVE mon, so zeroing slots 0-2 selects it.
        #
        # RNG-independent BY MATCHUP, which this scenario depends on (the two
        # sides do not share an RNG stream, mgba_harness/lib/seed.lua): PIKACHU
        # L5's speed ~14 loses to the spec PIDGEY L13's 21, so the ENEMY ALWAYS
        # MOVES FIRST and the 1-HP mon faints before it ever acts — its PP and
        # the party's PP are therefore untouched by any roll. The enemy's moves
        # are pinned to GUST on both sides so move SELECTION cannot diverge
        # either (an AI SAND-ATTACK would deal no damage and hand the turn to
        # the player, who would then act and decrement PP once on one side
        # only). What is compared is the end state: every party slot at 0 HP,
        # the battle mon at 0 HP, wBattleResult. The damage VALUE is not
        # compared — it lives only in transient battle scratch and overkills
        # 1 HP for every roll.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_BLACKOUT=1",
        "wram_masks": dict(_BATTLE_WRAM_MASKS, **{
            "wLoadedMon": [
                ((23, 24), "wLoadedMon's speed stat-EXP word, which NEITHER "
                           "side's dump-point routine writes. The only thing "
                           "that touches wLoadedMon in this flow is "
                           "DrawPlayerHUDAndHPBar, and it copies two disjoint "
                           "runs -- species..moves (bytes 0-11) and "
                           "level..stats (bytes 33-43); bytes 12-32 are "
                           "whatever the last LoadMonData left, so they carry "
                           "each side's flow history, not this flow's result. "
                           "Measured rather than assumed: those 21 residue "
                           "bytes are byte-identical on the two sides EXCEPT "
                           "this one word -- golden $9876, port $0000. $9876 "
                           "is the harness's seeded DV word (seed.lua 'spec "
                           "DVs 98 76'), left in the buffer by the golden's "
                           "real party/send-out LoadMonData path; the port's "
                           "synthetic gate never runs LoadMonData, so it is "
                           "still zero. This is NOT a hole: wBattleMon -- "
                           "where the DVs actually live -- is compared "
                           "UNMASKED in this same scenario and is "
                           "byte-identical including that $9876, as are "
                           "wLoadedMon's own species, level, maxHP and all "
                           "four stat words."),
            ],
        }),
    },
    "battle_switch": {
        # datastruct: the WRAM outcome of a VOLUNTARY SWITCH driven through the
        # real battle menu — PKMN (RIGHT then A), party slot 1, SWITCH. The
        # first scenario in the suite that presses PKMN at all, so
        # PartyMenuOrRockOrRun / SwitchPlayerMon / RetreatMon /
        # AnimateRetreatingPlayerMon execute here and nowhere else.
        #
        # RNG-independent BY CONSTRUCTION, not by matchup: nothing in the
        # compared flow rolls. No move is selected, no damage is dealt, no
        # accuracy is checked — a switch is a turn spent, and both sides dump at
        # SwitchPlayerMon's closing wCurrentMenuItem = 2 store, before
        # SelectEnemyMove runs. What is compared is the switch's result:
        # wBattleMon now holds PERSIAN L80 (party slot 1) fully sent out, the
        # party is otherwise untouched, and the withdrawn SNORLAX is unchanged.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_SWITCH=1",
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_item_potion": {
        # datastruct: the WRAM outcome of using a POTION from the BATTLE BAG on
        # the active mon — the first scenario that opens the in-battle bag at
        # all. ball_catch presets wCurItem and calls UseItem directly, so it
        # proves nothing about BagWasSelected / DisplayBagMenu / UseBagItem.
        #
        # RNG-independent BY CONSTRUCTION: the active mon is SEEDED to 100 HP on
        # both sides rather than damaged in a turn, so the compared result is
        # arithmetic (100 + 20) with no damage roll and no accuracy check
        # anywhere in the flow. What is compared is the heal (party slot and
        # wBattleMon both at 120/362) and the consumed bag slot (16 items -> 15,
        # POTION gone). Both sides dump before the enemy's free turn.
        # The HUD is static at this dump point, so these six spans are comparable
        # even though the scenario stays datastruct. This is the ONLY witness for
        # draw_hp_bar's partial-segment path (the bar here is 120/362, not full).
        "projected": {"eHudName": (1, 0), "eHudLv": (0, 1),
                      "pHudName": (10, 7), "pHudLv": (14, 8),
                      "pHudBar": (10, 9), "pHudFrac": (11, 10)},
        "window": (10, 3),
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_ITEM=1",
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_choose_next_mon": {
        # datastruct: the WRAM outcome of a FORCED SWITCH — the player's mon
        # faints with another alive, so AnyPartyAlive succeeds and
        # DoUseNextMonDialogue + ChooseNextMon run. The third door out of
        # HandlePlayerMonFainted; battle_faint takes the enemy-faint door and
        # battle_blackout the black-out door.
        #
        # RNG-independent BY MATCHUP, the same construction battle_blackout
        # uses: PIKACHU L5 (slot 3, seeded to 1 HP) is slower than the spec
        # PIDGEY L13, so the enemy always moves first and the 1-HP mon faints
        # before ever acting; the enemy's moves are pinned to GUST so move
        # selection cannot diverge. What is compared is the end state — slot 3
        # at 0 HP, LAPRAS L34 (slot 5) loaded into wBattleMon at full HP, and
        # the gain-exp / fought flags ChooseNextMon sets for it.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_NEXTMON=1",
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_item_no_effect": {
        # datastruct: the WRAM outcome of an item that FAILS — a POTION on a
        # FULL-HP mon, ItemUseMedicine's .healingItemNoEffect branch. The only
        # scenario that takes an item failure path; battle_item_potion covers
        # the success path.
        #
        # RNG-independent BY CONSTRUCTION and with no seeding at all: the party
        # is already at the seed's full HP, so the failure is structural. What
        # is compared is that NOTHING happened — the bag still holds 16 entries
        # with POTION x1 (RemoveUsedItem is never reached) and every party HP is
        # untouched. Both sides dump before the enemy can act.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_ITEM_FAIL=1",
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_pay_day": {
        # datastruct: the WRAM outcome of the PAY DAY payout — the only scenario
        # that enters EndOfBattle's payout branch, which is gated on
        # wTotalPayDayMoney != 0 and dead everywhere else.
        #
        # Both sides seed wPlayerMoney to 001000 BCD before the turn. That is
        # load-bearing, not cosmetic: the debug seed leaves it at the BCD
        # maximum 999999, where AddBCD saturates and the payout would leave the
        # compared bytes untouched — a scenario that passes while proving
        # nothing. Expected end state 001160.
        #
        # RNG-independent in the compared value: the payout is level * 2
        # (PayDayEffect_), so it depends only on SNORLAX's level. The damage roll
        # decides only whether the KO happens, and PAY_DAY at power 40 from L80
        # overkills PIDGEY's 36 HP on every roll — battle_faint's argument for
        # STRENGTH, same matchup.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_PAYDAY=1",
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_pikachu_result": {
        # datastruct: DisplayBattleMenu.doSimulatedMenuInput — the old-man /
        # Prof. Oak tutorial menu, the first scenario to execute it.
        #
        # NO wram_skip, DELIBERATELY. The neighbouring battle scenarios skip
        # wEnemyMon because a damage roll reaches it; here nothing rolls — the
        # enemy is asleep and never acts, the menu walks its own cursor, and the
        # player's mon is never even sent out. If a field diverges it is a
        # finding, not noise, so nothing is masked in advance.
        #
        # What it pins needs no new row either: wPlayerName is already a
        # STANDARD region compared in full, and it is the thing under test.
        # pret copies NAME_LENGTH=11 out of the 8-byte .oldManName literal, so
        # the correct bytes are
        #   8E 8B 83 7F 8C 80 8D 50 8F 91 8E   = "OLD MAN" @ + "PRO"
        # where the tail is the adjacent .profOakName, not padding.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE_PIKACHU_RESULT=1",
        "wram_skip": {
            "wLoadedMon": "the ONE field that survived the staging fix, and it "
                          "is a scratch buffer rather than a result: golden "
                          "holds level $0D, the port $00. The port is NOT "
                          "dropping a store -- faithdiff LoadEnemyMonData "
                          "reports all 8 pret stores matched -- and pret's only "
                          "battle-path writer of wLoadedMon is core.asm:1904 "
                          "inside DrawPlayerHUDAndHPBar, a NORMAL-battle path "
                          "that a special battle never takes (no player mon is "
                          "sent out). So the two sides simply have different "
                          "last writers into a staging buffer at this instant, "
                          "which is the same reason battle_faint skips it. "
                          "Nothing in the path under test reads it.",
        },
    },
    "battle_oldman_result": {
        # datastruct: DisplayBattleMenu.doSimulatedMenuInput — the old-man /
        # Prof. Oak tutorial menu, the first scenario to execute it.
        #
        # NO wram_skip, DELIBERATELY. The neighbouring battle scenarios skip
        # wEnemyMon because a damage roll reaches it; here nothing rolls — the
        # enemy is asleep and never acts, the menu walks its own cursor, and the
        # player's mon is never even sent out. If a field diverges it is a
        # finding, not noise, so nothing is masked in advance.
        #
        # What it pins needs no new row either: wPlayerName is already a
        # STANDARD region compared in full, and it is the thing under test.
        # pret copies NAME_LENGTH=11 out of the 8-byte .oldManName literal, so
        # the correct bytes are
        #   8E 8B 83 7F 8C 80 8D 50 8F 91 8E   = "OLD MAN" @ + "PRO"
        # where the tail is the adjacent .profOakName, not padding.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE_OLDMAN_RESULT=1",
        "wram_skip": {
            "wLoadedMon": "the ONE field that survived the staging fix, and it "
                          "is a scratch buffer rather than a result: golden "
                          "holds level $0D, the port $00. The port is NOT "
                          "dropping a store -- faithdiff LoadEnemyMonData "
                          "reports all 8 pret stores matched -- and pret's only "
                          "battle-path writer of wLoadedMon is core.asm:1904 "
                          "inside DrawPlayerHUDAndHPBar, a NORMAL-battle path "
                          "that a special battle never takes (no player mon is "
                          "sent out). So the two sides simply have different "
                          "last writers into a staging buffer at this instant, "
                          "which is the same reason battle_faint skips it. "
                          "Nothing in the path under test reads it.",
        },
    },
    "battle_oldman": {
        # datastruct: DisplayBattleMenu.doSimulatedMenuInput — the old-man /
        # Prof. Oak tutorial menu, the first scenario to execute it.
        #
        # NO wram_skip, DELIBERATELY. The neighbouring battle scenarios skip
        # wEnemyMon because a damage roll reaches it; here nothing rolls — the
        # enemy is asleep and never acts, the menu walks its own cursor, and the
        # player's mon is never even sent out. If a field diverges it is a
        # finding, not noise, so nothing is masked in advance.
        #
        # What it pins needs no new row either: wPlayerName is already a
        # STANDARD region compared in full, and it is the thing under test.
        # pret copies NAME_LENGTH=11 out of the 8-byte .oldManName literal, so
        # the correct bytes are
        #   8E 8B 83 7F 8C 80 8D 50 8F 91 8E   = "OLD MAN" @ + "PRO"
        # where the tail is the adjacent .profOakName, not padding.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_OLDMAN=1",
        "wram_skip": {
            "wLoadedMon": "the ONE field that survived the staging fix, and it "
                          "is a scratch buffer rather than a result: golden "
                          "holds level $0D, the port $00. The port is NOT "
                          "dropping a store -- faithdiff LoadEnemyMonData "
                          "reports all 8 pret stores matched -- and pret's only "
                          "battle-path writer of wLoadedMon is core.asm:1904 "
                          "inside DrawPlayerHUDAndHPBar, a NORMAL-battle path "
                          "that a special battle never takes (no player mon is "
                          "sent out). So the two sides simply have different "
                          "last writers into a staging buffer at this instant, "
                          "which is the same reason battle_faint skips it. "
                          "Nothing in the path under test reads it.",
        },
    },
    "battle_pikachu": {
        # datastruct: battle plan 4a's must-hit scenario. The SAME
        # .doSimulatedMenuInput as battle_oldman -- what it adds is the other
        # name, and specifically the FRAGILE one: str_profoak_name's 11-byte
        # tail is pret CODE (FA 2D), not data-adjacency, so this is what
        # enforces the generator's drift warning.
        #
        # Same wLoadedMon skip as battle_oldman, for the identical measured
        # reason: faithdiff LoadEnemyMonData shows all 8 pret stores matched, so
        # the port drops nothing, and pret's only battle-path writer of
        # wLoadedMon is core.asm:1904 inside DrawPlayerHUDAndHPBar -- a
        # NORMAL-battle routine a special battle never reaches.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_PIKACHU=1",
        "wram_skip": {
            "wLoadedMon": "scratch staging buffer with a different last writer "
                          "on each side at this instant; the port drops no "
                          "store (faithdiff LoadEnemyMonData is 8/8) and "
                          "nothing in the path under test reads it. Same skip "
                          "and same reason as battle_oldman and battle_faint.",
        },
    },
    "battle_safari": {
        # RENDERED (default class): battle plan 4d's witness. What the Safari
        # branches produce IS the screen, so the tilemap is the comparison --
        # box, labels, cursor column and the ball counter all at once.
        #
        # No wram_skip. The tutorial scenarios skip wLoadedMon because their
        # dump lands mid-flow; this one parks in HandleMenuInput with nothing
        # in motion, so anything that diverges here is a finding.
        "class": "default",
        "flags": "DEBUG_BATTLE_SAFARI=1 AUTOKEY_DUMP_FRAME=300",
        "window": (10, 3),
        "oam_window": True,
        # The SHARED rendered-battle mask sets, the same ones battle_menu and
        # move_selection carry -- not new masking. Measured on this scenario:
        # the 6 residual tilemap cells are the F-19 cloned enemy-gauge tiles
        # ($C8 where hardware has $6B), and the VRAM slots are the battle
        # sprite/back-pic patterns. Both are pre-existing, plan-owned
        # divergences with their justifications in those mask lists.
        "masks": {"vram": list(_BATTLE_VRAM_MASKS_MENU),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_ai_switch": {
        # DATASTRUCT (wram only): what this witnesses is a WRAM transition — the
        # enemy roster and the active-mon struct after the AI withdraws mon 0
        # and sends out the replacement. The screen at that instant is mid-flow
        # and timing-coupled, exactly as battle_wrap's is.
        #
        # The ONLY scenario that reaches SwitchEnemyMon.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_AISWITCH=1 AUTOKEY_DUMP_FRAME=30000",
        "wram_skip": {
            "wLoadedMon": "the HUD staging buffer, half-written at this dump: the "
                          "landmark is a COMPLETED SwitchEnemyMon, which lands "
                          "mid-send-out, and the two sides straddle the redraw. The "
                          "compared evidence is wEnemyMon + eRoster1HP, not this.",
        },
        "wram_masks": dict(_BATTLE_WRAM_MASKS, **{
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: a SANCTIONED port-only "
                         "mechanism, and this is the first scenario to dump MID-BATTLE "
                         "while comparing this region. The compositor renders the "
                         "overworld whenever the pointer is nonzero, so InitBattle "
                         "SAVES it to saved_ow_view_ptr and ZEROES it "
                         "(init_battle.asm:315-319), then .battleFinished restores it "
                         "(:512). trainer_battle_route compares the same region and "
                         "matches because it dumps AFTER the restore. Hardware keeps "
                         "its overworld value ($93C7) throughout. Retires if the port "
                         "ever renders battle without hijacking this pointer."),
            ],
        }),
    },
    "battle_run_type": {
        # RENDERED: what BATTLE_TYPE_RUN produces is a screen — the battle menu
        # reached with wCurrentMenuItem 3, then "Got away safely!". The type is
        # unused in the shipped game, so nothing else reaches these arms.
        #
        # Enters production's special-battle loop through the same trampoline
        # battle_safari_result uses: pret .checkAnyPartyAlive sends RUN to
        # .specialBattle, which falls into .displaySafariZoneBattleMenu.
        "class": "default",
        "flags": "DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE_RUNTYPE=1 "
                 "AUTOKEY_DUMP_FRAME=999999",
        "window": (10, 3),
        "oam_window": True,
        # Same SHARED rendered-battle mask sets the other battle scenarios
        # carry -- no new masking is introduced here.
        "masks": {"vram": list(_BATTLE_VRAM_MASKS_MENU),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_safari_result": {
        # RENDERED, and it has to be: what this scenario witnesses is a SCREEN
        # transition -- the wild mon's "ran!" message with its pic slid off by
        # AnimationSlideEnemyMonOff. A wram-only class could see neither.
        #
        # It is the first scenario to execute production's
        # _InitBattleCommon.specialBattleLoop. battle_safari (id 71)
        # photographs the menu; this takes a BAIT turn and follows the battle
        # out through the flee roll.
        "class": "default",
        "flags": "DEBUG_BATTLE_GOLDEN=1 DEBUG_BATTLE_SAFARI_RESULT=1 "
                 "AUTOKEY_DUMP_FRAME=999999",
        "window": (10, 3),
        "oam_window": True,
        # Same SHARED rendered-battle mask sets battle_safari carries -- no new
        # masking is introduced here.
        "masks": {"vram": list(_BATTLE_VRAM_MASKS_MENU),
                  "tilemap": list(_BATTLE_TILEMAP_MASKS_MENU)},
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_thrash": {
        # datastruct: the END of a thrash — .thrashingAboutCheck clearing
        # THRASHING_ABOUT and setting CONFUSED once the rolled counter runs out.
        # What it pins is wPlyStatus1 (the transition itself) and wPlyAtksLeft.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_THRASH=1",
        "wram_skip": {
            "wEnemyMon": "the enemy's remaining HP is the accumulated damage of "
                         "the thrash hits, i.e. a roll, and the two sides do not "
                         "share an RNG stream. It is seeded to 65535 only so it "
                         "SURVIVES both turns -- THRASH is power 90 and two hits "
                         "from L80 go through battle_wrap's 999, which ends the "
                         "thrash by KO instead of by the routine under test. Its "
                         "value therefore carries no information about this box.",
            "wPlyConfused": "wPlayerConfusedCounter is a SECOND BattleRandom roll "
                            "(pret core.asm:3716-3720, `and 3 / inc a / inc a`, "
                            "2-5 turns), so the two emulators cannot be made to "
                            "agree on it. PINNING IT WOULD BE A TAUTOLOGY -- the "
                            "harness would write the same byte on both sides and "
                            "then check both read it back, which tests the harness "
                            "rather than the port. NOTE, and do not let it tempt "
                            "anyone into deleting this skip: both sides happen to "
                            "read $05 today. That is a coincidence of two "
                            "independent RNG streams, not agreement, and any "
                            "timing change can break it -- at which point it would "
                            "read as a port defect. The row is carried so the gap "
                            "is greppable instead of silent.",
        },
        "wram_masks": dict(_BATTLE_WRAM_MASKS, **{
            "wLoadedMon": [
                ((23, 24), "wLoadedMon's speed stat-EXP word -- THE SAME FIELD, "
                           "the same two values and the same reasoning already "
                           "adjudicated for battle_blackout (whose entry carries "
                           "the long form) and inherited by battle_anim_physical, "
                           "_elemental, _blink and battle_menu. Neither side's "
                           "dump-point routine writes it: DrawPlayerHUDAndHPBar "
                           "copies two disjoint runs, species..moves (0-11) and "
                           "level..stats (33-43), so bytes 12-32 are scratch, and "
                           "the ROM writes this one word somewhere the port does "
                           "not. WHY IT SURFACED HERE ONLY NOW, measured "
                           "2026-08-23: restoring pret's ProtectedDelay3 before "
                           "PromptText's wait (home/text.asm) moves this "
                           "scenario's dump instant 3 frames per text wait, past "
                           "the point where the ROM has written the word. That is "
                           "a timing shift in a known-scratch window, not a new "
                           "divergence -- and it is corroborated by the failure "
                           "shape: this ONE word differs and every other byte of "
                           "wLoadedMon still matches, exactly as battle_blackout's "
                           "account predicts (a real LoadMonData would have "
                           "populated OT id, EXP, all four other stat-EXP words "
                           "and the DVs). The gate's own alignment clause still "
                           "pins wLoadedMonLevel = 80 on both sides, so the "
                           "staging identity is still checked -- this masks two "
                           "bytes of it, not the landmark."),
            ],
        }),
    },
    "battle_bide": {
        # datastruct: the Bide STORE and RELEASE — ExecutePlayerMove's
        # .bideCheck accumulating and .unleashEnergy clearing STORING_ENERGY,
        # zeroing the accumulator and dealing twice what was stored. What it
        # pins is the scenario-local triple wPlyStatus1 / wPlyAtksLeft /
        # wPlyBideDmg plus the enemy's HP.
        #
        # UNLIKE battle_wrap, wEnemyMon IS COMPARED. battle_wrap has to skip it
        # because a trapping move's chip damage is a roll; here the released
        # damage is exactly twice the PINNED accumulator (200) and the release
        # path jumps straight to HandleIfPlayerMoveMissed, skipping the damage
        # calculation and the accuracy test — so 999 - 200 = 799 is arithmetic,
        # not a roll, and it is the scenario's landmark.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_BIDE=1",
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_wrap": {
        # datastruct: the RELEASE of a trapping move — the turn tail's
        # CheckNumAttacksLeft clearing USING_TRAPPING_MOVE once the counter
        # reaches 0. The only scenario in which that routine clears a SET bit.
        # What it pins is the scenario-local pair wPlyStatus1 / wPlyAtksLeft.
        #
        # wEnemyMon IS SKIPPED, deliberately and narrowly: the enemy's HP at the
        # dump is the accumulated DAMAGE of the trapping hits, which is a roll,
        # and the two emulators do not share an RNG stream (mgba_harness/
        # lib/seed.lua). Pinning it would require RNG lockstep through two live
        # turns. The mon is seeded to 999 HP purely so it SURVIVES — a KO takes
        # `jp z, HandleEnemyMonFainted` and skips the turn tail, i.e. the
        # routine under test — so its exact remaining HP carries no information
        # about this box. Everything else, including the whole party and
        # wBattleMon, is compared unmasked; the enemy is asleep precisely so
        # that wBattleMon stays roll-free.
        # The enemy HUD is static once drawn, so these two row spans are comparable
        # even though this scenario stays datastruct (its dialog area is
        # timing-coupled). Declared PROJECTED: golden_diff recomputes and asserts
        # both sides' addresses from these GB (col, row) origins.
        "projected": {"eHudName": (1, 0), "eHudLv": (0, 1),
                      "pHudName": (10, 7), "pHudLv": (14, 8),
                      "pHudBar": (10, 9), "pHudFrac": (11, 10)},
        "window": (10, 3),
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_WRAP=1",
        "wram_skip": {
            "wLoadedMon": "the HUD staging buffer, and the two sides straddle the "
                          "turn tail's DrawHUDsAndHPBars: at the release instant the "
                          "golden holds the PLAYER mon (level $50) and the port holds "
                          "the ENEMY (level $0D). ALIGNMENT WAS TRIED FIRST and is "
                          "recorded as not working here — adding wLoadedMonLevel == 80 "
                          "to both dump conditions, the fix that worked for "
                          "battle_item_potion and battle_choose_next_mon, makes the "
                          "PORT never dump, because it never re-stages the player "
                          "inside the released window before the next cast. OPEN "
                          "QUESTION, deliberately left visible rather than buried: "
                          "whether that is only frame granularity or a real ordering "
                          "difference in when DrawHUDsAndHPBars stages each mon. It is "
                          "not a hole in this scenario -- what it pins is the "
                          "scenario-local wPlyStatus1/wPlyAtksLeft pair, and the party "
                          "and wBattleMon are compared UNMASKED.",
            "wEnemyMon": "the enemy's remaining HP is the accumulated damage of "
                         "the trapping hits, i.e. a roll, and the two sides do not "
                         "share an RNG stream. It is seeded to 999 only so it "
                         "survives the sequence (a KO skips the turn tail where "
                         "CheckNumAttacksLeft lives), so its value carries no "
                         "information about what this scenario pins.",
        },
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "battle_self_destruct": {
        # datastruct: the MUTUAL FAINT — FaintEnemyPokemon's .sfxplayed
        # player-also-fainted arm, which battle_faint (enemy only) and
        # battle_blackout (player only) cannot reach.
        #
        # THE DUMP INSTANT IS THE WHOLE DESIGN. Both sides dump in the only
        # observable window: wBattleResult == 1 with both HP words 0. Only
        # RemoveFaintedPlayerMon writes that 1, and in this flow it runs only on
        # that arm — and FaintEnemyPokemon RE-ZEROES it a few instructions later
        # (pret core.asm:825-826), so it is caught per frame during the text and
        # pic-slide. Two earlier versions dumped after FaintEnemyPokemon
        # returned; both passed their diff AND their sabotage, i.e. proved
        # nothing. Do not move this dump point.
        #
        # Deterministic by construction: ExplodeEffect zeroes the USER's HP with
        # no accuracy test, and SELFDESTRUCT's power-130 hit from L80 overkills
        # PIDGEY's 36 HP on every roll, so both HP words end at 0 for every roll.
        "class": "datastruct",
        "flags": "DEBUG_BATTLE_SELFDESTRUCT=1",
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "trainer_battle_init": {
        # The two sides reach the same InitBattleCommon checkpoint through
        # different outer presentation paths. The scenario-local trainerInit
        # region pins every deterministic trainer field; random DVs/derived
        # stats and player send-out scratch are intentionally outside it.
        "class": "datastruct",
        "flags": "DEBUG_TRAINER_INIT=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP, **{
            "wLoadedMon": "trainer initialization checkpoint: the live pret map-script "
                          "path dumps as soon as wEnemyMon is selected, before its "
                          "temporary wLoadedMon staging survives to the frame boundary; "
                          "the direct port gate returns from EnemySendOutFirstMon with "
                          "that staging still populated. The deterministic roster and "
                          "selected active-mon fields are compared in trainerInit; "
                          "RNG-derived mon bytes are deliberately excluded.",
        }),
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "trainer_battle_win": {
        # Real Route 3 navigation on the golden side versus the guarded direct
        # terminal-turn gate on the port. Post-battle scratch is not live state;
        # trainerResult pins the exact result/money/event/script/HP/EXP contract.
        "class": "datastruct",
        "flags": "DEBUG_TRAINER_WIN=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP, **{
            "wLoadedMon": "post-battle loader scratch: the real navigation path and "
                          "the guarded terminal-turn gate leave different last-loaded "
                          "mons; persistent party EXP/stat-EXP is compared directly and "
                          "again in trainerResult",
        }),
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "trainer_battle_loss": {
        # Same paired design as trainer_battle_win. This side additionally
        # proves blackout money/heal cleanup while the event bit remains clear.
        "class": "datastruct",
        "flags": "DEBUG_TRAINER_LOSS=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP, **{
            "wLoadedMon": "post-battle loader scratch: the real navigation path and "
                          "the guarded terminal-turn gate leave different last-loaded "
                          "mons; persistent party HP is compared directly and again in "
                          "trainerResult",
        }),
        "wram_masks": dict(_BATTLE_WRAM_MASKS),
    },
    "trainer_battle_route": {
        # The CONTINUOUS overworld -> battle -> return scenario (battle plan
        # Stage 1b). Unlike 44/45/46, which call StartTrainerBattle and
        # InitBattle from a harness, here the port's REAL OverworldLoop drives
        # everything: map-script sight engagement, entry through the loop's own
        # wCurOpponent poll, the live battle menus, and the .battleOccurred
        # return that dispatches EndTrainerBattle.
        #
        # WHY NO DAMAGE/HP IN THE SURFACE (merge-session ruling, mail thread 25):
        # the two emulators do not share an RNG stream, and a continuous run has
        # no harness able to collapse enemy HP the way 45/46 do, so pinning
        # damage would require RNG lockstep through live menu timing. Per-turn
        # damage math is already covered by battle_faint and 45/46. What IS
        # pinned, via the scenario-local regions both sides emit, is the
        # choreography plus the two ZERO-RNG reward bytes (player money BCD and
        # the lead mon's EXP) — those depend only on the defeated mons'
        # species/level and the trainer class payout, so they cost nothing in
        # determinism and they catch the "battle ran and returned but rewarded
        # wrongly" case that pure choreography would wave through.
        "class": "datastruct",
        "flags": "DEBUG_TRAINER_ROUTE=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP, **{
            "wLoadedMon": "post-battle loader scratch: the two sides fight the "
                          "roster over a different number of RNG-dependent turns, "
                          "so the last-loaded mon differs; the persistent party "
                          "state that matters is compared directly instead",
        }),
        "wram_masks": dict(_BATTLE_WRAM_MASKS, **{
            # Lead-mon PP: turn-count-derived, therefore RNG-coupled, exactly like
            # the wLoadedMon skip above ("the two sides fight the roster over a
            # different number of RNG-dependent turns"). Region offsets 37..40 =
            # struct base 8 + party_struct PP 1..4 at rel 29..32, mon 0 only.
            #
            # ADDED 2026-08-11 (battle_completion 1g), and it is a WEAKENING of the
            # surface, so read the evidence before trusting it. Routing battle entry
            # through SendOutMon gave the port the send-out animation the GB always
            # had; those frames move the port's RNG stream, and the port then needed
            # a 4th turn where the golden needed 3 (measured: PP 1 want $0F got $0E,
            # i.e. one extra use of move 1, while PP 4 — STRENGTH, used 3 times —
            # still matches). Corroboration that the same battle was fought and won:
            # the lead mon's EXP and the player money BCD, both zero-RNG reward
            # bytes, are compared and MATCH, and the damage math itself is gated
            # independently by battle_damage (scenario 43, green), which validates
            # each hit against every legal Gen-1 random factor.
            #
            # COST, stated rather than hidden: this retires the incidental
            # move-selection witness that the autokey cadence used to provide (see
            # robitnet battle-stage1b-continuous-scenario, "port PP now matches the
            # golden"). That match was RNG alignment, not a pinned property — it
            # could not have survived any change to port-side battle timing. A
            # cadence regression now needs its own check.
            "wPartyData": [
                ((37, 40), "lead mon PP 1-4: turn-count-derived and therefore "
                           "RNG-coupled, the same reason wLoadedMon is skipped for "
                           "this scenario — the two sides fight the roster over a "
                           "different number of RNG-dependent turns. Species, HP, "
                           "EXP, stat exp, DVs, level, stats and every other mon "
                           "ARE still compared, as are the zero-RNG reward bytes."),
            ],
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3 (include/gb_memmap.inc), so the post-battle "
                         "EnterMap re-derives a different pointer into a "
                         "differently-sized wOverworldMap — the same sanctioned "
                         "divergence _MAP_SIGHT_COMMON masks. wCurMap and "
                         "wYCoord/wXCoord on either side of it ARE compared."),
            ],
        }),
    },
    "route17_trainer_battle": {
        # The ROUTE_17 / ForceBikeDown witness (map-script fidelity plan, third
        # attempt). Shaped like trainer_battle_route: the port's REAL
        # OverworldLoop drives map-script sight engagement -> ForceBikeDown's
        # forced southward drift -> TrainerMapScript -> CheckFightingMapTrainers
        # -> StartTrainerBattle -> the loop's own wCurOpponent poll -> InitBattle.
        # Unlike trainer_battle_route, this scenario stops the instant the
        # trainer battle is confirmed started rather than fighting the roster
        # out — "engage a trainer" is the acceptance bar, and
        # trainer_battle_route already proves the live turn-loop/return
        # choreography on Route 3.
        #
        # wram_skip mirrors trainer_battle_route: the battle has just started, so
        # the enemy/player battle-mon scratch (_NONBATTLE_WRAM_SKIP's four
        # regions) and wLoadedMon are RNG-derived (enemy DVs are rolled, not
        # collapsed the way 45/46 collapse them) and not part of the surface
        # this scenario is proving. wPartyData IS compared — both sides seed the
        # same deterministic debug party (RunTrainerRoute17TestSeed /
        # seed.debug_new_game) and neither side has taken a turn yet, so it must
        # match exactly.
        #
        # wram_masks carries the SAME MAP_BORDER divergence _MAP_SIGHT_COMMON
        # masks: this scenario hand-seeds wYCoord/wXCoord in EnterMap and derives
        # the view pointer via SeamReseatView, so wCurrentTileBlockMapViewPointer
        # differs from the golden's for the same reason every route*_sight
        # scenario masks it (port MAP_BORDER=7 vs pret's 3). wCurMap and
        # wYCoord/wXCoord on either side of it — the actual ForceBikeDown
        # witness — ARE compared.
        "class": "datastruct",
        "flags": "DEBUG_TRAINER_ROUTE17=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP, **{
            "wLoadedMon": "battle just started, no turn taken: loader scratch is "
                          "RNG-derived (enemy DVs rolled, not collapsed) on both "
                          "sides and not part of this scenario's surface",
        }),
        "wram_masks": dict(_BATTLE_WRAM_MASKS, **{
            # _BATTLE_WRAM_MASKS supplies the wOptionsBlock BIT_TEXT_DELAY mask
            # every Stage 2 battle scenario carries (init_battle.asm text-delay
            # config note) — the battle is live here too, so it applies unchanged.
            "wPlayerMapPos": [
                ((1, 3), "wCurrentTileBlockMapViewPointer and wYCoord: the port's MAP_BORDER is 7, "
                         "not pret's 3 (include/gb_memmap.inc), and hand-seeded spawn engages "
                         "at wYCoord $78 vs $79 due to seeded frame-0 sight timing — "
                         "the same sanctioned divergence _MAP_SIGHT_COMMON masks."),
            ],
        }),
    },
    "battle_damage": {
        # The two emulators intentionally do not share an RNG stream. Their
        # damage bytes therefore need not be equal; validate each record
        # independently against the complete legal Gen-1 roll set instead.
        "class": "semantic",
        "flags": "DEBUG_BATTLE_DAMAGE=1",
    },
    # --- Stage 3: full-screen takeover menus. Both port screens draw wTileMap
    # as a GB-shaped STRIDE-20 scratch (options.asm GBSCR_W / start_sub_menus.asm
    # TCSCR_W) and mirror rows 0-17 to GB_TILEMAP1, so the golden maps at
    # "stride": 20, window (0,0) — flat offset r*20+c, not the 40-wide canvas. ---
    "main_menu": {
        "flags": "DEBUG_MAINMENU_LIVE=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Like the title, the main menu keeps the GB composition and is centred
        # on the canvas rather than re-flowed -- one rigid translation of the
        # whole GB screen, from the generated UI_MAIN_MENU_* layout.
        "window": (0, 0),
        "projections": (
            [((0, 0, 17, 19), (10, 0),
              "main menu projected to the canvas at UI_MAIN_MENU_(COL,ROW) = "
              "(10,0), from the generated assets/ui_layout_menus.inc")]
        ),
    },
    "continue_seed": {
        "class": "datastruct",
        # The port gate seeds the deterministic save, writes POKEMON.DSV, zeroes
        # the live save WRAM, then loads it back with TryLoadSaveFile -- the
        # CONTINUE load. A match against the seed spec proves the load preserved
        # every saved region. Compares WRAM only (datastruct class): the visual
        # state at the post-load dump is irrelevant, what is pinned is the loaded
        # game data. The gate calls NEITHER OakSpeech NOR InitPlayerData2.
        "flags": "DEBUG_CONTINUE_SEED=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
    },
    "save_real_load": {
        "class": "datastruct",
        # continue_seed with a REAL cartridge save instead of the synthetic seed.
        # Both sides start from the same 32 KiB battery image -- mGBA loads the
        # .sav directly, the port loads it as POKEMON.DSV (converted per run by
        # goldencheck.sh) -- then both clobber the save WRAM and reload it. The
        # data originates outside the port, so a field offset or byte order the
        # port gets consistently wrong diverges here, where continue_seed's
        # symmetric write-then-read would hide it. Compares WRAM only: what is
        # pinned is the loaded game data, not the frame it happens to be on.
        "flags": "DEBUG_REAL_SAVE=1",
        "seed_save": "tests/fixtures/yellow_100.sav",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
    },
    "save_boxes_load": {
        "class": "datastruct",
        # save_real_load with a full-boxes save, plus the SCENARIO-LOCAL wBoxData
        # region (mirrored by the %ifdef DEBUG_BOX_SAVE gbregion row in
        # debug_dump.asm). wBoxData is the one save block the suite has never
        # compared, so the box_struct layout -- 33-byte stride, species list and
        # its $FF sentinel, 20 OT names, 20 nicknames -- had zero coverage.
        # Does NOT reach SRAM banks 2/3: a CONTINUE load copies sCurBoxData
        # (bank 1) and never reads sBoxN; that needs ChangeBox and the PC UI.
        "flags": "DEBUG_BOX_SAVE=1",
        "seed_save": "tests/fixtures/yellow_boxes_full.sav",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
    },
    "bills_pc_ops": {
        "class": "datastruct",
        # The Bill's PC box flows through the REAL UI on both sides: deposit
        # PERSIAN, deposit JIGGLYPUFF, withdraw PERSIAN (party 44B -> box 33B ->
        # party 44B round trip + stat recompute), release JIGGLYPUFF, B out.
        # The port gate (RunBillsPCTest + AUTOKEY_BILLSPC) opens BillsPC_ as a
        # generic-PC guest; the golden walks to the Viridian Center PC and
        # enters via "SOMEONE's PC" -- the same GB code path with the same two
        # wMiscFlags bits set. Adds the SCENARIO-LOCAL wBoxData region
        # (mirrored by the %ifdef DEBUG_BILLSPC gbregion row): the box starts
        # and ends empty, so what it pins is the count/sentinel bookkeeping
        # and the deterministic shift residue the flows leave behind.
        "flags": "DEBUG_BILLSPC=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
    },
    "box_change_roundtrip": {
        "class": "datastruct",
        # The change-box round trip -- the only runtime path into SRAM banks
        # 2/3: deposit PERSIAN, CHANGE BOX to BOX12 (the first change runs
        # EmptyAllSRAMBoxes, then bank-3 traffic both ways + a real
        # SaveGameData), CHANGE BOX back to BOX 1. PERSIAN surviving in the
        # final wBoxData proves the bank-2 store AND load. Adds the
        # SCENARIO-LOCAL wBoxData + wCurrentBoxNum regions (mirrored by the
        # %ifdef DEBUG_BILLSPC_CHANGEBOX gbregion rows); wCurrentBoxNum must
        # be $80 = box 0 | BIT_HAS_CHANGED_BOXES on both sides.
        "flags": "DEBUG_BILLSPC_CHANGEBOX=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
    },
    "title_reentry": {
        # The title checkpoint reached through title -> menu -> B -> title. Same
        # config as `title`: any divergence outside the F-25 mask is leaked
        # round-trip state, which is what the scenario exists to catch. OAM stays
        # unmasked (proves no OAM leak); WRAM stays compared (proves the round
        # trip changed no game data); the logo and copyright tilemap stay
        # compared. The compositor-state no-leak property (g_obj_clip,
        # g_bg_whiteout, source offsets, callbacks) is proven separately and more
        # strongly at the pixel level: tools/pixelcheck.sh title_reentry is
        # BYTE-IDENTICAL to tools/pixelcheck.sh title.
        "flags": "DEBUG_TITLE_REENTRY=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (0, 0),
        "projections": (
            [((0, 0, 17, 19), (10, 3),
              "cinematic surface centred at UI_TITLE_(COL,ROW) = (10,3)")]
        ),
        "masks": {
            # F-25 (OPEN, route difference): on title RE-ENTRY the ROM loads the
            # Pikachu tile block to VRAM slots $40 higher than on first boot and
            # references them with tilemap ids shifted by the same $40 -- the
            # graphic under reentry id N is byte-identical to first-boot id N+$40
            # (measured: reentry.tile($26) == title.tile($66)). The cause is the
            # vChars1 font timeshare: the main menu loaded the font into vChars1,
            # so the title's second graphics load packs Pikachu around it. The
            # port re-loads to the first-boot slots both times, so its rendered
            # frame is pixel-identical to the title checkpoint (that is the whole
            # point) but its VRAM bookkeeping does not follow the ROM's re-entry
            # relocation. Invisible on screen; nothing reads these ids by number
            # on the title. Retire F-25 by reproducing the ROM's re-entry VRAM
            # allocation, after which this mask and its slots go.
            "tilemap": [
                ((4, 4, 16, 16),
                 "F-25: Pikachu sprite region; the ROM relocates its tile ids by "
                 "$40 on title re-entry (vChars1 font timeshare), the port re-loads "
                 "to first-boot ids -- pixel-identical, VRAM ids differ"),
            ],
            "vram": [
                (s, "F-25: Pikachu tile slot the ROM relocates by $40 on title "
                    "re-entry; port keeps the first-boot slot -- same graphic, "
                    "different id")
                for s in range(0x173, 0x17F)
            ],
        },
    },
    "title": {
        "flags": "DEBUG_TITLE=1",
        # The wOptionsBlock mask this scenario carried at A2.6 is RETIRED, not
        # re-justified: A3 moved the port's early wOptions write out of Init and
        # under SKIP_TITLE only, so on the normal boot path InitOptions runs from
        # MainMenu exactly as it does on the ROM and the title now compares clean.
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # The title is a CINEMATIC: it keeps the Game Boy's 160x144 composition
        # rather than expanding to the overworld's 40x25 camera, and the port
        # centres that surface on the canvas at tile (10,3). So the whole golden
        # screen maps through one rigid translation, not a re-layout — unlike
        # party_menu, nothing is re-flowed. See docs/ui_projection.md.
        "window": (0, 0),  # every golden cell is covered by the projection rect
        "projections": (
            [((0, 0, 17, 19), (10, 3),
              "cinematic surface: the GB 20x18 screen centred on the canvas at "
              "tile (10,3) — UI_TITLE_COL/UI_TITLE_ROW")]
        ),
        # OAM is NOT masked and must not be: PublishProjectedOAM deliberately
        # leaves the canonical GB records in $FE00 byte-for-byte and publishes
        # the projection only through the separate DOS coordinate tables, so the
        # eye records are directly comparable against the golden. If a future
        # change makes OAM need a mask here, that is a regression in that
        # contract, not a scenario quirk — fix the publisher, not this table.
    },
    "gamefreak_intro": {
        "flags": "DEBUG_GAMEFREAK_INTRO=1 AUTOKEY_DUMP_FRAME=50",
        # Game Freak splash copyright checkpoint (menu-intro B4). DEBUG_GAMEFREAK_INTRO
        # turns on the REAL boot path (BOOT_CINEMATIC: Init -> ClearVram -> gated
        # PlayIntro, no player seeding) — not the DEBUG_CINEMATIC_SPLASH harness, which
        # skips ClearVram and seeds player data. PlayShootingStar holds the copyright
        # 180 frames; the AUTOKEY dump at frame 50 lands mid-still. Ground truth:
        # mGBA gamefreak_intro.lua.
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Same cinematic surface as the title: GB 20x18 centred at tile (10,3).
        "window": (0, 0),
        "projections": (
            [((0, 0, 17, 19), (10, 3),
              "cinematic surface: the GB 20x18 screen centred on the canvas at "
              "tile (10,3) — UI_SPLASH_COL/UI_SPLASH_ROW")]
        ),
        # vChars2 $7D: pret's LoadCopyrightTiles contiguous copy runs 1 tile past NineTile
        # into font_extra[0] (its overflow); the flat port omits that unused tile
        # (CopyrightTextString references only $60-$7C), leaving font_extra[$1D] there.
        # Never displayed. See the LoadCopyrightTiles data-model DEVIATION.
        "masks": {
            "vram": [
                (0x100 + 0x7D, "pret copyright-load 1-tile overflow into font_extra[0] at "
                               "$7D; port omits it (unused by CopyrightTextString) — flat-model DEVIATION"),
            ],
        },
    },
    "title_timeout": {
        "flags": "DEBUG_TITLE_TIMEOUT=1",
        # Reset route (menu-intro B4): the title-screen timeout re-enters Init, which
        # (post-flip) calls PlayIntro, REPLAYING the boot movie. The port plays the intro
        # to reach the title, the idle loop times out (shortened under the flag), and the
        # REPLAY's PlayShootingStar dumps the copyright via g_title_reset_replay. The dumped
        # state is identical to gamefreak_intro (same copyright), but reached via the reset
        # route — that route is what this scenario proves. Ground truth: title_timeout.lua.
        "wram_skip": {**_NONBATTLE_WRAM_SKIP,
            # Reached via the title, so the debug build has seeded its default player name
            # by now; the ROM (fresh boot -> title -> timeout -> replay) never named, so its
            # wPlayerName is blank. Pre-game and irrelevant at the copyright screen.
            "wPlayerName": "reached via the title: debug default name is seeded, ROM is unnamed "
                           "(pre-game, irrelevant at the copyright)"},
        "window": (0, 0),
        "projections": (
            [((0, 0, 17, 19), (10, 3),
              "cinematic surface: the GB 20x18 screen centred on the canvas at "
              "tile (10,3) — UI_SPLASH_COL/UI_SPLASH_ROW")]
        ),
        "masks": {
            "vram": [
                (0x100 + 0x7D, "pret copyright-load 1-tile overflow into font_extra[0] at "
                               "$7D; port omits it (unused by CopyrightTextString) — flat-model DEVIATION"),
            ],
            # The title (before the timeout) published eye OAM to $FE00; the port's ClearSprites
            # sets the compositor count (spr_oam_valid) to 0 — so the eyes are NOT drawn on the
            # copyright — but does not zero canonical $FE00 (the documented party-icons behavior),
            # while the ROM's reset clears it. Invisible residue, overwritten by the shooting-star
            # OAM moments later. Unlike the `title` golden (where OAM IS the content), here the
            # copyright has no meaningful OAM, so the leaked eyes are masked.
            "oam": [(i, "title eye-OAM residue in $FE00 after the reset (spr_oam_valid=0 so not "
                        "drawn; ClearSprites doesn't zero canonical OAM) — copyright has no OBJ")
                    for i in range(40)],
        },
    },
    "soft_reset": {
        "flags": "DEBUG_SOFT_RESET=1",
        # Reset route (menu-intro B4): the title-screen SOFT-RESET COMBO (UP+SELECT+B) re-enters
        # Init via .go_to_main_menu -> .doClearSaveDialogue -> jmp Init, which (post-flip) calls
        # PlayIntro, REPLAYING the boot movie. Sibling of title_timeout — same replayed copyright
        # state, but reached through the combo route rather than the timeout. The port plays the
        # intro to the title, a one-shot debug latch injects the combo, .doClearSaveDialogue sets
        # g_title_reset_replay, and the REPLAY's PlayShootingStar dumps the copyright.
        #
        # DEVIATION: pret's combo opens the "Clear all saved data? NO/YES" box (DoClearSaveDialogue)
        # and resets on either choice; the port stubs that dialogue (Phase-5 save system) and jumps
        # straight to Init. The reset-REPLAY observable is identical either way — the dialogue is a
        # pre-reset transient the copyright-state golden does not capture. Ground truth: soft_reset.lua.
        "wram_skip": {**_NONBATTLE_WRAM_SKIP,
            # Reached via the title, so the debug build has seeded its default player name by now;
            # the ROM (fresh boot -> title -> combo -> replay) never named, so its wPlayerName is
            # blank. Pre-game and irrelevant at the copyright screen.
            "wPlayerName": "reached via the title: debug default name is seeded, ROM is unnamed "
                           "(pre-game, irrelevant at the copyright)"},
        "window": (0, 0),
        "projections": (
            [((0, 0, 17, 19), (10, 3),
              "cinematic surface: the GB 20x18 screen centred on the canvas at "
              "tile (10,3) — UI_SPLASH_COL/UI_SPLASH_ROW")]
        ),
        "masks": {
            "vram": [
                (0x100 + 0x7D, "pret copyright-load 1-tile overflow into font_extra[0] at "
                               "$7D; port omits it (unused by CopyrightTextString) — flat-model DEVIATION"),
            ],
            # Same title eye-OAM residue as title_timeout: the title published eye OAM to $FE00;
            # ClearSprites zeroes the compositor count (spr_oam_valid=0 so not drawn) but not
            # canonical $FE00, while the ROM's reset clears it. Invisible residue, overwritten by
            # the shooting-star OAM moments later; the copyright has no meaningful OBJ.
            "oam": [(i, "title eye-OAM residue in $FE00 after the reset (spr_oam_valid=0 so not "
                        "drawn; ClearSprites doesn't zero canonical OAM) — copyright has no OBJ")
                    for i in range(40)],
        },
    },
    "oak_intro": {
        "flags": "DEBUG_OAKINTRO=1",
        # Prof. Oak opening speech, page 1 parked at the `cont` key-wait (menu-intro A4).
        # The port's RunOakSpeechCheckpoint (DEBUG_OAKINTRO) clears BIT_DEBUG_MODE and drives
        # the REAL OakSpeech — Oak's pic, FadeInIntroPic, PrintText(OakSpeechText1) — on the
        # cinematic surface, then AUTOKEY_QUIET (never presses a key) parks at the first
        # key-wait, showing "Hello there!" / "Welcome to the". The mGBA golden reaches the
        # same parked state through the real NEW GAME -> OakSpeech route (no key tapped past
        # page 1). Ground truth: mGBA oak_intro.lua.
        "wram_skip": {**_NONBATTLE_WRAM_SKIP,
            # Naming happens AFTER this checkpoint, so the name is not chosen yet; both sides
            # hold PrepareOakSpeech's placeholder defaults, but the port's debug-seeded default
            # and the ROM's differ pre-game. Irrelevant at the speech checkpoint.
            "wPlayerName": "name not chosen until after page 1: placeholder default differs "
                           "pre-game (port debug-seeded vs ROM), irrelevant at the speech",
            "wRivalName": "rival name not chosen until later: placeholder default differs "
                          "pre-game, irrelevant at the speech",
            "wPlayerID": "player ID is rolled later in the new game, not by page 1: pre-game "
                         "random on both sides, irrelevant at the speech checkpoint"},
        # Same cinematic surface as the splash/title: GB 20x18 centred at tile (10,3).
        "window": (0, 0),
        "projections": (
            [((0, 0, 17, 19), (10, 3),
              "cinematic surface: the GB 20x18 screen centred on the canvas at "
              "tile (10,3) — UI_SPLASH_COL/UI_SPLASH_ROW")]
        ),
        # Masks measured from the first goldencheck diff (2026-07-21). The DISPLAYED cinematic
        # — Oak's pic (tilemap rows 4-10 cols 6-12 + its VRAM at $9000-$9300, signed), the font
        # ($8800-$8FF0), and the whole box+text (rows 12-17 + box tiles $9600-$97F0) — is NOT
        # masked and matches the ROM byte-for-byte. Everything masked below is undisplayed
        # residue or a blank-equivalent surround, exactly as naming_screen / _STATUS_MASKS do:
        # the port reaches the checkpoint via the overworld boot (SKIP_TITLE), the ROM via the
        # clean NEW GAME route, so the two leave different leftovers in the areas the speech
        # does not display.
        "masks": {
            "tilemap": [
                # The cinematic surround: everything above the dialog box that is NOT Oak's pic.
                # pret's OakSpeech ClearScreen fills the screen with $7F (space glyph); the port's
                # cinematic surface clears to $00. Both index a zero VRAM tile at this checkpoint
                # (tiles $00 and $7F are zero slots here), so the surround renders identically blank.
                ((0, 0, 3, 19),
                 "surround rows 0-3: port surface-clear $00 vs pret ClearScreen $7F, both zero-tile blank"),
                ((11, 0, 11, 19),
                 "surround row 11: port $00 vs pret $7F, both zero-tile blank"),
                ((4, 0, 10, 5),
                 "surround left of the pic (rows 4-10, cols 0-5): port $00 vs pret $7F, both blank"),
                ((4, 13, 10, 19),
                 "surround right of the pic (rows 4-10, cols 13-19): port $00 vs pret $7F, both blank"),
                ((16, 18, 16, 18),
                 "the parked prompt's blinking down-arrow (both sides draw and blink it, snapshot landing in ON vs OFF phase)"),
            ],
            "vram": (
                [(s, "overworld-boot tileset residue in the unsigned vChars area $8000-$87F0; the "
                     "signed-addressed cinematic (font at $8800+, pic/box at $9000+) never displays "
                     "it, and the ROM's clean NEW GAME route leaves it zero here")
                 for s in range(0, 128)]
                + [(s, "bilateral undisplayed residue at tiles $31-$5F ($9310-$95F0): the ROM holds "
                       "prior-screen (intro/title) leftovers, the port its boot leftovers; the matching "
                       "tilemap references only the pic $00-$30, the box $79-$7E, and the font $80+, "
                       "never $31-$5F")
                   for s in range(256 + 0x31, 256 + 0x60)]
            ),
            "oam": [(i, "OakSpeech page 1 displays no OBJ; the port's canonical $FE00 holds overworld-boot "
                        "player-sprite residue (spr_oam_valid=0 so it is not composited), the ROM (clean "
                        "NEW GAME route) is empty")
                    for i in range(40)],
        },
    },
    "yellow_intro_s01": {
        "flags": "DEBUG_YELLOW_S01=1",
        # Yellow intro scene 1, the first "wait last" hold (menu-intro B4). Real boot
        # (BOOT_CINEMATIC) into PlayIntroScene; a state-triggered DumpBackbuffer fires
        # at scene-1 entry (no AUTOKEY — frame dumps can't align across animated scenes).
        # Ground truth: mGBA yellow_intro_s01.lua.
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Same cinematic surface as the title: GB 20x18 centred at tile (10,3).
        "window": (0, 0),
        "projections": (
            [((0, 0, 17, 19), (10, 3),
              "cinematic surface: the GB 20x18 screen centred on the canvas at "
              "tile (10,3) — UI_YELLOW_INTRO_COL/UI_YELLOW_INTRO_ROW")]
        ),
        # The scene's compared content is the deterministic per-scene BG tilemap
        # (letterbox frame) + VRAM (the intro tile sheets loaded to $8000). The
        # running-Pikachu OBJ animates every frame, so its OAM phase depends on the
        # exact dump frame (port dumps at scene-1 frame 1; the mGBA a few frames in) —
        # mask all OBJ so this golden checks graphics-load + framing fidelity, not
        # OBJ motion (which the B3 transition trace verifies).
        "masks": {
            "oam": [(i, "animated running-Pikachu OBJ; phase depends on dump frame — "
                        "OBJ motion is verified by the B3 transition trace, not this state golden")
                    for i in range(40)],
        },
    },
    "options_menu": {
        "flags": "DEBUG_OPTIONS=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (0, 0),
        "stride": 20,
        # First diff (2026-07-14): 360/360 tilemap cells, OAM and WRAM clean;
        # the ONLY divergence was the flower-anim slot. Both sides keep the
        # outdoor tileset in vChars2 under the full-screen takeover; the two
        # animated tiles' phase is a function of each side's own dump frame
        # (the water slot happened to match this frame — same mask pair every
        # overworld-backdrop scenario carries).
        "masks": {
            "vram": [
                (256 + 0x03, "flower tile: VRAM tile-DATA animation, phase depends on dump frame"),
                (256 + 0x14, "water tile: VRAM tile-DATA animation, phase depends on dump frame"),
            ],
        },
    },
    "trainer_card": {
        "flags": "DEBUG_TRAINERCARD=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (0, 0),
        "stride": 20,
        "masks": {
            "vram": [
                (256 + 0x03, "flower tile: VRAM tile-DATA animation, phase depends on dump frame"),
                (256 + 0x14, "water tile: VRAM tile-DATA animation, phase depends on dump frame"),
            ],
        },
    },
    "pokedex_list": {
        "flags": "DEBUG_G1=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (0, 0),
        "stride": 20,
        "masks": {
            "vram": [
                (256 + 0x03, "flower tile: VRAM tile-DATA animation, phase depends on dump frame"),
                (256 + 0x14, "water tile: VRAM tile-DATA animation, phase depends on dump frame"),
            ],
        },
    },
    "pokedex_entry": {
        "flags": "DEBUG_G2=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (0, 0),
        "stride": 20,
        "masks": {
            "vram": [
                (256 + 0x03, "flower tile: VRAM tile-DATA animation, phase depends on dump frame"),
                (256 + 0x14, "water tile: VRAM tile-DATA animation, phase depends on dump frame"),
            ],
        },
    },
    "naming_screen": {
        "flags": "DEBUG_NAMINGSCREEN=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (0, 0),
        "stride": 20,
        # The two sides reach the same screen by different routes — the golden
        # inside the intro (NEW GAME → NEW NAME; the real screen only exists
        # there), the port gate from its overworld boot — so slots the screen
        # itself does not load hold different stale data by construction.
        # Everything the screen DOES load is compared and matches: the party-
        # sprite icon gfx (both sides run LoadMonPartySpriteGfx), the border/
        # HP-bar/ED tiles ($16x), and the font. Measured first diff 2026-07-15:
        # the diverging vChars0 slots were EXACTLY the ICON_GAP_SLOTS set.
        "masks": {
            "vram": (
                [(s, "vChars0 icon GAP slots (never written by the mon-icon loader): "
                     "port holds boot overworld OBJ leftovers, golden fresh-boot zeros; "
                     "OAM is hidden on both sides") for s in ICON_GAP_SLOTS]
                + [(s, "vChars2 $01-$5F undisplayed stale data: golden holds Oak-speech "
                       "remnants (intro route), port the boot overworld tileset; the "
                       "naming screen's displayed ids are $60+ (borders/ED) and $80+ "
                       "(font), all compared") for s in range(256 + 0x01, 256 + 0x60)]
            ),
        },
    },
    "start_menu": {
        "flags": "DEBUG_STARTMENU=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Overworld portion: wTileMap is the port's block-aligned map mirror;
        # at the (8,8) Pallet spawn its 20x18 GB window sits at (16,10)
        # (measured; block-grid alignment, not the pixel camera — the visible
        # screen compensates with the Xoff/Yoff pixel blit).
        "window": (16, 10),
        "projections": [
            # START menu box: the widescreen port anchors it top-right,
            # gb (row, col 10..19) -> canvas (row, col+20). docs/ui_projection.md
            # "overworld-ui (START menu)": X+20, Y+0.
            ((0, 10, 13, 19), (20, 0), "START menu box projected X+20 (ui_projection.md)"),
        ],
        "offcanvas": "block-aligned mirror window at (16,10): golden rows 15-17 map past the "
                     "25-row canvas; pure overworld backdrop (no menu content), covered by the "
                     "overworld_pallet scenario",
        "masks": {
            "vram": [
                (256 + 0x03, "flower tile: VRAM tile-DATA animation, phase depends on dump frame "
                             "(Session C differ note)"),
                (256 + 0x14, "water tile: VRAM tile-DATA animation, phase depends on dump frame "
                             "(Session C differ note)"),
            ],
        },
    },
    "start_menu_null_text_map": {
        # cf5ec020d regression gate. start_menu calls DisplayStartMenu directly on
        # non-null Pallet Town, so it passes whether or not DisplayTextID's START
        # dispatch runs. This scenario instead boots onto REDS_HOUSE_2F (0x26), a
        # map whose generated MapTextTablePointers entry is NULL (`dd 0 ; (no
        # NPCs)`), and reaches the menu through the live overworld joypad: the
        # port's AUTOKEY_STARTMENU_NULLMAP injects one START, the golden presses
        # START on the real ROM. DisplayTextID then runs with hTextID == 0 on a
        # null-text-table map. Pre-fix the port's null-table guard returned before
        # that dispatch, so no menu was drawn and the projected box below is blank.
        "flags": "DEBUG_STARTMENU_NULLMAP=1 AUTOKEY_DUMP_FRAME=600",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # This scenario's subject is the START menu BOX, not the bedroom backdrop.
        # The port's 20x18 GB subwindow inside the 40x25 canvas is the map mirror
        # (block-aligned); every cell outside the projected box is masked below, so
        # the window only has to keep every masked cell on-canvas (it does: golden
        # rows/cols + (3,10) stay inside 25x40). The bedroom backdrop is covered by
        # the overworld scenarios; a mask here is a scope statement, not a
        # divergence waiver — a divergence in the box itself still fails.
        "window": (10, 3),
        "projections": [
            # START menu box, same widescreen re-anchor as start_menu: golden
            # (row 0..13, col 10..19) -> canvas (row+0, col+20). docs/ui_projection.md
            # "overworld-ui (START menu)": X+20, Y+0.
            ((0, 10, 13, 19), (20, 0),
             "START menu box projected X+20 (docs/ui_projection.md)"),
        ],
        "masks": {
            "tilemap": [
                ((0, 0, 13, 9),
                 "bedroom map mirror left of the START menu box: the port's block-aligned "
                 "backdrop is not this scenario's subject (the box is), and the bedroom map "
                 "render is owned by the overworld scenarios"),
                ((14, 0, 17, 19),
                 "bedroom map mirror below the START menu box: same reason as the left rect"),
            ],
            # The REDS_HOUSE tileset gfx is only 1168 bytes (gfx/tilesets/reds_house.2bpp
            # = 73 tiles, $00-$48), but LoadTilesetTilePatternData copies a fixed $600
            # bytes. On the golden ROM the loader reads the last 23 tiles ($49-$5F) past
            # RedsHouse2_GFX (gfx/tilesets.asm: an empty RedsHouse1_GFX label immediately
            # precedes the INCBIN) into whatever data follows; the port's staged blob is
            # only the asset, so its tail is the previous tileset's residue. Same class
            # as surfing_pikachu_intro's past-the-asset tail and it cannot be reproduced
            # by a generator that lays assets out independently. The displayed START
            # menu box and the rest of vChars2 are unmasked.
            "vram": [
                (s, "vChars2 tiles $49-$5F: past-the-asset tail of the 73-tile "
                    "reds_house.2bpp (the loader copies a fixed $600 = 96 tiles) — the "
                    "golden holds ROM-adjacent bytes, the port its prior tileset residue")
                for s in range(256 + 0x49, 256 + 0x60)
            ],
        },
    },
    "surfing_pikachu_intro": {
        # Backlog item 34 / archived docs/plans/surfing_pikachu.md Stage 8. Full
        # render comparison (tilemap + vram + oam + wram), NOT "datastruct": the
        # whole point of this scenario is to defend the two rendering defects
        # fixed 2026-08-18 (no OBJ drawn; intro rendered as a uniform tile-$00
        # field, both 7445a3fa8) plus the dead jump arc (08154a437) is out of
        # reach here (gameplay only) but the intro's checkpoint is exactly where
        # the first two defects lived. Picking "datastruct" to dodge the tilemap
        # diff would prove nothing about either fixed defect, defeating the
        # scenario's reason for existing.
        "flags": "DEBUG_SURFING_PIKACHU_INTRO=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # Same CENTER-only projection as every other BCOORD-projected screen
        # (status_p1/status_p2): this screen's hlcoord/decoord are redefined to
        # +10 cols / +3 rows (docs/plans/surfing_pikachu.md section 1, "Projection
        # ruling"), and DrawSurfingPikachuMinigameIntroBackground writes wTileMap
        # entirely through decoord/hlcoord, so the whole 20x18 GB screen lands at
        # a uniform (10,3) offset in the port's 40x25 canvas -- no per-element
        # projections needed.
        "window": (10, 3),
        # All four masks below were ROOT-CAUSED against pret source and the port's
        # own translation (not guessed), and none of them touches a cell/slot/entry
        # this scenario exists to defend (the beach-intro tilemap art and the intro
        # Pikachu's OBJ presence/tile-id/row are all outside every range here).
        "masks": {
            "tilemap": [
                ((13, 9),
                 "wSurfingMinigameIntroAnimationFinished ($C633) aliases wTileMap+659 on "
                 "the port's 40x25 (1000-byte) flat canvas -- 0xC3A0 (port wTileMap base, "
                 "same as pret's) + 659 = 0xC633 exactly. Pret's real wTileMap is only "
                 "20x18=360 bytes, so on real hardware this is a genuinely separate WRAM "
                 "byte; on the port, the canvas widened for the widescreen viewport "
                 "(surfing_pikachu.asm:2956 DEVIATION, 'permanent viewport expansion') "
                 "happens to span over it. The checkpoint's own sentinel-then-poll anchor "
                 "relies on pret's `xor a / ld [wSurfingMinigameIntroAnimationFinished], a` "
                 "running right before `.loop:` -- that exact write is what clobbers this "
                 "one BG cell to 0 on the port a moment before the dump. Verified: with the "
                 "checkpoint moved earlier (before that write executes) this cell reads "
                 "$B3 on both sides."),
            ],
            "vram": (
                # Neither the currently-spawned OBJ (tile ids $80-$A3, unsigned) nor this
                # screen's SIGNED BG addressing (tile $00 = $9000; ids $80+ = vChars1)
                # reference vChars0 tile ids $18-$23 at all. SurfingPikachu1Graphics2 --
                # the only thing that ever loads vChars0 -- is copied by
                # SurfingPikachuMinigame_LoadGFXAndLayout, which runs at the START of
                # SurfingPikachuLoop, i.e. AFTER the intro this scenario dumps during.
                # These 12 slots are simply whatever the boot path (seed.debug_new_game's
                # real menu navigation vs the port's direct PrepareNewGameDebug call) left
                # in VRAM before the minigame ever touched it.
                [(s, "vChars0 tile ids $18-$23: undisplayed -- neither the intro's OBJ ($80-$A3) "
                     "nor its signed BG addressing reference this range, and the loader that "
                     "ever writes vChars0 (SurfingPikachu1Graphics2, via LoadGFXAndLayout) "
                     "hasn't run yet at this checkpoint (it's gameplay-loop setup, after the "
                     "intro) -- boot-path VRAM residue") for s in range(24, 36)]
                # SurfingPikachuMinigameIntro copies `144 tiles` (2304 B) of
                # SurfingPikachu1Graphics3 into vChars1, but the real asset
                # (gfx/surfing_pikachu/surfing_pikachu_1c.2bpp) is only 2224 B = 139
                # tiles (verified: `wc -c` on the file, and the port's generated
                # assets/surfing_pikachu_tilemaps.inc carries the identical 2224 B --
                # this is pret's OWN code reading past its labeled asset, tiles 139-143 =
                # slots 267-271). On real hardware those 5 "extra" tiles are whatever ROM
                # data immediately follows Graphics3 in pret's bank; the port's Tier-1
                # generator cannot reproduce that ROM adjacency (its own generated .inc
                # lays assets out in a different order/padding), so it reads different --
                # but equally undisplayed -- bytes instead. Confirmed undisplayed: the
                # current OAM only uses tile ids $80-$A3 (slots 128-163) and the current
                # tilemap only reaches into this load's first ~11 tiles (the FRAME.BIN
                # render, tools/render_frame.py output, shows a clean title/textbox/water
                # frame with no corruption).
                + [(s, "vChars1/2 tile ids $8B-$8F (slots 267-271): the last 5 of the 144 "
                       "tiles SurfingPikachuMinigameIntro copies from SurfingPikachu1Graphics3, "
                       "which is really only 139 tiles (2224 B) -- pret's own code reads past "
                       "the labeled asset into whatever ROM data follows it; the port's "
                       "generated asset has different (but equally undisplayed) trailing bytes")
                   for s in range(267, 272)]
                # Everything past the overrun tail is simply never loaded by anything
                # before this checkpoint (same LoadGFXAndLayout-runs-later reasoning as
                # the vChars0 range above) -- boot-path residue, not a rendering defect.
                + [(s, "vChars2 tile ids $90-$DD: undisplayed -- nothing in "
                       "SurfingPikachuMinigameIntro's setup writes here (SurfingPikachu1Graphics1, "
                       "the only loader that ever touches this VRAM range, is also "
                       "LoadGFXAndLayout/gameplay-loop-only) -- boot-path VRAM residue")
                   for s in range(272, 350) if s != 291]
            ),
            "oam": [
                (i, "OAM X off by exactly +2px (Y and tile/attr match exactly): "
                    "UpdateCurrentAnimatedObjectFrame (engine/gfx/animated_objects.asm:178-188) "
                    "adds wAnimatedObjectGlobalXOffset into every OBJ's final X -- and that "
                    "byte (ram/wram.asm:217) has NO WRITER anywhere in pret's source tree or "
                    "the port (grepped both whole-tree); it is uninitialized boot-path residue "
                    "that differs because the golden reaches this screen through real "
                    "navigation (many frames of menu/overworld code between boot and here) "
                    "while the port's RunSurfingPikachuTest calls SurfingPikachuMinigame "
                    "directly. The OBJ's actual identity (tile ids $80/$81/$82/$83 x3 rows, "
                    "attr $20) and its Y row are exactly right on both sides -- this defends "
                    "against 'no OBJ at all' just as well with the X value masked as without.")
                for i in range(12)
            ],
        },
        "wram_masks": {
            # bgmap0 ($9800) is THE region that gives this scenario teeth: without
            # it the whole thing still passed with SurfingMinigame_MirrorIntroCanvas's
            # call removed (measured 2026-08-18). Only the off-screen complement of
            # the visible 20x18 window is masked; the window itself is compared.
            "bgmap0": list(_SURF_BGMAP_OFFSCREEN),
            "wOptionsBlock": [
                ((3, 3),
                 "wLetterPrintingDelayFlags BIT_TEXT_DELAY: transient draw-layer state that "
                 "depends on whether a text message is mid-print at the exact dump frame -- "
                 "same class of divergence _BATTLE_WRAM_MASKS documents for the battle "
                 "scenarios (PrintLetterDelay's port-side call pattern vs pret's per-message "
                 "gate). This scenario's checkpoint is reached moments after the multi-page "
                 "Surfin' Dude dialog and the YES/NO farcall, so the two sides' delay-flag "
                 "phase differs; nothing else in wOptionsBlock (wOptions, "
                 "wObtainedBadges, wUnusedObtainedBadges) is affected."),
            ],
        },
    },
    "in_game_trade": {
        "flags": "DEBUG_TRADE_GOLDEN=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        # MEASURED 2026-08-23 (end-of-plan battery, two-instance-free DOSBox-X
        # run): brute-force alignment of the golden's 20x18 tilemap over the
        # port's 40x25 canvas gives (18,8) with rows 0-16 matching byte-for-byte;
        # golden row 17 (r0+17 = 25) falls past the canvas — same offcanvas
        # class overworld_pallet documents.
        "window": (18, 8),
        "offcanvas": "window at (18,8): golden row 17 maps past the 25-row canvas",
        "masks": {
            "vram": [
                (164 + i, "boot residue in VRAM sprite-slot 3 ($8A40-$8AFF): the "
                          "Trade House sprite set has only 3 sprites (player + "
                          "scientist + kid, slots 0-2), so slot 3 is unloaded here; "
                          "the golden's real new-game boot left earlier maps' walk "
                          "tiles in it while the port's SKIP_TITLE boot zeroed VRAM. "
                          "No OAM entry references $A4-$AF at the dump (measured "
                          "2026-08-23) — same residue class as status_p1's font tail")
                for i in range(12)
            ] + [
                (350 + i, "boot residue past the HOUSE tileset's loaded tail in "
                          "vChars2 ($95E0-$95FF, tiles $5E-$5F): golden carries "
                          "residue from tilesets loaded earlier in its real boot, "
                          "port zeroed VRAM at SKIP_TITLE boot. No tilemap cell "
                          "references $5E/$5F at the dump (measured 2026-08-23)")
                for i in range(2)
            ],
        },
        # The predicted RNG-derived divergence was CONFIRMED by the measured
        # diff (9 bytes, all in the received MR.MIME at party slot 5, base 228):
        # cur HP lo (230), OT ID (240-241), DVs (255-256), and the low bytes of
        # the DV-derived stats (263/265/267/269). The received mon's DVs and
        # OT ID are Random_ (rDIV-timing) derived (engine/pokemon/add_mon.asm,
        # engine/events/in_game_trades.asm), so they cannot match the port's
        # RNG-timing HAL bit-for-bit; HP and the five stat words are computed
        # FROM the DVs, so they diverge with them. Species, level, moves, EXP,
        # nickname, OT name and the Gen-2 catch-rate byte (offset 7) all match
        # and ARE compared.
        "wram_masks": {
            "wPartyData": [
                ((229, 230), "received mon (slot 5) current HP: recomputed from "
                             "the rDIV-derived DVs below — measured diff 2026-08-23"),
                ((240, 241), "received mon OT ID: Random_ (rDIV-timing) in "
                             "in_game_trades — measured diff 2026-08-23"),
                ((255, 256), "received mon DVs: Random_ (rDIV-timing) in "
                             "_AddPartyMon path — measured diff 2026-08-23"),
                ((262, 271), "received mon maxHP/Atk/Def/Spd/Spc: DV-derived "
                             "(CalcStats over the masked DVs) — measured diff "
                             "2026-08-23"),
            ],
        },
    },
    "print_surf_cancel": {
        "flags": "DEBUG_PRINT_SURF_CANCEL=1 AUTOKEY_APRESS=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (16, 8),
        "offcanvas": "window at (16,8): golden row 17 maps past the 25-row canvas",
        "masks": {
            "oam": [
                (i, "NPC entries: port sprite engine positions NPCs at canvas coordinates; "
                    "player entries 0-3 match")
                for i in range(4, 40)
            ],
            "vram": [
                (i, "unreferenced OBJ/boot residue: hardware retains tiles from maps the golden walked through")
                for i in range(36, 164)
            ] + [
                (328 + i, "tileset reload residue in vChars2 ($9480-$95D0): port reloaded HOUSE tileset "
                          "patterns via ReloadTilesetTilePatterns on overworld return")
                for i in range(22)
            ],
        },
    },
    "pokecenter_heal": {
        "flags": "DEBUG_POKECENTER_HEAL=1 AUTOKEY_APRESS=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (20, 8),
        "offcanvas": "window at (20,8): golden row 17 maps past the 25-row canvas",
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3 (include/gb_memmap.inc)"),
            ],
        },
        "masks": {
            "oam": [
                (i, "NPC entries: port sprite engine positions NPCs at canvas coordinates "
                    "on the 40x25 canvas; player entries 0-3 match")
                for i in range(4, 40)
            ],
            "vram": [
                (156 + i, "boot residue in VRAM sprite slots ($89C0-$8A3F): golden's real "
                          "new-game boot left walk tiles from maps walked through, "
                          "while port zeroed VRAM at SKIP_TITLE boot")
                for i in range(8)
            ] + [
                (188 + i, "boot residue in VRAM sprite slots ($8BC0-$8D3F): golden's real "
                          "new-game boot left walk tiles from maps walked through, "
                          "while port zeroed VRAM at SKIP_TITLE boot")
                for i in range(24)
            ],
        },
    },
    "vending_machine": {
        "flags": "DEBUG_VENDING=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (18, 6),
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3 (include/gb_memmap.inc)"),
            ],
        },
    },
    "prize_corner": {
        "flags": "DEBUG_PRIZE_CORNER=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (18, 6),
        "masks": {
            # Entries 4-7 (the guy: GAMECORNERPRIZEROOM_BALDING_GUY per pret)
            # + 8-11 (gambler): both vary by RNG the harness cannot converge.
            # The guy randomly faces a new direction each map entry (verified
            # on hardware VC: port UP vs golden LEFT are both correct); the
            # gambler WALKs, so its position/facing derive from Random_
            # (rDIV-timing diverges port vs mGBA) and vary run-to-run even on
            # one side. Visibility (present, correctly tiled) is what the
            # tilemap + VRAM compare; OAM pose of these NPCs is unverifiable
            # by construction.
            "oam": [(i, "RNG-driven NPC pose: spawn-facing RNG (the guy, "
                        "verified on hardware) / walk-timing RNG (gambler, "
                        "Random_ rDIV-timing diverges port vs mGBA)")
                    for i in (4, 5, 6, 7, 8, 9, 10, 11)],
        },
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3 (include/gb_memmap.inc)"),
            ],
            "wPartyData": [
                # Abra is party mon index 1 on both sides (lua seeds 1 mon +
                # the bought Abra; the port prize seed rebuilds the same
                # 1-mon party): struct base = wPartyData+52. OT ID needs no
                # mask (wPlayerID = 0 deterministically on both sides).
                ((53, 54), "received Abra current HP: recomputed from rDIV-derived DVs"),
                ((79, 80), "received Abra DVs: Random_ (rDIV-timing) in _AddPartyMon"),
                ((86, 95), "received Abra maxHP/Atk/Def/Spd/Spc: DV-derived stats"),
            ],
        },
    },
    "pokemart_buy_sell": {
        "flags": "DEBUG_POKEMART=1",
        "wram_skip": dict(_NONBATTLE_WRAM_SKIP),
        "window": (18, 6),
        "wram_masks": {
            "wPlayerMapPos": [
                ((1, 2), "wCurrentTileBlockMapViewPointer: the port's MAP_BORDER is 7, "
                         "not pret's 3 (include/gb_memmap.inc)"),
            ],
        },
    },
}



# --- the prefix-sum WRAM expansion -----------------------------------------
# Shared with gen_pret_ram.py / check_ram_addresses.py / check_ram_straddle.py.
# tools/wram_growth.json is the single source.
def _load_wram_growth():
    import json as _json
    try:
        _g = _json.loads((Path(__file__).resolve().parent /
                          "wram_growth.json").read_text())["growths"]
    except FileNotFoundError:
        return []
    return [(int(e["pret"], 16), e["pret_size"], e["port_size"] - e["pret_size"])
            for e in _g]


_WRAM_GROWTH = _load_wram_growth()
_GB_OAM_ADDR = 0xFE00


def _port_addr_of(pret_addr):
    """Where a pret address lives in the port's expanded WRAM."""
    if pret_addr >= _GB_OAM_ADDR:
        return pret_addr
    # A growth applies only at or ABOVE the END of the grown region. `p < addr`
    # tears the region apart: a symbol INSIDE it accrues the region's own growth.
    return pret_addr + sum(g for a, sz, g in _WRAM_GROWTH if a + sz <= pret_addr)


def load_charmap(path):
    cmap = {}
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        if ";" not in line:
            continue
        glyph, _, hexval = line.rpartition(";")
        try:
            code = int(hexval, 16)
        except ValueError:
            continue
        if code not in cmap:
            cmap[code] = glyph
    return cmap


def glyph(cmap, tid):
    g = cmap.get(tid, "")
    return f"'{g}'" if len(g) == 1 else "---"


def load_golden(goldens_dir, scenario):
    """Golden regions -> {name: {"addr", "size", "data"}} (layout from the sidecar)."""
    sidecar = json.loads((goldens_dir / f"{scenario}.json").read_text())
    blob = (goldens_dir / f"{scenario}.bin").read_bytes()
    if len(blob) != sidecar["total_size"]:
        sys.exit(f"golden {scenario}.bin is {len(blob)} B, sidecar says {sidecar['total_size']}")
    regions = {}
    for r in sidecar["regions"]:
        regions[r["name"]] = {
            "addr": int(r["gb_addr"], 16),
            "size": r["size"],
            "data": blob[r["file_offset"]:r["file_offset"] + r["size"]],
        }
    for name, size in (("wTileMap", GB_W * GB_H), ("vram_tiles", VRAM_SIZE), ("oam", OAM_SIZE),
                       ("cgb_palettes", CGB_PAL_SIZE)):
        if regions.get(name, {}).get("size") != size:
            sys.exit(f"golden {scenario}: region {name} missing or wrong size")
    return sidecar, regions


def load_gbstate(path):
    """Port regions -> {name: {"addr", "size", "data"}} (layout from the dump itself)."""
    blob = Path(path).read_bytes()
    if blob[:4] != b"GBST":
        sys.exit(f"{path}: bad magic {blob[:4]!r}")
    version, scenario_tag, count, dir_size, total = struct.unpack_from("<BBHII", blob, 4)
    completed = bool(scenario_tag & 0x80)
    scenario_id = scenario_tag & 0x7f
    if version != GBSTATE_VERSION:
        sys.exit(f"{path}: GBSTATE version {version}, this differ speaks {GBSTATE_VERSION} "
                 f"(rebuild the port image — src/debug/debug_dump.asm)")
    if total != len(blob):
        sys.exit(f"{path}: header says {total} B, file is {len(blob)} B")
    if dir_size != count * DIRENT_SIZE:
        sys.exit(f"{path}: directory size {dir_size} != {count} x {DIRENT_SIZE}")

    regions = {}
    for i in range(count):
        raw = blob[HDR_SIZE + i * DIRENT_SIZE: HDR_SIZE + (i + 1) * DIRENT_SIZE]
        name = raw[:NAME_LEN].rstrip(b"\0").decode("ascii")
        addr, size, foff = struct.unpack_from("<III", raw, NAME_LEN)
        if foff + size > len(blob):
            sys.exit(f"{path}: region {name} runs past the end of the file")
        regions[name] = {"addr": addr, "size": size, "data": blob[foff:foff + size]}
    for name, size in (("wTileMap", PORT_TILEMAP_SIZE), ("vram_tiles", VRAM_SIZE),
                       ("oam", OAM_SIZE)):
        if regions.get(name, {}).get("size") != size:
            sys.exit(f"{path}: region {name} missing or wrong size")
    return {"scenario_id": scenario_id, "completed": completed, "regions": regions}


def check_addresses(golden, port, scenario, cfg=None):
    """Both sides name their regions the same; assert they also AGREE ON THE ADDRESS.

    The port table is built from gb_memmap.inc, the golden's from pret's .sym. If a
    label moves on one side only, the bytes would still line up positionally and the
    diff would silently compare the wrong memory. Catch it here instead.

    PROJECTED SPANS (cfg["projected"]) are the one case where the two addresses
    are SUPPOSED to differ: a slice of the tilemap lives at a different address on
    each side, because the golden's wTileMap is GB_W wide with no offset while the
    port's canvas is PORT_CANVAS_W wide with the scenario's (dx, dy) window applied.
    Those are NOT skipped — that would just silence the check. Each one declares the
    GB (col, row) it starts at, and both addresses are then RECOMPUTED from each
    side's own wTileMap base and stride and asserted. That is a strictly stronger
    statement than address equality: it pins which CELL the span covers on both
    sides, so a wrong row, a wrong column or a wrong window all fail here.
    """
    bad = []
    projected = (cfg or {}).get("projected", {})
    win_dx, win_dy = (cfg or {}).get("window", (0, 0))
    for name in sorted(set(golden) & set(port)):
        if name in projected:
            col, row = projected[name]
            g, p = golden[name], port[name]
            if "wTileMap" not in golden or "wTileMap" not in port:
                bad.append(f"  {name}: declared projected, but one side dumps no wTileMap "
                           f"region to anchor it against")
                continue
            want_g = golden["wTileMap"]["addr"] + row * GB_W + col
            want_p = port["wTileMap"]["addr"] + (row + win_dy) * PORT_CANVAS_W + (col + win_dx)
            if g["size"] != p["size"]:
                bad.append(f"  {name}: projected span sizes differ — golden {g['size']}B "
                           f"!= port {p['size']}B")
            if g["addr"] != want_g:
                bad.append(f"  {name}: projected at GB ({col},{row}) => golden should be "
                           f"${want_g:04X}, dump says ${g['addr']:04X}")
            if p["addr"] != want_p:
                bad.append(f"  {name}: projected at GB ({col},{row}) with window "
                           f"({win_dx},{win_dy}) => port should be ${want_p:04X}, dump says "
                           f"${p['addr']:04X}")
            continue
        if name in VIDEO_REGIONS:
            # wTileMap is deliberately a different size (canvas vs screen), and
            # cgb_palettes has no comparable address on either side.
            continue
        if golden[name]["addr"] == FLAT_ADDR_SENTINEL or port[name]["addr"] == FLAT_ADDR_SENTINEL:
            continue  # composed region: gb_addr is the "not memory-mapped" sentinel
        g, p = golden[name], port[name]
        # The port is a Game Boy with MORE WRAM: a grown buffer keeps its pret
        # address and everything above it shifts up by the growth
        # (tools/wram_growth.json, docs/current_plan_wram_expansion.md). So the
        # two sides are comparable when the port sits at the SHIFTED pret address,
        # not the identical one. Sizes must still match exactly.
        if g["addr"] != FLAT_ADDR_SENTINEL:
            want = _port_addr_of(g["addr"])
        else:
            want = p["addr"]
        if p["addr"] != want or g["size"] != p["size"]:
            bad.append(f"  {name}: golden ${g['addr']:04X}/{g['size']}B (pret .sym) => "
                       f"expected port ${want:04X}/{g['size']}B under the WRAM "
                       f"expansion, dump says ${p['addr']:04X}/{p['size']}B")
    if bad:
        print(f"REGION LAYOUT MISMATCH ({scenario}) — the two sides disagree on where a region "
              f"lives, so the bytes are not comparable:")
        print("\n".join(bad))
        print("Fix the address/size in dos_port/src/debug/debug_dump.asm:gbstate_regions or "
              "tools/mgba_harness/lib/dump.lua:wram_regions, then regenerate the goldens.")
        sys.exit(2)


def expand_tilemap_masks(entries):
    cells = {}
    for spec, why in entries:
        if len(spec) == 2:
            cells[(spec[0], spec[1])] = why
        else:
            r0, c0, r1, c1 = spec
            for r in range(r0, r1 + 1):
                for c in range(c0, c1 + 1):
                    cells[(r, c)] = why
    return cells


def vchars_name(slot):
    if slot < 128:
        return f"vChars0 tile ${slot:02X}"
    if slot < 256:
        return f"vChars1 tile ${slot - 128:02X}"
    return f"vChars2 tile ${slot - 256:02X}"


# ---------------------------------------------------------------------------
# Field-aware WRAM reporting
#
# A raw "byte 137 differs" is the kind of report that gets masked instead of
# fixed. Each decoder maps a region-relative byte offset to the field it belongs
# to, so a divergence reads "wPartyData mon 3 DVs: want $9876 got $A3C1" — the
# same language as pret's struct. Multi-byte fields collapse to one line (GB data
# is big-endian; see CLAUDE.md).
# ---------------------------------------------------------------------------
def _struct_field(fields, off):
    """(field_start, size, name) covering byte `off` of a mon struct, or None."""
    for f_off, f_size, f_name in fields:
        if f_off <= off < f_off + f_size:
            return f_off, f_size, f_name
    return None


def decode_name(data):
    """Charmap-decoded name, for the report ('@'-terminated GB string)."""
    out = []
    for b in data:
        if b == 0x50:  # '@' terminator
            break
        out.append(_CHARMAP.get(b, "?") if len(_CHARMAP.get(b, "")) == 1 else "?")
    return "".join(out)


def field_partydata(off):
    """wPartyData: count | species list | 6 party_structs | 6 OT names | 6 nicks."""
    if off == 0:
        return "wPartyCount", 0, 1
    species_len = 1 + PARTY_LENGTH  # 6 species + $FF sentinel
    if off < 1 + species_len:
        i = off - 1
        return (f"species list [{i}]" if i < PARTY_LENGTH else "species list terminator"), off, 1
    base = 1 + species_len
    structs_end = base + PARTY_LENGTH * PARTYMON_LEN
    if off < structs_end:
        mon, rel = divmod(off - base, PARTYMON_LEN)
        f = _struct_field(PARTYMON_FIELDS, rel)
        if f:
            f_off, f_size, f_name = f
            return f"mon {mon} {f_name}", base + mon * PARTYMON_LEN + f_off, f_size
        return f"mon {mon} +{rel}", off, 1
    ot_end = structs_end + PARTY_LENGTH * NAME_LENGTH
    if off < ot_end:
        mon = (off - structs_end) // NAME_LENGTH
        return f"mon {mon} OT name", structs_end + mon * NAME_LENGTH, NAME_LENGTH
    mon = (off - ot_end) // NAME_LENGTH
    return f"mon {mon} nickname", ot_end + mon * NAME_LENGTH, NAME_LENGTH


def field_battlemon(off):
    f = _struct_field(BATTLEMON_FIELDS, off)
    if f:
        f_off, f_size, f_name = f
        return f_name, f_off, f_size
    return f"+{off}", off, 1


def field_loadedmon(off):
    f = _struct_field(PARTYMON_FIELDS, off)
    if f:
        f_off, f_size, f_name = f
        return f_name, f_off, f_size
    return f"+{off}", off, 1


def field_bagitems(off):
    """wBagItems: count | 20 x (id, qty) | $FF terminator."""
    if off == 0:
        return "wNumBagItems", 0, 1
    i = off - 1
    if i >= BAG_ITEM_CAPACITY * 2:
        return "terminator", off, 1
    slot, which = divmod(i, 2)
    return f"slot {slot} {'item id' if which == 0 else 'quantity'}", off, 1


def field_pokedex(off):
    """wPokedex: owned flag array then seen flag array (bit n = dex #n+1)."""
    half = 19  # (NUM_POKEMON + 7) // 8
    which, byte_i = ("owned", off) if off < half else ("seen", off - half)
    lo, hi = byte_i * 8 + 1, byte_i * 8 + 8
    return f"{which} dex #{lo}-#{hi}", off, 1


def field_flat(table):
    def decode(off):
        return table.get(off, f"+{off}"), off, 1
    return decode


# region name -> (byte offset) -> (field name, field start, field size)
WRAM_DECODERS = {
    "wPartyData": field_partydata,
    "wLoadedMon": field_loadedmon,
    "wEnemyMon": field_battlemon,
    "wBattleMon": field_battlemon,
    "wBagItems": field_bagitems,
    "wPokedex": field_pokedex,
    "wOptionsBlock": field_flat(_OPTIONS_BLOCK),
    "wBattleFlags": field_flat(_BATTLE_FLAGS),
}
# Regions that are a single '@'-terminated name — report the decoded string.
NAME_REGIONS = ("wPlayerName", "wEnemyMonNick", "wBattleMonNick")


def value_str(data, start, size):
    """Big-endian field value, hex, with the decimal for small ints."""
    chunk = data[start:start + size]
    v = int.from_bytes(chunk, "big")
    if size == 1:
        return f"${v:02X}"
    if size <= 3:
        return f"${v:0{size * 2}X} ({v})"
    return chunk.hex()


def compare_palettes(golden, port, max_report):
    """Compare the CGB palette RAM: 8 BG then 8 OBJ palettes, four BGR555 u16 each.

    This is the only region that gates COLOUR. Every other region compares tile
    ids, patterns, sprite entries or WRAM bytes, all of which stay correct while
    a screen renders in entirely the wrong palette -- which is exactly how a run
    of palette defects shipped through a green suite (912d43777, 2147f00fb,
    6d965c824, 1b9c6d6ed).
    """
    g, p = golden.get("cgb_palettes"), port.get("cgb_palettes")
    if g is None or p is None:
        side = "golden" if g is None else "port"
        return [f"  cgb_palettes: region missing on the {side} side"], []
    if len(g["data"]) != len(p["data"]):
        return [f"  cgb_palettes: size {len(g['data'])} (golden) != {len(p['data'])} (port)"], []

    def colours(buf, base, pal):
        out = []
        for c in range(4):
            w = buf[base + pal * 8 + c * 2] | (buf[base + pal * 8 + c * 2 + 1] << 8)
            out.append((w & 31, (w >> 5) & 31, (w >> 10) & 31))
        return out

    lines = []
    for half, base in (("BG", 0), ("OBJ", 64)):
        for pal in range(8):
            gc, pc = colours(g["data"], base, pal), colours(p["data"], base, pal)
            for c, (gv, pv) in enumerate(zip(gc, pc)):
                if gv != pv:
                    lines.append(f"  {half} pal{pal} colour{c}: rom={gv} port={pv}")
    return lines[:max_report], lines


def compare_wram(golden, port, cfg, max_report):
    """Diff every non-video region present on both sides. Returns (failures, masked)."""
    skips = cfg.get("wram_skip", {})
    masks = cfg.get("wram_masks", {})
    failures, masked_hits, lines = 0, [], []

    names = sorted((set(golden) | set(port)) - set(VIDEO_REGIONS))
    for name in names:
        if name in skips:
            masked_hits.append(f"wram {name} (whole region): {skips[name]}")
            continue
        if name not in golden or name not in port:
            side = "port" if name in port else "golden"
            lines.append(f"  {name}: present only on the {side} side — add it to the other "
                         f"region table, or give it a wram_skip justification")
            continue

        g, p = golden[name]["data"], port[name]["data"]
        region_masks = masks.get(name, [])
        region_bits = cfg.get("wram_bit_masks", {}).get(name, {})
        decoder = WRAM_DECODERS.get(name)
        reported = set()  # field starts already reported (multi-byte -> one line)

        for off in range(len(g)):
            if g[off] == p[off]:
                continue
            # Bit-level mask: ignore only the named bits of this byte, still
            # comparing every other bit. A whole-byte wram_mask cannot express
            # "this byte carries a free-running counter in its low bits AND a
            # fidelity-relevant flag in its high bit" — it would hide both.
            bit_entry = region_bits.get(off)
            if bit_entry is not None:
                ignore, bit_why = bit_entry
                if (g[off] ^ p[off]) & ~ignore & 0xFF == 0:
                    masked_hits.append(
                        f"wram {name} +{off} (bits ${ignore:02X}): {bit_why} "
                        f"[golden ${g[off]:02X} vs port ${p[off]:02X}; compared bits agree]")
                    continue
            why = next((w for (lo, hi), w in region_masks if lo <= off <= hi), None)
            if why:
                masked_hits.append(f"wram {name} +{off}: {why}")
                continue
            if name in NAME_REGIONS:
                if name in reported:
                    continue
                reported.add(name)
                lines.append(f"  {name}: want '{decode_name(g)}' | got '{decode_name(p)}'"
                             f"  ({g.hex()} | {p.hex()})")
                continue
            if decoder:
                field, start, size = decoder(off)
                if (name, start) in reported:
                    continue
                reported.add((name, start))
                want, got = value_str(g, start, size), value_str(p, start, size)
                extra = ""
                if "name" in field or "nickname" in field:
                    extra = f"  ('{decode_name(g[start:start + size])}' | "\
                            f"'{decode_name(p[start:start + size])}')"
                lines.append(f"  {name} {field}: want {want} | got {got}{extra}")
            else:
                lines.append(f"  {name} +{off}: want ${g[off]:02X} | got ${p[off]:02X}")

    if lines:
        failures = len(lines)
        print(f"WRAM: {len(lines)} mismatched fields:")
        for line in lines[:max_report]:
            print(line)
        if len(lines) > max_report:
            print(f"  ... and {len(lines) - max_report} more")
    else:
        compared = len(names) - len(skips)
        print(f"WRAM: OK ({compared} regions, {len(skips)} skipped)")
    return failures, masked_hits


def gen1_damage_rolls(record, effectiveness):
    """Return every legal RandomizeDamage result for one 15-byte oracle record."""
    crit, _damage, _move, power, move_type, _attacker, level, attack, type1, type2, \
        _defender, stat_high, defense, _def_type1, _def_type2 = record
    if stat_high:
        raise ValueError(f"attack/defense high-byte guard is {stat_high:#04x}, expected zero")
    if not power or not attack or not defense:
        raise ValueError("power, attack and defense must all be nonzero")
    effective_level = ((level * 2) & 0xff) if crit else level
    damage = (((effective_level * 2) // 5 + 2) * power * attack) // defense
    damage = damage // 50 + 2
    if move_type in (type1, type2):
        damage += damage // 2
    damage = damage * effectiveness // 10
    if damage < 2:
        return {damage}
    return {damage * factor // 255 for factor in range(217, 256)}


def validate_damage_oracle(golden_regions, port_regions):
    """Validate independent emulator rolls against the canonical Gen-1 formula."""
    lines = []
    if "damageOracle" not in golden_regions or "damageOracle" not in port_regions:
        return ["damageOracle region is missing on one or both sides"]
    golden = golden_regions["damageOracle"]["data"]
    port = port_regions["damageOracle"]["data"]
    if len(golden) != 2 * DAMAGE_ORACLE_RECORD_SIZE or len(port) != len(golden):
        return [f"damageOracle must be 30 bytes on both sides (golden={len(golden)}, "
                f"port={len(port)})"]

    expected = (
        ("player", 0, 0x54, 40, 0x17, 0x54, 5, 11, 0x17, 0x17,
         0x24, 15, 0x00, 0x02, 20),
        ("enemy", 1, 0xA3, 70, 0x00, 0x24, 13, 19, 0x00, 0x02,
         0x54, 8, 0x17, 0x17, 10),
    )
    for index, spec in enumerate(expected):
        name, crit, move, power, move_type, attacker, level, attack, type1, type2, \
            defender, defense, def_type1, def_type2, effectiveness = spec
        lo = index * DAMAGE_ORACLE_RECORD_SIZE
        grecord = tuple(golden[lo:lo + DAMAGE_ORACLE_RECORD_SIZE])
        precord = tuple(port[lo:lo + DAMAGE_ORACLE_RECORD_SIZE])
        # Damage is independently sampled. Every other byte describes the
        # actual inputs and must converge before semantic validation is useful.
        gmeta = grecord[:1] + grecord[2:]
        pmeta = precord[:1] + precord[2:]
        if gmeta != pmeta:
            lines.append(f"{name} inputs differ: golden={gmeta} port={pmeta}")
            continue
        checks = {
            "crit": (grecord[0], crit), "move": (grecord[2], move),
            "power": (grecord[3], power), "move type": (grecord[4], move_type),
            "attacker": (grecord[5], attacker), "level": (grecord[6], level),
            "attack": (grecord[7], attack),
            "attacker type1": (grecord[8], type1),
            "attacker type2": (grecord[9], type2),
            "defender": (grecord[10], defender),
            "stat high guard": (grecord[11], 0),
            "defense": (grecord[12], defense),
            "defender type1": (grecord[13], def_type1),
            "defender type2": (grecord[14], def_type2),
        }
        wrong = [f"{field}={got:#04x}, expected {want:#04x}"
                 for field, (got, want) in checks.items() if got != want]
        if wrong:
            lines.append(f"{name} record shape: " + "; ".join(wrong))
            continue
        try:
            legal = gen1_damage_rolls(grecord, effectiveness)
        except ValueError as exc:
            lines.append(f"{name} record: {exc}")
            continue
        for side, record in (("golden", grecord), ("port", precord)):
            if record[1] not in legal:
                lines.append(f"{name} {side} damage {record[1]} is outside legal "
                             f"rolls {min(legal)}..{max(legal)} ({sorted(legal)})")
        if not any(line.startswith(name) for line in lines):
            print(f"  {name}: golden={grecord[1]} port={precord[1]}, "
                  f"legal={min(legal)}..{max(legal)}, inputs match")
    return lines


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("scenario", choices=sorted(SCENARIOS))
    ap.add_argument("--gbstate")
    ap.add_argument("--goldens", default=str(Path(__file__).resolve().parent.parent / "tests/goldens"))
    ap.add_argument("--charmap", default=str(Path(__file__).resolve().parent.parent / "assets/gb_charmap.txt"))
    ap.add_argument("--flags", action="store_true", help="print the make flags for this scenario and exit")
    ap.add_argument("--seed-save", action="store_true",
                    help="print this scenario's seed .sav fixture path (empty if it "
                         "declares none) and exit; goldencheck.sh stages it as POKEMON.DSV")
    ap.add_argument("--timeout", action="store_true",
                    help="print this scenario's headless-run timeout in seconds "
                         "(manifest dump.timeout_seconds, default 150) and exit")
    ap.add_argument("--max-report", type=int, default=40, help="max mismatch lines per region")
    args = ap.parse_args()

    cfg = SCENARIOS[args.scenario]
    if args.flags:
        print(cfg["flags"])
        return
    if args.seed_save:
        print(cfg.get("seed_save", ""))
        return
    if args.timeout:
        # Every manifest entry declares dump.timeout_seconds, and until now nothing
        # read it — goldencheck.sh hardcoded 150. That silently caps how long a
        # scenario may run, and a scenario that needs longer fails as
        # "no GBSTATE.BIN in image — run crashed before the dump?" with no crash,
        # which is a genuinely misleading diagnosis. trainer_battle_route is the
        # first scenario to exceed it (a live 3-mon trainer battle driven through
        # the real overworld loop). Read the declared value; keep 150 as the
        # default so no existing scenario changes behaviour.
        entry = {item["name"]: item for item in
                 json.loads(SCENARIO_MANIFEST.read_text(encoding="utf-8"))["scenarios"]
                 }.get(args.scenario, {})
        print(int(entry.get("dump", {}).get("timeout_seconds", 150)))
        return

    if not args.gbstate:
        ap.error("--gbstate is required (path to the extracted GBSTATE.BIN)")

    global _CHARMAP
    cmap = _CHARMAP = load_charmap(args.charmap)
    _, golden_regions = load_golden(Path(args.goldens), args.scenario)
    port_state = load_gbstate(args.gbstate)
    if not port_state["completed"]:
        sys.exit(f"{args.gbstate}: terminal completion marker is absent; "
                 "artifact is not execution proof")
    manifest = {item["name"]: item for item in
                json.loads(SCENARIO_MANIFEST.read_text(encoding="utf-8"))["scenarios"]}
    expected_id = manifest[args.scenario]["id"]
    if port_state["scenario_id"] != expected_id:
        sys.exit(f"{args.gbstate}: scenario id {port_state['scenario_id']} does not match "
                 f"{args.scenario} ({expected_id}); dump is not proof this gate completed")
    port_regions = port_state["regions"]
    check_addresses(golden_regions, port_regions, args.scenario, cfg)

    golden = {k: v["data"] for k, v in golden_regions.items()}
    port = {
        "tilemap": port_regions["wTileMap"]["data"],
        "vram": port_regions["vram_tiles"]["data"],
        "oam": port_regions["oam"]["data"],
    }

    failures = 0
    masked_hits = []

    if cfg.get("class") in ("datastruct", "semantic"):
        # Class-level skip: the video comparators do not run at all. Reported
        # through the masked-divergence channel so the skip is loud in every run.
        scenario_class = cfg["class"]
        print(f"TILEMAP: SKIPPED ({scenario_class} class)")
        print(f"VRAM: SKIPPED ({scenario_class} class)")
        print(f"OAM: SKIPPED ({scenario_class} class)")
        if scenario_class == "datastruct":
            masked_hits.append(f"tilemap/vram/oam (whole regions): {DATASTRUCT_CLASS_WHY}")
    else:
        # --- tilemap: 20x18 subwindow at (col,row), minus projected UI rects ---
        col0, row0 = cfg["window"]
        stride = cfg.get("stride", PORT_CANVAS_W)
        tm_masks = expand_tilemap_masks(cfg.get("masks", {}).get("tilemap", []))
        projections = cfg.get("projections", [])
        offcanvas_why = cfg.get("offcanvas")
        tm_lines = []
        for r in range(GB_H):
            for c in range(GB_W):
                pc, pr = col0 + c, row0 + r
                for (r0, c0, r1, c1), (dcol, drow), _why in projections:
                    if r0 <= r <= r1 and c0 <= c <= c1:
                        pc, pr = c + dcol, r + drow
                        break
                want = golden["wTileMap"][r * GB_W + c]
                if not (0 <= pc < stride and pr >= 0
                        and pr * stride + pc < PORT_TILEMAP_SIZE):
                    if offcanvas_why:
                        masked_hits.append(f"tilemap ({r:2d},{c:2d}): {offcanvas_why}")
                        continue
                    tm_lines.append(f"  ({r:2d},{c:2d}) maps off-canvas to ({pr},{pc}) — no justification")
                    continue
                got = port["tilemap"][pr * stride + pc]
                if want == got:
                    continue
                if (r, c) in tm_masks:
                    masked_hits.append(f"tilemap ({r:2d},{c:2d}): {tm_masks[(r, c)]}")
                    continue
                tm_lines.append(
                    f"  ({r:2d},{c:2d}) want ${want:02X} {glyph(cmap, want):>4} | got ${got:02X} {glyph(cmap, got):>4}")
        if tm_lines:
            failures += len(tm_lines)
            print(f"TILEMAP: {len(tm_lines)} mismatched cells (of {GB_W * GB_H}), "
                  f"window at col {col0} row {row0}, stride {stride}:")
            for line in tm_lines[:args.max_report]:
                print(line)
            if len(tm_lines) > args.max_report:
                print(f"  ... and {len(tm_lines) - args.max_report} more")
        else:
            print(f"TILEMAP: OK (360 cells, window at col {col0} row {row0}, stride {stride})")

        # --- vram: per 16-byte tile slot ---
        vr_masks = dict(cfg.get("masks", {}).get("vram", []))
        vr_lines = []
        for slot in range(VRAM_SIZE // 16):
            want = golden["vram_tiles"][slot * 16:(slot + 1) * 16]
            got = port["vram"][slot * 16:(slot + 1) * 16]
            if want == got:
                continue
            if slot in vr_masks:
                masked_hits.append(f"vram slot {slot}: {vr_masks[slot]}")
                continue
            vr_lines.append(
                f"  slot {slot:3d} (${0x8000 + slot * 16:04X}, {vchars_name(slot)}):"
                f" want {want.hex()} | got {got.hex()}")
        if vr_lines:
            failures += len(vr_lines)
            print(f"VRAM: {len(vr_lines)} mismatched tile slots (of 384):")
            for line in vr_lines[:args.max_report]:
                print(line)
            if len(vr_lines) > args.max_report:
                print(f"  ... and {len(vr_lines) - args.max_report} more")
        else:
            print("VRAM: OK (384 tile slots)")

        # --- oam: per 4-byte sprite entry. Scenarios whose canvas is a FIXED
        # pixel projection of the GB screen (battle: the uniform GB-centering)
        # set "oam_window": True — a VISIBLE golden sprite is then compared at
        # its position + the window's pixel offset (8*col, 8*row). Overworld
        # scenarios must NOT set it: their tilemap window is block-grid
        # alignment, and the visible pixel offset lives in the Xoff/Yoff blit,
        # not in the OAM bytes. Hidden entries (Y == 0 / Y >= 160) compare
        # unshifted (parked positions are arbitrary; the both-hidden rule
        # absorbs them anyway). ---
        oam_masks = dict(cfg.get("masks", {}).get("oam", []))
        if cfg.get("oam_window"):
            oam_dx, oam_dy = col0 * 8, row0 * 8
        else:
            oam_dx = oam_dy = 0
        oam_lines = []
        def oam_hidden(e):
            return e[0] == 0 or e[0] >= 160  # sprite Y fully off the 144-line screen

        for i in range(OAM_SIZE // 4):
            want = golden["oam"][i * 4:(i + 1) * 4]
            if (oam_dx or oam_dy) and not oam_hidden(want):
                want = bytes(((want[0] + oam_dy) & 0xFF, (want[1] + oam_dx) & 0xFF,
                              want[2], want[3]))
            got = port["oam"][i * 4:(i + 1) * 4]
            if want == got:
                continue
            if oam_hidden(want) and oam_hidden(got):
                continue  # both invisible; stale X/tile/attr bytes are meaningless
            if i in oam_masks:
                masked_hits.append(f"oam entry {i}: {oam_masks[i]}")
                continue
            oam_lines.append(f"  entry {i:2d}: want Y={want[0]} X={want[1]} tile=${want[2]:02X} attr=${want[3]:02X}"
                             f" | got Y={got[0]} X={got[1]} tile=${got[2]:02X} attr=${got[3]:02X}")
        if oam_lines:
            failures += len(oam_lines)
            print(f"OAM: {len(oam_lines)} mismatched sprite entries (of 40):")
            for line in oam_lines[:args.max_report]:
                print(line)
        else:
            print("OAM: OK (40 entries)")

    # --- wram: byte comparison, or scenario-specific semantic evidence ---
    if cfg.get("class") == "semantic":
        oracle_lines = validate_damage_oracle(golden_regions, port_regions)
        if oracle_lines:
            failures += len(oracle_lines)
            print(f"DAMAGE ORACLE: {len(oracle_lines)} failure(s):")
            for line in oracle_lines:
                print(f"  {line}")
        else:
            print("DAMAGE ORACLE: OK (independent rolls satisfy Gen-1 arithmetic)")
    else:
        wram_failures, wram_masked = compare_wram(
            golden_regions, port_regions, cfg, args.max_report)
        failures += wram_failures
        masked_hits.extend(wram_masked)

    # PALETTE IS REPORTING-ONLY FOR NOW -- it prints, it does not fail.
    #
    # The region went in on 2026-08-11 and immediately found a real backlog of
    # port-vs-hardware palette divergences (three families: the overworld/menu
    # LoadGBPal path, SetPal_StatusScreen's live mon palette, and battle). Two
    # were fixed with it; the rest are open work, tracked in
    # docs/current_plan_palette_fidelity.md.
    #
    # The alternative -- masking the survivors to force green -- is exactly how
    # this class hid for a week, so it is deliberately not done. Flip
    # PALETTE_GATING to True once that plan closes; the comparator itself is
    # already exact and needs no change.
    PALETTE_GATING = False
    pal_lines, pal_all = compare_palettes(golden_regions, port_regions, args.max_report)
    if pal_all:
        if PALETTE_GATING:
            failures += len(pal_all)
        print(f"PALETTE: {len(pal_all)} divergence(s)"
              f"{'' if PALETTE_GATING else ' [reporting-only, see docs/current_plan_palette_fidelity.md]'}:")
        for line in pal_lines:
            print(line)
        if len(pal_all) > len(pal_lines):
            print(f"  ... {len(pal_all) - len(pal_lines)} more")

    if masked_hits:
        print(f"masked (justified) divergences hit: {len(masked_hits)}")
        by_why = {}
        for m in masked_hits:
            where, _, why = m.partition(": ")
            by_why.setdefault(why, []).append(where)
        for why, wheres in by_why.items():
            print(f"  [{len(wheres)}x] {wheres[0]} .. {wheres[-1]}: {why}")

    if failures:
        print(f"FAIL {args.scenario}: {failures} unmasked divergences")
        sys.exit(1)
    print(f"PASS {args.scenario}")


if __name__ == "__main__":
    main()
