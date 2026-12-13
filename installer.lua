-- ============================================================
--  Установщик KPMN-OS 2.0 для OpenOS (работает как у RedOS:
--  скачивает файлы из вашего GitHub-репозитория).
--
--  Запуск в OpenOS (нужна интернет-карта):
--    wget -f https://raw.githubusercontent.com/ЛОГИН/РЕПО/main/installer.lua /tmp/i.lua
--    /tmp/i.lua ЛОГИН/РЕПО [ветка]
--
--  Установка на корневой диск заменяет /init.lua (старый init
--  сохраняется в /init.openos.bak). Установка на другой диск
--  (дискету) создаёт установочный носитель.
-- ============================================================
local component = require("component")
local computer = require("computer")
local fs = require("filesystem")

local args = { ... }
local REPO = args[1] or "ВАШ_ЛОГИН/kpmn-os"
local BRANCH = args[2] or "main"
local BASE = "https://raw.githubusercontent.com/" .. REPO .. "/" .. BRANCH .. "/"

if REPO:match("^ВАШ_ЛОГИН") then
  print("Укажите репозиторий: /tmp/i.lua ЛОГИН/РЕПО [ветка]")
  return
end
if not component.isAvailable("internet") then
  print("Нет интернет-карты. Установите её в компьютер.")
  return
end
local inet = component.internet

local function get(url)
  local ok, h, e = pcall(inet.request, url)
  if not ok then return nil, tostring(h) end
  if not h then return nil, tostring(e) end
  local chunks = {}
  local deadline = computer.uptime() + 30
  while true do
    local okr, data, why = pcall(h.read, math.huge)
    if not okr then pcall(h.close) return nil, tostring(data) end
    if data == nil then
      if why then pcall(h.close) return nil, tostring(why) end
      break
    end
    if data == "" then
      if computer.uptime() > deadline then pcall(h.close) return nil, "тайм-аут" end
      os.sleep(0.05)
    else
      chunks[#chunks + 1] = data
      deadline = computer.uptime() + 30
    end
  end
  local okc, code = pcall(h.response)
  pcall(h.close)
  if okc and type(code) == "number" and code >= 400 then return nil, "HTTP " .. code end
  return table.concat(chunks)
end

print("KPMN-OS 2.0: установка из " .. REPO .. " (" .. BRANCH .. ")")
io.write("Загружаю manifest.txt... ")
local manifest, err = get(BASE .. "manifest.txt")
if not manifest then print("ОШИБКА: " .. tostring(err)) return end
local list = {}
for line in manifest:gmatch("[^\r\n]+") do
  line = line:match("^%s*(.-)%s*$")
  if line ~= "" and line:sub(1, 1) ~= "#" and line:sub(1, 1) ~= "-" then list[#list + 1] = line end
end
print("файлов: " .. #list)

-- выбор диска
local targets = {}
for proxy, mpath in fs.mounts() do
  if proxy.address and proxy.address ~= computer.tmpAddress() and mpath ~= "/dev" then
    local okro, ro = pcall(proxy.isReadOnly)
    if not (okro and ro) then targets[#targets + 1] = { proxy = proxy, path = mpath } end
  end
end
table.sort(targets, function(a, b) return a.path < b.path end)
if #targets == 0 then print("Нет подходящих дисков.") return end
print("")
print("Куда установить?")
for i, t in ipairs(targets) do
  local okl, label = pcall(t.proxy.getLabel)
  print(string.format(" [%d] %-12s %-14s %dК", i, t.path, (okl and label) or "-", math.floor(t.proxy.spaceTotal() / 1024)))
end
io.write("Номер [1]: ")
local n = tonumber(io.read()) or 1
local target = targets[n]
if not target then print("Отмена.") return end
local isRoot = (target.path == "/")
local base = target.path:gsub("/$", "")

print("")
if isRoot then
  print("Будет установлена KPMN-OS на ЭТОТ диск. /init.lua будет заменён")
  print("(копия OpenOS init сохранится в /init.openos.bak).")
else
  print("Будет создан установочный носитель на " .. target.path .. ".")
end
io.write("Продолжить? [Y/n] ")
local ans = io.read()
if ans ~= "" and ans ~= "Y" and ans ~= "y" and ans ~= "Д" and ans ~= "д" then print("Отмена.") return end

if isRoot and fs.exists("/init.lua") and not fs.exists("/init.openos.bak") then
  fs.copy("/init.lua", "/init.openos.bak")
end

for i, rel in ipairs(list) do
  io.write(string.format("[%d/%d] %s ... ", i, #list, rel))
  local data, e = get(BASE .. rel)
  if not data then print("ОШИБКА: " .. tostring(e)) print("Установка прервана.") return end
  local dst = base .. "/" .. rel
  fs.makeDirectory(fs.path(dst))
  local f, fe = io.open(dst, "wb")
  if not f then print("ОШИБКА: " .. tostring(fe)) return end
  f:write(data)
  f:close()
  print("ok")
end

-- сохраняем репозиторий в настройки системы
local cf = io.open(base .. "/kpmn/config.cfg", "w")
if cf then
  cf:write("repo=" .. REPO .. "\nbranch=" .. BRANCH .. "\n")
  cf:close()
end

if isRoot then
  local m = io.open(base .. "/.installed", "w")
  if m then m:write("KPMN-OS\n") m:close() end
  pcall(target.proxy.setLabel, "KPMN-OS")
else
  pcall(target.proxy.setLabel, "KPMN-MEDIA")
end

print("")
print("Готово!")
if isRoot then
  io.write("Перезагрузить сейчас? [Y/n] ")
  local r = io.read()
  if r == "" or r == "Y" or r == "y" or r == "Д" or r == "д" then computer.shutdown(true) end
else
  print("Вставьте носитель в нужный компьютер и загрузитесь с него.")
end
