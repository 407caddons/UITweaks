# Feature ideas — 2026-11-27 (updated 2026-12-06) (focus: WoW Forever, Retail kept in mind)

No earlier file existed, so everything here is **[NEW]**. Ideas avoid needing a shipped database where possible; where one would be needed, it's called out.

**Ease:** Easy (an evening, under 200 lines) · Medium (a day or two) · Hard (several days, or depends on unverified Forever APIs).
**Client:** F = Forever, R = Retail, F+R = both.

## Builds on what was added recently

| # | Idea | Client | Ease | Notes |
|---|---|---|---|---|
| 1 | **[DONE 2026-12-05] Spell Macros presets** (Solo / Group / Raid): one click, a slash command or a widget switches every macro's rank at once | F | Easy | Store one rank per preset on each spell entry; the page gets a preset dropdown. Pairs with the existing "max in group instances" switch |
| 2 | **[DONE 2026-11-27] Spell Macros on Retail** for every class, not just healers: the same targeting builder (mouseover help/harm, focus, self fallback), with the rank slider hidden | R | Easy–Medium | Done: `SpellMacros.lua` and its panel are in both TOCs; ranks and the group-instance switch are Forever-only (`Macros.hasRanks`). Retail skips future spells and flyouts. More complex macros may follow later |
| 3 | **Spell Macros: heal/damage per mana per rank** next to the cost label | F | Medium | Parse the amount from the rank's tooltip text (`C_TooltipInfo` or a scanning tooltip). Shows what dropping a rank saves |
| 4 | **Bar Saver: copy a spec's bars to the other spec**, or to another character of the same class | F | Medium | Uses the snapshot format that already exists. Spells unknown to the target are skipped and listed |
| 5 | **Bar Saver: export/import a bar layout string** to share or back up | F+R | Medium | Same safe parser approach as `SettingsData.lua` (no code execution) |
| 6 | **Spell Ranks: "update all"** — rewrite under-ranked spells (and plain spell slots) on your bars to the highest rank in one click, out of combat | F | Easy–Medium | `PickupSpell(bestID)` and `PlaceAction`, like Bar Saver's restore. Skip Luna `L:` macros pinned to a rank on purpose |
| 7 | **Layout Mode: align and distribute** several selected items (align left/centre/right/top, equal spacing) | F+R | Medium | Follows on from the H/V buttons. Needs Shift-click multi-select on handles |
| 8 | **Loot rules beyond auto greed:** per-quality, BoE vs BoP, "always pass on X", and "need on recipes my professions can learn" | F+R | Medium | Extends `OnStartLootRoll`. The recipe check needs tooltip parsing |

## Forever quality of life

| # | Idea | Client | Ease | Notes |
|---|---|---|---|---|
| 9 | **Trainer helper:** at a class trainer, a "Train all affordable" button and a count of new ranks available | F | Easy | Trainer service APIs (`GetNumTrainerServices`, `BuyTrainerService`) only work at the trainer, so no database is needed |
| 10 | **"New ranks at level N" reminder:** after levelling, note that the trainer has new spells | F | Medium | Without a database, record which levels had new spells the last time you visited the trainer and remind from that |
| 11 | **Swing / auto-shot timer** for melee and hunters | F | Medium | Needs `UNIT_ATTACK_SPEED` and combat-log swing events. Check combat log access on Forever (Retail 12 restricts it) |
| 12 | **Five-second-rule / mana tick indicator** on the player cast bar or as a widget | F | Medium | Only useful if Forever uses classic-style regen. Test that first |
| 13 | **Class reagent / ammo / soul shard counter with low warnings** | F | Medium | Needs a small per-class item ID list (a tiny database). User-editable like Group Buffs |
| 14 | **Pet happiness / feed-pet reminder** for hunters | F | Easy | If `GetPetHappiness` exists on Forever. Out-of-combat banner like Talent Points |
| 15 | **Dungeon Progress: run history and comparison** (this run vs your best, per boss) and share via AddonComm with the group | F | Medium | `DungeonProgress.lua` already stores the fastest kill per boss |
| 16 | **Spawn Watch: several names at once** plus per-zone saved watch lists | F | Easy | Turn the single query into a list; the rest is already there |
| 17 | **Group Buffs: "expiring soon" mode** — list your buffs on group members with under N minutes left, out of combat | F+R | Easy | Already scans auras for missing buffs; add a duration threshold |
| 18 | **Quest turn-in pointer:** distance and direction to the turn-in for completed quests (on the waypoint widget or an arrow) | R (F if API exists) | Medium | `C_QuestLog.GetNextWaypoint` / `GetQuestsOnMap`, as discussed. Check on Forever first |

## Settings and robustness

| # | Idea | Client | Ease | Notes |
|---|---|---|---|---|
| 19 | **Per-character settings profiles** (choose account-wide or per-character for each module or overall) | F+R | Hard | Touches `ApplyDefaults` and every module reading `UIThingsDB` directly. Worth designing once |
| 20 | **`/luit debug` hub:** one place to toggle the scattered diagnostics (`/greeddebug`, `/sw debug`, blocked actions; `/lunacastdebug`, `/lunatankdebug` and `/luitautoopen` were removed 2026-11-29) | F+R | Easy | See code review Medium #7 |
| 21 | **Shared `Style.Dialog`**, and moving remaining StaticPopups to it (`/rl`, Bags deposit, Warehousing, Talent Manager, bonus roll) | F+R | Medium | Removes a class of taint (code review High #1, Medium #4) |
| 22 | **"What's new on Forever" first-run page** after an update, listing new Forever-only features | F | Easy | Spell Macros, Bar Saver, Spawn Watch and Dungeon Progress are easy to miss |

## Added 2026-12-06

Done since the last update: **#1 presets** (12-05), **respec cost widgets** (12-05), **racial abilities in Spell Macros** (12-06), the **taint-log on-screen note** (12-05) and the bag-key reload-in-combat fix.

| # | Idea | Client | Ease | Notes |
|---|---|---|---|---|
| 23 | **Spell Macros: trinkets and potions by name** in "Also use" (e.g. a health potion line), not just equipment slots and racials | F+R | Easy | Same `e.use` table with another key prefix; item names resolved from the bags, like the sequence item steps |
| 24 | **Spell Macros: racials by spell ID** so they work on non-English clients | F+R | Easy | Replace the English name list with IDs and resolve names at build time (code review 12-06 Low #6) |
| 25 | **Respec widgets: confirm and expose the step rule** — a `stepDays` field on the widget settings page, and a "last seen cost" note if the game shows it | F | Easy | The weekly rule is assumed. Needs one in-game confirmation first |
| 26 | **Spell Macros preset widget** (Solo / Group / Raid) shown on screen, click to cycle | F | Easy | Same as widgets #1; `/lunaranks` already does the switching |
| 27 | **Auto-switch rank preset** on entering a party or raid, back to Solo on leaving | F | Easy | `GROUP_ROSTER_UPDATE` plus `IsInRaid`; out of combat only, since it rewrites macros. Opt-in |
| 28 | **Settings "What changed" summary after an update** (the Forever-only page in #22, now also listing Respec, Presets, Racials) | F+R | Easy | Merge with #22 |
| 29 | **Performance panel in the config window** showing the `/luit perf` CPU and memory table | F+R | Medium | Data already exists in `Profiler.lua`; useful when someone reports "the core addon uses a lot of memory" |
| 30 | **Taint log helper:** after a session with the taint note on, list the new `taintlog` lines naming Luna | F+R | Medium | Needs reading a log file the game writes, which addons cannot do; a better fit is a reminder to attach `/luit blocked` output |

**Quickest wins right now:** #23, #26, #27, then the existing #9 trainer helper, #17 group buffs expiring, #16 spawn watch list.
