-- Bilgewater Trade Co. - OneForAll Extension
--
-- Lets OneForAll's Skill-Up Helper price auction house materials and patterns with a
-- Bilgewater Trade Co. price source (market, lowest, 14-day average, a custom price
-- formula ...) instead of Auctionator.
--
-- How it works: OneForAll asks FLT.SkillUp.AHPrice(itemID) for every auction house
-- price. That function is wrapped, and only while FLT.SkillUp.Plan is running (the
-- Skill-Up Helper page and its guide) does it answer from Bilgewater. Everything else
-- in OneForAll that reads AHPrice (Profit page, disenchant values, Gear Planner, run
-- tracker) keeps using Auctionator.
--
-- Read-only: prices come from BilgewaterTradeCo.API, which can't buy, post or mail.
local ADDON = ...

local OFA = _G.OneForAll
local BTC = _G.BilgewaterTradeCo
local SU = OFA and OFA.SkillUp
local OUI = OFA and OFA.UI
if not (SU and type(SU.AHPrice) == "function" and type(SU.Plan) == "function") then return end

local function API()
  local a = BTC and BTC.API
  if a and a.IsReady and a.IsReady() then return a end
end

-- Choices --------------------------------------------------------------------------------
-- formula: a Bilgewater price string, evaluated per item ID with API.EvaluatePrice.
local CHOICES = {
  { id = "auctionator", label = "Auctionator", menu = "Auctionator (OneForAll default)" },
  { id = "market", label = "BTC market", menu = "Bilgewater: market price", formula = "market",
    tip = "Market price from your full scans (40th percentile, blended with history)." },
  { id = "lowest", label = "BTC lowest", menu = "Bilgewater: lowest listing", formula = "lowest",
    tip = "Lowest listing seen in the last full scan, or the Sniper tab when it feeds prices." },
  { id = "avg14", label = "BTC 14-day avg", menu = "Bilgewater: 14-day average", formula = "avg14",
    tip = "Average market price over 14 days. Needs at least 3 days of history." },
  { id = "low14", label = "BTC 14-day low", menu = "Bilgewater: 14-day low", formula = "low14",
    tip = "Lowest listing seen in 14 days. Needs at least 3 days of history." },
  { id = "cautious", label = "BTC cautious", menu = "Bilgewater: lower of market and 14-day average", formula = "min(market, avg14)",
    tip = "The lower of the market price and the 14-day average." },
  { id = "custom", label = "BTC formula", menu = "Bilgewater: custom formula...",
    tip = "Any Bilgewater price string, for example max(lowest, 90% market)." },
}
local BY_ID = {}
for _, c in ipairs(CHOICES) do BY_ID[c.id] = c end

local DEFAULTS = { source = "auctionator", formula = "min(market, avg14)", fallback = true }
local db -- set on ADDON_LOADED

local function cfg()
  if db then return db end
  return DEFAULTS
end
local function choice() return BY_ID[cfg().source] or BY_ID.auctionator end
local function usingBTC() return choice().id ~= "auctionator" end
local function formula()
  local c = choice()
  if c.id == "custom" then return cfg().formula end
  return c.formula
end
local function hasAuctionator() return SU.HasAuctionator and SU.HasAuctionator() or false end

local function msg(text)
  if OFA.Msg then OFA.Msg(text) else print("|cffd4a017Bilgewater/OneForAll:|r " .. text) end
end

-- Prices ----------------------------------------------------------------------------------
-- One cache per plan: a plan asks for the same materials many times.
local planDepth, cache = 0, {}

local function btcPrice(id)
  local api, f = API(), formula()
  if not (api and f and f ~= "") then return nil end
  local ok, value = pcall(api.EvaluatePrice, f, id)
  if ok and type(value) == "number" and value > 0 then return math.floor(value + 0.5) end
  return nil
end

local origAHPrice = SU.AHPrice
SU.AHPrice = function(id, ...)
  if planDepth > 0 and usingBTC() and id then
    local p = cache[id]
    if p == nil then p = btcPrice(id) or false; cache[id] = p end
    if p then return p end
    if cfg().fallback then return origAHPrice(id, ...) end
    return nil
  end
  return origAHPrice(id, ...)
end

-- The signature of the current price choice. OneForAll keeps a plan's route until
-- target or switches change; a new price source should pick a new route, so the first
-- plan per profession after a change is worked out fresh.
local function signature()
  local c = choice()
  if c.id == "auctionator" then return "auctionator" end
  return c.id .. "|" .. tostring(formula()) .. "|" .. tostring(cfg().fallback and true or false)
end

local function pack(...) return { n = select("#", ...), ... } end
local origPlan = SU.Plan
SU.Plan = function(prof, opts, ...)
  if planDepth == 0 then cache = {} end
  local sig = signature()
  if db and prof then
    db.lastSig = db.lastSig or {}
    if (db.lastSig[prof] or "auctionator") ~= sig and type(opts) == "table" and not opts.fresh then
      local copy = {}
      for k, v in pairs(opts) do copy[k] = v end
      copy.fresh = true
      opts = copy
    end
  end
  planDepth = planDepth + 1
  local results = pack(pcall(origPlan, prof, opts, ...))
  planDepth = planDepth - 1
  if not results[1] then error(results[2], 0) end
  if db and prof then db.lastSig[prof] = sig end
  return unpack(results, 2, results.n)
end

local pages = {} -- Skill-Up Helper pages with our button
local function refresh()
  cache = {}
  for _, f in ipairs(pages) do if f.btcUpdateLabel then f.btcUpdateLabel() end end
  if SU._onDB then pcall(SU._onDB) end
end

-- Texts ----------------------------------------------------------------------------------
local function scanText()
  local api = API()
  local age = api and api.GetLastScanAge and api.GetLastScanAge()
  if not age then return "|cffff5050Bilgewater scan: never|r" end
  local m = math.max(0, math.floor(age / 60))
  local t
  if m < 60 then t = string.format("Bilgewater scan: %d min ago", m)
  elseif m < 2880 then t = string.format("Bilgewater scan: %d h ago", math.floor(m / 60))
  else t = string.format("Bilgewater scan: %d days ago", math.floor(m / 1440)) end
  return (m < 60 and "|cff40ff60" or "|cffff5050") .. t .. "|r"
end

local function statusText()
  local c = choice()
  local what = c.id == "custom" and ("formula \"" .. tostring(cfg().formula) .. "\"") or c.menu:gsub("^Bilgewater: ", "")
  local s = "Prices: Bilgewater Trade Co. (" .. what .. ")"
  if cfg().fallback and hasAuctionator() then s = s .. ", Auctionator where it has none" end
  s = s .. ", vendors and trainers."
  if not API() then s = "|cffffb040" .. s .. " Bilgewater isn't ready.|r" end
  return s
end

-- Custom formula dialog --------------------------------------------------------------------
local function validate(text)
  local api = API()
  if not api then return false, "Bilgewater Trade Co. isn't ready." end
  if not text or text:match("^%s*$") then return false, "The formula is empty." end
  -- an item ID is needed to evaluate; Linen Cloth is only there to check the syntax
  local ok, value, err = pcall(api.EvaluatePrice, text, 2589)
  if not ok then return false, tostring(value) end
  if value == nil and err then return false, err end
  return true
end

local function applyFormula(text)
  text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local ok, err = validate(text)
  if not ok then msg("Price formula not used: " .. tostring(err)); return end
  db.formula = text
  db.source = "custom"
  refresh()
end

StaticPopupDialogs["BTC_OFA_PRICE_FORMULA"] = {
  text = "Bilgewater price formula for the Skill-Up Helper\n(for example: min(market, avg14) or max(lowest, 90% market))",
  button1 = ACCEPT or "Accept",
  button2 = CANCEL or "Cancel",
  hasEditBox = true,
  editBoxWidth = 260,
  maxLetters = 200,
  OnShow = function(self)
    local eb = self.editBox or self.EditBox
    if eb then eb:SetText(cfg().formula or ""); eb:HighlightText(); eb:SetFocus() end
  end,
  OnAccept = function(self)
    local eb = self.editBox or self.EditBox
    if eb then applyFormula(eb:GetText()) end
  end,
  EditBoxOnEnterPressed = function(self)
    local parent = self:GetParent()
    applyFormula(self:GetText())
    if parent then parent:Hide() end
  end,
  EditBoxOnEscapePressed = function(self)
    local parent = self:GetParent()
    if parent then parent:Hide() end
  end,
  timeout = 0,
  whileDead = true,
  hideOnEscape = true,
  preferredIndex = 3,
}

-- Source menu ------------------------------------------------------------------------------
local menu
local ROW_H, MENU_W = 20, 300

local function pickSource(id)
  if id == "custom" then
    if menu then menu:Hide() end
    StaticPopup_Show("BTC_OFA_PRICE_FORMULA")
    return
  end
  db.source = id
  if menu then menu:Hide() end
  refresh()
end

local function buildMenu(anchor)
  local m = CreateFrame("Frame", "BilgewaterOFASourceMenu", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  -- OneForAll's window is a top-level DIALOG frame that rises to the front of DIALOG
  -- when clicked, so the menu sits a layer above it
  m:SetFrameStrata("FULLSCREEN_DIALOG"); m:SetToplevel(true); m:SetClampedToScreen(true); m:EnableMouse(true); m:Hide()
  if m.SetBackdrop then
    m:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    m:SetBackdropColor(0.07, 0.06, 0.05, 0.97); m:SetBackdropBorderColor(0.62, 0.47, 0.24, 1)
  end
  tinsert(UISpecialFrames, "BilgewaterOFASourceMenu") -- Escape closes it

  local title = m:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Skill-Up Helper price source")
  local y = -30
  m.rows = {}
  for _, c in ipairs(CHOICES) do
    local b = CreateFrame("Button", nil, m)
    b:SetSize(MENU_W - 16, ROW_H); b:SetPoint("TOPLEFT", 8, y)
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.check = b:CreateTexture(nil, "ARTWORK"); b.check:SetSize(16, 16); b.check:SetPoint("LEFT", 2, 0)
    b.check:SetTexture("Interface\\Buttons\\UI-CheckBox-Check")
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); b.text:SetPoint("LEFT", 22, 0)
    b.text:SetPoint("RIGHT", -4, 0); b.text:SetJustifyH("LEFT"); b.text:SetText(c.menu)
    b.id = c.id
    b:SetScript("OnClick", function() pickSource(c.id) end)
    b:SetScript("OnEnter", function(self)
      if not c.tip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine(c.menu, 1, 0.82, 0.2)
      GameTooltip:AddLine(c.tip, 1, 1, 1, true)
      if c.formula then GameTooltip:AddLine("Formula: " .. c.formula, 0.6, 0.85, 1, true) end
      if c.id == "custom" then GameTooltip:AddLine("Current: " .. tostring(cfg().formula), 0.6, 0.85, 1, true) end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    m.rows[#m.rows + 1] = b
    y = y - ROW_H
  end

  local sep = m:CreateTexture(nil, "ARTWORK"); sep:SetColorTexture(0.62, 0.47, 0.24, 0.4); sep:SetHeight(1)
  sep:SetPoint("TOPLEFT", 10, y - 4); sep:SetPoint("TOPRIGHT", -10, y - 4)
  y = y - 10
  local cb = CreateFrame("CheckButton", nil, m, "UICheckButtonTemplate"); cb:SetSize(22, 22); cb:SetPoint("TOPLEFT", 8, y)
  local cbText = m:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); cbText:SetPoint("LEFT", cb, "RIGHT", 2, 0)
  cbText:SetPoint("RIGHT", m, "RIGHT", -10, 0); cbText:SetJustifyH("LEFT")
  cbText:SetText("Use Auctionator when Bilgewater has no price")
  cb:SetScript("OnClick", function(self) db.fallback = self:GetChecked() and true or false; refresh() end)
  cb:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT"); GameTooltip:AddLine("Auctionator fallback", 1, 0.82, 0.2)
    GameTooltip:AddLine("When the Bilgewater source has no price for an item (never scanned, or under 3 days of history for the 14-day sources), use Auctionator's price. Off: the item counts as having no auction house price, so OneForAll estimates it.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
  m.fallback = cb
  y = y - 26

  m:SetSize(MENU_W, -y + 8)
  m:SetScript("OnShow", function(self)
    self:Raise()
    -- a click anywhere else closes it (only listened for while open)
    pcall(self.RegisterEvent, self, "GLOBAL_MOUSE_DOWN")
    local cur = choice().id
    for _, b in ipairs(self.rows) do b.check:SetShown(b.id == cur) end
    self.fallback:SetChecked(cfg().fallback and true or false)
    self.fallback:SetEnabled(hasAuctionator())
  end)
  m:SetScript("OnHide", function(self) self:UnregisterAllEvents() end)
  m:SetScript("OnEvent", function(self)
    if self:IsShown() and not self:IsMouseOver() and not (anchor and anchor:IsMouseOver()) then self:Hide() end
  end)
  return m
end

-- The Skill-Up Helper page --------------------------------------------------------------------
local function point(region, n)
  local ok, p, rel, rp, x, y = pcall(region.GetPoint, region, n or 1)
  if ok then return p, rel, rp, x or 0, y or 0 end
end

-- OneForAll keeps the page's texts in locals, so they are found by where they sit:
-- the price note at TOPLEFT 12,-126 of the page, and the last scan text, the one text
-- anchored RIGHT in the header box (TOPLEFT 10,-30). If OneForAll moves them, the
-- texts just stay OneForAll's own; prices still work.
local function findTexts(f)
  local status, scan
  for _, r in ipairs({ f:GetRegions() }) do
    if r.GetObjectType and r:GetObjectType() == "FontString" then
      local p, _, _, x, y = point(r)
      if p == "TOPLEFT" and math.abs(x - 12) < 1 and math.abs(y + 126) < 1 then status = r end
    end
  end
  for _, child in ipairs({ f:GetChildren() }) do
    local p, _, _, x, y = point(child)
    if p == "TOPLEFT" and math.abs(x - 10) < 1 and math.abs(y + 30) < 1 and child.GetRegions then
      for _, r in ipairs({ child:GetRegions() }) do
        if r.GetObjectType and r:GetObjectType() == "FontString" and point(r) == "RIGHT" then scan = r end
      end
    end
  end
  return status, scan
end

-- Replace a text with ours while a Bilgewater source is on: hooked so it holds after
-- every redraw, whichever way OneForAll redraws.
local function override(fs, make)
  if not fs then return end
  local busy = false
  hooksecurefunc(fs, "SetText", function(self)
    if busy or not usingBTC() then return end
    busy = true; self:SetText(make()); busy = false
  end)
end

local function decorate(f)
  if not f or f.btcPriceButton then return end
  local status, scan = findTexts(f)
  override(status, statusText)
  override(scan, scanText)

  local b
  local function label() return "Prices: " .. choice().label end
  if OUI and OUI.GoldButton then
    b = OUI.GoldButton(f, label(), 150, 24, nil, 12)
  else
    b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); b:SetSize(150, 24); b:SetText(label())
    b.SetLabel = function(self, t) self:SetText(t) end
  end
  -- left of OneForAll's Recalculate (110) and Open guide (120) buttons
  b:SetPoint("TOPRIGHT", f, "TOPRIGHT", -256, -2)
  f.btcPriceButton = b
  b:SetScript("OnClick", function(self)
    if not menu then
      local ok, built = pcall(buildMenu, self)
      if not ok then msg("Couldn't open the price source menu: " .. tostring(built)); return end
      menu = built
    end
    if menu:IsShown() then menu:Hide(); return end
    menu:ClearAllPoints(); menu:SetPoint("TOPRIGHT", self, "BOTTOMRIGHT", 0, -2); menu:Show()
  end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:AddLine("Price source", 1, 0.82, 0.2)
    GameTooltip:AddLine("Where the Skill-Up Helper gets auction house prices for materials and patterns. Click to choose.", 1, 1, 1, true)
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine("Now:", choice().menu, 0.7, 0.7, 0.7, 1, 1, 1)
    if usingBTC() then
      GameTooltip:AddDoubleLine("Formula:", tostring(formula()), 0.7, 0.7, 0.7, 0.6, 0.85, 1)
      GameTooltip:AddDoubleLine("Auctionator fallback:", (cfg().fallback and hasAuctionator()) and "on" or "off", 0.7, 0.7, 0.7, 1, 1, 1)
      GameTooltip:AddLine(scanText())
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  f.btcUpdateLabel = function() if b.SetLabel then b:SetLabel(label()) end end
  f:HookScript("OnHide", function() if menu then menu:Hide() end end)
  f:HookScript("OnShow", f.btcUpdateLabel)
end

if OUI and type(OUI.CreateSkillUpPage) == "function" then
  local origCreate = OUI.CreateSkillUpPage
  OUI.CreateSkillUpPage = function(...)
    local f = origCreate(...)
    if f then
      local ok, err = pcall(decorate, f)
      if not ok then msg("Couldn't add the price source button: " .. tostring(err)) end
      pages[#pages + 1] = f
    end
    return f
  end
end

-- Setup -------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(self, _, name)
  if name ~= ADDON then return end
  self:UnregisterEvent("ADDON_LOADED")
  BilgewaterTradeCo_OneForAllExtensionDB = BilgewaterTradeCo_OneForAllExtensionDB or {}
  db = BilgewaterTradeCo_OneForAllExtensionDB
  for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
  if not BY_ID[db.source] then db.source = DEFAULTS.source end
  -- a new Bilgewater full scan: work the plan out again, as OneForAll does after an Auctionator scan
  local api = BTC and BTC.API
  if api and api.RegisterPricesUpdated then
    api.RegisterPricesUpdated(function() if usingBTC() then refresh() end end)
  end
end)

-- /btcofa: show or set the source without the page
SLASH_BTCOFA1 = "/btcofa"
SlashCmdList.BTCOFA = function(text)
  text = (text or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then
    msg("Skill-Up Helper prices: " .. choice().menu .. (usingBTC() and (" (" .. tostring(formula()) .. ")") or ""))
    local ids = {}
    for _, c in ipairs(CHOICES) do ids[#ids + 1] = c.id end
    msg("/btcofa <" .. table.concat(ids, " | ") .. ">, /btcofa formula <price string>, /btcofa fallback on|off")
    return
  end
  local cmd, rest = text:match("^(%S+)%s*(.*)$")
  cmd = cmd:lower()
  if cmd == "formula" then
    if rest == "" then StaticPopup_Show("BTC_OFA_PRICE_FORMULA") else applyFormula(rest) end
  elseif cmd == "fallback" then
    db.fallback = rest:lower() ~= "off"; refresh()
    msg("Auctionator fallback " .. (db.fallback and "on" or "off") .. ".")
  elseif BY_ID[cmd] and cmd ~= "custom" then
    db.source = cmd; refresh()
    msg("Skill-Up Helper prices: " .. BY_ID[cmd].menu .. ".")
  elseif cmd == "custom" then
    db.source = "custom"; refresh()
    msg("Skill-Up Helper prices: formula " .. tostring(db.formula) .. ".")
  else
    msg("Unknown choice: " .. cmd)
  end
end
