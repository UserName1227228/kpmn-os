-- ============================================================
--  /kpmn/lib/sys.lua  -  ядро: настройки, виртуальная ФС, сеть, обновление
-- ============================================================
local component, computer, unicode = component, computer, unicode
local floor = math.floor

local sys = { NAME = "KPMN-OS" }
local vfs = {}
local net = {}
sys.vfs, sys.net = vfs, net

local bootAddr = computer.getBootAddress()
local bootProxy = component.proxy(bootAddr)
local tmpAddr = computer.tmpAddress and computer.tmpAddress() or nil
local tmpProxy
local mounts, mountOrder = {}, {}

sys.bootAddress = bootAddr
sys.bootProxy = bootProxy

-- ------------------------------------------------------------
--  Виртуальная файловая система
--    /            - загрузочный диск
--    /mnt/abc/... - остальные диски (abc - начало адреса)
--    /tmp/...     - временная память
-- ------------------------------------------------------------
function vfs.refresh()
  mounts, mountOrder = {}, {}
  local addrs = {}
  for addr in component.list("filesystem") do
    if addr ~= bootAddr and addr ~= tmpAddr then addrs[#addrs + 1] = addr end
  end
  table.sort(addrs)
  for _, addr in ipairs(addrs) do
    local n = 3
    while true do
      local name = addr:sub(1, n)
      local clash = false
      for _, other in ipairs(addrs) do
        if other ~= addr and other:sub(1, n) == name then clash = true break end
      end
      if not clash or n >= #addr then
        mounts[name] = component.proxy(addr)
        mountOrder[#mountOrder + 1] = name
        break
      end
      n = n + 1
    end
  end
  tmpProxy = tmpAddr and component.proxy(tmpAddr) or nil
end

function vfs.norm(p, cwd)
  p = tostring(p or ""):gsub("\\", "/")
  if p:sub(1, 1) ~= "/" then p = (cwd or "/") .. "/" .. p end
  local parts = {}
  for seg in p:gmatch("[^/]+") do
    if seg == ".." then parts[#parts] = nil
    elseif seg ~= "." then parts[#parts + 1] = seg end
  end
  return "/" .. table.concat(parts, "/")
end

function vfs.join(dir, name)
  return (dir == "/" and "" or dir) .. "/" .. name
end

function vfs.dirname(p)
  local d = p:match("^(.*)/[^/]*$")
  if not d or d == "" then return "/" end
  return d
end

function vfs.basename(p)
  return p:match("[^/]+$") or "/"
end

local function resolve(p)
  if p == "/mnt" then return nil, nil, true end
  local name, rest = p:match("^/mnt/([^/]+)(.*)$")
  if name then
    local pr = mounts[name]
    if not pr then return nil end
    return pr, (rest == "" and "/" or rest)
  end
  if tmpProxy and (p == "/tmp" or p:sub(1, 5) == "/tmp/") then
    local rest = p:sub(5)
    return tmpProxy, (rest == "" and "/" or rest)
  end
  return bootProxy, p
end
vfs.resolve = resolve

-- виртуальные папки, к которым нельзя применять операции
function vfs.isSystemDir(p)
  if p == "/" or p == "/mnt" or p == "/tmp" then return true end
  if p:match("^/mnt/[^/]+$") then return true end
  return false
end

function vfs.exists(p)
  if p == "/mnt" then return true end
  local pr, inner = resolve(p)
  return (pr ~= nil and pr.exists(inner)) or false
end

function vfs.isDir(p)
  if p == "/mnt" then return true end
  local pr, inner = resolve(p)
  return (pr ~= nil and pr.isDirectory(inner)) or false
end

function vfs.list(p)
  if p == "/mnt" then
    local t = {}
    for _, n in ipairs(mountOrder) do t[#t + 1] = n .. "/" end
    return t
  end
  local pr, inner = resolve(p)
  if not pr then return nil end
  local raw = pr.list(inner)
  if not raw then return nil end
  local t, hasMnt, hasTmp = {}, false, false
  for _, n in ipairs(raw) do
    t[#t + 1] = n
    if n == "mnt/" then hasMnt = true end
    if n == "tmp/" then hasTmp = true end
  end
  if p == "/" then
    if not hasMnt then t[#t + 1] = "mnt/" end
    if tmpProxy and not hasTmp then t[#t + 1] = "tmp/" end
  end
  return t
end

function vfs.size(p)
  local pr, inner = resolve(p)
  if not pr then return 0 end
  return pr.size(inner) or 0
end

function vfs.mkdir(p)
  local pr, inner = resolve(p)
  if not pr then return false end
  return pr.makeDirectory(inner) and true or false
end

function vfs.mkdirs(p)
  local cur = ""
  for seg in p:gmatch("[^/]+") do
    cur = cur .. "/" .. seg
    if not vfs.exists(cur) then
      if not vfs.mkdir(cur) then return false end
    end
  end
  return true
end

function vfs.remove(p)
  local pr, inner = resolve(p)
  if not pr then return false end
  return pr.remove(inner) and true or false
end

function vfs.readOnly(p)
  local pr = resolve(p)
  if not pr then return true end
  local ok, ro = pcall(pr.isReadOnly)
  return ok and ro or false
end

function vfs.space(p)
  local pr = resolve(p)
  if not pr then return 0, 0 end
  return pr.spaceTotal() or 0, pr.spaceUsed() or 0
end

function vfs.label(p)
  local pr = resolve(p)
  if not pr then return nil end
  local ok, l = pcall(pr.getLabel)
  return ok and l or nil
end

function vfs.read(p)
  local pr, inner = resolve(p)
  if not pr then return nil, "путь не найден" end
  local h, e = pr.open(inner, "r")
  if not h then return nil, tostring(e or ("не удалось открыть " .. p)) end
  local parts = {}
  while true do
    local d = pr.read(h, 2048)
    if not d then break end
    parts[#parts + 1] = d
  end
  pr.close(h)
  return table.concat(parts)
end

function vfs.write(p, data)
  local pr, inner = resolve(p)
  if not pr then return nil, "путь не найден" end
  local h, e = pr.open(inner, "w")
  if not h then return nil, tostring(e or ("не удалось записать " .. p)) end
  local ok = true
  for i = 1, #data, 2048 do
    if not pr.write(h, data:sub(i, i + 2047)) then ok = false break end
  end
  pr.close(h)
  if not ok then return nil, "ошибка записи (нет места?)" end
  return true
end

function vfs.copyFile(src, dst)
  local ps, is = resolve(src)
  local pd, id = resolve(dst)
  if not ps or not pd then return nil, "путь не найден" end
  local hs = ps.open(is, "r")
  if not hs then return nil, "не открыть " .. src end
  local hd = pd.open(id, "w")
  if not hd then ps.close(hs) return nil, "не создать " .. dst end
  local ok, err = true, nil
  while true do
    local d = ps.read(hs, 2048)
    if not d then break end
    if not pd.write(hd, d) then ok, err = false, "ошибка записи (нет места?)" break end
  end
  ps.close(hs)
  pd.close(hd)
  if not ok then return nil, err end
  return true
end

function vfs.copyTree(src, dst, cb)
  if vfs.isDir(src) then
    if not vfs.exists(dst) and not vfs.mkdir(dst) then
      return nil, "не создать папку " .. dst
    end
    for _, n in ipairs(vfs.list(src) or {}) do
      n = n:gsub("/$", "")
      local ok, err = vfs.copyTree(vfs.join(src, n), vfs.join(dst, n), cb)
      if not ok then return nil, err end
    end
    return true
  end
  local ok, err = vfs.copyFile(src, dst)
  if ok and cb then cb(src) end
  return ok, err
end

function vfs.rename(a, b)
  local pa, ia = resolve(a)
  local pb, ib = resolve(b)
  if not pa or not pb then return false end
  if pa == pb then return pa.rename(ia, ib) and true or false end
  local ok = vfs.copyTree(a, b)
  if ok then pa.remove(ia) return true end
  return false
end

function vfs.treeSize(p)
  if not vfs.isDir(p) then return vfs.size(p) end
  local total = 0
  for _, n in ipairs(vfs.list(p) or {}) do
    total = total + vfs.treeSize(vfs.join(p, (n:gsub("/$", ""))))
  end
  return total
end

-- сведения о подключённых дисках
function vfs.mountInfo()
  local out = {}
  out[#out + 1] = { path = "/", proxy = bootProxy, boot = true }
  if tmpProxy then out[#out + 1] = { path = "/tmp", proxy = tmpProxy, tmp = true } end
  for _, n in ipairs(mountOrder) do
    out[#out + 1] = { path = "/mnt/" .. n, proxy = mounts[n] }
  end
  for _, m in ipairs(out) do
    local ok, l = pcall(m.proxy.getLabel)
    m.label = ok and l or nil
    m.total = m.proxy.spaceTotal() or 0
    m.used = m.proxy.spaceUsed() or 0
  end
  return out
end

vfs.refresh()

-- ------------------------------------------------------------
--  Вспомогательное
-- ------------------------------------------------------------
function sys.fmtSize(n)
  n = tonumber(n) or 0
  if n < 1024 then return n .. " Б" end
  if n < 1024 * 1024 then return floor(n / 1024 + 0.5) .. " КБ" end
  return string.format("%.1f МБ", n / 1048576)
end

function sys.tier(gpuDepth)
  if gpuDepth == 8 then return "III" elseif gpuDepth == 4 then return "II" end
  return "I"
end

function sys.version()
  local v = vfs.read("/kpmn/version.txt")
  if not v then return "2.0" end
  return (v:match("^%s*(.-)%s*$"))
end

-- ------------------------------------------------------------
--  Настройки (/kpmn/config.cfg)
-- ------------------------------------------------------------
local DEFAULTS = {
  remember = true,   -- запоминать последнюю папку
  hidden = false,    -- показывать скрытые файлы (имя с точки)
  sure = false,      -- режим "всегда уверен": без подтверждений
  fast = false,      -- быстрая загрузка
  theme = "red",     -- имя темы: red, green или файл из /kpmn/themes
  compat = true,     -- совместимость с программами OpenOS
  start = "desktop", -- desktop | shell
  repo = "ВАШ_ЛОГИН/kpmn-os", -- GitHub: пользователь/репозиторий
  branch = "main",
  lastdir = "/",
}
sys.DEFAULTS = DEFAULTS
sys.cfg = {}

function sys.loadConfig()
  local cfg = {}
  for k, v in pairs(DEFAULTS) do cfg[k] = v end
  local data = vfs.read("/kpmn/config.cfg")
  if data then
    for line in data:gmatch("[^\r\n]+") do
      local k, v = line:match("^([%w_]+)=(.*)$")
      if k and DEFAULTS[k] ~= nil then
        if type(DEFAULTS[k]) == "boolean" then cfg[k] = (v == "1" or v == "true")
        else cfg[k] = v end
      end
    end
  end
  sys.cfg = cfg
  return cfg
end

function sys.saveConfig()
  local lines = {}
  for k, def in pairs(DEFAULTS) do
    local v = sys.cfg[k]
    if type(def) == "boolean" then v = v and "1" or "0" end
    lines[#lines + 1] = k .. "=" .. tostring(v)
  end
  table.sort(lines)
  return vfs.write("/kpmn/config.cfg", table.concat(lines, "\n") .. "\n")
end

sys.loadConfig()

-- ------------------------------------------------------------
--  Сеть (интернет-карта) и обновление с GitHub
-- ------------------------------------------------------------
function net.available()
  return component.list("internet")() ~= nil
end

function net.get(url, timeout)
  local addr = component.list("internet")()
  if not addr then return nil, "нет интернет-карты" end
  timeout = timeout or 20
  local inet = component.proxy(addr)
  local ok, h, e = pcall(inet.request, url)
  if not ok then return nil, tostring(h) end
  if not h then return nil, tostring(e or "ошибка запроса") end
  local deadline = computer.uptime() + timeout
  local chunks = {}
  while true do
    local okr, data, why = pcall(h.read, math.huge)
    if not okr then pcall(h.close) return nil, tostring(data) end
    if data == nil then
      if why then pcall(h.close) return nil, tostring(why) end
      break
    end
    if data == "" then
      if computer.uptime() > deadline then pcall(h.close) return nil, "тайм-аут" end
      computer.pullSignal(0.05)
    else
      chunks[#chunks + 1] = data
      deadline = computer.uptime() + timeout
    end
  end
  local okc, code = pcall(h.response)
  pcall(h.close)
  if okc and type(code) == "number" and code >= 400 then
    return nil, "HTTP " .. code
  end
  return table.concat(chunks)
end

function sys.baseUrl()
  return "https://raw.githubusercontent.com/" .. sys.cfg.repo .. "/" .. sys.cfg.branch .. "/"
end

function sys.fetchManifest()
  local data, err = net.get(sys.baseUrl() .. "manifest.txt")
  if not data then return nil, err end
  local list = {}
  for line in data:gmatch("[^\r\n]+") do
    line = line:match("^%s*(.-)%s*$")
    if line ~= "" and line:sub(1, 1) ~= "#" then list[#list + 1] = line end
  end
  if #list == 0 then return nil, "манифест пуст" end
  return list
end

function sys.remoteVersion()
  local v, err = net.get(sys.baseUrl() .. "kpmn/version.txt")
  if not v then return nil, err end
  return (v:match("^%s*(.-)%s*$"))
end

-- cb(доля, подпись). Возвращает true или nil, ошибка
function sys.update(cb)
  cb = cb or function() end
  cb(0, "манифест")
  local list, err = sys.fetchManifest()
  if not list then return nil, err end
  local staged = {}
  local function cleanup()
    for _, p in ipairs(staged) do vfs.remove(p .. ".new") end
  end
  for i, rel in ipairs(list) do
    cb((i - 1) / #list, rel)
    local data, e = net.get(sys.baseUrl() .. rel)
    if not data then cleanup() return nil, rel .. ": " .. tostring(e) end
    local dst = vfs.norm("/" .. rel)
    vfs.mkdirs(vfs.dirname(dst))
    local ok, we = vfs.write(dst .. ".new", data)
    if not ok then cleanup() return nil, rel .. ": " .. tostring(we) end
    staged[#staged + 1] = dst
  end
  cb(1, "применяю")
  for _, dst in ipairs(staged) do
    vfs.remove(dst)
    vfs.rename(dst .. ".new", dst)
  end
  return true
end

-- ------------------------------------------------------------
--  Питание
-- ------------------------------------------------------------
function sys.shutdown(reboot)
  pcall(sys.saveConfig)
  computer.shutdown(reboot and true or false)
end

return sys
