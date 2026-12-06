-- Mail Rules (Retail and Forever): send chosen kinds of items to chosen characters.
-- Rules say "this item / any item with this name text / this item type goes to that
-- character" (UIThingsDB.mailRules.rules). Nothing is ever sent by itself:
--   * at a mailbox a Luna button sends every matching stack in your bags, grouped by
--     recipient, up to 12 stacks per mail, one mail at a time;
--   * at the bank a second button moves matching stacks from the bank into your bags,
--     so you can mail them from the mailbox afterwards.
-- The most specific rule wins (item, then name, then item type). An item whose winning
-- rule points at the current character stays where it is. Soulbound items, locked
-- items, quest items, Luna Bags favorites/vendor items and items Warehousing tracks
-- are never touched. "keep" holds back that many of an item in the bags (whole stacks).
local _, addon = ...
local M = {}
addon.MailRules = M

local Public = addon.Secret.IsPublic
local Client = addon.Client
local ATTACH_MAX = ATTACHMENTS_MAX_SEND or 12
local STEP, TIMEOUT, MAX_FAILS = 0.25, 8, 3
local QUEST_CLASS = (Enum and Enum.ItemClass and Enum.ItemClass.Questitem) or 12
local SPECIFICITY = { class = 1, name = 2, item = 3 }

local function Say(text) print("|cff59e6c2Luna|r: " .. text) end

function M.DB()
    local db = UIThingsDB and UIThingsDB.mailRules
    if not db then return nil end
    if type(db.rules) ~= "table" then db.rules = {} end
    return db
end
local function Enabled()
    local db = M.DB()
    return db and db.enabled ~= false
end
local function MyKey() return addon.Core.GetCharacterKey() end
function M.Me() return MyKey() end

---------------------------------------------------------------- rules
-- rule = { kind = "class" (classID, subID?) | "item" (itemID, name) | "name" (text),
--          recipient = "Name - Realm", keep = 0, on = true }
-- The existing rule that already says the same thing (same item, name text or item type), or nil.
function M.FindRule(rule)
    local db = M.DB()
    for _, other in ipairs(db and db.rules or {}) do
        if other.kind == rule.kind then
            if rule.kind == "item" and other.itemID == rule.itemID then return other end
            if rule.kind == "name" and type(other.text) == "string" and type(rule.text) == "string"
                and other.text:lower() == rule.text:lower() then return other end
            if rule.kind == "class" and other.classID == rule.classID and other.subID == rule.subID then return other end
        end
    end
end

-- Returns the new rule, or nil and the rule that already exists.
function M.AddRule(rule)
    local db = M.DB()
    if not db or type(rule) ~= "table" then return nil end
    local existing = M.FindRule(rule)
    if existing then return nil, existing end
    db.nextID = (db.nextID or 0) + 1
    rule.id, rule.on, rule.keep = db.nextID, true, tonumber(rule.keep) or 0
    rule.recipient = rule.recipient or ""
    table.insert(db.rules, rule)
    return rule
end

function M.RemoveRule(id)
    local db = M.DB()
    if not db then return end
    for i, rule in ipairs(db.rules) do
        if rule.id == id then table.remove(db.rules, i) return true end
    end
end

-- The rule that decides where an item goes, or nil. facts = { itemID, classID, subID, name }.
function M.RuleFor(facts)
    local db = M.DB()
    if not db then return nil end
    local best, bestScore
    for _, rule in ipairs(db.rules) do
        if rule.on ~= false and type(rule.recipient) == "string" and rule.recipient ~= "" then
            local hit
            if rule.kind == "item" then
                hit = rule.itemID == facts.itemID
            elseif rule.kind == "name" then
                hit = facts.name and type(rule.text) == "string" and rule.text ~= ""
                    and facts.name:lower():find(rule.text:lower(), 1, true) ~= nil
            elseif rule.kind == "class" then
                hit = rule.classID == facts.classID and (rule.subID == nil or rule.subID == facts.subID)
            end
            if hit then
                local score = (SPECIFICITY[rule.kind] or 0) * 10 + ((rule.kind == "class" and rule.subID ~= nil) and 1 or 0)
                if not best or score > bestScore then best, bestScore = rule, score end
            end
        end
    end
    return best
end

function M.ClassName(classID)
    local name = (GetItemClassInfo and GetItemClassInfo(classID)) or (C_Item and C_Item.GetItemClassInfo and C_Item.GetItemClassInfo(classID))
    return type(name) == "string" and name ~= "" and name or nil
end
function M.SubClassName(classID, subID)
    local name = (GetItemSubClassInfo and GetItemSubClassInfo(classID, subID))
        or (C_Item and C_Item.GetItemSubClassInfo and C_Item.GetItemSubClassInfo(classID, subID))
    return type(name) == "string" and name ~= "" and name or nil
end

-- "Trade Goods - Cloth", "Gem (all)", ... for a class/subclass rule.
function M.TypeName(classID, subID)
    local class = M.ClassName(classID) or ("Class " .. tostring(classID))
    if subID == nil then return class .. " (all)" end
    local sub = M.SubClassName(classID, subID)
    return sub and (class == sub and class or (class .. " - " .. sub)) or (class .. " " .. tostring(subID))
end

-- Rules in the order the config lists them: by recipient (this character last), then by description.
function M.SortedRules()
    local db = M.DB()
    local out, me = {}, MyKey()
    for _, rule in ipairs(db and db.rules or {}) do out[#out + 1] = rule end
    local function Who(rule)
        local key = type(rule.recipient) == "string" and rule.recipient or ""
        return (key == "" and "\1" or key == me and "\255" or M.ShortName(key):lower())
    end
    table.sort(out, function(a, b)
        local x, y = Who(a), Who(b)
        if x ~= y then return x < y end
        local dx, dy = M.Describe(a):lower(), M.Describe(b):lower()
        if dx ~= dy then return dx < dy end
        return a.id < b.id
    end)
    return out
end

function M.Describe(rule)
    if rule.kind == "item" then return rule.name or ("Item " .. tostring(rule.itemID)) end
    if rule.kind == "name" then return 'Name contains "' .. tostring(rule.text) .. '"' end
    return M.TypeName(rule.classID, rule.subID)
end

-- "Name - Realm" as the mail recipient field wants it: plain name on your own realm,
-- Name-Realm (no spaces) on another; on Forever always just the name.
function M.MailName(key)
    local name, realm = tostring(key):match("^(.-) %- (.+)$")
    if not name then return tostring(key) end
    -- Forever: one realm, and the game wants the full character name ("First Surname"), no realm part.
    if Client.isForever then return name end
    local mine = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
    mine = mine:gsub("%s", "")
    realm = realm:gsub("%s", "")
    if realm:lower() == mine:lower() then return name end
    return name .. "-" .. realm
end

-- How a character is shown in the config: the name alone, plus the realm only when it is another realm
-- on Retail (on Forever there is one realm).
function M.ShortName(key)
    local name, realm = tostring(key):match("^(.-) %- (.+)$")
    if not name then return tostring(key) end
    if Client.isForever then return name end
    local mine = (GetRealmName and GetRealmName()) or ""
    return realm == mine and name or (name .. " - " .. realm)
end

-- Characters a rule can name: every known character on this realm (other faction left out), this one last.
-- A rule naming this character keeps its items here instead of sending them.
function M.Recipients()
    local registry = addon.Core and addon.Core.CharacterRegistry
    local me, out = MyKey(), {}
    local data = LunaUITweaks_CharacterData and LunaUITweaks_CharacterData.characters or {}
    local faction = UnitFactionGroup and UnitFactionGroup("player")
    local myRealm = tostring(me):match("%- (.+)$")
    for _, key in ipairs(registry and registry.GetAllKeys() or {}) do
        local theirs = data[key] and data[key].faction
        local sameRealm = tostring(key):match("%- (.+)$") == myRealm
        if key ~= me and sameRealm and (not theirs or not faction or theirs == faction) then out[#out + 1] = key end
    end
    out[#out + 1] = me
    return out
end

---------------------------------------------------------------- scanning
local function Facts(itemID, cache)
    local facts = cache[itemID]
    if facts then return facts end
    local _, _, _, _, _, classID, subID = C_Item.GetItemInfoInstant(itemID)
    local name = C_Item.GetItemNameByID and C_Item.GetItemNameByID(itemID)
    facts = { itemID = itemID, classID = classID, subID = subID, name = name }
    cache[itemID] = facts
    return facts
end

-- Warehousing (Retail) manages the items it tracks; leave those to it.
local function Tracked(itemID)
    local wh = UIThingsDB and UIThingsDB.warehousing
    local data = LunaUITweaks_WarehousingData
    return wh and wh.enabled and data and data.items and data.items[itemID] and true or false
end

local function Eligible(bag, slot, info, facts)
    if type(info) ~= "table" or info.isLocked or info.isBound then return false end
    if not Public(info.itemID) or type(info.itemID) ~= "number" or not Public(info.stackCount) then return false end
    if facts.classID == QUEST_CLASS or Tracked(info.itemID) then return false end
    local mark = LunaUITweaksAPI and LunaUITweaksAPI.BagsMarkOf
    if mark and mark(bag, slot) then return false end
    return true
end

-- Stacks in the given containers a rule would send somewhere else:
-- { bag, slot, itemID, count, link, rule, recipient }. applyKeep holds back each rule's "keep".
function M.Collect(bagIDs, applyKeep)
    local out = {}
    if not Enabled() or InCombatLockdown() then return out end
    local me, cache, totals = MyKey(), {}, {}
    for _, bag in ipairs(bagIDs or {}) do
        for slot = 1, (C_Container.GetContainerNumSlots(bag) or 0) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            local facts = type(info) == "table" and Public(info.itemID) and type(info.itemID) == "number" and Facts(info.itemID, cache)
            if facts and Eligible(bag, slot, info, facts) then
                local rule = M.RuleFor(facts)
                totals[facts.itemID] = (totals[facts.itemID] or 0) + (info.stackCount or 1)
                if rule and rule.recipient ~= me then
                    out[#out + 1] = { bag = bag, slot = slot, itemID = facts.itemID, count = info.stackCount or 1,
                        link = info.hyperlink, rule = rule, recipient = rule.recipient }
                end
            end
        end
    end
    if not applyKeep then return out end
    -- Hold back "keep" of each item: whole stacks only, largest first.
    local byItem, kept = {}, {}
    for _, stack in ipairs(out) do
        byItem[stack.itemID] = byItem[stack.itemID] or {}
        table.insert(byItem[stack.itemID], stack)
    end
    for itemID, stacks in pairs(byItem) do
        local keep = tonumber(stacks[1].rule.keep) or 0
        if keep <= 0 then
            for _, stack in ipairs(stacks) do kept[#kept + 1] = stack end
        else
            local remaining = (totals[itemID] or 0) - keep
            table.sort(stacks, function(a, b) return a.count > b.count end)
            for _, stack in ipairs(stacks) do
                if stack.count <= remaining then
                    kept[#kept + 1] = stack
                    remaining = remaining - stack.count
                end
            end
        end
    end
    return kept
end

-- Groups stacks per recipient into mails of up to ATTACH_MAX stacks: { { recipient, stacks }, ... }.
function M.Batches(stacks)
    local by, order, out = {}, {}, {}
    for _, stack in ipairs(stacks) do
        if not by[stack.recipient] then by[stack.recipient], order[#order + 1] = {}, stack.recipient end
        table.insert(by[stack.recipient], stack)
    end
    table.sort(order)
    for _, recipient in ipairs(order) do
        local list = by[recipient]
        table.sort(list, function(a, b)
            if a.itemID ~= b.itemID then return a.itemID < b.itemID end
            if a.bag ~= b.bag then return a.bag < b.bag end
            return a.slot < b.slot
        end)
        for first = 1, #list, ATTACH_MAX do
            local batch = { recipient = recipient, stacks = {} }
            for i = first, math.min(first + ATTACH_MAX - 1, #list) do batch.stacks[#batch.stacks + 1] = list[i] end
            out[#out + 1] = batch
        end
    end
    return out
end

function M.BagIDs() return Client.GetBagIDs() end

function M.BankIDs()
    local ids, types = {}, Enum and Enum.BankType
    local kinds = {}
    if types and types.Character then kinds[#kinds + 1] = types.Character end
    if types and types.Account then kinds[#kinds + 1] = types.Account end
    for _, kind in ipairs(kinds) do
        for _, id in ipairs(Client.GetBankIDs(kind) or {}) do ids[#ids + 1] = id end
    end
    if #ids == 0 and BANK_CONTAINER then -- a client without the bank tab API: the classic main bank and bank bags
        ids[1] = BANK_CONTAINER
        for i = 1, (NUM_BANKBAGSLOTS or 7) do ids[#ids + 1] = (NUM_BAG_SLOTS or 4) + i end
    end
    return ids
end

-- Tooltip/preview text: one line per recipient, then the items.
function M.Lines(stacks)
    local by, order = {}, {}
    for _, stack in ipairs(stacks) do
        local entry = by[stack.recipient]
        if not entry then entry = { items = {}, order = {}, stacks = 0 }; by[stack.recipient] = entry; order[#order + 1] = stack.recipient end
        entry.stacks = entry.stacks + 1
        if not entry.items[stack.itemID] then entry.items[stack.itemID] = { link = stack.link, count = 0 }; entry.order[#entry.order + 1] = stack.itemID end
        entry.items[stack.itemID].count = entry.items[stack.itemID].count + stack.count
    end
    table.sort(order)
    local lines = {}
    for _, recipient in ipairs(order) do
        local entry = by[recipient]
        lines[#lines + 1] = { header = true, text = string.format("%s (%d stack%s)", recipient:match("^(.-) %- ") or recipient, entry.stacks, entry.stacks == 1 and "" or "s") }
        for i, itemID in ipairs(entry.order) do
            if i > 8 then lines[#lines + 1] = { text = "  ... and " .. (#entry.order - 8) .. " more" } break end
            local item = entry.items[itemID]
            lines[#lines + 1] = { text = string.format("  %s x%d", item.link or ("item " .. itemID), item.count) }
        end
    end
    return lines
end

---------------------------------------------------------------- state
local mailOpen, bankOpen = false, false
local sending, pulling -- the running operation (a table), or nil
local mailButton, bankButton

local function MailReady() return mailOpen and MailFrame and MailFrame:IsShown() and not InCombatLockdown() end
local function BankReady() return bankOpen and BankFrame and BankFrame:IsShown() and not InCombatLockdown() end

function M.Busy() return sending ~= nil or pulling ~= nil end

---------------------------------------------------------------- sending
local function FinishSend(message)
    local this = sending
    sending = nil
    if this and this.attached then ClearSendMail() end
    Say(message)
    M.Refresh()
end

local function NextMail(this)
    if sending ~= this then return end
    if not MailReady() then return FinishSend("Stopped: the mailbox closed.") end
    this.index = this.index + 1
    local batch = this.batches[this.index]
    if not batch then
        return FinishSend(string.format("Sent %d mail%s with %d stack%s.", this.mails, this.mails == 1 and "" or "s",
            this.stacks, this.stacks == 1 and "" or "s"))
    end
    M.Refresh()
    if SendMailFrame and not SendMailFrame:IsShown() and MailFrameTab_OnClick then pcall(MailFrameTab_OnClick, MailFrame, 2) end
    ClearSendMail()
    this.attached = true
    local count = 0
    local function Attach(i)
        if sending ~= this then return end
        local stack = batch.stacks[i]
        if not stack then
            if count == 0 then return NextMail(this) end
            this.waiting = batch
            this.sentCount = count
            SendMail(M.MailName(batch.recipient), "Luna mats", "")
            C_Timer.After(TIMEOUT, function()
                if sending == this and this.waiting == batch then FinishSend("Stopped: the mail did not send in time.") end
            end)
            return
        end
        local info = C_Container.GetContainerItemInfo(stack.bag, stack.slot)
        if info and info.itemID == stack.itemID and not info.isLocked and not GetCursorInfo() then
            C_Container.PickupContainerItem(stack.bag, stack.slot)
            ClickSendMailItemButton(count + 1)
            if GetCursorInfo() then ClearCursor() else count = count + 1 end
        end
        C_Timer.After(STEP, function() Attach(i + 1) end)
    end
    Attach(1)
end

function M.Send()
    if M.Busy() or not MailReady() or GetCursorInfo() then return end
    local batches = M.Batches(M.Collect(M.BagIDs(), true))
    if #batches == 0 then return Say("Nothing in your bags matches a mail rule.") end
    local this = { batches = batches, index = 0, mails = 0, stacks = 0 }
    sending = this
    NextMail(this)
end

local function OnSendSuccess()
    local this = sending
    if not (this and this.waiting) then return end
    this.waiting, this.attached = nil, false
    this.mails, this.stacks = this.mails + 1, this.stacks + (this.sentCount or 0)
    C_Timer.After(STEP, function() NextMail(this) end)
end
local function OnSendFailed()
    if sending and sending.waiting then FinishSend("Stopped: the mail failed to send.") end
end
local function OnError(_, _, message)
    if sending and sending.waiting and Public(message) and type(message) == "string" then
        FinishSend("Stopped: " .. message)
    end
end

---------------------------------------------------------------- bank pull
local function FreeSlots()
    local free = 0
    for _, bag in ipairs(M.BagIDs()) do free = free + (C_Container.GetContainerNumFreeSlots(bag) or 0) end
    return free
end

local function FinishPull(message)
    pulling = nil
    Say(message)
    M.Refresh()
end

function M.Pull()
    if M.Busy() or not BankReady() or GetCursorInfo() then return end
    local stacks = M.Collect(M.BankIDs(), false)
    if #stacks == 0 then return Say("Nothing in the bank matches a mail rule.") end
    local this = {}
    pulling = this
    local index, moved, fails, waits, last = 0, 0, 0, 0, nil
    local function Report(prefix) return string.format("%s%d of %d stack%s pulled.", prefix, moved, #stacks, #stacks == 1 and "" or "s") end
    local function Next()
        if pulling ~= this then return end
        if not BankReady() then return FinishPull(Report("Stopped: bank closed. ")) end
        if last then
            local info = C_Container.GetContainerItemInfo(last.bag, last.slot)
            if info and info.isLocked and waits < 10 then
                waits = waits + 1
                return C_Timer.After(STEP, Next)
            end
            waits = 0
            if info and info.itemID == last.itemID and info.stackCount == last.count then
                fails = fails + 1
                if fails >= MAX_FAILS then return FinishPull(Report("Stopped, the stacks would not move (bags full?). ")) end
            else
                moved, fails = moved + 1, 0
            end
            last = nil
        end
        index = index + 1
        local stack = stacks[index]
        if not stack then return FinishPull(Report("")) end
        if FreeSlots() == 0 then return FinishPull(Report("Bags are full. ")) end
        local info = C_Container.GetContainerItemInfo(stack.bag, stack.slot)
        if info and info.itemID == stack.itemID and not info.isLocked then
            C_Container.UseContainerItem(stack.bag, stack.slot)
            last = stack
        end
        C_Timer.After(STEP, Next)
    end
    M.Refresh()
    Next()
end

---------------------------------------------------------------- buttons
local function MakeButton(name, onClick, tooltip)
    local button = LunaUITweaksAPI.Style.Button(CreateFrame("Button", name, UIParent, "UIPanelButtonTemplate"))
    button:SetSize(230, 22)
    button:SetFrameStrata("HIGH")
    button:Hide()
    button:SetScript("OnClick", onClick)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        tooltip(self)
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", GameTooltip_Hide)
    return button
end

local function Counts(stacks)
    local recipients, seen = 0, {}
    for _, stack in ipairs(stacks) do
        if not seen[stack.recipient] then seen[stack.recipient] = true; recipients = recipients + 1 end
    end
    return #stacks, recipients
end

local function Tooltip(button, title)
    GameTooltip:SetText(title, 1, .82, 0)
    for _, line in ipairs(M.Lines(button.stacks or {})) do
        if line.header then GameTooltip:AddLine(line.text, .35, .9, .76) else GameTooltip:AddLine(line.text, 1, 1, 1) end
    end
end

function M.Refresh()
    if not Enabled() then
        if mailButton then mailButton:Hide() end
        if bankButton then bankButton:Hide() end
        return
    end
    if MailReady() then
        mailButton = mailButton or MakeButton("LunaMailRulesSend", M.Send, function(self) Tooltip(self, "Mail these items") end)
        local stacks = M.Collect(M.BagIDs(), true)
        mailButton.stacks = stacks
        local count, people = Counts(stacks)
        if sending then
            mailButton:SetText(string.format("Sending %d/%d", math.min(sending.index, #sending.batches), #sending.batches))
            mailButton:Disable()
        elseif count > 0 then
            mailButton:SetText(string.format("Mail mats: %d stack%s to %d character%s", count, count == 1 and "" or "s", people, people == 1 and "" or "s"))
            mailButton:Enable()
        end
        mailButton:ClearAllPoints()
        mailButton:SetPoint("TOPLEFT", MailFrame, "BOTTOMLEFT", 8, 2)
        mailButton:SetShown(count > 0 or sending ~= nil)
    elseif mailButton then
        mailButton:Hide()
    end
    if BankReady() then
        bankButton = bankButton or MakeButton("LunaMailRulesPull", M.Pull, function(self) Tooltip(self, "Take these out of the bank") end)
        local stacks = M.Collect(M.BankIDs(), false)
        bankButton.stacks = stacks
        local count = Counts(stacks)
        if pulling then
            bankButton:SetText("Pulling...")
            bankButton:Disable()
        elseif count > 0 then
            bankButton:SetText(string.format("Pull mail mats: %d stack%s", count, count == 1 and "" or "s"))
            bankButton:Enable()
        end
        local luna = _G.LunaUITweaks_BagsBank
        bankButton:ClearAllPoints()
        bankButton:SetPoint("TOPLEFT", (luna and luna:IsShown()) and luna or BankFrame, "BOTTOMLEFT", 8, 2)
        bankButton:SetShown(count > 0 or pulling ~= nil)
    elseif bankButton then
        bankButton:Hide()
    end
end

local pendingRefresh
local function QueueRefresh()
    if pendingRefresh then return end
    pendingRefresh = true
    C_Timer.After(0.3, function()
        pendingRefresh = false
        if (mailOpen or bankOpen) and not M.Busy() then M.Refresh() end
    end)
end

---------------------------------------------------------------- events
local function OnMailShow()
    mailOpen = true
    C_Timer.After(0.2, M.Refresh)
    C_Timer.After(0.5, M.ScanExpiry)
end
local function OnMailClosed()
    mailOpen = false
    if sending then FinishSend("Stopped: the mailbox closed.") else M.Refresh() end
end
local function OnBankOpen()
    bankOpen = true
    C_Timer.After(0.2, M.Refresh)
end
local function OnBankClosed()
    bankOpen = false
    if pulling then FinishPull("Stopped: the bank closed.") else M.Refresh() end
end
local BANK_TYPE, MAIL_TYPE = 8, 17
local function OnInteractionShow(_, interactionType)
    if interactionType == BANK_TYPE then OnBankOpen() end
end
local function OnInteractionHide(_, interactionType)
    if interactionType == BANK_TYPE then OnBankClosed() elseif interactionType == MAIL_TYPE then OnMailClosed() end
end

-- Remember each character's faction so the recipient list can leave the other side out.
local function RememberFaction()
    local key = MyKey()
    local data = LunaUITweaks_CharacterData and LunaUITweaks_CharacterData.characters
    if data and data[key] and UnitFactionGroup then data[key].faction = UnitFactionGroup("player") end
end

---------------------------------------------------------------- expiry alert
-- Opening the mailbox saves when this character's soonest-expiring mail runs out
-- (UIThingsDB.mailRules.expiry[character] = time). The game only tells addons what is in the
-- inbox at a mailbox, so for mail that arrives while you are online and that you have not
-- opened yet, the arrival time + 30 days is saved as a guess (expiryNew) until the next scan
-- replaces it. A few seconds after login, any
-- character whose saved time is within `expiryDays` is announced in chat and on screen.
local DAY = 86400
local function Expiry()
    local db = M.DB()
    if not db then return nil end
    if type(db.expiry) ~= "table" then db.expiry = {} end
    return db.expiry, db
end

function M.ScanExpiry()
    local expiry = Expiry()
    if not expiry or not GetInboxNumItems then return end
    local shown, total = GetInboxNumItems()
    shown = shown or 0
    if shown == 0 and (total or 0) > 0 then return end -- the inbox has not loaded yet
    local soonest
    for i = 1, shown do
        local _, _, _, _, _, _, daysLeft = GetInboxHeaderInfo(i)
        if Public(daysLeft) and type(daysLeft) == "number" and (not soonest or daysLeft < soonest) then soonest = daysLeft end
    end
    expiry[MyKey()] = soonest and (time() + math.floor(soonest * DAY)) or nil
    local _, db = Expiry()
    if type(db.expiryNew) == "table" then db.expiryNew[MyKey()] = nil end
end

-- New mail arrived while you are online: guess its expiry from now (mail lasts 30 days).
local loginAt = 0
function M.NoteNewMail()
    local expiry, db = Expiry()
    if not expiry or GetTime() - loginAt < 15 then return end -- the login burst says nothing about arrival
    if not (HasNewMail and HasNewMail()) then return end
    db.expiryNew = type(db.expiryNew) == "table" and db.expiryNew or {}
    if not db.expiryNew[MyKey()] then db.expiryNew[MyKey()] = time() + 30 * DAY end
end

local function Span(days)
    if days <= 0 then return "expired" end
    if days >= 1 then return string.format("%dd %dh", math.floor(days), math.floor(days % 1 * 24)) end
    return string.format("%dh", math.max(1, math.floor(days * 24)))
end

-- Characters whose oldest mail runs out within the alert window: { { key, days } } soonest first.
function M.ExpiringMail(now)
    local expiry, db = Expiry()
    local out = {}
    if not expiry then return out end
    local limit = tonumber(db.expiryDays) or 5
    local keys = {}
    for key in pairs(expiry) do keys[key] = true end
    for key in pairs(type(db.expiryNew) == "table" and db.expiryNew or {}) do keys[key] = true end
    for key in pairs(keys) do
        local at, guess = expiry[key], type(db.expiryNew) == "table" and db.expiryNew[key]
        if type(guess) == "number" and (type(at) ~= "number" or guess < at) then at = guess end
        if type(at) == "number" then
            local days = (at - (now or time())) / DAY
            if days <= limit then out[#out + 1] = { key = key, days = days } end
        end
    end
    table.sort(out, function(a, b) return a.days < b.days end)
    return out
end

local alertFrame
function M.CheckExpiry()
    local _, db = Expiry()
    if not db or db.enabled == false or db.expiryAlert == false then return end
    local list = M.ExpiringMail()
    if #list == 0 then return end
    local parts = {}
    for _, entry in ipairs(list) do parts[#parts + 1] = M.ShortName(entry.key) .. " " .. Span(entry.days) end
    local text = table.concat(parts, ", ")
    Say("Mail about to expire: " .. text)
    if not alertFrame then
        alertFrame = CreateFrame("Frame", nil, UIParent)
        alertFrame:SetSize(600, 20)
        alertFrame:SetPoint("TOP", UIParent, "TOP", 0, -70)
        alertFrame:SetFrameStrata("HIGH")
        alertFrame.text = alertFrame:CreateFontString(nil, "OVERLAY", "LunaFontNormalLarge")
        alertFrame.text:SetAllPoints()
        alertFrame.text:SetTextColor(1, .6, .2)
    end
    alertFrame.text:SetText("MAIL EXPIRING: " .. text)
    alertFrame:Show()
    C_Timer.After(20, function() alertFrame:Hide() end)
end

function M.UpdateSettings() M.Refresh() end

local bus = addon.EventBus
bus.Register("MAIL_SHOW", OnMailShow, "MailRules")
bus.Register("MAIL_CLOSED", OnMailClosed, "MailRules")
bus.Register("MAIL_INBOX_UPDATE", function() if mailOpen then M.ScanExpiry() end end, "MailRules")
if not (C_EventUtils and C_EventUtils.IsEventValid) or C_EventUtils.IsEventValid("UPDATE_PENDING_MAIL") then
    bus.Register("UPDATE_PENDING_MAIL", M.NoteNewMail, "MailRules")
end
bus.Register("MAIL_SEND_SUCCESS", OnSendSuccess, "MailRules")
bus.Register("MAIL_FAILED", OnSendFailed, "MailRules")
bus.Register("UI_ERROR_MESSAGE", OnError, "MailRules")
bus.Register("BANKFRAME_OPENED", OnBankOpen, "MailRules")
bus.Register("BANKFRAME_CLOSED", OnBankClosed, "MailRules")
bus.Register("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", OnInteractionShow, "MailRules")
bus.Register("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", OnInteractionHide, "MailRules")
bus.Register("BAG_UPDATE_DELAYED", QueueRefresh, "MailRules")
bus.Register("PLAYER_LOGIN", function()
    loginAt = GetTime()
    C_Timer.After(3, RememberFaction)
    C_Timer.After(8, M.CheckExpiry)
end, "MailRules")

LunaUITweaksAPI.RegisterConfigPanel("mailRules", "Mail Rules", "Interface\\Icons\\INV_Letter_15", function(...)
    addon.ConfigSetup.MailRules(...)
end)
