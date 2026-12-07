local addonName, addonTable                             = ...
_G[addonName]                                           = addonTable

addonTable.Core                                         = {}

-- Retail currency helpers are namespaced; retain compatibility with older clients.
function addonTable.Core.FormatMoney(copper, fontHeight)
    local formatter = C_CurrencyInfo and C_CurrencyInfo.GetCoinTextureString or _G.GetCoinTextureString
    if type(formatter) == "function" then return formatter(copper, fontHeight) end
    return string.format("%dg %ds %dc", math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100)
end

-- ============================================================
-- Companion Addon Integration API
-- Companion addons can call LunaUITweaksAPI.RegisterConfigPanel()
-- from their ADDON_LOADED handler to inject a tab into the
-- LunaUITweaks config window.
-- ============================================================
LunaUITweaksAPI = {
    _pendingPanels = {},
    --- Register a config panel in the LunaUITweaks config window.
    -- @param key      string   Unique key matching your DB key (e.g. "unitFrames")
    -- @param name     string   Display name shown in the sidebar
    -- @param icon     string   Optional sidebar icon texture path
    -- @param setupFunc function Called as setupFunc(panel, navBtn, configWindow)
    RegisterConfigPanel = function(key, name, icon, setupFunc)
        if addonTable.Client and not addonTable.Client.Supports(key) then return end
        table.insert(LunaUITweaksAPI._pendingPanels, {
            key   = key,
            name  = name,
            icon  = icon or "Interface\\Icons\\Inv_Misc_Gear_01",
            setup = setupFunc,
        })
    end,
    Helpers = nil, -- populated by SharedHelpers.lua after it loads
}

-- ============================================================
-- Key Binding display names (read by WoW's Key Bindings UI)
-- ============================================================
BINDING_HEADER_LUNAUITWEAKS                             = "Luna's UI Tweaks"
_G["BINDING_NAME_LUNAUITWEAKS_GAME_LEFT"]               = "Game: Left"
_G["BINDING_NAME_LUNAUITWEAKS_GAME_RIGHT"]              = "Game: Right"
_G["BINDING_NAME_LUNAUITWEAKS_GAME_ROTATECW"]           = "Game: Up"
_G["BINDING_NAME_LUNAUITWEAKS_GAME_ROTATECCW"]          = "Game: Down"
_G["BINDING_NAME_LUNAUITWEAKS_GAME_SOFTDROP"]           = "Game: Soft Drop"
_G["BINDING_NAME_LUNAUITWEAKS_GAME_HARDDROP"]           = "Game: Hard Drop"
_G["BINDING_NAME_LUNAUITWEAKS_GAME_PAUSE"]              = "Game: Pause"

-- Centralized Safe Timer Wrapper
--- Safely executes a function after a delay using C_Timer
-- @param delay number Delay in seconds
-- @param func function Function to execute
function addonTable.Core.SafeAfter(delay, func)
    if not func then
        return
    end
    if C_Timer and C_Timer.After then
        pcall(C_Timer.After, delay, func)
    end
end

--- Repeating timer driven by an AnimationGroup: the client waits out the interval,
-- so no Lua runs between ticks (unlike a throttled OnUpdate) and no timer closure
-- is created per tick. Same shape as C_Timer.NewTicker: fn(ticker), ticker:Cancel().
-- Host frames of cancelled tickers are reused, so restarting one does not leak frames.
local tickerHosts = {}
function addonTable.Core.NewTicker(interval, fn)
    local ticker = { cancelled = false }
    local host = table.remove(tickerHosts)
    if not host then
        host = CreateFrame("Frame")
        if not host.CreateAnimationGroup then return C_Timer.NewTicker(interval, fn) end
        host.group = host:CreateAnimationGroup()
        host.anim = host.group:CreateAnimation("Animation")
        host.group:SetLooping("REPEAT")
    end
    host.anim:SetDuration(interval)
    host.group:SetScript("OnLoop", function()
        if not ticker.cancelled then fn(ticker) end
    end)
    function ticker:Cancel()
        if self.cancelled then return end
        self.cancelled = true
        host.group:Stop()
        host.group:SetScript("OnLoop", nil)
        tickerHosts[#tickerHosts + 1] = host
    end
    function ticker:IsCancelled() return self.cancelled end
    host.group:Play()
    return ticker
end

--- Speak a TTS message using the best available API
-- @param message string Text to speak
-- @param voiceType number Voice index (0 = Standard, 1 = Alternate)
function addonTable.Core.SpeakTTS(message, voiceType)
    if not message then return end
    voiceType = voiceType or 0
    if TextToSpeech_Speak then
        local voiceID = TextToSpeech_GetSelectedVoice and TextToSpeech_GetSelectedVoice(voiceType) or nil
        pcall(TextToSpeech_Speak, message, voiceID)
    elseif C_VoiceChat and C_VoiceChat.SpeakText then
        pcall(C_VoiceChat.SpeakText, 0, message, voiceType, 1.0, false)
    end
end

--- Returns the current character's key string "Name - Realm", cached after first call.
-- Forever: first names are not unique (characters have surnames), so the key carries
-- the full name ("Doomie Mcdoom - Realm"); and since client 1.60.1.71037 GetRealmName
-- answers "", so the realm is the one this account's saved keys already carry.
local characterKey
local function PublicString(v)
    if not addonTable.Secret.IsPublic(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end
local function Unspaced(v) return (v:gsub("%s+", "")) end
-- Realm for Forever keys: the live one when the client gives it (remembered), else
-- the last one remembered, else the most common realm among saved keys.
local function ForeverRealm()
    local store = LunaUITweaks_CharacterData
    local live = PublicString(GetRealmName())
    if live then
        if type(store) == "table" then store.foreverRealm = live end
        return live
    end
    if type(store) ~= "table" then return nil end
    if PublicString(store.foreverRealm) then return store.foreverRealm end
    local votes, best, most = {}, nil, 0
    for key in pairs(store.characters or {}) do
        local realm = type(key) == "string" and key:match("^.- %- (.+)$")
        if realm then
            votes[realm] = (votes[realm] or 0) + 1
            if votes[realm] > most then best, most = realm, votes[realm] end
        end
    end
    store.foreverRealm = best
    return best
end
-- First name and full name ("Doomie", "Doomie Mcdoom"). UnitFullName's second value
-- is the surname on Forever (the realm, or nothing, when there is none).
local function ForeverNames(realm)
    local name, second = UnitFullName("player")
    name, second = PublicString(name), PublicString(second)
    if not name then return nil end
    local first, rest = name:match("^([^%s%-]+)[%s%-]+(.+)$")
    if first then return first, first .. " " .. rest end
    if not second then
        local _, surname = UnitName("player")
        second = PublicString(surname)
    end
    local live = PublicString(GetNormalizedRealmName and GetNormalizedRealmName())
    if second and Unspaced(second) ~= (realm and Unspaced(realm)) and Unspaced(second) ~= live then
        return name, name .. " " .. second
    end
    return name, name
end
function addonTable.Core.GetCharacterKey()
    if characterKey then return characterKey end
    if addonTable.Client and addonTable.Client.isForever then
        -- Saved keys (realm) and the surname are only reliable once logged in.
        local realm = ForeverRealm() or "Forever"
        local _, full = ForeverNames(realm)
        if full then
            local key = full .. " - " .. realm
            if IsLoggedIn() and LunaUITweaks_CharacterData then characterKey = key end
            return key
        end
    end
    -- SafeUnitName short-circuits the concat if UnitName returns a secret
    -- string (can happen under TWW 12.0 secure code paths).
    local name = addonTable.Secret.SafeUnitName("player", "Unknown")
    characterKey = name .. " - " .. GetRealmName()
    return characterKey
end

-- Forever: merge records saved under older keys into the current form, once per
-- login: "Name - " (saved after the realm went empty) into "Name - Realm", then this
-- character's "First - Realm" into "First Surname - Realm". Tables keep the newer
-- record (lastSeen) and gain fields only the other had; numbers use `combine`, else
-- the newer key's value (`fromIsNewer`: the empty-realm key was written after the
-- realm key; the full-name key after the first-name key).
local function MergeEntry(tbl, from, to, combine, fromIsNewer)
    if type(tbl) ~= "table" or from == to or tbl[from] == nil then return end
    local old, cur = tbl[from], tbl[to]
    if cur == nil then
        tbl[to] = old
    elseif type(old) == "table" and type(cur) == "table" then
        local newer, older = cur, old
        if (tonumber(old.lastSeen) or 0) > (tonumber(cur.lastSeen) or 0) then newer, older = old, cur end
        for k, v in pairs(older) do if newer[k] == nil then newer[k] = v end end
        tbl[to] = newer
    elseif type(old) == "number" and type(cur) == "number" then
        if combine then tbl[to] = combine(old, cur) elseif fromIsNewer then tbl[to] = old end
    end
    tbl[from] = nil
end
local function KeyedStores()
    local widgets = UIThingsDB and UIThingsDB.widgets or {}
    local stores = {
        {LunaUITweaks_CharacterData and LunaUITweaks_CharacterData.characters},
        {LunaUITweaks_ReagentData and LunaUITweaks_ReagentData.characters},
        {LunaUITweaks_WarehousingData and LunaUITweaks_WarehousingData.characters},
        {widgets.bags and widgets.bags.goldData},
        -- Jump counts made under both keys add up.
        {widgets.jumps and widgets.jumps.lifetime, function(a, b) return a + b end},
    }
    for _, item in pairs(LunaUITweaks_WarehousingData and LunaUITweaks_WarehousingData.items or {}) do
        if type(item) == "table" and item.minKeepChars then stores[#stores + 1] = {item.minKeepChars} end
    end
    return stores
end
function addonTable.Core.MigrateForeverKeys()
    if not (addonTable.Client and addonTable.Client.isForever) then return end
    local realm = ForeverRealm()
    if not realm then return end
    local first, full = ForeverNames(realm)
    for _, store in ipairs(KeyedStores()) do
        local tbl, combine = store[1], store[2]
        if type(tbl) == "table" then
            local empty = {}
            for key in pairs(tbl) do
                local name = type(key) == "string" and key:match("^(.-) %- $")
                if name and name ~= "" then empty[#empty + 1] = name end
            end
            for _, name in ipairs(empty) do MergeEntry(tbl, name .. " - ", name .. " - " .. realm, combine, true) end
            if first and full and first ~= full then
                MergeEntry(tbl, first .. " - " .. realm, full .. " - " .. realm, combine)
            end
        end
    end
end
local keyMigration = CreateFrame("Frame")
keyMigration:RegisterEvent("PLAYER_LOGIN")
keyMigration:SetScript("OnEvent", function(self)
    self:UnregisterAllEvents()
    pcall(addonTable.Core.MigrateForeverKeys)
end)

--- Abbreviate large numbers for display (e.g. 1500000 -> "1.5M", 12500 -> "12.5K")
-- @param value number
-- @return string
function addonTable.Core.AbbreviateNumber(value)
    if value >= 1000000 then
        return string.format("%.1fM", value / 1000000)
    elseif value >= 10000 then
        return string.format("%.1fK", value / 1000)
    end
    return tostring(math.floor(value + 0.5))
end

--------------------------------------------------------------
-- Character Registry
-- Central store for all known alts, shared across modules.
-- Backed by the LunaUITweaks_CharacterData SavedVariable.
--------------------------------------------------------------
addonTable.Core.CharacterRegistry = {}
local CharacterRegistry = addonTable.Core.CharacterRegistry

local function EnsureCharDB()
    LunaUITweaks_CharacterData = LunaUITweaks_CharacterData or {}
    LunaUITweaks_CharacterData.characters = LunaUITweaks_CharacterData.characters or {}
end

--- Register (or update) a character in the central registry.
-- Called by each module on login/scan with the character key and known metadata.
-- @param key string "Name - Realm"
-- @param class string class token e.g. "PALADIN" (optional)
-- @param module string module name that last updated this record (optional)
function CharacterRegistry.Register(key, class, module)
    EnsureCharDB()
    local existing = LunaUITweaks_CharacterData.characters[key] or {}
    existing.class = class or existing.class
    existing.lastSeen = time()
    if module then
        existing.modules = existing.modules or {}
        existing.modules[module] = time()
    end
    LunaUITweaks_CharacterData.characters[key] = existing
end

--- Get all known characters sorted alphabetically by key.
-- @return table Array of { key, class, lastSeen, modules }
function CharacterRegistry.GetAll()
    EnsureCharDB()
    local chars = {}
    for key, data in pairs(LunaUITweaks_CharacterData.characters) do
        table.insert(chars, {
            key = key,
            class = data.class,
            lastSeen = data.lastSeen or 0,
            modules = data.modules or {},
        })
    end
    table.sort(chars, function(a, b) return a.key < b.key end)
    return chars
end

--- Get all character keys sorted alphabetically.
-- @return table Array of key strings
function CharacterRegistry.GetAllKeys()
    EnsureCharDB()
    local keys = {}
    for key in pairs(LunaUITweaks_CharacterData.characters) do
        table.insert(keys, key)
    end
    table.sort(keys)
    return keys
end

--- Delete a character from the registry AND from all module data stores.
-- @param key string "Name - Realm"
function CharacterRegistry.Delete(key)
    EnsureCharDB()
    LunaUITweaks_CharacterData.characters[key] = nil

    -- Remove from Reagents data
    if LunaUITweaks_ReagentData and LunaUITweaks_ReagentData.characters then
        LunaUITweaks_ReagentData.characters[key] = nil
    end

    -- Remove from Warehousing data
    if LunaUITweaks_WarehousingData and LunaUITweaks_WarehousingData.characters then
        LunaUITweaks_WarehousingData.characters[key] = nil
    end

    -- Remove minKeepChars references in Warehousing items
    if LunaUITweaks_WarehousingData and LunaUITweaks_WarehousingData.items then
        for _, itemData in pairs(LunaUITweaks_WarehousingData.items) do
            if itemData.minKeepChars then
                itemData.minKeepChars[key] = nil
                local hasAny = false
                for _ in pairs(itemData.minKeepChars) do
                    hasAny = true; break
                end
                if not hasAny then itemData.minKeepChars = nil end
            end
        end
    end
end

--- Return a recursively independent copy of a saved-data value.
local function DeepCopy(value, seen)
    if type(value) ~= "table" then return value end

    seen = seen or {}
    if seen[value] then return seen[value] end

    local copy = {}
    seen[value] = copy
    for key, child in pairs(value) do
        copy[DeepCopy(key, seen)] = DeepCopy(child, seen)
    end
    return copy
end

--- Recursively applies independent default values to a settings table.
-- Missing tables are copied rather than shared with DEFAULTS. If an older or
-- corrupted setting has the wrong type, the default shape replaces it.
-- @param db table The settings table to populate
-- @param defaults table The default values to apply
local function ApplyDefaults(db, defaults)
    for key, value in pairs(defaults) do
        if type(value) == "table" then
            if db[key] == nil then
                db[key] = DeepCopy(value)
            elseif type(db[key]) ~= "table" then
                db[key] = DeepCopy(value)
            else
                ApplyDefaults(db[key], value)
            end
        elseif db[key] == nil or type(db[key]) ~= type(value)
            or (type(value) == "number" and (db[key] ~= db[key] or db[key] == math.huge or db[key] == -math.huge)) then
            db[key] = value
        end
    end
end

-- Saved-data migrations run before defaults are merged. Add migrations as
-- migrations[oldVersion] = function(db) ... end, where the function upgrades
-- oldVersion to oldVersion + 1.
local CURRENT_SCHEMA_VERSION = 1
local migrations = {}

local function RunMigrations(db)
    local version = tonumber(db.schemaVersion) or 0
    if version < 0 then version = 0 end

    -- Never stamp a database created by a newer addon version as older.
    if version > CURRENT_SCHEMA_VERSION then return end

    while version < CURRENT_SCHEMA_VERSION do
        local migrate = migrations[version]
        if migrate then migrate(db) end
        version = version + 1
    end

    db.schemaVersion = CURRENT_SCHEMA_VERSION
end

-- Logging System
addonTable.Core.LogLevel = {
    DEBUG = 0,
    INFO = 1,
    WARN = 2,
    ERROR = 3
}

addonTable.Core.currentLogLevel = addonTable.Core.LogLevel.INFO

local LOG_COLORS = {
    [0] = "888888", -- DEBUG (gray)
    [1] = "00FF00", -- INFO (green)
    [2] = "FFFF00", -- WARN (yellow)
    [3] = "FF0000"  -- ERROR (red)
}

--- Centralized logging function
-- @param module string Module name (e.g., "Vendor", "Combat")
-- @param msg string Message to log
-- @param level number Optional. Log level (default: INFO)
function addonTable.Core.Log(module, msg, level)
    level = level or addonTable.Core.LogLevel.INFO
    if level < addonTable.Core.currentLogLevel then return end

    local prefix = string.format("|cFF%s[Luna %s]|r", LOG_COLORS[level] or "FFFFFF", module or "Core")
    print(prefix .. " " .. tostring(msg))
end

--- Event handler for ADDON_LOADED
-- Initializes saved variables with defaults and modules
-- @param self frame The event frame
-- @param event string The event name
local function OnEvent(self, event, ...)
    if event == "ADDON_LOADED" and ... == addonName then
        UIThingsDB = UIThingsDB or {}
        RunMigrations(UIThingsDB)

        -- Default Settings Table
        local DEFAULTS = {
            nameplateColors = {
                enabled = true,
                idle = { r = 0.65, g = 0.55, b = 0.18 },
                idleNeutral = { r = 0.90, g = 0.82, b = 0.45 }, -- out of combat, neutral mobs
                noTank = { r = 0.85, g = 0.20, b = 0.20 },
                selfThreat = { r = 1.00, g = 0.50, b = 0.10 }, -- you (not a tank) have threat
                otherTank = { r = 0.25, g = 0.50, b = 0.90 },
                selfTank = { r = 0.25, g = 0.75, b = 0.35 },
                tapped = { r = 0.55, g = 0.55, b = 0.55 }, -- mob tagged by someone else
                questMarks = {
                    enabled = true,
                    icon = true,
                    border = true,
                    borderColor = { r = 1, g = 0.82, b = 0, a = 1 },
                    progress = true,
                    size = 20,
                    anchor = "RIGHT",
                    hideInInstances = false,
                },
                -- NameplateCastTarget.lua: outline enemies casting at you
                castTarget = { enabled = true, color = { r = 1, g = 0.15, b = 0.15, a = 1 }, thickness = 3 },
            },
            vendor = {
                enabled = false,
                autoRepair = true,
                useGuildRepair = false,
                sellGreys = true,
                repairThreshold = 20,
                onlyCheckDurabilityOOC = true,
                font = "Fonts\\FRIZQT__.TTF",
                fontSize = 24,
                warningLocked = true,
                warningPos = { point = "TOP", x = 0, y = -150 },
                -- Bag Space Warnings
                bagWarningEnabled = true,
                bagWarningThreshold = 5, -- Warn when 5 or fewer free slots
                bagWarningPos = { point = "TOP", x = 0, y = -200 },
                -- Shift-click (unstackable) / Alt-click merchant items to buy several
                bulkBuy = true,
                itemList = true, -- list beside the vendor window, known recipes hidden (VendorList.lua)
                itemListConfirm = 1, -- gold: the list asks before buying anything dearer
            },
            loot = {
                enabled = false,
                showAll = false,
                growUp = true,
                fasterLoot = false,
                fasterLootDelay = 0.3,
                duration = 3,
                minQuality = 1,
                font = "Fonts\\FRIZQT__.TTF",
                fontSize = 14,
                iconSize = 32,
                whoLootedFontSize = 12,
                anchor = { point = "CENTER", x = 0, y = 200 },
                showCurrency = false,
                showGold = false,
                minGoldAmount = 10000, -- copper (1 gold = 10000 copper)
                showItemLevel = true,
                highlightBagUpgrades = false,
                autoGreed = false,
                autoGreedUnequippable = false,
                rollResponses = true, -- who picked need/greed/pass, beside each roll window
                confirmBonusRoll = true,
                confirmBonusPass = true,
            },
            combat = {
                enabled = false,
                locked = true,
                font = "Fonts\\FRIZQT__.TTF",
                fontSize = 18,
                colorInCombat = { r = 1, g = 1, b = 1 },
                colorOutCombat = { r = 0.5, g = 0.5, b = 0.5 },
                pos = { point = "CENTER", x = 0, y = 0 },
                combatLog = {
                    dungeonNormal = false,
                    dungeonHeroic = false,
                    dungeonMythic = false,
                    mythicPlus = false,
                    raidLFR = false,
                    raidNormal = false,
                    raidHeroic = false,
                    raidMythic = false,
                    -- Forever only (no difficulties): any dungeon / any raid
                    dungeons = false,
                    raids = false,
                },
                reminders = {
                    locked = true,
                    flask = true,
                    food = true,
                    weaponBuff = true,
                    pet = true,
                    classBuff = true,
                    font = "Fonts\\FRIZQT__.TTF",
                    fontSize = 12,
                    iconSize = 24,
                    pos = { point = "TOP", x = 0, y = -100 },
                    onlyInGroup = true,
                    consumableUsage = {
                        flask = {},
                        food = {},
                        weapon = {}
                    }
                },
                consumableUsage = {
                    flask = {},
                    food = {},
                    weapon = {}
                }
            },
            frames = {
                enabled = false,
                list = {}
            },
            encounterBars = {
                enabled = false, timeline = true, pulls = true, breaks = true,
                locked = true, growUp = false, hideTimeline = true,
                width = 280, height = 24, spacing = 4, maxBars = 8,
                font = "Fonts\\FRIZQT__.TTF", fontSize = 12,
                color = { r = 0.15, g = 0.7, b = 0.6 },
                urgentColor = { r = 1, g = 0.35, b = 0.2 },
                timerColor = { r = 0.35, g = 0.6, b = 1 },
                countdown = false, timerCountdown = true,
                recordedCountdown = true,
                timerStartSound = true,
                pullSeconds = 10, breakMinutes = 5, shortCommands = false,
                emphasize = false, emphasizeThreshold = 10,
                emphasizeWidth = 320, emphasizeHeight = 30, emphasizeFontSize = 16,
                emphasizeColor = { r = 1, g = 0.55, b = 0.15 },
                indicators = true, dueNow = true,
                dueNowColor = { r = 1, g = 0.15, b = 0.15 },
                emphasizeGlow = true, emphasizeSound = false, emphasizeGrowUp = false,
                limitHorizon = false, horizon = 60,
                customTimers = {}, nextCustomTimerID = 1,
                flights = true, flightTimes = {}, flightRates = {}, -- FlightTimer.lua
                customColor = { r = 0.7, g = 0.4, b = 1 },
                emphasizePos = { point = "CENTER", x = -330, y = 100 },
                encounterPos = { point = "CENTER", x = 330, y = 100 },
                timerPos = { point = "CENTER", x = 0, y = 180 },
            },
            cooldownManager = {
                enabled = true,
                essential = {enabled=true, growthDirection="RIGHT", columns=6, iconSize=40, spacing=4, pos={point="CENTER",x=-130,y=-180}},
                utility = {enabled=true, growthDirection="RIGHT", columns=6, iconSize=32, spacing=4, pos={point="CENTER",x=-106,y=-260}},
                buffs = {enabled=true, growthDirection="RIGHT", columns=6, iconSize=40, spacing=4, pos={point="CENTER",x=-130,y=-80}},
                buffBars = {enabled=true, growthDirection="DOWN", columns=10, barWidth=260, barHeight=30, spacing=4, pos={point="CENTER",x=180,y=-80}},
            },
            qualityOfLife = {
                enabled = true, cursor = true, cursorSize = 28, cursorAlpha = 1,
                cursorClassColor = true, cursorColor = {r=0.05,g=0.82,b=0.62},
                autoOpen = true, excludeWarbound = true, unwrapCollections = true,
                skipCinematics = true, hideTutorials = true, hideTalkingHead = true,
                spellRanks = true, -- Forever only (qualityOfLife/SpellRanks.lua)
                talentPoints = true, talentPointsPos = {point="TOP",x=0,y=-160},
                groupBuffs = true, groupBuffsPos = {point="CENTER",x=-300,y=150}, groupBuffsRefresh = 5,
                mailItems = true, -- mailbox item list (qualityOfLife/MailItems.lua)
                movement = true, movementTts = true, movementVoice = 0,
                timeSpiral = true, gateway = true, battleRes = true,
                alertFontSize = 24,
                movementPos = {point="CENTER",x=0,y=100},
                spiralPos = {point="CENTER",x=0,y=150},
                gatewayPos = {point="CENTER",x=0,y=190},
                battleResPos = {point="CENTER",x=220,y=-100},
                movementExtraSpells = "",
            },
            procAlerts = {
                enabled = false, combatOnly = true, outputChannel = "Master",
                rules = {}, discovered = {},
            },
            mailRules = { enabled = true, nextID = 0, rules = {}, expiryAlert = true, expiryDays = 5, expiry = {}, expiryNew = {} }, -- MailRules.lua: UIThingsDB.mailRules.rules
            combatNumbers = { hide = false, saved = {} }, -- Combat.lua: Blizzard's floating combat numbers, turned off from the Combat page
            autoTrade = { enabled = false, highlight = true, fullPartyOnly = false, healerStacks = 1, otherStacks = 1, itemName = "Conjured Water" },
            castProcs = { enabled = false, outputChannel = "Master", rules = {} },
            buffAlerts = {
                enabled = true,
                outputChannel = "master",
                customSounds = {},
                nextSoundID = 1,
                knownAuras = {},
                categories = {},
                nextCategoryID = 1,
                rules = {},
            },
            compactGroupFinder = {
                enabled = false,
                rowHeight = 30,
                showActivity = true,
                showPlaystyle = false,
                showVoiceChat = true,
                showRating = true,
                showMemberCount = true,
                showRoleData = true,
            },
            -- Global font for Luna's own UI (utils/Style.lua); per-module sizes stay in each module.
            general = { font = "Fonts\\FRIZQT__.TTF" },
            misc = {
                enabled = false,
                ahFilter = false,
                workOrderFilter = true,
                personalOrders = false,
                personalOrdersCheckAtLogon = false,
                ttsEnabled = true,
                ttsMessage = "Personal order arrived",
                ttsVoice = 0, -- 0 = Standard, 1 = Alternate 1
                alertDuration = 5,
                alertColor = { r = 1, g = 0, b = 0, a = 1 },
                uiScaleEnabled = false,
                uiScale = 0.711,
                autoAcceptFriends = false,
                autoAcceptGuild = false,
                autoAcceptEveryone = false,
                allowRL = true,
                mailNotification = false,
                mailTtsEnabled = true,
                mailTtsMessage = "You've got mail",
                mailTtsVoice = 0,
                mailAlertDuration = 5,
                mailAlertColor = { r = 1, g = 0.82, b = 0, a = 1 },
                autoInviteEnabled = false,
                autoInviteKeywords = "inv,invite",
                quickDestroy = false,
                classColorTooltips = false,
                showSpellID = false,
                boeAlert = false,
                boeMinQuality = 4, -- 2=Uncommon, 3=Rare, 4=Epic, 5=Legendary
                boeAlertDuration = 5,
                boeAlertColor = { r = 0.63, g = 0.21, b = 0.93, a = 1 }, -- epic purple
                deathNotify = false,
                deathTtsEnabled = true,
                deathTtsMessage = "{name} died",
                deathTtsVoice = 0,
                deathMaxCount = 3,
                whisperAlert = false,
                whisperAlertDuration = 5,
                whisperAlertColor = { r = 1, g = 0, b = 0, a = 1 },
                whisperTtsEnabled = false,
                whisperTtsMessage = "Whisper from {name}",
                whisperTtsVoice = 0,

            },
            minimap = {
                angle = 45,
                minimapEnabled = false,
                minimapShape = "ROUND",
                minimapPos = { point = "TOPRIGHT", relPoint = "TOPRIGHT", x = -7, y = -7 },
                minimapShowZone = true,
                minimapZoneFont = "Fonts\\FRIZQT__.TTF",
                minimapZoneFontSize = 12,
                minimapZoneFontColor = { r = 1, g = 1, b = 1 },
                minimapZoneOffset = { x = 0, y = 4 },
                minimapShowClock = true,
                minimapClockFont = "Fonts\\FRIZQT__.TTF",
                minimapClockFontSize = 11,
                minimapClockFontColor = { r = 1, g = 1, b = 1 },
                minimapClockFormat = "24H",
                minimapClockTimeSource = "local",
                minimapClockOffset = { x = 0, y = -4 },
                minimapShowCoords = false,
                minimapCoordsFont = "Fonts\\FRIZQT__.TTF",
                minimapCoordsFontSize = 11,
                minimapCoordsFontColor = { r = 1, g = 1, b = 1 },
                minimapCoordsOffset = { x = 0, y = -20 },
                minimapBorderColor = { r = 0, g = 0, b = 0, a = 1 },
                minimapBorderSize = 3,
                minimapShowMail = true,
                minimapShowTracking = true,
                minimapShowAddonCompartment = true,
                minimapShowCraftingOrder = true,
                minimapDrawerEnabled = false,
                minimapDrawerLocked = true,
                minimapDrawerPos = { point = "TOPRIGHT", relPoint = "TOPRIGHT", x = -200, y = -7 },
                minimapDrawerButtonSize = 32,
                minimapDrawerPadding = 4,
                minimapDrawerColumns = 6,
                minimapDrawerBorderColor = { r = 0.3, g = 0.3, b = 0.3, a = 1 },
                minimapDrawerBorderSize = 2,
                minimapDrawerBgColor = { r = 0, g = 0, b = 0, a = 0.7 },
            },
            talentReminders = {
                enabled = false,
                alertOnDifficulties = {
                    dungeonNormal = false,
                    dungeonHeroic = false,
                    dungeonMythic = false,
                    mythicPlus = true,
                    dungeonTimewalking = true,
                    dungeonFollower = true,
                    raidLFR = false,
                    raidNormal = false,
                    raidHeroic = true,
                    raidMythic = true,
                    raidTimewalking = true
                },
                playSound = true,
                useTTS = true,
                ttsVolume = 1.0,
                showPopup = true,
                showChatMessage = true,
                alertFont = "Fonts\\FRIZQT__.TTF",
                alertFontSize = 12,
                alertIconSize = 16,
                alertPos = { point = "CENTER", x = 0, y = 0 }
            },
            talentManager = {
                enabled = true,
                panelWidth = 280,
                font = "Fonts\\FRIZQT__.TTF",
                fontSize = 11,
                showBorder = true,
                borderColor = { r = 0.3, g = 0.3, b = 0.3, a = 1 },
                showBackground = true,
                backgroundColor = { r = 0.05, g = 0.05, b = 0.05, a = 0.9 },
                collapsedSections = {},
                ejCache = {},
            },
            widgets = {
                enabled = false,
                locked = true,
                showWoWOnly = false,
                showAddonMemory = true,
                sessionStaticOnly = false,
                font = "Fonts\\FRIZQT__.TTF",
                fontSize = 12,
                strata = "LOW",
                fontColor = { r = 1, g = 1, b = 1, a = 1 },
                time = { enabled = false, point = "CENTER", x = 0, y = 0, condition = "always" },
                fps = { enabled = false, point = "CENTER", x = 0, y = -20, condition = "always" },
                bags = { enabled = false, point = "CENTER", x = 0, y = -40, goldData = {}, condition = "always" },
                spec = { enabled = false, point = "CENTER", x = 0, y = -60, condition = "always" },
                durability = { enabled = false, point = "CENTER", x = 0, y = -80, condition = "always" },
                combat = { enabled = false, point = "CENTER", x = 0, y = -100, condition = "always" },
                friends = { enabled = false, point = "CENTER", x = 0, y = -120, condition = "always" },
                guild = { enabled = false, point = "CENTER", x = 0, y = -140, condition = "always" },
                group = { enabled = false, point = "CENTER", x = 0, y = -160, condition = "always" },
                teleports = { enabled = false, point = "CENTER", x = 0, y = -180, condition = "always" },
                keystone = { enabled = false, point = "CENTER", x = 0, y = -200, condition = "always" },
                weeklyReset = { enabled = false, point = "CENTER", x = 0, y = -220, condition = "always" },
                coordinates = { enabled = false, point = "CENTER", x = 0, y = -240, condition = "always" },
                battleRes = { enabled = false, point = "CENTER", x = 0, y = -260, condition = "instance" },
                speed = { enabled = false, point = "CENTER", x = 0, y = -280, condition = "always" },
                itemLevel = { enabled = false, point = "CENTER", x = 0, y = -300, condition = "always" },
                volume = { enabled = false, point = "CENTER", x = 0, y = -320, condition = "always" },
                zone = { enabled = false, point = "CENTER", x = 0, y = -340, condition = "always" },
                pvp = { enabled = false, point = "CENTER", x = 0, y = -360, condition = "always" },
                mythicRating = { enabled = false, point = "CENTER", x = 0, y = -380, condition = "always" },
                vault = { enabled = false, point = "CENTER", x = 0, y = -400, condition = "always" },
                darkmoonFaire = { enabled = false, point = "CENTER", x = 0, y = -420, condition = "always" },
                mail = { enabled = false, point = "CENTER", x = 0, y = -440, condition = "always" },
                pullCounter = { enabled = false, point = "CENTER", x = 0, y = -460, condition = "instance" },
                hearthstone = { enabled = false, point = "CENTER", x = 0, y = -480, condition = "always" },
                currency = { enabled = false, point = "CENTER", x = 0, y = -500, condition = "always", customIDs = {} },
                sessionStats = { enabled = false, point = "CENTER", x = 0, y = -520, condition = "always" },
                readyCheck = { enabled = false, point = "CENTER", x = 0, y = -540, condition = "group" },
                lockouts = { enabled = false, point = "CENTER", x = 0, y = -560, condition = "always" },
                xpRep = { enabled = false, point = "CENTER", x = 0, y = -560, condition = "always" },
                haste = { enabled = false, point = "CENTER", x = 0, y = -580, condition = "always" },
                manaRegen = { enabled = false, point = "CENTER", x = 0, y = -740, condition = "always" },
                crit = { enabled = false, point = "CENTER", x = 0, y = -600, condition = "always" },
                mastery = { enabled = false, point = "CENTER", x = 0, y = -620, condition = "always" },
                vers = { enabled = false, point = "CENTER", x = 0, y = -640, condition = "always" },
                waypointDistance = { enabled = false, point = "CENTER", x = 0, y = -660, condition = "always" },
                addonComm = { enabled = false, point = "CENTER", x = 0, y = -680, condition = "group" },
                wheeCheck = { enabled = false, point = "CENTER", x = 0, y = -700, condition = "nocombat" },
                pullTimer = { enabled = false, point = "CENTER", x = 0, y = -720, condition = "group" },
                deadGroup = { enabled = false, point = "CENTER", x = 0, y = -740, condition = "group" },
                respecTalents = { enabled = false, point = "CENTER", x = 0, y = -780, condition = "always", characters = {} },
                respecLegacy = { enabled = false, point = "CENTER", x = 0, y = -800, condition = "always", characters = {} },
                jumps = { enabled = false, point = "CENTER", x = 0, y = -760, condition = "always", lifetime = {}, postChampions = false },
            },
            castBar = {
                enabled = false,
                locked = true,
                width = 250,
                height = 20,
                pos = { point = "CENTER", x = 0, y = -200 },
                barTexture = "Interface\\TargetingFrame\\UI-StatusBar",
                useClassColor = false,
                barColor = { r = 1, g = 0.7, b = 0, a = 1 },
                bgColor = { r = 0, g = 0, b = 0, a = 0.7 },
                borderColor = { r = 0, g = 0, b = 0, a = 1 },
                borderSize = 2,
                font = "Fonts\\FRIZQT__.TTF",
                fontSize = 12,
                showIcon = true,
                showSpellName = true,
                showCastTime = true,
                showSpark = true,
                showQueueWindow = true,
                showLatency = true,
                showTicks = true,
                showGCD = true,
                nonInterruptibleColor = { r = 0.7, g = 0.7, b = 0.7, a = 1 },
                failedColor = { r = 1, g = 0, b = 0, a = 1 },
                channelColor = { r = 0, g = 0.6, b = 1, a = 1 },
                targetBar = {
                    enabled = false,
                    locked = true,
                    pos = { point = "CENTER", x = 0, y = -230 },
                    barColor = { r = 1, g = 0.3, b = 0.3, a = 1 },
                },
                focusBar = {
                    enabled = false, locked = true, width = 250, height = 20,
                    pos = { point = "CENTER", x = 0, y = -260 },
                    barColor = { r = 1, g = 0.7, b = 0, a = 1 },
                },
            },
            addonComm = {
                hideFromWorld = false,
                debugMode = false
            },
            reagents = {
                enabled = false,
                trackAllItems = false,
            },
            questAuto = {
                enabled = false,
                autoAcceptQuests = true,
                autoTurnIn = true,
                acceptTrivial = false,
                autoGossip = true,
                shiftToPause = true,
            },
            questReminder = {
                enabled = false,
                ttsEnabled = true,
                ttsMessage = "You've got quests",
                ttsVoice = 0,
                showPopup = true,
                showChatMessage = true,
                playSound = true,
                popupPos = { point = "CENTER", x = 0, y = 0 },
                frameWidth = 350,
                frameHeight = 250,
                showBorder = true,
                borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 },
                showBackground = true,
                backgroundColor = { r = 0.05, g = 0.05, b = 0.05, a = 0.92 },
            },
            spawnWatch = {
                pos = { point = "CENTER", x = 0, y = 200 },
                lastName = "",
            },
            dungeonProgress = {
                enabled = true,
                locked = true,
                showToast = true,
                pos = { point = "CENTER", x = -400, y = 100 },
                best = {},
            },
            mplusTimer = {
                enabled = false,
                locked = true,
                font = "Fonts\\FRIZQT__.TTF",
                fontSize = 12,
                timerFontSize = 20,
                pos = { point = "CENTER", x = 0, y = 0 },
                barWidth = 250,
                barHeight = 8,
                showDeaths = true,
                showAffixes = true,
                showForces = true,
                showBosses = true,
                showSplits = true,
                showBossForcePct = true,
                bgColor = { r = 0, g = 0, b = 0, a = 0.5 },
                borderColor = { r = 0.3, g = 0.3, b = 0.3, a = 1 },
                borderSize = 1,
                autoSlotKeystone = false,
                rerollReminder = true,
                rerollTts = true,
                -- Text colors
                timerColor = { r = 1, g = 1, b = 1 },
                timerWarningColor = { r = 1, g = 1, b = 0.2 },
                timerDepletedColor = { r = 1, g = 0.2, b = 0.2 },
                timerSuccessColor = { r = 0.2, g = 1, b = 0.2 },
                deathColor = { r = 1, g = 0.2, b = 0.2 },
                keyColor = { r = 1, g = 0.82, b = 0 },
                affixColor = { r = 0.8, g = 0.8, b = 0.8 },
                bossCompleteColor = { r = 0, g = 1, b = 0 },
                bossIncompleteColor = { r = 1, g = 1, b = 1 },
                -- Bar colors
                barPlusThreeColor = { r = 0.2, g = 0.8, b = 0.2 },
                barPlusTwoColor = { r = 0.9, g = 0.9, b = 0.2 },
                barPlusOneColor = { r = 0.9, g = 0.3, b = 0.2 },
                forcesBarColor = { r = 0.4, g = 0.6, b = 1.0 },
                forcesTextColor = { r = 0.4, g = 0.8, b = 1.0 },
                forcesCompleteColor = { r = 0.2, g = 1, b = 0.2 },
                runHistory = {},
            },
            coordinates = {
                enabled = false,
                locked = true,
                pos = { point = "CENTER", x = 0, y = 0 },
                width = 220,
                height = 200,
                showBorder = true,
                borderColor = { r = 0.4, g = 0.4, b = 0.4, a = 1 },
                showBackground = true,
                backgroundColor = { r = 0.1, g = 0.1, b = 0.1, a = 0.8 },
                font = "Fonts\\FRIZQT__.TTF",
                fontSize = 12,
                registerWayCommand = false,
                waypoints = {},
            },
            warehousing = {
                enabled = false,
                locked = true,
                framePos = { point = "CENTER", x = 0, y = 0 },
                frameBorderColor = { r = 0.3, g = 0.3, b = 0.3, a = 1 },
                frameBorderSize = 2,
                frameBgColor = { r = 0, g = 0, b = 0, a = 0.8 },
                autoBuyEnabled = true,
                goldReserve = 500,  -- never spend below this many gold
                confirmAbove = 100, -- confirm popup if purchase total exceeds this many gold
            },
            tankDebuffs = {
                enabled=false, onlyTanking=true, bossOnly=true,
                player={enabled=true,iconSize=48,maxIcons=5,fontSize=16,x=-280,y=120},
                other={enabled=true,iconSize=48,maxIcons=5,fontSize=16,x=40,y=120},
            },
            tankExternals = {
                enabled=false, onlyTanking=true, showExternals=true, showCooldowns=true,
                iconSize=40, maxIcons=5, fontSize=14, x=-280, y=200, extraSpellIDs="",
            },
            gearReview = { enabled = true, notify = true, showEqual = true, ignored = {} },
            destroy = {
                enabled = false,
                autoShow = true,
                includeBoE = false,
                includeCrafted = false,
                framePos = { point = "CENTER", x = 0, y = 0 },
                bgColor = { r = 0.05, g = 0.05, b = 0.05, a = 0.9 },
                borderColor = { r = 0.3, g = 0.3, b = 0.3, a = 1 },
                frameStrata = "BACKGROUND",
                excludedItems = {}, -- itemID -> true; protected from disenchant actions
            },
            queueTimer = {
                enabled = false,
                showText = true,
                dynamicColor = true,
                width = 280,
                height = 16,
                barColor = { r = 0.2, g = 0.85, b = 0.2, a = 1 },
                bgColor  = { r = 0,   g = 0,    b = 0,   a = 0.8 },
                pos = { x = 0, y = -150 },
            },
            xpBar = {
                enabled = false,
                locked = true,
                pos = { point = "BOTTOM", x = 0, y = 10 },
                width = 600,
                height = 20,
                font = "Fonts\\FRIZQT__.TTF",
                fontSize = 11,
                barColor     = { r = 0.337, g = 0.388, b = 1,    a = 1    },
                restedColor  = { r = 0.3,   g = 0.1,   b = 0.8,  a = 0.6  },
                pendingColor = { r = 1,     g = 0.82,  b = 0,    a = 0.85 },
                bgColor      = { r = 0,     g = 0,     b = 0,    a = 0.6  },
                xpBonusPct   = 0,
                showLevel = true,
                showXPText = true,
                showPercent = true,
                showTimers = true,
                showAtMaxLevel = false,
                hideBlizzardBar = false,
                repBarEnabled = false,
                repBarColor = { r = 0.0, g = 0.8, b = 0.2, a = 1 },
            },
            damageMeter = {
                enabled        = false,
                locked         = true,
                numMeters      = 1,
                dockToFrame    = 0,
                clearOnInstance = true,
                width          = 280,
                height         = 400,
                barHeight      = 18,
                useClassColors = true,
                frameStrata    = "MEDIUM",
                pos            = { point = "CENTER", x = 300, y = 0 },
                bgColor        = { r = 0.05, g = 0.05, b = 0.05, a = 0.92 },
                borderColor    = { r = 0.3,  g = 0.3,  b = 0.3,  a = 1    },
                borderSize     = 1,
                titleBgColor   = { r = 0.1,  g = 0.1,  b = 0.1,  a = 1    },
                titleTextColor = { r = 1,    g = 1,    b = 1,    a = 1    },
                barBgColor     = { r = 0.12, g = 0.12, b = 0.12, a = 1    },
                barColor       = { r = 0.2,  g = 0.5,  b = 0.9,  a = 1    },
                barTextColor   = { r = 1,    g = 1,    b = 1,    a = 1    },
                showDps        = false,
                showTooltip    = false,
                showIcons      = false,
                showRank       = false,
                pinSelf        = false,
                meter1         = { type = "damage",  session = "current" },
                meter2         = { type = "healing", session = "current" },
            },
            games = {
                closeInCombat = true,
                barrels = { bestRound = 0 },
                snek = {
                    highScore = 0,
                },
                bombs = {},
                gems = {
                    highScore = 0,
                },
                cards = {},
                game2048 = {
                    highScore = 0,
                },
                lights = {
                    best = 0,
                },
            },
        }

        if addonTable.Client then addonTable.Client.ApplySettings(DEFAULTS) end

        -- Expose defaults for config panels (used by reset buttons)
        addonTable.Core.DEFAULTS = DEFAULTS

        -- Apply all defaults
        ApplyDefaults(UIThingsDB, DEFAULTS)
        if addonTable.Client then addonTable.Client.ApplySettings(UIThingsDB) end
        if addonTable.Style then addonTable.Style.ApplyFonts() end

        -- Apply debug mode from saved settings
        if UIThingsDB.addonComm and UIThingsDB.addonComm.debugMode then
            addonTable.Core.currentLogLevel = addonTable.Core.LogLevel.DEBUG
        end

        self:UnregisterEvent("ADDON_LOADED")

        -- Initialize Modules
        -- Note: Config.Initialize() is NOT called here — the window is built lazily
        -- on first open so companion addons can register their panels first.

        if addonTable.Minimap and addonTable.Minimap.Initialize then
            addonTable.Minimap.Initialize()
        end

        if addonTable.Frames and addonTable.Frames.Initialize then
            addonTable.Frames.Initialize()
        end

        if addonTable.TalentReminder and addonTable.TalentReminder.Initialize then
            addonTable.TalentReminder.Initialize()
        end

        if addonTable.Widgets and addonTable.Widgets.Initialize then
            addonTable.Widgets.Initialize()
        end

        if addonTable.QuestReminder and addonTable.QuestReminder.Initialize then
            addonTable.QuestReminder.Initialize()
        end

        if addonTable.DamageMeter and addonTable.DamageMeter.Initialize then
            addonTable.DamageMeter.Initialize()
        end

        -- Slash Commands
        SLASH_UITHINGS1 = "/luit"
        SLASH_UITHINGS2 = "/luithings"

        -- LunaUITweaks_OpenConfig is a lightweight loader defined in Loaders.lua.
        SlashCmdList["UITHINGS"] = function(msg)
            local cmd = msg and msg:lower():match("^(%S+)") or ""
            if cmd == "compat" then
                addonTable.Client.PrintStatus()
                return
            elseif cmd == "paste" then
                if addonTable.Coordinates and addonTable.Coordinates.ShowPasteDialog then
                    addonTable.Coordinates.ShowPasteDialog()
                end
                return
            elseif cmd == "npdebug" then
                if addonTable.NameplateQuestMarks and addonTable.NameplateQuestMarks.DebugTarget then
                    addonTable.NameplateQuestMarks.DebugTarget()
                end
                return
            elseif cmd == "blocked" then
                if addonTable.BlockedActions then
                    addonTable.BlockedActions.Print(msg:lower():match("^%S+%s+(%S+)"))
                end
                return
            elseif cmd == "perf" then
                if addonTable.Profiler and addonTable.Profiler.Toggle then
                    addonTable.Profiler.Toggle()
                end
                return
            end
            LunaUITweaks_OpenConfig()
        end
    end
end

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", OnEvent)
