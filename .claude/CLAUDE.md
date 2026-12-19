# CLAUDE.md

Be surgical with updates and only change the specific section of code required and no other.

## Project Overview

LunaUITweaks is a World of Warcraft addon for Retail 12.x and WoW Forever (Camelot client, interface 16001; see `FOREVER.md`) providing UI enhancements: quest reminders, quest auto-accept, talent change reminders, talent loadout manager, auto-repair/durability warnings, loot toast notifications, combat timer, custom layout frames, personal order alerts, AH filtering, custom cast bar, M+ dungeon timer, map coordinates, info widgets, damage meter, XP/rep bar, queue timer, warehousing/bank management, addon version checking, performance profiler, and mini-games. Published to CurseForge (project ID 1450486).

## Build & Release

No build step. Pure Lua loaded directly by the WoW client.

- **Regression tests:** `tests/*.lua` are standalone Lua scripts with WoW API stubs. Run each from the repository root, e.g. `lua tests/event_bus_regressions.lua`. They need Lua 5.2+ or LuaJIT (`xpcall` with arguments). Many tests load a module with a hand-built `addon` table, so a module that starts using a new shared helper (e.g. `addon.Secret`) needs that helper added to its test.

- **Release:** Push a git tag matching `v*` (e.g. `v0.15`) to trigger the GitHub Actions packager (`.github/workflows/release.yml`), which uses `BigWigsMods/packager@v2` to package and upload to CurseForge.
- **Two TOCs per addon:** every addon folder has `<Name>.toc` (Retail) and `<Name>_Camelot.toc` (Forever). A new file shared by both clients goes in both; a Forever-only file goes only in the `_Camelot.toc` and also returns early unless `addon.Client.isForever`. Retail-only features are switched off on Forever through `compat/Client.lua` (`disabled`, `disabledWidgets`, `disabledQoL`). Forever-only config pages are registered with `RegisterConfigPanel` from the Forever-only module, so they never appear on Retail.
- **Local only:** `tests/` and `docs/` are gitignored.
- **Local testing:** Reload the WoW client (`/reload`). Use `/luit` or `/luithings` in-game to open the config window.

## Architecture

### Module System

Each `.lua` file registers itself on the shared addon table:

```lua
local addonName, addonTable = ...
addonTable.ModuleName = {}
```

The TOC file (`LunaUITweaks.toc`, and `LunaUITweaks_Camelot.toc` on Forever) defines load order. **Core.lua loads first** and on `ADDON_LOADED`:
1. Applies default settings to `UIThingsDB` (recursive merge preserving existing user values)
2. Calls `Initialize()` on Minimap, Frames, TalentReminder, Widgets, QuestReminder, DamageMeter
3. Registers slash commands (`/luit`, `/luithings`) and Addon Compartment function
4. **Does NOT call `Config.Initialize()`** — the config window is built lazily on first open so companion addons can register their panels first

### Saved Variables

- **`UIThingsDB`** — All module settings by module key
- **`LunaUITweaks_TalentReminders`** — User talent builds, shared by Talent Reminders and the Talent Builds panel: `reminders[instanceID][difficultyID][zoneKey] = { build, ... }`. Uncategorized builds live at `[0][0][0]`; one per class/spec can carry `defaultFor = "dungeon"` or `"raid"`, checked in instances with no saved build for that spec at that difficulty (`TalentReminder.SetDefaultBuild` / `GetDefaultBuild`)
- **`LunaUITweaks_ReagentData`** — Cross-character reagent inventory data
- **`LunaUITweaks_QuestReminders`** — User quest reminder definitions
- **`LunaUITweaks_WarehousingData`** — Bank/warehouse item tracking data
- **`LunaUITweaks_CharacterData`** — Central character registry

Defaults in Core.lua's `DEFAULTS` table, merged via `ApplyDefaults()`. Tables with an `r` field are treated as color values (leaf, not recursed into).

### Settings Update Flow

Config is the load-on-demand `LunaUITweaks_Config` addon: `config/ConfigMain.lua` (window + nav), `config/panels/*.lua` (one panel per tab); shared factories are in the main addon's `ConfigHelpers.lua`. Panel setup registered as `addonTable.ConfigSetup.ModuleName(panel, tab, configWindow)`. Changes write to `UIThingsDB` and call the module's `UpdateSettings()` immediately.

### Config Visual Style

The configuration UI uses a flat charcoal-and-mint style. Keep future panels consistent with this style instead of introducing a separate skin. The current implementation lives in `LunaUITweaks_Config/config/Theme.lua`, exposed as `addonTable.ConfigTheme`; it loads before panel files in the config addon's TOC. Shared control factories live in root-level `ConfigHelpers.lua`.

#### Palette and typography

All colors below are WoW RGB values in the range 0–1; surfaces are opaque unless otherwise specified.

| Element | RGB / alpha |
|---|---|
| Window background | `.055, .075, .095` |
| Section card | `.09, .115, .14` |
| Input background | `.045, .065, .085` |
| Text button background | `.11, .16, .19` |
| Surface border (1 px) | `.19, .25, .29` |
| Section heading / slider thumb / selection marker | `.35, .9, .76` |
| Window title | `.45, .95, .8` |
| Selected navigation text | `.55, 1, .85` |
| Normal navigation text | `.8, .85, .9` |
| Disabled navigation text | `.48, .53, .59` |
| Input text | `.9, .94, .97` |
| Button hover | `.35, .9, .76`, alpha `.17` |

Use Luna's font objects (`LunaFontNormalHuge` etc., see `utils/Style.lua`; same sizes as the Blizzard `GameFont*` objects but in the global font): `LunaFontNormalHuge` for page titles, `LunaFontNormalLarge` for the window title and shared section headers, `LunaFontNormal` for card headings, and highlight/disabled small fonts for descriptions and hints. Prefer mint section headings and muted disabled navigation over the old gold/red navigation colors. Preserve semantic colors in content such as item quality, errors, and enabled/disabled ability rows.

#### Window, navigation, and spacing

- The shell is a plain frame styled by `Theme.Window`, currently 920 × 710, centered, draggable, clamped to screen, and on `DIALOG` strata. Its title is `LUNA  /  SETTINGS`; Escape closes it through `UISpecialFrames`.
- The sidebar is 220 px wide with 30 px navigation rows. Search filters page names, keeps original page IDs, and resets sidebar scrolling. Selected pages have a 3 × 22 px mint marker and a tinted highlight; disabled pages use muted text.
- Content begins at sidebar width + 10 px, 50 px below the window top. Use roughly 12–20 px outer padding and 12 px inner card padding.
- **Reserve the scrollbar gutter.** Standard panel scroll frames end 30 px inside the right edge. Reset Defaults buttons are 120 × 22 and must anchor at `TOPRIGHT, -36, -6`, not `-6, -6`. Use `Helpers.CreateResetButton`; Warehousing currently has a separate reset button using the same inset.
- Group related settings into labeled sections/cards. Use two columns when labels and controls fit comfortably; retain vertical scrolling for long pages. Do not compress text to force a two-column layout.
- `CompactGroupFinderPanel.lua` is the current grouped-layout example: a full-width Layout card, then Group Details and Leader & Members cards side by side. Most other panels retain their existing layouts with shared styling; do not assume all pages have been redesigned.

#### Applying the theme

- `Theme.Card(panel, title, x, y, width, height)` draws a background and heading; it is decorative, not a child container or automatic layout system. Position controls separately and leave space below the heading.
- `Theme.Navigation(button)` installs selection styling and `button.RefreshTheme`. Set `button.selected` and use `Helpers.UpdateModuleVisuals` for enabled state so theme colors remain consistent.
- `Theme.SkinTree(root)` styles checkboxes, edit boxes, text buttons, and slider thumbs within the config window. It tracks styled frames and revisits descendants on show to handle controls created dynamically. Explicitly call it after creating controls inside an already-visible panel if those controls otherwise miss the show traversal.
- Existing Blizzard control templates can still supply behavior; the theme replaces their visual treatment. Preserve control scripts, checked/disabled states, tooltips, icon buttons, color swatches, and meaningful list-row colors. Avoid global hooks or reskinning unrelated game UI.
- Solid slider thumbs must not retain the padded dimensions of Blizzard's original artwork: horizontal setting sliders use an 8 × 14 px thumb; vertical scrollbar thumbs use an 8 px width while retaining their existing height.
- Keep reusable visual changes in `Theme.lua` or shared helpers rather than duplicating styling in each panel. No generated image assets or external UI libraries are required; surfaces use `WHITE8X8` textures and 1 px borders.
- Verify changes in-game with `/reload`: check scrolling, reset-button clearance, long labels, selected/disabled navigation, search, and dynamically added controls. Lua syntax checks cannot verify visual placement.

### Core Utilities

- `addonTable.Core.SafeAfter(delay, func)` — pcall-wrapped `C_Timer.After`
- `addonTable.Core.NewTicker(interval, fn)` — AnimationGroup-driven repeating timer (no Lua between ticks, host frames reused); same `:Cancel()` shape as `C_Timer.NewTicker`. Prefer it over throttled always-on `OnUpdate` handlers
- `addonTable.Core.Log(module, msg, level)` — Colored chat logging. Levels: `DEBUG=0`, `INFO=1`, `WARN=2`, `ERROR=3`
- `addonTable.Core.AbbreviateNumber(value)` — e.g. 1500000 → "1.5M"

## File Responsibilities

| File | Module Key | Purpose |
|---|---|---|
| **Main addon — core** | | |
| compat/Client.lua | `Client` | Retail vs Forever (Camelot) detection; `Supports`/`SupportsWidget`/`SupportsQoL` feature gates |
| Core.lua | `Core` | Initialization, defaults, logging, timer utility, character registry, `LunaUITweaksAPI` |
| EventBus.lua | `EventBus` | Single-frame centralized event dispatcher for all modules |
| LayoutMode.lua | `LayoutMode` | Shared unlock/drag mode (`/lunalayout`). Built-in modules call `LayoutMode.RegisterModule(key, {setLocked, apply, combatLocked})` and `RegisterTarget` from their own files; companions use `LunaUITweaksAPI.RegisterLayoutParticipant` / `RegisterLayoutTarget` (signatures must stay stable — used by addons outside this repo). Clicking a handle selects it for the shared L/R/U/D nudge bar (1px, Shift 10px, hold to repeat; H/V centre it on the screen by its own centre; placed in the first on-screen corner); nudges save through the same path as drags. Companions with their own handles join via `LunaUITweaksAPI.SelectLayoutHandle(handle, nudge)` (ActionBars does) |
| BlockedActions.lua | `BlockedActions` | Logs `ADDON_ACTION_BLOCKED`/`FORBIDDEN` against Luna or its companions (count, first/last, combat), one chat line per new one; `/luit blocked` lists, `/luit blocked clear` (`UIThingsDB.blockedActions`, newest 50) |
| Profiler.lua | `Profiler` | Performance profiling and CPU usage tracking (`/luit perf`) |
| Loaders.lua | `Config` (proxy) | Load-on-demand stubs for the Config and Games companions, game key-binding globals |
| SharedHelpers.lua | `ConfigHelpers` | Runtime-safe helpers shared by feature modules and the config addon |
| ConfigHelpers.lua | `ConfigHelpers` | Shared config UI factories (section headers, reset buttons, color pickers, font dropdowns) |
| utils/Style.lua | `Style` (also `LunaUITweaksAPI.Style`) | `Style.Confirm{key, title, text, accept, cancel, data, onAccept, onCancel}` / `Style.HideConfirm(key)`: Luna's confirmation dialog, the replacement for every StaticPopup. Global font (`UIThingsDB.general.font`, picker on General UI) and flat buttons. Use `LunaFont*` objects (copies of `GameFont*` with the global face) for Luna labels, `Style.Font()` as the face in `SetFont`, and wrap text buttons as `LunaUITweaksAPI.Style.Button(CreateFrame("Button", ..., "UIPanelButtonTemplate"))`. Per-module font pickers were removed; sizes stay per module |
| utils/Secret.lua | `Secret` | Secret-value helpers (`IsPublic`, `SafeUnitName`, `SafeUnitGUID`, `CanAccessValue`, …); use these instead of local copies |
| utils/SideList.lua | `SideList` | `SideList.Create{...}`: scrollable Luna window beside a Blizzard frame (mailbox, vendor): anchors to `cfg.anchor()` (follows changes), closes via `cfg.onClose` on the close event(s), on walking away (`PLAYER_INTERACTION_MANAGER_FRAME_HIDE` for `cfg.interaction`) and when `cfg.watch()` hides. `search = true` adds a search box filtering on `entry.name`. Used by MailItems and VendorList; use it for the next "list beside a frame" feature |
| utils/Spellbook.lua | `Spellbook` | `Spellbook.Each(fn(spellID, item, tab), {special})` walks the spellbook on Retail (`C_SpellBook`) and Forever (tab API), skipping passives and off-spec (and, unless `special`, flyouts and future spells); `Spellbook.Name/Rank/Try`. Used by SpellMacros, SpellRanks, Teleports and Keystone: fix client quirks here |
| MplusData.lua | — | Static M+ dungeon data (mob force counts) for the M+ timer |
| **Main addon — features** | | |
| MinimapButton.lua | `Minimap` | Draggable minimap button |
| MinimapCustom.lua | — | Custom minimap frame (shape, border, zone text, clock, button drawer) |
| Vendor.lua | `Vendor` | Auto-repair, sell greys, durability and bag-space warnings |
| VendorBulkBuy.lua | `VendorBulkBuy` | Quantity dialog for merchant items (Shift-click unstackables, Alt-click any); paced `BuyMerchantItem` with currency/stock/bag-space limits (`vendor.bulkBuy`) |
| VendorList.lua | `VendorList` | While a merchant window is open, a Luna window (`LunaVendorList`) beside `MerchantFrame` lists the vendor's items sorted by name, hiding recipes you know (item class 9 + the tooltip's "Already known" line, `C_TooltipInfo.GetMerchantItem` or a scan tooltip). Clicking a row calls `BuyMerchantItem` directly (one bundle), so Blizzard's merchant-button confirmations never show; items priced above `vendor.itemListConfirm` gold (default 1, setting beside the list checkbox) ask first through `Style.Confirm`; Blizzard's frame is untouched. Closes on `MERCHANT_CLOSED`, interaction hide (type 5) or `MerchantFrame` hiding (`vendor.itemList`, needs `vendor.enabled`) |
| Loot.lua | `Loot` | Loot toast notifications with quality filtering and item level; auto greed/transmog (if Blizzard's bind-on-pickup `CONFIRM_LOOT_ROLL` popup doesn't appear for a Luna roll, Luna shows its own dialog, `LunaLootRollConfirm`) |
| LootRollResponses.lua | `LootRollResponses` | Strip beside each `GroupLootFrameN` with who picked Need/Greed/Pass (party: names, raid: counts + hover). `C_LootHistory` (Retail and Forever; drop key is `lootListID` or `lootListKey`); fallback parses `LOOT_ROLL_*` loot chat via patterns built from the globals (`loot.rollResponses`) |
| Combat.lua | `Combat` | Combat timer, consumable reminders, auto combat logging, and an option on the Combat page to turn off Blizzard's floating damage/healing numbers (`combatNumbers.hide`; CVars set to 0, earlier values in `combatNumbers.saved`, written back at logout and restored when cleared; a scrolling combat text experiment was removed because UNIT_COMBAT reports only the target's hits and no AoE source, see git history) |
| ChatDock.lua | `ChatDock` | **Proof of concept, hidden: its TOC lines are commented out in all four TOCs (re-enable to bring it back)** (both TOCs, panel `ChatDockPanel.lua` "Chat Dock (test)", `/lunachatdock on\|off\|probe`): anchors Blizzard's main chat window and the windows docked to it inside a Frames-module rectangle (`chatDock.dockToFrame`; tabs on top, chat in the middle, edit boxes at the bottom; side buttons and scroll bar measured and kept inside) and sets the alpha of its chrome to 0, re-applied a frame after Blizzard's fade/position/focus/group/Edit Mode events (global-form `hooksecurefunc` and a timer, never object form, never a Blizzard function replaced; anchors are only set when they differ, so the chat does not re-flow). Tab underline replaces tab art and colours on unread chat (`flashTabs`); font size per docked window (`fontSize`, originals in `originalFonts`); tab and edit box heights. Release restores anchors from a snapshot, no /reload needed. A 0.3 s ticker re-hides the edit box border while docked (newer clients may not call the `ChatEdit_*` hooks). Compare font sizes with a tolerance (the client returns 11.0000009). Not applied while Chattynator is loaded, but the saved setting is kept (addons are per character). `probe` prints what the chat frames are made of |
| Misc.lua | `Misc` | Personal order alerts, AH filter, auto-invite, death/whisper/BoE alerts with TTS, tooltip tweaks |
| Frames.lua | `Frames` | User-created colored rectangles for UI layout |
| TalentReminder.lua | `TalentReminder` | Zone-based talent/spec change alerts |
| TalentManager.lua | `TalentManager` | Talent loadout management and switching |
| AddonComm.lua | `Comm` | Centralized addon communication message bus |
| DamageMeter.lua | `DamageMeter` | Session damage/healing meter using C_DamageMeter API. The "Threat" meter type is separate: live `UnitDetailedThreatSituation` for group and pets against your target (or target's target), percent where 100 pulls aggro; the values can be secret, so they only go to status bars and text and rows are sorted only when all are readable |
| CastBar.lua | `CastBar` | Custom player and target cast bars replacing Blizzard's; player bar shades the spell queue window and world latency (`GetNetStats`) and has a GCD strip below it (GCD spell 61304, Forever 29515; skipped if secret), and channel tick marks (`CastBar.ChannelTicks`: per-game spell tables; Forever ranks match rank 1 by name) (`castBar.showQueueWindow`, `showLatency`, `showGCD`, `showTicks`) |
| FocusCastBar.lua | `FocusCastBar` | Focus target cast bar |
| AddonVersions.lua | `AddonVersions` | Group addon version checking and display |
| Reagents.lua | `Reagents` | Cross-character reagent tracking with tooltip display |
| QuestAuto.lua | — | Quest auto-accept and auto-turn-in |
| QuestReminder.lua | `QuestReminder` | Quest reminder notifications |
| XpBar.lua | `XpBar` | Custom XP bar with rested/pending fills and rep bar at max level |
| MplusTimer.lua | — | Mythic+ dungeon timer display |
| CustomEncounterTimers.lua | `CustomEncounterTimers` | User-defined encounter timers (first/interval, countdown, expiry sound). With BigWigs loaded (Luna's bars are off) they still run and each occurrence is sent to BigWigs as a bar (`encounterBars.customToBigWigs`, default on; `BigWigs_StartBar` message, first bar via `BigWigsAPI.CreateBarFromAddon` to load the core). The editor has one "Times" list (`timer.sequence`, gaps in seconds: "1:00, 2:00" fires at 1:00 and 3:00) plus "Repeat the last time" (`repeatLast`, repeats the last gap); older first/interval/`count` timers still run and show converted in the editor. Optional "Length from buff stacks" (`timer.stacks = {spellID, per, wanted, refresh}`, any trigger): length = (wanted - stacks of that buff) x per, re-aimed on each stack change, finished when reached; Forever's by-ID aura lookup misses some auras so buffs are also scanned by index (`ScanAura`) |
| EncounterBars.lua | `EncounterBars` | Encounter timeline, pull and break timer bars |
| FlightTimer.lua | `FlightTimer` | Flight path bar in Encounter Bars' timer group (`StartExternalTimer`): recorded time per route, else straight-line distance × a learned seconds-per-yard rate; resumes after /reload (`encounterBars.flights`, `flightTimes`, `flightRates`) |
| Coordinates.lua | — | Map coordinates and waypoint list |
| Warehousing.lua | — | Bank/warehouse item management |
| QueueTimer.lua | `QueueTimer` | Queue wait timer display |
| Destroy.lua | `Destroy` | Disenchant helper: lists unusable/low-ilvl bag gear while resting with one-click disenchant. Unusable = wrong armor type, shields, or weapon types the class can't use (`Destroy.IsUnusableGear`; Retail and Forever weapon tables) |
| GearReview.lua | `GearReview` | Bag gear review against equipped item level (review hint, not an upgrade score) |
| TankDebuffs.lua | `TankDebuffs` | Player and co-tank debuff displays via Blizzard's AuraContainer |
| TankExternals.lua | `TankExternals` | Externals on you (Blizzard `EXTERNAL_DEFENSIVE` filter) and a group-cooldown spell list row, via AuraContainer; settings in `tankExternals`, page shared with Tank Debuffs |
| BuffAlerts.lua | `BuffAlerts` | Aura sound alerts via `C_UnitAuras.AddAuraSound`; owns the shared sound list |
| ProcAlerts.lua | `ProcAlerts` | Sound alerts on spell activation overlay (proc) glows |
| CastProcs.lua | `CastProcs` | **Forever only** (Camelot TOC, panel `CastProcsPanel.lua`): sound when a cast-speed proc (Heating Up: Pyroblast 25% faster per stack) reaches a stack. Buffs are secret in combat but `C_Spell.GetSpellInfo(id).castTime` is readable, so stacks are read from the target spell's cast time compared with reference spells the proc doesn't change (haste cancels out); on `UNIT_AURA` player; `/castprocs` prints the readings (`castProcs`) |
| AutoTrade.lua | `AutoTrade` | **Forever, mages only** (module and panel absent for other classes; Camelot TOC, panel `AutoTradePanel.lua`): when a party/raid member who uses mana (`UnitPowerType` 0) opens a trade, puts your largest stack (`healerStacks` for the healer role, `otherStacks` for everyone else, 1-6 each, one per trade slot) of an item whose name has every word of `autoTrade.itemName` (default "Conjured Water") into the trade window, then glows the Trade button (`highlight`; `AcceptTrade` is protected so you click it); no glow once the other side holds an item or money (`autoTrade`) |
| CooldownManager.lua | `CooldownManager` | Repositions Blizzard Cooldown Manager viewer icons/bars into custom grids |
| CompactGroupFinder.lua | `CompactGroupFinder` | Compact row layout for the Group Finder list |
| SpellMacros.lua | `SpellMacros` | Retail and Forever (both TOCs, panel `SpellMacrosPanel.lua`): per-character macros named `L:<spell>` that Luna writes for spells picked from the spellbook. Forever only (`Macros.hasRanks`; hidden on Retail): rank slider (Max = no rank) and optional max rank in group instances. Rank presets (`/lunaranks solo|group|raid|none`, dropdown on the page): the active preset (`characters[GUID].preset`) gives each spell its own rank (`e.presets[name]`, 0 = max; none set = plain `e.rank`), the slider edits the active preset (`Macros.ChosenRank`/`SetChosenRank`). Both clients: targeting options (cursor, mouseover harm/help, focus, target of target, pet, self, dead, nochanneling), `/stopcasting`, cancel form, "keep my edits". Edits wait for combat to end (`UIThingsDB.spellMacros.characters[GUID].spells`). "New macro" makes a multi-spell macro (`e.combo`, `e.rules = {{when = macro condition, name, kind, mouseover}, ..., {fallback}}`): rows read "When <situation> cast <spell>" (`Macros.WhenChoices`), first fit wins, last row is the fallback; built as one `/cast [when] A; [when] B; C` line (`Macros.BuildCombo`), named by the user (`Macros.Rename`). Every macro type can also `/use` equipment slots (`e.use[slot]`, `Macros.UseSlots`, "Also use" button; lines come after the cast; the same menu lists the racials in your spellbook, `e.use["racial:<name>"]`, `Macros.Racials`, added as `/cast <name>`). "Druid forms" (druids only, `Macros.AddDruidForms`) makes a combo: `[swimming]` Aquatic Form, `[indoors]`/`[combat]` Cat Form, `[outdoors]` Cheetah (else Travel) Form, else Cat Form, known forms only. "New sequence" makes a `/castsequence` macro (`e.sequence`, `e.steps = {{name, item}}`, `e.reset` combat/target/combat/target/none, optional `e.resetSeconds` combined as `reset=5/combat`, up to 12 steps, `Macros.AddManaGems` adds the conjured gems best first); with `e.bagsOnly` item steps with none in the bags are left out and the macro is rewritten out of combat on `BAG_UPDATE_DELAYED` and combat end |
| MailRules.lua | `MailRules` | Retail and Forever (both TOCs, panel `MailRulesPanel.lua`, page "Mail Rules"): rules (`UIThingsDB.mailRules.rules`, `{kind = class (classID, subID?) / item (itemID) / name (text), recipient = "Name - Realm", keep, on}`, never exported) say which items go to which character. The most specific rule wins (item > name > class; a subclass beats its class); a winning rule that names the current character keeps the item. A Luna button below `MailFrame` sends every matching bag stack (`MailRules.Collect/Batches/Send`): grouped per recipient, 12 stacks per mail, one mail at a time, the next after `MAIL_SEND_SUCCESS` (stops on `MAIL_FAILED`/error). A second button below the bank (`BankFrame` or Luna's bank view) moves matching bank stacks into the bags (`MailRules.Pull`, `UseContainerItem` per 0.2 s). Never automatic. Skips bound, locked and quest items, Luna Bags marks (`LunaUITweaksAPI.BagsMarkOf`) and items Warehousing tracks; `keep` holds back whole stacks. Recipient list is this realm only, other-faction characters left out (faction saved in `CharacterData`). Mail expiry alert (`mailRules.expiryAlert`, `expiryDays` default 5): each mailbox visit saves the soonest `daysLeft` per character (`expiry`); new mail that arrives online (`UPDATE_PENDING_MAIL`) saves arrival + 30 days as a guess (`expiryNew`) until the next visit; ~8 s after login characters inside the window are listed in chat and on screen for 20 s (both stores never exported) |
| DungeonProgress.lua | `DungeonProgress` | **Forever only** (Camelot TOC): boss list for the current dungeon/raid, ticked off on kill, fastest kill per boss; names from the Encounter Journal, kills from `ENCOUNTER_END`/`BOSS_KILL` (`/lunabosses`, `UIThingsDB.dungeonProgress`) |
| SpawnWatch.lua | `SpawnWatch` | **Forever only** (Camelot TOC): watch for a creature whose name starts with your text (nameplates, mouseover, target); first sighting plays a sound, flashes, and enables a secure `/tar` button you click; never targets by itself (`/spawnwatch`, `/sw` toggles the panel; `/sw <name>` starts watching that name at once; `UIThingsDB.spawnWatch`) |
| BarSaver.lua | `BarSaver` | **Forever only** (Camelot TOCs, panel `BarSaverPanel.lua`): last 5 action-bar snapshots per character and spec group (spells by ID, macros by name, items); auto-saves 5 s after changes, except after login/reload/spec switch, when it first checks for saved slots now empty and prompts to restore (never restores by itself). Restore fills empty slots or ("Restore all") matches the snapshot; out of combat only (`UIThingsDB.barSaver`) |
| qualityOfLife/QualityOfLife.lua | `QualityOfLife` | QoL framework: settings, `Enabled()`, submodule registry |
| qualityOfLife/Cursor.lua | `QualityOfLife.Cursor` | Cursor ring |
| qualityOfLife/AutoOpen.lua | `QualityOfLife.AutoOpen` | Auto-open containers in bags |
| qualityOfLife/Convenience.lua | — | Skip cinematics, hide tutorials and talking head, unwrap collections |
| qualityOfLife/GameplayAlerts.lua | `QualityOfLife.GameplayAlerts` | Movement cooldown, Time Spiral, Gateway and battle-res alerts |
| qualityOfLife/SpellRanks.lua | `QualityOfLife.SpellRanks` | **Forever only** (Camelot TOC): orange outline + rank on action-bar spells below the highest known rank; chat list after login/reload (`qualityOfLife.spellRanks`) |
| qualityOfLife/TalentPoints.lua | `QualityOfLife.TalentPoints` | On-screen unspent talent points reminder out of combat; Retail `C_ClassTalents.HasUnspent*`, Forever `UnitCharacterPoints`/`GetUnspentTalentPoints` (`qualityOfLife.talentPoints`) |
| qualityOfLife/MailItems.lua | `QualityOfLife.MailItems` | While the mailbox is open, a Luna window (`LunaMailItems`) beside `MailFrame` lists every item on inbox mail, summed by item ID; clicking one takes every attachment of it from all mail, one `TakeInboxItem` at a time (waits for `MAIL_INBOX_UPDATE` or a 4 s timeout, rescans the inbox each step; stops on bags full / unique errors; click again to stop). COD mail is skipped. Closes on `MAIL_CLOSED`, on walking away (`PLAYER_INTERACTION_MANAGER_FRAME_HIDE` type 17, no `MAIL_CLOSED` then) or once `MailFrame` hides (`qualityOfLife.mailItems`) |
| qualityOfLife/GroupBuffs.lua | `QualityOfLife.GroupBuffs` | Out-of-combat list of group members missing your buffs; per-class editable list (`qualityOfLife.groupBuffsList[CLASS]`, entries `{id, who=self/solo/group/tanks, on}`), rank-agnostic name match (Forever: casts the highest rank the member is high enough level for, `GroupBuffs.CastFor`; spell level from `GetSpellLevelLearned`, else stepped down after a "too low level" error), reapply under `groupBuffsRefresh` minutes, pets ignored; secure click-to-cast icons. Optional first row (`groupBuffsGems`, Forever setting) when your best known `Conjure Mana <gem>` spell (from `SpellMacros.ManaGems`) has no gem in the bags: icon casts it (`Buffs.GemReminder`). Editor in ConvenienceSections (General UI) |
| widgets/Widgets.lua | `Widgets` | Widget framework: creation, positioning, lock/unlock |
| widgets/Respec.lua | `Widgets.RespecStatus` | **Forever only** (Camelot TOC): widgets `respecTalents` (trait tree, `C_Traits` currency `spent`) and `respecLegacy` (classic `GetTalentInfo` ranks) showing time until the respec cost steps down (every `stepDays`, default 7 (one week), after the last respec; the step rule is assumed, not confirmed). No API gives the respec date, so a fall in spent points (per spec group/config) is noted as a respec; `/lunarespec talents|legacy <days ago>` enters one by hand, `/lunarespec step <days>` sets the step length (`widgets.<key>.characters[GUID]`, never exported) |
| widgets/ProfessionCooldowns.lua | `Widgets.ProfessionCooldownList` | **Forever only** (Camelot TOC): widget `professionCooldowns` for Mooncloth, transmutes and any recipe with a cooldown, across characters (tooltip). Read with `C_TradeSkillUI.GetRecipeCooldown` while the profession window is open and after crafting; spell cooldown tried at login (GetTime 32-bit wrap corrected). Saved as clock times in `widgets.professionCooldowns.characters["Name - Realm"][recipeID]`, never exported |
| widgets/*.lua | — | Individual widgets (FPS, bags, spec, durability, hearthstone, keystone, etc.) |
| **LunaUITweaks_Config** (load-on-demand) | | |
| Config.lua | — | Entry point for the config UI |
| config/ConfigMain.lua | `Config` | Config window shell, tab navigation, panel wiring |
| config/Theme.lua | `ConfigTheme` | Charcoal-and-mint config visual style |
| config/SettingsData.lua | `SettingsData` | Safe parser/validator for settings import strings (no code execution) |
| config/ForeverPanels.lua | — | Placeholder panels for features unavailable on Forever |
| config/panels/*.lua | `ConfigSetup.*` | Individual settings panels, one per module  |
| **LunaUITweaks_Games** (load-on-demand) | | |
| games/Games.lua | `Games` | Mini-game framework and launcher |
| games/BarrelsModel.lua | `BarrelsModel` | Board/round logic for Barrels |
| games/*.lua | — | Individual games (Snek, Bombs, Gems, Cards, Tiles, Boxes, Slide, Lights, Blocks, Barrels) |
| **LunaUITweaks_Nameplates** (separate addon and repo, sibling folder, version 1.0, `LunaNameplatesDB`) | | Tank-threat colours, quest marks and cast-at-you outlines on enemy nameplates; works alone (own window `/lunanameplates`, `/lnp`, `/lnp debug`; own `Client`, `EventBus` and `Secret` copies) or as a "Nameplates" tab in this config window via `RegisterConfigPanel`. Takes over the old `UIThingsDB.nameplateColors` settings on first run; stands down if Luna still has the code built in. Not part of this repo or `.pkgmeta` |
| **LunaUITweaks_Bags** | | |
| Bags.lua, Model.lua, Views.lua | — | Categorized combined bags and banks (`/luitbags`). Forever bank window has a "Deposit Mats" button (`Bags.DepositMaterials`, `Deposit.lua`): moves crafting materials (trade goods or flagged reagents, never item class 5 spell components; not favorites/vendor marks) from the bags into the bank, one right-click deposit per 0.2 s, stops when the bank stops taking items. Junk (grey) items go into the Vendor section in the bags view by default (`LunaUITweaksBagsDB.junkToVendor ~= false`; off keeps the Junk section; banks always keep it). Free Space has one tile per kind of bag (`Bags.FreeKind`: regular / reagent / special) with its own count. Opens in combat: a secure state snippet binds the bag keys to `LunaUITweaks_BagsSecureToggle` from combat start to end; `Bags.Prime` lays the hidden window out at `PLAYER_REGEN_DISABLED`; in combat `Render` only refreshes buttons in place |
| NewItems.lua, Deposit.lua, Config.lua | — | Session new-item tracking, Warband deposit, config panel |
| Marks.lua | — | Favorites / Vendor sections: per-character, per-exact-item (GUID) marks set by dropping on a section's "+" tile (Alt+right-click removes); Vendor items sold with greys via `LunaUITweaksAPI.BagsSellVendorItems` (called from Vendor.lua) |
| **LunaUITweaks_ActionBars** | | |
| ActionBars.lua, Layout.lua, Appearance.lua, Settings.lua | — | Prototype square action bars with precise layout (`/luitbars`) |
| Config.lua, Diagnostics.lua | — | Config panel and taint/state diagnostics report |

## EventBus

Single-frame centralized event dispatcher. Modules use this instead of creating their own event frames.

```lua
local EventBus = addonTable.EventBus
EventBus.Register(event, callback)           -- subscribe
EventBus.Unregister(event, callback)         -- unsubscribe (reference equality)
-- Unit events (UNIT_*): deliver only the listed units via RegisterUnitEvent frames.
-- Use these instead of Register for UNIT_* events; the shared bus frame would
-- otherwise receive the event for every unit (all nameplates and raid members).
EventBus.RegisterUnitEvent(event, unitOrUnits, callback, moduleName)  -- "player" or {"party1", ...}
EventBus.UnregisterUnitEvent(event, unitOrUnits, callback)           -- nil units = all
EventBus.RegisterUnit(event, unit, callback, moduleName)             -- legacy single-unit form
```

`EventBus.Unregister(event, callback)` also removes that callback's unit-filtered registrations.

## AddonComm

Centralized addon messaging over `C_ChatInfo.SendAddonMessage`. Prefix `"LunaUI"`, format `MODULE:ACTION:PAYLOAD`.

```lua
addonTable.Comm.Register(module, action, callback)            -- receive
addonTable.Comm.Send(module, action, payload, legacyPrefix, legacyMessage)  -- send
addonTable.Comm.IsAllowed()    -- in group + not hidden
addonTable.Comm.GetChannel()   -- "RAID", "PARTY", or nil
```

Legacy prefix `"LunaVer"` (addon version checks) is still supported for older clients.

## Companion Addon API

`LunaUITweaksAPI` is a global table defined in Core.lua that companion addons (e.g. `LunaUITweaks_UnitFrames`) can use to inject tabs into the config window.

```lua
-- Call from companion ADDON_LOADED handler:
LunaUITweaksAPI.RegisterConfigPanel(key, name, icon, setupFunc)
-- setupFunc signature: function(panel, navBtn, configWindow)

-- Shared UI helpers (available after SharedHelpers.lua loads):
LunaUITweaksAPI.Helpers  -- same as addonTable.ConfigHelpers
```

Because the config window is built lazily on first open, companion registrations made at ADDON_LOADED time are always processed before the window is created.

## Config Navigation Order

Addon Versions **must always be the last tab**. Built-in modules occupy IDs 1–24 (ID 6 is unused since Kick was removed). Companion panels are inserted at 25, 26, … and Addon Versions shifts accordingly. When adding new built-in modules, insert before Addon Versions and increment its ID, plus the `24 + i` / `25 + #companionPanels` offsets in `ConfigMain.lua`.

Current tab order: 1=QuestReminder, 2=QuestAuto, 3=XpBar, 4=Combat, 5=CastBar, 7=MplusTimer, 8=Minimap, 9=Coordinates, 10=Frames, 11=DamageMeter, 12=Vendor, 13=Loot, 14=Notifications, 15=Reagents, 16=TalentManager, 17=Talent, 18=Misc, 19=Widgets, 20=Warehousing, 21=QueueTimer, 22=Destroy, 23=BuffAlerts, 24=CompactGroupFinder, then companions (including panels registered via `RegisterConfigPanel`, e.g. Cooldown Manager, Proc Alerts, and the Nameplates and Objective Tracker companions), then AddonVersions (last=25+companions).

## LunaUITweaks-Specific Conventions

- Color values stored as `{ r, g, b, a }` — `ApplyDefaults` treats tables with an `r` field as leaf values
- Movable frames use lock/unlock pattern: unlocked = draggable; locked = mouse disabled
- No external library dependencies — everything self-contained
- `UNIT_SPELLCAST_INTERRUPTED` `interruptedBy` GUID is a secret value during combat — cannot be read by addons
- C_DamageMeter live combat fields (`sourceGUID`, `name`, `totalAmount`, `amountPerSecond`, `maxAmount`) are all secret — never copy to your own table
- **Line endings are mixed** (some files CRLF, some LF, some both). Keep each file's existing endings when editing; don't normalise whole files.
- **No StaticPopups anywhere.** Use `LunaUITweaksAPI.Style.Confirm{...}` (one Luna frame per `key`; see `utils/Style.lua`). Apart from the read-only `hooksecurefunc("StaticPopup_Show")` in Misc and `StaticPopup_Hide("PARTY_INVITE")`, no code touches the StaticPopup system. Original rule: Showing a StaticPopup from addon code taints Blizzard's shared popup list, which can break later secure popups. Use a small `BasicFrameTemplateWithInset` dialog instead (see `DamageMeter.lua` reset prompt, `Loot.lua` `LunaLootRollConfirm`, `BarSaver.lua` prompt). Some older config pages still use StaticPopup for confirmations.
- **Combat lockdown:** protected work (macros, action slots, secure attributes, showing/hiding protected frames) happens out of combat; queue it and run it on `PLAYER_REGEN_ENABLED`. To show or hide protected frames in combat, use a `SecureHandlerStateTemplate` frame with `RegisterStateDriver(f, "combat", "[combat] combat; peace")`. `SetFrameRef` and `SetAttribute` only work out of combat. Only pass a frame to `SetFrameRef` once it is protected: a frame becomes protected when it gets its first secure child, and a reference to an unprotected frame gives "Invalid frame handle".
- **Taint reports:** `BlockedActions.lua` records `ADDON_ACTION_BLOCKED`/`FORBIDDEN` against Luna; check `/luit blocked` after taint-sensitive changes.

**Frame positioning migration status:**

Migrated to CENTER anchor ✓: `DamageMeter`, `Frames`, `Widgets`

Not yet migrated (dynamic GetPoint): `XpBar`, `CastBar`, `Combat`, `MinimapCustom`

## API Documentation

- `docs/` — WoW API docs extracted from the in-game client. **Consult `docs/index.md` first** for any WoW API lookup.
- `.api/` — Addon-specific API reference with caveats, secret-value warnings, and taint patterns. **Consult `.api/index.md` first** before using any WoW API. Add new APIs here when introduced.

## Daily Prompts (3)

Each of these prompts may have been done already today — use existing files as a baseline and mark changes. Move all fixed or completed items to the end so there is a record but it becomes more readable.

1. In-depth code review: performance, readability, memory leaks. Write to `.claude/codereview.md`.
2. Suggest possible future features with ease estimates. Write to `.claude/features.md`.
3. 20 widget ideas and improvements with ease estimates. Write to `.claude/widgets.md`.
