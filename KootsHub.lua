-- Koot's Addons hub: one minimap button and one Options entry shared by every Koot's addon.
-- Every Koot's addon ships this same file. The newest copy's code is used, whichever addon
-- loads first. The button, its menu and the Options pages are built once, at login, after
-- every addon has registered. It runs no timers: it only does work when it is clicked.

local HUB_VERSION = 3 -- 3: no "Drag: move button" tooltip line (dragging still works)
if KootsHub and (KootsHub.version or 0) >= HUB_VERSION then return end -- a same or newer copy is already here
local hub = KootsHub or { addons = {}, order = {} }
KootsHub = hub
hub.version = HUB_VERSION

local AUTHOR = "Kootenay Brown"
local GOLD = { 1, 0.82, 0.25 }
local BG = { 0.07, 0.09, 0.13 }
local DEFAULTS = { mmAngle = 225, mmHide = false }
local PANEL = { bgFile = "Interface\\Buttons\\WHITE8x8", edgeFile = "Interface\\Buttons\\WHITE8x8", edgeSize = 1 }

local Meta = (C_AddOns and C_AddOns.GetAddOnMetadata) or GetAddOnMetadata
local NumAddOns = (C_AddOns and C_AddOns.GetNumAddOns) or GetNumAddOns
local AddOnInfo = (C_AddOns and C_AddOns.GetAddOnInfo) or GetAddOnInfo
local IsLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
local EnableAddOnFn = (C_AddOns and C_AddOns.EnableAddOn) or EnableAddOn

local function Print(msg) print("|cffffd100Koot's Addons:|r " .. msg) end
local function Clean(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function Copy(t) local c = {} for k, v in pairs(t) do c[k] = v end return c end
local function Now() return (time and time()) or 0 end

----------------------------------------------------------------------
-- Registration
-- entry = { id, title, version, logo, notes, slash = {...}, onClick, note, onSettings,
--           getDB, seedGlobal, tooltip }
----------------------------------------------------------------------
function hub:Register(e)
    if type(e) ~= "table" or not e.id then return end
    if not self.addons[e.id] then self.order[#self.order + 1] = e.id end
    self.addons[e.id] = e
    if self.ready then self:LateAdd(e) end
end

function hub:Loaded() -- registered addons, sorted by title
    local list = {}
    for _, id in ipairs(self.order) do list[#list + 1] = self.addons[id] end
    table.sort(list, function(a, b) return Clean(a.title) < Clean(b.title) end)
    return list
end

function hub:DBs()
    local out = {}
    for _, id in ipairs(self.order) do
        local e = self.addons[id]
        local ok, db = pcall(e.getDB or function() end)
        if ok and type(db) == "table" then out[#out + 1] = db end
    end
    return out
end

----------------------------------------------------------------------
-- Shared settings (the minimap button's place and whether it shows): every addon keeps a
-- copy in its own saved settings, stamped with the time it changed. At login the newest copy wins, so a change made while an addon
-- was disabled reaches it the next time it loads.
----------------------------------------------------------------------
function hub:SyncGlobal()
    local best
    for _, db in ipairs(self:DBs()) do
        local g = db.kootsGlobal
        if type(g) == "table" and (not best or (g.t or 0) > (best.t or 0)) then best = g end
    end
    if not best then -- first time: start from what an addon already had (Target Finder's own button)
        best = { t = 0 }
        for _, id in ipairs(self.order) do
            local e = self.addons[id]
            if e.seedGlobal then
                local ok, s = pcall(e.seedGlobal)
                if ok and type(s) == "table" then
                    for k, v in pairs(s) do if best[k] == nil and v ~= nil then best[k] = v end end
                end
            end
        end
    end
    self.global = Copy(best)
    for k, v in pairs(DEFAULTS) do if self.global[k] == nil then self.global[k] = v end end
    for _, db in ipairs(self:DBs()) do db.kootsGlobal = Copy(self.global) end
end

function hub:Global(key)
    local v = self.global and self.global[key]
    if v == nil then v = DEFAULTS[key] end
    return v
end

function hub:SetGlobal(key, value)
    if not self.global then self:SyncGlobal() end
    self.global[key] = value
    self.global.t = Now()
    for _, db in ipairs(self:DBs()) do db.kootsGlobal = Copy(self.global) end
    self:ApplyGlobal()
end

function hub:ApplyGlobal()
    if self.button then self:PlaceButton() self.button:SetShown(not self:Global("mmHide")) end
    if self.RefreshOptions then self:RefreshOptions() end
end

function hub:SetMinimapShown(show)
    self:SetGlobal("mmHide", not show)
end

----------------------------------------------------------------------
-- Installed Koot's addons, loaded or not (for the menu and the Options page)
----------------------------------------------------------------------
function hub:Installed()
    local list = {}
    if not NumAddOns or not AddOnInfo then return list end
    local me = UnitName and UnitName("player")
    for i = 1, NumAddOns() do
        local name, title = AddOnInfo(i)
        local okA, author = pcall(Meta, name, "Author")
        if name and okA and author == AUTHOR then
            local loaded = IsLoaded and IsLoaded(name) and true or false
            local enabled = loaded
            if not loaded then
                local state
                if C_AddOns and C_AddOns.GetAddOnEnableState then
                    local ok, s = pcall(C_AddOns.GetAddOnEnableState, name, me)
                    if ok then state = s end
                elseif GetAddOnEnableState then
                    local ok, s = pcall(GetAddOnEnableState, me, name)
                    if ok then state = s end
                end
                enabled = (tonumber(state) or 0) > 0
            end
            local okV, ver = pcall(Meta, name, "Version")
            list[#list + 1] = { name = name, title = Clean(title or name), loaded = loaded, enabled = enabled, version = okV and ver or nil }
        end
    end
    table.sort(list, function(a, b) return a.title < b.title end)
    return list
end

function hub:EnableAndReload(name)
    if InCombatLockdown and InCombatLockdown() then Print("can't reload during combat.") return end
    if EnableAddOnFn then pcall(EnableAddOnFn, name) end
    if ReloadUI then ReloadUI() end
end

----------------------------------------------------------------------
-- Opening an addon and its settings
----------------------------------------------------------------------
function hub:Open(e)
    if type(e) == "string" then e = self.addons[e] end
    if not e then return end
    if e.onClick then e.onClick() elseif e.note then Print(e.note) end
end

function hub:OpenSettings(e)
    if type(e) == "string" then e = self.addons[e] end
    if e and e.onSettings then e.onSettings() else self:OpenOptions(e) end
end

function hub:OpenOptions(e)
    if type(e) == "string" then e = self.addons[e] end
    if InCombatLockdown and InCombatLockdown() then Print("Options can't open during combat.") return end
    if not self.ready then self:Init() end
    local cat = (e and self.subcats and self.subcats[e.id]) or self.category
    if Settings and Settings.OpenToCategory and cat then
        local id = (type(cat) == "table" and (cat.GetID and cat:GetID() or cat.ID)) or cat
        Settings.OpenToCategory(id)
    elseif InterfaceOptionsFrame_OpenToCategory and cat then
        InterfaceOptionsFrame_OpenToCategory(cat)
        InterfaceOptionsFrame_OpenToCategory(cat) -- the old panel needs two calls to land on the page
    end
end

----------------------------------------------------------------------
-- Minimap button
----------------------------------------------------------------------
function hub:Logo()
    for _, e in ipairs(self:Loaded()) do if e.logo then return e.logo end end
    return "Interface\\Icons\\INV_Misc_Spyglass_02"
end

function hub:PlaceButton()
    local b = self.button; if not b or not Minimap then return end
    local a = math.rad(self:Global("mmAngle") or 225)
    local r = Minimap:GetWidth() / 2 + 5
    b:ClearAllPoints()
    b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

function hub:BuildButton()
    if self.button or not Minimap then return end
    local b = CreateFrame("Button", "KootsHubMinimapButton", Minimap)
    self.button = b
    b:SetSize(31, 31)
    b:SetFrameStrata("MEDIUM")
    b:SetFrameLevel(8)
    b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
    local border = b:CreateTexture(nil, "OVERLAY")
    border:SetSize(53, 53)
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetPoint("TOPLEFT")
    local bg = b:CreateTexture(nil, "BACKGROUND")
    bg:SetSize(20, 20)
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetPoint("TOPLEFT", 7, -5)
    local icon = b:CreateTexture(nil, "ARTWORK")
    icon:SetSize(17, 17)
    icon:SetTexture(self:Logo())
    icon:SetPoint("TOPLEFT", 7, -6)
    b.icon = icon

    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:RegisterForDrag("LeftButton")
    b:SetScript("OnDragStart", function(btn)
        if hub.menu then hub.menu:Hide() end
        btn:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local s = Minimap:GetEffectiveScale()
            hub.global.mmAngle = math.deg((math.atan2 or math.atan)(cy / s - my, cx / s - mx))
            hub:PlaceButton()
        end)
    end)
    b:SetScript("OnDragStop", function(btn)
        btn:SetScript("OnUpdate", nil)
        hub:SetGlobal("mmAngle", hub.global.mmAngle) -- saved once, when the drag ends
    end)
    b:SetScript("OnClick", function(btn, mouse)
        if mouse == "RightButton" then
            if hub.menu then hub.menu:Hide() end
            hub:OpenOptions()
        else
            hub:ToggleMenu(btn)
        end
    end)
    b:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_LEFT")
        GameTooltip:AddLine("Koot's Addons")
        for _, e in ipairs(hub:Loaded()) do
            GameTooltip:AddLine(Clean(e.title) .. "  |cff6ba8dbv" .. tostring(e.version or "?") .. "|r", 1, 1, 1)
            if e.tooltip then pcall(e.tooltip, GameTooltip) end
        end
        GameTooltip:AddLine("Left-click: menu   Right-click: options", 0.8, 0.8, 0.8)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self:PlaceButton()
    b:SetShown(not self:Global("mmHide"))
end

----------------------------------------------------------------------
-- The menu: every loaded Koot's addon, then any installed but disabled ones
----------------------------------------------------------------------
local ROW_H, MENU_W = 20, 230

function hub:MenuRow(i)
    local m = self.menu
    local row = m.rows[i]
    if row then return row end
    row = CreateFrame("Button", nil, m)
    row:SetHeight(ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", 6, 0)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.text:SetPoint("RIGHT", -6, 0)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnClick", function(r, mouse)
        m:Hide()
        if r.action then r.action(mouse) end
    end)
    row:SetScript("OnEnter", function(r)
        if not r.tip then return end
        GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
        for n, line in ipairs(r.tip) do
            if n == 1 then GameTooltip:AddLine(line) else GameTooltip:AddLine(line, 0.8, 0.8, 0.8, true) end
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    m.rows[i] = row
    return row
end

function hub:BuildMenu()
    if self.menu then return end
    local m = CreateFrame("Frame", "KootsHubMenu", UIParent, "BackdropTemplate")
    self.menu = m
    m:SetFrameStrata("DIALOG")
    m:SetClampedToScreen(true)
    m:SetWidth(MENU_W)
    m:SetBackdrop(PANEL)
    m:SetBackdropColor(BG[1], BG[2], BG[3], 0.97)
    m:SetBackdropBorderColor(GOLD[1], GOLD[2], GOLD[3], 0.9)
    m:EnableMouse(true)
    m:Hide()
    m.rows = {}
    m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    m.title:SetPoint("TOPLEFT", 10, -8)
    m.title:SetText("Koot's Addons")
    if UISpecialFrames then table.insert(UISpecialFrames, "KootsHubMenu") end -- Escape closes it
    -- closes once the mouse has been away from it and the button for a moment
    m:SetScript("OnUpdate", function(f, elapsed)
        local over = (f.IsMouseOver and f:IsMouseOver()) or (f.anchor and f.anchor.IsMouseOver and f.anchor:IsMouseOver())
        if over then f.away = 0 else
            f.away = (f.away or 0) + elapsed
            if f.away > 1.5 then f:Hide() end
        end
    end)
end

function hub:FillMenu()
    local m = self.menu
    local n = 0
    local function Add(text, icon, tip, action, grey)
        n = n + 1
        local row = self:MenuRow(n)
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 2, -26 - (n - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", -2, -26 - (n - 1) * ROW_H)
        row.icon:SetTexture(icon)
        row.icon:SetDesaturated(grey and true or false)
        row.text:SetText(text)
        if grey then row.text:SetTextColor(0.55, 0.55, 0.55) else row.text:SetTextColor(1, 1, 1) end
        row.tip, row.action = tip, action
        row:Show()
    end
    local loaded = {}
    for _, e in ipairs(self:Loaded()) do
        loaded[e.id] = true
        local tip = { Clean(e.title) .. " v" .. tostring(e.version or "?") }
        if e.onClick then tip[#tip + 1] = "Left-click: open" elseif e.note then tip[#tip + 1] = e.note end
        tip[#tip + 1] = "Right-click: settings"
        Add(Clean(e.title) .. "  |cff6ba8dbv" .. tostring(e.version or "?") .. "|r", e.icon or e.logo or self:Logo(), tip, function(mouse)
            if mouse == "RightButton" then hub:OpenSettings(e) else hub:Open(e) end
        end)
    end
    for _, a in ipairs(self:Installed()) do
        if not loaded[a.name] and not a.loaded then
            local why = a.enabled and "loads after /reload" or "disabled"
            Add(a.title .. " (" .. why .. ")", "Interface\\Icons\\INV_Misc_QuestionMark",
                { a.title, a.enabled and "Turned on. Type /reload to load it." or "Turned off in your AddOns list. Click to enable it in Options." },
                function() hub:OpenOptions() end, true)
        end
    end
    Add("Options", "Interface\\Buttons\\UI-OptionsButton", { "Koot's Addons options", "Shared settings and every addon's page." }, function() hub:OpenOptions() end)
    for i = n + 1, #m.rows do m.rows[i]:Hide() end
    m:SetHeight(34 + n * ROW_H)
end

function hub:ToggleMenu(anchor)
    self:BuildMenu()
    local m = self.menu
    if m:IsShown() then m:Hide() return end
    self:FillMenu()
    m.anchor, m.away = anchor, 0
    m:ClearAllPoints()
    m:SetPoint("TOPRIGHT", anchor, "BOTTOMLEFT", 6, 6)
    m:Show()
end

----------------------------------------------------------------------
-- Options: "Koot's Addons" with the shared settings, and a page for each addon
----------------------------------------------------------------------
local function Text(parent, font, x, y, text)
    local fs = parent:CreateFontString(nil, "ARTWORK", font)
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetJustifyH("LEFT")
    fs:SetText(text or "")
    return fs
end

local function Check(parent, x, y, label, onClick)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(26, 26)
    cb:SetPoint("TOPLEFT", x, y)
    local fs = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    fs:SetText(label)
    cb.label = fs
    cb:SetScript("OnClick", onClick)
    return cb
end

local function PanelButton(parent, label, w)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w or 150, 22)
    b:SetText(label)
    return b
end

function hub:BuildMainPage()
    local p = CreateFrame("Frame")
    p.name = "Koot's Addons"
    Text(p, "GameFontNormalLarge", 16, -16, "Koot's Addons")
    Text(p, "GameFontHighlightSmall", 16, -40, "The shared minimap button and your Koot's addons. Each addon has its own page below this one.")

    p.mm = Check(p, 14, -72, "Show the Koot's minimap button", function(cb) hub:SetMinimapShown(cb:GetChecked()) end)

    Text(p, "GameFontNormal", 16, -112, "Installed Koot's addons")
    p.list = {}
    p:SetScript("OnShow", function() hub:RefreshOptions() end)
    return p
end

function hub:FillInstalled()
    local p = self.mainPage; if not p then return end
    local y = -134
    local n = 0
    for _, a in ipairs(self:Installed()) do
        n = n + 1
        local row = p.list[n]
        if not row then
            row = CreateFrame("Frame", nil, p)
            row:SetSize(560, 24)
            row.text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            row.text:SetPoint("LEFT", 2, 0)
            row.state = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
            row.state:SetPoint("LEFT", 260, 0)
            row.btn = PanelButton(row, "Enable and reload", 150)
            row.btn:SetPoint("LEFT", 400, 0)
            p.list[n] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 16, y)
        row.text:SetText(a.title)
        if a.loaded then
            row.state:SetText("|cff7fdc7fLoaded|r  v" .. tostring(a.version or "?"))
            row.btn:Hide()
        elseif a.enabled then
            row.state:SetText("|cffffd100On: loads after /reload|r")
            row.btn:SetText("Reload now")
            row.btn:SetScript("OnClick", function() if ReloadUI then ReloadUI() end end)
            row.btn:Show()
        else
            row.state:SetText("|cff999999Disabled|r")
            row.btn:SetText("Enable and reload")
            local name = a.name
            row.btn:SetScript("OnClick", function() hub:EnableAndReload(name) end)
            row.btn:Show()
        end
        row:Show()
        y = y - 26
    end
    for i = n + 1, #p.list do p.list[i]:Hide() end
end

function hub:BuildAddonPage(e)
    local p = CreateFrame("Frame")
    p.name = Clean(e.title)
    Text(p, "GameFontNormalLarge", 16, -16, Clean(e.title))
    Text(p, "GameFontHighlightSmall", 16, -40, "Version " .. tostring(e.version or "?") .. " by " .. AUTHOR)
    local y = -64
    if e.notes then
        local fs = Text(p, "GameFontHighlight", 16, y, e.notes)
        fs:SetWidth(560)
        y = y - 40
    end
    if e.slash and #e.slash > 0 then
        Text(p, "GameFontNormal", 16, y, "Slash commands")
        y = y - 20
        for _, line in ipairs(e.slash) do
            Text(p, "GameFontHighlightSmall", 24, y, line)
            y = y - 16
        end
        y = y - 10
    end
    if e.note then
        local fs = Text(p, "GameFontDisableSmall", 16, y, e.note)
        fs:SetWidth(560)
        y = y - 24
    end
    if e.onSettings then
        local b = PanelButton(p, "Open settings", 150)
        b:SetPoint("TOPLEFT", 16, y)
        b:SetScript("OnClick", function()
            if SettingsPanel and SettingsPanel.Close then pcall(SettingsPanel.Close, SettingsPanel) elseif HideUIPanel and SettingsPanel then HideUIPanel(SettingsPanel) end
            e.onSettings()
        end)
    end
    return p
end

function hub:RefreshOptions()
    local p = self.mainPage; if not p then return end
    p.mm:SetChecked(not self:Global("mmHide"))
    self:FillInstalled()
end

function hub:AddSubPage(e)
    if not self.category or (self.subcats and self.subcats[e.id]) then return end
    self.subcats = self.subcats or {}
    local page = self:BuildAddonPage(e)
    if Settings and Settings.RegisterCanvasLayoutSubcategory then
        local ok, sub = pcall(Settings.RegisterCanvasLayoutSubcategory, self.category, page, page.name)
        if ok and sub then self.subcats[e.id] = sub end
    elseif InterfaceOptions_AddCategory then
        page.parent = "Koot's Addons"
        InterfaceOptions_AddCategory(page)
        self.subcats[e.id] = page
    end
end

function hub:BuildOptions()
    if self.category then return end
    local main = self:BuildMainPage()
    self.mainPage = main
    if Settings and Settings.RegisterCanvasLayoutCategory then
        self.category = Settings.RegisterCanvasLayoutCategory(main, main.name)
        for _, e in ipairs(self:Loaded()) do self:AddSubPage(e) end
        Settings.RegisterAddOnCategory(self.category)
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(main)
        self.category = main
        for _, e in ipairs(self:Loaded()) do self:AddSubPage(e) end
    end
    self:RefreshOptions()
end

----------------------------------------------------------------------
-- Start up, once, at login (every addon has registered and loaded its settings by then)
----------------------------------------------------------------------
function hub:Init()
    if self.ready then return end
    self.ready = true
    self:SyncGlobal()
    self:BuildButton()
    self:BuildOptions()
    self:ApplyGlobal()
end

-- an addon that loads after login (rare): give it the shared settings and a page
function hub:LateAdd(e)
    local ok, db = pcall(e.getDB or function() end)
    if ok and type(db) == "table" then db.kootsGlobal = Copy(self.global) end
    self:AddSubPage(e)
    if self.button and self.button.icon then self.button.icon:SetTexture(self:Logo()) end
end

function hub:OnEvent(event)
    if event == "PLAYER_LOGIN" then self:Init() end
end

if not hub.events then
    hub.events = CreateFrame("Frame")
    hub.events:RegisterEvent("PLAYER_LOGIN")
    hub.events:SetScript("OnEvent", function(_, event, ...) KootsHub:OnEvent(event, ...) end) -- always the newest copy's code
end

SLASH_KOOTSHUB1 = "/koots"
SlashCmdList.KOOTSHUB = function() KootsHub:OpenOptions() end
