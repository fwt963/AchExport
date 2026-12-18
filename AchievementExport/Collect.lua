local ADDON, ns = ...
local L = ns.L

-- 固定分类ID：光辉事迹 81，绝版 15234，世界事件（节日）155
local CAT_FOS, CAT_LEGACY, CAT_EVENTS = 81, 15234, 155
local FLAG_ACCOUNT = 0x00020000      -- 战团（账号）共享成就
local PER_TICK = 150                 -- 每帧处理条数，避免卡顿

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
      table.insert(names, 1, title[cur] or tostring(cur))
      root = cur
      cur = parent[cur]
      guard = guard + 1
    end
    catPath[id] = table.concat(names, " > ")
    catRoot[id] = root
  end
end

local function tagFor(catID)
  local r = catRoot[catID]
  if r == CAT_FOS or catID == CAT_FOS then return L.TAG_FOS end
  if r == CAT_LEGACY or catID == CAT_LEGACY then return L.TAG_LEGACY end
  if r == CAT_EVENTS or catID == CAT_EVENTS then return L.TAG_EVENT end
  return L.TAG_NORMAL
end

local function readCriteria(achID)
  local n = GetAchievementNumCriteria(achID) or 0
  local done, parts, single = 0, {}, nil
  for i = 1, n do
    local text, _, ok, qty, req = GetAchievementCriteriaInfo(achID, i)
    if ok then done = done + 1 end
    if text and text ~= "" then
      local mark
      if req and req > 1 then
        mark = string.format("%s %d/%d", text, qty or 0, req)
        if n == 1 then single = (qty or 0) / req end
      else
        mark = text .. (ok and " √" or " ×")
      end
      parts[#parts + 1] = mark
    end
  end
  local pct
  if single then pct = single
  elseif n > 0 then pct = done / n
  else pct = 0 end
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

-- 上一次导出的基线，用于“本次新增 / 进度变化”
local function loadBaseline()
  local db = AchievementExportDB
  if type(db) ~= "table" or type(db.baseline) ~= "table" then return nil end
  return db.baseline
end

ns.state = { running = false }

function ns.StartScan(withStats, onProgress, onDone)
  local st = ns.state
  if st.running then return false end
  st.running, st.queue, st.pos = true, buildQueue(withStats), 0
  st.seen, st.completed, st.incomplete, st.stats = {}, {}, {}, {}
  st.base, st.withStats = loadBaseline(), withStats
  local base = st.base

  local function step()
    if InCombatLockdown() then
      onProgress(nil, nil, true)
      return  -- 由 PLAYER_REGEN_ENABLED 事件继续
    end
    local q, last = st.queue, math.min(st.pos + PER_TICK, #st.queue)
    for k = st.pos + 1, last do
      local cat, idx, isStat = q[k][1], q[k][2], q[k][3]
      if isStat then
        local id, name = GetAchievementInfo(cat, idx)
        if id then
          local v = GetStatistic(id)
          if v and v ~= "" and v ~= "--" then
            st.stats[#st.stats + 1] = { id = id, cat = catPath[cat], name = name, value = v }
          end
        end
      else
        local id, name, points, completed, month, day, year, desc, flags, _, reward, isGuild, _, earnedBy =
          GetAchievementInfo(cat, idx)
        if id and not isGuild and not st.seen[id] then
          st.seen[id] = true
          local tag = tagFor(cat)
          local account = (flags and bit.band(flags, FLAG_ACCOUNT) ~= 0) and L.YES or L.NO
          if completed then
            local isNew = base and not base.done[id]
            st.completed[#st.completed + 1] = {
              id = id, tag = tag, cat = catPath[cat], name = name, points = points,
              date = (year and string.format("20%02d-%02d-%02d", year, month, day)) or "",
              by = earnedBy or "", account = account, reward = reward or "", desc = desc or "",
              new = isNew and L.YES or "",
            }
          elseif tag ~= L.TAG_FOS then   -- 未获得的光辉事迹无进度，跳过
            local done, n, pct, crit = readCriteria(id)
            local delta = ""
            if base and base.pct[id] then
              local d = math.floor((pct - base.pct[id]) * 10 + 0.5) / 10
              if d ~= 0 then delta = (d > 0 and "+" or "") .. d .. "%" end
            end
            st.incomplete[#st.incomplete + 1] = {
              id = id, tag = tag, cat = catPath[cat], name = name, points = points,
              pct = pct, done = done, total = n, account = account,
              reward = reward or "", desc = desc or "", crit = crit, delta = delta,
            }
          end
        end
      end
    end
    st.pos = last
    onProgress(st.pos, #q, false)
    if st.pos < #q then
      C_Timer.After(0, step)
    else
      st.running = false
      onDone(#st.completed, #st.incomplete, #st.stats)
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
