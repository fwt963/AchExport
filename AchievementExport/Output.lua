local ADDON, ns = ...
local L = ns.L

local function esc(v)
  v = tostring(v == nil and "" or v):gsub("\r?\n", " ")
  if v:find('[,"]') then v = '"' .. v:gsub('"', '""') .. '"' end
  return v
end

local function tsvField(v)
  return (tostring(v == nil and "" or v):gsub("[\t\r\n]", " "))
end

local function todoRow(a)
  return { a.id, a.tag, a.cat, a.name, a.points, a.pct .. "%", a.delta, a.done, a.total,
    a.account, a.reward, a.desc, a.crit }
end

-- which: completed | incomplete | events | statistics
-- 返回表头（逗号分隔）和数据行（字段数组），CSV 与 TSV 共用
function ns.BuildRows(which)
  local st, rows, head = ns.state, {}, nil
  if which == "completed" then
    head = L.HEAD_DONE
    table.sort(st.completed, function(a, b) return a.date > b.date end)
    for _, a in ipairs(st.completed) do
      rows[#rows + 1] = { a.id, a.tag, a.cat, a.name, a.points, a.date, a.new, a.by, a.account, a.reward, a.desc }
    end
  elseif which == "statistics" then
    head = L.HEAD_STAT
    for _, s in ipairs(st.stats or {}) do rows[#rows + 1] = { s.id, s.cat, s.name, s.value } end
  else
    head = L.HEAD_TODO
    table.sort(st.incomplete, function(a, b) return a.pct > b.pct end)  -- 快完成的排前面
    for _, a in ipairs(st.incomplete) do
      if which ~= "events" or a.tag == L.TAG_EVENT then rows[#rows + 1] = todoRow(a) end
    end
  end
  return head, rows
end

-- TSV：粘贴到 Excel 会自动分列。first/last 为数据行范围
function ns.BuildTSV(which, first, last)
  local head, rows = ns.BuildRows(which)
  local out = {}
  if first == 1 then out[1] = (head:gsub(",", "\t")) end
  for i = first, math.min(last, #rows) do
    local r = rows[i]
    for k = 1, #r do r[k] = tsvField(r[k]) end
    out[#out + 1] = table.concat(r, "\t")
  end
  return table.concat(out, "\n"), #rows
end

function ns.BuildCSV(which)
  local head, rows = ns.BuildRows(which)
  local lines = { head }
  for _, r in ipairs(rows) do
    for k = 1, #r do r[k] = esc(r[k]) end
    lines[#lines + 1] = table.concat(r, ",")
  end
  return lines
end

function ns.SaveDB()
  local st = ns.state
  local name, realm = UnitFullName("player")
  local baseline = { done = {}, pct = {} }
  for _, a in ipairs(st.completed) do baseline.done[a.id] = true end
  for _, a in ipairs(st.incomplete) do baseline.pct[a.id] = a.pct end
  AchievementExportDB = {
    version    = 2,
    character  = name or "",
    realm      = realm or GetRealmName() or "",
    exported   = date("%Y-%m-%d %H:%M:%S"),
    points     = GetTotalAchievementPoints() or 0,
    completed  = ns.BuildCSV("completed"),
    incomplete = ns.BuildCSV("incomplete"),
    events     = ns.BuildCSV("events"),
    statistics = st.withStats and ns.BuildCSV("statistics") or nil,
    baseline   = baseline,
  }
end
