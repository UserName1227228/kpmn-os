-- ============================================================
--  KPMN-OS 2.0  -  загрузчик (/init.lua)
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
    while true do
      local e = computer.pullSignal()
      if e == "key_down" then break end
    end
  end)
  computer.shutdown(true)
end
