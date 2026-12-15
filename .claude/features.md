# Feature ideas — 2026-11-27 (updated 2026-12-07) (focus: WoW Forever, Retail kept in mind)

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

## Added 2026-12-07

Done since the last update: **Mail Rules** (send chosen items to chosen characters, pull from the bank, 12-06), the **mail expiry alert** (12-06), **Blizzard floating numbers off switch** on the Combat page (12-07) and **Auto Trade keeps 20** (12-07). A scrolling combat text feature (3 frames) was built and **dropped** the same day: `UNIT_COMBAT` reports only the units you watch (player, target, nameplates), has no source and hides the amount, so it covers your target but not AoE.

| # | Idea | Client | Ease | Notes |
|---|---|---|---|---|
| 31 | **Mail Rules: "send everything to my bank alt" quick rule** from an item's right-click or from Luna Bags (pick a character, one click adds an item rule) | F+R | Easy | `MailRules.AddRule` exists; the work is the menu entry. Avoids opening the config page to add one item |
| 32 | **Mail Rules: rule preview on the config page** — list what is in your bags and bank right now per rule, so you can see a rule work before the mailbox | F+R | Easy | `M.Collect/Lines` already build this for the tooltip |
| 33 | **Mail Rules: choose the mail subject** (or default to the first item's class) | F+R | Easy | Subject is fixed to "Luna mats" (code review 12-07 Low #2) |
| 34 | **Auto mail-open helper:** "Take all" for money and attachments that Luna already counts in Mail Items, with a keep-free-bag-slots limit | F+R | Medium | Mail Items takes one item at a time already; a limit stops it filling the bags |
| 35 | **Combat numbers: also hide Blizzard's incoming-damage and healing-received lines separately** (the CVars are separate) | F+R | Easy | Today one switch covers damage and healing; split it if you want one but not the other |
| 36 | **Own damage numbers without a target limit:** build only from the damage meter's totals (per fight, not per hit) as a small window | R | Medium | Per-hit scrolling was dropped (no AoE). `C_DamageMeter` totals include AoE; fight-level, not floating numbers |
| 37 | **Auto Trade for other classes' consumables** (food for any class that has it, bandages) | F | Easy | The module is mage-only because of conjured water. The item name, keep count and role split are already settings |
| 38 | **Auto Trade: "keep" amount setting** (now fixed at 20) | F | Easy | `AutoTrade.keepForSelf` is a constant; add it to the page like the stack counts |
| 39 | **Mail expiry: act on it** — a "Collect expiring mail" button at the mailbox that takes the soonest-expiring mail first | F+R | Medium | `GetInboxHeaderInfo` gives `daysLeft` per mail; Mail Items already does the taking |

**Quickest wins right now:** #38, #33, #31, #32, then #23, #26, #27, #9 trainer helper, #17 group buffs expiring, #16 spawn watch list.

**Earlier quick-win list (2026-12-06):** #23, #26, #27, then the existing #9 trainer helper, #17 group buffs expiring, #16 spawn watch list.


## Added 2026-12-10

Done since the last update: **Chat Dock** (proof of concept: flat chat docked to a frame), **Threat meter** as a damage meter type, **sequence reset after N seconds** and **12-step sequences**.

| # | Idea | Client | Ease | Notes |
|---|---|---|---|---|
| 40 | **Threat warning:** sound or screen flash when your threat on the target passes a set percent | F+R | Medium | Only works where the value is readable; hidden values can't be compared, so test on both clients first |
| 41 | **Sequence reset on a modifier** (`reset=shift/alt/ctrl`) | F+R | Easy | Three tick boxes joined into the same reset string as the seconds box |
| 42 | **Duplicate a macro** (button on the Spell Macros page) | F+R | Easy | Copy the entry, give it a new macro name; saves rebuilding long sequences |
| 43 | **Chat Dock: second dock** for one undocked window (loot or combat log) in another frame | F+R | Medium | Same placement code with a second target and window index. Fix code review 12-10 #2 first |
| 44 | **Chat Dock: copy chat text** button that opens the current tab in a selectable box | F+R | Medium | `GetNumMessages` / `GetMessageInfo`; skip secret messages |
| 45 | **Chat Dock: fade tabs until mouseover** | F+R | Easy | Alpha only, on the dock manager |
| 46 | **New custom timers start enabled** | F+R | Easy | They are created unticked today, which is easy to miss |
| 47 | **Custom timer "Test" button** that starts the bar now | F+R | Easy | Shows whether a timer works without pulling anything |

**Quickest wins right now:** #46, #47, #41, #42.
