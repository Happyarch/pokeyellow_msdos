---@diagnostic disable: undefined-global -- emu/C/callbacks/console/socket are mGBA runtime globals (runner.c)
-- battle_fainted_lead — golden for the port's DEBUG_BATTLE_FAINTED_LEAD=1 gate
-- (differ class "datastruct": WRAM game data only).
--
-- WHAT THIS WITNESSES. StartBattle's lead selection must skip a 0-HP party slot
-- and send out the first healthy mon. The port's HasMonFainted returned ZF=0
-- from the "first mons not out yet" arm (it branched to the shared .ret
-- epilogue without `xor a`, handing the caller the ZF left by the
-- wFirstMonsNotOutYet compare), so every party walk running with that flag set
-- — StartBattle sets it at :5688 and then walks the party at :5766 — read a
-- fainted mon as alive and sent out the corpse. pret core.asm:1519-1527
-- branches to `.done`, which falls into `xor a`.
--
-- HOW THE STATE IS ARRANGED. The debug seed party starts healthy, so slot 0's
-- HP word is zeroed on both sides AFTER that party has been written and BEFORE
-- the lead is chosen. Ordering is load-bearing on the reference side:
-- battle.enter_wild runs seed.debug_new_game itself (lib/battle.lua:102-105),
-- which rewrites every party struct, so a write made before that call is
-- overwritten — measured, and it is what killed the first baseline run. The
-- write is therefore made after enter_wild returns (the "appeared!" park, still
-- before pret's StartBattle send-out) and read straight back. The port gate
-- makes the equivalent write after PrepareNewGameDebug and before InitBattle.
-- The battle then runs its real intro and send-out, and the dump is the PARKED
-- BATTLE MENU — the same instant battle_menu compares, and a stable state, so
-- message pacing cannot move it.
--
-- WHY THE MENU, NOT THE SELECTION INSTANT. The compared datum is the OUTCOME:
-- wBattleMon (species + HP of the mon actually sent out) plus wPartyData. The
-- selector wPlayerMonNumber is in no GBSTATE region, and photographing the
-- store made the two sides identical apart from the header, because slot 0 is
-- zeroed in both runs.
--
-- WHAT MUST BE TRUE AT THE DUMP (asserted, not assumed):
--   * slot 0's HP word is still 0 — the setup landed;
--   * the selected slot is not slot 0;
--   * that slot's HP word is non-zero — the mon sent out is alive.
-- The last two are the property, deliberately not a hard-coded slot index: the
-- reference's party layout is fixed, but encoding "slot 1" would make the
-- assertion about the fixture instead of about the behaviour.

local here = debug.getinfo(1, "S").source:match("^@(.*)$")
local root = here and here:match("^(.*)[/\\]scenarios[/\\][^/\\]+$") or "."
package.path = root .. "/?.lua;" .. package.path

local symbols = require("lib.symbols")
local gbtext = require("lib.gbtext")
local input = require("lib.input")
local dump = require("lib.dump")
local scenario = require("lib.scenario")
local navigate = require("lib.navigate")
local battle = require("lib.battle")

local sym = symbols.load()
local text = gbtext.load()
navigate.init(sym, text)

-- Gen-1 party struct stride (wPartyMon1..6 are one struct apart). Not exported
-- through the harness's constants, and stable by the Gen-1/Gen-2 byte-identical
-- rule.
local PARTYMON_STRUCT_LENGTH = 44

-- Big-endian multi-byte read at an absolute address. Goes through
-- scenario.read_range rather than emu:* directly: emu is only reachable from the
-- main Lua state, so a bare emu:read8 in the scenario body dies with "Function
-- called from invalid context" (see battle_faint's note).
local function read_be_at(addr, size)
	local raw = scenario.read_range(addr, size)
	local v = 0
	for i = 1, size do
		v = v * 256 + raw:byte(i)
	end
	return v
end

scenario.run(function()
	battle.enter_wild(sym, text)

	-- FAINT THE LEAD HERE, NOT BEFORE enter_wild — and that ordering is a
	-- measured trap, not a preference. battle.enter_wild's own body runs
	-- seed.debug_new_game (lib/battle.lua:102-105) AFTER walking to Route 1 and
	-- BEFORE the encounter, and seed.party rewrites every party struct
	-- (lib/seed.lua:308) — so a write made before the call is simply overwritten
	-- and the run dies on the setup assert below.
	--
	-- enter_wild RETURNS with "Wild PIDGEY appeared!" parked, which is still
	-- BEFORE pret's send-out: _InitBattleCommon prints the intro, then StartBattle
	-- selects the lead and LoadBattleMonFromParty loads it (battle_faint's own
	-- note: "A dismisses 'appeared!'; send-out runs unattended"). So this lands
	-- between the reseed and the real selection, which is the only window where
	-- the write is both present and early enough.
	scenario.exec(function()
		emu:write8(sym:addr("wPartyMon1HP"), 0)
		emu:write8(sym:addr("wPartyMon1HP") + 1, 0)
	end)

	-- Read it straight back: if a future reseed appears after this point, the
	-- failure names the reseed instead of surfacing as a mysterious selection.
	local hp0 = navigate.read8("wPartyMon1HP")
	assert(hp0 == 0,
		"battle_fainted_lead: slot 0 HP is " .. hp0 .. " immediately after the " ..
		"write — something reseeded the party between enter_wild and here")

	-- A dismisses "appeared!"; the send-out runs unattended and the battle menu
	-- parks. One press, then wait for the menu's own FIGHT label: a train of A
	-- presses here would select FIGHT and then a move (measured in battle_menu).
	input.tap("A", 2, 8)
	navigate.dialog_until_text(text:encode("FIGHT"), 3600)
	scenario.wait(30) -- settle: menu parked in its input loop

	-- The setup landed: slot 0 is still fainted at the dump instant.
	assert(navigate.read8("wPartyMon1HP") == 0,
		"battle_fainted_lead: slot 0's HP word is not 0 at the menu — something " ..
		"restored it, so this run cannot witness the skip")

	local slot = navigate.read8("wPlayerMonNumber")
	assert(slot ~= 0,
		"battle_fainted_lead: the lead is slot 0, the FAINTED slot")

	local hp = read_be_at(sym:addr("wPartyMon1HP") + slot * PARTYMON_STRUCT_LENGTH, 2)
	assert(hp ~= 0,
		"battle_fainted_lead: the selected slot (" .. slot .. ") has 0 HP at the " ..
		"menu — the mon sent out is not alive")

	scenario.exec(function()
		dump.write("battle_fainted_lead", dump.standard_regions(sym), {
			frame = scenario.frame(),
			description = "StartBattle's lead selection with party slot 0 at 0 HP, " ..
				"photographed at the parked battle menu: selected slot " .. slot ..
				" with " .. hp .. " HP. A HasMonFainted that reports a 0-HP mon as " ..
				"alive sends out slot 0 instead and this becomes 0 HP.",
		})
	end)
end)
