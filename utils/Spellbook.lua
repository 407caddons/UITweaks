-- Shared spellbook reading (Retail C_SpellBook and the classic tab API used by
-- Forever), so a client quirk is fixed once. Used by Spell Macros, Spell Ranks,
-- the Teleports widget and the Keystone widget.
--   Spellbook.Each(function(spellID, item, tab) ... end [, {special = true}])
--     Walks the player's spellbook in order. tab = { index, name }, the same table for
--     every spell of one tab. item is the Retail C_SpellBook item info (itemType,
--     actionID, spellID, ...) or { spellID = id } on classic. Passive and off-spec spells
--     are skipped, and so are Retail flyouts and not-yet-learned spells unless
--     opts.special is set (then item.itemType tells them apart; spellID is then the
--     flyout ID for flyouts).
--   Spellbook.Name(id), Spellbook.Rank(id) (number, Forever "Rank 3"), Spellbook.Try(fn, ...)
local _, addon = ...
local Spellbook = {}
addon.Spellbook = Spellbook

function Spellbook.Try(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end
local Try = Spellbook.Try

function Spellbook.Name(id)
    return Try(C_Spell and C_Spell.GetSpellName, id) or Try(GetSpellInfo, id)
end

function Spellbook.Rank(id)
    local text = Try(C_Spell and C_Spell.GetSpellSubtext, id) or Try(GetSpellSubtext, id)
    return type(text) == "string" and tonumber(text:match("(%d+)")) or nil
end

function Spellbook.Each(fn, opts)
    local special = opts and opts.special
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook.GetSpellBookItemInfo then
        local bank = Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
        local types = Enum.SpellBookItemType or {}
        for line = 1, C_SpellBook.GetNumSpellBookSkillLines() do
            local info = C_SpellBook.GetSpellBookSkillLineInfo(line)
            if info and not info.offSpecID then
                local tab = { index = line, name = info.name or ("Tab " .. line) }
                for i = info.itemIndexOffset + 1, info.itemIndexOffset + info.numSpellBookItems do
                    local item = C_SpellBook.GetSpellBookItemInfo(i, bank)
                    if item and not item.isPassive and not item.isOffSpec
                        and (special or (item.itemType ~= types.FutureSpell and item.itemType ~= types.Flyout)) then
                        local id = item.spellID or item.actionID
                        if id then fn(id, item, tab) end
                    end
                end
            end
        end
    elseif GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemInfo then
        for t = 1, GetNumSpellTabs() do
            local name, _, offset, count = GetSpellTabInfo(t)
            local tab = { index = t, name = name or ("Tab " .. t) }
            for i = offset + 1, offset + count do
                local kind, id = GetSpellBookItemInfo(i, BOOKTYPE_SPELL or "spell")
                if kind == "SPELL" and id and not Try(IsPassiveSpell, id) then fn(id, { spellID = id }, tab) end
            end
        end
    end
end
