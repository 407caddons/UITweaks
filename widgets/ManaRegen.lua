-- Forever only: mana regeneration per 5 seconds.
-- GetManaRegen() returns two per-second values: not casting (outside the five second rule) and while casting.
-- The widget shows whichever applies right now: a spell cast in the last 5 seconds puts you under the five second rule.
local addonName, addonTable = ...
if not (addonTable.Client and addonTable.Client.isForever) then return end
local Widgets = addonTable.Widgets
local EventBus = addonTable.EventBus

local FIVE_SECOND_RULE = 5

table.insert(Widgets.moduleInits, function()
    local frame = Widgets.CreateWidgetFrame("ManaRegen", "manaRegen")

    local lastCast = 0
    local pending

    -- GetManaRegen() can return secret numbers (in combat), which cannot be used in arithmetic.
    -- Then the last readable pair is kept, so the widget shows the last known value, not an error.
    local Public = addonTable.Secret.IsPublic
    local knownBase, knownCasting
    local function Values()
        if GetManaRegen then
            local base, casting = GetManaRegen()
            if Public(base) and type(base) == "number" then
                knownBase = base * 5
                knownCasting = (Public(casting) and type(casting) == "number" and casting or base) * 5
            end
        end
        return knownBase, knownCasting
    end

    local function Refresh()
        if not UIThingsDB.widgets.manaRegen.enabled then return end
        frame:UpdateContent()
    end

    -- The mana-use state ends on its own, so re-check once the five seconds are over.
    local function OnCast(_, unit)
        if unit and unit ~= "player" then return end
        lastCast = GetTime()
        Refresh()
        if pending then pending:Cancel() end
        pending = C_Timer.NewTimer(FIVE_SECOND_RULE + 0.1, function() pending = nil; Refresh() end)
    end

    local function OnEvent() Refresh() end

    frame:SetScript("OnEnter", function(self)
        if not UIThingsDB.widgets.locked then return end
        if not Widgets.SmartAnchorTooltip(self) then return end
        local outside, casting = Values()
        GameTooltip:SetText("Mana Regeneration", 1, 0.82, 0)
        GameTooltip:AddDoubleLine("Not casting:", outside and string.format("%.1f MP5", outside) or "-", 1, 1, 1, 0.4, 0.8, 1)
        GameTooltip:AddDoubleLine("While casting:", casting and string.format("%.1f MP5", casting) or "-", 1, 1, 1, 0.4, 0.8, 1)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", GameTooltip_Hide)

    frame.ApplyEvents = function(enabled)
        if enabled then
            EventBus.RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player", OnCast, "W:ManaRegen")
            EventBus.RegisterUnitEvent("UNIT_STATS", "player", OnEvent, "W:ManaRegen")
            EventBus.Register("PLAYER_ENTERING_WORLD", OnEvent, "W:ManaRegen")
        else
            EventBus.Unregister("UNIT_SPELLCAST_SUCCEEDED", OnCast)
            EventBus.Unregister("UNIT_STATS", OnEvent)
            EventBus.Unregister("PLAYER_ENTERING_WORLD", OnEvent)
        end
        if not enabled and pending then pending:Cancel(); pending = nil end
    end

    frame.UpdateContent = function(self)
        local outside, casting = Values()
        if not outside then
            self.text:SetText("MP5: -")
        elseif GetTime() - lastCast < FIVE_SECOND_RULE then
            self.text:SetText(string.format("MP5: %.0f", casting))
        else
            self.text:SetText(string.format("MP5: %.0f", outside))
        end
    end
end)
