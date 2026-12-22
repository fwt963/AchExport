local ADDON, ns = ...
local L = ns.L

-- 固定分类ID：光辉事迹 81，绝版 15234，世界事件（节日）155
local CAT_FOS, CAT_LEGACY, CAT_EVENTS = 81, 15234, 155
local FLAG_ACCOUNT = 0x00020000      -- 战团（账号）共享成就
local FRAME_BUDGET_MS = 6            -- 每帧时间预算，避免卡顿
local MIN_PER_TICK, MAX_PER_TICK = 20, 600

local catPath, catRoot = {}, {}

local function buildCategoryInfo(cats)
  local title, parent = {}, {}
  for _, id in ipairs(cats) do
    local t, p = GetCategoryInfo(id)
    title[id], parent[id] = t or ("分类" .. id), p
  end
  for _, id in ipairs(cats) do
    local names, cur, root, guard = {}, id, id, 0
    while cur and cur > 0 and guard < 10 do
      if title[cur] == nil then  -- 父分类可能不在列表里，现查标题和父级
        local t, par = GetCategoryInfo(cur)
        title[cur], parent[cur] = t or ("分类" .. cur), par
      end
      table.insert(names, 1, title[cur])
      root = cur
      cur = parent[cur]
      guard = guard + 1
    end
    catPath[id] = table.concat(names, " > ")
    catRoot[id] = root
  end
end

-- 返回内部标签键和优先级：同一成就出现在多个分类时，特殊分类优先，
-- 避免节日/光辉/绝版成就被普通分类先占掉而从对应表里漏掉。
local TAG_PRIORITY = { normal = 0, event = 1, legacy = 2, fos = 3 }
local TAG_TEXT = { normal = L.TAG_NORMAL, event = L.TAG_EVENT, legacy = L.TAG_LEGACY, fos = L.TAG_FOS }
local function tagKeyFor(catID)
  local r = catRoot[catID]
  if r == CAT_FOS or catID == CAT_FOS then return "fos" end
  if r == CAT_LEGACY or catID == CAT_LEGACY then return "legacy" end
  if r == CAT_EVENTS or catID == CAT_EVENTS then return "event" end
  return "normal"
end

local function readCriteria(achID)
  local n = GetAchievementNumCriteria(achID) or 0
  local done, parts, progress = 0, {}, 0
  for i = 1, n do
    local text, _, ok, qty, req = GetAchievementCriteriaInfo(achID, i)
    if ok then done = done + 1 end
    -- 完成度按条件加权：数量型条件算部分进度，不只数“已完成几条”
    if ok then
      progress = progress + 1
    elseif req and req > 1 then
      progress = progress + math.min((qty or 0) / req, 1)
    end
    if text and text ~= "" then
      local mark
      if req and req > 1 then
        mark = string.format("%s %d/%d", text, math.floor(qty or 0), math.floor(req))
      else
        mark = text .. (ok and " √" or " ×")
      end
      parts[#parts + 1] = mark
    end
  end
  local pct = n > 0 and (progress / n) or 0
  return done, n, math.floor(pct * 1000 + 0.5) / 10, table.concat(parts, "；")
end

-- 待处理列表：{catID, index, isStat}
local function buildQueue(withStats)
  local cats = GetCategoryList()          -- 只含个人成就分类，不含公会成就
  local statCats = withStats and GetStatisticsCategoryList and GetStatisticsCategoryList() or {}
  local all = {}
  for _, c in ipairs(cats) do all[#all + 1] = c end
  for _, c in ipairs(statCats) do all[#all + 1] = c end
  buildCategoryInfo(all)
  local q = {}
  for _, cat in ipairs(cats) do
    for i = 1, (GetCategoryNumAchievements(cat, true) or 0) do q[#q + 1] = { cat, i, false } end
  end
  for _, cat in ipairs(statCats) do
    for i = 1, (GetCategoryNumAchievements(cat) or 0) do q[#q + 1] = { cat, i, true } end
  end
  return q
end

function ns.CharacterKey()
  local name, realm = UnitFullName("player")
  realm = realm or GetRealmName() or ""
  return (name or "") .. "-" .. realm, name or "", realm
end

-- 上一次导出的基线，用于“本次新增 / 进度变化”。按角色分开存，
-- 小号导出不会污染大号的对比；旧版单基线只在角色对得上时迁移。
local function loadBaseline(key, name, realm)
  local db = AchievementExportDB
  if type(db) ~= "table" then return nil end
  if type(db.baselines) == "table" and type(db.baselines[key]) == "table" then
    return db.baselines[key]
  end
  if type(db.baseline) == "table" and db.character == name and db.realm == realm then
    return db.baseline
  end
  return nil
end

local function round1(x)
  return (x >= 0 and math.floor(x * 10 + 0.5) or -math.floor(-x * 10 + 0.5)) / 10
end

local function nowMs()
  if debugprofilestop then return debugprofilestop() end
  return os.clock() * 1000
end

ns.state = { running = false }

function ns.CancelScan()
  local st = ns.state
  if st.running then st.cancelled = true end
end

function ns.StartScan(withStats, onProgress, onDone, onCancel)
  local st = ns.state
  if st.running then return false end
  local key, charName, realm = ns.CharacterKey()
  st.running, st.cancelled = true, false
  st.queue, st.pos = buildQueue(withStats), 0
  st.byId, st.completed, st.incomplete, st.stats, st.seenStat = {}, {}, {}, {}, {}
  st.base, st.withStats = loadBaseline(key, charName, realm), withStats
  st.charKey, st.charName, st.realm = key, charName, realm
  if ns.InvalidateRows then ns.InvalidateRows() end
  local base = st.base

  local function finishCancelled()
    st.running = false
    if onCancel then onCancel() end
  end

  local function step()
    if st.cancelled then finishCancelled() return end
    if InCombatLockdown() then
      onProgress(nil, nil, true)
      return  -- 由 PLAYER_REGEN_ENABLED 事件继续
    end
    local q = st.queue
    local started = nowMs()
    local processed = 0
    while st.pos < #q and processed < MAX_PER_TICK do
      if processed >= MIN_PER_TICK and nowMs() - started >= FRAME_BUDGET_MS then break end
      st.pos = st.pos + 1
      processed = processed + 1
      local cat, idx, isStat = q[st.pos][1], q[st.pos][2], q[st.pos][3]
      if isStat then
        local id, name = GetAchievementInfo(cat, idx)
        if id and not st.seenStat[id] then
          st.seenStat[id] = true
          local v = GetStatistic(id)
          if v and v ~= "" and v ~= "--" then
            st.stats[#st.stats + 1] = { id = id, cat = catPath[cat], name = name, value = v }
          end
        end
      else
        local id, name, points, completed, month, day, year, desc, flags, _, reward, isGuild, wasEarnedByMe, earnedBy =
          GetAchievementInfo(cat, idx)
        if id and not isGuild then
          local tagKey = tagKeyFor(cat)
          local existing = st.byId[id]
          if existing then
            -- 已收录：只在新分类更“特殊”时更新分类与标签
            if TAG_PRIORITY[tagKey] > TAG_PRIORITY[existing.tagKey] then
              existing.tagKey, existing.tag, existing.cat = tagKey, TAG_TEXT[tagKey], catPath[cat]
            end
          else
            local account = (flags and bit.band(flags, FLAG_ACCOUNT) ~= 0) and L.YES or L.NO
            local rec
            if completed then
              local isNew = base and not (base.done and base.done[id])
              -- earnedBy 只有别人完成时才有值；自己完成时为 nil，要用 wasEarnedByMe 补
              local by = wasEarnedByMe and charName or (earnedBy or "")
              local dateStr = ""
              if year and month and day and year > 0 and month > 0 and day > 0 then
                dateStr = string.format("20%02d-%02d-%02d", year, month, day)
              end
              rec = {
                id = id, tagKey = tagKey, tag = TAG_TEXT[tagKey], cat = catPath[cat],
                name = name, points = points, date = dateStr, by = by,
                account = account, reward = reward or "", desc = desc or "",
                new = isNew and L.YES or "",
              }
              st.completed[#st.completed + 1] = rec
            else
              local done, n, pct, crit = readCriteria(id)
              local delta = ""
              if base and base.pct and base.pct[id] ~= nil then
                local d = round1(pct - base.pct[id])
                if d ~= 0 then delta = (d > 0 and "+" or "") .. d .. "%" end
              end
              rec = {
                id = id, tagKey = tagKey, tag = TAG_TEXT[tagKey], cat = catPath[cat],
                name = name, points = points, pct = pct, done = done, total = n,
                account = account, reward = reward or "", desc = desc or "",
                crit = crit, delta = delta,
              }
              st.incomplete[#st.incomplete + 1] = rec
            end
            st.byId[id] = rec
          end
        end
      end
    end
    onProgress(st.pos, #q, false)
    if st.cancelled then
      finishCancelled()
    elseif st.pos < #q then
      C_Timer.After(0, step)
    else
      st.running = false
      if ns.InvalidateRows then ns.InvalidateRows() end
      local nTodo = 0
      for _, a in ipairs(st.incomplete) do if a.tagKey ~= "fos" then nTodo = nTodo + 1 end end
      onDone(#st.completed, nTodo, #st.stats)
    end
  end
  st.step = step
  C_Timer.After(0, step)
  return true
end

local f = CreateFrame("Frame")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:SetScript("OnEvent", function()
  local st = ns.state
  if st.running and st.step then C_Timer.After(0.5, st.step) end
end)
