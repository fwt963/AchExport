local ADDON, ns = ...
local L = ns.L

local frame, status, bar, copyFrame, startBtn

local PAGE_ROWS = 800   -- 每页行数，避免文本框过大卡顿

local function makeCopyFrame()
  local f = CreateFrame("Frame", "AchievementExportCopy", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(720, 500); f:SetPoint("CENTER"); f:SetFrameStrata("DIALOG")
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
  tinsert(UISpecialFrames, "AchievementExportCopy")
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.title:SetPoint("TOP", 0, -5)
  f.tip = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.tip:SetPoint("TOPLEFT", 14, -30); f.tip:SetWidth(690); f.tip:SetJustifyH("LEFT")
  local sf = CreateFrame("ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", 12, -66); sf:SetPoint("BOTTOMRIGHT", -32, 46)
  local eb = CreateFrame("EditBox", nil, sf)
  eb:SetMultiLine(true); eb:SetAutoFocus(false); eb:SetFontObject(ChatFontNormal)
  eb:SetWidth(660); eb:SetScript("OnEscapePressed", function() f:Hide() end)
  sf:SetScrollChild(eb)
  f.edit = eb
  f.page = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.page:SetPoint("BOTTOM", 0, 20)
  local function nav(text, point, x, delta)
    local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    b:SetSize(90, 22); b:SetPoint(point, x, 14); b:SetText(text)
    b:SetScript("OnClick", function() f.show(f.which, f.cur + delta) end)
    return b
  end
  f.prev = nav(L.BTN_PREV, "BOTTOMLEFT", 14, -1)
  f.next = nav(L.BTN_NEXT, "BOTTOMRIGHT", -14, 1)
  function f.show(which, pageNo)
    f.which = which
    local _, rows = ns.BuildRows(which)
    local total = #rows
    local pages = math.max(1, math.ceil(total / PAGE_ROWS))
    pageNo = math.max(1, math.min(pageNo or 1, pages))
    f.cur = pageNo
    local first = (pageNo - 1) * PAGE_ROWS + 1
    local last = math.min(pageNo * PAGE_ROWS, total)
    local titles = { completed = L.BTN_COPY_C, incomplete = L.BTN_COPY_I, events = L.BTN_COPY_E, statistics = L.BTN_COPY_S }
    f.title:SetText(titles[which] or L.TITLE)
    f.tip:SetText(L.COPY_TIP .. (pages > 1 and ("\n" .. L.PAGE_TIP) or ""))
    f.page:SetText(string.format(L.PAGE, pageNo, pages, first, last, total))
    f.prev:SetEnabled(pageNo > 1); f.next:SetEnabled(pageNo < pages)
    f.edit:SetText((ns.BuildTSV(which, first, last)))
    f:Show()
    f.edit:SetFocus(); f.edit:HighlightText()
  end
  f:Hide()
  return f
end

local function showCopy(which)
  if not ns.state.completed then status:SetText(L.NO_DATA); return end
  if which == "statistics" and not (ns.state.stats and #ns.state.stats > 0) then
    status:SetText(L.NO_STATS); return
  end
  copyFrame = copyFrame or makeCopyFrame()
  copyFrame.show(which, 1)
end

local function opts()
  AchievementExportOptions = AchievementExportOptions or { stats = false }
  return AchievementExportOptions
end

local function setStartBtn(running)
  if startBtn then startBtn:SetText(running and L.BTN_CANCEL or L.BTN_START) end
end

local function start()
  if ns.state.running then
    ns.CancelScan()
    return
  end
  local ok = ns.StartScan(opts().stats,
    function(pos, total, paused)
      if paused then status:SetText(L.PAUSED); return end
      bar:SetMinMaxValues(0, total); bar:SetValue(pos)
      status:SetText(string.format(L.SCANNING, pos, total, math.floor(pos / math.max(total, 1) * 100)))
    end,
    function(nDone, nTodo, nStat)
      setStartBtn(false)
      local hadBase, nNew = ns.state.base ~= nil, 0
      for _, a in ipairs(ns.state.completed) do if a.new ~= "" then nNew = nNew + 1 end end
      ns.SaveDB()
      local text = string.format(L.DONE, nDone, nTodo, nStat)
      if hadBase then text = text .. " " .. string.format(L.NEW_SINCE, nNew) end
      status:SetText(text)
      print("|cff33ff99[" .. L.TITLE .. "]|r " .. text)
    end,
    function()
      setStartBtn(false)
      status:SetText(L.CANCELLED)
    end)
  if ok then setStartBtn(true) else status:SetText(L.BUSY) end
end

local function button(parent, text, x, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(96, 24); b:SetPoint("BOTTOMLEFT", x, 14); b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function makeFrame()
  local f = CreateFrame("Frame", "AchievementExportFrame", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(546, 170); f:SetPoint("CENTER")
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
  tinsert(UISpecialFrames, "AchievementExportFrame")
  local t = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  t:SetPoint("TOP", 0, -5); t:SetText(L.TITLE)
  status = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  status:SetPoint("TOPLEFT", 16, -36); status:SetWidth(514); status:SetJustifyH("LEFT")
  status:SetText(L.READY)
  bar = CreateFrame("StatusBar", nil, f)
  bar:SetPoint("TOPLEFT", 16, -82); bar:SetSize(514, 12)
  bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  bar:SetStatusBarColor(0.2, 0.8, 0.4); bar:SetMinMaxValues(0, 1); bar:SetValue(0)
  local chk = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
  chk:SetPoint("TOPLEFT", 12, -100); chk:SetSize(24, 24)
  chk:SetChecked(opts().stats)
  chk:SetScript("OnClick", function(self) opts().stats = self:GetChecked() and true or false end)
  local cl = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  cl:SetPoint("LEFT", chk, "RIGHT", 2, 0); cl:SetText(L.CHK_STATS)
  startBtn = button(f, L.BTN_START, 14, start)
  button(f, L.BTN_COPY_C, 120, function() showCopy("completed") end)
  button(f, L.BTN_COPY_I, 226, function() showCopy("incomplete") end)
  button(f, L.BTN_COPY_E, 332, function() showCopy("events") end)
  button(f, L.BTN_COPY_S, 438, function() showCopy("statistics") end)
  f:Hide()
  return f
end

SLASH_ACHIEVEMENTEXPORT1 = "/cj"
SLASH_ACHIEVEMENTEXPORT2 = "/chengjiu"
SlashCmdList.ACHIEVEMENTEXPORT = function(msg)
  msg = strtrim(msg or "")
  frame = frame or makeFrame()
  frame:Show()
  if msg == "导出" or msg == "export" then start()
  elseif msg == "取消" or msg == "cancel" then ns.CancelScan()
  elseif msg == "复制" or msg == "copy" then showCopy("incomplete")
  elseif msg == "节日" or msg == "events" then showCopy("events")
  elseif msg == "统计" or msg == "stats" then showCopy("statistics")
  elseif msg ~= "" then print("|cff33ff99[" .. L.TITLE .. "]|r " .. L.HELP) end
end
