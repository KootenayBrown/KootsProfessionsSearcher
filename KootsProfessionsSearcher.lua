-- Koot's Professions Searcher
-- Search the recipes of the open profession by the crafted item's
-- "Requires Level", and show only what you can use.
-- Created by Kootenay Brown.

local ADDON = "KootsProfessionsSearcher"
local VERSION = (C_AddOns and C_AddOns.GetAddOnMetadata or GetAddOnMetadata)(ADDON, "Version") or "1.0.0"

local GOLD = { 1, 0.82, 0.25 }
local BG = { 0.07, 0.08, 0.11, 0.94 }
local ROW_H = 20

local db -- saved settings
-- Settings in use: your own professions use the saved settings (db). When you
-- look at another player's profession, a temporary copy (lv) is used instead,
-- so nothing you do there changes your own setup.
local st
local lv = {}
local viewingOther, otherName = false, nil
local cache = {} -- itemID -> { name, link, quality, minLevel, equipLoc, icon, usable }
local results = {}
local typesPresent = {} -- armor types the open profession makes
local pendingItems = {} -- itemIDs waiting for the server

local function Print(msg) print("|cffffd100Koot's Professions Searcher:|r " .. msg) end
local function Trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

----------------------------------------------------------------------
-- Search text: a level ("17") or range ("15-30"), and optional words
-- that must appear in the item name ("17 cloak").
----------------------------------------------------------------------
local function ParseQuery(text)
    local minL, maxL
    local words = {}
    for token in (text or ""):lower():gmatch("%S+") do
        local a, b = token:match("^(%d+)%-(%d+)$")
        local single = token:match("^(%d+)$")
        if a then
            minL, maxL = tonumber(a), tonumber(b)
            if minL > maxL then minL, maxL = maxL, minL end
        elseif single then
            minL, maxL = tonumber(single), tonumber(single)
        else
            words[#words + 1] = token
        end
    end
    return minL, maxL, words
end

----------------------------------------------------------------------
-- Item details, loaded from the server on first use
----------------------------------------------------------------------
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local MIN_LEVEL_PATTERN = ITEM_MIN_LEVEL and ITEM_MIN_LEVEL:gsub("%%d", "%%d+") or "Requires Level %d+"

-- Armor you can wear: the game's armor skills (Cloth, Leather, Mail, Plate).
-- A druid has no Mail skill, so mail is not usable.
local ARMOR_SKILL = { [1] = 9078, [2] = 9077, [3] = 8737, [4] = 750 } -- armor subclass -> skill spell
local CLASS_ARMOR = { -- fallback when the skill check isn't available
    DRUID = 2, ROGUE = 2, PRIEST = 1, MAGE = 1, WARLOCK = 1,
    HUNTER = 2, SHAMAN = 2, WARRIOR = 3, PALADIN = 3, -- mail/plate at 40, handled below
}
local wearCache = {} -- armor subclass -> true/false, cleared on level up / new skills
local function CanWearArmorUncached(subclassID)
    local spell = ARMOR_SKILL[subclassID]
    if not spell then return true end
    local known = IsPlayerSpell or IsSpellKnown
    if known then
        -- trust the skill check only if it knows Cloth (everyone has it);
        -- otherwise Forever may use other spell IDs, so use the class table
        local okC, cloth = pcall(known, ARMOR_SKILL[1])
        if okC and cloth then
            local ok, has = pcall(known, spell)
            if ok then return has and true or false end
        end
    end
    local _, class = UnitClass("player")
    local best = CLASS_ARMOR[class or ""] or 4
    if (class == "HUNTER" or class == "SHAMAN" or class == "WARRIOR" or class == "PALADIN") and (UnitLevel("player") or 1) >= 40 then
        best = best + 1
    end
    return subclassID <= best
end
local function CanWearArmor(subclassID)
    local v = wearCache[subclassID or 0]
    if v == nil then v = CanWearArmorUncached(subclassID); wearCache[subclassID or 0] = v end
    return v
end

local function IsRed(c) return c and c.r and c.r > 0.9 and c.g < 0.2 and c.b < 0.2 end

-- "Requires Skinning (20)": a profession skill needed to use the item
local SKILL_PATTERN = "^" .. (ITEM_MIN_SKILL or "Requires %s (%d)"):gsub("([%(%)%.%-%+%*%?%[%]%^%$])", "%%%1")
    :gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"

-- One look at the item's tooltip:
--  red = a red line apart from "Requires Level" (the game saying "you can't
--        use this": weapon skill, class, armor type on the right, low skill);
--  skill name and number from a "Requires <profession> (N)" line.
local function ScanTooltip(itemID)
    if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return false end
    local ok, data = pcall(C_TooltipInfo.GetItemByID, itemID)
    if not ok or not data or not data.lines then return false end
    local red, skillName, skillReq, skillRed = false, nil, nil, false
    for i, line in ipairs(data.lines) do
        if i > 1 then
            local text = line.leftText
            if text then
                local sname, snum = text:match(SKILL_PATTERN)
                if sname then
                    skillName, skillReq, skillRed = sname, tonumber(snum), IsRed(line.leftColor) and true or false
                end
            end
            -- a profession skill line is shown separately: it doesn't mean you can't use the item
            -- (a blacksmith applies Mithril Spurs for you), so it never makes the item unusable
            if IsRed(line.leftColor) and text and not text:find(MIN_LEVEL_PATTERN) and not (text:match(SKILL_PATTERN)) then red = true end
            if IsRed(line.rightColor) and line.rightText then red = true end
        end
    end
    return red, skillName, skillReq, skillRed
end

-- Equipment slots by item slot type. An item is "gear" only if it goes in one
-- of these (Forever reports a special "not equippable" type for stones,
-- kits and reagents, which is not a slot).
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_BODY = { 4 },
    INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_SHIELD = { 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 }, INVTYPE_TABARD = { 19 },
}
local GIVE_UP = 5 -- seconds to wait for an item before skipping it
local ARMOR_NAMES = { [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate" }
local function ItemDetails(itemID)
    local d = cache[itemID]
    if d ~= nil then return d end -- false = item doesn't exist in Forever, skip it
    if C_Item and C_Item.DoesItemExistByID and not C_Item.DoesItemExistByID(itemID) then
        cache[itemID] = false
        return false
    end
    local name, link, quality, _, minLevel, _, _, _, equipLoc, icon, _, classID, subclassID = GetItemInfo(itemID)
    if not name then
        local asked = pendingItems[itemID]
        if asked and GetTime() - asked > GIVE_UP then
            pendingItems[itemID] = nil
            cache[itemID] = false -- never arrived: leave it out instead of "loading" forever
            return false
        end
        if not asked then
            pendingItems[itemID] = GetTime()
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(itemID) end
        end
        return nil
    end
    pendingItems[itemID] = nil
    -- armor type: Cloth, Leather, Mail, Plate; cloaks and everything else are Other
    -- group for the type buttons: armor type, Weapons, or Other
    local armorType = "Other"
    if classID == 4 and equipLoc ~= "INVTYPE_CLOAK" then armorType = ARMOR_NAMES[subclassID] or "Other"
    elseif classID == 2 then armorType = "Weapons" end
    local canWear = classID ~= 4 or CanWearArmor(subclassID)
    local red, skillName, skillReq, skillRed = ScanTooltip(itemID)
    minLevel = minLevel or 0
    d = { name = name, link = link, quality = quality or 1, minLevel = minLevel,
          equipLoc = equipLoc or "", icon = icon, armorType = armorType, gear = SLOTS[equipLoc or ""] ~= nil,
          -- gear with a red skill line (engineering goggles) can't be worn; other skill items
          -- (Mithril Spurs, keys, camp items) stay usable: someone with the skill can help
          usable = canWear and not red and not (SLOTS[equipLoc or ""] and skillRed),
          skillWear = SLOTS[equipLoc or ""] and skillRed and true or nil,
          skillName = skillName, skillReq = skillReq, skillRed = skillRed,
          -- the number searched and sorted is always the player level; no level counts as 1
          key = minLevel > 1 and minLevel or 1,
          cantWear = not canWear and ARMOR_NAMES[subclassID] or nil }
    cache[itemID] = d
    return d
end

----------------------------------------------------------------------
-- Recipes of the open profession
----------------------------------------------------------------------
local function ProfessionOpen()
    return C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillReady and C_TradeSkillUI.IsTradeSkillReady()
end

-- Another player's profession (a linked or guild view)? Returns true and their name.
local function OtherPlayer()
    if C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillLinked then
        local ok, linked, name = pcall(C_TradeSkillUI.IsTradeSkillLinked)
        if ok and linked then return true, name end
    end
    if C_TradeSkillUI and C_TradeSkillUI.IsTradeSkillGuild then
        local ok, guild = pcall(C_TradeSkillUI.IsTradeSkillGuild)
        if ok and guild then return true, nil end
    end
    return false
end

local function OutputItemID(recipeID)
    local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    if ok and schem and schem.outputItemID then return schem.outputItemID end
    if C_TradeSkillUI.GetRecipeItemLink then
        local link = C_TradeSkillUI.GetRecipeItemLink(recipeID)
        local id = link and link:match("item:(%d+)")
        if id then return tonumber(id) end
    end
end

-- The open profession's name, to remember the armor type choice per profession
local function ProfessionKey()
    if C_TradeSkillUI.GetBaseProfessionInfo then
        local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
        if ok and info then return info.professionName or tostring(info.professionID) end
    end
    return "default"
end

-- Your own skill in a profession by name (nil if you don't have it)
local function MySkill(name)
    if GetProfessions and GetProfessionInfo then
        local list = { GetProfessions() }
        for i = 1, 6 do
            local idx = list[i]
            if idx then
                local ok, pname, _, rank = pcall(GetProfessionInfo, idx)
                if ok and pname == name then return rank end
            end
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then -- older style skill list
        for i = 1, GetNumSkillLines() do
            local ok, sname, header, _, rank = pcall(GetSkillLineInfo, i)
            if ok and not header and sname == name then return rank end
        end
    end
end

-- The skill of whoever's profession is open (the bar at the top of their window)
local function CrafterSkill()
    for _, fn in ipairs({ "GetChildProfessionInfo", "GetBaseProfessionInfo" }) do
        local f = C_TradeSkillUI[fn]
        if f then
            local ok, info = pcall(f)
            if ok and type(info) == "table" and (info.skillLevel or 0) > 0 then return info.skillLevel end
        end
    end
end

-- The open profession's recipes, read once and kept until the game says
-- the list changed (learning a recipe, switching profession). Searching
-- and filtering only go through this list.
local recipeItem = {} -- recipeID -> output itemID (false = makes no item); never changes
local snap = { valid = false, key = "default", list = {}, noItem = 0 }
local function BuildSnapshot()
    wipe(snap.list)
    snap.noItem = 0
    snap.key = (viewingOther and "other:" or "") .. ProfessionKey()
    local ids = (C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetAllRecipeIDs())
        or (C_TradeSkillUI.GetFilteredRecipeIDs and C_TradeSkillUI.GetFilteredRecipeIDs()) or {}
    for _, recipeID in ipairs(ids) do
        local itemID = recipeItem[recipeID]
        if itemID == nil then
            itemID = OutputItemID(recipeID) or false
            recipeItem[recipeID] = itemID
        end
        if not itemID then
            snap.noItem = snap.noItem + 1 -- recipes that make no item (enchant spells) aren't listed
        else
            local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
            if info then
                snap.list[#snap.list + 1] = { recipeID = recipeID, itemID = itemID,
                    learned = info.learned and true or false, favorite = info.favorite and true or false }
            end
        end
    end
    snap.valid = true
end

local function SelectedType()
    local t = st.typeByProf and st.typeByProf[snap.key] or "All"
    if t ~= "All" and not typesPresent[t] then t = "All" end
    return t
end

-- level, then profession skill, then name
local function SortResults(a, b)
    local ka, kb = a.d.key, b.d.key
    if ka == kb then ka, kb = a.d.skillReq or 0, b.d.skillReq or 0 end
    if ka ~= kb then
        if st.sortDesc then return ka > kb end
        return ka < kb
    end
    return a.d.name < b.d.name
end

local matched = {} -- reused between searches
local function Search(text)
    wipe(results)
    wipe(typesPresent)
    wipe(matched)
    if not ProfessionOpen() then return false, 0 end
    if not snap.valid then BuildSnapshot() end
    local minL, maxL, words = ParseQuery(text)
    local waiting = 0
    for _, rec in ipairs(snap.list) do
        if st.favOnly and not rec.favorite then
            -- Favorites view: only starred recipes
        elseif st.favOnly or rec.learned or not st.learnedOnly then
            local itemID = rec.itemID
            do
                local d = ItemDetails(itemID)
                if d == nil then
                    waiting = waiting + 1
                elseif d then
                    typesPresent[d.armorType] = true -- buttons stay steady while you search
                    local ok = true
                    if st.favOnly then
                        rec.d = d
                        matched[#matched + 1] = rec
                        ok = false -- Favorites view shows every starred recipe, ignoring the other filters
                    end
                    if minL and d.key < minL then ok = false end
                    if maxL and d.key > maxL then ok = false end
                    if ok and st.gearOnly and not d.gear then ok = false end
                    if ok and st.usableOnly and not d.usable then ok = false end
                    if ok and #words > 0 then
                        local lname = d.name:lower()
                        for _, w in ipairs(words) do
                            if not lname:find(w, 1, true) then ok = false break end
                        end
                    end
                    if ok then
                        rec.d = d -- the saved record is reused: no new table per result
                        matched[#matched + 1] = rec
                    end
                end
            end
        end
    end
    -- armor type last: the buttons need every type the profession makes first
    local want = st.favOnly and "All" or SelectedType()
    for _, res in ipairs(matched) do
        if want == "All" or res.d.armorType == want then results[#results + 1] = res end
    end
    table.sort(results, SortResults)
    return true, waiting
end

----------------------------------------------------------------------
-- Window
----------------------------------------------------------------------
local PANEL = { bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } }

local f = CreateFrame("Frame", "KootsProfessionsSearcherFrame", UIParent, "BackdropTemplate")
f:SetSize(330, 494)
f:SetPoint("CENTER")
f:SetFrameStrata("HIGH")
f:SetBackdrop(PANEL)
f:SetBackdropColor(BG[1], BG[2], BG[3], BG[4])

f:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
f:SetClampedToScreen(true)
f:EnableMouse(true)
f:Hide()

local logo = f:CreateTexture(nil, "ARTWORK")
logo:SetSize(18, 18)
logo:SetPoint("TOPLEFT", 10, -8)
logo:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_02")
local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
title:SetText("Koot's Professions Searcher")
title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
close:SetPoint("TOPRIGHT", -2, -2)
local divider = f:CreateTexture(nil, "ARTWORK")
divider:SetHeight(1)
divider:SetPoint("TOPLEFT", 8, -30)
divider:SetPoint("TOPRIGHT", -8, -30)
divider:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.5)

-- Row: [ search box ] [ Search ] [ Clear ], with the hint above it
local clearBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
clearBtn:SetSize(58, 22)
clearBtn:SetPoint("TOPRIGHT", -12, -56)
clearBtn:SetText("Clear")

local mineBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
mineBtn:SetSize(68, 22)
mineBtn:SetPoint("RIGHT", clearBtn, "LEFT", -4, 0)
mineBtn:SetText("Search")

local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
box:SetHeight(22)
box:SetPoint("TOPLEFT", 18, -56)
box:SetPoint("RIGHT", mineBtn, "LEFT", -8, 0)
box:SetAutoFocus(false)
box:SetMaxLetters(40)

local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
hint:SetPoint("TOPLEFT", 14, -38)
hint:SetPoint("RIGHT", -10, 0)
hint:SetJustifyH("LEFT")
hint:SetTextColor(0.8, 0.8, 0.8)
hint:SetWordWrap(false)
hint:SetText("Type a Level: 17 or 15-30. Add a word: 17 Cloak")

local function MakeCheck(label, x, y)
    local c = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    c:SetSize(22, 22)
    c:SetPoint("TOPLEFT", x, y)
    local t = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t:SetPoint("LEFT", c, "RIGHT", 0, 1)
    t:SetText(label)
    return c, t
end
local learnedCheck, learnedText = MakeCheck("Learned only", 10, -88)
local usableCheck = MakeCheck("Usable by me", 120, -88)
local gearCheck = MakeCheck("Gear only", 232, -88)

-- Armor type buttons: All plus the types this profession makes
local TYPES = { "All", "Cloth", "Leather", "Mail", "Plate", "Weapons", "Other" }
local typeBtns = {}
for _, t in ipairs(TYPES) do
    local b = CreateFrame("Button", nil, f, "BackdropTemplate")
    b:SetHeight(18)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    b.text:SetPoint("CENTER")
    b.text:SetText(t)
    b:SetWidth(math.max(36, (b.text:GetStringWidth() or 30) + 14)) -- sized to its label
    b:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
    b:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
    b.type = t
    typeBtns[#typeBtns + 1] = b
end

-- Favorites: show only recipes starred in the Professions window
local favBtn = CreateFrame("Button", nil, f, "BackdropTemplate")
favBtn:SetSize(66, 18)
favBtn:SetPoint("TOPRIGHT", -12, -118)
favBtn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
favBtn.text = favBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
favBtn.text:SetPoint("CENTER")
favBtn.text:SetText("Favorites")
favBtn:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
favBtn:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)

local count = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
local clickHint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
clickHint:SetPoint("TOPLEFT", 14, -142)
clickHint:SetTextColor(0.8, 0.8, 0.8)
clickHint:SetText("Click an item to view it in the main panel")

count:SetPoint("TOPLEFT", 14, -160)
count:SetPoint("RIGHT", -70, 0)
count:SetJustifyH("LEFT")

local sortBtn = CreateFrame("Button", nil, f)
sortBtn:SetSize(60, 16)
sortBtn:SetPoint("TOPRIGHT", -12, -158)
sortBtn.text = sortBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
sortBtn.text:SetPoint("RIGHT")
sortBtn:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
sortBtn:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)

local LIST_TOP, LIST_BOTTOM = 178, 30
local scroll = CreateFrame("ScrollFrame", "KootsProfessionsSearcherScroll", f, "UIPanelScrollFrameTemplate")
scroll:SetPoint("TOPLEFT", 10, -LIST_TOP)
scroll:SetPoint("BOTTOMRIGHT", -30, LIST_BOTTOM)
-- The scroll bar shows only when the list is longer than the space for it
local function ScrollBar()
    local bar = scroll.ScrollBar
    if type(bar) ~= "table" then bar = _G["KootsProfessionsSearcherScrollScrollBar"] end
    if type(bar) == "table" and type(bar.SetShown) == "function" then return bar end
end
local function UpdateScrollBar(listHeight)
    local bar = ScrollBar()
    if not bar then return end
    local fits = listHeight <= (f:GetHeight() - LIST_TOP - LIST_BOTTOM)
    if fits then scroll:SetVerticalScroll(0) end
    bar:SetShown(not fits)
end
-- the template shows the bar again whenever the scroll range changes: put our choice back
scroll:HookScript("OnScrollRangeChanged", function() UpdateScrollBar(scroll.listHeight or 0) end)
-- Footer: a gold line like the border, then the addon name and version in white
local footerLine = f:CreateTexture(nil, "ARTWORK")
footerLine:SetHeight(1)
footerLine:SetPoint("BOTTOMLEFT", 8, 26)
footerLine:SetPoint("BOTTOMRIGHT", -8, 26)
footerLine:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.8)
local versionText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
versionText:SetPoint("BOTTOMLEFT", 12, 9)
versionText:SetText("Koot's Professions Searcher v" .. VERSION)
local content = CreateFrame("Frame", nil, scroll)
content:SetSize(288, 1)
scroll:SetScrollChild(content)

local ShowCompare, HideCompare -- defined with the compare popup below
local SelectInWindow
local SkillColor
local SetSelected
local RenderRows
local selectedID -- the recipe picked here or in the Professions window
local pinned -- the result whose popup stays up after a click (its materials can be clicked)
local Unpin

-- Show a recipe in the Professions window. First pick it in the window's own
-- recipe list (instant, no server wait); if that window part isn't there,
-- ask the game to open the recipe.
local function CraftingPage()
    local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
    if type(page) == "table" then return page end
end
local function SelectedInWindow()
    local page = CraftingPage()
    local form = page and page.SchematicForm
    if type(form) == "table" and type(form.GetRecipeInfo) == "function" then
        local ok, info = pcall(form.GetRecipeInfo, form)
        if ok and info then return info.recipeID end
    end
end
function SelectInWindow(recipeID) -- assigns the local declared above
    local page = CraftingPage()
    local list = page and page.RecipeList
    if type(list) == "table" and type(list.SelectRecipe) == "function" then
        local info = C_TradeSkillUI.GetRecipeInfo(recipeID)
        if info then
            pcall(list.SelectRecipe, list, info, true) -- true: scroll the list to it
            if SelectedInWindow() == recipeID then return end
        end
    end
    if C_TradeSkillUI.OpenRecipe then pcall(C_TradeSkillUI.OpenRecipe, recipeID) end
end

-- A recipe picked in the Professions window shows in our list: highlighted and
-- scrolled into view (our own clicks are already selected, so they don't scroll).
local function OnWindowRecipe(recipeID)
    if recipeID and recipeID ~= selectedID then SetSelected(recipeID, true) end
end
local hookedEvent, hookedForm
local function HookWindow()
    if not hookedEvent and EventRegistry and type(EventRegistry.RegisterCallback) == "function" then
        hookedEvent = pcall(EventRegistry.RegisterCallback, EventRegistry, "ProfessionsRecipeListMixin.Event.OnRecipeSelected",
            function(_, info) OnWindowRecipe(type(info) == "table" and info.recipeID or nil) end, ADDON)
    end
    if hooksecurefunc then
        local page = CraftingPage()
        local form = page and page.SchematicForm
        -- hook the window's recipe display once (again only if the game made a new one)
        if type(form) == "table" and type(form.Init) == "function" and hookedForm ~= form then
            hooksecurefunc(form, "Init", function(_, info) OnWindowRecipe(type(info) == "table" and info.recipeID or nil) end)
            hookedForm = form
        end
    end
end
-- Skill-up arrows: the game's own images for each recipe's difficulty
-- (0 orange: every craft, 1 yellow: good chance, 2 green: small chance, 3 none: no skill point)
local SKILL_ATLAS = { [0] = "Professions-Icon-Skill-High", [1] = "Professions-Icon-Skill-Medium", [2] = "Professions-Icon-Skill-Low" }
-- Read live, so the arrow changes as soon as a craft raises your skill. Only your own learned recipes:
-- someone else's skill-ups don't matter to you, and you can't craft what you haven't learned.
local function SkillAtlas(res)
    if viewingOther or not res.learned then return nil end
    local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, res.recipeID)
    return ok and info and SKILL_ATLAS[info.relativeDifficulty] or nil
end
local rows = {}
local function Row(i)
    if rows[i] then return rows[i] end
    local r = CreateFrame("Button", nil, content)
    r:SetHeight(ROW_H)
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.08)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", 2, 0)
    -- skill-up arrow, the same one the Professions window shows (blank: no skill point)
    r.skill = r:CreateTexture(nil, "ARTWORK")
    r.skill:SetSize(14, 14)
    r.skill:SetPoint("LEFT", r.icon, "RIGHT", 2, 0)
    r.skill:Hide()
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.level = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.level:SetPoint("RIGHT", -2, 0)
    -- favorite star: shows what the Professions window has starred (display only)
    r.star = r:CreateTexture(nil, "OVERLAY")
    r.star:SetSize(13, 13)
    r.star:SetPoint("RIGHT", r.level, "LEFT", -4, 0)
    -- selected recipe (picked here or in the Professions window): gold bar and tint
    r.sel = r:CreateTexture(nil, "BACKGROUND")
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.18)
    r.sel:Hide()
    if not (r.star.SetAtlas and pcall(r.star.SetAtlas, r.star, "auctionhouse-icon-favorite")) then
        r.star:SetTexture("Interface\\Common\\ReputationStar")
        r.star:SetTexCoord(0, 0.5, 0, 0.5)
    end
    r.star:Hide()
    r:SetScript("OnEnter", function(self) if self.res then ShowCompare(self.res) end end)
    r:SetScript("OnLeave", function() HideCompare() end)
    r:SetScript("OnClick", function(self)
        if self.res then
            SetSelected(self.res.recipeID, false)
            SelectInWindow(self.res.recipeID)
            pinned = self.res -- keep its popup up so the materials can be clicked
            ShowCompare(self.res)
        end
    end)
    rows[i] = r
    return r
end

-- Switch between your own professions and another player's
local learnedLabel = learnedText
local function ApplyView()
    local other, name = OtherPlayer()
    if other == viewingOther and name == otherName and st then return end
    viewingOther, otherName = other, name
    Unpin()
    if other then
        wipe(lv) -- fresh, temporary settings for each look at someone else's profession
        -- learnedOnly stays on: their list shows only what they know.
        -- Usable by me starts on: you're usually looking for something they can make for you.
        lv.learnedOnly, lv.usableOnly, lv.gearOnly, lv.sortDesc, lv.favOnly, lv.query = true, true, false, false, false, ""
        lv.typeByProf = {}
        st = lv
    else
        st = db
    end
    -- Learned only and Favorites only apply to your own professions
    learnedCheck:SetShown(not other); learnedLabel:SetShown(not other)
    -- no gap where Learned only was
    usableCheck:ClearAllPoints(); gearCheck:ClearAllPoints()
    usableCheck:SetPoint("TOPLEFT", other and 10 or 120, -88)
    gearCheck:SetPoint("TOPLEFT", other and 120 or 232, -88)
    learnedCheck:SetChecked(st.learnedOnly)
    usableCheck:SetChecked(st.usableOnly and true or false)
    gearCheck:SetChecked(st.gearOnly and true or false)
    box:SetText(st.query or "")
    snap.valid = false
end

-- Top bar: the open profession, with the owner's name when it's someone else's
local function ProfessionName()
    if C_TradeSkillUI.GetBaseProfessionInfo then
        local ok, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
        if ok and info and info.professionName and info.professionName ~= "" then return info.professionName end
    end
    return "Professions"
end
local function UpdateTitle()
    local prof = ProfessionName()
    local text = viewingOther and otherName and (otherName .. " - " .. prof) or prof
    if title:GetText() ~= text then title:SetText(text) end
end

-- Requirement colors. A skill tag is red only when it's your own profession and your skill
-- is too low; in someone else's window it's yellow: it needs a crafter with that skill.
local RED_C, GREY_C, DIM_C, YELLOW_C, WHITE_C = { 1, 0.3, 0.3 }, { 0.85, 0.85, 0.85 }, { 0.55, 0.55, 0.55 }, { 1, 0.82, 0.25 }, { 1, 1, 1 }
local function Hex(c) return string.format("|cff%02x%02x%02x", c[1] * 255, c[2] * 255, c[3] * 255) end
function SkillColor(d) -- assigns the local declared above
    if viewingOther then return YELLOW_C end
    return d.skillRed and RED_C or GREY_C
end

-- Only enough rows to fill the view are made; scrolling moves them and fills
-- them with the results that are in view, so a list of any length stays quick.
local function ViewHeight() return f:GetHeight() - LIST_TOP - LIST_BOTTOM end
local POOL = math.ceil((494 - LIST_TOP - LIST_BOTTOM) / ROW_H) + 1
function RenderRows() -- assigns the local declared above
    local playerLevel = UnitLevel("player") or 1
    local first = math.floor((scroll:GetVerticalScroll() or 0) / ROW_H) + 1
    local used = 0
    for slot = 1, POOL do
        local idx = first + slot - 1
        local res = results[idx]
        if not res then break end
        used = slot
        local r = Row(slot)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", 0, -(idx - 1) * ROW_H)
        r:SetPoint("TOPRIGHT", 0, -(idx - 1) * ROW_H)
        r.res = res
        r.icon:SetTexture(res.d.icon)
        r.name:SetText(res.d.name)
        local qc = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[res.d.quality]
        if qc then r.name:SetTextColor(qc.r, qc.g, qc.b) else r.name:SetTextColor(1, 1, 1) end
        if not res.learned then r.name:SetAlpha(0.5) else r.name:SetAlpha(1) end
        local atlas = SkillAtlas(res)
        r.skill:SetShown(atlas and r.skill.SetAtlas and pcall(r.skill.SetAtlas, r.skill, atlas) and true or false)
        local starOn = res.favorite and not viewingOther
        r.star:SetShown(starOn)
        r.sel:SetShown(res.recipeID == selectedID)
        local d = res.d
        local lvlC = d.minLevel > playerLevel and RED_C or GREY_C
        local skC = SkillColor(d)
        if d.minLevel > 1 and d.skillReq then -- both: two colors in one tag
            r.level:SetText(Hex(lvlC) .. "Lvl " .. d.minLevel .. "|r " .. Hex(skC) .. "Skill " .. d.skillReq .. "|r")
            r.level:SetTextColor(1, 1, 1)
        elseif d.minLevel > 1 then
            r.level:SetText("Lvl " .. d.minLevel); r.level:SetTextColor(lvlC[1], lvlC[2], lvlC[3])
        elseif d.skillReq then -- no player level: the profession skill it needs
            r.level:SetText("Skill " .. d.skillReq); r.level:SetTextColor(skC[1], skC[2], skC[3])
        else
            r.level:SetText("Any"); r.level:SetTextColor(DIM_C[1], DIM_C[2], DIM_C[3])
        end
        -- the name ends where the tag (and star) begin, so a long tag never covers it
        r.name:ClearAllPoints()
        r.name:SetPoint("LEFT", r.icon, "RIGHT", 20, 0) -- room for the skill-up arrow, so names line up
        r.name:SetPoint("RIGHT", r.level, "LEFT", starOn and -21 or -6, 0)
        r:Show()
    end
    for i = used + 1, #rows do rows[i]:Hide(); rows[i].res = nil end
end
scroll:HookScript("OnVerticalScroll", function() RenderRows() end)

-- Highlight a recipe and, if asked, scroll it into view. The search and filters stay as they are.
function SetSelected(recipeID, scrollTo) -- assigns the local declared above
    selectedID = recipeID
    if not f:IsShown() then return end
    if scrollTo then
        for idx, res in ipairs(results) do
            if res.recipeID == recipeID then
                local top, h = (idx - 1) * ROW_H, ViewHeight()
                local cur = scroll:GetVerticalScroll() or 0
                local maxOff = math.max(0, #results * ROW_H - h)
                if top < cur then scroll:SetVerticalScroll(top)
                elseif top + ROW_H > cur + h then scroll:SetVerticalScroll(math.min(maxOff, top + ROW_H - h)) end
                break
            end
        end
    end
    RenderRows()
end

local retryQueued
local function Redraw()
    if not db then return end
    ApplyView()
    UpdateTitle()
    local open, waiting = Search(box:GetText())
    content:SetHeight(math.max(1, #results * ROW_H))
    scroll.listHeight = #results * ROW_H
    -- a shorter list than before: don't leave the view past its end
    local maxOff = math.max(0, #results * ROW_H - ViewHeight())
    if (scroll:GetVerticalScroll() or 0) > maxOff then scroll:SetVerticalScroll(maxOff) end
    UpdateScrollBar(scroll.listHeight)
    RenderRows()
    -- type buttons: only the types this profession makes, selected one in gold
    local sel = (open and not st.favOnly) and SelectedType() or (st.favOnly and "" or "All")
    -- room up to the Favorites button; tighter padding if a profession makes many types
    local total, nShown = 0, 0
    for _, b in ipairs(typeBtns) do
        if open and (b.type == "All" or typesPresent[b.type]) then
            total = total + (b.text:GetStringWidth() or 30); nShown = nShown + 1
        end
    end
    local room = f:GetWidth() - 12 - 66 - 8 - 12
    local pad = (total + nShown * 18 <= room) and 14 or 6
    local x = 12
    for _, b in ipairs(typeBtns) do
        local show = open and (b.type == "All" or typesPresent[b.type])
        if show then
            b:SetWidth(math.max(28, (b.text:GetStringWidth() or 30) + pad))
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", x, -118)
            x = x + b:GetWidth() + 4
            local on = b.type == sel
            b:SetBackdropColor(on and 0.30 or 0.10, on and 0.23 or 0.11, on and 0.07 or 0.14, 1)
            b:SetBackdropBorderColor(on and GOLD[1] or 0.35, on and GOLD[2] or 0.35, on and GOLD[3] or 0.35, 1)
            b.text:SetTextColor(on and 1 or 0.8, on and 0.85 or 0.8, on and 0.35 or 0.8)
            b:Show()
        else
            b:Hide()
        end
    end
    local favOn = st.favOnly and not viewingOther
    favBtn:SetBackdropColor(favOn and 0.30 or 0.10, favOn and 0.23 or 0.11, favOn and 0.07 or 0.14, 1)
    favBtn:SetBackdropBorderColor(favOn and GOLD[1] or 0.35, favOn and GOLD[2] or 0.35, favOn and GOLD[3] or 0.35, 1)
    favBtn.text:SetTextColor(favOn and 1 or 0.8, favOn and 0.85 or 0.8, favOn and 0.35 or 0.8)
    favBtn:SetShown(open and not viewingOther)
    clickHint:SetShown(open and #results > 0)
    if not open then
        count:SetText("Open a profession to search it.")
    elseif favOn and not viewingOther and #results == 0 and waiting == 0 then
        count:SetText("No Items are flagged as favorite")
    else
        local msg = #results .. (#results == 1 and " item" or " items")
        if waiting > 0 then
            msg = msg .. ", loading " .. waiting .. "..."
            if not retryQueued then -- check again once the wait is over
                retryQueued = true
                C_Timer.After(GIVE_UP + 0.5, function() retryQueued = nil; if f:IsShown() then Redraw() end end)
            end
        end
        count:SetText(msg)
    end
    sortBtn.text:SetText(st.sortDesc and "Sort v" or "Sort ^")
end

-- One redraw per burst. Typing waits 0.3s; list updates (frequent while
-- crafting) wait 1s. A sooner request moves the redraw up, never back.
local dueAt
local function Queue(delay)
    local due = GetTime() + (delay or 0.3)
    if dueAt and dueAt <= due then return end
    dueAt = due
    C_Timer.After(delay or 0.3, function()
        if dueAt ~= due then return end -- replaced by a sooner one
        dueAt = nil
        if f:IsShown() then Redraw() end
    end)
end

box:SetScript("OnTextChanged", function(self, userInput)
    if userInput then st.query = self:GetText(); scroll:SetVerticalScroll(0) end -- a new search starts at the top
    Queue()
end)
box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
-- Search: runs what's in the box. Empty box: 1 to your level.
mineBtn:SetScript("OnClick", function()
    box:ClearFocus()
    if Trim(box:GetText()) == "" then
        box:SetText("1-" .. (UnitLevel("player") or 1))
    end
    st.query = box:GetText()
    Redraw()
end)
mineBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Search")
    GameTooltip:AddLine("Searches what you typed. With the box empty, searches 1 to your level.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end)
mineBtn:SetScript("OnLeave", GameTooltip_Hide)
clearBtn:SetScript("OnClick", function()
    Unpin()
    box:ClearFocus()
    box:SetText("")
    st.query = ""
    -- defaults: Learned only; in someone else's profession also Usable by me
    st.learnedOnly, st.usableOnly, st.gearOnly, st.sortDesc, st.favOnly = true, viewingOther and true or false, false, false, false
    if st.typeByProf then st.typeByProf[snap.key] = nil end
    learnedCheck:SetChecked(true)
    usableCheck:SetChecked(st.usableOnly)
    gearCheck:SetChecked(false)
    Redraw()
end)
clearBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Clear")
    GameTooltip:AddLine("Empties the search and sets every option back to its default.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end)
clearBtn:SetScript("OnLeave", GameTooltip_Hide)
learnedCheck:SetScript("OnClick", function(self) st.learnedOnly = self:GetChecked() and true or false; Redraw() end)
usableCheck:SetScript("OnClick", function(self) st.usableOnly = self:GetChecked() and true or false; Redraw() end)
gearCheck:SetScript("OnClick", function(self) st.gearOnly = self:GetChecked() and true or false; Redraw() end)
sortBtn:SetScript("OnClick", function() st.sortDesc = not st.sortDesc; Redraw() end)
favBtn:SetScript("OnClick", function() st.favOnly = not st.favOnly; Redraw() end)
favBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Favorites")
    GameTooltip:AddLine("Show only the recipes you starred in the Professions window. Click again to go back.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end)
favBtn:SetScript("OnLeave", GameTooltip_Hide)
for _, b in ipairs(typeBtns) do
    b:SetScript("OnClick", function(self)
        st.typeByProf = st.typeByProf or {}
        st.typeByProf[snap.key] = self.type
        st.favOnly = false
        Redraw()
    end)
end
close:SetScript("OnClick", function() f:Hide() end) -- closes for now; the sidebar tab decides next time

-- Sidebar tab on the right edge of the Professions window, below the
-- tabs already there (profession tabs, other addons' tabs)
local tab = CreateFrame("Button", "KootsProfessionsSearcherTab", UIParent, "BackdropTemplate")
tab:SetSize(38, 38)
tab:SetFrameStrata("HIGH")
tab:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 2 })
tab:SetBackdropColor(0.08, 0.07, 0.05, 1)
tab.icon = tab:CreateTexture(nil, "ARTWORK")
tab.icon:SetPoint("TOPLEFT", 4, -4)
tab.icon:SetPoint("BOTTOMRIGHT", -4, 4)
tab.icon:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_02")
tab.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
tab:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
tab:Hide()

local function ApplyTab()
    local on = db and db.open ~= false
    tab:SetBackdropBorderColor(on and GOLD[1] or 0.4, on and GOLD[2] or 0.4, on and GOLD[3] or 0.4, 1)
    tab.icon:SetDesaturated(not on)
end

-- The lowest tab-sized frame hanging off the window's right edge, in screen units
local function LowestSideTab(pf)
    local right = pf:GetRight()
    if not right then return nil end
    local pfScale = pf:GetEffectiveScale()
    local lowest
    local function scan(frame, depth)
        for _, c in ipairs({ frame:GetChildren() }) do
            if c ~= tab and c:IsShown() then
                local l, b, w, h = c:GetLeft(), c:GetBottom(), c:GetWidth(), c:GetHeight()
                if l and b then
                    local s = c:GetEffectiveScale() / pfScale
                    if l * s >= right - 12 and w > 20 and w < 80 and h > 20 and h < 80 then
                        if not lowest or b * s < lowest.bottom then
                            lowest = { left = l * s, right = (l + w) * s, bottom = b * s }
                        end
                    end
                end
                if depth < 2 then scan(c, depth + 1) end
            end
        end
    end
    scan(pf, 1)
    return lowest
end

local function Dock()
    f:ClearAllPoints()
    local pf = ProfessionsFrame
    if not (pf and pf:IsShown()) then
        f:SetPoint("CENTER")
        tab:Hide()
        return
    end
    local side = LowestSideTab(pf)
    tab:ClearAllPoints()
    if side then
        local k = pf:GetEffectiveScale() / tab:GetEffectiveScale()
        -- anchored to the window, so it moves with it
        tab:SetPoint("TOPLEFT", pf, "TOPRIGHT", (side.left - pf:GetRight()) * k, (side.bottom - 4 - pf:GetTop()) * k)
        -- panel opens to the right of the sidebar tabs, not on top of them
        f:SetPoint("TOPLEFT", pf, "TOPRIGHT", math.max(side.right - pf:GetRight(), tab:GetWidth()) + 6, 0)
    else
        tab:SetPoint("BOTTOMLEFT", pf, "BOTTOMRIGHT", 2, 8)
        f:SetPoint("TOPLEFT", pf, "TOPRIGHT", tab:GetWidth() + 8, 0)
    end
    tab:Show()
    ApplyTab()
end

local function ShowPanel()
    Dock()
    f:Show()
    Redraw()
    -- start on the recipe the Professions window is showing
    selectedID = SelectedInWindow() or selectedID
    if selectedID then SetSelected(selectedID, true) end
end

local function SetOpen(open)
    db.open = open and true or false
    if open then ShowPanel() else f:Hide() end
    ApplyTab()
end

tab:SetScript("OnClick", function() SetOpen(not f:IsShown()) end)
tab:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Koot's Professions Searcher")
    GameTooltip:AddLine("Click to show or hide the level search.", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end)
tab:SetScript("OnLeave", GameTooltip_Hide)


----------------------------------------------------------------------
-- Compare popup: the crafted item's stats, what you have equipped in
-- that slot, and the difference. Opens beside the panel, away from the list.
----------------------------------------------------------------------
local GetItemStats = (C_Item and C_Item.GetItemStats) or GetItemStats
local STAT_ORDER = { "RESISTANCE0_NAME", "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_AGILITY_SHORT",
    "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_INTELLECT_SHORT", "ITEM_MOD_SPIRIT_SHORT", "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" }
local ORDER_RANK = {}
for i, k in ipairs(STAT_ORDER) do ORDER_RANK[k] = i end

local function StatName(key)
    if key == "RESISTANCE0_NAME" then return ARMOR or "Armor" end
    local n = _G[key]
    if type(n) == "string" and n ~= "" then return (n:gsub("%%s", ""):gsub("^%s+", "")) end
    return (key:gsub("^ITEM_MOD_", ""):gsub("_SHORT$", ""):gsub("_", " "):lower():gsub("^%l", string.upper))
end

local function Stats(link)
    local t = {}
    if not link or not GetItemStats then return t end
    local ok, stats = pcall(GetItemStats, link)
    if ok and type(stats) == "table" then
        for k, v in pairs(stats) do if type(v) == "number" and v ~= 0 then t[k] = v end end
    end
    return t
end

local function SortedKeys(...)
    local seen, keys = {}, {}
    for i = 1, select("#", ...) do
        for k in pairs((select(i, ...))) do if not seen[k] then seen[k] = true keys[#keys + 1] = k end end
    end
    table.sort(keys, function(a, b)
        local ra, rb = ORDER_RANK[a] or 99, ORDER_RANK[b] or 99
        if ra ~= rb then return ra < rb end
        return StatName(a) < StatName(b)
    end)
    return keys
end

local function Num(v) if v % 1 ~= 0 then return ("%.1f"):format(v) end return tostring(v) end

local cmp = CreateFrame("Frame", "KootsProfessionsSearcherCompare", UIParent, "BackdropTemplate")
cmp:SetWidth(230)
cmp:SetFrameStrata("TOOLTIP")
cmp:SetBackdrop(PANEL)
cmp:SetBackdropColor(BG[1], BG[2], BG[3], 0.97)
cmp:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
cmp:SetClampedToScreen(true)
cmp:Hide()
local cmpLines = {}
local cmpRight = {} -- right-aligned text on a line (material counts)
local function CmpLine(i)
    if cmpLines[i] then return cmpLines[i] end
    local fs = cmp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", 10, -8 - (i - 1) * 14)
    fs:SetPoint("RIGHT", -10, 0)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    cmpLines[i] = fs
    local rt = cmp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    rt:SetPoint("TOPRIGHT", -10, -8 - (i - 1) * 14)
    rt:SetJustifyH("RIGHT")
    rt:Hide()
    cmpRight[i] = rt
    return fs
end

-- Close button: only on a pinned popup
local cmpClose = CreateFrame("Button", nil, cmp, "UIPanelCloseButton")
cmpClose:SetSize(20, 20)
cmpClose:SetPoint("TOPRIGHT", 2, 2)
cmpClose:SetScript("OnClick", function() Unpin() end)
cmpClose:Hide()
cmp:SetScript("OnHide", function() pinned = nil cmp.res = nil end)

----------------------------------------------------------------------
-- Materials: what a recipe needs, what you have (bags, and bank from
-- anywhere), and clicking one searches the Auction House for it.
----------------------------------------------------------------------
local GetCount = (C_Item and C_Item.GetItemCount) or GetItemCount
local matCache = {} -- recipeID -> { { itemID, need }, ... }; recipes don't change
local function Materials(recipeID)
    if matCache[recipeID] then return matCache[recipeID] end
    local list = {}
    local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    if ok and schem and schem.reagentSlotSchematics then
        for _, slot in ipairs(schem.reagentSlotSchematics) do
            local r = slot.reagents and slot.reagents[1]
            if slot.required ~= false and r and r.itemID and (slot.quantityRequired or 0) > 0 then
                list[#list + 1] = { itemID = r.itemID, need = slot.quantityRequired }
            end
        end
        matCache[recipeID] = list -- only kept when the game answered
    end
    return list
end

-- items the open profession's owner already knows how to make
local function Makes()
    local t = {}
    for _, rec in ipairs(snap.list) do if rec.learned then t[rec.itemID] = true end end
    return t
end

local function SearchAH(name)
    if AuctionHouseFrame and AuctionHouseFrame:IsShown() and AuctionHouseFrame.SearchBar then
        local sb = AuctionHouseFrame.SearchBar
        if sb.SearchBox then sb.SearchBox:SetText(name) end
        if sb.StartSearch then pcall(sb.StartSearch, sb) end
        return true
    elseif AuctionFrame and AuctionFrame:IsShown() and BrowseName then -- older Auction House
        BrowseName:SetText(name)
        if BrowseSearchButton then BrowseSearchButton:Click() end
        return true
    end
end

local matBtns = {}
local function MatButton(i)
    if matBtns[i] then return matBtns[i] end
    local b = CreateFrame("Button", nil, cmp)
    b:SetHeight(14)
    b:SetPoint("TOPLEFT", 6, -8 - (i - 1) * 14)
    b:SetPoint("RIGHT", -6, 0)
    b:RegisterForClicks("LeftButtonUp")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.12)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if GameTooltip.SetItemByID then GameTooltip:SetItemByID(self.itemID) end
        if pinned then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Click: search the Auction House", 0.6, 0.8, 1)
            GameTooltip:AddLine("Shift-click: link it in chat", 0.6, 0.8, 1)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", GameTooltip_Hide)
    b:SetScript("OnClick", function(self)
        local name, link = GetItemInfo(self.itemID)
        name = name or self.name
        if IsModifiedClick("CHATLINK") then
            if link and ChatEdit_InsertLink then ChatEdit_InsertLink(link) end
            return
        end
        if not name then return end
        if not SearchAH(name) then Print("open the Auction House, then click " .. name .. " to search for it.") end
    end)
    matBtns[i] = b
    return b
end

-- the equipped item in this slot (for rings, trinkets and one-hand weapons:
-- the one with the smaller stat total, the one you'd most likely replace)
local function EquippedFor(equipLoc)
    local best, bestSum
    for _, slot in ipairs(SLOTS[equipLoc] or {}) do
        local link = GetInventoryItemLink("player", slot)
        if link then
            local sum = 0
            for _, v in pairs(Stats(link)) do sum = sum + v end
            if not bestSum or sum < bestSum then best, bestSum = link, sum end
        elseif SLOTS[equipLoc] then
            return nil, true -- an empty slot: nothing to compare against
        end
    end
    return best, false
end

function ShowCompare(res) -- assigns the local declared above
    local d = res.d
    local n = 0
    local isPinned = pinned and pinned.recipeID == res.recipeID
    for _, b in ipairs(matBtns) do b:Hide() end
    for _, rt in ipairs(cmpRight) do rt:Hide() end
    local function add(text, r, g, b)
        n = n + 1
        local fs = CmpLine(n)
        fs:SetText(text or "")
        fs:SetTextColor(r or 1, g or 1, b or 1)
        fs:Show()
    end
    local qc = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[d.quality]
    add(d.name, qc and qc.r or 1, qc and qc.g or 1, qc and qc.b or 1)
    if d.minLevel > 1 then
        local high = d.minLevel > (UnitLevel("player") or 1)
        add("Requires Level " .. d.minLevel, 1, high and 0.3 or 1, high and 0.3 or 1)
    end
    if d.skillReq then
        local c = SkillColor(d)
        if not viewingOther and not d.skillRed then c = WHITE_C end
        add("Needs " .. d.skillName .. " " .. d.skillReq, c[1], c[2], c[3])
        if viewingOther then
            local mine = MySkill(d.skillName)
            if not mine then add("You don't have " .. d.skillName, DIM_C[1], DIM_C[2], DIM_C[3])
            else add("Your " .. d.skillName .. ": " .. mine, mine < d.skillReq and 1 or 0.85, mine < d.skillReq and 0.3 or 0.85, mine < d.skillReq and 0.3 or 0.85) end
            local theirs = CrafterSkill()
            if theirs then add((otherName or "Crafter") .. ": " .. d.skillName .. " " .. theirs, GREY_C[1], GREY_C[2], GREY_C[3]) end
        else
            add(d.skillRed and "Your skill is too low" or "You have it", DIM_C[1], DIM_C[2], DIM_C[3])
        end
    end
    local cantMsg = d.cantWear and ("You can't wear " .. d.cantWear .. " armor")
        or (d.skillWear and ("You need " .. d.skillName .. " " .. d.skillReq .. " to wear this"))
        or "You can't use this item"
    if not d.usable then add(cantMsg, 1, 0.3, 0.3) end
    d.stats = d.stats or Stats(d.link)
    local new = d.stats
    for _, k in ipairs(SortedKeys(new)) do add(StatName(k) .. ": " .. Num(new[k]), 0.9, 0.9, 0.9) end

    if d.gear then
        local link, empty = EquippedFor(d.equipLoc)
        add(" ")
        if not link then
            add(empty and "Currently Equipped: nothing in that slot" or "Currently Equipped: nothing to compare", GOLD[1], GOLD[2], GOLD[3])
        else
            local ename, _, equality = GetItemInfo(link)
            local ec = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[equality or 1]
            add("Currently Equipped:", GOLD[1], GOLD[2], GOLD[3])
            add(ename or link, ec and ec.r or 1, ec and ec.g or 1, ec and ec.b or 1)
            local old = Stats(link)
            for _, k in ipairs(SortedKeys(old)) do add(StatName(k) .. ": " .. Num(old[k]), 0.9, 0.9, 0.9) end
            add(" ")
            if not d.usable then
                add(cantMsg, 1, 0.3, 0.3) -- no "if you equip it" for something you can't wear
            else
            add("If you equip it:", GOLD[1], GOLD[2], GOLD[3])
            local any = false
            for _, k in ipairs(SortedKeys(new, old)) do
                local diff = (new[k] or 0) - (old[k] or 0)
                if diff ~= 0 then
                    any = true
                    if diff > 0 then add("+" .. Num(diff) .. " " .. StatName(k), 0.3, 1, 0.3)
                    else add(Num(diff) .. " " .. StatName(k), 1, 0.35, 0.35) end
                end
            end
            if not any then add("No stat change", 0.8, 0.8, 0.8) end
            end
        end
    end
    -- Materials: have / need. Green: enough in your bags. Yellow: enough with your bank. Red: short.
    local mats = Materials(res.recipeID)
    local loading = false
    if #mats > 0 then
        add(" ")
        add("Materials (have / need):", GOLD[1], GOLD[2], GOLD[3])
        local makes = Makes()
        for _, m in ipairs(mats) do
            local name, _, quality = GetItemInfo(m.itemID)
            if not name then
                loading = true
                if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(m.itemID) end
            end
            local bags = GetCount(m.itemID) or 0
            local total = GetCount(m.itemID, true) or bags
            local tag = makes[m.itemID] and (viewingOther and " (they make)" or " (you make)") or ""
            local qc = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1]
            if tag ~= "" then tag = "|cff999999" .. tag .. "|r" end
            add("  " .. (name or "Loading...") .. tag, qc and qc.r or 1, qc and qc.g or 1, qc and qc.b or 1)
            local rt = cmpRight[n]
            local count = bags .. " / " .. m.need
            if total > bags then count = "|cff999999(+" .. (total - bags) .. " bank)|r " .. count end
            rt:SetText(count)
            if bags >= m.need then rt:SetTextColor(0.3, 1, 0.3)
            elseif total >= m.need then rt:SetTextColor(1, 0.85, 0.2)
            else rt:SetTextColor(1, 0.35, 0.35) end
            rt:Show()
            cmpLines[n]:SetPoint("RIGHT", rt, "LEFT", -6, 0) -- the name stops before the count
            local b = MatButton(n)
            b.itemID, b.name = m.itemID, name
            b:SetShown(isPinned)
        end
    end
    add(" ")
    if isPinned then
        add(#mats > 0 and "Click a material to search the AH." or "Pinned. Click X to close.", 0.6, 0.8, 1)
    else
        add("Click: open this recipe and pin this.", 0.6, 0.6, 0.6)
    end
    for i = n + 1, #cmpLines do cmpLines[i]:Hide() end
    -- lines that aren't material lines run to the right edge again
    for i = 1, n do if not cmpRight[i]:IsShown() then cmpLines[i]:SetPoint("RIGHT", cmp, "RIGHT", -10, 0) end end
    cmpClose:SetShown(isPinned)
    cmp:EnableMouse(isPinned and true or false)
    cmp:SetHeight(16 + n * 14)
    cmp:ClearAllPoints()
    cmp:SetPoint("TOPLEFT", f, "TOPRIGHT", 4, 0)
    cmp.res = res
    cmp:Show()
    if loading and (res.matTries or 0) < 20 then -- item names still coming from the server: try again shortly
        res.matTries = (res.matTries or 0) + 1
        C_Timer.After(0.3, function() if cmp:IsShown() and cmp.res == res then ShowCompare(res) end end)
    end
end

-- Leaving a row: back to the pinned popup if there is one, otherwise hide
function HideCompare() -- assigns the local declared above
    if pinned and f:IsShown() then ShowCompare(pinned) else cmp:Hide() end
end
function Unpin() -- assigns the local declared above
    pinned = nil
    cmp:Hide()
end
f:HookScript("OnHide", function() Unpin() end)

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
local tradeOpen = false -- a Professions window is open
local ev = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE",
    "TRADE_SKILL_DATA_SOURCE_CHANGED", "GET_ITEM_INFO_RECEIVED", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED",
    "TRADE_SKILL_FAVORITES_CHANGED", "BAG_UPDATE_DELAYED" }) do
    pcall(ev.RegisterEvent, ev, e) -- an event this client doesn't have is skipped
end
ev:SetScript("OnEvent", function(_, event, arg1, arg2)
    if event == "ADDON_LOADED" and arg1 == ADDON then
        KootsProfessionsSearcherDB = KootsProfessionsSearcherDB or {}
        db = KootsProfessionsSearcherDB
        if db.learnedOnly == nil then db.learnedOnly = true end
        if db.open == nil then db.open = true end
        st = db
        learnedCheck:SetChecked(db.learnedOnly)
        usableCheck:SetChecked(db.usableOnly and true or false)
        gearCheck:SetChecked(db.gearOnly and true or false)
        box:SetText(db.query or "")
    elseif not db then
        return
    elseif event == "TRADE_SKILL_SHOW" then
        tradeOpen = true
        snap.valid = false
        scroll:SetVerticalScroll(0)
        otherName = "?" -- re-check whose profession this is
        C_Timer.After(0, function() -- after the Professions window has opened
            HookWindow()
            if db.open then ShowPanel() else Dock() end
        end)
    elseif event == "TRADE_SKILL_CLOSE" then
        tradeOpen = false
        snap.valid = false
        f:Hide()
        tab:Hide()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        -- arg2 = success. "Not found" means the item doesn't exist: drop it now.
        -- The wait clock is not reset here, so an item can't stay "loading" forever.
        if arg1 and pendingItems[arg1] then
            if arg2 == false then
                pendingItems[arg1] = nil
                cache[arg1] = false
            end
            Queue()
        end
    elseif event == "PLAYER_LEVEL_UP" or event == "SKILL_LINES_CHANGED" then
        wipe(cache) -- usable items change with level and new armor skills
        wipe(wearCache)
        if f:IsShown() then Queue() end
    elseif event == "BAG_UPDATE_DELAYED" then -- material counts changed
        if cmp:IsShown() and cmp.res then ShowCompare(cmp.res) end
    elseif event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then -- another profession opened
        Unpin()
        snap.valid = false
        scroll:SetVerticalScroll(0) -- a different profession starts at the top
        if f:IsShown() then Dock() Queue() end
    else -- list changed: favorites (your click, update soon) or TRADE_SKILL_LIST_UPDATE (often while crafting)
        snap.valid = false
        if f:IsShown() then Queue(event == "TRADE_SKILL_FAVORITES_CHANGED" and 0.3 or 1) end
    end
end)

----------------------------------------------------------------------
-- Slash command
----------------------------------------------------------------------
SLASH_KOOTSPROFESSIONSSEARCHER1 = "/kps"
SlashCmdList.KOOTSPROFESSIONSSEARCHER = function(msg)
    msg = Trim(msg or "")
    if msg == "help" then
        Print("v" .. VERSION .. " by Kootenay Brown")
        print("  |cffffd100/kps|r  show or hide the search panel")
        print("  |cffffd100/kps <search>|r  search, for example /kps 17 or /kps 15-30 boots")
        return
    end
    if msg ~= "" then
        box:SetText(msg)
        st.query = msg
        SetOpen(true)
        return
    end
    SetOpen(not f:IsShown())
end

----------------------------------------------------------------------
-- Koot's Addons: the shared minimap button, its menu and the Options pages
----------------------------------------------------------------------
local LOGO = "Interface\\AddOns\\KootsProfessionsSearcher\\Logo"
local NOTE = "Opens your profession, with the search panel beside it."
local NO_WINDOW = { [356] = true, [794] = true } -- Fishing and Archaeology have no recipe window

-- your professions that have a recipe window
local function MyProfessions()
    local list = {}
    if not (GetProfessions and GetProfessionInfo) then return list end
    local t = { GetProfessions() }
    for i = 1, 5 do
        if t[i] then
            local ok, name, icon, _, _, _, _, line = pcall(GetProfessionInfo, t[i])
            if ok and name and line and not NO_WINDOW[line] then list[#list + 1] = { name = name, icon = icon, line = line } end
        end
    end
    return list
end

-- After a profession is picked: the search panel opens with the window.
-- If the window hasn't opened a second later, say so.
local function AfterPick(p)
    db.open = true
    C_Timer.After(1, function()
        if not tradeOpen then Print(p.name .. " didn't open. Open it from your spellbook: the search panel opens beside it.") end
    end)
end

-- A list of your professions at the mouse. Each entry is a secure spell button:
-- clicking it is the same as clicking the profession in your spellbook, which
-- is the only way the game lets an addon open a profession.
local chooser
local function ChooseProfession(list)
    if InCombatLockdown() then Print("can't open a profession during combat.") return end
    if not chooser then
        chooser = CreateFrame("Frame", "KootsProfessionsSearcherChooser", UIParent, "BackdropTemplate")
        chooser:SetFrameStrata("DIALOG")
        chooser:SetClampedToScreen(true)
        chooser:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
        chooser:SetBackdropColor(BG[1], BG[2], BG[3], 0.97)
        chooser:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 0.9)
        chooser:EnableMouse(true)
        chooser.title = chooser:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        chooser.title:SetPoint("TOPLEFT", 8, -7)
        chooser.title:SetText("Open which profession?")
        chooser.rows = {}
        chooser:SetScript("OnUpdate", function(self, elapsed) -- closes when the mouse stays away
            if InCombatLockdown() then return end
            if self:IsMouseOver() then self.away = 0 else
                self.away = (self.away or 0) + elapsed
                if self.away > 1.5 then self:Hide() end
            end
        end)
        -- the list has spell buttons, which can't be hidden during combat: close it as combat starts
        chooser:RegisterEvent("PLAYER_REGEN_DISABLED")
        chooser:SetScript("OnEvent", function(self) self:Hide() end)
    end
    for i, p in ipairs(list) do
        local row = chooser.rows[i]
        if not row then
            row = CreateFrame("Button", "KootsProfessionsSearcherChooserRow" .. i, chooser, "SecureActionButtonTemplate")
            row:SetHeight(20)
            row:SetPoint("TOPLEFT", 4, -22 - (i - 1) * 20)
            row:SetPoint("TOPRIGHT", -4, -22 - (i - 1) * 20)
            row:RegisterForClicks("AnyUp", "AnyDown") -- the spell fires once, on up or down per the game's setting
            row:SetAttribute("type", "spell")
            row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(16, 16)
            row.icon:SetPoint("LEFT", 4, 0)
            row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row:HookScript("OnClick", function(self, _, down)
                if down == false or down == nil then -- once per click
                    if self.prof then AfterPick(self.prof) end
                    if not InCombatLockdown() then chooser:Hide() end
                end
            end)
            chooser.rows[i] = row
        end
        row.prof = p
        row:SetAttribute("spell", p.name)
        row.icon:SetTexture(p.icon)
        row.text:SetText(p.name)
        row:Show()
    end
    for i = #list + 1, #chooser.rows do chooser.rows[i]:Hide() end
    chooser:SetSize(180, 28 + #list * 20)
    local x, y = GetCursorPosition()
    local sc = UIParent:GetEffectiveScale()
    chooser:ClearAllPoints()
    chooser:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / sc - 10, y / sc + 10)
    chooser.away = 0
    chooser:Show()
end

-- the Koot's menu and the game's addon menu: pick a profession to open (the panel comes with it),
-- or show/hide the panel if a Professions window is already open
local function Toggle()
    if tradeOpen then SetOpen(not f:IsShown()) return end
    local list = MyProfessions()
    if #list == 0 then Print("you don't have a profession with a recipe window yet.")
    else ChooseProfession(list) end -- even with one: opening it needs your click on the list
end

KootsHub:Register({
    id = ADDON,
    title = "Koot's Professions Searcher",
    version = VERSION,
    logo = LOGO,
    icon = "Interface\\Icons\\INV_Misc_Spyglass_02",
    notes = "Search the open profession by the crafted item's required level, and see which items you can use.",
    slash = { "/kps  show or hide the search panel", "/kps <search>  search, for example /kps 17 or /kps 15-30 boots", "/kps help  commands" },
    onClick = Toggle,
    note = NOTE,
    getDB = function() return db end,
})

-- The game's addon menu beside the minimap (set in the .toc)
function KootsProfessionsSearcher_OnCompartmentClick(_, button)
    if button == "RightButton" then KootsHub:OpenOptions(ADDON) else Toggle() end
end
function KootsProfessionsSearcher_OnCompartmentEnter(_, frame)
    GameTooltip:SetOwner(frame, "ANCHOR_LEFT")
    GameTooltip:AddLine("Koot's Professions Searcher")
    GameTooltip:AddLine("Left-click: open your profession and the search panel", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Right-click: options", 0.8, 0.8, 0.8)
    GameTooltip:Show()
end
function KootsProfessionsSearcher_OnCompartmentLeave() GameTooltip:Hide() end
