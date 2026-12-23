# Cutscene viewport staging

Check each scene once its staging is corrected for the 320×200 viewport.

- [x] Pallet Town: Oak stops the player, catches Pikachu, and walks him to the lab (`PalletTown`). Oak spawns at MAPY 11 (`y = 7`, off-screen south); `FindPathToPlayer` walks the 3 extra `UP` steps.
- [x] Oak's Lab: Oak walks in and the player follows (`OaksLab`). `OakEntryMovement` extended to 6 `UP` (`y = 10 -> 4`, off-screen north).
- [x] Oak's Lab: the rival shoves past the player and takes a starter (`OaksLab`). No projection handling needed; rival is already visible in-room.
- [x] Oak's Lab: the rival pathfinds to the player, battles, and walks out (`OaksLab`). No projection handling needed; rival exits onto the visible door mat (`y = 11`) and `wNPCNumScriptedSteps` head-turn timing is preserved.
- [x] Oak's Lab: the rival returns for the parcel and leaves with the Pokedex (`OaksLab`). `OaksLabCalcRivalMovementScript` shifted 3 tiles south (`y = 8..10`) and +3 steps for both entry and exit.
- [x] Viridian City: the old man walks off after the catch tutorial (`ViridianCity`). `ViridianCityOldManMovementData2` extended by 2 `DOWN` steps (`y = 17`, off-screen south).
- [x] Route 22: first rival battle, walk in and exit (`Route22`). Rival is pre-shown with `!` bubble; both `Route22Rival1ExitMovementData1/2` extended by 2 `DOWN` steps (`y = 12`, off-screen south).
- [x] Pewter City: the museum guide and the gym guide walk off (`PewterCity`). Museum guide routed around building (`4 DOWN, 2 LEFT, 3 DOWN` to `(11, 15)`); gym guide routed north along open path (`1 DOWN, 2 LEFT, 8 UP` to `(10, 11)`).
- [x] Mt. Moon B2F: the Super Nerd sidesteps and takes the other fossil. No special handling needed.
- [x] Mt. Moon B2F: Jessie and James walk in. Handled with `MoveSprite2` staging.
- [x] Cerulean City: the rival walks down from the bridge and back out (`CeruleanCity`). Rival spawns at MAPY 3 (`y = -1`, 6 `DOWN` steps); `CeruleanCityMovement3/4` extended by 2 `DOWN` steps (`y = 13`).
- [x] Bill's House: Bill walks around the player and out of the machine. No projection handling; * follow up on a mysterious optimization issue.
- [x] S.S. Anne 2F: the rival walks down, battles, and exits. Handled.
- [x] Pokemon Tower 2F: the rival walks out after the battle (`PokemonTower2F`). No projection handling needed; rival exits onto the visible staircase warp `(18, 9)`.
- [x] Game Corner: the poster Rocket fights and walks off (`GameCorner`). Both Rocket exit streams routed east to `x = 15` then south down the open aisle to `(15, 13)`.
- [x] Rocket Hideout B4F: Jessie and James walk in (`RocketHideoutB4F`). Spawn shifted 3 tiles north (`MAPY 11`, `y = 7`) and walked concurrently via `MoveSprite2` / `IsMoveSprite2Done`.
- [x] Pokemon Tower 7F: Jessie and James walk in, Mr. Fuji is freed (`PokemonTower7F`). Spawn shifted 3 tiles north (`MAPY 9`, `y = 5`) and walked concurrently via `MoveSprite2` / `IsMoveSprite2Done`.
- [x] Silph Co. 7F: the rival walks up, battles, and exits (`SilphCo7F`). No projection handling needed; rival is on-screen or exits into the visible warp `(5, 3)`.
- [x] Silph Co. 11F: Giovanni steps down; Jessie and James walk in (`SilphCo11F`). Giovanni needs no change; Jessie and James shifted 2 tiles south (`y = 10` via `map_overrides/SilphCo11F.json`) and walked concurrently via `MoveSprite2` / `IsMoveSprite2Done`.
- [x] Cinnabar Gym: the quiz trainer steps out of the gateway (`CinnabarGym`). No projection handling needed; 1-step in-room movement.
- [x] Route 22: second rival battle, walk in and exit (`Route22`). Rival is pre-shown with `!` bubble; `Route22Rival2ExitMovementData1/2` extended by 7 `LEFT` steps (`x = 18`, off-screen west).
- [x] Champion's Room: Oak walks in, congratulates, and walks out (`ChampionsRoom`). No projection handling needed; small `8x8` room, Oak enters from bottom door and exits through Hall of Fame door.
