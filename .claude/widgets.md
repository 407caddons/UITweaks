# Widget ideas and improvements — 2026-11-27 (updated 2026-12-06) (focus: WoW Forever, Retail kept in mind)

No earlier file existed, so everything here is **[NEW]**. Existing widgets were checked first: Time, FPS, Bags, Spec, Durability, Combat, Friends, Guild, Group, Weekly Reset, Coordinates, Speed, Item Level, Volume, Zone, Darkmoon Faire, Mail, Ready Check, Pull Counter, Pull Timer, Hearthstone, Currency, Session Stats, Lockouts, XP/Rep, Haste, Crit, Waypoint Distance, Jumps, Dead Group, plus the Retail-only Keystone, Mythic Rating, Vault, Teleports, Battle Res, Mastery, Vers, PvP and WHEE Check.

**Ease:** Easy (under 100 lines on the widget framework) · Medium (needs new data or events) · Hard (unverified Forever APIs or larger UI).
**Client:** F = Forever, R = Retail, F+R = both.

## New widgets

| # | Widget | Client | Ease | What it shows / does |
|---|---|---|---|---|
| 1 | **Spell Macros mode** | F | Easy | "Ranks: chosen" or "Ranks: MAX (instance)". Click toggles a preset (with features #1); tooltip lists each `L:` macro's current rank |
| 2 | **Under-ranked spells** | F | Easy | Count of bar spells below your best rank (from `SpellRanks.Scan`), orange when above 0; tooltip lists them; click runs "update all" (features #6) |
| 3 | **Bar Saver status** | F | Easy | "Bars saved 3m ago" per spec; red if bars now differ from the newest snapshot; click opens the page or restores empty slots |
| 4 | **Dungeon bosses** | F | Easy | "Bosses 3/5" from Dungeon Progress inside instances, hidden outside; tooltip shows kill times vs your best |
| 5 | **Spawn Watch** | F | Easy | "Watching: Name" / "SEEN!"; click starts or stops the watch |
| 6 | **[DONE] Mana regen / MP5** | F | Medium | Current regen in and out of casting (`GetManaRegen`); with features #12, a five-second-rule countdown |
| 7 | **Ammo / reagents** | F | Medium | Count of class reagents or ammo with a low threshold (needs the small item list from features #13) |
| 8 | **Pet happiness** | F | Easy | Hunter pet mood as a coloured icon, with a feed reminder (if `GetPetHappiness` exists) |
| 9 | **Trainer** | F | Medium | "New ranks available" after levelling (features #10); tooltip lists what was seen at the trainer |
| 10 | **Group buffs missing** | F+R | Easy | "Buffs: 3 missing" from Group Buffs out of combat; click casts the first (secure button, like the list) |
| 11 | **Quest log** | F+R | Easy | "Quests 18/25" with the cap; tooltip lists completed quests ready to hand in |
| 12 | **Repair cost** | F+R | Easy | Estimated repair cost of equipped gear, using the scan Vendor already does; coloured by gold on hand |
| 13 | **Latency** | F+R | Easy | Home/world ms from `GetNetStats`, coloured. FPS shows frame rate only; this is the counterpart that matters for spell queueing (the cast bar already shades it) |

## Improvements to existing widgets

| # | Widget | Client | Ease | Improvement |
|---|---|---|---|---|
| 14 | **Spec** | F | Easy | Show both spec groups ("Holy / Ret") with the active one highlighted; tooltip notes which group Bar Saver last saved |
| 15 | **Hearthstone** | F+R | Easy | Show the bind location (`GetBindLocation`) in the text, not just the cooldown |
| 16 | **Durability** | F+R | Easy | Name the lowest item in the text ("62% Chest"); tooltip lists every slot |
| 17 | **Session Stats** | F+R | Medium | Add XP per hour and time to level (Forever levelling) next to the gold figures |
| 18 | **[PARTLY DONE] Bags** (bank-slot count added; special-bag counts still open) | F+R | Easy | Separate counts for special bags (soul, quiver, profession) on Forever, so a full quiver doesn't hide normal free space |
| 19 | **Waypoint Distance** | R (F?) | Medium | When no waypoint is set, fall back to the nearest completed quest's turn-in (features #18) |
| 20 | **Combat** | F+R | Easy | Keep the last fight's duration and your DPS/HPS for it after combat ends (time is tracked already; numbers from the damage meter where not secret) |

## Update 2026-12-06

Widgets added since the first list: **Mana Regen** (#6, Forever), **Bags** bank-slot count, and two Forever widgets **Respec (Talents)** and **Respec (Legacy)** showing time until the respec cost steps down. The existing-widget list at the top now also includes these.

| # | Widget / improvement | Client | Ease | What it shows / does |
|---|---|---|---|---|
| 21 | **Rank preset** | F | Easy | "Ranks: Raid"; click cycles Solo / Group / Raid (`Macros.SetPreset`); tooltip lists each macro's rank. Replaces #1 |
| 22 | **Respec (both)** — merge option | F | Easy | One widget with two lines instead of two widgets, for people who only want one slot used |
| 23 | **Respec** — cost line | F | Easy | Show the current respec cost next to the countdown if `GetRespecCost`/trainer APIs exist on Forever |
| 24 | **Taint log indicator** | F+R | Easy | Small widget version of the on-screen taint note, with blocked-action count; click opens `/luit blocked` |
| 25 | **Addon memory/CPU** | F+R | Easy | Luna's memory and CPU from the profiler; colour by threshold. Helps the next "uses a lot of memory" report |
| 26 | **Racial cooldown** | F+R | Easy | Cooldown of your racial (Blood Fury etc.) with the icon; hides when you have none |
