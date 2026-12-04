-- A minimal WoW: Forever client: just enough to load the addon and drive it
-- from tests/test.py. Not the real client: anything here still needs
-- checking in game. Grow it as the addon uses more of the game, keeping each
-- piece as small as the tests need, and say in a comment what it stands in
-- for and any game quirk it copies.
local stub = {}
_G.__stub = stub

stub.metadata = {}       -- addon name -> { Version = ... } (C_AddOns.GetAddOnMetadata)
stub.items = {}          -- "item:<id>" -> { sellPrice = n, cached = bool, name = s }
stub.loadCallbacks = {}  -- "item:<id>" -> { fn, ... }
stub.timers = {}
stub.errors = {}         -- every error reported to geterrorhandler()
local eventFrames = {}

-- Frames and font strings ---------------------------------------------------
local FrameMethods = {}
FrameMethods.__index = FrameMethods
local FontMethods = {}
FontMethods.__index = FontMethods

function CreateFrame(_, name, parent, template)
    local f = setmetatable({ __shown = true, __parent = parent, __events = {}, __scripts = {}, __template = template },
        FrameMethods)
    if name then _G[name] = f end
    eventFrames[#eventFrames + 1] = f
    if parent then
        parent.__children = parent.__children or {}
        table.insert(parent.__children, f)
    end
    if template == "UIPanelScrollFrameTemplate" then
        -- The bar is a slider: the mouse wheel moves it, within its range,
        -- and it scrolls the frame. Its range is only what was last set
        -- (the game's template sets it when the scroll range changes).
        local bar = CreateFrame("Slider", nil, f)
        bar.__min, bar.__max, bar.__value = 0, 0, 0
        function bar:SetMinMaxValues(lo, hi) self.__min, self.__max = lo, hi end
        function bar:GetValue() return self.__value end
        function bar:SetValue(v)
            self.__value = math.max(self.__min, math.min(v, self.__max))
            f:SetVerticalScroll(self.__value)
        end
        function f:MouseWheel(delta) bar:SetValue(bar:GetValue() - delta * 20) end
        f.ScrollBar = bar
    end
    -- The window template's close button, which closes through HideUIPanel.
    if template == "ButtonFrameTemplate" then
        f.CloseButton = CreateFrame("Button", nil, f)
        f.CloseButton:SetScript("OnClick", function(self) HideUIPanel(self:GetParent()) end)
    end
    return f
end
-- Windows Escape closes: the game hides each one listed (CloseSpecialWindows).
UISpecialFrames = {}
function stub.PressEscape()
    for _, name in ipairs(UISpecialFrames) do
        local f = _G[name]
        if f and f:IsShown() then f:Hide() end
    end
end
-- The frame under the mouse: tests set stub.mouseFocus.
function GetMouseFoci() return { stub.mouseFocus } end
-- Like the modern client: HideUIPanel does nothing in combat.
function HideUIPanel(f)
    if not stub.inCombat then f:Hide() end
end
function FrameMethods:GetParent() return self.__parent end
-- Like the game, OnShow runs for a frame when it becomes visible, and for
-- each shown child that becomes visible with it.
local function FireShow(f)
    if f.__scripts.OnShow then f.__scripts.OnShow(f) end
    for _, child in ipairs(f.__children or {}) do
        if child.__shown then FireShow(child) end
    end
end
function FrameMethods:Show()
    local was = self:IsVisible()
    self.__shown = true
    if not was and self:IsVisible() then FireShow(self) end
end
-- OnHide likewise: for the frame, and for each shown child hidden with it.
local function FireHide(f)
    if f.__scripts.OnHide then f.__scripts.OnHide(f) end
    for _, child in ipairs(f.__children or {}) do
        if child.__shown then FireHide(child) end
    end
end
function FrameMethods:Hide()
    local was = self:IsVisible()
    self.__shown = false
    if was then FireHide(self) end
end
function FrameMethods:SetShown(s) self.__shown = not not s end
function FrameMethods:IsShown() return self.__shown end
function FrameMethods:IsVisible()
    if not self.__shown then return false end
    if self.__parent and self.__parent.IsVisible then return self.__parent:IsVisible() end
    return true
end
function FrameMethods:RegisterEvent(e) self.__events[e] = true end
function FrameMethods:RegisterUnitEvent(e) self.__events[e] = true end
function FrameMethods:UnregisterEvent(e) self.__events[e] = nil end
function FrameMethods:UnregisterAllEvents() self.__events = {} end
function FrameMethods:SetScript(k, fn) self.__scripts[k] = fn end
function FrameMethods:GetScript(k) return self.__scripts[k] end
function FrameMethods:SetAllPoints(r) self.__allPoints = r end
function FrameMethods:EnableMouse(e) self.__mouse = e end
function FrameMethods:SetSize(w, h) self.__w, self.__h = w, h end
function FrameMethods:SetWidth(w) self.__w = w end
function FrameMethods:SetHeight(h) self.__h = h end
function FrameMethods:GetHeight() return self.__h or 0 end
-- __point is the first point set since ClearAllPoints.
function FrameMethods:SetPoint(point, ...)
    if self.__point == nil then self.__point = { point, ... } end
    -- Every point by name, for regions anchored on two sides.
    self.__points = self.__points or {}
    self.__points[point] = { point, ... }
end
function FrameMethods:ClearAllPoints() self.__point = nil; self.__points = nil end
function FrameMethods:SetText(t) self.__text = t end
function FrameMethods:HookScript(event, fn)
    local before = self.__scripts[event]
    self.__scripts[event] = function(...)
        if before then before(...) end
        fn(...)
    end
end
function FrameMethods:ClearFocus() self.__focused = false end
-- Dropdown menus (the game's menu system): the generator is kept, and
-- stub.Menu(dropdown) builds it into a list of { text, checked(), toggle() }.
FILTER = "Filter"
function FrameMethods:SetupMenu(generator) self.__menu = generator end
function FrameMethods:SetIsDefaultCallback(fn) self.__isDefault = fn end
function FrameMethods:SetDefaultCallback(fn) self.__default = fn end
-- Menu.ModifyMenu: another addon's (or our) callbacks for a menu's tag,
-- run after its generator, as Blizzard_Menu does. How an addon adds to the
-- game's own menus.
local menuModifiers = {}
Menu = {
    ModifyMenu = function(tag, fn)
        menuModifiers[tag] = menuModifiers[tag] or {}
        table.insert(menuModifiers[tag], fn)
    end,
}
-- A menu description as a generator fills it: its elements in order, each
-- { text, enabled, ... }, a divider as { divider = true }.
local function MenuDescription()
    local root = { items = {} }
    local function Add(item)
        item.enabled = true
        function item:SetEnabled(enabled) self.enabled = enabled end
        table.insert(root.items, item)
        return item
    end
    function root:SetTag(tag) self.tag = tag end
    function root:CreateButton(text, fn) return Add({ text = text, fn = fn }) end
    function root:CreateCheckbox(text, isSelected, setSelected)
        return Add({ text = text, checked = isSelected, toggle = setSelected })
    end
    function root:CreateRadio(text, isSelected, setSelected, data)
        return Add({ text = text, radio = true,
            checked = function() return isSelected(data) end, toggle = function() setSelected(data) end })
    end
    function root:CreateTitle(text) return Add({ text = text, title = true }) end
    function root:CreateDivider() return Add({ divider = true }) end
    return root
end
-- MenuUtil.CreateContextMenu keeps its generator in stub.menu (for
-- stub.Menu), and builds it at once, as the game does: the generator, then
-- the callbacks for its tag. The built description is stub.contextMenu.
MenuUtil = {
    CreateContextMenu = function(owner, generator)
        local menu = CreateFrame("Frame")
        menu.owner, menu.generator = owner, generator
        menu.__point = { "CURSOR" }
        stub.menu = menu
        local root = MenuDescription()
        generator(owner, root)
        for _, fn in ipairs(root.tag and menuModifiers[root.tag] or {}) do
            fn(owner, root, nil)
        end
        stub.contextMenu = root
        return menu
    end,
}
-- The last context menu's element with this text, or nil (its fn clicks it).
function stub.MenuItem(text)
    for _, item in ipairs(stub.contextMenu and stub.contextMenu.items or {}) do
        if item.text == text then return item end
    end
end
-- The last context menu's elements as text: "-" a divider, (text) grayed out.
function stub.MenuTexts()
    local out = {}
    for _, item in ipairs(stub.contextMenu and stub.contextMenu.items or {}) do
        out[#out + 1] = item.divider and "-" or (item.enabled and item.text or "(" .. item.text .. ")")
    end
    return out
end
function stub.Menu(dropdown)
    local root = MenuDescription()
    local generator = dropdown and dropdown.__menu or stub.menu.generator
    generator(dropdown, root)
    -- Dividers left out, as before: tests count and index the real items.
    local items = {}
    for _, item in ipairs(root.items) do
        if not item.divider then items[#items + 1] = item end
    end
    return items
end
-- Typing into an edit box: its text changes and OnTextChanged fires.
function FrameMethods:Type(text)
    self.__text = text
    if self.__scripts.OnTextChanged then self.__scripts.OnTextChanged(self, true) end
end
function FrameMethods:GetText() return self.__text end
function FrameMethods:SetEnabled(e) self.__enabled = not not e end
function FrameMethods:IsEnabled() return self.__enabled ~= false end
function FrameMethods:SetTitle(t) self.__title = t end
function FrameMethods:SetMultiLine(m) self.__multiLine = m end
function FrameMethods:SetFontObject() end
function FrameMethods:GetFont() return "Fonts\\ARIALN.TTF", 14, "" end
function FrameMethods:SetParent(parent) self.__parent = parent end
function FrameMethods:SetAutoFocus(f) end
function FrameMethods:SetNumeric(n) self.__numeric = n end
function FrameMethods:SetJustifyH(j) self.__justifyH = j end
function FrameMethods:SetTextInsets(l, r, t, b) self.__insets = { l, r, t, b } end
function FrameMethods:SetMaxLetters(n) self.__maxLetters = n end
function FrameMethods:SetFocus() self.__focused = true end
function FrameMethods:HighlightText() self.__highlighted = true end
function FrameMethods:SetMovable(m) self.__movable = m end
function FrameMethods:SetClampedToScreen() end
function FrameMethods:RegisterForDrag(...) self.__drag = { ... } end
function FrameMethods:SetUserPlaced(u) self.__userPlaced = u end
-- Dragging: StartMoving, then the stub moves the frame to stub.dragTo = { left, top }.
function FrameMethods:StartMoving() self.__moving = true end
-- Like the game, a moved frame is left anchored by its center.
function FrameMethods:StopMovingOrSizing()
    self.__moving = false
    if stub.dragTo then self.__left, self.__top = stub.dragTo[1], stub.dragTo[2] end
    self.__point = { "CENTER", UIParent, "BOTTOMLEFT", self.__left or 0, self.__top or 0 }
end
function FrameMethods:GetLeft() return self.__left or 10 end
function FrameMethods:GetTop() return self.__top end
function FrameMethods:GetBottom() return self.__bottom or 20 end
function FrameMethods:GetWidth() return self.__w or 100 end
function FrameMethods:GetEffectiveScale() return 1 end
function FrameMethods:GetCenter() return self.__centerX, self.__centerY end
function FrameMethods:SetFrameStrata(s) self.__strata = s end
function FrameMethods:GetFrameStrata()
    if self.__strata then return self.__strata end
    return self.__parent and self.__parent.GetFrameStrata and self.__parent:GetFrameStrata() or "MEDIUM"
end
-- Brought to the front of its strata: above every other frame's level.
stub.topLevel = 100
function FrameMethods:Raise() stub.topLevel = stub.topLevel + 10; self.__level = stub.topLevel; self.__raised = (self.__raised or 0) + 1 end
function FrameMethods:SetToplevel(t) self.__toplevel = t end
-- Over everything, unless a test says otherwise (__mouseOver = false).
function FrameMethods:IsMouseOver() return self.__mouseOver ~= false end
function FrameMethods:SetAlpha(a) self.__alpha = a end
function FrameMethods:GetAlpha() return self.__alpha or 1 end
function FrameMethods:SetScrollChild(child) self.__scrollChild = child end
function FrameMethods:GetScrollChild() return self.__scrollChild end
function FrameMethods:SetVerticalScroll(v) self.__scroll = v end
function FrameMethods:GetVerticalScroll() return self.__scroll or 0 end
function FrameMethods:RegisterForClicks(...) self.__clicks = { ... } end
function FrameMethods:SetHighlightTexture() end
function FrameMethods:SetMotionScriptsWhileDisabled() end
function FrameMethods:SetNormalTexture(t) self.__normal = t end
function FrameMethods:SetPushedTexture(t) self.__pushed = t end
function FrameMethods:SetCheckedTexture() end
function FrameMethods:SetChecked(c) self.__checked = not not c end
function FrameMethods:GetChecked() return self.__checked end
function FrameMethods:GetTextWidth() return #(self.__text or "") * 6 end
function DynamicResizeButton_Resize(button) button:SetWidth(button:GetTextWidth() + 40) end
function FrameMethods:LockHighlight() self.__lit = true end
function FrameMethods:UnlockHighlight() self.__lit = false end
function FrameMethods:SetAttribute(k, v) self.__attrs = self.__attrs or {}; self.__attrs[k] = v end
function FrameMethods:GetAttribute(k) return self.__attrs and self.__attrs[k] end
function stub.Drag(f, left, top)
    stub.dragTo = { left, top }
    f.__scripts.OnDragStart(f)
    f.__scripts.OnDragStop(f)
    stub.dragTo = nil
end
function FrameMethods:Click(...)
    if not self:IsEnabled() then return end
    if self.__scripts.PreClick then self.__scripts.PreClick(self, ...) end
    if self.__scripts.OnClick then self.__scripts.OnClick(self, ...) end
    if self.__scripts.PostClick then self.__scripts.PostClick(self, ...) end
end
function FrameMethods:SetFrameLevel(l) self.__level = l end
function FrameMethods:GetFrameLevel() return self.__level or 1 end
-- Status bars: the value is kept within the range, as in game.
function FrameMethods:SetStatusBarTexture(t) self.__barTexture = t end
function FrameMethods:SetStatusBarColor(r, g, b) self.__barColor = { r, g, b } end
function FrameMethods:SetMinMaxValues(lo, hi) self.__min, self.__max = lo, hi end
function FrameMethods:GetMinMaxValues() return self.__min or 0, self.__max or 1 end
function FrameMethods:SetValue(v)
    local lo, hi = self:GetMinMaxValues()
    self.__value = math.max(lo, math.min(v, hi))
end
function FrameMethods:GetValue() return self.__value or 0 end
function FrameMethods:CreateTexture()
    local t = setmetatable({ __shown = true, __parent = self, __text = "" }, FontMethods)
    t.SetColorTexture = function(tex, ...) tex.__color = { ... } end
    t.SetHeight = function(tex, h) tex.__h = h end
    t.SetSize = function(tex, w, h) tex.__w, tex.__h = w, h end
    t.GetHeight = function(tex) return tex.__h or 0 end
    t.SetTexture = function(tex, path) tex.__texture = path end
    t.SetBlendMode = function(tex, mode) tex.__blend = mode end
    t.SetSnapToPixelGrid = function(tex, snap) tex.__snap = snap end
    t.SetTexelSnappingBias = function(tex, bias) tex.__texelBias = bias end
    t.SetVertexColor = function(tex, ...) tex.__vertexColor = { ... } end
    t.SetTexCoord = function(tex, ...) tex.__texCoord = { ... } end
    t.SetAtlas = function(tex, atlas) tex.__atlas = atlas end
    t.SetAlpha = function(tex, a) tex.__alpha = a end
    return t
end
-- Lines (CreateLine): a texture with two end points.
function FrameMethods:CreateLine()
    local l = self:CreateTexture()
    l.SetThickness = function(line, t) line.__thickness = t end
    l.SetSnapToPixelGrid = function(line, snap) line.__snap = snap end
    l.SetTexelSnappingBias = function(line, bias) line.__snapBias = bias end
    l.SetStartPoint = function(line, ...) line.__start = { ... } end
    l.SetEndPoint = function(line, ...) line.__end = { ... } end
    return l
end
function FrameMethods:CreateFontString()
    return setmetatable({ __shown = true, __parent = self, __text = "" }, FontMethods)
end

function FontMethods:SetText(t) self.__text = t or "" end
function FontMethods:GetText() return self.__text end
function FontMethods:SetJustifyH() end
function FontMethods:SetFontObject() end
-- The small fonts the addon uses are 10 point.
function FontMethods:GetFont() return "Fonts\\FRIZQT__.TTF", 10, "" end
function FontMethods:SetTextColor(r, g, b) self.__color = { r, g, b } end
function FontMethods:SetWordWrap() end
function FontMethods:SetAllPoints(target) self.__point = { "ALL", target } end
function FontMethods:SetDesaturated(d) self.__desaturated = d end
function FontMethods:SetWidth(w) self.__w = w end
function FontMethods:GetWidth() return self.__w or 0 end
function FontMethods:GetLeft() return self.__left or 20 end
function FontMethods:GetRight() return self:GetLeft() + self:GetWidth() end
-- Roughly 5 per character, color codes left out; an inline texture is as
-- wide as it's drawn (|Tpath:height:width|t; 0 means the font's height, 12).
local function TextureWidth(spec)
    local height, width = spec:match("^[^:]*:?(%d*):?(%d*)")
    height, width = tonumber(height) or 0, tonumber(width) or 0
    if width == 0 then width = height end
    return width == 0 and 12 or width
end
function stub.TextWidth(text)
    local textures = 0
    local plain = (text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T(.-)|t", function(spec)
        textures = textures + TextureWidth(spec)
        return ""
    end)
    return #plain * 5 + textures
end
function FontMethods:GetStringWidth() return stub.TextWidth(self.__text) end
function FontMethods:GetUnboundedStringWidth() return stub.TextWidth(self.__text) end
function FontMethods:GetStringHeight() return 12 end
function FontMethods:ClearAllPoints() self.__point = nil; self.__points = nil end
function FontMethods:SetShown(s) self.__shown = not not s end
-- __point is the last point set; __points every point by name.
function FontMethods:SetPoint(point, ...)
    self.__point = { point, ... }
    self.__points = self.__points or {}
    self.__points[point] = { point, ... }
end
function FontMethods:Show() self.__shown = true end
function FontMethods:Hide() self.__shown = false end
function FontMethods:IsShown() return self.__shown end
function FontMethods:IsVisible() return self.__shown and self.__parent:IsVisible() end

function stub.Fire(event, ...)
    for _, f in ipairs(eventFrames) do
        if f.__events[event] and f.__scripts.OnEvent then f.__scripts.OnEvent(f, event, ...) end
    end
end

-- Timers run in time order as time advances. RunTimers advances one second.
stub.now = 0
function stub.Advance(seconds)
    local target = stub.now + seconds
    while true do
        local best, bestIndex
        for i, t in ipairs(stub.timers) do
            if t.at <= target and (best == nil or t.at < best.at) then best, bestIndex = t, i end
        end
        if best == nil then break end
        table.remove(stub.timers, bestIndex)
        stub.now = best.at
        best.fn()
    end
    stub.now = target
end
function stub.RunTimers() stub.Advance(1) end
-- Frames drawn as time passes: each step (an eighth of a second unless said,
-- a step binary fractions hold exactly, so times land on whole seconds)
-- advances the clock and runs OnUpdate for every visible frame, as the game
-- does each frame.
function stub.Tick(seconds, step)
    step = step or 0.125
    local done = 0
    while done < seconds - 1e-9 do
        local dt = math.min(step, seconds - done)
        stub.Advance(dt)
        done = done + dt
        for _, f in ipairs(eventFrames) do
            if f.__scripts.OnUpdate and f:IsVisible() then f.__scripts.OnUpdate(f, dt) end
        end
    end
end

-- Tooltip -------------------------------------------------------------------
GameTooltip = { lines = {}, shown = false }
function GameTooltip:SetOwner(owner, anchor) self.owner = owner; self.anchor = anchor; self.point = nil; self.lines = {} end
function GameTooltip:ClearAllPoints() self.point = nil end
stub.cursorX = 0
function GetCursorPosition() return stub.cursorX, stub.cursorY or 0 end
function GameTooltip:SetPoint(...) self.point = { ... } end
function GameTooltip:SetText(t) self.lines = { { left = t } } end
function GameTooltip:AddLine(t) self.lines[#self.lines + 1] = { left = t } end
function GameTooltip:AddDoubleLine(l, r) self.lines[#self.lines + 1] = { left = l, right = r } end
function GameTooltip:Show() self.shown = true end
function GameTooltip:Hide() self.shown = false; self.owner = nil end
function GameTooltip:IsOwned(f) return self.shown and self.owner == f end

-- Globals -------------------------------------------------------------------
function hooksecurefunc(tbl, name, hook)
    if type(tbl) == "string" then tbl, name, hook = _G, tbl, name end
    local orig = tbl[name]
    tbl[name] = function(...)
        local r = { orig(...) }
        hook(...)
        return unpack(r)
    end
end

function geterrorhandler()
    return function(msg) stub.errors[#stub.errors + 1] = tostring(msg) end
end

C_AddOns = { GetAddOnMetadata = function(addon, key) return stub.metadata[addon] and stub.metadata[addon][key] end }
-- Atlases the client has (C_Texture.GetAtlasInfo).
stub.atlases = {}
C_Texture = { GetAtlasInfo = function(atlas) return stub.atlases[atlas] end }
-- Sizes in whole screen pixels: here just recorded (__pixelHeight) and set
-- as given, the stub having no screen.
PixelUtil = {
    SetHeight = function(region, height, minPixels)
        region.__pixelHeight = { height, minPixels }
        region:SetHeight(height)
    end,
}
C_Timer = { After = function(seconds, fn) stub.timers[#stub.timers + 1] = { at = stub.now + seconds, fn = fn } end }
SlashCmdList = {}
stub.money = 1000000
function GetMoney() return stub.money end
stub.playerName, stub.realm = "Tester", "Stubrealm"
-- On Forever both of these give the character's surname after the name
-- (stub.surname), not the realm.
function UnitName(unit) if unit == "player" then return stub.playerName, stub.surname end end
function GetRealmName() return stub.realm end
function UnitFullName(unit) if unit == "player" then return stub.playerName, stub.surname end end
function GetTime() return stub.now end
function time() return 1700000000 end
date = os.date
stub.inCombat = false
function InCombatLockdown() return stub.inCombat end
function IsShiftKeyDown() return stub.shift end
function IsControlKeyDown() return stub.ctrl end
-- Chat output, kept for tests.
stub.printed = {}
local rawPrint = print
function print(...)
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring((select(i, ...))) end
    stub.printed[#stub.printed + 1] = table.concat(parts, " ")
    rawPrint(...)
end
function GetCVarBool() return false end
function ButtonFrameTemplate_HidePortrait() end

-- Items ---------------------------------------------------------------------
-- stub.items["item:<id>"]: an item the client knows; cached = false until
-- stub.LoadItem(link), as when the game hasn't sent its info yet.
stub.bags = {}           -- itemID -> count in bags
local function ToLink(x) return type(x) == "number" and ("item:" .. x) or x end
C_Item = {
    GetItemInfo = function(x)
        local item = stub.items[ToLink(x)]
        if item == nil or not item.cached then return nil end
        return item.name or ToLink(x), item.link or ToLink(x), item.quality or 1, 1, 0, "", "", 1, "", item.icon or 0, item.sellPrice or 0
    end,
    GetItemInfoInstant = function(x)
        local id = type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)"))
        return id, "", "", "", "icon" .. tostring(id)
    end,
    GetItemCount = function(id) return stub.bags[id] or 0 end,
}
Item = {}
function Item:CreateFromItemLink(link)
    return { ContinueOnItemLoad = function(_, fn)
        local item = stub.items[link]
        if item and item.cached then fn() return end
        stub.loadCallbacks[link] = stub.loadCallbacks[link] or {}
        table.insert(stub.loadCallbacks[link], fn)
    end }
end
function Item:CreateFromItemID(id) return Item:CreateFromItemLink("item:" .. id) end
-- The game sends an item's info: it's cached, and whoever waited is told.
function stub.LoadItem(link)
    local item = stub.items[link]
    if item then item.cached = true end
    for _, fn in ipairs(stub.loadCallbacks[link] or {}) do fn() end
    stub.loadCallbacks[link] = nil
end

-- Battlegrounds ---------------------------------------------------------------
-- stub.battlefields[index] = { status = "queued" | "confirm" | "active" | "none",
-- expiresAt = stub.now when a "confirm" invite runs out, map = name }.
-- The game queues for up to a few at once (GetMaxBattlefieldID).
stub.battlefields = {}
function GetMaxBattlefieldID() return 3 end
function GetBattlefieldStatus(index)
    local b = stub.battlefields[index]
    if b == nil then return "none" end
    return b.status, b.map or "Warsong Gulch", 0, false, nil, "BATTLEGROUND", "", "DAMAGER"
end
-- Seconds left, whole seconds (warcraft.wiki.gg says seconds; whether the
-- game truncates or rounds is unknown: truncating is the stricter case).
-- stub.unknownTime makes it 0, as if the game hadn't said yet.
function GetBattlefieldPortExpiration(index)
    local b = stub.battlefields[index]
    if b == nil or b.status ~= "confirm" or stub.unknownTime then return 0 end
    return math.max(0, math.floor(b.expiresAt - stub.now))
end
-- A queue changes and the game says so.
function stub.SetBattlefield(index, status, secondsLeft)
    stub.battlefields[index] = stub.battlefields[index] or {}
    local b = stub.battlefields[index]
    b.status = status
    if secondsLeft then b.expiresAt = stub.now + secondsLeft end
    stub.Fire("UPDATE_BATTLEFIELD_STATUS", index)
end

-- The game's "Your Battleground is ready!" window (PVPReadyDialog, in
-- Blizzard_LFGUtil's Mainline PVPHelper.xml/.lua, build 1.60.1 (71139)):
-- registered for UPDATE_BATTLEFIELD_STATUS before any addon, so it hears
-- each change first. It shows for an index going "confirm", noting it in
-- activeIndex, and hides when the index it shows leaves "confirm". 306 wide,
-- 210 tall with a role and a title; a Border frame of its own.
function stub.MakeReadyDialog()
    local d = CreateFrame("Frame", "PVPReadyDialog", UIParent)
    d.__shown = false
    d:SetSize(306, 210)
    d:SetFrameLevel(5)
    d.Border = CreateFrame("Frame", nil, d)
    d.Border:SetFrameLevel(6)
    d:RegisterEvent("UPDATE_BATTLEFIELD_STATUS")
    d:SetScript("OnEvent", function(self, _, index)
        if GetBattlefieldStatus(index) == "confirm" then
            self.activeIndex = index
            self:Show()
        elseif self:IsShown() and self.activeIndex == index then
            self:Hide()
        end
    end)
    return d
end
-- The screen: what frames of the interface hang from.
UIParent = CreateFrame("Frame", "UIParent")
stub.MakeReadyDialog()
