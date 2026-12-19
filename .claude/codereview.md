# Review — 2026-12-16 (v1.46.0 changes and the uncommitted work since)

Scope: the diff from v1.45.0 to the working tree: custom timers (Times list, buff stacks, BigWigs bridge), flight bar bridge, Profession Cooldowns, mana gem reminder, Druid forms and sequence seconds, bags junk setting, the Action Bars page lock and the minimap zone button. `ChatDock.lua` and the threat meter were covered on 12-10 and only spot-checked. `LunaUITweaks_Nameplates` (separate repo) was not reviewed. No new hooks, `OnUpdate` handlers or StaticPopups outside the Chat Dock files. The suite is green. Nothing was fixed while writing this; nothing here was tried in-game.

## Medium

2. **[NEW] `ChangeActionBarPage` from addon code: taint not ruled out — same function.** The page is shared state that Blizzard's action buttons read. It is only called out of combat, but the local API docs have no entry for it. Scroll the page, fight, then check `/luit blocked`.
3. **[NEW] With BigWigs loaded, turning Encounter Bars off does not stop custom timers or the flight bar — `CustomEncounterTimers.lua` `BridgeWanted`, `FlightTimer.lua` `Enabled`.** Neither looks at `encounterBars.enabled`; only "Send custom timers to BigWigs" stops them, and that label does not mention flights. **Fix:** require `db.enabled` in `BridgeWanted`, or say in the panel that the bridge is independent.
4. **[NEW] The buff-list fallback runs far more often than needed — `CustomEncounterTimers.lua` `HasBuff` / `AuraStacks` / `ScanAura`.** A buff that is *absent* (the usual state) is scanned up to 40 auras, each a fresh table, for every buff or stack timer on every player `UNIT_AURA`, in combat too. **Fix:** scan once per event into a spellID → aura table and have both functions read it.

## Low

5. **[NEW] A long Times list can be cut off:** the box allows 300 characters, but 50 entries like `10:00` need 348. Saving then keeps a shortened or altered list without an error (`CustomEncounterTimersPanel.lua` `times`).
6. **[NEW] Two timers with the same name share one BigWigs bar:** bars are started and stopped by text (`BridgePump`).
7. **[NEW] `BridgePump` builds a new list 4 times a second** and on every bridged event while BigWigs is loaded.
8. **[NEW] Profession Cooldowns listens and saves even when the widget is off:** events are registered at file load (`widgets/ProfessionCooldowns.lua`). While shown, its text rebuilds and sorts every character's list on each widget update.
9. **[NEW] Group Buffs now does a full refresh on every bag change** (`BAG_UPDATE_DELAYED`), including with the mana gem option off and on non-mages (`qualityOfLife/GroupBuffs.lua`).
10. **[NEW] Leftover repeat-count code:** the editor no longer sets `timer.count`; `count` / `maxRepeats` only serve timers saved between builds.
11. **[NEW] The hidden Chat Dock files still ship** in the package (not loaded, so harmless).

## Verified / good
- The minimap zone button fix uses plain method calls, with no frame hooks on a Blizzard button.
- A "Times" list skips missed entries after a hitch instead of firing a burst, and always terminates (gaps are at least 1 s).
- Stack reads return "unreadable" when auras are secret, falling back to the typed time.
- `ProfessionCooldowns` is Forever-gated, guards secret values and ignores linked, guild and NPC professions.

## Open from earlier reviews
- **12-10 Low:** #4 threat pane stale out of combat, #5 `ThreatUnits` table per refresh, #6 over-length sequence advice (all three re-checked, still there).
- **Older:** see the Low and status sections of each review below (not re-checked).

---

# Review — 2026-12-10 (Chat Dock, Threat meter, sequence timer and 12 steps)

Scope: everything uncommitted since the 2026-12-07 review that adds behaviour: `ChatDock.lua` (read in full), `ChatDockPanel.lua`, the threat code in `DamageMeter.lua`, and the sequence changes in `SpellMacros.lua` and its panel. The suite is green (65/65). No fixes were made while writing this.

## Low

4. **[NEW] Threat pane goes stale when you are out of combat:** it refreshes on your own combat ticker and on `PLAYER_TARGET_CHANGED`. Watching a group fight before you join, or a friendly target switching mobs, shows old numbers. A ticker while a threat pane is shown and a mob is targeted would cover both (`DamageMeter.lua` `OnTargetChanged`).
5. **[NEW] `ThreatUnits` builds a new table every refresh** (up to 80 strings in a raid, every 0.75 s). Build the raid and party lists once.
6. **[NEW] Over-length sequences give the wrong advice:** with 12 steps the 255 limit is easy to hit, and the message says "untick some options" (`SpellMacros.lua` `Write`). Say "remove a step" for sequences.

## Verified / good
- Chat Dock uses only global-form `hooksecurefunc`, defers work with a timer, and sets anchors only when they differ. Burst events are throttled in `Settle`.
- Threat values go only to status bars and `SetFormattedText`; sorting happens only when every value is readable.
- Sequence reset text is covered by tests for seconds alone and seconds with combat/target.

## Open from earlier reviews
- **12-07 Low:** #2 mail subject, #3 name rules on uncached items, #4 Mail Rules rescans, #5 Warband pull not mentioned, #6 expiry guess note, #7 Bags widget redraw, #8 combat number CVars not re-applied, #9 and #10 (notes only).
- **12-06 Low:** #3 `knownAuras` grows without limit, #4 widget text rebuilt every second, #6 English-only racial names, #7 racial global cooldown hint, #8 taint note on Forever.
- **12-05 Low:** #6 bank tab list per `PLAYER_MONEY`, #7 `AddManaGems` forces `bagsOnly`, #8 `SyncAll` on every loading screen, #9 page refresh on bag batches, #10 AutoTrade stale timer, #11 AutoTrade keyboard frame.
- **Older:** unused `autoBuyConfirmText`, `TalentManager` loop-variable assignment, Forever greed confirm for soulbound items, shared helpers and large-file splits.
- **In-game checks outstanding:** Chat Dock (Social button, dropdown, tab colour, off/on restore), Threat meter in a group, sequence timer box and scrolling editor, Forever combat-start custom timer.

---

# Code review — 2026-11-27 (focus: WoW Forever, Retail kept in mind)

No earlier review file existed, so everything here is **[NEW]**. Scope: performance, readability, memory/leaks, plus taint, since that has bitten us recently. It is based on scans of all ~61k lines (OnUpdate handlers, tickers, unit events, StaticPopups, debug leftovers, unbounded tables) and close reading of the hot spots and today's new Forever modules. Nothing was changed while writing this.

Severity: **High** = likely user-visible or taint risk · **Medium** = worth fixing soon · **Low** = tidy-up.

---

---

---

## Low / readability

3. **[NEW] Small duplicated helpers:** `Try`/pcall wrappers, `SpellName`/`RankOf`, and `Valid(event)` (`C_EventUtils.IsEventValid`) appear in several new files. They belong in `SharedHelpers.lua` or `utils/`.
4. **[NEW] Very large files:**
   - `TalentManager.lua` (2043 lines), `TalentReminder.lua` (1775), `Warehousing.lua` (1638): all Retail-only, so lower priority.
   - `Combat.lua` (1439) and `CastBar.lua` (1344): shared with Forever. Each holds several features (timer, reminders, combat log, consumables; player/target bars, GCD, ticks) that would split cleanly.
5. **[NEW] `Loot.lua` mixes toasts, auto-greed, the bind-confirm fallback and bonus-roll confirm in one file.** Moving the roll handling to `LootRolls.lua` (next to `LootRollResponses.lua`) would make the taint-sensitive part easier to audit.

---

## Memory / leaks

No real leaks were found.
- **One-frame coalescers:** the `OnUpdate` frames in `NameplateColors`, `NameplateQuestMarks`, `XpBar` and `CooldownManager` hide themselves after one run, which is correct.
- **Bounded saved data:** `BlockedActions` (50 entries) and `BarSaver` (5 snapshots per spec) are capped.
- **Session-only tables:**
  - `LootRollResponses.lua` `chatRolls`: one entry per item rolled on this session.
  - `Loot.lua` `autoRolled`: cleared on `CANCEL_LOOT_ROLL`.

  Both stay small.
- **Watch items:** `FlightTimer` `flightTimes`/`flightRates` grow by one entry per route flown. That's fine, but they would need an occasional prune if the data format ever changes.

## Retail notes
- Secret-value handling (`utils/Secret.lua`) is used consistently in the files checked.
- `NameplateColors.lua:224` registers `UNIT_THREAT_SITUATION_UPDATE` on the shared bus rather than through `RegisterUnitEvent`. It's coalesced to one refresh per frame, so the cost is low, but it receives the event for every unit.

---

# Follow-up review — 2026-11-29 (Mail/Vendor lists, SideList, Style.Confirm, Forever deposit, Bags item-info change, Destroy marks)

No crashes or taint paths found in the new code; the suite passes (58/58). New findings, most important first.

## Medium
2. **[NEW] Item marks may not work on Forever, which Deposit Mats and Destroy rely on (`Bags.ItemKey`, `Marks.lua`).** Marks are keyed by `C_Item.GetItemGUID` through `ItemLocation`; if Forever lacks either, `ItemKey` returns nil, `MarkOf` is nil, and favorites/vendor items are *not* protected from Deposit Mats or Destroy there. Check on Forever that marking an item and then running Deposit Mats leaves it alone; if not, fall back to a bag/slot + item ID key for the session.
3. **[NEW] Forever "Deposit Mats" has never run against a real bank.** It uses `C_Container.UseContainerItem` with the bank open, one item per 0.2 s, and judges success by whether the slot emptied (three failures in a row = bank full). Unverified: that Forever's bank accepts this, that a partially merged stack counts as moved, and that the button shows (it is shown whenever `Bags.isForever`).
4. **[NEW] The new Luna confirmation dialogs are only unit-tested for `Style.Confirm` itself.** The converted callers (config resets, import, Talent panel clears, Spell Macro remove, Bar Saver restore all, Reagents delete, Quest Reminder clear all, TalentManager update/delete, `/rl`) have no test and were not run in-game; they are Retail paths. Try each once.

## Low
6. **[NEW] `Warehousing.lua:10` `autoBuyConfirmText` is now unused** (left from the StaticPopup text). Remove.
7. **[NEW] `TalentManager.lua:1767` assigns to a `for` loop variable (`nodeID = tonumber(nodeID) or nodeID`).** Valid in WoW's Lua 5.1, but Lua 5.4 refuses to compile the file, which hides TalentManager from the syntax check used on every other file. Use a new local.
8. **[NEW] `Bags` item-info `waiting` set (`Model.lua`) only shrinks when the item's data arrives.** An item the server never answers stays in it for the session. Harmless (a few ids), noted for completeness.
9. **[NEW] `Bags` open/close still re-renders on every `BAG_UPDATE_DELAYED`;** the Auctionator flicker came from `GET_ITEM_INFO_RECEIVED` (fixed) but a scan that also triggers frequent bag events would still rebuild every 80 ms. A longer debounce for item-info-driven refreshes remains optional.

## Still open from the earlier review
Consolidation items #1 (shared `utils/Spellbook.lua`), #3 (small shared helpers), #4 (very large files), #5 (split `Loot.lua`), the Forever greed confirm for soulbound items, and the in-game check of Mail Items, Vendor Items, Spawn Watch `/sw <name>`, Deposit Mats and the converted dialogs.

---

# Review — 2026-12-05 (Auto Trade, Cast Procs, Spell Macros sequences/`/use`, bank-slot widget, export/import, tree-wide scans)

Scope: everything added since the 2026-11-29 review (v1.40.0, v1.40.1 and the uncommitted work: `AutoTrade.lua`, `CastProcs.lua`, `SpellMacros.lua` + panel, `widgets/Bags.lua`, `widgets/ManaRegen.lua`, `Deposit.lua`, export/import) read line by line, plus tree-wide scans. No fixes were made while writing this.

**Checks run:** the full suite passes (61/61); every shipped `.lua` file parses (`loadfile`); every file named in the 6 `.toc` files exists; every top-level `X = function` in the tree has a matching `local X` forward declaration (no accidental globals); 75 `OnUpdate` scripts reviewed by grep, and the ones that matter are throttled, self-hiding or only set while their feature is active; no direct field access on a possibly-nil API return; no object-form `hooksecurefunc` on Blizzard frames (the Combat/Convenience hooks are on tables, which is safe).

Severity as before: **High** = user-visible or taint risk · **Medium** = worth fixing soon · **Low** = tidy-up. Items are **[NEW]** unless marked.

## High
None found.

## Low

5. **[NEW] Debug command still in shipping code:** `VendorList.lua` `/vendorlist` + `List.hiddenNames` (added to diagnose a missing recipe that turned out to be already known). Remove. Remaining diagnostics, all deliberate: `/luit debug loot` (Loot, open greed-confirm issue), `/luitoverlaps` (config layout checker), `/sw debug`, `/castprocs`, `/luitbars debug`.
6. **[NEW] `widgets/Bags.lua` `GeneralBankSlots` rebuilds the tab list on every `PLAYER_MONEY`** (looting, selling): a few table allocations, harmless but needless. It also ignores `Client.GetBankIDs` (secret-safe, `pcall`ed, used by Reagents) and reads `FetchPurchasedBankTabData` directly. Use `Client.GetBankIDs(Enum.BankType.Character)` and recount only on the bank events. Its Forever branch (no tab API) is untested.
7. **[NEW] `SpellMacros` `Macros.AddManaGems` forces `bagsOnly = true`,** overriding a user who had unticked "Leave out items that aren't in my bags". Only set it when the sequence has no steps yet.
8. **[NEW] `SpellMacros` writes every macro on each `PLAYER_ENTERING_WORLD`** (`SyncAll` after 2 s), i.e. on every loading screen. Each write is a body compare, so it is cheap, but with sequences it also reads bag counts. Run it once per session plus on `SPELLS_CHANGED`.
9. **[NEW] `BAG_UPDATE_DELAYED` handler in `SpellMacros` calls `Changed()` (page refresh) after every 0.5 s batch even when no sequence exists.** Skip it unless a macro was actually rewritten.
10. **[NEW] `AutoTrade.lua`: a stale `C_Timer.After(0.3, Step)` from a trade that was closed and reopened within 0.3 s runs against the new `active`,** giving two `Step` chains. `placedCount` is shared so it can't over-fill, but the second chain is wasted work; tag each `active` with an id and have `Step` ignore callbacks for an older one.
11. **[NEW] `AutoTrade.lua`: the keyboard-propagate frame keeps `EnableKeyboard(true)` for the rest of the session** after the first refusal, and runs `OnInput` on every key press (an empty-list early return, so cheap). Disable keyboard on it again once `nextInput` is empty.
12. **[NEW] `CastProcs.SaveRule`: `existing.spell:lower()` errors if an imported rule has no `spell`.** Guard with `type(existing.spell) == "string"`.

## Retail / Forever notes
- `LunaUITweaks_Bags/Deposit.lua:3` reads `Enum.BankType.Account` at file load; it relies on Forever providing `Enum.BankType` (it does today, since Deposit Mats works there). If a future client drops it the whole Bags addon would stop at that file.
- `widgets/ManaRegen.lua`: secret-safe (keeps the last readable pair); one timer per cast, cancelled and replaced — fine.
- `NameplateColors.lua:224` still registers `UNIT_THREAT_SITUATION_UPDATE` on the shared bus (low cost, coalesced to one refresh per frame) — unchanged from 2026-11-27.

## Status of earlier open items
- **Still open:** Forever auto-greed confirm for soulbound items (`/luit debug loot` is the diagnostic); in-game check of `/luitoverlaps`, CastProcs, Auto Trade end to end, multi-spell/sequence macros and the Keys bag section; consolidation #3 (small shared helpers), #4 (very large files), #5 (split `Loot.lua`).
- **Still true from the 2026-11-29 follow-up:** Low #6 (`Warehousing.lua:10` unused `autoBuyConfirmText`), #7 (`TalentManager.lua:1767` assigns to a `for` variable; it currently parses), #8 (`waiting` set in `Bags/Model.lua`), #9 (bags re-render on every `BAG_UPDATE_DELAYED`).
- **Reported working by the user on 2026-12-04** (not checked item by item): the Forever features listed as unverified in earlier reviews. Treat the checklist above as "verify once" rather than known-broken.

## Memory / performance summary
No leaks found in the new code. Per-event costs added since the last review are small: Auto Trade runs only while a trade is open; Spell Macros work runs on bag batches (0.5 s) and combat end; the bank-slot count runs on gold changes. The two worth tightening are #3 (spell lookups per aura event) and #4 (spellbook scans per page refresh).

---

# Review — 2026-12-06 (rank presets, taint note, respec widgets, bag-key reload fix, racials in Spell Macros, debug removal)

Scope: everything since the 2026-12-05 review (v1.41.0, v1.42.0 and the uncommitted racials change), read in full: `widgets/Respec.lua`, the preset and racial code in `SpellMacros.lua` and its panel, `BlockedActions.lua` (taint note), `LunaUITweaks_Bags/Views.lua` (combat binder). Earlier today: a Retail-compatibility read and a memory/CPU review (no leaks). The full suite is green. No fixes were made while writing this.

## High
None found.

## Low

3. **[NEW] `BuffAlerts.RememberAura` writes `db.knownAuras[tostring(id)] = true` on every aura it sees** (a string allocation and a table write each time) and the table only ever grows in SavedVariables. Check `knownAuras[key]` first and cap the size (or drop entries not seen for a while). Memory review 2026-12-06 flagged this as the only unbounded growth.
4. **[NEW] Widgets rebuild their text string every second** whether or not the value changed (1 s ticker in `Widgets.lua`). A last-text compare before `SetText` would stop the font-string layout work for the many static widgets. Measure first with `/luit perf`.
5. **[NEW] `Macros.KnownRacials()` walks the whole spellbook each time the "Also use" menu opens** (`SpellMacros.lua:122`), and the panel calls `Macros.Spellbook()` in five more places per refresh (`SpellMacrosPanel.lua:96,129,380,598,810`). Same shape as 2026-12-05 #4. Pass the `book` the panel already built.
6. **[NEW] Racial names are English-only** (`Macros.Racials`). On a non-English client no racial is listed; the macro would also need the localized name. Use spell IDs and `C_Spell.GetSpellName` (or `GetSpellInfo`) to resolve names, like the rest of the spellbook code.
7. **[NEW] A racial on the global cooldown cannot fire in the same press as the main cast** (e.g. Gift of the Naaru, Will of the Forsaken). Not a bug in the macro text, but the "Also use" menu does not say so; consider a one-line hint on those entries.
8. **[NEW] `Blocked.UpdateTaintNote` relies on `CVAR_UPDATE`,** which may not fire on Forever; it also refreshes on login and combat end, so the worst case is a note that lags until the next of those. Unverified in-game.

## Verified / good
- `Views.lua`: the combat binder is now correct in all three orders (reload in combat, combat start, combat end); the snippet is shared between `_onstate-combat` and the re-run, so they cannot drift. The earlier temporary debug code is gone.
- Presets: `ChosenRank`/`SetChosenRank`/`EffectiveRank` all go through the same preset lookup (0 = max), `/lunaranks` validates the name, and nothing writes ranks while in combat.
- Respec data is per character and stripped from exports (`localOnly`).
- The removed diagnostics (`/vendorlist`, `/luit debug loot`, `/luitoverlaps`) leave no references (grep clean), which closes 2026-12-05 #5.

## Status of the 2026-12-05 items
- **Still open (unchanged):** #2 Cast Procs baseline when the proc is already up, #3 `ResolveID` cache (`CastProcs.lua:19`), #4 spellbook scans per panel refresh (see Low #5 above), #6 `widgets/Bags.lua` tab list per `PLAYER_MONEY`, #7 `AddManaGems` forcing `bagsOnly`, #8 `SyncAll` on every loading screen, #9 `BAG_UPDATE_DELAYED` page refresh, #10 AutoTrade stale `Step` timer, #11 AutoTrade keyboard frame, #12 `SaveRule` nil guard.
- **Closed:** #1 (done 12-05), #5 (debug removed 12-06).
- **Older, still true:** `Warehousing.lua:10` unused `autoBuyConfirmText`; `TalentManager` `for`-variable assignment; Forever auto-greed confirm for soulbound items; consolidation #3/#4/#5.
- **In-game checks outstanding:** Auto Trade, rank presets, sequences and `/use`, racials, bank-slot count, taint note, respec widgets (the talent widget depends on the trait currency `spent` field).

---

# Review — 2026-12-07 (Mail Rules, mail expiry alert, Bags widget free slots, Blizzard numbers option, Auto Trade keep-20)

Scope: everything since the 2026-12-06 review (v1.43.0 racials, v1.44.0, v1.45.0), read in full: `MailRules.lua` (693 lines), the Bags widget change, the `Combat.lua` Blizzard-numbers block, and the `AutoTrade.lua` surplus change. `MailRulesPanel.lua` was checked by scan (no StaticPopups, timers or `OnUpdate`). The suite is green (64/64). No fixes were made while writing this; the scrolling combat text experiment was built and removed within the day, so it leaves nothing to review.

## High
None found.

## Low

2. **[NEW] `MailRules` mail subject is always "Luna mats"** (`MailRules.lua:361`) even when the rule sends armour, gems or anything else. Use a neutral subject ("Luna mail") or the first item's class name.
3. **[NEW] Name rules miss uncached items** — `Facts()` reads `C_Item.GetItemNameByID`, which is nil until the item is cached, so a "Name contains" rule skips that stack until the next refresh. Fall back to `info.hyperlink` (the name is in the link) when the call returns nil.
4. **[NEW] `MailRules.Refresh` rescans every bag slot and rule on each `BAG_UPDATE_DELAYED` while a mailbox or bank is open** (debounced to 0.3 s). Cheap for a handful of rules, but with many rules and the Warband bank included it is a few thousand lookups per bag change. Cache `Facts` per item ID between refreshes, or only rescan when `bag` contents changed.
5. **[NEW] `MailRules.BankIDs` pulls from the Warband (account) bank too** (`Enum.BankType.Account`) without saying so on the button. Account-bound items are skipped because `isBound` is true, but tradable items in the Warband bank move to your bags. Intentional? If so, mention it in the button tooltip.
6. **[NEW] The mail expiry guess (`expiryNew`) is only cleared by a mailbox scan,** so mail you read on another client or that was already opened still shows a "30 days from arrival" alert until your next visit. By design; worth a one-line note on the settings page.
7. **[NEW] Bags widget: `BAG_UPDATE_DELAYED` now drives `UpdateContent`** for the widget (the earlier bank events are gone). `BagSpace()` allocates one table per call and runs for the text and again for the tooltip. Negligible, but the widget redraws on every bag batch even when its free count did not change; compare with the last string before `SetText`.
8. **[NEW] `Combat.ApplyBlizzardNumbers` re-applies only on login and on the checkbox.** If another addon or the Interface options sets the CVars back to non-zero during the session, the numbers return until the next login. Re-check on `CVAR_UPDATE` (or `PLAYER_ENTERING_WORLD`) while `combatNumbers.hide` is on.
9. **[NEW] `Combat.lua` Blizzard numbers: `PLAYER_LOGOUT` write-back is not run after a crash or `/reload` kill,** so the saved originals stay in `combatNumbers.saved` and the CVars stay at 0 — correct, since the next login keeps the older saved values (`saved[name] == nil` check). Noted as verified by reading; try once: tick, log out, check the Interface options show the original values.
10. **[NEW] `AutoTrade` surplus counts stacks already in the trade window** (they stay in the bag, locked, until accepted), so on a second trade in the same minute the surplus is slightly overstated. Harmless: stacks are still capped by `FindStacks(..., active.surplus)`.

## Verified / good
- `MailRules.Collect`: `Public()` guards on `itemID`/`stackCount` before arithmetic; `keep` is applied per item over whole stacks; sending stops on `MAIL_FAILED`, the error event, a closed mailbox and an 8 s timeout, and `FinishSend` always clears the attachments.
- `MailRules` never sends by itself (button only), skips bound, locked, quest, favourite/vendor-marked and Warehousing-tracked items, and its per-character stores (`rules`, `expiry`, `expiryNew`) are stripped from exports (`AddonVersionsPanel.lua:252`).
- Handler argument order in `MailRules` (`OnError(_, _, message)`, `OnInteractionShow(_, type)`) matches the bus.
- `combatNumbers.saved` is local-only (stripped from exports) and lives outside `combat`, so "Reset Defaults" cannot strand the CVars.
- Line endings: `Combat.lua` and `AddonVersionsPanel.lua` were restored to their original mixed endings before release (the diff against v1.44.0 is 48 and 1 lines), so future diffs stay readable.

## Status of earlier items
- **Still open, unchanged:** 2026-12-06 #1 (Respec false drop while staged), #2 (step rule "assumed" note), Low #3–#8; 2026-12-05 #2 (Cast Procs baseline), #3 (`ResolveID` cache), #4 and 12-06 Low #5 (spellbook scans per panel refresh), #6, #7, #8, #9, #10 (AutoTrade stale `Step` timer), #11 (AutoTrade keyboard frame), #12 (`SaveRule` guard). None of these files changed since.
- **Older, still true:** `Warehousing.lua:10` unused `autoBuyConfirmText`; `TalentManager` `for`-variable assignment; Forever auto-greed confirm for soulbound items; consolidation #3/#4/#5.
- **In-game checks outstanding:** Combat page layout and the Blizzard numbers option (tick, log out and in, untick); Auto Trade keep-20 surplus; Mail Rules end to end (Forever recipient name format, Warband bank pull, expiry alert after login); the Bags widget free-slot tooltip; plus the 12-06 list (rank presets, sequences, racials, respec widgets, taint note).

## Memory / performance summary
No leaks. New per-event work: Mail Rules rescans on bag batches only while a mailbox or bank is open; the Bags widget redraws on bag batches while enabled. Both are small. The two worth tightening remain Cast Procs lookups (12-05 #3) and spellbook scans per panel refresh (12-05 #4).

---

# Fixed (record)

Moved here from the reviews above; numbering is each review's own.

## From: Review — 2026-12-16

- (#1) **[FIXED 2026-12-16] The page 1 lock ignores whether Luna Action Bars is in use — `LunaUITweaks_ActionBars/ActionBars.lua` `ForcePageOne`** (uncommitted)
   - It checks neither `db.enabled` nor `Bars.Conflict()`, so with Luna's bars turned off, or with Bartender or another bar addon loaded, any switch to page 2 is still undone.
   - There is no setting, so anyone who pages on purpose (Shift+number, page keys, a `/changeactionbar` macro) loses it.
   - **Fix:** add an option (off by default) and skip when disabled or in conflict.
   - **Done:** option "Keep bar 1 on page 1", off by default; also skipped when Luna bars are off, in conflict or in Edit Mode. Not tried in-game.

## From: Review — 2026-12-10 (Chat Dock, Threat meter, sequence timer and 12 steps)

### 1. [FIXED 2026-12-10] Chat Dock may re-apply the font every frame — `ChatDock.lua` `ApplyFont`
- `ApplyFont` calls `SetFontSize` when `current ~= size`, where `current` comes from `GetFont()`. The client often returns sizes such as `11.000000953674` rather than `11`.
- `SetFontSize` calls `FCF_SetChatWindowFontSize`, which is in `HOOKS`, so it queues another `Reassert`, which calls `ApplyFont` again. With an inexact size this never ends: layout, flatten and a font write on every frame while the dock is on.
- It would look normal on screen, only costing CPU. The test stubs return whole numbers, so the suite can't see it. Not confirmed in-game.
- **Fix:** compare with a tolerance (`math.abs(current - size) > .5`), and add a test whose `GetFont` returns `size + 1e-6`.

### 2. [FIXED 2026-12-10] Changing the dock target loses Blizzard's original positions — `ChatDock.lua` `Snapshot`
`Snapshot` skips only when the frame is anchored to the *current* target. After switching from frame A to frame B, the anchors to A are saved as "where Blizzard had it", so turning the dock off puts the chat on frame A. **Fix:** keep the first snapshot while docked (skip when the anchor is any `UIThingsCustomFrameN`).

### 3. [FIXED 2026-12-10, ticker added] The edit box hooks may do nothing on Retail — `ChatDock.lua` `HOOKS`
The `ChatEdit_*` globals have been moving into mixins on newer clients. If Retail no longer calls them, the edit box border can come back after focus changes there. `/lunachatdock probe` shows whether they exist, but not whether Blizzard still calls them. Check on Retail: open and close the edit box and see if the border returns.

- (#7) **[FIXED 2026-12-10] Chat Dock leaves an undocked window's edit box on the dock** until it is turned off (`Place` only handles windows currently docked).

## From: Code review — 2026-11-27 (focus: WoW Forever, Retail kept in mind)

### 1. [FIXED 2026-11-27] Bonus-roll confirmation replaces Blizzard's button scripts and drives StaticPopups — `Loot.lua:953-1025`
- `HookBonusButton` swaps `BonusRollFrame`'s Roll/Pass `OnClick` with `SetScript`, then shows and hides its own StaticPopups (`StaticPopup_Show` / `StaticPopup_Hide` in `InvalidateBonusPrompt`). `InvalidateBonusPrompt` runs on every `BONUS_ROLL_STARTED`, on every hooked `BonusRollFrame_StartBonusRoll`, and on the frame's `OnHide`.
- That is exactly the pattern `.claude/CLAUDE.md` now warns against: addon-driven StaticPopups taint Blizzard's shared popup list. This file is also where the auto-greed bind confirmation (`CONFIRM_LOOT_ROLL`) recently stopped appearing, so it is the **first suspect** for that bug.
- **Done:** Blizzard's buttons are no longer touched. An addon-owned overlay button sits on each one (shown only while its confirm option is on; the config checkbox refreshes it via `Loot.RefreshBonusOverlays`). It asks in the `LunaLootBonusRollConfirm` dialog (Escape closes it), and Confirm calls `button:Click()`. No StaticPopups are registered or shown. Still guarded by `if not BonusRollFrame`; Forever was not checked in-game. Test: `tests/loot_bonus_roll_regressions.lua`.
- *Original fix suggestion:* use a Luna dialog (like `LunaLootRollConfirm`), and intercept with a `PreClick`/overlay or a `HookScript` that cancels by re-showing, instead of `SetScript` on Blizzard's buttons. Check whether `BonusRollFrame` even exists on Forever. If it doesn't, skip the whole block there with `Client.isForever`.

### 2. [FIXED 2026-11-27] Luna Action Bars re-applies the full layout every second out of combat — `LunaUITweaks_ActionBars/ActionBars.lua:37` → `Layout.lua:140`
- `C_Timer.NewTicker(1, Tick)` calls `Bars.Apply("watch")` once a second while out of combat. For every enabled bar and every button, that call does all of this:
  - re-anchors the button;
  - re-scales it;
  - re-skins it;
  - redraws the bar's border.

  That's around 100 buttons, each with several widget API calls, plus whatever `Bars.Skin` allocates.
- You use this on Forever, so it's the biggest steady-state cost found.
- **Done:** the 1 s tick stays (the re-hide and Edit Mode detection depend on it), but a no-change pass is now cheap. Setters run only when a getter shows drift: anchor scale/size/show, `SetIgnoreParentScale`, icon points/tex coords in `Skin`. `DrawBorder` caches width/height/pixel and lays out only on change. The per-call table and closure allocations are gone from `Skin`, `RestoreButton`, `SkinBarArt` and `Conflict`. `actionbars_regressions` asserts that a watch pass doesn't redraw the border.
- *Original fix suggestion:* keep the self-healing, but make it cheap:
  - only re-anchor a button when `GetPoint`/`GetScale` actually differ;
  - only skin on settings change;
  - or replace the poll with events (`UPDATE_BONUS_ACTIONBAR`, `ACTIONBAR_PAGE_CHANGED`, `UI_SCALE_CHANGED`, `DISPLAY_SIZE_CHANGED`, `PLAYER_REGEN_ENABLED`, Edit Mode exit), keeping a slow fallback poll (10 s).

### 3. [FIXED 2026-11-27] Temporary debug code shipped — `Loot.lua:694-707`
`-- TEMP DEBUG: /greeddebug`, with prints for each roll. It's still useful while the bind-confirm issue is being diagnosed (today's fallback added a `confirm` line to it), but it should be removed or folded into a proper `/luit debug loot` toggle once that's settled.
- **Done:** the global `/greeddebug` is gone. It is now `/luit debug loot` (`Loot.ToggleDebug`), with the same per-roll printout.

### 4. [FIXED 2026-11-29] Other runtime StaticPopups (taint)
**Done:** new `Style.Confirm` / `Style.HideConfirm` (`utils/Style.lua`, test `tests/style_confirm_regressions.lua`): one Luna frame per key on FULLSCREEN_DIALOG strata. Every StaticPopup is gone: `/rl`, the Bags refund warning, Warehousing auto-buy (closes with the merchant), TalentManager update/delete, and all config confirmations (resets, import, Spell Macro remove, Bar Saver restore all, Reagents character delete, Quest Reminder clear all, Talent panel clears). Left on purpose: the read-only `hooksecurefunc("StaticPopup_Show")` and `StaticPopup_Visible` reads in Misc/Loot, and `StaticPopup_Hide("PARTY_INVITE")` in Misc (no other way to dismiss the invite). The original list:

Only the runtime (non-config) ones matter most:

| Where | Popup | Client |
|---|---|---|
| `Misc.lua:506` | `RELOAD_UI` from `/rl` | both |
| `LunaUITweaks_Bags/Deposit.lua:75` | refundable-items deposit warning | Retail (Warband) |
| `Warehousing.lua:1397` | auto-buy confirm | Retail only |
| `TalentManager.lua:507,519` | update/delete build | Retail only |

Config-window confirmations (`ConfigHelpers.lua:161,192`, Quest Reminder, Talent panels, today's `SpellMacrosPanel`/`BarSaverPanel`) are user-initiated and lower risk. Moving them to a shared Luna dialog (see Readability #2) would remove the class of problem entirely.

### 5. [FIXED 2026-11-27] Seven regression tests have been failing for a while
`auto_open_containers`, `convenience_sections`, `cooldown_manager`, `encounter_bars`, `mplus_timer`, `nameplate_quest_marks`, `widget`. All fail on stale stubs (missing `RegisterStateDriver`, `LayoutMode`, newer helpers), not on real bugs. Because the baseline is "7 failing", a new failure in those files would go unnoticed. Fix the stubs so the suite can be expected to be fully green.
- **Done:** all 52 tests pass. Only the tests changed, no addon code:
  - **Missing stubs:** `LayoutMode.RegisterModule`, `LunaUITweaksAPI.Style`, `RegisterStateDriver`, `Core.NewTicker`, `CreateGlobalFontNote`, a GroupBuffs stub and a `groupBuffsRefresh` default.
  - **Assertions that followed old code:** the cursor checkbox label; `marker.tex.atlas` (the icon moved to a child texture).
  - **Removed:** the item 268297 gold-bag assertions. By choice, only the Payout (246585) is whitelisted for auto-open.

### 6. [FIXED 2026-11-29] Forever code from today that is only unit-tested, not tried in-game
**Verified on Forever by the user:** everything below works except the auto-greed confirm for items that become soulbound, which is still open (see below). The original list:
- **Spell Macros** (`SpellMacros.lua`):
  - character macro limit assumed `MAX_CHARACTER_MACROS or 30`;
  - `EditMacro(index, name, icon, body)` signature;
  - Blizzard's `/macro` window being open can save stale text over a Luna edit;
  - harm/help detection depends on `IsHarmfulSpell`/`IsHelpfulSpell`.
- **Spell Ranks macro parsing** (`qualityOfLife/SpellRanks.lua` `SlotSpell`): relies on `GetActionText` returning the macro name.
- **Bar Saver** (`BarSaver.lua`):
  - spec-switch detection needs `ACTIVE_TALENT_GROUP_CHANGED` or `PLAYER_SPECIALIZATION_CHANGED` on Forever;
  - stance/form bar slots (73-120) unverified.
- **Loot confirm fallback** (`Loot.lua` `OnConfirmLootRoll`): **STILL OPEN** — auto-greed on an item that will become soulbound does not auto-confirm on Forever. Come back to this.
- **Layout Mode H/V** (`LayoutMode.lua` `Center`): companion nudge functions receive fractional pixels (Action Bars stores them as is).

### 7. [FIXED 2026-11-29] Debug/diagnostic slash commands in shipping code
**Done:** removed `/lunacastdebug` (and its handler state), `/lunatankdebug` (debug rows, ticker and dump), `/luitautoopen`, and CastBar's debug tick frame. Kept: `/greeddebug` (needed for the open Loot confirm), `/sw debug` (explains missing nameplates), `/luit debug`, Action Bars diagnostics, the `CASTBAR_DEBUG` compile-time flag (off). The original note:
`/lunacastdebug` (`EncounterBars.lua:23`, plus `CastBar.lua:129` `debugTickFrame`), `/lunatankdebug` (`TankDebuffs.lua:73`), `/luitautoopen`. Fine to keep as diagnostics, but group them under `/luit debug …` and list them in `/luit help` so they're discoverable and obviously not features.

### 8. [FIXED 2026-11-29] Always-on `C_Timer.NewTicker`s that could be `Core.NewTicker` or event-driven
**Done:** `DungeonProgress` now runs its 60 s `lastSeen` ticker only while inside a dungeon/raid (stopped on leaving or when disabled). Checked and left as is: `Combat.lua` (5 s / 10 s) are created only while their setting is on and cancelled when it is turned off; `Coordinates`, `widgets/Hearthstone` and `GroupBuffs` cancel when their feature is disabled. The original note:
- `DungeonProgress.lua:466`: a 60 s ticker runs for the whole session even outside instances. Start it on entering an instance and cancel it on leaving.
- `Combat.lua:238` (5 s combat-log check) and `Combat.lua:278` (10 s weapon-buff check): already gated by settings. Moving them to `Core.NewTicker` matches the convention.
- `Coordinates.lua:790`, `widgets/Hearthstone.lua:190`, `qualityOfLife/GroupBuffs.lua:429`: check that each is cancelled when its feature or widget is disabled. They appear to be, but they aren't all symmetric.

- (#1) **[FIXED 2026-11-29] Three copies of spellbook scanning:** now `utils/Spellbook.lua` (`Each`, `Name`, `Rank`, `Try`; test `tests/spellbook_regressions.lua`), used by `SpellMacros`, `SpellRanks`, `Teleports` and `Keystone`. Original note: `qualityOfLife/SpellRanks.lua` `KnownRanks`, `SpellMacros.lua` `Scan`, `widgets/Teleports.lua` `ScanSpellbookForTeleports`. Each handles the `C_SpellBook` vs classic tab APIs separately. A shared `utils/Spellbook.lua` (`Each(fn)`, `RankOf`, `KnownRanks`) would mean the next Forever API quirk is fixed once.

- (#2) **[FIXED 2026-11-29] Three copies of the "Luna dialog":** the DamageMeter reset prompt, the Loot roll confirm and the BarSaver prompt now use `Style.Confirm` too (same behaviour, same global frame names). Earlier note: `Style.Confirm` now exists and all the old StaticPopups use it; the three older copies below (`DamageMeter`, `Loot` `LunaLootRollConfirm`, `BarSaver` prompt) are not yet converted. Original note: `DamageMeter.lua` reset prompt, `Loot.lua` `LunaLootRollConfirm`, `BarSaver.lua` prompt. They're near-identical `BasicFrameTemplateWithInset` frames. A `Style.Dialog{title, text, accept, cancel, onAccept}` helper would make "no StaticPopups" easy to follow everywhere (Medium #4).

- (#6) **[FIXED 2026-11-28] "List beside a Blizzard frame" copies:** `MailItems.lua` and `VendorList.lua` shared anchoring, row building, scrolling and close handling (including the walk-away bug). Both now use `utils/SideList.lua`.

## From: Follow-up review — 2026-11-29 (Mail/Vendor lists, SideList, Style.Confirm, Forever deposit, Bags item-info change, Destroy marks)

- (#1) **[FIXED 2026-11-29] Vendor Items buys with one click and no safeguard (`VendorList.lua` `List.Buy`).** This was requested (it skips Blizzard's confirmations), but it applies equally to a 5,000 g mount or an item with an expensive currency cost: one stray click buys it. Now that `Style.Confirm` exists, ask first above a threshold (e.g. price over a setting, any extended cost, or a non-stackable item over N gold) and keep one-click for cheap items. **Done:** `vendor.itemListConfirm` (gold, default 1, edit box on the Vendor page); anything priced above it asks through `Style.Confirm`, the dialog closes with the vendor, and the slot is re-checked on accept. Extended-currency-only items (no gold price) still buy on click.

- (#5) **[FIXED 2026-11-29] Three older Luna dialogs still duplicate `Style.Confirm` (`DamageMeter` reset prompt, `Loot` `LunaLootRollConfirm`, `BarSaver` prompt).** Not urgent; convert when touching them (Loot's has Forever-specific behaviour to keep).

## From: Review — 2026-12-05 (Auto Trade, Cast Procs, Spell Macros sequences/`/use`, bank-slot widget, export/import, tree-wide scans)

### 1. [FIXED 2026-12-05] Settings export contains every character's gold, and importing it mixes that gold into yours — `AddonVersionsPanel.lua` (`localOnly`, `WithoutLocalData`, `ApplyImportData` → `DeepMerge`)
- `UIThingsDB.widgets.bags.goldData` (name → copper for every character), the new `widgets.bags.bankSlots`, and `widgets.jumps.lifetime` are keyed by character, but `localOnly` only strips four paths and only handles two levels (`{section, key}`), so none of the three widget paths can be added as it stands.
- Sharing an export string therefore hands over your characters' names and gold. Importing one `DeepMerge`s the exporter's characters into your `goldData`, so the Bags & Currency tooltip lists their characters under "Other Characters" and **their gold is added to your Total**. Same for jump counts.
- **Fix:** let `WithoutLocalData` take a path of any depth (`{"widgets","bags","goldData"}`, `{"widgets","bags","bankSlots"}`, `{"widgets","jumps","lifetime"}`) and add them to `localOnly`; extend the regression test (`settings_transfer_regressions`) with a gold table. Check `Core.lua` `KeyedStores` (the list of per-character stores) for any other store that lives in `UIThingsDB`.
- **Done:** `WithoutLocalData` takes a path of any depth and the strip list now covers all personal or learned data: bag gold and bank-slot counts, jump totals, the Session Stats running session (including the GUID), gear-review ignores, M+ run history, consumable usage, in-progress flights, plus the existing Spell Macro/Bar Saver characters, blocked actions and dungeon bests. Companion variables are stripped the same way (Bags' per-character favorite/vendor marks, Action Bars' diagnostic log). Imports strip the same paths, so an old export string can't bring them in. Warehousing's per-character data and item rules live in `LunaUITweaks_WarehousingData`, which was never exported; the `warehousing` settings in `UIThingsDB` are UI options only. Test: `tests/settings_transfer_regressions.lua`.

### 2. [FIXED 2026-12-07] Cast Procs baseline is wrong if the proc is already up when learning starts — `CastProcs.lua` `Read`
- The "usual" cast-time ratio is the highest ratio seen since the last wipe (`m.base[id]`), and `state` is wiped on `PLAYER_ENTERING_WORLD` and on every settings change. If you `/reload` or log in with Heating Up already stacked, the sped-up ratio becomes the baseline, the proc reads as "0 stacks" and no sound plays until the proc drops and the real ratio is seen.
- **Done 2026-12-07:** the usual ratio is saved on the rule (`rule.base[reference name]`) and reloaded when the state is rebuilt, so a proc already up at login reads correctly; editing the rule clears it. Also guarded `SaveRule` against a rule without `spell` (12-05 Low #12).
- *Original fix:* persist the learned baseline per rule (it only depends on the spell and reference spell, and changes with gear/haste only slightly), or learn it out of combat / from `GetSpellBaseCooldown`-style base values if the API offers one; at minimum, keep `base` across `PLAYER_ENTERING_WORLD` (zoning doesn't change it) and wipe only on settings change.

### 3. [FIXED 2026-12-07] Cast Procs does 4–6 `C_Spell.GetSpellInfo(name)` lookups (each allocating a table plus a `pcall`) per rule on every batched `UNIT_AURA` — `CastProcs.lua` `ResolveID`/`CastTime`
- In combat `UNIT_AURA` for the player is frequent; the 0.05 s batching caps it at ~20 reads/s, each doing a name→ID lookup that never changes. 
- **Done 2026-12-07:** `ResolveID` caches per name (dropped on settings change and `SPELLS_CHANGED`, which is registered only while a rule exists); a test counts the lookups.
- *Original fix:* cache `ResolveID` results per name (wipe on `SPELLS_CHANGED`, since ranks/new spells change the ID) and only the `castTime` lookup by ID stays per read.

### 4. [FIXED 2026-12-07] The Spell Macros page rescans the whole spellbook for each sequence row and step — `SpellMacrosPanel.lua` `Row` / `ShowSequence` → `Macros.StepIcon` → `Macros.Spellbook()`
- `Macros.Spellbook()` walks the full spellbook every call. `Refresh` runs on every `Changed()` (SPELLS_CHANGED, each bag change while the page is open, every checkbox), and each sequence in the list plus up to 6 steps calls it again, so one refresh can scan the book ~10 times.
- **Done 2026-12-07:** `StepIcon(step, book)` and `KnownRacials(book)` take the book the panel scanned in `Refresh`; the remaining scans run once per button click. (This also covers 12-06 Low #5.)
- *Original fix:* `StepIcon(step, book)` taking the `book` the panel already built in `Refresh`.

## From: Review — 2026-12-06 (rank presets, taint note, respec widgets, bag-key reload fix, racials in Spell Macros, debug removal)

### 1. [FIXED 2026-12-07] Respec widgets can log a false respec when talent points are only *staged* — `widgets/Respec.lua` `Watch`
- A respec is inferred from "points spent fell". On a trait tree, un-picking a node in the talent window before committing may already lower `currency.spent` in the active config, and `TRAIT_CONFIG_UPDATED` fires on each edit. That would reset the timer to "now" and print the respec line for an edit that was never committed (and cancelling would raise it again, so the false time stays).
- **Done 2026-12-07:** `TreeSpent` returns nothing while `C_Traits.ConfigHasStagedChanges(configID)` is true, so the baseline is untouched until the edit is committed (test in `respec_widget_regressions`). If Forever lacks that API the old behaviour remains; try pick/un-pick in-game.
- *Original fix:* ignore changes while the talent frame has uncommitted edits (e.g. `C_Traits.ConfigHasStagedChanges(configID)` if present on Forever), or require the drop to persist across two checks. In-game check: pick and un-pick a node and see whether the chat line appears.
- Related, by design: a respec done while the addon is not loaded (or on first login after install) is not seen, which is what `/lunarespec` is for.

### 2. [FIXED 2026-12-07] The weekly step rule is still unconfirmed — `widgets/Respec.lua` (`stepDays`)
Not a code defect, but the widgets show a countdown for a rule we could not verify (a web search found no source for either weekly or 30 days). Until someone confirms it in-game, the tooltip should say "assumed". **Done 2026-12-07:** the tooltip now says the rule is assumed and shows the days; `/lunarespec step <days>` sets `stepDays` for both widgets. (Still unconfirmed in-game.) `widgets.<key>.stepDays` already exists to change it; it has no UI.

## From: Review — 2026-12-07 (Mail Rules, mail expiry alert, Bags widget free slots, Blizzard numbers option, Auto Trade keep-20)

### 1. [FIXED 2026-12-07] Auto Trade's "refused move" detection can never fire — `AutoTrade.lua:263`
- `EventBus` calls callbacks as `callback(event, ...)`, but the handler is `function(addonName)`, so `addonName` is the string `"ADDON_ACTION_BLOCKED"` and `addonName == "LunaUITweaks"` is never true. `active.refused` is therefore never set.
- Mostly harmless today: the next line also checks `CursorHasItem()`, which catches a refused `ClickTradeButton` because the stack stays on the cursor. But if the game ever refuses without leaving the item on the cursor, the stack is counted as placed.
- **Done:** the handler is now `function(_, addonName)`; the test fires the event the way the bus does. (Original fix: `function(_, addonName)`, the same shape `BlockedActions.lua:82` uses: `function(event, who, func)`). Add a test that fires the event through the bus stub.)
