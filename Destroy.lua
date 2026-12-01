-- Destroy.lua
-- Disenchant helper: while resting, lists bag gear that is unusable by your
-- class (wrong armor type, shields, weapon types the class can't use) or lower
-- ilvl than what you have equipped in every matching slot,
-- and provides a one-click Disenchant button (secure macro cast).

local addonName, addonTable = ...
local Destroy = {}
addonTable.Destroy = Destroy

local EventBus = addonTable.EventBus
local Helpers  -- resolved lazily from the shared core helper table

local DISENCHANT_SPELL_ID = 13262
-- Forever mages: Comprehension deciphers class scrolls ("Requires Comprehension").
-- Spell 1296017 "Comprehend Scroll"; the name is only a fallback lookup.
local COMPREHEND_SPELL_ID = 1296017
local COMPREHEND_NAMES = { "Comprehend Scroll" }
local comprehendID

-- Enum.ItemArmorSubclass: 1=Cloth 2=Leather 3=Mail 4=Plate
local CLASS_ARMOR = {
    MAGE = 1, PRIEST = 1, WARLOCK = 1,
    ROGUE = 2, DRUID = 2, MONK = 2, DEMONHUNTER = 2,
    HUNTER = 3, SHAMAN = 3, EVOKER = 3,
    WARRIOR = 4, PALADIN = 4, DEATHKNIGHT = 4,
}

-- Shields (Enum.ItemArmorSubclass 6), same on both clients.
local CAN_USE_SHIELD = { WARRIOR = true, PALADIN = true, SHAMAN = true }

-- Enum.ItemWeaponSubclass usable per class: 0 1H axe, 1 2H axe, 2 bow, 3 gun,
-- 4 1H mace, 5 2H mace, 6 polearm, 7 1H sword, 8 2H sword, 9 warglaive,
-- 10 staff, 13 fist, 15 dagger, 16 thrown, 18 crossbow, 19 wand.
-- Classes missing from a table are never treated as unable to use a weapon.
local W = function(...) local t = {} for _, id in ipairs({ ... }) do t[id] = true end return t end
local USABLE_WEAPONS
if addonTable.Client and addonTable.Client.isForever then
    -- Classic proficiencies (same table as Loot.lua's auto greed).
    USABLE_WEAPONS = {
        WARRIOR = W(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18),
        PALADIN = W(0, 1, 4, 5, 6, 7, 8),
        HUNTER  = W(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 18),
        ROGUE   = W(2, 3, 4, 7, 13, 15, 16, 18),
        PRIEST  = W(4, 10, 15, 19),
        MAGE    = W(7, 10, 15, 19),
        WARLOCK = W(7, 10, 15, 19),
        SHAMAN  = W(0, 1, 4, 5, 10, 13, 15),
        DRUID   = W(4, 5, 6, 10, 13, 15),
    }
else
    USABLE_WEAPONS = {
        WARRIOR     = W(0, 1, 4, 5, 6, 7, 8, 10, 13, 15),
        PALADIN     = W(0, 1, 4, 5, 6, 7, 8),
        DEATHKNIGHT = W(0, 1, 4, 5, 6, 7, 8),
        HUNTER      = W(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 18),
        ROGUE       = W(0, 4, 7, 13, 15),
        PRIEST      = W(4, 10, 15, 19),
        MAGE        = W(7, 10, 15, 19),
        WARLOCK     = W(7, 10, 15, 19),
        SHAMAN      = W(0, 1, 4, 5, 10, 13, 15),
        DRUID       = W(4, 5, 6, 10, 13, 15),
        MONK        = W(0, 4, 6, 7, 10, 13),
        DEMONHUNTER = W(0, 7, 9, 13),
        EVOKER      = W(0, 1, 4, 5, 7, 8, 10, 13, 15),
    }
end

-- True for armor, shields and weapons the class can never use.
function Destroy.IsUnusableGear(classFile, classID, subClassID, equipLoc)
    if not classFile or not subClassID then return false end
    if classID == 4 then
        -- Armor of a type the class can never wear (cloaks are usable by all)
        if equipLoc ~= "INVTYPE_CLOAK" and subClassID >= 1 and subClassID <= 4 then
            local usable = CLASS_ARMOR[classFile]
            return usable ~= nil and subClassID ~= usable
        end
        if subClassID == 6 then return CAN_USE_SHIELD[classFile] == nil and CLASS_ARMOR[classFile] ~= nil end
    elseif classID == 2 then
        -- 14 miscellaneous and 20 fishing poles are left alone.
        if subClassID == 14 or subClassID == 20 then return false end
        local usable = USABLE_WEAPONS[classFile]
        return usable ~= nil and not usable[subClassID]
    end
    return false
end

-- equipLoc -> inventory slot(s) the item competes with
local EQUIP_SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 },
    INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 16 }, INVTYPE_RANGEDRIGHT = { 16 },
}

local mainFrame = nil
local deButton = nil
local rowPool = {}
local items = {}   -- { bag, slot, link, icon, ilvl, reason }
local closedByUser = false
local pendingRefresh = false
local merchantOpen = false
local RefreshList
local disenchantBusy = false
local busyGeneration = 0
local activeDisenchantCast

local function SetDisenchantBusy(busy)
    disenchantBusy = busy
    if InCombatLockdown() then
        pendingRefresh = true
        return
    end
    if busy then
        if deButton then
            deButton:Disable()
            deButton:SetText("Disenchanting...")
        end
        for _, row in ipairs(rowPool) do row:Disable() end
    elseif RefreshList then
        RefreshList()
    end
end

local function ReleaseDisenchant(delay)
    busyGeneration = busyGeneration + 1
    local generation = busyGeneration
    C_Timer.After(delay, function()
        if generation ~= busyGeneration then return end
        activeDisenchantCast = nil
        SetDisenchantBusy(false)
    end)
end

local function OnDisenchantClick(self, button)
    if button ~= "LeftButton" or disenchantBusy or InCombatLockdown() then return end
    if not Destroy.CanDestroy() then return end
    if not self:GetAttribute("macrotext1") or self:GetAttribute("macrotext1") == "" then return end
    SetDisenchantBusy(true)
    -- Failed attempts may never produce a cast event. Do not leave the UI stuck.
    if not activeDisenchantCast then ReleaseDisenchant(1) end
end

local function OnDisenchantCast(event, unit, castGUID, spellID)
    if unit ~= "player" or (spellID ~= DISENCHANT_SPELL_ID and spellID ~= comprehendID) then return end
    if event == "UNIT_SPELLCAST_START" then
        busyGeneration = busyGeneration + 1
        activeDisenchantCast = castGUID
        SetDisenchantBusy(true)
    elseif disenchantBusy and (not activeDisenchantCast or activeDisenchantCast == castGUID) then
        -- Allow the consumed item's bag update to land before arming the next macro.
        ReleaseDisenchant(0.5)
    end
end

local disenchantEvents = { "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_STOP",
    "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }

local function GetExcludedItems()
    UIThingsDB.destroy.excludedItems = UIThingsDB.destroy.excludedItems or {}
    return UIThingsDB.destroy.excludedItems
end

local function IsItemExcluded(itemID)
    return itemID and GetExcludedItems()[itemID] == true
end

-- ============================================================
-- Eligibility
-- ============================================================

local function IsEnchanter()
    return IsPlayerSpell(DISENCHANT_SPELL_ID) or IsSpellKnown(DISENCHANT_SPELL_ID)
end

-- Spell ID of the Comprehension skill when this character knows it.
local function ComprehendSpell()
    if comprehendID and (IsPlayerSpell(comprehendID) or IsSpellKnown(comprehendID)) then return comprehendID end
    comprehendID = nil
    local _, classFile = UnitClass("player")
    if classFile ~= "MAGE" or not C_Spell or not C_Spell.GetSpellInfo then return nil end
    if IsPlayerSpell(COMPREHEND_SPELL_ID) or IsSpellKnown(COMPREHEND_SPELL_ID) then
        comprehendID = COMPREHEND_SPELL_ID
        return comprehendID
    end
    for _, name in ipairs(COMPREHEND_NAMES) do
        local ok, info = pcall(C_Spell.GetSpellInfo, name)
        local id = ok and type(info) == "table" and info.spellID
        if id and (IsPlayerSpell(id) or IsSpellKnown(id)) then
            comprehendID = id
            return id
        end
    end
end

function Destroy.CanDestroy()
    return IsEnchanter() or ComprehendSpell() ~= nil
end

local function IsVendorMode()
    return not IsEnchanter() and merchantOpen and MerchantFrame and MerchantFrame:IsShown()
end

local function SellItem(item)
    if InCombatLockdown() or not UIThingsDB.destroy.enabled or not IsVendorMode() or not item then return end
    if item.scroll or IsItemExcluded(item.itemID) then return end
    local info = C_Container.GetContainerItemInfo(item.bag, item.slot)
    -- Revalidate the slot at click time; bag contents can change between updates.
    if not info or info.isLocked or info.hyperlink ~= item.link then return end
    C_Container.UseContainerItem(item.bag, item.slot)
end

local function EscapePattern(text)
    return (text:gsub("([^%w])", "%%%1"))
end

local function MatchesFormatString(text, formatString)
    if type(text) ~= "string" or type(formatString) ~= "string" then return false end

    local pattern = "^"
    local position = 1
    while true do
        local placeholderStart, placeholderEnd = formatString:find("%%[sd]", position)
        local literalEnd = placeholderStart and placeholderStart - 1 or #formatString
        pattern = pattern .. EscapePattern(formatString:sub(position, literalEnd))
        if not placeholderStart then break end
        pattern = pattern .. (formatString:sub(placeholderEnd, placeholderEnd) == "d" and "%d+" or ".+")
        position = placeholderEnd + 1
    end
    return text:match(pattern .. "$") ~= nil
end

local function IsCraftedItem(bag, slot)
    if not C_TooltipInfo or not C_TooltipInfo.GetBagItem then return false end

    local tooltipData = C_TooltipInfo.GetBagItem(bag, slot)
    local lines = tooltipData and tooltipData.lines
    local Secret = addonTable.Secret
    if not lines or (Secret and not Secret.CanAccessValue(lines)) then return false end

    local lineTypes = Enum and Enum.TooltipDataLineType
    local craftingQualityType = lineTypes and lineTypes.ProfessionCraftingQuality

    for _, line in ipairs(lines) do
        if not Secret or Secret.CanAccessValue(line) then
            local lineType = line.type
            if craftingQualityType
                and (not Secret or Secret.CanAccessValue(lineType))
                and lineType == craftingQualityType then
                return true
            end

            local text = line.leftText
            if text and (not Secret or Secret.CanAccessValue(text)) then
                if MatchesFormatString(text, _G.ITEM_CRAFTED_BY)
                    or MatchesFormatString(text, _G.ITEM_CREATED_BY) then
                    return true
                end
            end
        end
    end
    return false
end

-- True for a scroll whose tooltip says "Requires Comprehension (n)".
local function IsComprehensionScroll(bag, slot)
    if not C_TooltipInfo or not C_TooltipInfo.GetBagItem then return false end
    local tooltipData = C_TooltipInfo.GetBagItem(bag, slot)
    local lines = tooltipData and tooltipData.lines
    local Secret = addonTable.Secret
    if not lines or (Secret and not Secret.CanAccessValue(lines)) then return false end
    for _, line in ipairs(lines) do
        local text = (not Secret or Secret.CanAccessValue(line)) and line.leftText
        if text and (not Secret or Secret.CanAccessValue(text)) and type(text) == "string"
            and text:find("Comprehension", 1, true) and MatchesFormatString(text, _G.ITEM_MIN_SKILL) then
            return true
        end
    end
    return false
end

-- Returns reason string if the item should be listed, nil otherwise
local function EvaluateItem(info, bag, slot)
    if not info or not info.hyperlink or info.isLocked then return nil end
    if ComprehendSpell() and IsComprehensionScroll(bag, slot) then return "Scroll" end
    local quality = info.quality
    -- Only Uncommon..Epic gear can be disenchanted
    if not quality or quality < 2 or quality > 4 then return nil end

    local _, _, _, equipLoc, _, classID, subClassID = C_Item.GetItemInfoInstant(info.hyperlink)
    if classID ~= 2 and classID ~= 4 then return nil end -- weapon/armor only
    if not equipLoc or not EQUIP_SLOTS[equipLoc] then return nil end

    -- Gear marked Favorite or Vendor in Luna Bags is never offered for disenchanting.
    if LunaUITweaksAPI.BagsMarkOf and LunaUITweaksAPI.BagsMarkOf(bag, slot) then return nil end

    if C_Item.IsCosmeticItem and C_Item.IsCosmeticItem(info.hyperlink) then return nil end

    if not info.isBound and not UIThingsDB.destroy.includeBoE then return nil end
    if not UIThingsDB.destroy.includeCrafted and IsCraftedItem(bag, slot) then return nil end

    -- Wrong armor type, a shield, or a weapon type the class can't use.
    local _, classFile = UnitClass("player")
    if Destroy.IsUnusableGear(classFile, classID, subClassID, equipLoc) then
        return "Unusable"
    end

    -- Lower ilvl than what is equipped in every candidate slot.
    -- An empty candidate slot means the item could still be an upgrade -- skip.
    local itemLevel = C_Item.GetDetailedItemLevelInfo(info.hyperlink)
    if not itemLevel then return nil end
    for _, invSlot in ipairs(EQUIP_SLOTS[equipLoc]) do
        local equippedLink = GetInventoryItemLink("player", invSlot)
        if not equippedLink then return nil end
        local equippedIlvl = C_Item.GetDetailedItemLevelInfo(equippedLink)
        if not equippedIlvl or itemLevel >= equippedIlvl then return nil end
    end
    return "Low ilvl"
end

local function ScanBags()
    wipe(items)
    for bag = 0, 4 do
        for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local reason = EvaluateItem(info, bag, slot)
            if reason then
                local ilvl = C_Item.GetDetailedItemLevelInfo(info.hyperlink) or 0
                local itemID = C_Item.GetItemInfoInstant(info.hyperlink)
                local itemName = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
                    or (C_Item.GetItemInfo or GetItemInfo)(info.hyperlink)
                table.insert(items, {
                    bag = bag, slot = slot,
                    link = info.hyperlink,
                    itemID = itemID,
                    name = itemName,
                    icon = info.iconFileID,
                    quality = info.quality,
                    ilvl = ilvl,
                    reason = reason,
                    scroll = reason == "Scroll",
                    excluded = IsItemExcluded(itemID),
                })
            end
        end
    end

    -- The rendered rows and "Disenchant Next" both consume this array in
    -- order, so sort once here to keep every interaction lowest ilvl first.
    table.sort(items, function(a, b)
        local aLevel, bLevel = a.ilvl or 0, b.ilvl or 0
        if aLevel ~= bLevel then return aLevel < bLevel end

        local aName, bName = (a.name or a.link or ""):lower(), (b.name or b.link or ""):lower()
        if aName ~= bName then return aName < bName end
        if a.bag ~= b.bag then return a.bag < b.bag end
        return a.slot < b.slot
    end)
end

-- ============================================================
-- Window
-- ============================================================

local function GetRow(index)
    if rowPool[index] then return rowPool[index] end
    -- Each row is itself a secure macro button so clicking it disenchants
    -- that specific item (macrotext is assigned per-item in RefreshList).
    local row = CreateFrame("Button", "LunaUITweaks_DestroyRow" .. index, mainFrame.scrollChild,
        "SecureActionButtonTemplate")
    row:SetHeight(22)
    row:SetPoint("LEFT", 0, 0)
    row:SetPoint("RIGHT", 0, 0)
    row:SetAttribute("type1", "macro")
    local useKeyDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
    if useKeyDown then
        row:RegisterForClicks("LeftButtonDown", "RightButtonDown")
    else
        row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    end

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT", 2, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    row.nameFS = row:CreateFontString(nil, "OVERLAY", "LunaFontHighlightSmall")
    row.nameFS:SetPoint("LEFT", row.icon, "RIGHT", 5, 0)
    row.nameFS:SetPoint("RIGHT", row, "RIGHT", -70, 0)
    row.nameFS:SetJustifyH("LEFT")
    row.nameFS:SetWordWrap(false)

    row.infoFS = row:CreateFontString(nil, "OVERLAY", "LunaFontNormalSmall")
    row.infoFS:SetPoint("RIGHT", -4, 0)
    row.infoFS:SetJustifyH("RIGHT")

    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")

    row:SetScript("OnEnter", function(self)
        if not self.bagID then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetBagItem(self.bagID, self.slotID)
        if self.excluded then
            GameTooltip:AddLine("|cffaaaaaaExcluded from disenchanting and selling|r")
        else
            GameTooltip:AddLine(IsVendorMode() and "|cff88ff88Left-click to sell this item|r"
                or "|cff88ff88Left-click to disenchant this item|r")
        end
        GameTooltip:AddLine("|cffffd100Right-click to toggle include/exclude|r")
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Use PostClick so the SecureActionButtonTemplate retains ownership of
    -- OnClick and can execute the left-button disenchant macro.
    row:SetScript("PostClick", function(self, button)
        if button == "LeftButton" then
            SellItem(self.sellItem)
            OnDisenchantClick(self, button)
            return
        end
        if button ~= "RightButton" or not self.itemID or InCombatLockdown() then return end
        local excluded = GetExcludedItems()
        if excluded[self.itemID] then
            excluded[self.itemID] = nil
        else
            excluded[self.itemID] = true
        end
        RefreshList()
    end)

    rowPool[index] = row
    return row
end

local function BuildMacroText(bag, slot, scroll)
    local spellID = scroll and ComprehendSpell() or (not scroll and IsEnchanter() and DISENCHANT_SPELL_ID)
    if not spellID then return "" end
    return "/cast " .. (C_Spell.GetSpellName(spellID) or (scroll and "Comprehend Scroll" or "Disenchant"))
        .. "\n/use " .. bag .. " " .. slot
end

local function UpdateDisenchantButton()
    if InCombatLockdown() then return end
    if disenchantBusy then
        SetDisenchantBusy(true)
        return
    end
    local first
    for _, item in ipairs(items) do
        if not item.excluded then
            first = item
            break
        end
    end
    if first then
        deButton.sellItem = first
        deButton:SetAttribute("macrotext1", BuildMacroText(first.bag, first.slot, first.scroll))
        deButton:SetText(IsVendorMode() and "Sell Next" or "Disenchant Next")
        deButton:SetEnabled(Destroy.CanDestroy() or not not IsVendorMode())
    else
        deButton.sellItem = nil
        deButton:SetAttribute("macrotext1", "")
        deButton:SetText(IsVendorMode() and "Nothing to Sell" or "Nothing to Disenchant")
        deButton:Disable()
    end
end

RefreshList = function()
    if not mainFrame or InCombatLockdown() then return end
    if disenchantBusy then return end
    mainFrame.title:SetText(IsVendorMode() and "Destroy - Sell Gear" or "Disenchant")
    ScanBags()

    for _, row in ipairs(rowPool) do row:Hide() end

    local yOff = 0
    local excludedCount = 0
    for i, item in ipairs(items) do
        local row = GetRow(i)
        row:Enable()
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", mainFrame.scrollChild, "TOPLEFT", 0, -yOff)
        row:SetPoint("RIGHT", mainFrame.scrollChild, "RIGHT", 0, 0)
        row.bagID, row.slotID, row.itemID = item.bag, item.slot, item.itemID
        row.excluded = item.excluded
        row.sellItem = item
        -- Keep the secure action type stable. Toggling a protected attribute
        -- from nil back to "macro" during a click can leave the row inert;
        -- an empty macro safely disables excluded rows instead.
        row:SetAttribute("type1", "macro")
        row:SetAttribute("macrotext1", item.excluded and "" or BuildMacroText(item.bag, item.slot, item.scroll))
        row.icon:SetTexture(item.icon)
        row.icon:SetDesaturated(item.excluded)
        row.nameFS:SetText(item.name or item.link)
        if item.excluded then
            excludedCount = excludedCount + 1
            row.nameFS:SetTextColor(0.45, 0.45, 0.45)
            row.infoFS:SetTextColor(0.45, 0.45, 0.45)
            row.infoFS:SetText(item.ilvl .. " Excluded")
        else
            local color = ITEM_QUALITY_COLORS[item.quality]
            row.nameFS:SetTextColor(color and color.r or 1, color and color.g or 1, color and color.b or 1)
            row.infoFS:SetTextColor(1, 0.82, 0)
            row.infoFS:SetText(item.ilvl .. " |cffaaaaaa" .. item.reason .. "|r")
        end
        row:Show()
        yOff = yOff + 23
    end
    mainFrame.scrollChild:SetHeight(math.max(yOff, 1))
    if excludedCount > 0 then
        mainFrame.countFS:SetFormattedText("%d item(s), %d excluded", #items, excludedCount)
    else
        mainFrame.countFS:SetFormattedText("%d item(s)", #items)
    end

    UpdateDisenchantButton()
end

local function CreateWindow()
    if mainFrame then return end

    Helpers = addonTable.ConfigHelpers

    mainFrame = CreateFrame("Frame", "LunaUITweaks_DestroyFrame", UIParent, "BackdropTemplate")
    mainFrame:SetSize(340, 300)
    mainFrame:SetFrameStrata(UIThingsDB.destroy.frameStrata or "BACKGROUND")
    mainFrame:SetMovable(true)
    mainFrame:EnableMouse(true)
    mainFrame:SetClampedToScreen(true)
    mainFrame:RegisterForDrag("LeftButton")
    mainFrame:SetScript("OnDragStart", mainFrame.StartMoving)
    mainFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        UIThingsDB.destroy.framePos = { point = point, relPoint = relPoint or point, x = x, y = y }
    end)

    local pos = UIThingsDB.destroy.framePos
    mainFrame:SetPoint(pos.point, UIParent, pos.relPoint or pos.point, pos.x, pos.y)

    mainFrame.title = mainFrame:CreateFontString(nil, "OVERLAY", "LunaFontNormalLarge")
    mainFrame.title:SetPoint("TOPLEFT", 10, -10)
    mainFrame.title:SetText("Disenchant")

    mainFrame.countFS = mainFrame:CreateFontString(nil, "OVERLAY", "LunaFontNormalSmall")
    mainFrame.countFS:SetPoint("BOTTOMLEFT", 10, 14)
    mainFrame.countFS:SetTextColor(0.7, 0.7, 0.7)

    local closeBtn = CreateFrame("Button", nil, mainFrame, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", -2, -2)
    closeBtn:SetScript("OnClick", function()
        closedByUser = true
        -- mainFrame parents a secure button; hiding it in combat is blocked
        if not InCombatLockdown() then mainFrame:Hide() end
    end)

    local scrollFrame = CreateFrame("ScrollFrame", "LunaUITweaks_DestroyScroll", mainFrame,
        "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", 10, -35)
    scrollFrame:SetPoint("BOTTOMRIGHT", -30, 66)

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetWidth(300)
    scrollChild:SetHeight(1)
    scrollFrame:SetScrollChild(scrollChild)
    mainFrame.scrollChild = scrollChild

    -- Secure button: insecure code cannot cast Disenchant directly, so the
    -- click runs a macro that casts Disenchant and targets it at the first
    -- listed bag item. Attributes are only written out of combat.
    deButton = LunaUITweaksAPI.Style.Button(CreateFrame("Button", "LunaUITweaks_DestroyDEButton", mainFrame,
        "SecureActionButtonTemplate, UIPanelButtonTemplate"))
    deButton:SetSize(180, 26)
    deButton:SetPoint("BOTTOM", 0, 34)
    deButton:SetAttribute("type1", "macro")
    local useKeyDown = GetCVarBool and GetCVarBool("ActionButtonUseKeyDown")
    deButton:RegisterForClicks(useKeyDown and "LeftButtonDown" or "LeftButtonUp")
    deButton:SetScript("PostClick", function(self, button)
        if button == "LeftButton" then SellItem(self.sellItem) end
        OnDisenchantClick(self, button)
    end)

    mainFrame:Hide()
    Destroy.ApplyVisuals()
end

function Destroy.ApplyVisuals()
    if not mainFrame then return end
    local s = UIThingsDB.destroy
    Helpers = Helpers or addonTable.ConfigHelpers
    mainFrame:SetFrameStrata(s.frameStrata or "BACKGROUND")
    Helpers.ApplyFrameBackdrop(mainFrame, true, s.borderColor, true, s.bgColor)
end

-- ============================================================
-- Show / hide logic
-- ============================================================

local function ShouldOffer()
    return UIThingsDB.destroy.enabled and ((Destroy.CanDestroy() and IsResting()) or IsVendorMode())
end

function Destroy.ShowWindow(force)
    if InCombatLockdown() then return end
    CreateWindow()
    RefreshList()
    if force or #items > 0 then
        mainFrame:Show()
    end
end

local function Reevaluate()
    if InCombatLockdown() then
        pendingRefresh = true
        return
    end
    if not ShouldOffer() then
        if mainFrame then mainFrame:Hide() end
        return
    end
    CreateWindow()
    RefreshList()
    if #items == 0 then
        mainFrame:Hide()
    elseif UIThingsDB.destroy.autoShow and not closedByUser then
        mainFrame:Show()
    end
end

-- ============================================================
-- Events
-- ============================================================

local function OnRestingChanged()
    if not IsResting() and not IsVendorMode() then
        closedByUser = false -- re-arm auto popup for the next rest area
        if mainFrame then
            if InCombatLockdown() then
                pendingRefresh = true -- hide once combat ends
            else
                mainFrame:Hide()
            end
        end
        return
    end
    Reevaluate()
end

local function OnBagsChanged()
    -- Only rescan while the offer is relevant; avoids constant bag scans
    if ShouldOffer() and (not mainFrame or mainFrame:IsShown() or (UIThingsDB.destroy.autoShow and not closedByUser)) then
        Reevaluate()
    end
end

local function OnRegenEnabled()
    if pendingRefresh then
        pendingRefresh = false
        Reevaluate()
    end
end

local eventsRegistered = false

local function OnMerchantChanged(event)
    merchantOpen = event == "MERCHANT_SHOW"
    closedByUser = false
    if merchantOpen then
        -- MERCHANT_SHOW can reach our event bus before Blizzard shows its
        -- merchant frame. Wait until that event dispatch has finished before
        -- checking visibility and opening the helper.
        C_Timer.After(0, function()
            if merchantOpen then Reevaluate() end
        end)
    else
        Reevaluate()
    end
end

function Destroy.UpdateSettings()
    local enabled = UIThingsDB.destroy.enabled
    merchantOpen = MerchantFrame and MerchantFrame:IsShown() or false
    if enabled and not eventsRegistered then
        for _, event in ipairs(disenchantEvents) do EventBus.RegisterUnitEvent(event, "player", OnDisenchantCast, "Destroy") end
        EventBus.Register("PLAYER_UPDATE_RESTING", OnRestingChanged, "Destroy")
        EventBus.Register("PLAYER_ENTERING_WORLD", OnRestingChanged, "Destroy")
        EventBus.Register("BAG_UPDATE_DELAYED", OnBagsChanged, "Destroy")
        EventBus.Register("PLAYER_EQUIPMENT_CHANGED", OnBagsChanged, "Destroy")
        EventBus.Register("PLAYER_REGEN_ENABLED", OnRegenEnabled, "Destroy")
        EventBus.Register("MERCHANT_SHOW", OnMerchantChanged, "Destroy")
        EventBus.Register("MERCHANT_CLOSED", OnMerchantChanged, "Destroy")
        eventsRegistered = true
    elseif not enabled and eventsRegistered then
        for _, event in ipairs(disenchantEvents) do EventBus.UnregisterUnitEvent(event, "player", OnDisenchantCast) end
        busyGeneration = busyGeneration + 1
        disenchantBusy, activeDisenchantCast = false, nil
        EventBus.Unregister("PLAYER_UPDATE_RESTING", OnRestingChanged)
        EventBus.Unregister("PLAYER_ENTERING_WORLD", OnRestingChanged)
        EventBus.Unregister("BAG_UPDATE_DELAYED", OnBagsChanged)
        EventBus.Unregister("PLAYER_EQUIPMENT_CHANGED", OnBagsChanged)
        EventBus.Unregister("PLAYER_REGEN_ENABLED", OnRegenEnabled)
        EventBus.Unregister("MERCHANT_SHOW", OnMerchantChanged)
        EventBus.Unregister("MERCHANT_CLOSED", OnMerchantChanged)
        eventsRegistered = false
    end

    if not enabled then
        if mainFrame and not InCombatLockdown() then mainFrame:Hide() end
    else
        Destroy.ApplyVisuals()
        Reevaluate()
    end
end

local function OnPlayerLogin()
    Destroy.UpdateSettings()
end

EventBus.Register("PLAYER_LOGIN", OnPlayerLogin, "Destroy")
