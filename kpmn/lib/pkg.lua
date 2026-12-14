-- ============================================================
--  /kpmn/lib/pkg.lua  -  менеджер пакетов KPMN-OS.
--  Список пакетов лежит в packages.txt в корне репозитория:
--    [имя]            только латиница, цифры, _ и -
--    title = Название
--    version = 1.0
--    desc = Описание
--    path = packages/имя     (папка в репозитории, можно пусто)
--    files = main.lua, lib/x.lua
--    run = main.lua          (по умолчанию первый файл)
--  Пакет ставится в /apps/<имя>/ и запускается командой <имя>.
-- ============================================================
local sys = require("sys")
local vfs = sys.vfs
local net = sys.net

local pkg = { ROOT = "/apps", DB = "/kpmn/pkgs.txt" }

local function okName(s) return type(s) == "string" and s ~= "" and #s <= 32 and s:match("^[%w_%-]+$") ~= nil end
local function okRel(s)
  return type(s) == "string" and s ~= "" and s:match("^[%w_%-%./]+$") ~= nil
    and not s:find("..", 1, true) and s:sub(1, 1) ~= "/" and s:sub(-1) ~= "/"
end
pkg.okName = okName

function pkg.baseUrl()
  local r = sys.cfg.pkgrepo
  if r and r ~= "" then return "https://raw.githubusercontent.com/" .. r .. "/" .. sys.cfg.branch .. "/" end
  return sys.baseUrl()
end

-- текст индекса -> список пакетов; невалидные блоки пропускаются, причины в warns
function pkg.parseIndex(text)
  local list, warns, cur = {}, {}, nil
  local function close()
    if not cur then return end
    local why
    if cur.run == nil or cur.run == "" then cur.run = cur.files[1] end
    if not cur.version or cur.version == "" then why = "нет version"
    elseif #cur.files == 0 then why = "нет files"
    else
      for _, f in ipairs(cur.files) do if not okRel(f) then why = "плохой путь файла: " .. f break end end
      if not why and cur.path ~= "" and not okRel(cur.path) then why = "плохой path" end
      if not why and not okRel(cur.run) then why = "плохой run" end
    end
    if why then warns[#warns + 1] = "[" .. cur.name .. "]: " .. why else list[#list + 1] = cur end
    cur = nil
  end
  for line in (tostring(text or "") .. "\n"):gmatch("(.-)\r?\n") do
    local s = line:match("^%s*(.-)%s*$")
    if s ~= "" and s:sub(1, 1) ~= "#" and s:sub(1, 1) ~= ";" then
      local name = s:match("^%[(.-)%]$")
      if name then
        close()
        if okName(name) then
          cur = { name = name, title = name, version = nil, desc = "", path = "", files = {}, run = nil }
        else
          warns[#warns + 1] = "[" .. name .. "]: недопустимое имя (латиница, цифры, _ и -)"
        end
      elseif cur then
        local k, v = s:match("^([%w_]+)%s*=%s*(.*)$")
        if k == "title" or k == "version" or k == "desc" or k == "path" or k == "run" then cur[k] = v
        elseif k == "files" then
          for f in v:gmatch("[^,]+") do cur.files[#cur.files + 1] = f:match("^%s*(.-)%s*$") end
        end
      end
    end
  end
  close()
  return list, warns
end

function pkg.fetchIndex()
  if not net.available() then return nil, "нет интернет-карты" end
  local data, err = net.get(pkg.baseUrl() .. "packages.txt")
  if not data then return nil, "не удалось скачать packages.txt: " .. tostring(err) end
  local list, warns = pkg.parseIndex(data)
  if #list == 0 then return nil, "в packages.txt нет пакетов" .. (warns[1] and (" (" .. warns[1] .. ")") or "") end
  return list, warns
end

-- ---------- установленные ----------
function pkg.installed()
  local db = {}
  for line in (vfs.read(pkg.DB) or ""):gmatch("[^\r\n]+") do
    local n, v, r = line:match("^([^|]+)|([^|]*)|(.*)$")
    if n and okName(n) then db[n] = { version = v, run = r } end
  end
  return db
end

local function saveDb(db)
  local names = {}
  for n in pairs(db) do names[#names + 1] = n end
  table.sort(names)
  local out = {}
  for _, n in ipairs(names) do out[#out + 1] = n .. "|" .. db[n].version .. "|" .. db[n].run end
  vfs.mkdirs(vfs.dirname(pkg.DB))
  return vfs.write(pkg.DB, table.concat(out, "\n") .. (#out > 0 and "\n" or ""))
end

function pkg.dir(name) return pkg.ROOT .. "/" .. name end

-- путь запускаемого файла установленного пакета или nil
function pkg.find(name)
  if not okName(name) then return nil end
  local e = pkg.installed()[name]
  if not e then return nil end
  local p = pkg.dir(name) .. "/" .. e.run
  if vfs.exists(p) and not vfs.isDir(p) then return p end
  return nil
end

function pkg.needsUpdate(p, db)
  local e = (db or pkg.installed())[p.name]
  return e ~= nil and sys.cmpVersion(p.version, e.version) > 0
end

-- ---------- установка и удаление ----------
-- cb(доля, подпись). true или nil, ошибка. Файлы сперва собираются в <имя>.new,
-- и только полностью скачанный и проверенный пакет заменяет старый.
function pkg.install(p, cb)
  cb = cb or function() end
  if not okName(p.name) then return nil, "недопустимое имя пакета" end
  local dir = pkg.dir(p.name)
  local stage, old = dir .. ".new", dir .. ".old"
  vfs.remove(stage)
  vfs.mkdirs(stage)
  local base = pkg.baseUrl() .. (p.path ~= "" and (p.path .. "/") or "")
  for i, f in ipairs(p.files) do
    cb((i - 1) / #p.files * 0.9, f)
    local data, err = net.get(base .. f)
    if not data then vfs.remove(stage) return nil, f .. ": " .. tostring(err) end
    if #data == 0 then vfs.remove(stage) return nil, f .. ": пустой файл" end
    if f:match("%.lua$") then
      local fn, le = load(data, "=" .. f, "t", {})
      if not fn then vfs.remove(stage) return nil, f .. ": ошибка в файле: " .. tostring(le) end
    end
    local dst = stage .. "/" .. f
    vfs.mkdirs(vfs.dirname(dst))
    local ok, we = vfs.write(dst, data)
    if not ok then vfs.remove(stage) return nil, f .. ": " .. tostring(we) end
    data = nil
    collectgarbage()
  end
  cb(0.95, "установка")
  vfs.remove(old)
  if vfs.exists(dir) and not vfs.rename(dir, old) then
    vfs.remove(stage)
    return nil, "не удалось убрать прежнюю версию"
  end
  if not vfs.rename(stage, dir) then
    if vfs.exists(old) then vfs.rename(old, dir) end
    vfs.remove(stage)
    return nil, "не удалось установить пакет"
  end
  vfs.remove(old)
  local db = pkg.installed()
  db[p.name] = { version = p.version, run = p.run }
  local ok, e = saveDb(db)
  if not ok then return nil, "пакет установлен, но реестр не записан: " .. tostring(e) end
  cb(1, "готово")
  return true
end

function pkg.remove(name)
  if not okName(name) then return nil, "недопустимое имя" end
  local db = pkg.installed()
  if not db[name] and not vfs.exists(pkg.dir(name)) then return nil, "пакет не установлен" end
  vfs.remove(pkg.dir(name))
  db[name] = nil
  saveDb(db)
  return true
end

return pkg
