-- ============================================================
--  /kpmn/apps/installer.lua  -  установка KPMN-OS на диск
--  и создание установочного носителя. Носитель без метки
--  /.installed при загрузке предлагает установку.
-- ============================================================
local component, computer, unicode = component, computer, unicode
local ui = require("ui")
local sys = require("sys")
local floor = math.floor

local installer = {}
local MARK = "/.installed"
local SKIP = { [MARK] = true, ["/kpmn/config.cfg"] = true }

local bootAddr = sys.bootAddress
local bootFs = sys.bootProxy

-- подходящие диски: не загрузочный, не tmpfs, не только для чтения
local function targets()
  local list = {}
  for addr in component.list("filesystem") do
    if addr ~= bootAddr and addr ~= computer.tmpAddress() then
      local p = component.proxy(addr)
      local okro, ro = pcall(p.isReadOnly)
      if not (okro and ro) then list[#list + 1] = p end
    end
  end
  table.sort(list, function(a, b) return a.address < b.address end)
  return list
end

local function treesize(p, path)
  local total = 0
  for _, n in ipairs(p.list(path) or {}) do
    local full = path .. n
    if n:sub(-1) == "/" then
      total = total + treesize(p, full)
    elseif not SKIP[full] then
      total = total + p.size(full)
    end
  end
  return total
end

local function wipe(p)
  for _, n in ipairs(p.list("/") or {}) do
    p.remove("/" .. n:gsub("/$", ""))
  end
end

local function copytree(src, dst, path, cb)
  for _, n in ipairs(src.list(path) or {}) do
    local full = path .. n
    if n:sub(-1) == "/" then
      dst.makeDirectory(full)
      copytree(src, dst, full, cb)
    elseif not SKIP[full] then
      local hs = src.open(full, "r")
      local hd = dst.open(full, "w")
      if not hs or not hd then error("не удалось скопировать " .. full, 0) end
      local bytes = 0
      while true do
        local d = src.read(hs, 2048)
        if not d then break end
        if not dst.write(hd, d) then error("ошибка записи (нет места?)", 0) end
        bytes = bytes + #d
      end
      src.close(hs)
      dst.close(hd)
      cb(full, bytes)
    end
  end
end

-- media=true: создать установочный носитель (без метки), иначе - установка
function installer.install(media)
  local tg = targets()
  if #tg == 0 then
    ui.message("Установка", "Не найден подходящий диск для установки. Подключите жёсткий диск или дискету.")
    return false
  end
  local chosen = tg[1]
  if #tg > 1 then
    local opts = {}
    for i, p in ipairs(tg) do
      local ok, lbl = pcall(p.getLabel)
      opts[i] = string.format("%s  %s  %dК", p.address:sub(1, 8), ui.pad((ok and lbl) or "-", 10),
        floor(p.spaceTotal() / 1024))
    end
    local idx = ui.choice(media and "Куда записать носитель?" or "Куда установить?", "Выберите диск:", opts)
    if not idx then return false end
    chosen = tg[idx]
  end
  if not ui.confirm("Внимание!", "ВСЕ ДАННЫЕ НА ДИСКЕ " .. chosen.address:sub(1, 8) .. " БУДУТ СТЁРТЫ. Продолжить?", false) then
    return false
  end
  local total = math.max(1, treesize(bootFs, "/"))
  if total > chosen.spaceTotal() then
    ui.message("Ошибка", "На выбранном диске недостаточно места.")
    return false
  end
  ui.progress("Установка", "Очищаю диск...", 0)
  wipe(chosen)
  local done = 0
  local ok, err = pcall(copytree, bootFs, chosen, "/", function(full, size)
    done = done + size
    ui.progress("Установка KPMN-OS", full, math.min(1, done / total))
  end)
  if not ok then
    ui.message("Ошибка установки", tostring(err))
    return false
  end
  -- сохраняем репозиторий GitHub в настройки новой системы
  do
    local hc = chosen.open("/kpmn/config.cfg", "w")
    if hc then
      chosen.write(hc, "repo=" .. tostring(sys.cfg.repo) .. "\nbranch=" .. tostring(sys.cfg.branch) .. "\n")
      chosen.close(hc)
    end
  end
  if media then
    pcall(chosen.setLabel, "KPMN-MEDIA")
    ui.message("Готово", "Установочный носитель создан. Вставьте его в нужный компьютер и загрузитесь с него.")
    return true
  end
  local h = chosen.open(MARK, "w")
  if h then chosen.write(h, "KPMN-OS\n") chosen.close(h) end
  pcall(chosen.setLabel, "KPMN-OS")
  pcall(computer.setBootAddress, chosen.address)
  ui.message("Готово", "Установка завершена. Извлеките установочный носитель. Нажмите OK для перезагрузки.")
  computer.shutdown(true)
  return true
end

-- предложение установки при загрузке с носителя
function installer.offer()
  if #targets() == 0 then return end
  local idx = ui.choice("KPMN-OS: установочный носитель",
    "Обнаружен установочный носитель. KPMN-OS можно установить на этот компьютер.",
    { "Установить на жёсткий диск", "Запустить с носителя без установки" })
  if idx == 1 then installer.install(false) end
end

function installer.isInstalled()
  return bootFs.exists(MARK)
end

return installer
