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
logo:SetPoint("LEFT", f, "TOPLEFT", 12, -22) -- the title bar is 44 tall: everything in it centered at 22
logo:SetTexture("Interface\\Icons\\INV_Misc_Spyglass_02")
local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
title:SetPoint("LEFT", logo, "RIGHT", 6, 0)
title:SetText("Koot's Professions Searcher")
title:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
close:SetPoint("CENTER", f, "TOPRIGHT", -20, -22) -- centered, whatever size the X button is in this client
local divider = f:CreateTexture(nil, "ARTWORK")
divider:SetHeight(1)
divider:SetPoint("TOPLEFT", 8, -44)
divider:SetPoint("TOPRIGHT", -8, -44)
divider:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.5)

-- Tabs in the title bar: Search (the level search) and Leveling
local function MakeTab(label)
    local b = CreateFrame("Button", nil, f, "BackdropTemplate")
    b:SetHeight(22)
    b:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    b.text:SetPoint("CENTER")
    b.text:SetText(label)
    b:SetWidth(70)
    b:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
    b:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
    return b
end
local levelTab = MakeTab("Leveling")
levelTab:SetPoint("RIGHT", close, "LEFT", -8, 0)
local searchTab = MakeTab("Search")
searchTab:SetPoint("RIGHT", levelTab, "LEFT", -6, 0)
title:SetPoint("RIGHT", searchTab, "LEFT", -6, 0) -- a long name stops before the tabs
title:SetJustifyH("LEFT")
title:SetWordWrap(false)
local SetTab -- defined with the Leveling tab below

-- Row: [ search box ] [ Search ] [ Clear ], with the hint above it
local clearBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
clearBtn:SetSize(58, 22)
clearBtn:SetPoint("TOPRIGHT", -12, -70)
clearBtn:SetText("Clear")

local mineBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
mineBtn:SetSize(68, 22)
mineBtn:SetPoint("RIGHT", clearBtn, "LEFT", -4, 0)
mineBtn:SetText("Search")

local box = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
box:SetHeight(22)
box:SetPoint("TOPLEFT", 18, -70)
box:SetPoint("RIGHT", mineBtn, "LEFT", -8, 0)
box:SetAutoFocus(false)
box:SetMaxLetters(40)

local hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
hint:SetPoint("TOPLEFT", 14, -52)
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
local learnedCheck, learnedText = MakeCheck("Learned only", 10, -102)
local usableCheck = MakeCheck("Usable by me", 120, -102)
local gearCheck = MakeCheck("Gear only", 232, -102)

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
favBtn:SetPoint("TOPRIGHT", -12, -132)
favBtn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
favBtn.text = favBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
favBtn.text:SetPoint("CENTER")
favBtn.text:SetText("Favorites")
favBtn:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
favBtn:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)

local count = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
local clickHint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
clickHint:SetPoint("TOPLEFT", 14, -156)
clickHint:SetTextColor(0.8, 0.8, 0.8)
clickHint:SetText("Click an item to view it in the main panel")

count:SetPoint("TOPLEFT", 14, -174)
count:SetPoint("RIGHT", -70, 0)
count:SetJustifyH("LEFT")

local sortBtn = CreateFrame("Button", nil, f)
sortBtn:SetSize(60, 16)
sortBtn:SetPoint("TOPRIGHT", -12, -172)
sortBtn.text = sortBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
sortBtn.text:SetPoint("RIGHT")
sortBtn:SetHighlightTexture("Interface\\Buttons\\WHITE8x8")
sortBtn:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)

local LIST_TOP, LIST_BOTTOM = 192, 30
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
scroll:HookScript("OnSizeChanged", function(self) content:SetWidth(math.max(1, self:GetWidth() or 288)) end) -- rows get wider with the panel
scroll:SetScrollChild(content)

local ShowCompare, HideCompare -- defined with the compare popup below
local LevelRedrawFn -- the Leveling tab, defined below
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
local SKILL_COLOR = { [0] = { 1, 0.5, 0.25 }, [1] = { 1, 1, 0 }, [2] = { 0.25, 0.75, 0.25 } }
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
    usableCheck:SetPoint("TOPLEFT", other and 10 or 120, -102) -- the same row as Learned only
    gearCheck:SetPoint("TOPLEFT", other and 120 or 232, -102)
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
local MIN_W, MAX_W, MAX_H = 330, 640, 1000
local NAME_GAP = 14 -- space kept between the longest name and the columns after it
-- measures text in the list font, to work out how wide the panel needs to be
local measure = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
measure:Hide()
local function TextWidth(t)
    measure:SetText(t or "")
    return measure:GetStringWidth() or 0
end
local SPARE_ROWS, MIN_ROWS, MAX_ROWS = 3, 5, 20
-- Height: the corner grip sets it, within limits that follow the open tab's list:
-- at most the list plus 3 spare rows and never more than 20 rows (a longer list scrolls), at least room
-- for 5 rows, never taller than the screen. Each tab remembers its own height;
-- before one has been dragged, the panel fits the list.
local sizing -- true while the corner grip is being dragged
local function ScreenMax()
    local screen = UIParent and UIParent.GetHeight and UIParent:GetHeight()
    if type(screen) ~= "number" or screen <= 0 then return MAX_H end
    return math.min(MAX_H, math.floor(screen - 60))
end
local function SetBounds(minH, maxH, maxW)
    maxW = maxW or MAX_W
    if f.SetResizeBounds then f:SetResizeBounds(MIN_W, minH, maxW, maxH)
    elseif f.SetMinResize then f:SetMinResize(MIN_W, minH); if f.SetMaxResize then f:SetMaxResize(maxW, maxH) end end
end
-- head: height above the first row; foot: height below the last row; rowH: one row; n: rows in the list
local heightLimits = {}
-- Width sets itself: as wide as the longest line in the list needs (its name, a gap,
-- then the columns), never under the starting width.
local function ApplyHeight(tabKey, head, foot, rowH, n, maxW)
    local maxH = math.min(head + math.min(n + SPARE_ROWS, MAX_ROWS) * rowH + foot, ScreenMax())
    local minH = math.min(head + MIN_ROWS * rowH + foot, maxH)
    maxW = math.max(MIN_W, math.min(MAX_W, math.ceil(maxW or MIN_W)))
    heightLimits[tabKey] = { minH = minH, maxH = maxH, maxW = maxW }
    if sizing then return end
    SetBounds(minH, maxH, maxW)
    local want = db and db.heights and db.heights[tabKey] or (head + n * rowH + foot) -- fit the list until dragged
    local h = math.floor(math.max(minH, math.min(maxH, want)) + 0.5)
    local w = maxW
    if math.abs((f:GetHeight() or 0) - h) >= 1 then f:SetHeight(h) end
    if math.abs((f:GetWidth() or 0) - w) >= 1 then f:SetWidth(w) end
end
local POOL = math.ceil((MAX_H - LIST_TOP - LIST_BOTTOM) / ROW_H) + 1 -- enough rows for the tallest panel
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
        -- this column is the item's required player level only (profession skill is for the Leveling tab)
        if d.minLevel > 1 then
            r.level:SetText("Lvl " .. d.minLevel); r.level:SetTextColor(lvlC[1], lvlC[2], lvlC[3])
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
    content:SetWidth(math.max(1, scroll:GetWidth() or 288))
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
            b:SetPoint("TOPLEFT", x, -132)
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
    if not (db.tab == "leveling") then
        -- widest line: list inset 10, icon and arrow 38, the name, a gap, star 17, the tag, edge 2, scroll bar 30
        local nameW, tagW = 0, 0
        for _, res in ipairs(results) do
            local d = res.d
            nameW = math.max(nameW, TextWidth(d.name))
            local tag = d.minLevel > 1 and ("Lvl " .. d.minLevel) or "Any"
            tagW = math.max(tagW, TextWidth(tag))
        end
        ApplyHeight("search", LIST_TOP, LIST_BOTTOM + 6, ROW_H, #results, 10 + 38 + nameW + NAME_GAP + 17 + tagW + 2 + 30)
    end
    if LevelRedrawFn then LevelRedrawFn() end -- the Leveling tab follows the same updates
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

-- Plan: "Plan: [<] [10] [>] crafts" under the materials of a pinned popup. The count is kept per recipe.
;(function()
    local plan = CreateFrame("Frame", nil, cmp)
    plan:SetSize(150, 18)
    plan:Hide()
    local box = CreateFrame("EditBox", nil, plan, "InputBoxTemplate")
    box:SetSize(34, 16)
    box:SetPoint("LEFT", 26, 0)
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetJustifyH("CENTER")
    box:SetMaxLetters(3)
    local function arrow(dir)
        local b = CreateFrame("Button", nil, plan)
        b:SetSize(20, 20)
        local base = dir < 0 and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-" or "Interface\\Buttons\\UI-SpellbookIcon-NextPage-"
        b:SetNormalTexture(base .. "Up")
        b:SetPushedTexture(base .. "Down")
        b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        return b
    end
    local dec, inc = arrow(-1), arrow(1)
    dec:SetPoint("RIGHT", box, "LEFT", -6, 0)
    inc:SetPoint("LEFT", box, "RIGHT", 2, 0)
    local word = plan:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    word:SetPoint("LEFT", inc, "RIGHT", 4, 0)
    word:SetText("crafts")
    plan.box = box
    function plan.Get(recipeID) return (db and db.planCount and db.planCount[recipeID]) or 1 end
    function plan.Set(n)
        local res = cmp.res
        if not (res and db) then return end
        n = math.max(1, math.min(999, math.floor(tonumber(n) or 1)))
        db.planCount = db.planCount or {}
        db.planCount[res.recipeID] = n
        box:SetText(tostring(n))
        box:ClearFocus()
        ShowCompare(res)
    end
    dec:SetScript("OnClick", function() if cmp.res then plan.Set(plan.Get(cmp.res.recipeID) - (IsShiftKeyDown() and 10 or 1)) end end)
    inc:SetScript("OnClick", function() if cmp.res then plan.Set(plan.Get(cmp.res.recipeID) + (IsShiftKeyDown() and 10 or 1)) end end)
    box:SetScript("OnEnterPressed", function(self) plan.Set(self:GetText()) end)
    box:SetScript("OnEditFocusLost", function(self) if cmp.res and tonumber(self:GetText()) ~= plan.Get(cmp.res.recipeID) then plan.Set(self:GetText()) end end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    cmp.plan = plan
    -- a line between the item's stats and its materials
    local sep = cmp:CreateTexture(nil, "ARTWORK")
    sep:SetHeight(1)
    sep:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.45)
    sep:Hide()
    cmp.sep = sep
    -- a line above Plan, too
    local sep2 = cmp:CreateTexture(nil, "ARTWORK")
    sep2:SetHeight(1)
    sep2:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.45)
    sep2:Hide()
    cmp.sep2 = sep2
end)() -- Plan controls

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
    cmp.sep:Hide()
    if #mats > 0 then
        add(" ")
        cmp.sep:ClearAllPoints() -- the line sits in the gap above Materials
        cmp.sep:SetPoint("TOPLEFT", cmp, "TOPLEFT", 10, -8 - (n - 1) * 14 - 7)
        cmp.sep:SetPoint("TOPRIGHT", cmp, "TOPRIGHT", -10, -8 - (n - 1) * 14 - 7)
        cmp.sep:Show()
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
    -- Plan (pinned popups): what you need for N crafts, what to buy, and how to make what you make yourself
    local plan = cmp.plan
    plan:Hide()
    cmp.sep2:Hide()
    if isPinned and #mats > 0 then
        local count = plan.Get(res.recipeID)
        add(" ")
        cmp.sep2:ClearAllPoints() -- a line in the gap above Plan, with room around the count box
        cmp.sep2:SetPoint("TOPLEFT", cmp, "TOPLEFT", 10, -8 - (n - 1) * 14 - 7)
        cmp.sep2:SetPoint("TOPRIGHT", cmp, "TOPRIGHT", -10, -8 - (n - 1) * 14 - 7)
        cmp.sep2:Show()
        add(" ")
        add("Plan:", GOLD[1], GOLD[2], GOLD[3])
        plan:ClearAllPoints()
        plan:SetPoint("LEFT", cmpLines[n], "LEFT", 30, 0)
        if not plan.box:HasFocus() then plan.box:SetText(tostring(count)) end
        plan:Show()
        add(" ") -- room under the count box
        local byItem = {}
        if not viewingOther then for _, rec in ipairs(snap.list) do if rec.learned then byItem[rec.itemID] = rec.recipeID end end end
        local function right(text, good)
            local rt = cmpRight[n]
            rt:SetText(text)
            if good then rt:SetTextColor(0.3, 1, 0.3) else rt:SetTextColor(1, 0.35, 0.35) end
            rt:Show()
            cmpLines[n]:SetPoint("RIGHT", rt, "LEFT", -6, 0)
        end
        add("Mats", GOLD[1], GOLD[2], GOLD[3]) -- headings over the materials and their quantities
        right("QTY", true)
        cmpRight[n]:SetTextColor(GOLD[1], GOLD[2], GOLD[3])
        for _, m in ipairs(mats) do
            local name = GetItemInfo(m.itemID)
            local have = GetCount(m.itemID, true) or GetCount(m.itemID) or 0 -- bags and bank
            local need = m.need * count
            local buy = math.max(0, need - have)
            add("  " .. (name or "Loading..."), 0.92, 0.92, 0.92)
            if buy == 0 then right("need " .. need .. ", have it", true) else right("need " .. need .. ", buy " .. buy, false) end
            local b = MatButton(n)
            b.itemID, b.name = m.itemID, name
            b:Show()
            -- something you make: what to buy to make the rest yourself
            local sub = buy > 0 and byItem[m.itemID]
            if sub and sub ~= res.recipeID then
                for _, r in ipairs(Materials(sub)) do
                    local rname = GetItemInfo(r.itemID)
                    local rneed = r.need * buy
                    local rbuy = math.max(0, rneed - (GetCount(r.itemID, true) or GetCount(r.itemID) or 0))
                    add("      or make from " .. (rname or "Loading..."), 0.6, 0.6, 0.6)
                    if rbuy == 0 then right("need " .. rneed .. ", have it", true) else right("need " .. rneed .. ", buy " .. rbuy, false) end
                    local rb = MatButton(n)
                    rb.itemID, rb.name = r.itemID, rname
                    rb:Show()
                end
            end
        end
    end
    add(" ")
    if isPinned then
        add(#mats > 0 and "Open AH search, click a material to search AH." or "Pinned. Click X to close.", 0.6, 0.8, 1)
    else
        add("Click: open this recipe and pin this.", 0.6, 0.6, 0.6)
    end
    for i = n + 1, #cmpLines do cmpLines[i]:Hide() end
    -- lines that aren't material lines run to the right edge again
    for i = 1, n do if not cmpRight[i]:IsShown() then cmpLines[i]:SetPoint("RIGHT", cmp, "RIGHT", -10, 0) end end
    cmpClose:SetShown(isPinned)
    cmp:EnableMouse(isPinned and true or false)
    -- the width fits the longest line (its text, plus the count on the right), 230 to 460
    local w = 0
    for i = 1, n do
        local lw = TextWidth(cmpLines[i]:GetText() or "")
        if cmpRight[i]:IsShown() then lw = lw + 12 + TextWidth(cmpRight[i]:GetText() or "") end
        w = math.max(w, lw)
    end
    if plan:IsShown() then w = math.max(w, 180) end -- "Plan:" and its count box
    cmp:SetWidth(math.max(230, math.min(460, math.ceil(w) + 24)))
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
-- Leveling tab: your professions with skill and rank cap, and for the
-- open profession the learned recipes that still give skill points.
-- Only what the game itself tells us: the current color of a recipe,
-- the skill where it stops giving points (maxTrivialLevel) and points
-- per craft. Other professions show what was seen the last time they
-- were open (kept per character).
-- Skill-up chance: orange is 100%. Yellow and green use the usual rule,
-- (grey - your skill) / (grey - yellow). The game doesn't give the yellow
-- level, so the addon learns it by watching a recipe change color: orange
-- to yellow gives it directly; yellow to green (halfway to grey) gives it
-- as 2 x green - grey. Kept account wide, since recipes are the same for all.
----------------------------------------------------------------------
local LV = {} -- the Leveling tab's helpers and settings, in one table (Lua allows 200 top-level names)
LV.NEXT_RANK = { [75] = "Journeyman", [150] = "Expert", [225] = "Artisan" }
LV.NO_RECIPES = { [356] = true, [794] = true } -- Fishing, Archaeology
LV.GATHER = { [182] = true, [186] = true, [393] = true } -- Herbalism, Mining, Skinning: they level by gathering
local LV_ROW = 20

local lvl = CreateFrame("Frame", nil, f)
lvl:SetPoint("TOPLEFT", 4, -47) -- below the gold line, so it shows on this tab too
lvl:SetPoint("BOTTOMRIGHT", -4, 27)
lvl:SetFrameLevel((f:GetFrameLevel() or 1) + 30)
lvl:EnableMouse(true) -- the search part underneath can't be clicked through it
local lvlBg = lvl:CreateTexture(nil, "BACKGROUND")
lvlBg:SetAllPoints()
lvlBg:SetColorTexture(BG[1], BG[2], BG[3], 1)
lvl:Hide()

local profHead = lvl:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
profHead:SetPoint("TOPLEFT", 10, -10)
profHead:SetText("Your professions")
local profRows = {}
local function ProfRow(i)
    if profRows[i] then return profRows[i] end
    local r = CreateFrame("Frame", nil, lvl)
    r:SetHeight(18)
    r:SetPoint("TOPLEFT", 6, -26 - (i - 1) * 18)
    r:SetPoint("TOPRIGHT", -6, -26 - (i - 1) * 18)
    r.sel = r:CreateTexture(nil, "BACKGROUND")
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.15)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", 2, 0)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetWidth(96)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r.skill = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.skill:SetPoint("RIGHT", -4, 0)
    r.note = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.note:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
    r.note:SetPoint("RIGHT", r.skill, "LEFT", -6, 0)
    r.note:SetJustifyH("LEFT")
    r.note:SetWordWrap(false)
    profRows[i] = r
    return r
end

local nextHead = lvl:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
nextHead:SetJustifyH("LEFT")
nextHead:SetWordWrap(false)
local nextMsg = lvl:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
nextMsg:SetJustifyH("LEFT")
nextMsg:SetTextColor(0.8, 0.8, 0.8)
local lvlScroll = CreateFrame("ScrollFrame", "KootsProfessionsSearcherLevelScroll", lvl, "UIPanelScrollFrameTemplate")
local lvlContent = CreateFrame("Frame", nil, lvlScroll)
lvlContent:SetSize(290, 1)
lvlScroll:SetScrollChild(lvlContent)
-- the scroll bar shows only when the list is longer than the space for it
local function LvlScrollBar()
    local bar = lvlScroll.ScrollBar
    if type(bar) ~= "table" then bar = _G["KootsProfessionsSearcherLevelScrollScrollBar"] end
    if type(bar) == "table" and type(bar.SetShown) == "function" then return bar end
end
local function UpdateLvlScrollBar()
    local bar = LvlScrollBar()
    if not bar then return end
    local fits = (lvlScroll.listHeight or 0) <= (lvlScroll:GetHeight() or 0)
    if fits then lvlScroll:SetVerticalScroll(0) end
    bar:SetShown(not fits)
end
lvlScroll:HookScript("OnScrollRangeChanged", UpdateLvlScrollBar)
lvlScroll:HookScript("OnSizeChanged", function(self)
    lvlContent:SetWidth(math.max(1, self:GetWidth() or 290)) -- rows get wider with the panel
    UpdateLvlScrollBar()
end)

-- Sort (Best value or color); recipes you can make now always come first
local lvlSort = CreateFrame("Button", nil, lvl, "BackdropTemplate")
lvlSort:SetSize(118, 18)
lvlSort:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
lvlSort:SetBackdropColor(0.10, 0.11, 0.14, 1)
lvlSort:SetBackdropBorderColor(0.35, 0.35, 0.35, 1)
lvlSort.text = lvlSort:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
lvlSort.text:SetPoint("CENTER")

-- whose memory of your other professions: one list per character
function LV.CharKey()
    local name = UnitName and UnitName("player") or "?"
    local realm = GetRealmName and GetRealmName() or ""
    return name .. "-" .. realm
end

-- your professions, in the order the game lists them (crafting, then secondary)
function LV.AllMyProfessions()
    local out = {}
    if not (GetProfessions and GetProfessionInfo) then return out end
    local t = { GetProfessions() }
    for i = 1, 6 do
        if t[i] then
            local ok, name, icon, rank, maxRank, _, _, line = pcall(GetProfessionInfo, t[i])
            if ok and name then out[#out + 1] = { name = name, icon = icon, skill = rank or 0, max = maxRank or 0, line = line } end
        end
    end
    return out
end

function LV.AtCap(p) return p.max > 0 and p.skill >= p.max end
function LV.CapNote(p)
    if not LV.AtCap(p) then return nil end
    local nextRank = LV.NEXT_RANK[p.max]
    return nextRank and ("Train " .. nextRank) or "Max skill"
end

-- how many you can craft from your bags, and with your bank too
function LV.CanMake(recipeID)
    local mats = Materials(recipeID)
    if #mats == 0 then return nil, nil end
    local bagsN, allN
    for _, m in ipairs(mats) do
        local bags = GetCount(m.itemID) or 0
        local all = GetCount(m.itemID, true) or bags
        local b, a = math.floor(bags / m.need), math.floor(all / m.need)
        bagsN = bagsN and math.min(bagsN, b) or b
        allN = allN and math.min(allN, a) or a
    end
    return bagsN, allN
end

-- Color levels from KootsProfessionsSearcher_Levels.lua: name -> yellow, green, grey
LV.levelCache = {}
-- the make column fits "bank 9999" in the list font; bigger counts show as 9999+
function LV.MakeW()
    if not LV.makeW then LV.makeW = math.ceil(TextWidth("bank 9999")) + 6 end
    return LV.makeW
end
function LV.Count(n) return n > 9999 and "9999+" or tostring(n) end
function LV.LevelsFor(profName)
    if not profName then return nil end
    if LV.levelCache[profName] ~= nil then return LV.levelCache[profName] or nil end
    local src = KootsProfessionsSearcher_Levels and KootsProfessionsSearcher_Levels[profName]
    if type(src) ~= "string" then LV.levelCache[profName] = false; return nil end
    local t = {}
    for line in src:gmatch("[^\n]+") do
        local name, y, g, grey = line:match("^(.-)|(%d+)|(%d+)|(%d+)$")
        if name then t[name] = { y = tonumber(y), g = tonumber(g), grey = tonumber(grey) } end
    end
    LV.levelCache[profName] = t
    return t
end

-- Learn where a recipe turns yellow by watching its color change
function LV.Learn(recipeID, diff, grey, skill)
    if not db or not skill then return end
    db.yellowAt = db.yellowAt or {}
    db.seenDiff = db.seenDiff or {}
    local prev = db.seenDiff[recipeID]
    if prev and prev.s and skill > prev.s and skill - prev.s <= 2 and diff ~= prev.d then
        if prev.d == 0 and diff == 1 then
            db.yellowAt[recipeID] = skill -- turned yellow now
        elseif prev.d == 1 and diff == 2 and grey and not db.yellowAt[recipeID] then
            db.yellowAt[recipeID] = 2 * skill - grey -- green starts halfway from yellow to grey
        end
    end
    db.seenDiff[recipeID] = { d = diff, s = skill }
end

-- chance of a skill point per craft, 0 to 1, or nil when not known yet
function LV.Chance(diff, grey, yellow, skill)
    if diff == 0 then return 1 end
    if not (grey and yellow and skill) or grey <= yellow then return nil end
    return math.max(0, math.min(1, (grey - skill) / (grey - yellow)))
end
LV.GUESS = { [1] = 0.75, [2] = 0.25 } -- only to rank recipes whose chance isn't known yet

-- the open profession's learned recipes that give skill now, best first
local nextList = {}
-- The Leveling tab keeps one width per profession: wide enough for the name of ANY recipe you
-- know (not only those giving skill now) and for the longest "Requires:" line any of them could
-- show, so it doesn't change as you level, move away from an anvil or pick another recipe.
lvl.reqNames = {} -- recipeID -> every station and tool it needs, for example "Anvil, Blacksmith Hammer"
function lvl.AllRequirements(recipeID)
    if lvl.reqNames[recipeID] == nil then
        local list = {}
        if C_TradeSkillUI.GetRecipeRequirements then
            local ok, reqs = pcall(C_TradeSkillUI.GetRecipeRequirements, recipeID)
            if ok and type(reqs) == "table" then for _, q in ipairs(reqs) do if q.name then list[#list + 1] = q.name end end end
        end
        if #list == 0 then return "" end -- nothing yet (the game may not have loaded it): ask again next time
        lvl.reqNames[recipeID] = table.concat(list, ", ")
    end
    return lvl.reqNames[recipeID]
end
local function ComputeNext(skill, profName)
    wipe(nextList)
    local levels = LV.LevelsFor(profName)
    local ids = (C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetAllRecipeIDs()) or {}
    -- measure names and "Requires:" lines only when the profession or the number of known recipes changes
    local infos, learned = {}, 0 -- one lookup per recipe
    for i, recipeID in ipairs(ids) do
        local ok, info = pcall(C_TradeSkillUI.GetRecipeInfo, recipeID)
        infos[i] = ok and info or false
        if infos[i] and infos[i].learned then learned = learned + 1 end
    end
    local measureKey = tostring(profName) .. ":" .. learned
    local measure = lvl.measureKey ~= measureKey
    local nameW, reasonW, missingReq = 0, 0, false
    for i, recipeID in ipairs(ids) do
        local info = infos[i]
        local ok = info and true
        if measure and ok and info.learned and info.name and not info.isDummyRecipe then
            nameW = math.max(nameW, TextWidth(info.name))
            local req = lvl.AllRequirements(recipeID)
            if req ~= "" then reasonW = math.max(reasonW, TextWidth("Requires: " .. req)) else missingReq = true end
        end
        if ok and info and info.learned and not info.isDummyRecipe and not info.isRecraft and not info.isSalvageRecipe
            and info.canSkillUp ~= false and SKILL_ATLAS[info.relativeDifficulty] then
            local diff, grey = info.relativeDifficulty, info.maxTrivialLevel
            LV.Learn(recipeID, diff, grey, skill)
            local bagsN, allN = LV.CanMake(recipeID)
            local mats = 0
            for _, m in ipairs(Materials(recipeID)) do mats = mats + m.need end
            -- yellow and green levels: the table when it agrees with the game's grey level, else what was learned
            local entry = levels and info.name and levels[info.name]
            if entry and entry.grey ~= grey then entry = nil end
            local yellow = entry and entry.y or (db and db.yellowAt and db.yellowAt[recipeID])
            local green = entry and entry.g or ((yellow and grey) and math.floor((yellow + grey) / 2 + 0.5) or nil)
            local chance = LV.Chance(diff, grey, yellow, skill)
            local ups = (info.numSkillUps and info.numSkillUps > 0) and info.numSkillUps or 1
            nextList[#nextList + 1] = { recipeID = recipeID, name = info.name or ("Recipe " .. recipeID), icon = info.icon,
                diff = diff, grey = grey, yellow = yellow, green = green, ups = info.numSkillUps, chance = chance, mats = mats,
                value = ups * (chance or LV.GUESS[diff] or 0) / math.max(1, mats), -- expected points per material
                bags = bagsN, all = allN, learned = true }
        end
    end
    if measure then
        lvl.stableNameW = nameW -- the longest name of any recipe you know in this profession
        lvl.stableReasonW = math.max(reasonW, TextWidth("Not enough materials"), TextWidth("Click a recipe to craft"),
            TextWidth("In combat"), TextWidth("Bag room for 999"), TextWidth("Bags full"))
        -- recipes with no stations or tools listed may just not be loaded yet: measure again,
        -- up to 3 times, then keep the result (many recipes really need nothing)
        if lvl.triesKey ~= measureKey then lvl.triesKey, lvl.tries = measureKey, 0 end
        lvl.tries = lvl.tries + 1
        lvl.measureKey = (not missingReq or lvl.tries >= 3) and measureKey or nil
    end
    local byValue = not (db and db.lvlSort == "color")
    local makeFirst = true -- recipes you can make now always come first
    table.sort(nextList, function(a, b)
        if makeFirst then
            local ma, mb = (a.all or 0) > 0, (b.all or 0) > 0
            if ma ~= mb then return ma end -- what you can make now first
        end
        if byValue then
            local ka, kb = a.chance ~= nil, b.chance ~= nil
            if ka ~= kb then return ka end -- a known chance before a guess
            if a.value ~= b.value then return a.value > b.value end -- most skill per material
        end
        if a.diff ~= b.diff then return a.diff < b.diff end -- orange, then yellow, then green
        local ga, gb = a.grey or 9999, b.grey or 9999
        if ga ~= gb then return ga < gb end -- the one that goes grey soonest first
        return a.name < b.name
    end)
end

local nextRows = {}
local lvlSelected -- recipe the Create bar crafts: the one last clicked in the list
local UpdateCreateBar -- defined with the Create bar below
local function NextRow(i)
    if nextRows[i] then return nextRows[i] end
    local r = CreateFrame("Button", nil, lvlContent)
    r:SetHeight(LV_ROW)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * LV_ROW)
    r:SetPoint("TOPRIGHT", 0, -(i - 1) * LV_ROW)
    r.sel = r:CreateTexture(nil, "BACKGROUND") -- the recipe the Create bar works on
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.18)
    r.sel:Hide()
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.08)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", 2, 0)
    r.skill = r:CreateTexture(nil, "ARTWORK")
    r.skill:SetSize(14, 14)
    r.skill:SetPoint("LEFT", r.icon, "RIGHT", 2, 0)
    -- three columns from the right, so they line up down the list: make, chance, next color point
    r.nextAt = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.nextAt:SetPoint("RIGHT", -2, 0)
    r.nextAt:SetWidth(84)
    r.nextAt:SetJustifyH("LEFT")
    r.nextAt:SetWordWrap(false)
    r.pct = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.pct:SetPoint("RIGHT", r.nextAt, "LEFT", -6, 0)
    r.pct:SetWidth(34)
    r.pct:SetJustifyH("RIGHT")
    r.make = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.make:SetPoint("RIGHT", r.pct, "LEFT", -6, 0)
    r.make:SetWidth(LV.MakeW()) -- wide enough for "bank 9999"
    r.make:SetJustifyH("RIGHT")
    r.make:SetWordWrap(false)
    r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 20, 0)
    r.name:SetPoint("RIGHT", r.make, "LEFT", -6, 0)
    r.name:SetJustifyH("LEFT")
    r.name:SetWordWrap(false)
    r:SetScript("OnEnter", function(self)
        local e = self.entry
        if not e then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(e.name, 1, 1, 1)
        local colors = { [0] = "Orange: a skill point every craft", [1] = "Yellow: a good chance of a skill point", [2] = "Green: a small chance of a skill point" }
        local c = SKILL_COLOR[e.diff]
        GameTooltip:AddLine(colors[e.diff] or "", c[1], c[2], c[3])
        if e.chance then
            GameTooltip:AddLine("Chance of a skill point: " .. math.floor(e.chance * 100 + 0.5) .. "%", 1, 1, 1)
        else
            GameTooltip:AddLine("Chance of a skill point: not known yet", 1, 1, 1)
            GameTooltip:AddLine("It shows once this recipe has changed color while you level.", 0.7, 0.7, 0.7, true)
        end
        local function lv(v) return v and tostring(v) or "?" end
        GameTooltip:AddLine("Yellow at " .. lv(e.yellow) .. ", green at " .. lv(e.green) .. ", grey at " .. lv(e.grey), 0.8, 0.8, 0.8)
        if e.mats and e.mats > 0 then GameTooltip:AddLine(e.mats .. (e.mats == 1 and " material per craft" or " materials per craft"), 0.8, 0.8, 0.8) end
        if e.ups and e.ups > 1 then GameTooltip:AddLine(e.ups .. " points per craft", 0.8, 0.8, 0.8) end
        local mats = Materials(e.recipeID)
        if #mats > 0 then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Materials (have / need):", GOLD[1], GOLD[2], GOLD[3])
            for _, m in ipairs(mats) do
                local name = GetItemInfo(m.itemID)
                local bags = GetCount(m.itemID) or 0
                local all = GetCount(m.itemID, true) or bags
                local r, g, b = 1, 0.35, 0.35
                if bags >= m.need then r, g, b = 0.3, 1, 0.3 elseif all >= m.need then r, g, b = 1, 0.85, 0.2 end
                local cnt = bags .. " / " .. m.need
                if all > bags then cnt = "(+" .. (all - bags) .. " bank) " .. cnt end
                GameTooltip:AddDoubleLine("  " .. (name or "Loading..."), cnt, 0.9, 0.9, 0.9, r, g, b)
            end
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Click: open this recipe and pin its materials", 0.6, 0.8, 1)
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", GameTooltip_Hide)
    r:SetScript("OnClick", function(self)
        local e = self.entry
        if not e then return end
        GameTooltip:Hide()
        lvlSelected = e.recipeID
        for _, row in ipairs(nextRows) do row.sel:SetShown(row.entry ~= nil and row.entry.recipeID == lvlSelected) end
        UpdateCreateBar()
        SelectInWindow(e.recipeID)
        local itemID = recipeItem[e.recipeID]
        if itemID == nil then itemID = OutputItemID(e.recipeID) or false; recipeItem[e.recipeID] = itemID end
        local d = itemID and ItemDetails(itemID)
        if d then -- the same pinned popup as the search list: click a material to search the AH
            pinned = { recipeID = e.recipeID, itemID = itemID, learned = true, d = d }
            ShowCompare(pinned)
        end
    end)
    nextRows[i] = r
    return r
end

-- Create bar: like the Professions window's, for the recipe clicked in the list.
-- Greyed out, with the reason in red, when it can't craft (station or tool missing,
-- no materials, in combat). The game does the crafting.
lvl.createArea = 28 -- the bar's row, between Sort and the list (placed in LevelRedraw)
;(function() -- its own function: a function gets its own room under Lua's 200-locals limit
local createBar = CreateFrame("Frame", nil, lvl)
lvl.createBar = createBar
createBar:SetHeight(24)
local createReason = lvl:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
lvl.createReason = createReason
createReason:SetPoint("LEFT", lvlSort, "RIGHT", 12, 0) -- beside the Sorted button
createReason:SetPoint("RIGHT", lvl, "RIGHT", -10, 0)
createReason:SetJustifyH("RIGHT")
createReason:SetWordWrap(false)
local createAllBtn = CreateFrame("Button", nil, createBar, "UIPanelButtonTemplate")
createAllBtn:SetSize(112, 22)
createAllBtn:SetPoint("LEFT", 0, 0)
local createBtn = CreateFrame("Button", nil, createBar, "UIPanelButtonTemplate")
createBtn:SetSize(80, 22)
createBtn:SetPoint("RIGHT", 0, 0)
createBtn:SetText("Create")
local countBox = CreateFrame("EditBox", nil, createBar, "InputBoxTemplate")
countBox:SetSize(34, 18)
countBox:SetPoint("RIGHT", createBtn, "LEFT", -34, 0)
countBox:SetAutoFocus(false)
countBox:SetNumeric(true)
countBox:SetJustifyH("CENTER")
countBox:SetMaxLetters(3)
local function Arrow(dir)
    local b = CreateFrame("Button", nil, createBar)
    b:SetSize(22, 22)
    local base = dir < 0 and "Interface\\Buttons\\UI-SpellbookIcon-PrevPage-" or "Interface\\Buttons\\UI-SpellbookIcon-NextPage-"
    b:SetNormalTexture(base .. "Up")
    b:SetPushedTexture(base .. "Down")
    b:SetDisabledTexture(base .. "Disabled")
    b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
    return b
end
local decBtn = Arrow(-1)
decBtn:SetPoint("RIGHT", countBox, "LEFT", -6, 0)
local incBtn = Arrow(1)
incBtn:SetPoint("LEFT", countBox, "RIGHT", 2, 0)
-- "Bag Space: 12 remaining", always shown, in the middle of the bar
local bagLabel = createBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
bagLabel:SetPoint("LEFT", createAllBtn, "RIGHT", 8, 0)
bagLabel:SetPoint("RIGHT", decBtn, "LEFT", -8, 0)
bagLabel:SetJustifyH("CENTER")
bagLabel:SetWordWrap(false)
lvl.bagLabel = bagLabel

local function SetOn(b, on) -- remember the state too, so it can be checked
    b.kpsOn = on and true or false
    if b.SetEnabled then b:SetEnabled(b.kpsOn) end
end
local function SelectedEntry()
    if not lvlSelected then return nil end
    for _, e in ipairs(nextList) do if e.recipeID == lvlSelected then return e end end
end
-- a station or tool the game says is missing, for example "Anvil"
local function MissingRequirement(recipeID)
    if not C_TradeSkillUI.GetRecipeRequirements then return nil end
    local ok, reqs = pcall(C_TradeSkillUI.GetRecipeRequirements, recipeID)
    if not ok or type(reqs) ~= "table" then return nil end
    local missing = {}
    for _, q in ipairs(reqs) do if q.met == false and q.name then missing[#missing + 1] = q.name end end
    return #missing > 0 and table.concat(missing, ", ") or nil
end
local function Count() return tonumber(countBox:GetText() or "") or 1 end
-- How many crafts fit in your bags: free slots in your backpack and normal bags (not the reagent
-- bag or profession bags), plus room left in stacks of the item you already carry. Counted
-- carefully: slots the materials free up as they're used are not counted. nil = no item made.
-- free slots in your backpack and normal bags (not the reagent bag or profession bags); nil = can't tell
local function BagFree()
    local numFree = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
    if type(numFree) ~= "function" then return nil end
    local free, counted = 0, false
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        local okF, n, family = pcall(numFree, bag)
        if okF and type(n) == "number" then
            counted = true
            if family == nil or family == 0 then free = free + n end -- normal bags only
        end
    end
    return counted and free or nil
end
local function CraftsThatFit(recipeID)
    local itemID = recipeItem[recipeID]
    if itemID == nil then itemID = OutputItemID(recipeID) or false; recipeItem[recipeID] = itemID end
    if not itemID then return nil end
    local per = 1
    local ok, schem = pcall(C_TradeSkillUI.GetRecipeSchematic, recipeID, false)
    if ok and schem and (schem.quantityMax or schem.quantityMin) then per = math.max(1, schem.quantityMax or schem.quantityMin) end
    local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    local stack = info and select(8, info(itemID)) or nil
    stack = (type(stack) == "number" and stack > 0) and stack or 1 -- not loaded yet: count it as one per slot
    local free = BagFree()
    if not free then return nil end -- can't tell: don't block crafting
    local have = GetCount(itemID) or 0
    local partial = (stack > 1 and have > 0) and ((stack - have % stack) % stack) or 0
    return math.floor((free * stack + partial) / per)
end

function UpdateCreateBar() -- assigns the local declared above
    local e = SelectedEntry()
    local n = e and e.bags or 0
    local fit = e and CraftsThatFit(e.recipeID)
    local roomNote
    if fit and n > 0 and fit < n then
        if fit >= 1 then roomNote = "Bag room for " .. fit end
        n = math.max(0, fit) -- Create All and the count stop at what fits
    end
    createAllBtn:SetText("Create All [" .. n .. "]")
    local reason, color
    if not e then
        reason, color = "Click a recipe to craft", DIM_C
    elseif InCombatLockdown() then
        reason, color = "In combat", RED_C
    else
        local miss = MissingRequirement(e.recipeID)
        if miss then reason, color = "Requires: " .. miss, RED_C
        elseif (e.bags or 0) < 1 then reason, color = "Not enough materials", RED_C
        elseif n < 1 then reason, color = "Bags full", RED_C end
    end
    local can = e ~= nil and reason == nil
    createBar.maxCount = can and n or 0
    if can and roomNote then
        createReason:SetText(roomNote) -- can craft, but fewer than the materials allow
        createReason:SetTextColor(YELLOW_C[1], YELLOW_C[2], YELLOW_C[3])
    elseif can then
        createReason:SetText(e.name)
        createReason:SetTextColor(1, 1, 1)
    else
        createReason:SetText(reason)
        createReason:SetTextColor(color[1], color[2], color[3])
    end
    -- bag space, by how full your bags are only: green with 4 or more free, orange with 1 to 3, red at 0
    local free = BagFree()
    if free then
        bagLabel:SetText("Bag Space: " .. free .. " remaining")
        local bc = (free <= 0 and { 1, 0.3, 0.3 }) or (free <= 3 and { 1, 0.55, 0.1 }) or { 0.3, 1, 0.3 }
        bagLabel:SetTextColor(bc[1], bc[2], bc[3])
        -- flash as the bags fill: 3 times when it turns orange (3 or fewer free), then once
        -- each time a slot is used while 1 or 2 are left. Never when slots open up or at red.
        local last = bagLabel.lastFree
        if last and free < last then
            local flashes = (last > 3 and free <= 3 and free >= 1 and 3) or (free >= 1 and free <= 2 and 1) or 0
            if flashes > 0 then
                bagLabel.flashLeft = flashes * 2 -- each flash: dim, then back
                bagLabel.flashTime = 0
            end
        end
        bagLabel.lastFree = free
    else
        bagLabel:SetText("")
    end
    -- a longer reason than the panel was sized for: refit the width (LevelRedraw counts it)
    local need = lvl.ReasonLeft() + TextWidth(createReason:GetText()) + 14 + 4
    if need > (f:GetWidth() or 0) + 0.5 and lvl:IsShown() then Queue(0) end
    local c = math.max(1, math.min(math.max(n, 1), Count()))
    if not countBox:HasFocus() then countBox:SetText(tostring(can and c or (n > 0 and c or 1))) end
    SetOn(createAllBtn, can)
    SetOn(createBtn, can)
    SetOn(decBtn, can and c > 1)
    SetOn(incBtn, can and c < n)
    countBox:SetEnabled(can)
end
local function Craft(count)
    local e = SelectedEntry()
    UpdateCreateBar()
    if not (e and createBtn.kpsOn and count and count >= 1) then return end
    C_TradeSkillUI.CraftRecipe(e.recipeID, count)
end
createBtn:SetScript("OnClick", function() UpdateCreateBar() Craft(math.min(Count(), createBar.maxCount or 0)) end)
createAllBtn:SetScript("OnClick", function() UpdateCreateBar() Craft(createBar.maxCount) end)
decBtn:SetScript("OnClick", function() countBox:SetText(tostring(math.max(1, Count() - 1))) UpdateCreateBar() end)
incBtn:SetScript("OnClick", function() countBox:SetText(tostring(Count() + 1)) UpdateCreateBar() end)
countBox:SetScript("OnEnterPressed", function(self) self:ClearFocus() UpdateCreateBar() end)
countBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() UpdateCreateBar() end)
countBox:SetScript("OnEditFocusLost", function() UpdateCreateBar() end)
-- walking to or away from an anvil changes nothing the list hears about: check twice a second
local barWait = 0
local FLASH_STEP = 0.15 -- seconds per half of a flash
-- closing the panel forgets the count, so bags filled while it was closed don't flash on open
createBar:SetScript("OnHide", function() bagLabel.lastFree = nil; bagLabel.flashLeft = 0; bagLabel:SetAlpha(1) end)
createBar:SetScript("OnUpdate", function(_, elapsed)
    if (bagLabel.flashLeft or 0) > 0 then
        bagLabel.flashTime = (bagLabel.flashTime or 0) + (elapsed or 0)
        while bagLabel.flashTime >= FLASH_STEP and bagLabel.flashLeft > 0 do
            bagLabel.flashTime = bagLabel.flashTime - FLASH_STEP
            bagLabel.flashLeft = bagLabel.flashLeft - 1
        end
        bagLabel:SetAlpha((bagLabel.flashLeft % 2 == 1) and 0.15 or 1) -- odd steps dim, even steps bright
    end
    barWait = barWait + (elapsed or 0)
    if barWait < 0.5 then return end
    barWait = 0
    UpdateCreateBar()
end)
lvl.SelectedEntry = SelectedEntry
-- where the reason line starts, from the panel's left edge: inset 4, Sorted button 8 + 118, gap 12
function lvl.ReasonLeft() return 4 + 8 + 118 + 12 end
end)() -- Create bar block

local function LevelRedraw()
    if not db then return end
    if not lvl:IsShown() then return end -- nothing to work out while the Search tab is showing
    local profs = LV.AllMyProfessions()
    local open = ProfessionOpen() and not viewingOther
    local openName = open and ProfessionName() or nil
    local mem
    if db then
        db.lvl = db.lvl or {}
        db.lvl[LV.CharKey()] = db.lvl[LV.CharKey()] or {}
        mem = db.lvl[LV.CharKey()]
    end
    -- the open profession: work out what gives skill now, and remember how many for the list above
    local cur
    for _, p in ipairs(profs) do if p.name == openName then cur = p end end
    if cur and not LV.AtCap(cur) then
        ComputeNext(cur.skill, cur.name)
        mem[cur.name] = #nextList
    elseif cur then
        wipe(nextList)
        mem[cur.name] = 0
    end
    if not lvl:IsShown() then return end

    -- Your professions
    for i, p in ipairs(profs) do
        local r = ProfRow(i)
        r.icon:SetTexture(p.icon)
        r.name:SetText(p.name)
        r.sel:SetShown(p.name == openName)
        local capped = LV.AtCap(p)
        r.skill:SetText(p.skill .. " / " .. p.max)
        if capped then r.skill:SetTextColor(GOLD[1], GOLD[2], GOLD[3]) else r.skill:SetTextColor(1, 1, 1) end
        local note, nc = nil, DIM_C
        if capped then note, nc = LV.CapNote(p), YELLOW_C
        elseif LV.NO_RECIPES[p.line] then note = "no recipes"
        elseif mem and mem[p.name] ~= nil then
            local n = mem[p.name]
            note = n == 0 and "nothing gives skill" or (n .. (n == 1 and " recipe gives skill" or " recipes give skill"))
            nc = n == 0 and RED_C or GREY_C
            if n == 0 and LV.GATHER[p.line] then note, nc = "levels by gathering", DIM_C end
        else note = "open it once" end
        r.note:SetText(note or "")
        r.note:SetTextColor(nc[1], nc[2], nc[3])
        r:Show()
    end
    for i = #profs + 1, #profRows do profRows[i]:Hide() end
    if #profs == 0 then
        profHead:SetText("Your professions: none yet")
    else
        profHead:SetText("Your professions")
    end

    -- Craft next
    local top = 26 + math.max(1, #profs) * 18 + 10
    nextHead:ClearAllPoints()
    nextHead:SetPoint("TOPLEFT", 10, -top)
    nextHead:SetPoint("RIGHT", -10, 0)
    nextMsg:ClearAllPoints()
    nextMsg:SetPoint("TOPLEFT", 10, -(top + 16))
    nextMsg:SetPoint("RIGHT", -10, 0)
    lvlSort:ClearAllPoints()
    lvlSort:SetPoint("TOPLEFT", 8, -(top + 18))
    lvlSort.text:SetText(db.lvlSort == "color" and "Sorted: Color" or "Sorted: Best value") -- what the list is sorted by now; click to switch
    -- the Create bar sits right above the list
    lvl.createBar:ClearAllPoints()
    lvl.createBar:SetPoint("TOPLEFT", 8, -(top + 42))
    lvl.createBar:SetPoint("TOPRIGHT", -8, -(top + 42))
    lvlScroll:ClearAllPoints()
    lvlScroll:SetPoint("TOPLEFT", 6, -(top + 42 + lvl.createArea))
    lvlScroll:SetPoint("BOTTOMRIGHT", -26, 4)
    local msg, maxed
    if not ProfessionOpen() then
        nextHead:SetText("Craft next")
        msg = "Open one of your professions to see what to craft next."
    elseif viewingOther then
        nextHead:SetText("Craft next")
        msg = "This is " .. (otherName or "someone else") .. "'s profession. Open one of yours to see what to craft next."
    elseif not cur then
        nextHead:SetText("Craft next: " .. (openName or "this profession"))
        msg = "This profession isn't one of yours."
    else
        nextHead:SetText("Craft next: " .. cur.name .. " " .. cur.skill .. " / " .. cur.max)
        if LV.AtCap(cur) then
            local nextRank = LV.NEXT_RANK[cur.max]
            if nextRank then
                msg = "At " .. cur.max .. ": nothing gives skill until you train " .. nextRank .. "."
            else
                msg, maxed = "", true -- the top rank, maxed: the congratulations below instead
            end
        elseif #nextList == 0 and LV.GATHER[cur.line] then
            msg = cur.name .. " levels by gathering, not by crafting."
        elseif #nextList == 0 then
            msg = "None of your learned recipes give skill now. Learn new ones from your trainer."
        end
    end
    nextMsg:SetText(msg or "")
    nextMsg:SetShown(msg ~= nil and not maxed)
    -- the profession at its very top: a big congratulations in place of the list
    if not lvl.congrats then
        lvl.congrats = lvl:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
        lvl.congrats:SetText("CONGRATULATIONS")
        lvl.congrats:SetTextColor(0.2, 1, 0.2) -- bright green
        lvl.maxLine = lvl:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        lvl.maxLine:SetText("Your skills are at MAX level")
        lvl.maxLine:SetTextColor(1, 1, 0) -- bright yellow
    end
    lvl.congrats:ClearAllPoints()
    lvl.congrats:SetPoint("TOP", lvl, "TOP", 0, -(top + 24))
    lvl.maxLine:ClearAllPoints()
    lvl.maxLine:SetPoint("TOP", lvl.congrats, "BOTTOM", 0, -8)
    lvl.congrats:SetShown(maxed and true or false)
    lvl.maxLine:SetShown(maxed and true or false)
    lvlSort:SetShown(msg == nil)
    lvl.createBar:SetShown(msg == nil)
    lvl.createReason:SetShown(msg == nil)
    local list = msg and {} or nextList
    for i, e in ipairs(list) do
        local r = NextRow(i)
        r.entry = e
        r.sel:SetShown(e.recipeID == lvlSelected)
        r.icon:SetTexture(e.icon)
        local atlas = SKILL_ATLAS[e.diff]
        r.skill:SetShown(atlas and r.skill.SetAtlas and pcall(r.skill.SetAtlas, r.skill, atlas) and true or false)
        local best = i == 1 and db.lvlSort ~= "color" and #list > 1 and e.chance ~= nil
        r.name:SetText((best and "|cffffd100Best|r " or "") .. e.name)
        local make
        if e.bags == nil then make = ""
        elseif e.bags > 0 then make = "|cff4dff4dmake " .. LV.Count(e.bags) .. "|r"
        elseif (e.all or 0) > 0 then make = "|cffffd933bank " .. LV.Count(e.all) .. "|r"
        else make = "|cffff5959make 0|r" end
        local pct = e.chance and (math.floor(e.chance * 100 + 0.5) .. "%") or "?"
        -- the next color point: orange shows yellow, yellow shows green, green shows grey
        local nextAt
        if e.diff == 0 then nextAt = "yellow at " .. (e.yellow or "?")
        elseif e.diff == 1 then nextAt = "green at " .. (e.green or "?")
        else nextAt = "grey at " .. (e.grey or "?") end
        r.make:SetText(make)
        local pc = SKILL_COLOR[e.diff] or { 1, 1, 1 } -- the chance in the arrow's color
        r.pct:SetText(Hex(pc) .. pct .. "|r")
        r.nextAt:SetText("|cff808080" .. nextAt .. "|r") -- information only: dimmed
        r:Show()
    end
    for i = #list + 1, #nextRows do nextRows[i]:Hide(); nextRows[i].entry = nil end
    if lvlSelected and not lvl.SelectedEntry() then lvlSelected = nil end -- it no longer gives skill, or another profession
    UpdateCreateBar()
    lvlContent:SetHeight(math.max(1, #list * LV_ROW))
    lvlContent:SetWidth(math.max(1, lvlScroll:GetWidth() or 290))
    lvlScroll.listHeight = #list * LV_ROW
    -- panel height: title (47) and the tab down to the list above the rows; spare space and footer (27) below
    if msg then
        -- a message only, no rows (the congratulations needs more room)
        ApplyHeight("leveling", 47 + top + (maxed and 90 or 46) + 27, 0, LV_ROW, 0, maxed and math.max(MIN_W, TextWidth("Your skills are at MAX level") * 1.4 + 60) or MIN_W)
    else
        -- widest line: insets 4 + 6, icon and arrow 38, the name (with Best), a gap,
        -- the columns (make column + 6 + 34 + 6 + 84 + 2), scroll bar 26, inset 4
        -- a fixed width for this profession: any recipe you know, with the Best tag, fits the list,
        -- and any name or reason fits beside the Sorted button (its left edge, the text, its right edge)
        local plainW = lvl.stableNameW or 0
        local nameW = TextWidth("Best ") + plainW
        local listW = 4 + 6 + 38 + nameW + NAME_GAP + LV.MakeW() + 132 + 26 + 4
        local reasonW = math.max(plainW, lvl.stableReasonW or 0, TextWidth(lvl.createReason:GetText()))
        local fieldW = lvl.ReasonLeft() + reasonW + 14 + 4
        -- the Create bar row: insets, Create All 112, the bag label, arrows, count and Create (22+6+34+34+80)
        local barW = 4 + 8 + 112 + 8 + TextWidth("Bag Space: 999 remaining") + 8 + 176 + 8 + 4
        fieldW = math.max(fieldW, barW)
        ApplyHeight("leveling", 47 + top + 42 + lvl.createArea, 8 + 27, LV_ROW, #list, math.max(listW, fieldW))
    end
    UpdateLvlScrollBar()
    if LV.CharsRefresh then LV.CharsRefresh() end
end
LevelRedrawFn = LevelRedraw -- assigns the local declared above

-- Tabs: Search and Leveling
local function ApplyTabs()
    local lev = db and db.tab == "leveling"
    for _, t in ipairs({ searchTab, levelTab }) do
        local on = (t == levelTab) == (lev and true or false)
        -- selected: solid gold with dark text; the other: a clear light border and light text
        if on then
            t:SetBackdropColor(GOLD[1], GOLD[2], GOLD[3], 1)
            t:SetBackdropBorderColor(1, 0.95, 0.6, 1)
            t.text:SetTextColor(0.1, 0.08, 0.02)
        else
            t:SetBackdropColor(0.16, 0.17, 0.21, 1)
            t:SetBackdropBorderColor(0.75, 0.75, 0.75, 1)
            t.text:SetTextColor(0.92, 0.92, 0.92)
        end
    end
    lvl:SetShown(lev and true or false)
    if lev then LevelRedraw() else Redraw() end -- each tab sets the panel height to fit its list
    LV.CharsRefresh()
end
function SetTab(name) -- assigns the local declared above
    if not db then return end
    db.tab = name
    Unpin()
    ApplyTabs()
end
lvlSort:SetScript("OnClick", function()
    db.lvlSort = (db.lvlSort == "color") and "value" or "color"
    LevelRedraw()
end)
lvlSort:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Sorted by " .. (db.lvlSort == "color" and "color" or "best value"))
    GameTooltip:AddLine("Best value: the most expected skill points for the fewest materials first (uses the chance shown on each row).", 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine("Color: orange, then yellow, then green.", 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine("Click to switch.", 0.6, 0.8, 1)
    GameTooltip:Show()
end)
lvlSort:SetScript("OnLeave", GameTooltip_Hide)
-- Legacy Points: the account's Legacy progress and every character on this realm with each profession's
-- skill, shown on top of the Leveling tab until closed. Each character is saved when it logs in or a skill
-- changes, so it shows after one login.
;(function()
    local panel = CreateFrame("Frame", nil, lvl, "BackdropTemplate")
    panel:SetPoint("TOPLEFT", lvl, "TOPLEFT", 0, 0)
    panel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 28)
    panel:SetFrameLevel((lvl:GetFrameLevel() or 1) + 30) -- over the Leveling list and the Create bar
    panel:SetBackdrop(PANEL)
    panel:SetBackdropColor(BG[1], BG[2], BG[3], 1)
    panel:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
    panel:EnableMouse(true)
    panel:Hide()
    f.kpsChars = panel
    local isOpen = false -- starts closed every time: it's a quick look
    local openChars = {} -- characters opened this time; every character starts closed each time
    -- the lines scroll, with a scroll bar when they don't all fit (like the Leveling list)
    local sc = CreateFrame("ScrollFrame", "KootsProfessionsSearcherLegacyScroll", panel, "UIPanelScrollFrameTemplate")
    sc:SetPoint("TOPLEFT", 4, -4)
    sc:SetPoint("BOTTOMRIGHT", -26, 34)
    local content = CreateFrame("Frame", nil, sc)
    content:SetSize(300, 1)
    sc:SetScrollChild(content)
    panel.scroll = sc
    local function Bar()
        local bar = sc.ScrollBar
        if type(bar) ~= "table" then bar = _G["KootsProfessionsSearcherLegacyScrollScrollBar"] end
        if type(bar) == "table" and type(bar.SetShown) == "function" then return bar end
    end
    -- a Close button at the bottom, away from the panel's own X
    local close = CreateFrame("Button", nil, panel, "BackdropTemplate")
    close:SetSize(70, 20)
    close:SetPoint("BOTTOMRIGHT", -8, 8)
    close:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    close:SetBackdropColor(0.10, 0.11, 0.14, 1)
    close:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 1)
    close.text = close:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    close.text:SetPoint("CENTER")
    close.text:SetText("Close")
    close:SetScript("OnClick", function() isOpen = false LevelRedraw() end) -- the Leveling list's height comes back
    panel.close = close
    -- every line is a button, so a character's name can open or close its professions
    local lines = {}
    local function Line(i)
        if lines[i] then return lines[i] end
        local b = CreateFrame("Button", nil, content)
        b:SetHeight(14)
        b:SetPoint("TOPLEFT", 6, -4 - (i - 1) * 14)
        b:SetPoint("RIGHT", content, "RIGHT", -2, 0)
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetAllPoints()
        b.text:SetJustifyH("LEFT")
        b.text:SetWordWrap(false)
        b:SetScript("OnClick", function(self)
            if not self.charKey then return end
            if self.charKey == "*" then -- the heading: open every character, or close them all when all are open
                for _, key in ipairs(self.allKeys or {}) do openChars[key] = not self.isOpen or nil end
            else
                openChars[self.charKey] = not self.isOpen or nil
            end
            LV.CharsRefresh()
        end)
        lines[i] = b
        return b
    end
    -- Legacy: Alchemy, Blacksmithing, Enchanting, Engineering, Leatherworking and Tailoring each give one
    -- point for the whole account at 150, 225 and 300 skill, whichever character gets there first
    local LEGACY_LIST = { "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring" }
    local LEGACY = {}
    for _, pn in ipairs(LEGACY_LIST) do LEGACY[pn] = true end
    function LV.LegacyDone(best) return (best >= 150 and 1 or 0) + (best >= 225 and 1 or 0) + (best >= 300 and 1 or 0) end
    function LV.LegacyText(best)
        if best >= 300 then return "all 3 done", true end
        local nextAt = best >= 225 and 300 or best >= 150 and 225 or 150
        local done = best >= 225 and "150 and 225 done, " or best >= 150 and "150 done, " or ""
        return done .. "next " .. nextAt .. " (" .. (nextAt - best) .. " to go)", false
    end
    -- the button on the Leveling tab that shows or hides the list
    local btn = CreateFrame("Button", nil, lvl, "BackdropTemplate")
    btn:SetSize(math.max(80, math.ceil(TextWidth("Legacy Points")) + 16), 18) -- fits its label
    btn:SetPoint("TOPRIGHT", -8, -6)
    btn:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 })
    btn:SetBackdropColor(0.10, 0.11, 0.14, 1)
    btn:SetBackdropBorderColor(0.2, 1, 0.2, 1) -- bright green
    btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    btn.text:SetPoint("CENTER")
    btn.text:SetText("Legacy Points")
    btn.text:SetTextColor(0.2, 1, 0.2)
    LV.charsBtn = btn
    function LV.SaveChar()
        if not db or not UnitName then return end
        local name = UnitName("player")
        if not name or name == "" then return end
        local realm = GetRealmName and GetRealmName() or ""
        local list = {}
        for _, p in ipairs(LV.AllMyProfessions()) do list[#list + 1] = { n = p.name, s = p.skill, m = p.max } end
        local class = UnitClass and select(2, UnitClass("player")) -- the file name: DRUID, MAGE...
        db.chars = db.chars or {}
        db.chars[realm] = db.chars[realm] or {}
        db.chars[realm][name] = { class = class, profs = list }
    end
    function LV.CharsRefresh()
        if not db then return end
        if not lvl:IsShown() then isOpen = false end -- Search tab or a closed panel closes it
        if not isOpen then panel:Hide() else
            LV.SaveChar() -- your own line is always the latest
            local me = UnitName and UnitName("player")
            local realm = GetRealmName and GetRealmName() or ""
            local all = db.chars and db.chars[realm] or {}
            local names = {}
            for n in pairs(all) do names[#names + 1] = n end
            table.sort(names)
            local rows = {}
            local n = 0
            local function add(text, r, g, b, key, open)
                n = n + 1
                rows[n] = { text = text, r = r, g = g, b = b, key = key, open = open }
            end
            -- Legacy for the account: the best skill any character you've logged into has (every realm),
            -- and who has it, so you level the leader; a character that passes the leader takes its place
            local best, who = {}, {}
            for rname, chars in pairs(db.chars or {}) do
                for cname, c in pairs(chars) do
                    local label = rname == realm and cname or (cname .. " (" .. rname .. ")")
                    for _, p in ipairs(c.profs or {}) do
                        if LEGACY[p.n] then
                            if p.s > (best[p.n] or -1) then best[p.n], who[p.n] = p.s, { label }
                            elseif p.s == best[p.n] then table.insert(who[p.n], label) end
                        end
                    end
                end
            end
            local earned = 0
            for _, pn in ipairs(LEGACY_LIST) do if best[pn] then earned = earned + LV.LegacyDone(best[pn]) end end
            add("Legacy (account): " .. earned .. " of 18", GOLD[1], GOLD[2], GOLD[3])
            for _, pn in ipairs(LEGACY_LIST) do
                if best[pn] then
                    table.sort(who[pn])
                    local text, all3 = LV.LegacyText(best[pn])
                    local line = "   " .. pn .. " " .. best[pn] .. " (" .. table.concat(who[pn], ", ") .. "): " .. text
                    if all3 then add(line, 0.3, 1, 0.3) else add(line, 0.92, 0.92, 0.92) end
                else
                    add("   " .. pn .. ": not started", 0.55, 0.55, 0.55)
                end
            end
            -- the heading opens every character, or closes them all when all are open
            local keys, allOpen = {}, #names > 0
            for _, name in ipairs(names) do
                local key = realm .. "-" .. name
                keys[#keys + 1] = key
                if not openChars[key] then allOpen = false end
            end
            add(" ", 1, 1, 1) -- a blank line between Legacy and the characters
            add("Characters on this realm (click to " .. (allOpen and "close" or "open") .. " all)", GOLD[1], GOLD[2], GOLD[3], "*", allOpen)
            rows[n].allKeys = keys
            for _, name in ipairs(names) do
                local c = all[name]
                local key = realm .. "-" .. name
                local open = openChars[key] and true or false
                local cc = RAID_CLASS_COLORS and c.class and RAID_CLASS_COLORS[c.class]
                add((open and "- " or "+ ") .. name, cc and cc.r or 1, cc and cc.g or 1, cc and cc.b or 1, key, open)
                if open then
                    if #(c.profs or {}) == 0 then add("     no professions", 0.55, 0.55, 0.55) end
                    for _, p in ipairs(c.profs or {}) do add("     " .. p.n .. "  " .. p.s .. " / " .. p.m, 0.92, 0.92, 0.92) end
                end
            end
            for i = 1, n do
                local r, line = rows[i], Line(i)
                line.text:SetText(r.text)
                line.text:SetTextColor(r.r, r.g, r.b)
                line.charKey, line.isOpen, line.allKeys = r.key, r.open, r.allKeys
                line:EnableMouse(r.key ~= nil)
                line:Show()
            end
            for i = n + 1, #lines do lines[i]:Hide() end
            panel:Show()
            -- the lines' area: the panel's height less the tab's top, the footer and the Close button
            -- the panel grows to fit the list, up to the Professions window's height; past that it scrolls
            local want = 47 + 4 + n * 14 + 8 + 34 + 28
            local pf = ProfessionsFrame
            local maxH = (pf and pf.IsShown and pf:IsShown() and pf:GetHeight()) or ScreenMax()
            local h = math.floor(math.max(200, math.min(maxH, want)) + 0.5)
            if math.abs((f:GetHeight() or 0) - h) >= 1 then f:SetHeight(h) end
            local areaH = math.max(14, h - 47 - 28 - 4 - 34)
            content:SetWidth(math.max(1, (f:GetWidth() or 330) - 8 - 4 - 26))
            content:SetHeight(n * 14 + 8)
            local fits = n * 14 + 8 <= areaH
            if fits then sc:SetVerticalScroll(0) end
            local bar = Bar()
            if bar then bar:SetShown(not fits) end
            panel.rows, panel.fits = n, fits
        end
    end
    f:HookScript("OnHide", function() isOpen = false panel:Hide() end) -- closing the panel closes it
    btn:SetScript("OnClick", function()
        isOpen = not isOpen
        wipe(openChars) -- every character starts closed
        sc:SetVerticalScroll(0)
        LevelRedraw() -- draws the list, then this on top at its own height
    end)
    -- no tooltip: the button says what it does, and the list explains itself
end)() -- Characters block
searchTab:SetScript("OnClick", function() SetTab("search") end)
levelTab:SetScript("OnClick", function() SetTab("leveling") end)
levelTab:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Leveling")
    GameTooltip:AddLine("Your professions and, for the open one, the recipes that give skill now.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end)
levelTab:SetScript("OnLeave", GameTooltip_Hide)
searchTab:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Search")
    GameTooltip:AddLine("Search the open profession by level.", 0.8, 0.8, 0.8, true)
    GameTooltip:Show()
end)
searchTab:SetScript("OnLeave", GameTooltip_Hide)
f:HookScript("OnShow", function() ApplyTabs() end)

----------------------------------------------------------------------
-- Size: drag the corner grip for the height, within the open tab's limits (see
-- ApplyHeight); each tab remembers its own. The width sets itself to fit the list.
----------------------------------------------------------------------
local ApplySize -- defined below
;(function() -- its own function: a function gets its own room under Lua's 200-locals limit
if f.SetResizable then f:SetResizable(true) end
SetBounds(MIN_W, MAX_H, MAX_W)
local grip = CreateFrame("Button", nil, f)
grip:SetSize(16, 16)
grip:SetPoint("BOTTOMRIGHT", -3, 3)
grip:SetFrameLevel((f:GetFrameLevel() or 1) + 40) -- above the Leveling view
grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
local function TabKey() return (db and db.tab == "leveling") and "leveling" or "search" end
grip:SetScript("OnMouseDown", function(_, button)
    if button ~= "LeftButton" or InCombatLockdown() then return end
    local lim = heightLimits[TabKey()]
    if lim then SetBounds(lim.minH, lim.maxH, lim.maxW) end
    sizing = true
    f:StartSizing("BOTTOM") -- height only: the width sets itself
end)
grip:SetScript("OnMouseUp", function()
    if not sizing then return end
    sizing = false
    f:StopMovingOrSizing()
    local lim = heightLimits[TabKey()]
    local w = lim and lim.maxW or MIN_W
    local h = f:GetHeight() or 0
    if lim then h = math.max(lim.minH, math.min(lim.maxH, h)) end
    h = math.floor(h + 0.5)
    f:SetSize(w, h)
    if db then
        db.heights = db.heights or {}
        db.heights[TabKey()] = h
    end
    if f:IsShown() then Dock() end -- back beside the Professions window at the new size
    Queue(0)
end)
grip:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:AddLine("Drag to change the height")
    GameTooltip:Show()
end)
grip:SetScript("OnLeave", GameTooltip_Hide)
f:HookScript("OnSizeChanged", function() if sizing then Queue(0.05) end end)
function ApplySize() -- assigns the local declared above
    if not db then return end
    -- settings from 1.3.0 test builds: the width now sets itself
    db.size, db.sizeLocked, db.width = nil, nil, nil
    db.lvlMakeFirst = nil -- the "Can make first" check box is gone: recipes you can make always come first
    db.cmpWidth = nil -- 1.3.3 test builds: the popup's width now fits its lines
    db.charsShown = nil -- the Legacy Points list no longer stays open: it starts closed
    db.charsOpen = nil -- and every character in it starts closed
end
end)() -- size block

----------------------------------------------------------------------
-- Events
----------------------------------------------------------------------
local tradeOpen = false -- a Professions window is open
local ev = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE",
    "TRADE_SKILL_DATA_SOURCE_CHANGED", "GET_ITEM_INFO_RECEIVED", "PLAYER_LEVEL_UP", "SKILL_LINES_CHANGED",
    "TRADE_SKILL_FAVORITES_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD" }) do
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
        ApplySize()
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
    elseif event == "PLAYER_ENTERING_WORLD" then
        LV.SaveChar() -- this character's professions, for the Characters list on every character
    elseif event == "PLAYER_LEVEL_UP" or event == "SKILL_LINES_CHANGED" then
        LV.SaveChar()
        wipe(cache) -- usable items change with level and new armor skills
        wipe(wearCache)
        if f:IsShown() then Queue() end
    elseif event == "BAG_UPDATE_DELAYED" then -- material counts changed
        if cmp:IsShown() and cmp.res then ShowCompare(cmp.res) end
        if lvl:IsShown() then Queue(1) end -- what you can make on the Leveling tab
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
        print("  |cffffd100/kps level|r  open the Leveling tab")
        return
    end
    if msg == "level" or msg == "leveling" then
        SetTab("leveling")
        SetOpen(true)
        return
    end
    if msg ~= "" then
        SetTab("search")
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
;(function() -- its own function: a function gets its own room under Lua's 200-locals limit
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
    slash = { "/kps  show or hide the search panel", "/kps <search>  search, for example /kps 17 or /kps 15-30 boots", "/kps level  open the Leveling tab", "/kps help  commands" },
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
end)() -- Koot's Addons block
