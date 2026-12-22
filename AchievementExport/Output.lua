local ADDON, ns = ...
local L = ns.L

-- Excel 公式注入防护：以 = + - @ 开头的文本粘贴/导入时会被当公式执行
local function guardFormula(v)
  if v:find("^[=+%-@]") then return "'" .. v end
  return v
end

local function esc(v)
  v = guardFormula(tostring(v == nil and "" or v):gsub("\r?\n", " "))
  if v:find('[,"]') then v = '"' .. v:gsub('"', '""') .. '"' end
  return v
end

local function tsvField(v)
  return guardFormula(tostring(v == nil and "" or v):gsub("[\t\r\n]", " "))
end

local function todoRow(a)
  -- 完成度输出纯数字（表头已带 %），方便 Excel 按数值排序筛选
  return { a.id, a.tag, a.cat, a.name, a.points, a.pct, a.delta, a.done, a.total,
    a.account, a.reward, a.desc, a.crit }
end

-- 行数据缓存：翻页/复制/存档反复取行时不重复建表排序，扫描开始和结束时失效
local rowCache = {}
function ns.InvalidateRows()
  rowCache = {}
end

-- which: completed | incomplete | events | statistics
-- 返回表头（逗号分隔）和数据行（字段数组），CSV 与 TSV 共用。返回的是缓存，
-- 调用方不得修改行内容（BuildTSV/BuildCSV 内部先拷贝再转义）。
function ns.BuildRows(which)
  local cached = rowCache[which]
  if cached then return cached.head, cached.rows end
  local st, rows, head = ns.state, {}, nil
  if which == "completed" then
    head = L.HEAD_DONE
    table.sort(st.completed, function(a, b)
      if a.date ~= b.date then return a.date > b.date end
      if (a.points or 0) ~= (b.points or 0) then return (a.points or 0) > (b.points or 0) end
      return (a.name or "") < (b.name or "")
    end)
    for _, a in ipairs(st.completed) do
      rows[#rows + 1] = { a.id, a.tag, a.cat, a.name, a.points, a.date, a.new, a.by, a.account, a.reward, a.desc }
    end
  elseif which == "statistics" then
    head = L.HEAD_STAT
    for _, s in ipairs(st.stats or {}) do rows[#rows + 1] = { s.id, s.cat, s.name, s.value } end
  else
    head = L.HEAD_TODO
    table.sort(st.incomplete, function(a, b)
      if a.pct ~= b.pct then return a.pct > b.pct end  -- 快完成的排前面
      local ra, rb = (a.total or 0) - (a.done or 0), (b.total or 0) - (b.done or 0)
      if ra ~= rb then return ra < rb end
      return (a.name or "") < (b.name or "")
    end)
    for _, a in ipairs(st.incomplete) do
      -- 未获得的光辉事迹无进度，不进未完成表
      if a.tagKey ~= "fos" and (which ~= "events" or a.tagKey == "event") then
        rows[#rows + 1] = todoRow(a)
      end
    end
  end
  rowCache[which] = { head = head, rows = rows }
  return head, rows
end

-- TSV：粘贴到 Excel 会自动分列。first/last 为数据行范围
function ns.BuildTSV(which, first, last)
  local head, rows = ns.BuildRows(which)
  local out = {}
  if first == 1 then out[1] = (head:gsub(",", "\t")) end
  for i = first, math.min(last, #rows) do
    local r, fields = rows[i], {}
    for k = 1, #r do fields[k] = tsvField(r[k]) end
    out[#out + 1] = table.concat(fields, "\t")
  end
  return table.concat(out, "\n"), #rows
end

function ns.BuildCSV(which)
  local head, rows = ns.BuildRows(which)
  local lines = { head }
  for _, r in ipairs(rows) do
    local fields = {}
    for k = 1, #r do fields[k] = esc(r[k]) end
    lines[#lines + 1] = table.concat(fields, ",")
  end
  return lines
end

function ns.SaveDB()
  local st = ns.state
  local key, name, realm = st.charKey, st.charName, st.realm
  if not key then key, name, realm = ns.CharacterKey() end
  local baseline = { done = {}, pct = {} }
  for _, a in ipairs(st.completed) do baseline.done[a.id] = true end
  for _, a in ipairs(st.incomplete) do baseline.pct[a.id] = a.pct end
  -- 保留其他角色的基线；节日表是未完成表的子集，不再重复存一份，
  -- 转换工具按“类型”列现筛。
  local baselines = {}
  if type(AchievementExportDB) == "table" and type(AchievementExportDB.baselines) == "table" then
    baselines = AchievementExportDB.baselines
  end
  baselines[key] = baseline
  AchievementExportDB = {
    version    = 3,
    character  = name or "",
    realm      = realm or "",
    exported   = date("%Y-%m-%d %H:%M:%S"),
    points     = GetTotalAchievementPoints() or 0,
    completed  = ns.BuildCSV("completed"),
    incomplete = ns.BuildCSV("incomplete"),
    statistics = st.withStats and ns.BuildCSV("statistics") or nil,
    baselines  = baselines,
  }
end
