-- ============================================================
--  KPMN-OS 2.2  -  загрузчик (/init.lua)
--  Коммунистическая Партия Май Нюк
--  Автономная ОС для OpenComputers (Minecraft 1.12.2).
--  Сам init.lua маленький: он поднимает простейший require
--  и запускает /kpmn/boot.lua. Всё остальное лежит в /kpmn.
-- ============================================================

local component, computer, unicode = component, computer, unicode
local bootFs = component.proxy(computer.getBootAddress())

local function readfile(path)
  local h = bootFs.open(path, "r")
  if not h then return nil end
  local parts = {}
  while true do
    local d = bootFs.read(h, 2048)
    if not d then break end
    parts[#parts + 1] = d
  end
  bootFs.close(h)
  return table.concat(parts)
end

-- require: "ui" -> /kpmn/lib/ui.lua, "apps.shell" -> /kpmn/apps/shell.lua,
-- "/путь/файл.lua" -> файл по полному пути
local loaded = {}
function require(name)
  if loaded[name] ~= nil then return loaded[name] end
  local path
  if name:sub(1, 1) == "/" then path = name
  elseif name:sub(1, 5) == "apps." then path = "/kpmn/apps/" .. name:sub(6) .. ".lua"
  else path = "/kpmn/lib/" .. name .. ".lua" end
  local src = readfile(path)
  if not src then error("нет модуля " .. name .. " (" .. path .. ")", 2) end
  local f, e = load(src, "=" .. path, "t", _G)
  if not f then error(e, 0) end
  local r = f(name)
  if r == nil then r = true end
  loaded[name] = r
  return r
end

-- ------------------------------------------------------------
--  Восстановление. Работает без библиотек KPMN-OS.
--  /kpmn/.booting      - метка "идёт загрузка" (снимается в boot.lua)
--  /kpmn.bak/.pending  - метка "идёт замена файлов при обновлении"
-- ------------------------------------------------------------
local BAK = "/kpmn.bak"

local function walk(dir, rel, out)
  for _, n in ipairs(bootFs.list(dir) or {}) do
    local name = n:gsub("/$", "")
    local r = (rel == "") and name or (rel .. "/" .. name)
    if n:sub(-1) == "/" then walk(dir .. "/" .. name, r, out)
    elseif not (rel == "" and name:sub(1, 1) == ".") then out[#out + 1] = r end
  end
end

local function mkdirs(p)
  local cur = ""
  for seg in p:gmatch("[^/]+") do
    cur = cur .. "/" .. seg
    if not bootFs.exists(cur) then bootFs.makeDirectory(cur) end
  end
end

local function copyf(a, b)
  local hs = bootFs.open(a, "r")
  if not hs then return false end
  local hd = bootFs.open(b, "w")
  if not hd then bootFs.close(hs) return false end
  local ok = true
  while true do
    local d = bootFs.read(hs, 2048)
    if not d then break end
    if not bootFs.write(hd, d) then ok = false break end
  end
  bootFs.close(hs)
  bootFs.close(hd)
  return ok
end

local function rollback()
  local files = {}
  walk(BAK, "", files)
  for _, r in ipairs(files) do
    mkdirs(r:match("^(.*)/[^/]*$") and ("/" .. r:match("^(.*)/[^/]*$")) or "/")
    copyf(BAK .. "/" .. r, "/" .. r)
  end
  for rel in (readfile(BAK .. "/.added") or ""):gmatch("[^\r\n]+") do
    if not rel:find("..", 1, true) and rel:sub(1, 1) ~= "/" then bootFs.remove("/" .. rel) end
  end
  bootFs.remove(BAK .. "/.pending")
end

local function showScreen(lines)
  local ga, sa = component.list("gpu")(), component.list("screen")()
  if not (ga and sa) then return end
  local gpu = component.proxy(ga)
  gpu.bind(sa)
  local w, h = gpu.getResolution()
  gpu.setBackground(0xCC0033)
  gpu.setForeground(0xFFFFFF)
  gpu.fill(1, 1, w, h, " ")
  for i, l in ipairs(lines) do
    if i <= h then gpu.set(1, i, unicode.sub(l, 1, w)) end
  end
end

local function recoveryCheck()
  local pending = bootFs.exists(BAK .. "/.pending")
  local failed = bootFs.exists("/kpmn/.booting")
  if not (pending or failed) then return end
  local hasBak = bootFs.exists(BAK .. "/.meta")
  if pending and hasBak then
    showScreen({ "KPMN-OS: ВОССТАНОВЛЕНИЕ", "", "Обновление было прервано. Возвращаю прежние файлы..." })
    rollback()
    bootFs.remove("/kpmn/.booting")
    return
  end
  if hasBak and failed then
    local ver = (readfile(BAK .. "/.meta") or ""):match("version=([^\r\n]+)") or "?"
    showScreen({
      "KPMN-OS: ВОССТАНОВЛЕНИЕ", "",
      "Прошлая загрузка не завершилась (сбой или обновление с ошибкой).", "",
      "  [Enter]  продолжить загрузку как обычно",
      "  [R]      вернуть прошлую версию (" .. ver .. ")",
    })
    while true do
      local e, _, ch, code = computer.pullSignal()
      if e == "key_down" then
        if code == 28 or code == 156 then break end
        if ch and ch >= 32 then
          local c = unicode.lower(unicode.char(ch))
          if c == "r" or c == "к" then
            showScreen({ "KPMN-OS: ВОССТАНОВЛЕНИЕ", "", "Возвращаю версию " .. ver .. "..." })
            rollback()
            break
          end
        end
      end
    end
  end
  bootFs.remove("/kpmn/.booting")
end

pcall(recoveryCheck)
pcall(function()
  local h = bootFs.open("/kpmn/.booting", "w")
  if h then bootFs.write(h, "1") bootFs.close(h) end
end)

local function handler(m)
  if debug and debug.traceback then return debug.traceback(tostring(m), 2) end
  return tostring(m)
end

local ok, err = xpcall(function()
  require("/kpmn/boot.lua").run()
end, handler)

if not ok then
  -- аварийный экран: работает без библиотек ОС
  pcall(function()
    local ga, sa = component.list("gpu")(), component.list("screen")()
    local gpu = component.proxy(ga)
    gpu.bind(sa)
    local w, h = gpu.getResolution()
    gpu.setBackground(0xCC0033)
    gpu.setForeground(0xFFFFFF)
    gpu.fill(1, 1, w, h, " ")
    local y = 1
    local function line(s)
      s = tostring(s):gsub("\t", "  ")
      while unicode.len(s) > 0 and y <= h do
        gpu.set(1, y, unicode.sub(s, 1, w))
        s = unicode.sub(s, w + 1)
        y = y + 1
      end
    end
    line("*** СИСТЕМНЫЙ СБОЙ KPMN-OS ***")
    line("")
    for l in (tostring(err) .. "\n"):gmatch("(.-)\n") do line(l) end
    line("")
    line("Нажмите любую клавишу для перезагрузки.")
    line("Если сбой повторится, при следующей загрузке можно вернуть прошлую версию (клавиша R).")
    while true do
      local e = computer.pullSignal()
      if e == "key_down" then break end
    end
  end)
  computer.shutdown(true)
end
